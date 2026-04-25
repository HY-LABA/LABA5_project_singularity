#!/usr/bin/env bash
# =============================================================================
# 04_serve_policy.sh — SmolVLA Policy Server 실행 (Orin에서)
#
# 사용법:
#   bash smolvla/scripts/04_serve_policy.sh              # 기본 (stage1)
#   CKPT=~/smolvla_checkpoints/stage2 bash .../04_serve_policy.sh
# =============================================================================

LEROBOT_DIR="${LEROBOT_DIR:-$HOME/lerobot}"
PYTHON_BIN="${PYTHON_BIN:-$HOME/env_lerobot/bin/python}"
CKPT="${CKPT:-$HOME/smolvla_checkpoints/stage1}"
HOST="${HOST:-0.0.0.0}"
PORT="${PORT:-8000}"
DEVICE="${DEVICE:-cuda}"

echo "======================================================"
echo " SmolVLA Policy Server 시작"
echo "  체크포인트: ${CKPT}"
echo "  주소: ${HOST}:${PORT}"
echo "  디바이스: ${DEVICE}"
echo "======================================================"

if [[ ! -d "$CKPT" ]]; then
    echo "❌ 체크포인트 없음: ${CKPT}"
    echo "먼저 파인튜닝을 실행하거나 CKPT 경로를 확인하세요."
    exit 1
fi

source "$(dirname $PYTHON_BIN)/../bin/activate" 2>/dev/null || true
cd "$LEROBOT_DIR"

"$PYTHON_BIN" lerobot/scripts/serve_policy.py \
  --policy.path="${CKPT}" \
  --host="${HOST}" \
  --port="${PORT}" \
  --device="${DEVICE}"
