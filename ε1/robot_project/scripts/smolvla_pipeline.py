#!/usr/bin/env python3

"""SmolVLA episode collection and inference pipeline.

This script keeps the runtime contract simple:
- Brain-level action JSON is the high-level control record.
- Each episode stores synchronized frames + action snapshots.
- Session metadata groups episodes captured under the same conditions.

The script supports two modes:
- collect: record an episode from a camera and save frames + actions.
- infer: load SmolVLA (if installed) and predict an action chunk from one frame.

The implementation is intentionally lightweight so it can be used as a starting
point for real robot data collection.
"""

from __future__ import annotations

import argparse
import json
import os
from dataclasses import asdict, dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Sequence, Tuple
from uuid import uuid4

try:
    import cv2
except ImportError as exc:  # pragma: no cover - import-time dependency check
    raise SystemExit("OpenCV is required. Install `opencv-python` first.") from exc


try:
    import torch
except ImportError:
    torch = None


@dataclass
class SessionMetadata:
    session_id: str
    created_at: str
    operator: str = "unknown"
    control_mode: str = "teleop"
    notes: str = ""


@dataclass
class EpisodeMetadata:
    episode_id: str
    session_id: str
    recorded_at: str
    object_class: str
    rotation_deg: int
    approach: str
    image_dir: str
    actions_file: str
    success: bool
    failure_reason: str = "none"
    notes: str = ""


def utc_now_iso() -> str:
    return datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")


def ensure_dir(path: Path) -> Path:
    path.mkdir(parents=True, exist_ok=True)
    return path


