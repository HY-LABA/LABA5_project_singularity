# SmolVLA 원리 — 아는 만큼 쓸 수 있다

## 1. 전체 구조 한 장으로

```
┌─────────────────────────────────────────────────────────────┐
│                       SmolVLA (450M)                        │
│                                                             │
│  [카메라 1 (top)] ──┐                                       │
│  [카메라 2 (wrist)] ┤→ SigLIP Vision Encoder                │
│                     │       ↓ (64 토큰/프레임으로 압축)     │
│  [언어 지시문] ──────┤→ SmolLM2 Language Decoder            │
│  "컵을 집어"         │       ↓                              │
│  [관절 상태 6-DOF] ─┘→ Linear Projection (1토큰)            │
│                             ↓                              │
│                    Flow Matching Transformer (~100M)        │
│                     (Action Expert)                         │
│                             ↓                              │
│                    Action Chunk [N스텝 × 7DOF]              │
│                    (기본 N=100, 약 5초 분량)                 │
└─────────────────────────────────────────────────────────────┘
```

---

## 2. 핵심 컴포넌트 3가지

### 2-1. Vision-Language Model (VLM) 백본
- **SmolVLM2-500M** 사용 (SigLIP + SmolLM2)
- 이미지 1장 → **64 토큰**으로 줄임 (원래 1024개 → 16× 압축, PixelShuffle)
- VLM 레이어 절반까지만 사용 (layer skipping) → 추론 속도 2×

### 2-2. Action Expert (Flow Matching Transformer)
- 노이즈가 낀 관절 궤적을 → 올바른 궤적으로 복원하는 방식으로 학습
- VLM 출력에 Cross-Attention으로 컨디셔닝
- 자기 자신에 Self-Attention으로 시간적 부드러움 확보
- **결과**: 한 번 추론으로 N스텝 관절 명령 동시 출력 (non-autoregressive)

### 2-3. 비동기 추론 (Async Inference) ← 실전에서 중요
```
기존 방식 (sync):
  실행 → 멈춤 → 추론 → 실행 → 멈춤 ...  (응답성 나쁨)

SmolVLA 방식 (async):
  실행 ───────────────────────────────→
        ↑ 70% 소진 시 미리 다음 추론 시작
             추론 ─────→ 청크 준비
  결과: 30% 빠름, 물건이 갑자기 움직여도 대응 가능
```

---

## 3. 입력/출력 스펙 (SO-ARM 101 기준)

| 항목 | 값 |
|------|-----|
| 입력 카메라 수 | 최소 1개 (top-down 권장), wrist 추가 시 성능↑ |
| 이미지 해상도 | 512×512 (자동 리사이즈) |
| 관절 상태 | 6-DOF 위치 (라디안 또는 도) |
| 언어 지시 | 짧고 동사로 시작 ("Pick up the cup", "Place on tray") |
| 출력 Action Chunk 크기 | 기본 100 스텝 |
| 출력 차원 | 7 (관절 6 + gripper 1) |
| 모델 크기 | 450M params |
| 추론 HW | Jetson Orin (권장), CPU도 가능 |

---

## 4. 학습 방식: Pretrain → Finetune

```
Phase 1: Pretraining (HuggingFace가 이미 완료)
  → 공개 LeRobot 커뮤니티 데이터 487개 데이터셋 (SO100 중심)
  → lerobot/smolvla_base 가중치로 배포됨

Phase 2: Finetuning (우리가 할 것)
  → Hylion SO-ARM 101로 직접 수집한 데이터
  → 우리 환경, 우리 물체, 우리 태스크에 특화
  → 약 20,000 스텝 (GPU 1개, 몇 시간)
```

---

## 5. 왜 ACT 대신 SmolVLA?

| 비교 | ACT | SmolVLA |
|------|-----|---------|
| 언어 이해 | ❌ 없음 | ✅ 자연어 지시 처리 |
| 일반화 | 낮음 (해당 태스크 전용) | 높음 (pretrain 덕분) |
| 속도 | 빠름 | 비슷 (async 시 더 빠름) |
| 학습 데이터 | 많이 필요 | 적어도 됨 (전이학습) |
| Hylion Brain 연동 | 별도 파서 필요 | 언어 지시 직접 입력 |
