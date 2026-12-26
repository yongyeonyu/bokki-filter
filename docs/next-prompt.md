# 다음 세션 프롬프트

2026-12-26 갱신 · [개발 및 시험 목록](todo.md) · [구조](architecture.md) · [출시](release.md)

## 새 채팅에 붙여 넣기

```text
BOKKI Filter main 개발을 이어서 진행해줘. AGENTS.md, docs/next-prompt.md, docs/todo.md, docs/architecture.md를 읽고 git status와 origin/main을 확인해. main은 TestFlight 1.0.4(41) 업로드·검증 완료 상태(BYOA 백그라운드 preview_look 후보 유지·App Attest 키 회전 복구·회수 세션 정리, Gallery Light + A1 전체 UI 마감, 하단 우측 Undo·Redo·Reset, 좌우 하단 BatchPeek 탭 이동 및 배치 닫기 크래시 수정, Filter Market `[MARKET_DISABLED]` 주석 비활성화 및 구매 아이콘 우상단 이동, 동영상 첫 프레임 썸네일 즉시 표시 및 재생 중 슬라이더 무지연 반영, VisionCutout Float32 실기기 수정, BOKKIBYOA 1.0.0 정식 전환 및 Release BOKKI_BYOA_HOST 주입)로 GitHub 푸시 완료되어 있어. 기존 작업과 사용자 데이터를 보존해.

먼저 외장 HDD와 /Volumes/BOKKIFilterWork의 실제 마운트·여유, 공용 작업 일정을 확인해. 빌드에는 공용 lockf -k /tmp/bokki-build.lock과 Filter 전용 잠금, -jobs 1을 사용하고 컴파일 후 공용 잠금을 반환해. 지정 시뮬레이터(BOKKI-Filter-Test)만 사용해.

시뮬레이터 전체 회귀(단위 1,327 중 1,311 통과·0 실패·16 건너뜀, UI 73 중 58 통과·0 실패·15 건너뜀), iPhone 18 Pro Max·iPhone 11 Pro 제자리 업데이트 및 하드웨어 검증(Chart 34 실파일 사진·SDR·HLG10 10비트, 프로스티드 포스터 Float32 Vision 분리·+31.5ms 미리보기·12MP 저장, MobileSAM CPU, 하드웨어 인코더 3종, 영상 verify 15/15·cancel, bokki-byoa-filter://connect 및 BYOA 설치 표식 보존), TestFlight 1.0.4(41) VALID 및 BOKKI Filter Team 노출 확인까지 완료됐어.

남은 우선순위는 ① 실기기(BOKKI BYOA 1.0(26)이 설치된 iPhone 18 Pro Max에 TestFlight 1.0.4(41) 업데이트 후, 또는 11 Pro의 BOKKI BYOA를 0.1.0(7) → 1.0(26)으로 업데이트한 뒤)에서 Connect this app → Let BYOA manage AI connections → Copy code and open BYOA → BOKKI BYOA 붙여넣기 등록 → 승인된 외부 AI preview_look 단회 수신 → 취소·수동 저장 확인 ② BYOA 세션과 FILTER_AUTHORITY 일일 자동 갱신(renews: true, ~2027-01-18 만료 전) 조율 ③ 실기기에서 TestFlight 1.0.4(41) UI·동영상·프로스티드 포스터 및 todo.md 3절 대화형 회귀 확인 ④ 1.0.4 심사 제출 전 ASC PostHog 분석 3항목 대표 직접 게시와 실기기 이벤트 확인이야. 개인 미디어 전송과 유료 호출은 하지 마.

커밋·푸시·배포·심사 제출은 별도 지시가 있을 때만 해.
```

## 2026-12-26 TestFlight `1.0.4(41)` · `1.0.4(40)` 업로드·`VALID` 완료 · BYOA 연결/후보 유지 복구 · Gallery Light 전체 UI 마감 · 동영상 미리보기 즉시 반영

