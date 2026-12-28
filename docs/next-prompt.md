# 다음 세션 프롬프트

2026-12-28 갱신 · [개발 및 시험 목록](todo.md) · [구조](architecture.md) · [출시](release.md)

## 새 채팅에 붙여 넣기

공개판과 심사 상태는 [출시 기록](release.md), 남은 검증은 [할 일](todo.md)에서 확인한다.

```text
BOKKI Filter main 개발을 이어서 진행해줘. AGENTS.md, docs/next-prompt.md, docs/todo.md, docs/architecture.md를 먼저 읽고 git status --short와 origin/main, 디자인 워크트리가 모두 Clean인지 확인해.

현재 상태:
- 한국·미국 App Store 공개판 1.0.4(43).
- TestFlight 1.0.5(44) VALID · BOKKI Filter Team 노출 및 영수증 확인. ƒ(x) 신규 12종·PRO 우하단 통일·선택 레이어 표시 개선. 2026-12-28 12:26 KST 심사 제출, WAITING_FOR_REVIEW. 승인 후 자동 출시. 44 실기기 확인 전.
- 빌드 44 전체 시험(통과/실패/건너뜀) 단위 1346/0/6, UI 61/0/15. 서버 로컬 85/0/0. 마켓 서버와 D1 변경은 미배포.
- CAM의 CameraLUTKit은 별도 저장소의 로컬 변경을 참조한다. 새 환경에서는 CAM 원본의 신규 12종과 Filter 76종 일치 여부부터 확인한다.

기존 작업과 사용자 데이터를 보존하고, 산출물은 반드시 외장 볼륨(/Volumes/BOKKIFilterWork, 필요 시 hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle", 사용 후 Scripts/dev.sh clean 및 hdiutil detach)만 사용해. 시뮬레이터는 BOKKI-Filter-Test(E5284FAB-C400-4484-9D02-BCE1794633F4)만 사용해.

다음 우선순위 작업:
1. App Store Connect에서 1.0.5 심사 결과와 승인 후 한국·미국 공개 여부를 확인한다.
2. 기기 예약과 사용 허가를 확인한 뒤 44에서 ƒ(x)·PRO 위치·레이어 선택·먼지 효과를 검증한다.
3. Chart와의 색 차이, 영상 내보내기, PostHog 이벤트와 BYOA 회수·저장 시험은 docs/todo.md를 따른다.

개인 미디어 외부 전송과 유료 호출은 하지 마. 커밋·푸시·배포·심사 제출은 별도 지시가 있을 때만 진행해.
```
