# SmolVLA 전체 워크플로우 — Step by Step

## 한눈에 보기

```
[지금]         [W-6]          [W-7]          [W-8]         [발표]
  │              │              │              │               │
  ▼              ▼              ▼              ▼               ▼
환경 셋업  →  데이터 수집  →  파인튜닝  →  평가+개선  →  Brain 연동
(Orin)       (1팔 50ep)    (Stage 1)      (성공률>70%)    (데모 완성)
```

---

## STAGE 1 — Orin 환경 셋업

> **담당**: 상윤 | **기간**: W-6 초반 | **결과물**: LeRobot 설치 확인 스크립트 통과

### Step 1-1. Orin에 LeRobot 설치
```bash
# Orin SSH 접속
ssh laba@<ORIN_IP>

# 환경 셋업 스크립트 실행
bash /home/laba/project_singularity/smolvla/scripts/00_check_env.sh
```
→ 모든 항목 ✅ 확인

### Step 1-2. SO-ARM 101 연결 확인
```bash
python -c "
from lerobot.robots.so101_follower import SO101Follower
r = SO101Follower(port='/dev/ttyUSB0')
r.connect()
print(r.get_observation())
r.disconnect()
"
```
→ 관절 상태 6개 숫자 출력

### Step 1-3. 카메라 확인
```bash
python -c "import cv2; cap=cv2.VideoCapture(0); ret,f=cap.read(); print(f.shape)"
```
→ `(512, 512, 3)` 또는 유사한 해상도 출력

### Step 1-4. SmolVLA Base 모델 다운로드
```bash
python -c "
from lerobot.common.policies.smolvla.modeling_smolvla import SmolVLAPolicy
policy = SmolVLAPolicy.from_pretrained('lerobot/smolvla_base')
print('✅ 모델 다운로드 완료')
"
```

**체크리스트**
- [ ] LeRobot pip install 완료
- [ ] SO-ARM 관절 상태 읽힘
- [ ] 카메라 프레임 캡처 됨
- [ ] smolvla_base 모델 캐시됨

---

## STAGE 2 — 데이터 수집

> **담당**: 상윤 | **기간**: W-6 중반 | **결과물**: 에피소드 50개

### Step 2-1. 작업 환경 세팅
1. 카메라 top-down 위치 고정 (팔 전체 + 작업대 보이도록)
2. 조명 고정 (형광등 켜기, 창문 빛 차단)
3. 실험 물체 준비 (컵, 트레이)
4. 매 에피소드 시작 시 물체 위치 표시용 테이프 붙이기

### Step 2-2. 수집 실행
```bash
bash smolvla/scripts/01_collect_data.sh
```

### Step 2-3. 에피소드 품질 검수
```bash
# 수집된 에피소드 수 확인
python -c "
from lerobot.datasets.lerobot_dataset import LeRobotDataset
d = LeRobotDataset('BaboGaeguri/hylion_soarm_pickplace', root='~/.cache/huggingface/lerobot')
print(f'에피소드 수: {d.num_episodes}')
print(f'총 프레임: {len(d)}')
"

# 시각화
python lerobot/scripts/visualize_dataset.py \
  --repo-id BaboGaeguri/hylion_soarm_pickplace \
  --episode-index 0
```

**체크리스트**
- [ ] 성공 에피소드 50개 이상
- [ ] 평균 에피소드 길이 10~25초
- [ ] 실패/불완전 에피소드 삭제 완료
- [ ] 물체 시작 위치 3가지 이상 변주

---

## STAGE 3 — SmolVLA 파인튜닝

> **담당**: 상윤 | **기간**: W-6 말 ~ W-7 초 | **결과물**: stage1 체크포인트

### Step 3-1. 학습 실행 (GPU 서버 또는 Orin)
```bash
bash smolvla/scripts/02_finetune.sh
```

실행 시간 기준:
- RTX 3090 (24GB): 약 2시간
- Jetson Orin AGX (64GB): 약 8시간
- Jetson Orin Nano (8GB): 약 20시간 (batch_size=8로 줄여야 함)

### Step 3-2. 학습 중 모니터링
```bash
# 로그 실시간 확인
tail -f outputs/smolvla_hylion_stage1/train.log | grep -E "step|loss"

# loss가 0.5 이하로 떨어지면 파인튜닝 효과 있음
```

### Step 3-3. 모델 Orin으로 전송
```bash
# GPU 서버 → Orin
rsync -avz outputs/smolvla_hylion_stage1/checkpoints/step_020000/ \
  laba@<ORIN_IP>:~/smolvla_checkpoints/stage1/
```

**체크리스트**
- [ ] 학습 loss가 최소 0.5 이하
- [ ] 20,000 스텝 완료
- [ ] 체크포인트 Orin으로 전송
- [ ] Policy Server 실행 확인

---

## STAGE 4 — 평가 및 개선

> **담당**: 상윤 | **기간**: W-7 | **결과물**: 성공률 70%+ 달성

### Step 4-1. Policy Server 시작
```bash
# Orin에서
bash smolvla/scripts/04_serve_policy.sh
```

### Step 4-2. 20회 평가 실행
```bash
bash smolvla/scripts/03_eval.sh
```

### Step 4-3. 결과 해석
```
성공률 80%+ → Stage 2로 진행 (다중 태스크)
성공률 60~79% → 데이터 50에피소드 추가 수집 후 재학습
성공률 60% 미만 → 실패 영상 분석 후 원인 파악
```

**체크리스트**
- [ ] 20회 평가 완료
- [ ] 성공률 70% 이상 달성
- [ ] async 추론 모드 테스트
- [ ] 평가 결과 문서화

---

## STAGE 5 — Brain 연동 (W-8)

> **담당**: 상윤 + 성래 | **기간**: W-8 | **결과물**: Brain 명령 → 팔 동작 연동

### Step 5-1. SmolVLA Executor Node 배포
```bash
cp smolvla/06_integration.md 참고하여
ε1/hylion_ws/apps/executors/smolvla/smolvla_node.py 구현
```

### Step 5-2. Brain과 연동 테스트
```bash
# Brain이 "컵 집어줘"라고 하면 SmolVLA가 실행되는지 확인
python ε1/hylion_ws/test_nodes.py --test smolvla
```

### Step 5-3. 통합 데모
- Hylion이 걸어오면서 → 멈추고 → 팔로 물체 집기
- 전체 시나리오 5회 이상 성공

**체크리스트**
- [ ] Brain JSON → SmolVLA 호출 성공
- [ ] 걷기-팔동작 충돌 없음
- [ ] 전체 데모 시나리오 성공

---

## 비상 플랜

| 상황 | 대응 |
|------|------|
| Orin 메모리 부족 | batch_size=8, fp16=true 로 낮춤 |
| 성공률이 안 오름 | 데이터 100에피소드로 늘림 |
| Policy Server 느림 | layer_skipping 강화 (n_layers/2 → n_layers/3) |
| 팔 조립 지연 | 시뮬레이터(LIBERO)로 학습 먼저 검증 |

---

## 참고 링크

- SmolVLA 논문: https://huggingface.co/papers/2506.01844
- SmolVLA 블로그: https://huggingface.co/blog/smolvla
- LeRobot 코드: https://github.com/huggingface/lerobot
- SmolVLA Base 모델: https://huggingface.co/lerobot/smolvla_base
- Hylion 프로젝트 가이드: https://henryhjna.github.io/hylion-3d-guide/