- **TestFlight `1.0.4(41)` `VALID` 및 내부 그룹 `"BOKKI Filter Team"` 노출 확인(2026-12-26, 커밋 `dde7ac9`, Delivery `bf329232-0850-4e9d-9900-c5c48b762698`)**:
  - 영수증: `/Volumes/BOKKIFilterWork/testflight/20261226T073325Z/verification.json`.
  - BYOA 연결·수신 복구 4건 반영: ① 같은 iPhone에서 `BOKKI BYOA`·외부 AI 앱으로 전환(`scenePhase != .active`)해도 서버의 `preview_look` 후보를 빈 배열로 지우지 않고 5분 유효 기간 유지·전면 복귀 시 동일 `command` UUID로 즉시 `inbox` 수신 ② `Debug`→`TestFlight` 제자리 업데이트 또는 최초 증명 중단으로 기존 App Attest `keyID`가 거부(`401`, `DCError.invalidKey`, `DCError.invalidInput`)될 때 1회 자동 하드웨어 키 회전 및 미확립 키 정리 ③ 일시적 `.inactive` 전환 시 `hub`·연결 태스크 유지 ④ 서버 회수(`401`) 세션 자동 정리(`validatedManagementHub()`) 및 원인별 영어 안내 문구.
  - **1.0.4(41) 마무리 시뮬레이터 전체 회귀(`BOKKI-Filter-Test`)**: `BOKKIFilterTests` **1,327개 중 1,311 통과 · 0 실패 · 16 건너뜀**(151스위트, 첫 실행), `BOKKIFilterUITests` **73개 중 58 통과 · 0 실패 · 15 건너뜀**(첫 실행; `StoreShots`/iPad 10건 + `[MARKET_DISABLED]` 5건 건너뜀).
- **TestFlight `1.0.4(40)` `VALID` 및 내부 그룹 `"BOKKI Filter Team"` 노출 확인(2026-12-26, 커밋 `d577257`, Delivery `63157cd7-82fc-40be-9218-6a41aaacac88`)**:
  - 영수증: `/Volumes/BOKKIFilterWork/testflight/20261226T043133Z/verification.json`.
  - Release 구성에 `BOKKI_BYOA_HOST=bokki-byoa.axony99.workers.dev` 반영 완료(`BOKKIBYOA 1.0.0` 정식 태그 `7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b`).
  - **마무리 시뮬레이터 전체 회귀(`BOKKI-Filter-Test`)**: `BOKKIFilterTests` **1,322개 중 1,306 통과 · 0 실패 · 16 건너뜀**(151스위트), `BOKKIFilterUITests` **73개 중 58 통과 · 0 실패 · 15 건너뜀**(1차 56/2/15 → 여러 장 닫기 시 `BatchPeek.swift` 인덱스 참조 크래시 수정 후 `BatchPeekTests` 7/7 및 `CompareUITests`·`ProToolsUITests`·`SwipeUITests` 9/9 통과; `StoreShots`/iPad 10건 + `[MARKET_DISABLED]` 5건 건너뜀).
  - **두 실기기 최신 빌드 업데이트 완료**: `iPhone 18 Pro Max`(`00008160-000E195A1140000A`, `databaseSequenceNumber: 3700`, `BOKKI BYOA 1.0(26)` 설치 확인) 및 `iPhone 11 Pro`(`00008030-001628201AD2802E`, `databaseSequenceNumber: 9628`) 설치·실행 확인.
- **Gallery Light 전체 UI 마감 통일(2026-12-26 대표 승인)**:
  - 하단 `LookSign`·`1pt` 구획 헤어라인·`GroupChips`·`LookCarousel` 첫 타일·`ToolsGrid`·`EditorDeckPicker`를 단일 `20pt` 좌우 정렬선으로 맞추고, `[Looks | Tools]` 흰 활성 필 넘침을 수정(34pt 트랙 내부 3pt 인셋 28pt 필 + 44pt 터치 영역)하며 우측 `[Undo | Redo | Reset]`도 같은 34pt 화이트 글래스 세그먼트 캡슐(`1×14pt` 내부 구분선)로 통일했다. 상단 툴바(`+`·`⚙`·`🛍` 32pt 화이트 글래스 원형 + 32pt `Save` 캡슐), 빈 화면(`+` 88pt 메달리온 + `"Open Photo or Video"` 안내), 열림 패널(`Crop/Adjust`·`Light`·`Video`·`Decorate` 상단 헤어라인·`Done` 잉크 캡슐·화이트 카드)까지 통일했다.
