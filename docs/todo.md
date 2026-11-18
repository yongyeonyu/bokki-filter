# 할 일 (2026-11-18 기준)

> 코드·문서로 남은 일은 이 파일 하나에만 적습니다. 끝난 항목은 지웁니다(기록은 git log). 실기기에서만 확인할 수 있는 항목과 테스트 현황은 [test.md](test.md). 설계는 [architecture.md](architecture.md), 출시 절차는 [release.md](release.md), 다음 버전 아이디어는 [idea.md](idea.md).

## 1. 출시까지 (대표 결정·승인 필요)

- [ ] **심사 제출**: 앱 버전 1.0과 인앱 상품 2개(`trial7`, `unlock`, 둘 다 Ready to Submit)를 함께. 심사 메모는 release.md. 제출 전에 test.md 2의 실기기 항목 중 막히는 것이 없는지 대표가 판단.
- [ ] 현재 TestFlight 1.0(6)으로 test.md 2의 실기기 확인(대표·내부 테스터).

## 2. 코드에 남은 것

**단축어 (`ApplyLookIntent`)**
- [ ] 실패 안내(`failureNote`)가 단축어 앱에 실제로 보이는지는 실기기 확인(test.md 2). 안 보이면 다른 방식으로 알리기.
- [ ] 결과물이 다음 실행의 정리 전까지 `export-intent-*` 폴더에 남는다.
- [ ] 구매·체험 확인 전에 큐브를 전부 읽는다 → 모르는 룩이면 `LookQuery.catalog`로 먼저 실패.

**보관함 (`PhotoLibrarySource`)**
- [ ] 엔진 준비(`warm_up`)가 앱 시작 때 백그라운드로 미리 되는지, 첫 룩 선택이 그 시간 동안 막히는지 코드로 확인. 릴리스 빌드로 다시 재려면 `FilterBench`를 릴리스에서도 쓸 수 있게 하거나 TestFlight 빌드로 직접 본다(test.md 2).
- [ ] 항목 목록이 자산마다 리소스를 읽어 1만 장이면 몇 초 걸린다.

**색·톤** (D-Log·Apple Log 2 실물 맞춤은 test.md 3)
- [ ] 색 기준 `isSane`이 행렬 값 ±5까지 받는다. 더 조일지.
- [ ] `FilterEngine.prepared`는 상한 없는 사전이다(번들 룩 전체 약 30MB). 상한을 둘지.
- [ ] 기준 컷 차트: 반사광이 있는 나쁜 적합은 거절만 하고, 이상치를 빼고 다시 맞추지 않는다.
- [ ] architecture.md의 "알려진 한계"(HDR 하이라이트·색역이 눌림, 2026-11-16 측정)는 엔진의 HDR 수정(HDRCUBE1116, HDRGLOW1117) 전 값이다. `HighlightSurvivalTests`로 다시 재서 고친다.

**저장**
- [ ] 내보내기마다 등록하는 백그라운드 작업 식별자는 해제할 수 없어 쌓인다.
- [ ] 구매 화면이 떠 있는 동안 가져오기가 시작되면, 구매 뒤 이어질 저장이 말없이 빠진다(다시 누르면 됨). 가져오기가 끝난 뒤 이어서 저장할지.
- [ ] `WiringTests.nothingIsSavedWhileAPictureIsStillComingIn`의 구매 화면 경로는 테스트 스토어가 잠금 해제 상태가 아니면 확인 없이 통과한다.
- [ ] 분할선 손잡이가 2%/98%까지 가서 화면 가장자리에 붙는다(테스트가 그 값을 고정).

**테스트·디버그**
- [ ] `StoreKitTests.askToBuyIsPendingNotAFailure` 간헐 실패 원인(앞 테스트의 StoreKit 세션 상태 잔존?).
- [ ] `-BokkiDemoBatch` 디버그 내보내기가 로그를 남기지 않는다(DEBUG 전용, 원인 미확인).
- [ ] `PhotoReviewEngineTests.swift:39`의 회색 픽스처가 sRGB가 아니다(상대 비교라 통과 중).
- [ ] 계측 테스트(`PhotoReviewPerfTests`, `EditorReviewPerfTests`)를 저장소에 둘지.

**BOKKI CAM에 넘길 것**
- [ ] `CameraLUTRenderer.prepare`가 큰 큐브에서 느렸다. Float 변경(PERF1117) 뒤 다시 재서 필요하면 전달.

**다시 시도하지 말 것 (재 봤고 이득 없음)**
- 항목당 에셋 로드 공유(약 2ms), 색 공간 조회 캐시.
- `ToneMeasure.movie`의 프레임 시간 허용 오차: 이미 기본값(무제한)이라 바꿀 것이 없다.

## 3. 1.1 (출시 뒤)

- [ ] 룩 뒤 축소 순서(대표 결정 2026-11-17: 1.0은 룩 먼저 그대로). 순서를 바꾸면 48MP에서 빨라지지만 픽셀이 달라지므로, 실기기로 속도·화질을 잰 뒤 다시 결정.
- [ ] 사진 앱 공유 시트 확장. 먼저 대표 계정으로 개발자 포털에서 App Group `group.com.bokki.filter`를 만들고 `com.bokki.filter`와 확장 번들 ID에 연결(API로는 못 만듦).
- [ ] 스토어 소재(실기기 캡처)와 영상 속도 숫자: test.md 4.
