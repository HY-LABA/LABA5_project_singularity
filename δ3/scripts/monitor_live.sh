#!/usr/bin/env bash
# 학습 실시간 모니터 — 30초마다 갱신
# 사용법: bash δ3/scripts/monitor_training.sh

while true; do
    clear
    echo "╔══════════════════════════════════════════════════════╗"
    echo "  Hylion v6 학습 모니터  $(date '+%Y-%m-%d %H:%M:%S')"
    echo "╚══════════════════════════════════════════════════════╝"

    # 현재 실행 중인 task
    TASK=$(ps aux | grep train_hylion | grep -v grep | grep -o '\-\-task [^ ]*' | awk '{print $2}')
    if [[ -z "$TASK" ]]; then
        echo ""
        echo "  ⚠️  학습 프로세스 없음"
        echo ""
        # orchestrator 살아있는지 확인
        ORC=$(ps aux | grep "run_recovery_d4\|run_optionA\|run_e_stage" | grep -v grep | awk '{print $2}')
        if [[ -n "$ORC" ]]; then
            echo "  ℹ️  Orchestrator 실행 중 (PID: $ORC) — 스테이지 전환 중일 수 있음"
        else
            echo "  🛑 Orchestrator도 없음 — 학습 완료 또는 중단됨"
        fi
    else
        echo ""
        echo "  ▶ Task: $TASK"
        echo ""

        # 최신 수치
        ITER=$(grep "Learning iteration" /tmp/hylion_recovery_d4.log 2>/dev/null | tail -1 | grep -o '[0-9]*/[0-9]*' | tr -d ' ')
        REWARD=$(grep "Mean reward:" /tmp/hylion_recovery_d4.log 2>/dev/null | tail -1 | awk '{print $NF}')
        ORIENT=$(grep "Episode_Termination/base_orientation:" /tmp/hylion_recovery_d4.log 2>/dev/null | tail -1 | awk '{print $NF}')
        ETA=$(grep "ETA:" /tmp/hylion_recovery_d4.log 2>/dev/null | tail -1 | awk '{print $NF}')

        # orientation 퍼센트 변환
        ORIENT_PCT=$(awk "BEGIN {printf \"%.1f\", ${ORIENT:-0} * 100}" 2>/dev/null)

        echo "  Iteration  : $ITER"
        echo "  Mean Reward: $REWARD  (기준: >25)"
        echo "  Orientation: ${ORIENT_PCT}%  (기준: <15%)"
        echo "  ETA        : $ETA"
        echo ""

        # 상태 판정
        ORIENT_VAL=${ORIENT:-1.0}
        REWARD_VAL=${REWARD:-0}

        echo "  ┌─ 판정 ──────────────────────────────────────┐"
        # orientation 체크
        if awk "BEGIN {exit !(${ORIENT_VAL} >= 0.30)}"; then
            echo "  │  🔴 orientation ${ORIENT_PCT}% — 심각한 붕괴"
            echo "  │     → 즉시 중단 후 이전 스테이지 롤백 필요"
        elif awk "BEGIN {exit !(${ORIENT_VAL} >= 0.15)}"; then
            echo "  │  🟠 orientation ${ORIENT_PCT}% — 기준 초과 (>15%)"
            echo "  │     → 완료 시 저장 거부됨. 추이 관찰 중"
        elif awk "BEGIN {exit !(${ORIENT_VAL} >= 0.10)}"; then
            echo "  │  🟡 orientation ${ORIENT_PCT}% — 경계선 (10~15%)"
            echo "  │     → 수렴 중. 마지막까지 지켜봐야 함"
        else
            echo "  │  ✅ orientation ${ORIENT_PCT}% — 정상"
        fi

        # reward 체크
        if awk "BEGIN {exit !(${REWARD_VAL} < 10)}"; then
            echo "  │  🔴 reward ${REWARD_VAL} — 붕괴 수준"
        elif awk "BEGIN {exit !(${REWARD_VAL} < 25)}"; then
            echo "  │  🟡 reward ${REWARD_VAL} — 수렴 중 (목표 >25)"
        else
            echo "  │  ✅ reward ${REWARD_VAL} — 정상"
        fi
        echo "  └──────────────────────────────────────────────┘"
    fi

    echo ""
    echo "  ── 체크포인트 현황 ───────────────────────────────"
    for stage in d3 d3p5 d4 d4p5 d5 e1 e2 e3 e4; do
        f="/home/laba/project_singularity/δ3/checkpoints/stage_${stage}_hylion_v6/best.pt"
        if [[ -f "$f" ]]; then
            T=$(ls -l "$f" | awk '{print $6, $7, $8}')
            echo "    ✅ stage_${stage}: $T"
        else
            echo "    ⬜ stage_${stage}: 없음"
        fi
    done

    echo ""
    echo "  [Ctrl+C 로 종료 | 30초마다 갱신]"
    sleep 30
done