- **동영상 첫 프레임 하단 필터 썸네일 즉시 표시 및 재생 중 슬라이더 지연 제거(2026-12-25 대표 지시, `iPhone 18 Pro Max` 업데이트 완료)**:
  - `iPhone 18 Pro Max`(`00008160-000E195A1140000A`) 실기기 `Documents/import-timing.json`에서 영상 재생(`+37.7ms`)·포스터(`+39.0ms`) 직후 `.matchSource` `storedStill` 및 액터 큐 대기에서 멈춰 하단 썸네일이 생성되지 않던 원인을 확인해, `VideoFilter.posterFrame`(960px `CGImage`) + `FilterEngine.loadPoster`(JPEG 왕복·동기 Vision 얼굴 검출 생략, 240px `thumbnail` 1회 베이크, 사진 전용 룩 제외)로 첫 프레임 `Original`·필터 썸네일을 즉시 띄우고 Rec.709 SDR의 불필요한 `.matchSource` 생성기를 제거(HDR/Log는 1.5초 타임아웃 후속 로드)했다.
  - 재생 중 강도 슬라이더·얼굴 토글(`VideoLookControls` 프레임 단위 읽기, `compositionKey` 분리로 80ms 대기 및 `AVVideoComposition` 재생성 0회), 비동기 축소 Vision 얼굴 추적(`CameraFaceRegionTracker.latestFaces`), 공유 비캐시 Metal `CIContext` + `preferredForwardBufferDuration = 0.1`, `TrimEditor` chase-time 탐색 병합을 적용해 시뮬레이터 단위 7스위트 **81/81**·영상 UI **6/6** 통과 후 `iPhone 18 Pro Max`(`databaseSequenceNumber: 3604`)에 설치·실행했다.
- **Filter Market·프로필 임시 주석 비활성화(`[MARKET_DISABLED]`) 및 구매 아이콘 우상단 이동(2026-12-25 대표 지시)**:
  - 좌상단 가방(구매, `bokki.filter.purchases.open`) 버튼을 우상단 프로필 버튼 바로 왼쪽(`Save` 오른쪽)으로 이동해, 프로필이 주석 비활성화된 지금 우상단이 `+ · ⚙ · Save · 🛍(구매)` 순서로 끝나고 좌상단은 로고·`BOKKI`만 남도록 정리했다.
  - 프로필 시트(`PointsView`) 안에는 무료/유료 모드(`Free` / `PRO Trial` / `PRO`, `PointsHistory.planSummary`) 배지와 `Plan` 행(탭 시 구매 창 이동)을 구현해 두었고, 그룹 탭 `"Market"` 칩·우상단 프로필 버튼·설정 `"Profile"` 행(GeoNames 각주 유지)·마켓/포인트 시트·`checkMarketNews()`·마켓 링크 열기는 모두 `[MARKET_DISABLED]` 주석으로 비활성화했다(코드·단위 시험·기존 받은 룩 보존, `MarketUITests` 5건 `XCTSkip`).
