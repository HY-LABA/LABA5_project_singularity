#!/usr/bin/env bash
# =============================================================================
# launch.sh — 학습 시작 + 실시간 모니터 자동 오픈
#
# 사용법:
#   bash δ3/scripts/launch.sh optionA              # Option A (D1→D5) 처음부터
#   bash δ3/scripts/launch.sh optionA D3           # D3 스테이지부터 재개
#   bash δ3/scripts/launch.sh stageE               # Stage E (E1→E4) 처음부터
#   bash δ3/scripts/launch.sh stageE E2            # E2 스테이지부터 재개
#   bash δ3/scripts/launch.sh monitor              # 모니터만 열기 (학습 없이)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MONITOR_SH="${SCRIPT_DIR}/monitor.sh"
OPTION_A_SH="${SCRIPT_DIR}/run_optionA_training.sh"
STAGE_E_SH="${SCRIPT_DIR}/run_e_stages_training.sh"
ORCH_LOG_A="/tmp/hylion_optionA_orchestrator.log"
ORCH_LOG_E="/tmp/hylion_stageE_orchestrator.log"
TMUX_SESSION="hylion_train"

MODE="${1:-optionA}"
START_STAGE="${2:-}"

# ── tmux 세션 준비 ─────────────────────────────────────────────────────────────
tmux new-session -d -s "$TMUX_SESSION" -x 220 -y 50 2>/dev/null || true

case "$MODE" in

  # ── Option A 학습 (D 스테이지) ──────────────────────────────────────────────
  optionA|a|A)
    echo "[launch] Option A 학습 시작 (${START_STAGE:-D1}부터)"

    # 기존 학습 창이 있으면 종료
    tmux kill-window -t "${TMUX_SESSION}:train" 2>/dev/null || true

    # 학습 창 (window 0 이름 변경)
    TRAIN_CMD="cd /home/laba/project_singularity"
    if [[ -n "$START_STAGE" ]]; then
      TRAIN_CMD+=" && START_STAGE=${START_STAGE} bash ${OPTION_A_SH} 2>&1 | tee ${ORCH_LOG_A}"
    else
      TRAIN_CMD+=" && bash ${OPTION_A_SH} 2>&1 | tee ${ORCH_LOG_A}"
    fi

    tmux new-window -t "${TMUX_SESSION}" -n "train" "${TRAIN_CMD}"

    # 모니터 창
    tmux kill-window -t "${TMUX_SESSION}:monitor" 2>/dev/null || true
    sleep 2  # 학습 프로세스 시작 대기
    tmux new-window -t "${TMUX_SESSION}" -n "monitor" "bash ${MONITOR_SH} 5"

    # 모니터 창으로 포커스
    tmux select-window -t "${TMUX_SESSION}:monitor"

    echo ""
    echo "  tmux 세션: ${TMUX_SESSION}"
    echo "  ├─ train   : Option A 학습 (로그: ${ORCH_LOG_A})"
    echo "  └─ monitor : 실시간 모니터 (5초 갱신)"
    echo ""
    echo "  접속: tmux attach -t ${TMUX_SESSION}"
    echo "  나가기: Ctrl+B, D"
    ;;

  # ── Stage E 학습 ────────────────────────────────────────────────────────────
  stageE|e|E)
    echo "[launch] Stage E 학습 시작 (${START_STAGE:-E1}부터)"

    tmux kill-window -t "${TMUX_SESSION}:train" 2>/dev/null || true

    TRAIN_CMD="cd /home/laba/project_singularity"
    if [[ -n "$START_STAGE" ]]; then
      TRAIN_CMD+=" && START_STAGE=${START_STAGE} bash ${STAGE_E_SH} 2>&1 | tee ${ORCH_LOG_E}"
    else
      TRAIN_CMD+=" && bash ${STAGE_E_SH} 2>&1 | tee ${ORCH_LOG_E}"
    fi

    tmux new-window -t "${TMUX_SESSION}" -n "train" "${TRAIN_CMD}"

    tmux kill-window -t "${TMUX_SESSION}:monitor" 2>/dev/null || true
    sleep 2
    tmux new-window -t "${TMUX_SESSION}" -n "monitor" "bash ${MONITOR_SH} 5"
    tmux select-window -t "${TMUX_SESSION}:monitor"

    echo ""
    echo "  tmux 세션: ${TMUX_SESSION}"
    echo "  ├─ train   : Stage E 학습 (로그: ${ORCH_LOG_E})"
    echo "  └─ monitor : 실시간 모니터 (5초 갱신)"
    echo ""
    echo "  접속: tmux attach -t ${TMUX_SESSION}"
    echo "  나가기: Ctrl+B, D"
    ;;

  # ── 모니터만 ────────────────────────────────────────────────────────────────
  monitor|m)
    echo "[launch] 모니터 창 오픈"
    tmux kill-window -t "${TMUX_SESSION}:monitor" 2>/dev/null || true
    tmux new-window -t "${TMUX_SESSION}" -n "monitor" "bash ${MONITOR_SH} 5"
    tmux select-window -t "${TMUX_SESSION}:monitor"
    echo "  나가기: Ctrl+B, D  (학습은 계속 실행됨)"
    exec tmux attach -t "${TMUX_SESSION}:monitor"
    ;;

  *)
    echo "사용법:"
    echo "  bash δ3/scripts/launch.sh optionA [START_STAGE]"
    echo "  bash δ3/scripts/launch.sh stageE  [START_STAGE]"
    echo "  bash δ3/scripts/launch.sh monitor"
    exit 1
    ;;
esac
