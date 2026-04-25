#!/usr/bin/env bash
# =============================================================================
# run_recovery_d4_training.sh
# D4 붕괴 복구 — D3 best.pt 기준으로 재시작
#
# 경로: D3.5(±4N) → D4(±5N 재도전) → D4.5(±7N) → D5(±10N)
#
# [핵심 변경] 안전 저장:
#   orientation >= 15% 이면 best.pt 저장 안 하고 즉시 경고 후 중단
#   → 나쁜 체크포인트가 다음 스테이지로 전파되는 것을 원천 차단
#
# 사용법:
#   tmux send-keys -t hylion_train "
#     cd /home/laba/project_singularity && \
#     nohup bash δ3/scripts/run_recovery_d4_training.sh \
#       > /tmp/hylion_recovery_d4.log 2>&1 &" Enter
#
# 특정 스테이지부터 재개:
#   START_STAGE=D4 bash .../run_recovery_d4_training.sh
# =============================================================================

set -euo pipefail

BHL_DIR="/home/laba/Berkeley-Humanoid-Lite/scripts/rsl_rl"
TRAIN_SCRIPT="/home/laba/project_singularity/δ3/scripts/train_hylion_physx_BG.py"
PYTHON_BIN="/home/laba/env_isaaclab/bin/python"
CKPT_DIR="/home/laba/project_singularity/δ3/checkpoints"
LOG_DIR="/tmp"

START_STAGE="${START_STAGE:-D3.5}"

# ── 체크포인트 — D3 best.pt가 유일한 신뢰 시작점
D3p5_CKPT="${D3p5_CKPT:-${CKPT_DIR}/stage_d3_hylion_v6/best.pt}"
D3p7_CKPT="${D3p7_CKPT:-${CKPT_DIR}/stage_d3p5_hylion_v6/best.pt}"
D4_CKPT="${D4_CKPT:-${CKPT_DIR}/stage_d3p7_hylion_v6/best.pt}"
D4p5_CKPT="${D4p5_CKPT:-${CKPT_DIR}/stage_d4_hylion_v6/best.pt}"
D5_CKPT="${D5_CKPT:-${CKPT_DIR}/stage_d4p5_hylion_v6/best.pt}"

# ── 성공 기준 — 15% 초과 시 저장 거부
SUCCESS_ORIENTATION_THRESHOLD="0.15"
COMMON_ARGS="--num_envs 4096 --headless"

log() { echo "[$(date '+%F %T')] $*" | tee -a /tmp/hylion_recovery_d4.log; }

check_ckpt() {
    if [[ ! -f "$1" ]]; then
        log "❌ ERROR: 체크포인트 없음: $1"
        log "   이전 스테이지가 성공하지 못했거나 경로 오류입니다."
        exit 1
    fi
}

find_latest_ckpt() {
    local proj_logs="/home/laba/project_singularity/logs/rsl_rl/hylion"
    local bhl_logs="/home/laba/Berkeley-Humanoid-Lite/scripts/rsl_rl/logs/rsl_rl/hylion"
    # 두 경로 중 더 최신 것 사용
    local latest_dir
    latest_dir=$(ls -dt "${proj_logs}"/2026-*/ "${bhl_logs}"/2026-*/ 2>/dev/null | head -1)
    [[ -z "$latest_dir" ]] && echo "" && return
    ls "${latest_dir}"model_*.pt 2>/dev/null | sort -V | tail -1
}