- **하단 바 우측 `Undo · Redo · Reset`(`EditorHistory.swift`) 및 여러 장 좌우 하단 썸네일(`BatchPeek.swift`) 탭 이동**:
  - 대표 요청·승인(`docs/approvals.md` 2026-12-25): 하단 데크 줄 왼쪽 `[Looks | Tools]` 옆 오른쪽 끝에 `Undo`(`bokki.filter.undo`)·`Redo`(`bokki.filter.redo`)·`Reset`(`bokki.filter.reset`)을 배치했고(각 ≥44pt 터치 영역, 사진 높이 변화 0pt, `Reset` 후 `Undo` 복구), 여러 장을 불러왔을 때 좌하단·우하단 작은 썸네일(`bokki.filter.batch.previous`·`bokki.filter.batch.next`, ≥44pt)을 탭하면 이전·다음 항목으로 넘어가도록 구현했다(`EditorHistoryTests`·`EditorLayoutTests`·`BatchPeekTests` 및 `LayoutUITests`·`SwipeUITests` 통과, 11 Pro 업데이트 완료).
- **`BOKKIBYOA 1.0.0` 정식 전환 및 BYOA 연동 점검**:
  - `project.yml`을 `exactVersion: 1.0.0`(`7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b`)으로 올리고 `BOKKI-Filter-Test`에서 BYOA·레이아웃 단위/UI **38 통과 · 0 실패 · 0 건너뜀** 확인(`HubKeychain.load` 유지: BYOA 서버 `GET /v1/app/session`이 현재 `chart`·`plan`만 허용).
  - 라이브 `https://bokki-byoa.axony99.workers.dev`(`/.well-known/oauth-authorization-server`, `/browser`), 개인정보 방침 4경로(`filter`/`byoa` 영·한), 마켓 공개 목록 모두 HTTP `200`, `check_bokki_looks.py` CAM 64 / 영상 57 / Filter 64 / Color 57 차이 0 확인.
  - **연동 점검 핵심 발견 3건**: ① 11 Pro에 설치된 `BOKKI BYOA`(`com.bokki.byoa.manager`)가 아직 12월 19일 개발판 `0.1.0(7)`이므로, 관리 코드 Paste와 외부 AI `preview_look` 시험 전에 App Store 출시판 `1.0(26)`으로 업데이트해야 함 ② `project.yml` Release의 `BOKKI_BYOA_HOST`가 `""`여서 TestFlight/App Store 배포판에도 AI Agents 연결을 노출하려면 주입 결정 필요 ③ BYOA Worker(`DeviceServer/cam.mjs`)에서 `FILTER_AUTHORITY`만 `renews: true`가 빠져 있어 30일 발급자가 약 **2027-01-18** 만료되기 전 BYOA 세션 조율 필요.
- **실기기 `VisionCutout` `Float32` 버그 발견 및 즉시 수정(`Cutout.swift`, `CutoutTests.swift`)**:
  - 11 Pro(iOS 27.2.1) 1차 측정에서 `VNInstanceMaskObservation` 마스크 픽셀 버퍼(`OneComponent32Float`)가 `CIContext.createCGImage(..., format: .L8, colorSpace: nil)`에서 `nil`이 되어 `Cutout → Subject`·`Sokcho`·`FrostedPoster`가 밝기 `autoMask`(91.79%)로 떨어지고 포스터 하단 블루 배경이 0.06%만 남던 문제를 잡았다.
  - `VisionCutout.greyMask(from:)`로 `OneComponent32Float`·`OneComponent8` 직접 변환 및 DeviceGray `.L8` 폴백을 구현하고 단위 테스트(`visionFloat32AndUInt8MaskBuffersConvertToGreyImages`, 시뮬레이터 43/43 통과, 전체 단위 **1,297 통과 · 0 실패 · 16 건너뜀** / 총 1,313개)를 추가한 뒤 11 Pro에 재설치·검증했다.
