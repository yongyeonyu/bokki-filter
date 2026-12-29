# 다음 세션 프롬프트

2026-12-29 갱신 · [개발 및 시험 목록](todo.md) · [구조](architecture.md) · [출시](release.md)

## 새 채팅에 붙여 넣기

공개판과 심사 상태는 [출시 기록](release.md), 남은 검증은 [할 일](todo.md)에서 확인한다.

```text
BOKKI Filter main 개발을 이어서 진행해줘. AGENTS.md, docs/next-prompt.md, docs/todo.md, docs/architecture.md를 먼저 읽고 git status --short와 origin/main, 디자인 워크트리가 모두 Clean인지 확인해.

현재 상태:
- 한국·미국 App Store 공개판 1.0.5(44).
- TestFlight 1.0.6(46) VALID · BOKKI Filter Team 조회 및 영수증 확인. 편집 UI 간소화·저장 피드백·BYOA SDK 1.0.1. 실기기 미검증. 2026-12-29 20:10 KST 심사 제출 후 WAITING_FOR_REVIEW 확인.
- 전체 단위 1348/0/6, UI 61/0/15. 서버 변경·배포 없음.
- CAM의 CameraLUTKit은 별도 저장소의 로컬 변경을 참조한다. 새 환경에서는 CAM 원본의 신규 12종과 Filter 76종 일치 여부부터 확인한다.

기존 작업과 사용자 데이터를 보존하고, 산출물은 반드시 외장 볼륨(/Volumes/BOKKIFilterWork, 필요 시 hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle", 사용 후 Scripts/dev.sh clean 및 hdiutil detach)만 사용해. 시뮬레이터는 BOKKI-Filter-Test(E5284FAB-C400-4484-9D02-BCE1794633F4)만 사용해.

1.0.6(46)은 이미 제출했다. docs/release.md의 심사 요청 ID로 상태를 조회하고 docs/todo.md에 따라 승인과 실제 공개를 구분해 확인한다. 중복 제출하지 않는다.

다음 검증 순서
1. 기기 예약과 사용 허가 확인 후 46에서 BYOA 미설치 안내·기존 연결 복원·승인·복귀를 점검한다.
2. 편집 화면의 접근성, 저장 결과와 레이어·필터 표시를 실기기에서 확인한다.
3. Chart와의 색 차이, 영상 내보내기, PostHog 이벤트와 BYOA 회수·저장 시험은 docs/todo.md를 따른다.

개인 미디어 외부 전송과 유료 호출은 하지 마. 커밋·푸시·배포·심사 제출은 별도 지시가 있을 때만 진행해.
```
