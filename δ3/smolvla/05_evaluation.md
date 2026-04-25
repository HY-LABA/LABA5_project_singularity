# SmolVLA 평가 방법

## 평가란?

학습된 모델이 **실제로 태스크를 잘 수행하는지** 측정하는 것.
지표: **성공률 (Success Rate)** = 성공 횟수 / 전체 시도 횟수

---

## Step 1 — 실시간 추론 서버 시작 (Orin에서)

SmolVLA는 Policy Server 방식으로 실행된다.
Orin이 추론을 담당하고, 로봇 컨트롤러가 관절 명령을 받아 실행.

```bash
# Orin에서
source ~/env_lerobot/bin/activate
cd ~/lerobot

python lerobot/scripts/serve_policy.py \
  --policy.path=~/smolvla_checkpoints/stage1 \
  --host=0.0.0.0 \
  --port=8000 \
  --device=cuda  # Orin GPU 사용
```

접속 확인:
```bash
curl http://localhost:8000/health
# {"status": "ok"}
```

---

## Step 2 — 평가 실행

```bash
# Orin에서 (또는 같은 네트워크 머신에서)
python lerobot/scripts/eval_robot.py \
  --robot.type=so101_follower \
  --robot.port=/dev/ttyUSB0 \
  --policy.host=localhost \
  --policy.port=8000 \
  --task="Pick up the cup and place it on the tray" \
  --eval.n_episodes=20 \
  --eval.max_steps=300 \
  --eval.reset_between_episodes=true \
  --output_dir=outputs/eval_stage1/
```

### 파라미터 설명
| 파라미터 | 값 | 의미 |
|---------|-----|------|
| `n_episodes` | 20 | 20번 시도 |
| `max_steps` | 300 | 에피소드당 최대 300 스텝 (10초) |
| `reset_between_episodes` | true | 매 시도 전 물체 원위치 리셋 |

---

## Step 3 — 결과 확인

```bash
cat outputs/eval_stage1/summary.json
```

```json
{
  "task": "Pick up the cup and place it on the tray",
  "n_episodes": 20,
  "success_rate": 0.75,
  "avg_episode_length": 187,
  "avg_completion_time_s": 6.23
}
```

### 합격 기준
| 단계 | 최소 성공률 | 목표 성공률 |
|------|----------|----------|
| Stage 1 (단일 태스크) | 60% | 80% |
| Stage 2 (다중 태스크) | 50% | 70% |
| 최종 발표용 | 70% | 90% |

---

## Step 4 — 실패 원인 분석

```bash
# 실패 에피소드 영상 확인
python lerobot/scripts/visualize_dataset.py \
  --repo-id outputs/eval_stage1/failed_episodes \
  --episode-index 0
```

### 자주 나오는 실패 원인

| 증상 | 원인 | 해결 |
|------|------|------|
| 팔이 물체를 빗나감 | 카메라 캘리브레이션 오차 | 카메라 위치 고정 + 재수집 |
| 물체 잡다가 놓침 | gripper 타이밍 불일치 | 더 많은 데이터 수집 |
| 도중에 멈춤 | action chunk 전환 jitter | async 추론 모드 사용 |
| 항상 같은 위치만 감 | 학습 데이터 다양성 부족 | 물체 위치 랜덤화 후 재수집 |

---

## Step 5 — 비동기 추론 모드로 전환 (성능 개선)

기본 sync → async로 전환하면 30% 빠름:

```bash
python lerobot/scripts/eval_robot.py \
  --policy.host=localhost \
  --policy.port=8000 \
  --eval.async_inference=true \       # ← 추가
  --eval.chunk_queue_threshold=0.7 \  # 70% 소진 시 다음 청크 요청
  --task="Pick up the cup and place it on the tray" \
  --eval.n_episodes=20
```