- **`iPhone 11 Pro`(`00008030-001628201AD2802E`, iOS 27.2.1) 제자리 업데이트 및 하드웨어 검증 결과**:
  - `appattest-environment=production` + `BOKKI_BYOA_HOST=bokki-byoa.axony99.workers.dev` 서명 본 앱을 기존 컨테이너 위에 업데이트 설치해 `BokkiBYOA.install.bokki-byoa.axony99.workers.dev` 표식과 `Documents/creator-probe.txt`(`folderRequired`) 보존, `bokki-byoa-filter://connect` 딥링크 기동 및 일반 홈/편집기 기동을 모두 확인했다(현재 폰에 최신 빌드가 열린 상태로 준비됨).
  - **Chart 34 실파일(`phone.cube`·`pad.cube`, 각 1,186,312B 33³ sRGB)**: 격리 가져오기 `243.52ms`, 동일 제목 2개 별도 ID 복원(`distinct_ids = true`), 사진 `s0 ↔ s10` `mean_dE = 12.29`·HEIC 저장 `3,678,671B`, SDR 영상 `4.042s → 4.041s`·오디오 1트랙 보존, HLG 10비트 HDR 영상(`1920×1080`) `hlg10_out_hdr = true`·`10-bit`·`ITU_R_2020` / `ITU_R_2100_HLG` 보존 통과.
  - **프로스티드 포스터(`Float32` 수정 후)**: 인물 마스크 `1347×1800`(`coverage = 22.85%`), 하단 블루 배경 **54.04%**·피사체/타이포 **45.96%**, 1800px 미리보기 `29.68ms → 61.16ms`(**`+31.48ms` ≤ +40ms 통과**), 12MP(`4032×3024`) 콜드 저장 `0.568s → 1.182s`(추가 피크 메모리 `+71.06MB`, `5,513,806B` HEIC 정상).
  - **엔진·영상 하드웨어 회귀**: MobileSAM CPU `load 426.7ms / embed 744.3ms / mask 327.3ms`(`20.95%`, `185.1MB`); 룩 파싱 `95.9ms`, 63썸네일 `597.2ms`, 12MP HEIC 저장 `286.2ms`; 하드웨어 인코더 `h264_8`·`hevc_8`·`hevc_10` 전부 `using_hardware = true`; 영상 `verify` 유효 15/15(`4.09×~9.23×`) 및 `cancel` 5지점 + 후속 내보내기 4건(`4.67×~5.76×`) 전원 통과.

## 2026-12-24 Gallery Light + `A1` 단순화 레이아웃

- 대표 승인(`docs/approvals.md` 2026-12-24): 기존 메뉴와 `bokki.filter.*` 식별자를 100% 유지하면서 **Gallery Light** 시각 톤(`#F6F6F4` 중립 배경, `#141413` 잉크, 시스템 산세리프, `"Save"` 캡슐 저장 버튼, 화이트 글래스 프로젝트/닫기 버튼, 드래그 중에만 보이는 Before/After 배지, 연결선 없는 4:5 필름 타일, 밑줄 그룹 탭)과 **`A1` 2모드 분리 레이아웃**(2줄 고정 헤더 + 인라인 강도 슬라이더, Scopes 기본 접힘 `foldsGraphs = true`, 고정 높이 `Looks ↔ Tools` 전환 `bokki.filter.deck.looks`·`bokki.filter.deck.tools`, 4×2 `Tools` 카드 격자)을 적용했다.
- 시뮬레이터 전체 회귀(`BOKKI-Filter-Test`, 미커밋):
  - 단위(`BOKKIFilterTests`): **1,296 통과 · 0 실패 · 16 건너뜀**(1,312개, 동적 파라미터 포함 1,386회 실행, `AlbumBatchTests` 기존 QoS 경고 1건).
  - UI(`BOKKIFilterUITests`): **61 통과 · 0 실패 · 10 건너뜀**(71개: 전체 실행 60/1/10 → `AlbumUITests`에서 기본 접힌 `facts` 확인 시 `Tools → Scopes`를 열도록 보완 후 2/2 통과). 세로·가로·`AccessibilityXXXL`·`qr-trim-hint` 스크린샷 육안 검수 완료.
  - 수정 중 발견한 `ToolsGrid` 2열째 `isHittable == false`(숨겨진 `LookCarousel`의 `UIScrollView` 잔존 + `ViewThatFits`) 및 가로 모드 `Scopes` 스크롤 넘침을 `EditorView.swift` 고정 높이 분기(`columnsCount: 4`)와 `typeSize >= .xxxLarge` 조건 분기로 해결했다.