# ── 핵심: 안전 저장 함수
# orientation >= 15% 이면 best.pt 저장 않고 중단
safe_save() {
    local stage="$1"
    local logfile="$2"
    local out_ckpt_dir="$3"

    local avg
    avg=$(grep "Episode_Termination/base_orientation:" "$logfile" 2>/dev/null | \
          tail -50 | awk '{sum+=$NF; cnt++} END {if(cnt>0) printf "%.4f", sum/cnt; else print "1.0"}')
    local reward_avg
    reward_avg=$(grep "Mean reward:" "$logfile" 2>/dev/null | \
          tail -50 | awk '{sum+=$NF; cnt++} END {if(cnt>0) printf "%.2f", sum/cnt; else print "0"}')

    log "────────────────────────────────────────"
    log "  [${stage}] 수렴 판정"
    log "  orientation (last 50iter avg): ${avg}  (기준: < ${SUCCESS_ORIENTATION_THRESHOLD})"
    log "  mean reward  (last 50iter avg): ${reward_avg}  (기준: > 25)"
    log "────────────────────────────────────────"

    # orientation 초과 시 → 저장 거부
    if awk "BEGIN {exit !(${avg} >= ${SUCCESS_ORIENTATION_THRESHOLD})}"; then
        log "🚨 [${stage}] 저장 거부 — orientation ${avg} >= ${SUCCESS_ORIENTATION_THRESHOLD}"
        log "   best.pt를 저장하지 않습니다. 다음 스테이지 진입 차단."
        log "   ▶ 대응:"
        log "     1) 이 스테이지를 더 낮은 외력으로 재분할하거나"
        log "     2) 이전 스테이지 best.pt로 롤백하세요."
        log "   ▶ 재시작 예시:"
        log "     START_STAGE=${stage} bash $0"
        return 1  # 실패 반환 → orchestrator가 exit
    fi

    # reward 미달 시 → 경고만 하고 저장은 허용 (orientation이 OK면)
    if awk "BEGIN {exit !(${reward_avg} < 25)}"; then
        log "⚠️  [${stage}] reward ${reward_avg} < 25 — 수렴 불완전하지만 orientation OK → 저장 허용"
    fi

    local result_ckpt
    result_ckpt=$(find_latest_ckpt)
    if [[ -z "$result_ckpt" ]]; then
        log "❌ ERROR: 체크포인트 파일을 찾을 수 없음"
        return 1
    fi

    mkdir -p "$out_ckpt_dir"
    cp "$result_ckpt" "${out_ckpt_dir}/best.pt"
    log "✅ [${stage}] best.pt 저장 완료: ${out_ckpt_dir}/best.pt"
    log "   (원본: ${result_ckpt})"
    return 0
}

run_stage() {
    local stage="$1"
    local task="$2"
    local ckpt="$3"
    local logfile="$4"
    local out_ckpt_dir="$5"
    shift 5
    local extra_env_vars=("$@")

    log "======================================================"
    log "▶ Stage ${stage} 학습 시작"
    log "  Task:   ${task}"
    log "  Resume: ${ckpt}"
    log "======================================================"

    check_ckpt "$ckpt"
    mkdir -p "$out_ckpt_dir"

    cd "$BHL_DIR"
    source /home/laba/env_isaaclab/bin/activate
    unset PYTHONPATH || true
    unset PYTHONHOME || true

    for ev in "${extra_env_vars[@]:-}"; do
        [[ -n "${ev:-}" ]] && export "$ev"
    done

    PYTHONUNBUFFERED=1 LD_PRELOAD="/lib/aarch64-linux-gnu/libgomp.so.1" \
        "$PYTHON_BIN" "$TRAIN_SCRIPT" \
        $COMMON_ARGS \
        --task "$task" \
        --pretrained_checkpoint "$ckpt" \
        2>&1 | tee "$logfile"

    for ev in "${extra_env_vars[@]:-}"; do
        [[ -n "${ev:-}" ]] && unset "${ev%%=*}" || true
    done

    # 안전 저장 — 실패 시 전체 orchestrator 중단
    if ! safe_save "$stage" "$logfile" "$out_ckpt_dir"; then
        log "🛑 Orchestrator 중단 — ${stage} 수렴 실패로 이후 스테이지 진입 차단"
        exit 2
    fi
}

STAGES=("D3.5" "D3.7" "D4" "D4.5" "D5")
stage_should_run() {
    local started=false
    for s in "${STAGES[@]}"; do
        [[ "$s" == "$START_STAGE" ]] && started=true
        [[ "$s" == "$1" && "$started" == true ]] && return 0
    done
    return 1
}

log "======================================================"
log "D4 복구 Training 시작"
log "  시작 스테이지: ${START_STAGE}"
log "  베이스: stage_d3_hylion_v6/best.pt (orientation 4.8%) ✅"
log "  경로: ±4N → ±4.5N → ±5N → ±7N → ±10N"
log "  [안전 저장 활성화] orientation >= 15% 시 저장 거부 + 즉시 중단"
log "======================================================"