def write_json(path: Path, payload: Dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8") as handle:
        json.dump(payload, handle, ensure_ascii=False, indent=2)


def load_json(path: Path) -> Dict[str, Any]:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def default_action_json(
    *,
    intent: str,
    target_object: str,
    reply_text: str,
    session_id: str,
    source: str = "mic",
    network_online: bool = True,
    requires_smolvla: Optional[bool] = None,
    requires_bhl: Optional[bool] = None,
    gait_cmd: Optional[str] = None,
    state_current: Optional[str] = None,
    safety_allowed: bool = True,
    fallback_policy: Optional[str] = None,
) -> Dict[str, Any]:
    if requires_smolvla is None:
        requires_smolvla = intent == "pick_place"
    if requires_bhl is None:
        requires_bhl = intent == "move"
    if gait_cmd is None:
        gait_cmd = "stop" if intent == "pick_place" else "none"
    if state_current is None:
        state_current = (
            "MANIPULATING"
            if intent == "pick_place"
            else "WALKING"
            if intent == "move"
            else "TALKING"
            if intent == "chat"
            else "IDLE"
        )
    if fallback_policy is None:
        fallback_policy = "smolvla" if intent == "pick_place" else "precoded"

    return {
        "action_id": str(uuid4()),
        "timestamp": utc_now_iso(),
        "session_id": session_id,
        "source": source,
        "network_online": network_online,
        "intent": intent,
        "target_object": target_object,
        "reply_text": reply_text,
        "requires_smolvla": requires_smolvla,
        "requires_bhl": requires_bhl,
        "gait_cmd": gait_cmd,
        "state_current": state_current,
        "safety_allowed": safety_allowed,
        "fallback_policy": fallback_policy,
    }


def validate_action_json(action_json: Dict[str, Any]) -> None:
    required = [
        "action_id",
        "timestamp",
        "session_id",
        "source",
        "network_online",
        "intent",
        "target_object",
        "reply_text",
        "requires_smolvla",
        "requires_bhl",
        "gait_cmd",
        "state_current",
        "safety_allowed",
        "fallback_policy",
    ]
    missing = [key for key in required if key not in action_json]
    if missing:
        raise ValueError(f"Missing action fields: {missing}")


def _load_labels_map(path: Path) -> Dict[int, Dict[str, Any]]:
    """Load a simple JSONL label file and return a mapping from frame_index -> action dict.

    Expected JSONL line examples:
    {"frame_index": 12, "action_json": { ... }}
    or
    {"image_path": ".../000012.jpg", "action_json": { ... }}
    """
    mapping: Dict[int, Dict[str, Any]] = {}
    if not path.exists():
        return mapping
    with path.open("r", encoding="utf-8") as handle:
        for line in handle:
            line = line.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if "frame_index" in obj:
                try:
                    idx = int(obj["frame_index"])
                except Exception:
                    continue
                mapping[idx] = obj.get("action_json") or obj
            elif "image_path" in obj:
                try:
                    fname = Path(obj["image_path"]).name
                    idx = int(fname.split(".")[0])
                    mapping[idx] = obj.get("action_json") or obj
                except Exception:
                    continue
    return mapping


class SmolVLAPolicyAdapter:
    """Optional wrapper around lerobot's SmolVLA policy."""

    def __init__(self, model_id: str = "lerobot/smolvla_base") -> None:
        self.model_id = model_id
        self._policy = None
        self._preprocess = None
        self._postprocess = None
        self._device = None

    @property
    def available(self) -> bool:
        return self._policy is not None

    def load(self) -> bool:
        if torch is None:
            return False

        try:
            from lerobot.policies.factory import make_pre_post_processors
            from lerobot.policies.smolvla.modeling_smolvla import SmolVLAPolicy
        except ImportError:
            return False

        device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
        policy = SmolVLAPolicy.from_pretrained(self.model_id).to(device).eval()

        preprocess, postprocess = make_pre_post_processors(
            policy.config,
            self.model_id,
            preprocessor_overrides={"device_processor": {"device": str(device)}},
        )

        self._policy = policy
        self._preprocess = preprocess
        self._postprocess = postprocess
        self._device = device
        return True

    def select_action(self, frame: Dict[str, Any]) -> Dict[str, Any]:
        if self._policy is None or self._preprocess is None or self._postprocess is None:
            raise RuntimeError("SmolVLA policy is not loaded")

        batch = self._preprocess(frame)
        with torch.inference_mode():
            action = self._policy.select_action(frame)
            return self._postprocess(action)


class EpisodeRecorder:
    """Record one episode as images + per-frame action snapshots."""

    def __init__(
        self,
        output_root: Path,
        session: SessionMetadata,
        camera_index: int = 0,
        fps: int = 30,
    ) -> None:
        self.output_root = ensure_dir(output_root)
        self.session = session
        self.camera_index = camera_index
        self.fps = fps
        self.session_dir = ensure_dir(self.output_root / session.session_id)
        self.episodes_dir = ensure_dir(self.session_dir / "episodes")
        self.sessions_file = self.session_dir / "session.json"
        write_json(self.sessions_file, asdict(session))

    def start_episode(
        self,
        *,
        object_class: str,
        rotation_deg: int,
        approach: str,
        notes: str = "",
    ) -> Tuple[Path, Path, Path]:
        episode_id = f"ep_{datetime.now(timezone.utc).strftime('%Y%m%d_%H%M%S')}_{uuid4().hex[:6]}"
        episode_dir = ensure_dir(self.episodes_dir / episode_id)
        image_dir = ensure_dir(episode_dir / "images")
        actions_file = episode_dir / "actions.jsonl"
        episode_meta = EpisodeMetadata(
            episode_id=episode_id,
            session_id=self.session.session_id,
            recorded_at=utc_now_iso(),
            object_class=object_class,
            rotation_deg=rotation_deg,
            approach=approach,
            image_dir=str(image_dir.relative_to(self.output_root)),
            actions_file=str(actions_file.relative_to(self.output_root)),
            success=True,
            notes=notes,
        )
        write_json(episode_dir / "episode.json", asdict(episode_meta))
        return episode_dir, image_dir, actions_file

    def record_episode(
        self,
        *,
        object_class: str,
        rotation_deg: int,
        approach: str,
        duration_sec: float,
        action_provider: Callable[[Dict[str, Any]], Dict[str, Any]],
        notes: str = "",
        show_preview: bool = True,
    ) -> Dict[str, Any]:
        episode_dir, image_dir, actions_file = self.start_episode(
            object_class=object_class,
            rotation_deg=rotation_deg,
            approach=approach,
            notes=notes,
        )

        capture = cv2.VideoCapture(self.camera_index)
        if not capture.isOpened():
            raise RuntimeError(f"Failed to open camera index {self.camera_index}")

        frame_interval = 1.0 / max(self.fps, 1)
        frame_index = 0
        frame_records: List[Dict[str, Any]] = []
        start_time = datetime.now(timezone.utc)

        try:
            while True:
                now = datetime.now(timezone.utc)
                elapsed = (now - start_time).total_seconds()
                if elapsed >= duration_sec:
                    break

                ok, frame = capture.read()
                if not ok or frame is None:
                    raise RuntimeError("Camera frame capture failed")

                frame_name = f"{frame_index:06d}.jpg"
                frame_path = image_dir / frame_name
                cv2.imwrite(str(frame_path), frame)

                frame_context = {
                    "frame_index": frame_index,
                    "timestamp": utc_now_iso(),
                    "episode_id": episode_dir.name,
                    "session_id": self.session.session_id,
                    "object_class": object_class,
                    "rotation_deg": rotation_deg,
                    "approach": approach,
                    "image_path": str(frame_path.relative_to(self.output_root)),
                }
                action_ret = action_provider(frame_context)
                # action_ret can be a full action_json or a dict containing
                # {action_json, label_source, smolvla_action, confidence}
                action_json = None
                label_source = "none"
                smolvla_action = None
                confidence = None
                if isinstance(action_ret, dict):
                    action_json = action_ret.get("action_json")
                    label_source = action_ret.get("label_source", label_source)
                    smolvla_action = action_ret.get("smolvla_action")
                    confidence = action_ret.get("confidence")
                else:
                    action_json = action_ret
                    label_source = "external" if action_json is not None else "none"

                if action_json is not None:
                    validate_action_json(action_json)

                record = {**frame_context, "action_json": action_json, "label_source": label_source}
                if smolvla_action is not None:
                    record["smolvla_action"] = smolvla_action
                if confidence is not None:
                    record["confidence"] = confidence
                with actions_file.open("a", encoding="utf-8") as handle:
                    handle.write(json.dumps(record, ensure_ascii=False) + "\n")

                frame_records.append(record)
                frame_index += 1

                if show_preview:
                    preview = frame.copy()
                    intent_text = action_json.get("intent") if isinstance(action_json, dict) else label_source
                    label = f"{object_class} | {intent_text} | {frame_index}"
                    cv2.putText(
                        preview,
                        label,
                        (20, 40),
                        cv2.FONT_HERSHEY_SIMPLEX,
                        0.8,
                        (0, 255, 0),
                        2,
                        cv2.LINE_AA,
                    )
                    cv2.imshow("SmolVLA Recorder", preview)
                    key = cv2.waitKey(int(max(frame_interval * 1000, 1))) & 0xFF
                    if key in (ord("q"), 27):
                        break
                else:
                    key = cv2.waitKey(1) & 0xFF
                    if key in (ord("q"), 27):
                        break
        finally:
            capture.release()
            cv2.destroyAllWindows()

        episode_meta = load_json(episode_dir / "episode.json")
        episode_meta["success"] = len(frame_records) > 0
        if not frame_records:
            episode_meta["failure_reason"] = "other"
            episode_meta["notes"] = (episode_meta.get("notes") or "") + " no frames captured"
        write_json(episode_dir / "episode.json", episode_meta)
        return episode_meta


def build_label_file_provider(labels_path: str) -> Callable[[Dict[str, Any]], Dict[str, Any]]:
    """Return a provider that looks up an action_json by frame_index from a JSONL file.

    If no label is found for the frame, returns {'action_json': None, 'label_source': 'none'}.
    """
    labels_map = _load_labels_map(Path(labels_path))

    def provider(frame_context: Dict[str, Any]) -> Dict[str, Any]:
        idx = frame_context.get("frame_index")
        action = None
        if idx is not None:
            action = labels_map.get(int(idx))
        return {"action_json": action, "label_source": ("external" if action is not None else "none")}

    return provider


def build_smolvla_action_provider(args: argparse.Namespace) -> Callable[[Dict[str, Any]], Dict[str, Any]]:
    adapter = SmolVLAPolicyAdapter(args.model_id)
    if not adapter.load():
        raise RuntimeError(
            "SmolVLA policy could not be loaded. Install `lerobot[smolvla]` and torch first."
        )

    def provider(frame_context: Dict[str, Any]) -> Dict[str, Any]:
        frame_path = Path(args.output_root) / frame_context["image_path"]
        image = cv2.imread(str(frame_path))
        if image is None:
            raise RuntimeError(f"Failed to load frame {frame_path}")

        frame = {
            "image": image,
            "language_instruction": args.instruction,
            "target_object": args.target_object,
        }
        pred_action = adapter.select_action(frame)
        # Return only a SmolVLA annotation; do not synthesize a Brain action.
        out: Dict[str, Any] = {"action_json": None, "label_source": "smolvla", "smolvla_action": pred_action}
        if isinstance(pred_action, dict) and "confidence" in pred_action:
            out["confidence"] = pred_action["confidence"]
        return out

    return provider


def make_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description="SmolVLA episode collection pipeline")
    subparsers = parser.add_subparsers(dest="mode", required=True)

    shared = argparse.ArgumentParser(add_help=False)
    shared.add_argument("--output-root", default="data/smolvla", help="Dataset output root")
    shared.add_argument("--session-id", default=f"sess_{datetime.now(timezone.utc).strftime('%Y_%m_%d')}_a")
    shared.add_argument("--operator", default="unknown")
    shared.add_argument("--control-mode", default="teleop", choices=["teleop", "scripted", "assist"])
    shared.add_argument("--notes", default="")

    collect = subparsers.add_parser("collect", parents=[shared], help="Record a SmolVLA episode")
    collect.add_argument("--camera-index", type=int, default=0)
    collect.add_argument("--fps", type=int, default=30)
    collect.add_argument("--duration-sec", type=float, default=10.0)
    collect.add_argument("--object-class", required=True, choices=["starbucks_cup", "tumbler", "doll"])
    collect.add_argument("--rotation-deg", type=int, required=True, choices=[0, 90, 180])
    collect.add_argument("--approach", required=True, choices=["front", "side"])
    collect.add_argument("--target-object", required=False, default="")
    collect.add_argument("--labels-jsonl", default=None, help="Path to JSONL file with pre-recorded labels (frame_index -> action_json)")
    collect.add_argument("--show-preview", action="store_true", default=True)
    collect.add_argument("--no-preview", action="store_false", dest="show_preview")
    collect.add_argument("--emergency-stop", action="store_true")
    collect.add_argument("--use-smolvla", action="store_true", help="Annotate frames with SmolVLA predictions (optional)")
    collect.add_argument("--model-id", default="lerobot/smolvla_base")
    collect.add_argument("--instruction", default="Pick up the object")

    infer = subparsers.add_parser("infer", parents=[shared], help="Run a single-frame SmolVLA inference")
    infer.add_argument("--camera-index", type=int, default=0)
    infer.add_argument("--object-class", default="starbucks_cup")
    infer.add_argument("--target-object", default="starbucks_cup")
    infer.add_argument("--instruction", default="Pick up the object")
    infer.add_argument("--model-id", default="lerobot/smolvla_base")
    infer.add_argument("--source", default="mic", choices=["terminal", "mic"])

    return parser