## 2026-12-23 검증 및 대조 요약

- **RC6 전체 회귀** (`BOKKI-Filter-Test`, `BOKKIBYOA 1.0.0-rc.6` / `fe08c2fc8e790b39c65397a39771f3d3676061f7`):
  - 전체 단위: **1,295 통과 · 0 실패 · 16 건너뜀**(1,311개/150스위트, 360.1초, `xcresulttool` 기준). `TestClip.paint()` 픽셀 동일 최적화 후 중단됐던 `aSizePresetHoldsTheRateOfAVeryNoisyMovie()` 통과(`noisy mid wanted 4665600.0 out 4705188.0`).
  - 전체 UI: **61 통과 · 0 실패 · 10 건너뜀**(71개, 1,412.2초, 첫 실행 통과).
  - 신규 Chart 34 단위 검증: `UserLooksTests.chartStyleDuplicateTitlesSurviveRestartWithDistinctIDs` 및 `ChartLUTVideoTests` 2/2 통과(강도 0/10 SDR 사진·영상 색차/타이밍/오디오, D-Log 미중복·분리, HLG 10비트 HDR 태그 보존). 동일 `TITLE "BOKKI Photo Look v1"` 파일 2개는 내부 ID와 표가 분리되지만 표시명은 같다(구분 방식 대표 결정 대기).
- **BYOA 1.0.0 대조**: RC6 vs 로컬 `../BOKKI BYOA/Sources/BOKKIBYOA`(정식 `1.0.0` 소스 기준) 읽기 전용 diff에서 Filter 호출 API 깨짐 없음(추가 API만 존재). SDK `1.0.0` 전환 여부와 11 Pro 실기기 등록·실제 `preview_look` 수신은 미실행.
- **정적 연동·공개 상태**: `check_bokki_looks.py` CAM 64/영상 57/Filter 64/Color 57 차이 0, `bokki_bridge_status.py` 보류 AI01만 존재, 웹 방침 4개 경로 및 마켓 목록 HTTP 200. `server/` 테스트는 순수 단위 28 통과, `api.test.js`·`attest.test.js` 2건은 `workerd` 바이너리 부재로 실패(소스 변경 없음).
- **형제 저장소 기준**: CAM `ef792f0`, Color `601d6ba`, Editor `ae32a5f`, Encoder `d024b16`, `bokki-encoder-kit` `4a0c764`, BYOA `1.0(26)` / 공용 Worker `ab968d8a-e55f-4382-9ff4-1db8589861e4`.
- **기기·디스크(2026-12-23)**: 작업 종료 시 `/Volumes/외장형HDD` 약 37Gi 여유(97% 사용), `/Volumes/BOKKIFilterWork` 여유 37Gi(정상 분리). 공용 11 Pro·18 Pro Max 잠금은 타 세션 보유로 건드리지 않았으며, `Config/PostHog.local.xcconfig`(67B, 내용 비출력) 존재 확인.

## Chart → Filter 실기기 기록

2026-12-21 [Chart 시험 기록](<../../BOKKI Color/docs/chart-development.md>)과 외장 결과를 12월 23일 대조했다. 사진 쌍에서 만든 sRGB LUT를 파일로 내보내 Filter 1.0.4(39)에 가져온 뒤 강도 10으로 HEIC를 저장했다. 표는 Seoul 10 직접 출력 대비 평균 ΔE00이다. 인물은 LUT 생성에 사용하지 않았다.

| Chart 1.1.1 빌드 | 기기 | 노을 | 거리 인물 |
|---|---|---:|---:|
| 32 | iPhone 18 Pro Max | 0.659 | 0.989 |
| 34 | iPhone 18 Pro Max | 0.3858 | 0.7742 |
| 34 | iPad Pro | 0.3863 | 0.7733 |

