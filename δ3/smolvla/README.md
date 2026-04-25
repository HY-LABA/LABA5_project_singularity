# SmolVLA — Hylion 팔 조작 AI

## 이게 뭐야?

SmolVLA는 HuggingFace가 만든 **450M짜리 소형 VLA (Vision-Language-Action) 모델**이다.

```
[카메라 RGB 이미지] ┐
[로봇 관절 상태]    ├─→ SmolVLA (450M) ─→ [미래 N스텝 관절 명령]
[언어 지시문]       ┘
"컵을 들어서 트레이에 놓아"
```

쉽게 말하면: **"무엇을 해라"는 말을 들으면, 카메라로 환경을 보고, 팔을 어떻게 움직여야 하는지 직접 계산해서 뱉어주는 AI**.

---

## 왜 Hylion에 쓰는가?

Hylion은 보행(Walking RL) + 팔 조작(Arm Manipulation) 두 가지가 다 있다.

| 역할 | AI | 실행 HW |
|------|-----|---------|
| 걷기 | IsaacLab RL (δ3) | BHL 다리 모터 |
| 팔 조작 | **SmolVLA** | SO-ARM 101 Pro |

Brain(LLM)이 `"컵 집어줘"` 명령을 받으면 JSON으로 SmolVLA executor를 호출하고, SmolVLA가 실제 관절 명령을 계산해서 SO-ARM을 움직인다.

---

## 현재 해야 하는 것 (W-6 기준)

1. **Jetson Orin에 LeRobot 환경 셋업** → [02_setup.md](02_setup.md)
2. **SO-ARM 101로 시범 동작 데이터 수집** → [03_data_collection.md](03_data_collection.md)
3. **SmolVLA Stage 1 파인튜닝** (1팔 수집 데이터) → [04_training.md](04_training.md)
4. **평가 스크립트 작성** → [05_evaluation.md](05_evaluation.md)
5. **Hylion Brain과 연결** → [06_integration.md](06_integration.md)

단계별 전체 워크플로우: **[WORKFLOW.md](WORKFLOW.md)**

---

## 폴더 구조

```
smolvla/
├── README.md                    ← 지금 여기
├── WORKFLOW.md                  ← 전체 step-by-step 워크플로우
├── 01_what_is_smolvla.md        ← SmolVLA 원리 (아키텍처 설명)
├── 02_setup.md                  ← Jetson Orin 환경 셋업
├── 03_data_collection.md        ← SO-ARM 데이터 수집 방법
├── 04_training.md               ← 파인튜닝 방법
├── 05_evaluation.md             ← 평가 방법
├── 06_integration.md            ← Hylion Brain 연동
├── scripts/
│   ├── 01_collect_data.sh       ← 데이터 수집 실행
│   ├── 02_finetune.sh           ← 파인튜닝 실행
│   ├── 03_eval.sh               ← 평가 실행
│   └── 04_serve_policy.sh       ← 추론 서버 실행 (Orin)
└── configs/
    ├── smolvla_hylion.yaml      ← 학습 설정
    └── camera_config.yaml       ← 카메라 설정
```
