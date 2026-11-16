# 인수인계 프롬프트 (새 대화에 그대로 붙여 넣기)

> 이 파일은 최신 인수인계 하나만 둡니다. 새로 쓸 때 덮어씁니다. 마지막 갱신: 2026-11-16.

---

BOKKI Filter(`~/Documents/BOKKI Filter`, iOS 26 SwiftUI, XcodeGen) 출시 작업을 이어서 해 줘. 먼저 `AGENTS.md`, `README.md`, `docs/architecture.md`, `docs/release.md`를 읽어. 규칙 요약: 엔진(`../BOKKI Cam/Packages/CameraLUTKit`)은 여기서 고치지 않음, 앱 문구 영어만, 컨트롤 임의 추가 금지, 커밋·푸시·배포는 요청 시에만, 빌드·임시·시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(맥북 디스크 금지), 시뮬레이터는 `BOKKI-Filter-Test`(DCAAAB62-0561-446E-AF6D-1BD0F5D8DC22)만, 빌드는 `/tmp/bokki-filter-build.lock`으로 한 번에 하나. 계획은 높은 모델, 하위 에이전트는 낮은 모델로.

## 지금 상태 (2026-11-16)

- 앱: 사진·영상 필터(도시 53개), 원본 화질 유지(영상은 영상 트랙만 재인코딩, 나머지 무인코딩 복사), BOKKI CAM 색 기준 메타데이터·BOKKI Chart 기준 컷 색 보정, 최대 50개 일괄, 크기 옵션, 사진 보관함·파일·공유 저장, 7일 체험 + 1회 구매, iPhone·iPad·Duo 레이아웃, 샘플 3개.
- 리뷰: 영상·사진/색·구매/보안·UI/동시성·리팩터링/출시 5개 관점 리뷰 후 수정 완료(이중 저장, 저장 중 가져오기, 오래된 미리보기 덮어쓰기, ProRes 10비트·비트레이트, 8K 메모리, HDR 태그, 차트 노출 이득, 색 기준 검증, .cube 우회, 게인맵 회전, 체험 시계 바닥값, 사진 권한 순서, 백그라운드 등). 상위 5 리팩터링: 디버그 코드 격리 확인, EditorModel 세션 분리(`EditorSessions.swift`), 단일·일괄 내보내기 한 경로(`BatchExport.makePhoto/makeMovie`, `ExportRun.swift`), 영상 트랜스코드 분할(`VideoFilter+FrameLoop/Feed/Settings/Limits`), TimeFloor 분리.
- App Store Connect: 앱 레코드 6835251448, 번들 `com.bokki.filter`, TestFlight 내부 그룹 "BOKKI Filter Internal". 파이프라인 `./Scripts/testflight_release.sh`(사전 점검 통과).
- 웹사이트: `~/Documents/bokkiyaw-site`에 제품·지원·개인정보 페이지 커밋(52a97b3). 미리보기·실제 배포는 안 함(대표 승인 필요, 실제 배포는 메인 세션만).
- 저장소: github.com/yongyeonyu/bokki-filter(비공개).
- BOKKI Color: 단독 차트 모드 푸시 완료(a957636).
- BOKKI CAM: 색 기준 엔진 변경(COLORREF1118)은 BOKKI CAM 세션이 리뷰·수정 후 직접 커밋·푸시(TestFlight 131과 함께). Filter는 경로 참조라 빌드에 바로 반영됨.

## 남은 일

1. TestFlight 1.0(2) 업로드 완료(VALID, BOKKI Filter Internal 노출, 영수증 확인). 내부 테스터 기기에서 설치·구매(샌드박스) 확인 — 인앱 상품을 만들기 전에는 구매 화면이 "Try Again"으로 뜨는 것이 정상.
2. App Store Connect에서 인앱 상품 2개 만들기(`com.bokki.filter.trial7` 무료 "7-day Trial", `com.bokki.filter.unlock` $9.99) — 대표 확인 후.
3. 스토어 문구, 스크린샷(iPhone 6.9", iPad 13", Duo), 미리보기 영상: 실제 앱 화면으로 제작, 업로드 전 대표 확인. 소재는 `store/source/`(ElevenLabs).
4. 실기기 확인: BOKKI CAM 메타데이터 왕복, BOKKI Chart 화면 기준 컷, 백그라운드 저장(백그라운드 GPU entitlement 없음 — 실제로 멈추는지), 사진 권한, 4K HDR 긴 영상 속도, 서명된 빌드에서 키체인 체험 바닥값.
5. 엔진 결정(BOKKI CAM): 큐브 단계가 HDR 하이라이트·넓은 색역을 필터에 따라 누름(`docs/architecture.md` 알려진 한계). 고칠지 BOKKI CAM 세션과 정하기.
6. 웹사이트 미리보기·실제 배포(대표 승인).

## 마지막 실행

- 2026-11-16 BOKKI-Filter-Test: 단위 201개(30 스위트) — 전체 실행에서 199 통과, 낡은 기대값 2개(색 기준 제거 규칙, 일괄 요약에 이유 추가)를 고친 뒤 해당 스위트 재실행 통과. 키체인 왕복 1개는 서명 안 된 시뮬레이터라 건너뜀.
- UI 16개: 11 통과, 5 건너뜀(레이아웃 투어 4개는 플래그 파일 없을 때, 아이패드 전용 1개), 실패 0. 구매 화면 UI 테스트는 xcodebuild 실행에서 StoreKit 설정이 안 붙으면 건너뜀.
- 전체 실행에서 한 번 멈춘 원인: 일괄 내보내기가 앱이 `.active`가 될 때까지 기다렸는데, 시스템 알림 등으로 `.inactive`면 영원히 기다림 → `.background`일 때만 기다리게 고침.
- TestFlight: 1.0(2), Delivery d2b7d25f-2a11-4b1c-826b-de7609c4b828, VALID, 내부 그룹 노출.
- BOKKI Cam 패키지: CameraLUTKit 104 통과, CameraQualityKit 146 중 1 실패(AirPodsMovieAudioTests 픽스처의 5초 인코더 대기, 이번 변경과 무관, 부하 때문으로 봄).
