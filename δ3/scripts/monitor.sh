#!/usr/bin/env bash
# =============================================================================
# monitor.sh — Hylion v6 실시간 학습 모니터
#
# 사용법:
#   bash δ3/scripts/monitor.sh            # 자동 감지, 5초 갱신
#   bash δ3/scripts/monitor.sh 2          # 2초 갱신
#   bash δ3/scripts/monitor.sh /tmp/hylion_v6_stageD3.log 3
#
# 종료: Ctrl+C
# =============================================================================

INTERVAL="${1:-5}"
EXPLICIT_LOG="${2:-}"

# ANSI 색상
RED='\033[0;31m'
YELLOW='\033[1;33m'
GREEN='\033[0;32m'
CYAN='\033[0;36m'
BLUE='\033[0;34m'
BOLD='\033[1m'
DIM='\033[2m'
RESET='\033[0m'

# 임계값
ORIENT_WARN=0.15
ORIENT_CRIT=0.30
REWARD_CRIT=10.0

# ── 자동 로그 감지 ─────────────────────────────────────────────────────────────
auto_detect_log() {
    # 실행 중인 학습 프로세스에서 task 추출
    local task
    task=$(ps aux | grep 'train_hylion_physx_BG.py' | grep -v grep | \
           grep -oP '(?<=--task )\S+' | head -1)

    if [[ -z "$task" ]]; then
        # 가장 최근에 수정된 /tmp/hylion_*.log 반환
        ls -t /tmp/hylion_v6_stage*.log 2>/dev/null | head -1
        return
    fi

    # task 이름 → 로그 파일 매핑
    # e.g. Velocity-Hylion-BG-D3-v0   → /tmp/hylion_v6_stageD3.log
    #      Velocity-Hylion-BG-D4p5-v0 → /tmp/hylion_v6_stageD4_5.log
    local stage
    stage=$(echo "$task" | grep -oP '(?<=BG-)[\w\.]+(?=-v0)')
    # p 를 _ 로 치환 (D4p5 → D4_5, D2p5 → D2_5 등)
    stage=$(echo "$stage" | sed 's/p/_/g')
    echo "/tmp/hylion_v6_stage${stage}.log"
}

