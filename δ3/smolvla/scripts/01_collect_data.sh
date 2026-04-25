#!/usr/bin/env bash
# =============================================================================
# 01_collect_data.sh — SO-ARM 101 데이터 수집
#
# 사용법:
#   bash smolvla/scripts/01_collect_data.sh
#   bash smolvla/scripts/01_collect_data.sh 100   # 100 에피소드 수집
# =============================================================================

LEROBOT_DIR="${LEROBOT_DIR:-$HOME/lerobot}"
PYTHON_BIN="${PYTHON_BIN:-$HOME/env_lerobot/bin/python}"
DATASET_ID="${DATASET_ID:-BaboGaeguri/hylion_soarm_pickplace}"
ROBOT_PORT="${ROBOT_PORT:-/dev/ttyUSB0}"
LEADER_PORT="${LEADER_PORT:-/dev/ttyUSB1}"
NUM_EPISODES="${1:-50}"
FPS=30
EPISODE_TIME=30
RESET_TIME=10

echo "======================================================"
echo " SO-ARM 101 데이터 수집"
echo "  데이터셋: ${DATASET_ID}"
echo "  에피소드 수: ${NUM_EPISODES}"
echo "  팔로워 포트: ${ROBOT_PORT}"
echo "  리더 포트: ${LEADER_PORT}"
echo "======================================================"
echo ""
echo "시작 전 체크리스트:"
echo "  1. 카메라가 작업대를 향하고 있는가?"
echo "  2. 물체(컵, 트레이)가 준비되어 있는가?"
echo "  3. 조명이 고정되어 있는가?"
echo ""
read -p "준비됐으면 Enter를 누르세요..." _

source "$(dirname $PYTHON_BIN)/../bin/activate" 2>/dev/null || true
cd "$LEROBOT_DIR"

# 리더 포트 존재 여부에 따라 텔레오퍼레이션 방식 선택
if [[ -e "$LEADER_PORT" ]]; then
    TELEOP_ARGS="--teleop.type=so101_leader --teleop.port=${LEADER_PORT}"
    echo "[수집] 리더-팔로워 모드로 수집"
else
    TELEOP_ARGS="--teleop.type=keyboard"
    echo "[수집] 키보드 모드로 수집 (리더 포트 없음)"
fi

"$PYTHON_BIN" lerobot/scripts/control_robot.py \
  --robot.type=so101_follower \
  --robot.port="${ROBOT_PORT}" \
  ${TELEOP_ARGS} \
  --control.type=record \
  --control.fps="${FPS}" \
  --control.repo_id="${DATASET_ID}" \
  --control.tags='["hylion","so101","pickplace"]' \
  --control.warmup_time_s=5 \
  --control.episode_time_s="${EPISODE_TIME}" \
  --control.reset_time_s="${RESET_TIME}" \
  --control.num_episodes="${NUM_EPISODES}" \
  --control.push_to_hub=false

echo ""
echo "======================================================"
echo " 수집 완료!"
echo " 데이터 확인: python lerobot/scripts/visualize_dataset.py --repo-id ${DATASET_ID} --episode-index 0"
echo " 다음 단계: bash smolvla/scripts/02_finetune.sh"
echo "======================================================"
