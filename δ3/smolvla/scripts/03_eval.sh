#!/usr/bin/env bash
# =============================================================================
# 03_eval.sh — SmolVLA 평가 스크립트
#
# 사용법:
#   bash smolvla/scripts/03_eval.sh                            # stage1 기본 평가
#   CKPT=~/smolvla_checkpoints/stage1 bash .../03_eval.sh     # 체크포인트 지정
#   N_EPISODES=10 bash smolvla/scripts/03_eval.sh             # 빠른 평가
# =============================================================================

LEROBOT_DIR="${LEROBOT_DIR:-$HOME/lerobot}"
PYTHON_BIN="${PYTHON_BIN:-$HOME/env_lerobot/bin/python}"
CKPT="${CKPT:-$HOME/smolvla_checkpoints/stage1}"
POLICY_HOST="${POLICY_HOST:-localhost}"
POLICY_PORT="${POLICY_PORT:-8000}"
ROBOT_PORT="${ROBOT_PORT:-/dev/ttyUSB0}"
N_EPISODES="${N_EPISODES:-20}"
TASK="${TASK:-Pick up the cup and place it on the tray}"
OUTPUT_DIR="outputs/eval_$(date '+%Y%m%d_%H%M%S')"

echo "======================================================"
echo " SmolVLA 평가"
echo "  체크포인트: ${CKPT}"
echo "  태스크: ${TASK}"
echo "  에피소드: ${N_EPISODES}회"
echo "======================================================"

# Policy Server 헬스체크
if ! curl -sf "http://${POLICY_HOST}:${POLICY_PORT}/health" > /dev/null 2>&1; then
    echo ""
    echo "⚠ Policy Server가 실행 중이지 않습니다."
    echo "먼저 실행하세요: bash smolvla/scripts/04_serve_policy.sh"
    echo ""
    read -p "서버 직접 시작할까요? (y/N) " ans
    if [[ "$ans" == "y" ]]; then
        bash "$(dirname "$0")/04_serve_policy.sh" &
        sleep 5
    else
        exit 1
    fi
fi

source "$(dirname $PYTHON_BIN)/../bin/activate" 2>/dev/null || true
cd "$LEROBOT_DIR"

mkdir -p "$OUTPUT_DIR"

"$PYTHON_BIN" lerobot/scripts/eval_robot.py \
  --robot.type=so101_follower \
  --robot.port="${ROBOT_PORT}" \
  --policy.host="${POLICY_HOST}" \
  --policy.port="${POLICY_PORT}" \
  --task="${TASK}" \
  --eval.n_episodes="${N_EPISODES}" \
  --eval.max_steps=300 \
  --eval.reset_between_episodes=true \
  --eval.async_inference=true \
  --output_dir="${OUTPUT_DIR}" \
  2>&1 | tee "${OUTPUT_DIR}/eval.log"

echo ""
echo "======================================================"
echo " 평가 결과:"
cat "${OUTPUT_DIR}/summary.json" 2>/dev/null || echo "  결과 파일 없음"
echo ""
echo " 로그: ${OUTPUT_DIR}/eval.log"
echo "======================================================"