# ── 학습 진행 상태 파싱 ────────────────────────────────────────────────────────
parse_log() {
    local logfile="$1"

    # 마지막 완성 iteration 블록 파싱
    LAST_ITER_LINE=$(grep "Learning iteration" "$logfile" 2>/dev/null | tail -1)
    LAST_VLOSS=$(grep "Mean value loss:"   "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_SLOSS=$(grep "Mean surrogate loss:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_REWARD=$(grep "Mean reward:"      "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_EPLEN=$(grep "Mean episode length:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_STD=$(grep "Mean action std:"    "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_AIR=$(grep "Episode_Reward/feet_air_time:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_ERRXY=$(grep "error_vel_xy:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_ORIENT=$(grep "Episode_Termination/base_orientation:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_ITER_TIME=$(grep "Iteration time:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')
    LAST_ETA=$(grep "ETA:" "$logfile" 2>/dev/null | tail -1 | awk '{print $NF}')

    # 현재 / 최대 iteration
    CUR_ITER=$(echo "$LAST_ITER_LINE" | grep -oP '\d+(?=/)' | head -1)
    MAX_ITER=$(echo "$LAST_ITER_LINE" | grep -oP '(?<=/)\d+' | head -1)
}

# ── 컬러 값 출력 헬퍼 ─────────────────────────────────────────────────────────
colored_orient() {
    local v="$1"
    local pct
    pct=$(awk "BEGIN {printf \"%.2f\", $v * 100}" 2>/dev/null)
    if awk "BEGIN {exit !($v > $ORIENT_CRIT)}"; then
        echo -e "${RED}${BOLD}${pct}%${RESET}"
    elif awk "BEGIN {exit !($v > $ORIENT_WARN)}"; then
        echo -e "${YELLOW}${pct}%${RESET}"
    else
        echo -e "${GREEN}${pct}%${RESET}"
    fi
}

colored_reward() {
    local v="$1"
    if awk "BEGIN {exit !($v > $REWARD_CRIT)}"; then
        echo -e "${GREEN}${BOLD}${v}${RESET}"
    elif awk "BEGIN {exit !($v > 0)}"; then
        echo -e "${YELLOW}${v}${RESET}"
    else
        echo -e "${RED}${v}${RESET}"
    fi
}

# ── 메인 루프 ─────────────────────────────────────────────────────────────────
while true; do
    clear

    # 로그 파일 결정
    if [[ -n "$EXPLICIT_LOG" ]]; then
        LOG_FILE="$EXPLICIT_LOG"
    else
        LOG_FILE=$(auto_detect_log)
    fi

    # 헤더
    echo -e "${BOLD}╔══════════════════════════════════════════════════════════╗${RESET}"
    echo -e "${BOLD}║   Hylion v6 학습 모니터       $(date '+%Y-%m-%d %H:%M:%S')   ║${RESET}"
    echo -e "${BOLD}╚══════════════════════════════════════════════════════════╝${RESET}"
    echo ""

    # ── 프로세스 상태 ──────────────────────────────────────────────────────────
    echo -e "  ${BOLD}[ 프로세스 ]${RESET}"
    PROC_LINE=$(ps aux | grep 'train_hylion_physx_BG.py' | grep -v grep | head -1)
    if [[ -n "$PROC_LINE" ]]; then
        PROC_TASK=$(echo "$PROC_LINE" | grep -oP '(?<=--task )\S+')
        PROC_CKPT=$(echo "$PROC_LINE" | grep -oP '(?<=--pretrained_checkpoint )\S+' | xargs basename 2>/dev/null)
        PROC_PID=$(echo "$PROC_LINE" | awk '{print $2}')
        PROC_CPU=$(echo "$PROC_LINE" | awk '{print $3}')
        PROC_MEM=$(echo "$PROC_LINE" | awk '{print $4}')
        echo -e "  ${GREEN}● 실행 중${RESET}  PID=${PROC_PID}  CPU=${PROC_CPU}%  MEM=${PROC_MEM}%"
        echo -e "  Task: ${CYAN}${BOLD}${PROC_TASK}${RESET}"
        echo -e "  Checkpoint: ${DIM}${PROC_CKPT}${RESET}"
    else
        echo -e "  ${RED}● 학습 프로세스 없음${RESET}"
    fi

    # tmux 세션 상태
    if tmux has-session -t hylion_train 2>/dev/null; then
        echo -e "  tmux: ${GREEN}hylion_train 활성${RESET}"
    fi
    echo ""

    # ── 로그 파일 ──────────────────────────────────────────────────────────────
    echo -e "  ${BOLD}[ 로그 ]${RESET}"
    if [[ -z "$LOG_FILE" ]]; then
        echo -e "  ${RED}로그 파일을 찾을 수 없음${RESET}"
        echo ""
        echo -e "  ${DIM}갱신 주기: ${INTERVAL}초 | 종료: Ctrl+C${RESET}"
        sleep "$INTERVAL"
        continue
    fi

    if [[ ! -f "$LOG_FILE" ]]; then
        echo -e "  ${YELLOW}대기 중: ${LOG_FILE}${RESET}"
        echo ""
        echo -e "  ${DIM}갱신 주기: ${INTERVAL}초 | 종료: Ctrl+C${RESET}"
        sleep "$INTERVAL"
        continue
    fi

    echo -e "  ${DIM}${LOG_FILE}${RESET}"
    LOG_LINES=$(wc -l < "$LOG_FILE")
    LOG_SIZE=$(du -sh "$LOG_FILE" 2>/dev/null | awk '{print $1}')
    echo -e "  ${LOG_LINES} 줄 / ${LOG_SIZE}"
    echo ""

    # ── 학습 지표 파싱 ─────────────────────────────────────────────────────────
    parse_log "$LOG_FILE"

    if [[ -z "$CUR_ITER" ]]; then
        echo -e "  ${YELLOW}데이터 로딩 중 (아직 첫 iteration 미완료)...${RESET}"
        echo ""
        echo -e "  ${DIM}갱신 주기: ${INTERVAL}초 | 종료: Ctrl+C${RESET}"
        sleep "$INTERVAL"
        continue
    fi

    # 진행률 바
    if [[ -n "$MAX_ITER" && "$MAX_ITER" -gt 0 ]]; then
        PCT=$(awk "BEGIN {printf \"%.1f\", $CUR_ITER / $MAX_ITER * 100}")
        FILLED=$(awk "BEGIN {printf \"%d\", $CUR_ITER / $MAX_ITER * 40}")
        BAR=""
        for ((i=0; i<FILLED; i++));    do BAR+="█"; done
        for ((i=FILLED; i<40; i++));   do BAR+="░"; done
    else
        PCT="?"
        BAR="????????????????????????????????????????"
    fi

    echo -e "  ${BOLD}[ 진행률 ]${RESET}"
    echo -e "  ${CYAN}[${BAR}]${RESET} ${PCT}%"
    echo -e "  ${CUR_ITER} / ${MAX_ITER} iteration  |  iter 시간: ${LAST_ITER_TIME}  |  ETA: ${BOLD}${LAST_ETA}${RESET}"
    echo ""

    # 핵심 지표
    echo -e "  ${BOLD}[ 핵심 지표 ]${RESET}"
    R_COLORED=$(colored_reward "${LAST_REWARD:-0}")
    O_COLORED=$(colored_orient "${LAST_ORIENT:-1}")

    printf "  %-22s %s\n" "평균 보상" "$(echo -e "$R_COLORED")"
    printf "  %-22s %s\n" "orientation 종료율" "$(echo -e "$O_COLORED")  (정상: 15% 미만)"
    printf "  %-22s %s\n" "에피소드 길이" "${LAST_EPLEN:-?} steps"
    printf "  %-22s %s\n" "action std" "${LAST_STD:-?}"
    printf "  %-22s %s\n" "feet air time" "${LAST_AIR:-?}"
    printf "  %-22s %s\n" "vel error XY" "${LAST_ERRXY:-?}"
    printf "  %-22s %s\n" "value loss" "${LAST_VLOSS:-?}"
    printf "  %-22s %s\n" "surrogate loss" "${LAST_SLOSS:-?}"
    echo ""

    # 상태 판단
    echo -e "  ${BOLD}[ 상태 ]${RESET}"
    ORIENT_VAL="${LAST_ORIENT:-1}"
    if awk "BEGIN {exit !($ORIENT_VAL > $ORIENT_CRIT)}"; then
        echo -e "  ${RED}${BOLD}🚨 즉시 중단 검토  (orientation > 30%)${RESET}"
    elif awk "BEGIN {exit !($ORIENT_VAL > $ORIENT_WARN)}"; then
        echo -e "  ${YELLOW}⚠  주의 필요  (orientation > 15%)${RESET}"
    else
        echo -e "  ${GREEN}✅ 정상 수렴 중${RESET}"
    fi
    echo ""

    # 최근 5 iter 추세 (빠른 tail 파싱)
    echo -e "  ${BOLD}[ 최근 5 iteration 추세 ]${RESET}"
    printf "  ${DIM}%-8s  %-9s  %-10s  %-8s${RESET}\n" "iter" "reward" "orient" "eplen"
    echo -e "  ${DIM}────────  ─────────  ──────────  ────────${RESET}"

    # 연속 블록 기준: iter마다 reward/orient/eplen 줄이 나타남
    # awk로 마지막 5 iteration 블록 추출
    awk '
    /Learning iteration/ { match($0, /([0-9]+)\/([0-9]+)/, a); iter=a[1] }
    /Mean reward:/       { reward=$NF }
    /Episode_Termination\/base_orientation:/ { orient=$NF }
    /Mean episode length:/ { eplen=$NF; print iter, reward, orient, eplen }
    ' "$LOG_FILE" 2>/dev/null | tail -5 | while read -r it rw or el; do
        # 색상 적용
        if awk "BEGIN {exit !($or > $ORIENT_CRIT)}"; then oc=$RED
        elif awk "BEGIN {exit !($or > $ORIENT_WARN)}"; then oc=$YELLOW
        else oc=$GREEN; fi
        if awk "BEGIN {exit !($rw > $REWARD_CRIT)}"; then rc=$GREEN
        elif awk "BEGIN {exit !($rw > 0)}"; then rc=$YELLOW
        else rc=$RED; fi
        pct=$(awk "BEGIN {printf \"%.2f%%\", $or * 100}")
        printf "  %-8s  ${rc}%-9s${RESET}  ${oc}%-10s${RESET}  %-8s\n" "$it" "$rw" "$pct" "$el"
    done

    echo ""
    echo -e "  ${DIM}갱신 주기: ${INTERVAL}초 | 종료: Ctrl+C${RESET}"
    echo -e "${BOLD}══════════════════════════════════════════════════════════════${RESET}"

    sleep "$INTERVAL"
done
