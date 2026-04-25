# Hylion Brain ↔ SmolVLA 연동

## 전체 흐름

```
사용자 말
  ↓
Hylion Brain (LLM, ε1/)
  ↓ JSON action schema
SmolVLA Executor Node (ε1/hylion_ws/apps/executors/smolvla/)
  ↓ HTTP request (관절 상태 + 카메라)
SmolVLA Policy Server (Orin, port 8000)
  ↓ Action Chunk [N × 7]
SO-ARM 101 Controller
  ↓
실제 팔 움직임
```

---

## Brain이 생성하는 JSON 형식 (기존 스키마 기반)

`ε1/hylion_ws/HYlio_JSON_Action_Schema (v1.0).json` 기준:

```json
{
  "action_id": "uuid-...",
  "intent": "pick_place",
  "so_arm_control": {
    "enabled": true,
    "task_instruction": "Pick up the cup and place it on the tray",
    "policy_server": "http://localhost:8000",
    "timeout_s": 30
  }
}
```

---

## SmolVLA Executor Node 구현

파일 위치: `ε1/hylion_ws/apps/executors/smolvla/smolvla_node.py`

```python
"""
SmolVLA Executor Node
Brain으로부터 JSON을 받아 Policy Server를 호출하고 SO-ARM을 움직인다.
"""
import asyncio
import json
import requests
import numpy as np


class SmolVLAExecutor:
    def __init__(self, policy_host="localhost", policy_port=8000, robot_port="/dev/ttyUSB0"):
        self.policy_url = f"http://{policy_host}:{policy_port}"
        self.robot_port = robot_port
        self.robot = None

    def connect(self):
        from lerobot.robots.so101_follower import SO101Follower
        self.robot = SO101Follower(port=self.robot_port)
        self.robot.connect()
        print(f"[SmolVLA] SO-ARM 연결됨: {self.robot_port}")

    def disconnect(self):
        if self.robot:
            self.robot.disconnect()

    def execute(self, task_instruction: str, timeout_s: float = 30) -> dict:
        """Brain JSON의 task_instruction을 받아 실행"""
        print(f"[SmolVLA] 태스크 시작: {task_instruction}")

        # 1. Policy Server 헬스체크
        try:
            resp = requests.get(f"{self.policy_url}/health", timeout=2)
            assert resp.json()["status"] == "ok"
        except Exception as e:
            return {"success": False, "error": f"Policy server 연결 실패: {e}"}

        # 2. 비동기 추론 루프
        steps = 0
        max_steps = int(timeout_s * 30)  # 30fps 기준

        while steps < max_steps:
            # 현재 관절 상태 + 카메라 이미지 수집
            obs = self.robot.get_observation()
            images = self._capture_cameras()

            # Policy Server에 추론 요청
            payload = {
                "observation": {
                    "joints": obs["joint_positions"].tolist(),
                    "images": images,
                    "task": task_instruction
                }
            }
            resp = requests.post(f"{self.policy_url}/act", json=payload, timeout=5)
            action_chunk = np.array(resp.json()["actions"])  # [N, 7]

            # Action Chunk 실행
            for action in action_chunk:
                self.robot.send_action({"joint_positions": action[:6], "gripper": action[6]})
                steps += 1

                # 성공 판단 (gripper 닫힌 채로 특정 위치 도달)
                if self._check_success(obs, task_instruction):
                    print(f"[SmolVLA] 성공! {steps} 스텝")
                    return {"success": True, "steps": steps}

        print(f"[SmolVLA] 타임아웃 ({timeout_s}s)")
        return {"success": False, "error": "timeout"}

    def _capture_cameras(self) -> list:
        """카메라 이미지 캡처 (base64 인코딩)"""
        import cv2, base64
        images = []
        for cam_id in [0, 1]:  # top, wrist
            cap = cv2.VideoCapture(cam_id)
            ret, frame = cap.read()
            cap.release()
            if ret:
                frame = cv2.resize(frame, (512, 512))
                _, buf = cv2.imencode(".jpg", frame)
                images.append(base64.b64encode(buf).decode())
        return images

    def _check_success(self, obs, task: str) -> bool:
        """간단한 성공 판단 (태스크별로 커스터마이즈 필요)"""
        # TODO: 태스크별 성공 조건 정의
        return False


# Brain으로부터 JSON 수신 시 호출
def handle_brain_action(action_json: dict) -> dict:
    if not action_json.get("so_arm_control", {}).get("enabled"):
        return {"skipped": True}

    ctrl = action_json["so_arm_control"]
    executor = SmolVLAExecutor(
        policy_host=ctrl.get("policy_server", "localhost:8000").split(":")[0],
        policy_port=int(ctrl.get("policy_server", "localhost:8000").split(":")[-1])
    )
    executor.connect()
    result = executor.execute(ctrl["task_instruction"], ctrl.get("timeout_s", 30))
    executor.disconnect()
    return result
```

---

## 연동 테스트

```bash
# Policy Server 먼저 실행 (별도 터미널)
bash smolvla/scripts/04_serve_policy.sh

# Brain 없이 직접 테스트
python -c "
from ε1.hylion_ws.apps.executors.smolvla.smolvla_node import SmolVLAExecutor
ex = SmolVLAExecutor()
ex.connect()
result = ex.execute('Pick up the cup and place it on the tray')
print(result)
ex.disconnect()
"
```

---

## 주의사항

- Policy Server는 Orin 부팅 시 자동 시작되도록 systemd service 등록 권장
- Brain이 `so_arm_control.enabled=false`면 SmolVLA는 실행되지 않음 (보행 중에는 false)
- 팔 동작 중에는 BHL 보행 명령 일시 정지 (충돌 방지)