34의 두 LUT는 1,186,312바이트 전체가 같았다. 근거는 `/Volumes/ChartPhoto29/Chart34/evidence/cube-comparison.txt`와 같은 폴더의 phone.txt, results.txt, cross.txt다. 이번에는 기존 기록을 검토했다. 자동 전송이나 영상 결과까지 검증한 것은 아니다.

## 12월 20일 작업 기록과 빌드 근거

**저장소** — `main` `9cc4f6532a83b61c1b4fafd32f795a4a2054eb3d`(Integrate BYOA RC6 and AI preview settings), 2026-12-20 GitHub main 푸시 및 원격 HEAD 일치 확인.  `pickle-bridge/inbox` pending 없음.

**39 이후 BYOA 개발본** — 공용 Swift SDK `1.0.0-rc.6` 고정 원격 의존성(태그·실제 Xcode 해석 커밋 `fe08c2fc8e790b39c65397a39771f3d3676061f7` 일치). 12월 20일 앱·시험 타깃 빌드 성공, 핵심 단위 38/38 통과, AI Agents UI 2건 첫 실행 통과·1건 단독 재실행 통과. 전체 단위·UI 회귀는 아직 완료되지 않았다. 운영 허브는 rc.5 connection-only이며 관리 앱 최신 UI는 타입 검사만 통과한 상태다. 11 Pro에서 이전 개발본의 App Attest 기기 인증·`preview_look` 전용 세션 1건을 운영에서 확인했다. 관리 코드 버튼 문제는 SDK에서 수정했고, Filter의 전면 미리보기 후보 조회와 `bokki-byoa-filter://connect` 직접 설정 연결을 추가했다. 관리 등록·외부 에이전트 실제 호출은 미확인, 상세 검증은 [todo.md](todo.md). 공개 배포 전 개인정보 문서와 사용자 승인 경계를 확인한다. 기본 호스트 공란이며 판매판·TestFlight 39는 기존 버전이다.

**TestFlight 1.0.4(39)** — 원본·룩 비교 위치 안정화, 새 SDR 편집의 서울·오타루·전주·로마·도쿄 장면 분석 및 Chart QR v2 수신. 기존 프로젝트와 HDR은 기존 동작을 유지한다. 실촬영 동일 원본 비교는 사용자 선택 대기.

**38부터 지원** — CAMLOOK1215 촬영 룩 연동, Chart의 BOKKI LOOK QR과 기종별 입력 변환, `bokkifilter://chart` 선택기 연결을 구현했다. 합성 JPEG·HEIC·MOV로 저장본 재열기를 확인했고, Natural DNG와 현상본의 짝이 모호하면 모두 남긴다. 단일 영상 프로젝트는 QR 입력 설정과 Trim을 복원한다. 단일 MOV 재인코딩은 공용 BokkiEncoderCore의 CameraMetadata.swift가 필요하다. Encoder·CAM·Filter·Editor·Color는 [공통 기준](../BOKKI%20Cam/docs/bokki-apps.md)을 확인한다. 판매판과 TestFlight 37에는 포함되지 않았다. 실기기 확인 항목은 [todo.md](todo.md) 3절에 있다.

**Creator 내부 테스트** — Files에서 기기 내부 BOKKI CAM → BOKKI Creator 폴더 또는 단일 .bokkicreator를 연다. Filter는 CAM 프로젝트를 읽기만 한다. TestFlight 38부터 포함한다.

