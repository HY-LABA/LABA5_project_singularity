#!/usr/bin/env bash
# =============================================================================
# 02_finetune.sh — SmolVLA 파인튜닝
#
# 사용법:
#   bash smolvla/scripts/02_finetune.sh               # Stage 1 (base → stage1)
#   STAGE=2 bash smolvla/scripts/02_finetune.sh       # Stage 2 (stage1 → stage2)
#   STEPS=5000 bash smolvla/scripts/02_finetune.sh    # 빠른 테스트
# =============================================================================

LEROBOT_DIR="${LEROBOT_DIR:-$HOME/lerobot}"
PYTHON_BIN="${PYTHON_BIN:-$HOME/env_lerobot/bin/python}"
STAGE="${STAGE:-1}"
STEPS="${STEPS:-20000}"
BATCH_SIZE="${BATCH_SIZE:-32}"

# Stage별 설정
if [[ "$STAGE" == "1" ]]; then
    POLICY_PATH="lerobot/smolvla_base"
    DATASET_ID="BaboGaeguri/hylion_soarm_pickplace"
    OUTPUT_DIR="outputs/smolvla_hylion_stage1"
elif [[ "$STAGE" == "2" ]]; then
    POLICY_PATH="outputs/smolvla_hylion_stage1/checkpoints/step_020000"
    DATASET_ID="BaboGaeguri/hylion_bimanual_pickplace"
    OUTPUT_DIR="outputs/smolvla_hylion_stage2"
else
    echo "알 수 없는 STAGE: $STAGE (1 또는 2만 가능)"
    exit 1
fi

echo "======================================================"
echo " SmolVLA Stage ${STAGE} 파인튜닝"
echo "  기반 모델: ${POLICY_PATH}"
echo "  데이터셋: ${DATASET_ID}"
echo "  스텝: ${STEPS}"
echo "  배치크기: ${BATCH_SIZE}"
echo "  출력: ${OUTPUT_DIR}"
echo "======================================================"

# GPU 확인
"$PYTHON_BIN" -c "import torch; print(f'GPU: {torch.cuda.get_device_name(0) if torch.cuda.is_available() else \"CPU (느림)\"}')"
echo ""

source "$(dirname $PYTHON_BIN)/../bin/activate" 2>/dev/null || true
cd "$LEROBOT_DIR"

"$PYTHON_BIN" lerobot/scripts/train.py \
  --policy.path="${POLICY_PATH}" \
  --dataset.repo_id="${DATASET_ID}" \
  --batch_size="${BATCH_SIZE}" \
  --steps="${STEPS}" \
  --output_dir="${OUTPUT_DIR}" \
  --wandb.enable=false \
  --save_freq=2000 \
  --log_freq=100

EXIT_CODE=$?

echo ""
if [[ $EXIT_CODE -eq 0 ]]; then
    echo "======================================================"
    echo " ✅ 파인튜닝 완료!"
    echo " 체크포인트: ${OUTPUT_DIR}/checkpoints/"
    echo " 다음 단계: bash smolvla/scripts/03_eval.sh"
    echo "======================================================"
else
    echo "======================================================"
    echo " ❌ 파인튜닝 실패 (exit code: $EXIT_CODE)"
    echo " 로그 확인: ${OUTPUT_DIR}/train.log"
    echo "======================================================"
    exit 1
fi
