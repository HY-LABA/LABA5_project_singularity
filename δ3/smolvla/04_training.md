# SmolVLA 파인튜닝

## 전제 조건
- [03_data_collection.md](03_data_collection.md) 완료 (데이터 수집됨)
- GPU 서버 또는 로컬 GPU (Orin에서도 가능, 느림)
- `lerobot/smolvla_base` 모델 다운로드 완료

> **학습은 GPU 서버에서 하고, 추론(실행)은 Orin에서 한다**  
> Orin 혼자서도 학습 가능하지만 8시간+ 걸림

---

## Step 1 — 학습 설정 파일 확인

```bash
cat smolvla/configs/smolvla_hylion.yaml
```

설정 파일 위치: [configs/smolvla_hylion.yaml](configs/smolvla_hylion.yaml)

---

## Step 2 — GPU 서버에서 파인튜닝 실행

### Stage 1: 1팔, 단순 Pick-Place (지금 당장)

```bash
source ~/env_lerobot/bin/activate
cd ~/lerobot

python lerobot/scripts/train.py \
  --policy.path=lerobot/smolvla_base \
  --dataset.repo_id=BaboGaeguri/hylion_soarm_pickplace \
  --batch_size=32 \
  --steps=20000 \
  --output_dir=outputs/smolvla_hylion_stage1 \
  --wandb.enable=false \
  --save_freq=2000
```

### 파라미터 설명
| 파라미터 | 값 | 이유 |
|---------|-----|------|
| `policy.path` | smolvla_base | pretrained 체크포인트에서 시작 |
| `batch_size` | 32 | Orin 메모리에 맞춤 (서버는 64 가능) |
| `steps` | 20000 | ~2시간 (GPU 기준), pretrain 10% 수준 |
| `save_freq` | 2000 | 2000 스텝마다 체크포인트 저장 |

### 학습 진행 확인
```bash
# 실시간 로그
tail -f outputs/smolvla_hylion_stage1/train.log

# TensorBoard (선택)
tensorboard --logdir outputs/smolvla_hylion_stage1/
```

---

## Step 3 — 학습 완료 후 체크포인트 확인

```bash
ls outputs/smolvla_hylion_stage1/checkpoints/
# step_002000/
# step_004000/
# ...
# step_020000/   ← 최종
```

---

## Step 4 — Orin으로 모델 전송

```bash
# GPU 서버 → Orin (scp 또는 rsync)
rsync -avz outputs/smolvla_hylion_stage1/checkpoints/step_020000/ \
  laba@<ORIN_IP>:~/smolvla_checkpoints/stage1/

# 또는 HuggingFace Hub에 올리고 Orin에서 다운로드
huggingface-cli upload BaboGaeguri/smolvla_hylion_stage1 \
  outputs/smolvla_hylion_stage1/checkpoints/step_020000/ \
  --repo-type model
```

---

## Stage 2 이후 계획 (팔 조립 후)

### Stage 2: 2팔 데이터 추가 파인튜닝
```bash
python lerobot/scripts/train.py \
  --policy.path=outputs/smolvla_hylion_stage1/checkpoints/step_020000 \  # Stage 1 가중치
  --dataset.repo_id=BaboGaeguri/hylion_bimanual_pickplace \
  --batch_size=32 \
  --steps=20000 \
  --output_dir=outputs/smolvla_hylion_stage2
```

### Stage 3: 다중 태스크
- 물체 종류 늘리기
- 실패 복구 동작 추가
- Hylion 몸통 위 카메라 추가

---

## 학습 잘 되고 있는지 확인하는 기준

| 지표 | 좋은 값 | 나쁜 값 |
|------|--------|--------|
| train loss | 꾸준히 감소 | 진동하거나 NaN |
| action error | < 0.05 (라디안) | > 0.1 |
| 실제 성공률 | > 70% | < 40% |

학습 후 반드시 [05_evaluation.md](05_evaluation.md)로 성공률 측정.