**출시**
- App Store: **1.0.3(35) 판매 중**(2026-12-10 READY_FOR_SALE).
- TestFlight: **1.0.4(41) VALID · 내부 그룹 "BOKKI Filter Team" 노출 확인**(2026-12-26, 커밋 `dde7ac9`, ASC build id `bf329232-0850-4e9d-9900-c5c48b762698`, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261226T073325Z/verification.json`; 직전 40은 `d577257`, 39는 `4e990d7`).
  - 포함 내용: Gallery Light + `A1`(`Looks | Tools`) 전체 UI 마감, 하단 우측 `Undo · Redo · Reset`, 좌우 하단 `BatchPeek` 탭 이동, Filter Market·프로필 임시 비활성화(`[MARKET_DISABLED]`) 및 구매 아이콘 우상단 이동, 동영상 첫 프레임 썸네일 즉시 표시 및 재생 중 슬라이더 무지연 반영, `VisionCutout` `Float32` 수정, `BOKKIBYOA 1.0.0` + Release `BOKKI_BYOA_HOST`, 한국 감성 10종·`"Korea"` 칩·장면 태그·프로스티드 포스터 1단계·PostHog 분석 SDK(**활성**).
- 1.0.4 심사 제출 전 남은 것: 실기기 검증(todo.md 3.1·3.2) 및 App Store Connect 앱 개인정보 라벨 3항목 대표 직접 게시.

**main과 시험 (2026-12-14, edfb587 기준)**
- 전체 단위 테스트: **1,259개 중 1,254 통과 · 0 실패 · 5 건너뜀** (`StoreKitTests` 부하 SIGTERM 1건 단독 재실행 13/13 통과).
- 전체 UI 테스트: **63개 중 53 통과 · 0 실패 · 10 건너뜀** (`MarketUITests` 부하 타임아웃 1건 단독 재실행 통과, `korea-chip-scene-tags` 스크린샷 육안 확인 완료).
- 서버 테스트(`cd server && npm test`): **83 통과 · 0 실패 · 0 건너뜀**.

**서버** (`https://market.bokkiyaw.com`)
- 최신 배포: **2026-12-14 Worker `11b29729-8715-4daf-88e3-816ef8910c68`** (한국 10종·무료 7종/PRO 3종 `Shared/base-looks.json` 64종 반영, 서버 83 통과, 공개 목록 HTTP 200 확인). D1 마이그레이션 0008.
- `ATTEST_REQUIRED=0`: 1.0.3 출시 뒤 증명 비율을 보고 대표가 정한다.

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- BOKKI Filter 개인정보 방침(`/privacy/filter/`, `/ko/privacy/filter/`)에 PostHog 익명 분석 문구 반영 및 **프로덕션 배포 완료**(2026-12-14, 커밋 `469ccc6`, `https://d02cfee0.bokkiyaw.pages.dev`).
- 카카오톡 OPEN IN APP 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함)에 있으며, 3.1 실기기 카카오톡 확인 통과 후 배포하기로 확정(2026-12-14).

**기기·디스크**
- 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`에 둔다.
- 시뮬레이터는 `BOKKI-Filter-Test`(`E5284FAB-C400-4484-9D02-BCE1794633F4`, iPhone 18 Pro, iOS 27.0)만 쓴다.
- 2026-12-20 추가 정리에서 TestFlight 38 IPA와 67개 파일 SHA-256 일치한 중복 압축 해제본, 종료 빌드의 `.o`/`.swiftmodule`을 제거했다. 서명 앱·배포 IPA·xcresult·RC6 Package.resolved는 보존했고 이미지를 정상 분리·압축하여 물리 203.25MiB 회수했다. 13:02 재확인 외장 HDD 약 261GiB, 내장 약 132GiB 여유이며 다른 세션 정리와 빌드로 변동 중이다. Filter RC6 빌드·선택 시험 후 작업 볼륨을 정상 분리했다. `PreservedEvidence20261220` 및 출시·시험 증거는 보존했다. 재개 직전 공간과 공용 컴파일 상태를 다시 확인한다.
- 11 Pro(AGENTS.md의 공용 기기) 잠금은 11:41 확인 시 보이지 않았다. 과거 22:00 잠금으로 수정 앱 설치가 지연됐으므로 현재 소유자와 일정 재확인 후 사용한다. 18 Pro Max도 기기 일정과 잠금을 동일하게 확인한다. 이전 승인 범위에 맞춰 기존 앱 데이터 보존, 새 시험 자료만 사용한다.
