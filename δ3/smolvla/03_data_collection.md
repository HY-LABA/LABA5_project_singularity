# SO-ARM 101 데이터 수집 방법

## 개념: 뭘 수집하는 건가

SmolVLA 파인튜닝에는 **시범 동작 데이터 (Demonstration Data)** 가 필요하다.
사람이 SO-ARM을 직접 조종(텔레오퍼레이션)하면서 태스크를 수행하고, 그 과정을 기록하는 것.

```
사람 조종 → SO-ARM 움직임 → 카메라 + 관절 상태 + 언어지시 → LeRobotDataset
```

하나의 에피소드 = 하나의 시범 동작 (시작~완료까지)
목표: 태스크당 **50~200 에피소드** (처음엔 50개로 시작)

---

## Step 1 — 텔레오퍼레이션 장비 준비

### 방법 A: 리더-팔로워 (SO-ARM 두 대)
- 리더 팔: 사람이 직접 잡고 움직임
- 팔로워 팔: 리더를 실시간 미러링
- 가장 자연스럽고 데이터 품질 높음

```bash
# 리더/팔로워 포트 확인
ls /dev/ttyUSB*   # 두 개 나와야 함 (USB0=팔로워, USB1=리더)

# 텔레오퍼레이션 실행
cd ~/lerobot
python lerobot/scripts/control_robot.py \
  --robot.type=so101_follower \
  --robot.port=/dev/ttyUSB0 \
  --teleop.type=so101_leader \
  --teleop.port=/dev/ttyUSB1
```

### 방법 B: 키보드 조종 (리더 팔 없을 때 임시)
```bash
python lerobot/scripts/control_robot.py \
  --robot.type=so101_follower \
  --robot.port=/dev/ttyUSB0 \
  --teleop.type=keyboard
```

---

## Step 2 — 태스크 설계

### Stage 1 (지금 당장): 단순 Pick-and-Place
가장 먼저 수집할 태스크들:

| 태스크 이름 | 언어 지시 | 에피소드 수 |
|------------|---------|----------|
| 컵 집어서 트레이에 올리기 | "Pick up the cup and place it on the tray" | 50 |
| 블록 정렬하기 | "Stack the red block on the blue block" | 50 |
| 물체 옮기기 | "Move the bottle to the left side" | 30 |

### 언어 지시 규칙
- **반드시 동사로 시작**: Pick / Place / Move / Stack / Open / Close
- **30자 이내**로 짧게
- 태스크당 **동일한 지시 문구** 사용 (흔들리면 모델이 혼란)

---

## Step 3 — 데이터 수집 실행

```bash
cd ~/lerobot

python lerobot/scripts/control_robot.py \
  --robot.type=so101_follower \
  --robot.port=/dev/ttyUSB0 \
  --teleop.type=so101_leader \
  --teleop.port=/dev/ttyUSB1 \
  --control.type=record \
  --control.fps=30 \
  --control.repo_id=BaboGaeguri/hylion_soarm_pickplace \
  --control.tags='["hylion","so101","pickplace"]' \
  --control.warmup_time_s=5 \
  --control.episode_time_s=30 \
  --control.reset_time_s=10 \
  --control.num_episodes=50 \
  --control.push_to_hub=false
```

### 파라미터 설명
| 파라미터 | 값 | 의미 |
|---------|-----|------|
| `fps` | 30 | 초당 30프레임 기록 |
| `episode_time_s` | 30 | 에피소드당 최대 30초 |
| `reset_time_s` | 10 | 에피소드 사이 리셋 시간 |
| `num_episodes` | 50 | 수집할 에피소드 수 |
| `push_to_hub` | false | 처음엔 로컬만 저장 |

### 실행 중 컨트롤
- `Enter` → 다음 에피소드 시작
- `Esc` → 현재 에피소드 취소 (재수집)
- `Ctrl+C` → 수집 중단

---

## Step 4 — 수집 데이터 확인

```bash
# 저장 위치 확인
ls ~/.cache/huggingface/lerobot/BaboGaeguri/hylion_soarm_pickplace/

# 데이터 시각화 (웹 브라우저로 확인)
python lerobot/scripts/visualize_dataset.py \
  --repo-id BaboGaeguri/hylion_soarm_pickplace \
  --episode-index 0
```

### 에피소드 품질 체크리스트
- [ ] 물체를 끝까지 성공했는가?
- [ ] 관절이 한계 범위를 벗어나지 않았는가?
- [ ] 카메라가 항상 물체를 포착하고 있는가?
- [ ] 동작이 너무 느리지 않은가 (15초 내외)

실패한 에피소드는 즉시 삭제:
```bash
# 마지막 에피소드 삭제
python lerobot/scripts/control_robot.py \
  --control.type=record \
  --control.repo_id=BaboGaeguri/hylion_soarm_pickplace \
  --control.delete_last=true
```

---

## Step 5 — HuggingFace Hub에 업로드 (선택, 백업용)

```bash
huggingface-cli upload BaboGaeguri/hylion_soarm_pickplace \
  ~/.cache/huggingface/lerobot/BaboGaeguri/hylion_soarm_pickplace/ \
  --repo-type dataset
```

---

## 데이터 수집 팁

1. **조명 고정**: 데이터 수집하는 동안 조명 조건 바꾸지 말 것
2. **배경 단순하게**: 복잡한 배경은 모델 혼란 유발
3. **물체 위치 변경**: 매 에피소드마다 물체 시작 위치를 약간씩 다르게 → 일반화 향상
4. **실패 포함 금지**: 성공 에피소드만 사용
5. **부드럽게 조종**: 빠르고 급격한 동작 피할 것