def run_collect(args: argparse.Namespace) -> None:
    session = SessionMetadata(
        session_id=args.session_id,
        created_at=utc_now_iso(),
        operator=args.operator,
        control_mode=args.control_mode,
        notes=args.notes,
    )

    recorder = EpisodeRecorder(
        output_root=Path(args.output_root),
        session=session,
        camera_index=args.camera_index,
        fps=args.fps,
    )

    # Choose an action provider:
    # - If a labels JSONL is provided, use it (external actor like SO-ARM may produce this file).
    # - Else if --use-smolvla is set, annotate frames with SmolVLA predictions (no synthesized top-level action).
    # - Otherwise collect raw frames without action labels.
    if getattr(args, "labels_jsonl", None):
        action_provider = build_label_file_provider(args.labels_jsonl)
    elif args.use_smolvla:
        action_provider = build_smolvla_action_provider(args)
    else:
        action_provider = lambda frame_context: {"action_json": None, "label_source": "none"}

    episode_meta = recorder.record_episode(
        object_class=args.object_class,
        rotation_deg=args.rotation_deg,
        approach=args.approach,
        duration_sec=args.duration_sec,
        action_provider=action_provider,
        notes=args.notes,
        show_preview=args.show_preview,
    )

    print(json.dumps(episode_meta, ensure_ascii=False, indent=2))


