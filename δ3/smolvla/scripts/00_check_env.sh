#!/usr/bin/env bash
# =============================================================================
# 00_check_env.sh — SmolVLA 환경 확인 스크립트
# 사용: bash smolvla/scripts/00_check_env.sh
# =============================================================================

GREEN='\033[0;32m'
RED='\033[0;31m'
YELLOW='\033[1;33m'
BOLD='\033[1m'
RESET='\033[0m'

PASS=0
FAIL=0

check() {
    local label="$1"
    local cmd="$2"
    if eval "$cmd" &>/dev/null; then
        echo -e "  ${GREEN}✅ ${label}${RESET}"
        ((PASS++))
    else
        echo -e "  ${RED}❌ ${label}${RESET}"
        ((FAIL++))
    fi
}

echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo -e "${BOLD}  SmolVLA 환경 체크  $(date '+%Y-%m-%d %H:%M:%S')${RESET}"
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
echo ""

echo -e "${BOLD}[ Python 환경 ]${RESET}"
check "Python 3.12+" "python3 -c 'import sys; assert sys.version_info >= (3, 12)'"
check "LeRobot 설치" "python3 -c 'import lerobot'"
check "SmolVLA 모듈" "python3 -c 'from lerobot.common.policies.smolvla.modeling_smolvla import SmolVLAPolicy'"
check "PyTorch CUDA" "python3 -c 'import torch; assert torch.cuda.is_available()'"

echo ""
echo -e "${BOLD}[ 모델 ]${RESET}"
check "smolvla_base 캐시" "ls ~/.cache/huggingface/hub/models--lerobot--smolvla_base &>/dev/null"
check "HuggingFace 로그인" "huggingface-cli whoami"

echo ""
echo -e "${BOLD}[ 하드웨어 ]${RESET}"
check "SO-ARM USB 포트" "ls /dev/ttyUSB0"
check "카메라 0번" "python3 -c 'import cv2; cap=cv2.VideoCapture(0); ret,_=cap.read(); assert ret; cap.release()'"

echo ""
echo -e "${BOLD}[ 요약 ]${RESET}"
if [[ $FAIL -eq 0 ]]; then
    echo -e "  ${GREEN}${BOLD}✅ 모든 항목 통과 ($PASS/$((PASS+FAIL)))${RESET}"
    echo -e "  다음 단계: bash smolvla/scripts/01_collect_data.sh"
else
    echo -e "  ${YELLOW}⚠ $FAIL개 항목 실패. 02_setup.md 참고하여 해결하세요.${RESET}"
fi
echo -e "${BOLD}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${RESET}"