# Stage D3.5: ±4N (D3→D4 갭 완충)
if stage_should_run "D3.5"; then
    run_stage "D3.5" \
        "Velocity-Hylion-BG-D3p5-v0" \
        "$D3p5_CKPT" \
        "${LOG_DIR}/hylion_v6_stageD3p5.log" \
        "${CKPT_DIR}/stage_d3p5_hylion_v6" \
        "HYLION_ENABLE_PERTURBATION=1" \
        "HYLION_BASE_MASS_ADD_KG=0.5" \
        "HYLION_PERTURB_FORCE=4.0" \
        "HYLION_PERTURB_TORQUE=1.2" \
        "HYLION_MAX_LIN_VEL_X=0.57" \
        "HYLION_STANDING_RATIO=0.04"
fi

# Stage D3.7: ±4.5N (D3.5→D4 갭 추가 완충 — 2026-04-24 삽입)
if stage_should_run "D3.7"; then
    run_stage "D3.7" \
        "Velocity-Hylion-BG-D3p7-v0" \
        "$D3p7_CKPT" \
        "${LOG_DIR}/hylion_v6_stageD3p7.log" \
        "${CKPT_DIR}/stage_d3p7_hylion_v6" \
        "HYLION_ENABLE_PERTURBATION=1" \
        "HYLION_BASE_MASS_ADD_KG=0.5" \
        "HYLION_PERTURB_FORCE=4.5" \
        "HYLION_PERTURB_TORQUE=1.35" \
        "HYLION_MAX_LIN_VEL_X=0.58" \
        "HYLION_STANDING_RATIO=0.045"
fi

# Stage D4: ±5N 재도전
if stage_should_run "D4"; then
    run_stage "D4" \
        "Velocity-Hylion-BG-D4-v0" \
        "$D4_CKPT" \
        "${LOG_DIR}/hylion_v6_stageD4_retry.log" \
        "${CKPT_DIR}/stage_d4_hylion_v6" \
        "HYLION_ENABLE_PERTURBATION=1" \
        "HYLION_BASE_MASS_ADD_KG=1.0" \
        "HYLION_PERTURB_FORCE=5.0" \
        "HYLION_PERTURB_TORQUE=1.5" \
        "HYLION_MAX_LIN_VEL_X=0.6" \
        "HYLION_STANDING_RATIO=0.05"
fi

# Stage D4.5: ±7N
if stage_should_run "D4.5"; then
    run_stage "D4.5" \
        "Velocity-Hylion-BG-D4p5-v0" \
        "$D4p5_CKPT" \
        "${LOG_DIR}/hylion_v6_stageD4p5_retry.log" \
        "${CKPT_DIR}/stage_d4p5_hylion_v6" \
        "HYLION_ENABLE_PERTURBATION=1" \
        "HYLION_BASE_MASS_ADD_KG=1.0" \
        "HYLION_PERTURB_FORCE=7.0" \
        "HYLION_PERTURB_TORQUE=2.2" \
        "HYLION_MAX_LIN_VEL_X=0.65" \
        "HYLION_STANDING_RATIO=0.07"
fi

# Stage D5: ±10N
if stage_should_run "D5"; then
    run_stage "D5" \
        "Velocity-Hylion-BG-D5-v0" \
        "$D5_CKPT" \
        "${LOG_DIR}/hylion_v6_stageD5_retry.log" \
        "${CKPT_DIR}/stage_d5_hylion_v6" \
        "HYLION_ENABLE_PERTURBATION=1" \
        "HYLION_BASE_MASS_ADD_KG=1.5" \
        "HYLION_PERTURB_FORCE=10.0" \
        "HYLION_PERTURB_TORQUE=3.0" \
        "HYLION_MAX_LIN_VEL_X=0.7" \
        "HYLION_STANDING_RATIO=0.10"
fi

log "======================================================"
log "D4 복구 Training 전체 완료! 🎉"
log "최종: ${CKPT_DIR}/stage_d5_hylion_v6/best.pt"
log "======================================================"
