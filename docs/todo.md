# 할 일 (2026-11-17 기준)

> 남은 일은 이 파일 하나에만 적습니다. 끝난 항목은 지웁니다(기록은 git log). 설계는 [architecture.md](architecture.md), 출시 절차는 [release.md](release.md), 다음 버전 아이디어는 [idea.md](idea.md).

## 1. 출시까지 (대표 결정·승인 필요)

- [ ] **TestFlight 1.0(4)**: 리뷰·성능 수정(a0469f1, 50ca64a, 69b6f77 이후)과 새 엔진(BOKKI Cam main: `.cubebin`, Float 큐브, HDR 할레이션·블룸)은 빌드 3에 없다. 올린 뒤 VALID + 내부 그룹 + 영수증 확인.
- [ ] **심사 제출**: 앱 버전 1.0과 인앱 상품 2개(`trial7`, `unlock`, 둘 다 Ready to Submit)를 함께. 심사 메모는 release.md.
- [ ] 외장 볼륨의 `/Volumes/BOKKIFilterWork/DerivedData-release`(308MB) 삭제 — 세션에서는 안전 검사에 막혀 대표가 직접.

## 2. 실기기 확인 (시뮬레이터로 못 본 것)

공용 아이폰 11 Pro는 `/tmp/bokki-device-00008030-001628201AD2802E.lock`을 잡고 쓴다.

**사진 보관함**
- [ ] 앨범·날짜 목록, iCloud에만 있는 원본 내려받기, 결과 앨범 "<이름> · BOKKI" 생성.
- [ ] 권한 거부, 제한된 접근, 작업 중 권한 회수(일괄이 멈추고 설정 안내가 뜨는지).
- [ ] 수천 장 앨범에서 목록·썸네일·개수 속도. 앨범 개수와 최근 항목 썸네일에 우리 결과(`BOKKI-`)가 섞이지 않는지.
- [ ] 묶음 저장 중 취소: 그때까지 만든 사진(최대 7장)이 사진 앱에 들어가는지, 시스템이 백그라운드 시간을 거둘 때도 그 저장이 끝나는지.
- [ ] 사진 앱 묶음 저장의 실제 시간, 50개 초과 일괄, 영상이 섞인 일괄, 저장 공간이 가득 찼을 때 문구.

**영상**
- [ ] 재생 중 전후 비교 세로선.
- [ ] Apple Log 촬영본: 자동 인식, 중간 회색, 변환 곡선(`CIColorCurves` 513 샘플)을 기기가 받아들이는지.
- [ ] 긴 일괄의 백그라운드 진행, 시스템이 백그라운드 시간을 거둘 때의 종료(만료 처리가 메인 액터를 한 번 거쳐 끝남).
- [ ] 4K HDR 내보내기 속도, BOKKI CAM 메타데이터 왕복.

**사진**
- [ ] 큰 사진(48MP) 빠른 경로의 미리보기 모양과 속도. 12MP 첫 미리보기가 약 1초로 잰 적이 있음 — 잡음인지 확인(`TEST_RUNNER_BOKKI_PERF=1`).
- [ ] HDR·RAW 미리보기(빠른 경로에서 뺀 두 경우).
- [ ] 얼굴 피부 보호가 실제로 얼마나 작동하는지(시뮬레이터 캡처에서는 켬/끔 차이가 안 보였음).

**그 밖**
- [ ] 가져오는 중에 저장 버튼이 꺼져 있는지.
- [ ] 단축어 "Apply Look": 사진은 백그라운드, 영상은 앱으로 이어지는지.
- [ ] `FilterBench`로 아이폰 11 Pro 속도 측정 → release.md에만 기록(스토어·사이트에는 쓰지 않음).

## 3. 코드에 남은 것

**단축어 (`ApplyLookIntent`)**
- [ ] 일부 파일이 실패해도 말없이 빠진다 → 결과에 알리기.
- [ ] 결과물이 다음 실행의 정리 전까지 `export-intent-*` 폴더에 남는다.
- [ ] 구매·체험 확인 전에 큐브를 전부 읽는다 → 모르는 룩이면 `LookQuery.catalog`로 먼저 실패.

**보관함 (`PhotoLibrarySource`)**
- [ ] 항목 목록이 자산마다 리소스를 읽어 1만 장이면 몇 초 걸린다.

**색·톤**
- [ ] Apple Log 2는 Apple Log 변환을 써서 색역이 근사치다. 애플이 공개한 원색으로 확인.
- [ ] D-Log(Osmo Action 6) 변환은 눈으로 맞춘 임시값이다. 같은 장면의 D-Log·일반 모드 짝 영상을 찍으면 `tools/dlog_fit.py`로 맞춘다([dlog-action6.md](dlog-action6.md)).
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
- [ ] `StoreKitTests.askToBuyIsPendingNotAFailure`가 부하가 높은 전체 실행에서 한 번 실패했다(`store.access == .notStarted`, 단독 3회 통과). 앞 테스트의 StoreKit 세션 상태가 남는지 확인.
- [ ] `-BokkiDemoBatch` 디버그 내보내기가 로그를 남기지 않는다(DEBUG 전용, 원인 미확인).
- [ ] `PhotoReviewEngineTests.swift:39`의 회색 픽스처가 sRGB가 아니다(상대 비교라 통과 중).
- [ ] 계측 테스트(`PhotoReviewPerfTests`, `EditorReviewPerfTests`)를 저장소에 둘지.

**BOKKI CAM에 넘길 것**
- [ ] `CameraLUTRenderer.prepare`가 큰 큐브에서 느렸다. Float 변경(PERF1117) 뒤 다시 재서 필요하면 전달.

**다시 시도하지 말 것 (재 봤고 이득 없음)**
- 항목당 에셋 로드 공유(약 2ms), 색 공간 조회 캐시.
- `ToneMeasure.movie`의 프레임 시간 허용 오차: 이미 기본값(무제한)이라 바꿀 것이 없다.

## 4. 1.1 (출시 뒤)

- [ ] 룩 뒤 축소 순서(대표 결정 2026-11-17: 1.0은 룩 먼저 그대로). 순서를 바꾸면 48MP에서 빨라지지만 픽셀이 달라지므로, 실기기로 속도·화질을 잰 뒤 다시 결정.
- [ ] 사진 앱 공유 시트 확장. 먼저 대표 계정으로 개발자 포털에서 App Group `group.com.bokki.filter`를 만들고 `com.bokki.filter`와 확장 번들 ID에 연결(API로는 못 만듦).
- [ ] 스토어: 영상에 룩이 걸린 장면과 "Fast video, sound untouched"(저장 결과 표시) 스크린샷을 실기기 캡처로. 미리보기 영상의 영상 구간도 실기기 녹화로.
- [ ] 스토어 문구에 넣을 영상 속도 숫자(최신 기기에서 잰 값만).
- [ ] iPhone Duo 스크린샷.