def run_infer(args: argparse.Namespace) -> None:
    adapter = SmolVLAPolicyAdapter(args.model_id)
    if not adapter.load():
        raise SystemExit("SmolVLA could not be loaded. Install `lerobot[smolvla]` and torch first.")

    capture = cv2.VideoCapture(args.camera_index)
    if not capture.isOpened():
        raise SystemExit(f"Failed to open camera index {args.camera_index}")

    ok, frame = capture.read()
    capture.release()
    if not ok or frame is None:
        raise SystemExit("Failed to capture a frame")

    policy_frame = {
        "image": frame,
        "language_instruction": args.instruction,
        "target_object": args.target_object,
    }
    pred = adapter.select_action(policy_frame)
    action_json = default_action_json(
        intent="pick_place",
        target_object=args.target_object,
        reply_text=f"SmolVLA predicted an action for {args.target_object}.",
        session_id=args.session_id,
        source=args.source,
        fallback_policy="smolvla",
    )
    action_json["smolvla_action"] = pred
    print(json.dumps(action_json, ensure_ascii=False, indent=2, default=str))


def main() -> None:
    parser = make_parser()
    args = parser.parse_args()

    os.makedirs(args.output_root, exist_ok=True)

    if args.mode == "collect":
        run_collect(args)
    elif args.mode == "infer":
        run_infer(args)
    else:
        raise SystemExit(f"Unknown mode: {args.mode}")


if __name__ == "__main__":
    main()