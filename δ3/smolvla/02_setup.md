# Jetson Orin LeRobot 환경 셋업

## 전제 조건

- Jetson Orin (Nano 8GB 이상 권장, AGX 최고)
- JetPack 6.x (Ubuntu 22.04 기반)
- SO-ARM 101 Pro USB 연결
- 카메라 최소 1개 (USB 웹캠 또는 RealSense)
- 인터넷 연결

---

## Step 1 — Python 환경 만들기

```bash
# Python 3.12 확인
python3 --version  # 3.12 이상이어야 함

# virtualenv 생성
python3 -m venv ~/env_lerobot
source ~/env_lerobot/bin/activate

# pip 최신화
pip install --upgrade pip
```

---

## Step 2 — LeRobot 설치 (SmolVLA 포함)

```bash
cd ~
git clone https://github.com/huggingface/lerobot.git
cd lerobot

# SmolVLA 의존성 포함 설치
pip install -e ".[smolvla]"

# 설치 확인
python -c "from lerobot.common.policies.smolvla.modeling_smolvla import SmolVLAPolicy; print('OK')"
```

> **Orin 주의**: Jetson은 aarch64 아키텍처. torch는 JetPack용 wheel 사용 권장
```bash
# JetPack 6용 PyTorch (버전에 맞게 조정)
pip install torch torchvision --index-url https://developer.download.nvidia.com/compute/redist/jp/v60
```

---

## Step 3 — SO-ARM 101 드라이버 설치

```bash
# Feetech 서보 드라이버
pip install feetech-servo-sdk

# USB 권한 설정
sudo usermod -a -G dialout $USER
sudo usermod -a -G tty $USER
# 재로그인 필요

# 포트 확인
ls /dev/ttyUSB*   # 보통 /dev/ttyUSB0

# 연결 테스트
python -c "
from lerobot.robots.so101_follower import SO101Follower
robot = SO101Follower(port='/dev/ttyUSB0')
robot.connect()
obs = robot.get_observation()
print('관절 상태:', obs)
robot.disconnect()
"
```

---

## Step 4 — 카메라 확인

```bash
# USB 카메라 인식 확인
ls /dev/video*

# OpenCV로 테스트
python -c "
import cv2
cap = cv2.VideoCapture(0)
ret, frame = cap.read()
print(f'카메라 해상도: {frame.shape}')  # (H, W, 3)이 나와야 함
cap.release()
"
```

### 카메라 권장 위치
```
  [top-down 카메라] ← 작업대 위 40~50cm, 팔 전체가 보이도록
        ↓ (선택) [wrist 카메라] ← 손목에 부착, 물체 클로즈업
```

---

## Step 5 — HuggingFace 계정 연결

```bash
# HuggingFace CLI 로그인 (모델 다운로드, 데이터 업로드에 필요)
huggingface-cli login
# → 토큰 입력 (hf.co/settings/tokens 에서 발급)

# SmolVLA base 모델 미리 다운로드 (약 1.7GB)
python -c "
from lerobot.common.policies.smolvla.modeling_smolvla import SmolVLAPolicy
policy = SmolVLAPolicy.from_pretrained('lerobot/smolvla_base')
print('모델 다운로드 완료')
"
```

---

## Step 6 — 환경 확인 스크립트

```bash
bash smolvla/scripts/00_check_env.sh
```

모든 항목이 ✅이면 다음 단계로.

---

## 설치 완료 후 파일 위치

```
~/lerobot/           ← LeRobot 코드
~/env_lerobot/       ← Python 가상환경
~/.cache/huggingface/ ← 다운로드된 모델 캐시
~/datasets/          ← 데이터 저장 위치 (Step 3에서 지정)
```
