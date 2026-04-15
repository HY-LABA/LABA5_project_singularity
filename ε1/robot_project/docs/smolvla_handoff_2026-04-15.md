# SmolVLA 프로젝트 핸드오프 노트 (2026-04-15)

## 1. 현재 목표 요약
- 목표: Brain에서 pick_place 명령이 들어오면 SmolVLA 기반으로 SO-ARM이 물체를 집어 옮기도록 구현
- 대상 물체: starbucks_cup, tumbler, doll
- 전략: pretrained SmolVLA를 기반으로 커스텀 에피소드 추가 수집 후 fine-tuning
- 운영 환경: Ubuntu 노트북 + SO-ARM leader/follower + USB 카메라

## 2. 이미 합의된 핵심 원칙
- 레퍼런스 우선순위는 문서에 정리된 P0/P1 기준을 우선 적용
- 런타임 노드 구조는 Brain 명령 -> Orchestrator -> Camera/State/Policy -> Executor -> Logger 흐름
- 배포 엔트리 파일은 scripts 폴더 유지
- 데이터 수집 코드는 data 폴더
- 학습/fine-tuning 코드는 dgx 폴더
- 디바이스 전용 모듈/어댑터는 jetson/arm 폴더

## 3. 참조 문서와 스키마
- 아키텍처 문서: docs/smolvla_reference_and_architecture.md
- 스키마:
  - configs/schemas/action.schema.json
  - configs/schemas/smolvla_session.schema.json
  - configs/schemas/smolvla_episode.schema.json

## 4. 파일 배치 규칙 (최종)
- data/: 데이터 수집/정제/분할 코드
- dgx/: 학습 및 평가 코드
- scripts/: 배포 실행 엔트리
- jetson/arm/: 런타임 디바이스 전용 모듈
- ros2_ws/src/*: ROS2 노드/런치

## 5. 현재 대화에서 정리된 구현 순서
1) 계약 고정
- schema 확정
- 토픽 이름, key 이름, state/action shape, fps/chunk 고정

2) 데이터 수집 파이프라인 구축
- data/smolvla/collect 아래 수집 코드 작성
- session/episode 저장 + 즉시 schema validation

3) 데이터 분할/manifest 구축
- episode 단위 split (frame split 금지)
- 물체/시점/환경 균형 분할

4) DGX 학습 파이프라인 구축
- pretrained 기반 fine-tuning
- checkpoint 및 best model export

5) 런타임 연결
- scripts 엔트리에서 pick_place 트리거 시 SmolVLA 실행
- jetson/arm 모듈 통해 executor 입력 포맷으로 변환

6) 통합 테스트
- brain command -> inference -> execution -> logging 전체 확인

## 6. 즉시 착수 파일 (권장)
- data/smolvla/collect/smolvla_collect_episodes.py
- data/smolvla/collect/smolvla_prepare_dataset.py
- dgx/smolvla/smolvla_train.py
- scripts/smolvla_pipeline.py
- ros2_ws/src/robot_bridge_pkg/robot_bridge_pkg/launch/smolvla_runtime.launch.py

## 7. 다음 채팅에서 바로 사용할 시작 프롬프트
아래 문장을 새 채팅 첫 메시지로 붙여넣으면 문맥을 빠르게 이어갈 수 있음.

"이 프로젝트는 robot_project의 SmolVLA 파이프라인 구현 중이다. 기준 문서는 docs/smolvla_reference_and_architecture.md와 docs/smolvla_handoff_2026-04-15.md다. 파일 배치 규칙은 data=수집, dgx=학습, scripts=배포 엔트리, jetson/arm=디바이스 모듈이다. 지금 Step 1(계약 고정)부터 체크리스트 방식으로 진행해줘."

## 8. 참고 메모
- 기존 사용자 선호: robot_project 범위 내 작업 유지
- 런타임 액션 JSON은 Brain top-level 계약 유지
- SmolVLA 수집 메타데이터(session/episode)는 런타임 action JSON과 분리 관리

## 9. 상태
- 문서화: 완료
- 코드 구현: 본격 착수 전 (설계/구조 합의 단계)
