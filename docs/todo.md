# 액션 아이템과 검증 (2026-12-29 기준)

> 이 저장소의 남은 일은 이 파일 하나에만 적는다: 대표 할 일·결정, 구현할 것, 실기기 검증, 시험 현황, BOKKI CAM에 넘길 것, 운영 확인. 다른 문서(next-prompt, release, architecture, community, idea)에는 할 일 목록을 두지 않고 여기로 링크한다.
> - 끝낸 것은 지운다(기록은 git log, 빌드별 변경은 [release.md](release.md) "TestFlight 기록").
> - 실기기에서 확인한 항목은 결과(날짜·기기·빌드·숫자)를 커밋 메시지나 [next-prompt.md](next-prompt.md)에 남기고 여기서 지운다.
> - 설계는 [architecture.md](architecture.md), 마켓은 [community.md](community.md), 다음 버전 아이디어는 [idea.md](idea.md). 엔진·카메라 앱의 남은 일은 BOKKI CAM 저장소의 `test.md`에만 있다.
> - 확실하지 않은 항목은 지우지 않고 "(확인 필요: …)"를 붙인다.

## 개발 현황 요약

2026-12-29 · 1.0.6(46) 시뮬레이터 회귀 결과(통과/실패/건너뜀) — 단위 1348/0/6, UI 61/0/15. 46 실기기 미검증.

- [ ] **1.0.6 심사 결과** — [제출 기록](release.md)과 App Store Connect 상태를 대조한다. 승인 후 한국·미국 스토어에서 실제 표시 버전과 새 스크린샷을 각각 확인한다. 거절 시 Apple의 사유와 재현 조건을 기록한다.

2026-12-29 · 1.0.5(44) 한국·미국 공개. 전용 시뮬레이터 전체 단위 1,346 통과 / 0 실패 / 6 건너뜀, 전체 UI 61 통과 / 0 실패 / 15 건너뜀. 서버 로컬 85 통과 / 0 실패 / 0 건너뜀. 44 실기기 미검증.

- [ ] 마켓 서버 배포는 별도 승인 후 진행한다. D1 0009 적용 후 서버의 76종 기준 목록과 미디어 삭제 재시도를 확인한다.

2026-12-28 · 44 이후 메인 편집 화면 정리. 선택 단위 47/0/0, UI 5/0/0(통과/실패/건너뜀). 세로·가로 캡처는 외장 `shots/quiet1228-final`에 보관. 실기기·VoiceOver 직접 확인 전.

### 완료한 일

- 2026-12-28 FX1228 빌드 44 · CAM·Filter 76종 동기화, 함수 룩 62종 중 새 12종을 ƒ(x) 탭 앞에 표시. 아이패드 기본 사진 57종·영상 56종은 함수 룩 수 기준이다. 배지·그룹·도시명·QR 등 선택 단위 13/0/0, UI 2/0/0, 로컬 서버 85/0/0. 아이패드 2가지 크기·레이어 탭 배지 픽셀 검사, 시뮬레이터 세로·가로 캡처 확인. 내장 사진 2개 × 12종 강도 8, 합성 MOV P3:M QR 36개와 패치 계산 108건은 외장 `shots/FX1228`에 보관. TestFlight 배포 완료.

- **Decorate 120Hz GPU NLE 캔버스 · 손글씨 세그먼트 이동/크기/회전 · 이모티콘 · 동영상 세그먼트 타임라인 구현**(2026-12-26, 대표 승인):
  - **120Hz GPU 손끝 즉시 추적**: 기존 드래그 매 틱마다 전체 캔버스(`7.3MB` CPU `CGContext` + 그림자 블러)를 메인 스레드에서 다시 그리던 병목을 제거하고, 배경 프레임(`DecorBackdropImage`)·항목별 로컬 스프라이트 캐시(`DecorSpriteCache`·`DecorRenderer.itemSprite`)·제스처 중 순수 GPU 행렬 변환(`LiveItemTransform`)·실시간 한 획 전용 `LiveStrokeCanvas`로 분리해 제스처 중 CPU 재래스터화 0회로 전환했다(드래그 중 `ForEach` 배열 재정렬로 제스처가 끊기던 문제도 `zIndex` 우선 승격 + 제스처 종료 시 커밋으로 제거).
  - **NLE 풀세트 및 동영상 타임라인**: ① 손글씨를 등방(짧은 변 기준) `.drawing` 오브젝트 세그먼트로 저장해 비정방 비율에서도 왜곡 없이 선택·이동·크기·회전·색 변경 가능(`Draw | Move` 전환 + `New` 세그먼트 분리) ② `Emoji` 탭(프리셋 24종 2열 가로 그리드 + 자유 입력, `DecorTabSegmentedControl` 가변 폭으로 사진 5탭 무말줄임) ③ 4모서리 핸들(삭제·복제·좌우반전·크기/회전) + 두 손가락 동시 핀치/회전 + 인스펙터(`Duplicate`·`Flip`·`Center`·`Back`·`Front`·`Delete`, `Opacity` 10~100%) + 중앙 X/Y 및 45° 자석 스냅 가이드라인 + 햅틱 ④ 단일 동영상에서도 `Decorate` 활성화, 세그먼트별 등장 구간(`DecorTimeRange` 시작~끝 타임라인 바 최상단 배치, QA1820 실시간 프레임 탐색) 및 `VideoDecorCompositor`(사전 베이크 GPU `CIImage` 합성) 하드웨어 인코딩 반영.
  - **시뮬레이터 검증(`BOKKI-Filter-Test`)**: `DecorationTests`·`EditorHistoryTests`·`ProjectsTests`·`VideoPreviewTests` **63 통과 · 0 실패 · 0 건너뜀**, `DecorateUITests` **7 통과 · 0 실패 · 0 건너뜀**(사진·동영상 NLE 스크린샷 육안 검수 완료).
- **BYOA 연결·백그라운드 후보 유지·App Attest 키 회전 복구 수정 및 TestFlight `1.0.4(41)` 배포**(2026-12-26, 커밋 `dde7ac9`, Delivery `bf329232-0850-4e9d-9900-c5c48b762698`, `VALID` · `"BOKKI Filter Team"` 노출 확인):
  - ① 같은 iPhone에서 `BOKKI BYOA`·외부 AI 앱(피클·ChatGPT·Claude 등)으로 화면을 전환할 때 `ContentView`(`EditorDrivers`)가 `scenePhase != .active`에서 `refresh(renderedKey: nil)`을 호출해 서버의 `preview_look` 후보를 즉시 `[]`로 지우고 복귀 시 새 `command` UUID로 회전시키던 문제를 수정했다(사진 닫기 등 `readyAgentKey == nil`일 때만 철회, 복귀 시 동일 `command` 유지·240초 경과 시 갱신 및 즉시 `inbox` 수신).
  - ② Xcode `Debug` 서명 설치본(`development` App Attest — 운영 허브 `allowDevelopmentEnvironment: false`가 401로 거부)에서 TestFlight/App Store 배포판(`production` App Attest)으로 제자리 업데이트하거나 최초 증명이 중단됐을 때 기존 `keyID`가 회전되지 않아 `Connect this app`이 영구 실패하던 문제를 `FilterPreviewAgent.connect` 1회 자동 키 회전(`401`·`DCError.invalidKey`·`DCError.invalidInput`) 및 미확립 키 정리로 수정했다.
  - ③ `AgentReviewView`에서 일시적 `.inactive` 전환 시 `hub = nil`·`connectionRequest = nil`로 초기화해 연결 중 태스크와 관리 코드 확인 시트를 끊던 문제 및 서버에서 해제된 세션(`401`)이 로컬에 남아 관리 코드 발급이 실패하던 문제를 `validatedManagementHub()`와 원인별 영어 안내 문구로 수정했다.
  - **1.0.4(41) 마무리 시뮬레이터 전체 회귀(`BOKKI-Filter-Test`)**: `BOKKIFilterTests` **1,327개 중 1,311 통과 · 0 실패 · 16 건너뜀**(151스위트, 첫 실행), `BOKKIFilterUITests` **73개 중 58 통과 · 0 실패 · 15 건너뜀**(첫 실행).
- 당시 공개 1.0.3(35), 내부 TestFlight **1.0.4(40)**(`2026-12-26`, 커밋 `d577257`, Delivery `63157cd7-82fc-40be-9218-6a41aaacac88`, `VALID` · `"BOKKI Filter Team"` 노출 확인)을 구분한다. 39에 장면 분석 5종과 QR v2가 들어갔고, 40에 Gallery Light + `A1` 전체 UI·동영상 즉시 썸네일/실시간 슬라이더·`Undo/Redo/Reset`·`BatchPeek` 탭 이동·마켓 임시 비활성화·`VisionCutout` `Float32` 수정·`BOKKIBYOA 1.0.0`(Release `BOKKI_BYOA_HOST` 포함)이 들어갔다. 2026-12-23 RC6 회귀 및 2026-12-26 1.0.4(40) 전체 시뮬레이터 회귀를 완료했다:
  - `BOKKIFilterTests`: **1,295 통과 · 0 실패 · 16 건너뜀**(1,311개/150스위트, 360.1초). 중단됐던 `aSizePresetHoldsTheRateOfAVeryNoisyMovie()` 포함 통과(`wanted 4665600.0 out 4705188.0`). `TestClip.paint()` 내부 루프의 나눗셈·범위 검사를 제거해 픽셀 동일하게 최적화했다(앱 코드 무변경).
  - `BOKKIFilterUITests`: **61 통과 · 0 실패 · 10 건너뜀**(71개, 1,412.2초, 첫 실행 통과). AI Agents UI 3건 포함 `ExportUITests` 7/7 통과.
- **Gallery Light 전체 UI 마감 통일 · `BatchPeek` 배치 닫기 크래시 수정 · Release `BOKKI_BYOA_HOST` 주입 · 전체 단위/UI 회귀 완료**(2026-12-26, 대표 승인):
  - 세로 편집기 하단 5단(`LookSign` 1·2줄, `GroupChips`, `LookCarousel` 첫 필름 타일, `ToolsGrid`, `EditorDeckPicker`)의 좌우 여백을 단일 `20pt` 수직 정렬선으로 통일하고, 현재 룩 헤더와 데크 사이에 `1pt` 헤어라인 구분선을 두어 계층을 2구획으로 정리했다(헤더 높이 12pt 절감으로 사진/영상 표시 영역 확대, `ToolsGrid` 원형 아이콘 배지 및 수직 중앙 정렬).
  - `[Looks | Tools]` 흰 활성 캡슐 넘침을 수정(34pt 트랙 내부 3pt 정확 인셋 28pt 필 + 외부 44pt 터치 영역)하고, 우측 `Undo · Redo · Reset`을 같은 34pt 화이트 글래스 통합 세그먼트 캡슐(`1×14pt` 헤어라인 구분선)로 통일했다. 상단 툴바(`+`·`⚙`·`🛍` 32pt 화이트 글래스 원형 + 32pt `Save` 캡슐), 빈 화면(`+` 88pt 메달리온 + `"Open Photo or Video"` 안내), 열림 패널(`Crop/Adjust`·`Light`·`Video`·`Decorate` 상단 헤어라인·`Done` 잉크 캡슐·화이트 카드)까지 Gallery Light 톤을 통일했고 `project.yml` Release에 `BOKKI_BYOA_HOST: "bokki-byoa.axony99.workers.dev"`를 반영했다.
  - 전체 UI 회귀 중 여러 장 배치에서 닫기(`X`)를 누를 때 `BatchPeek.swift`가 비워진 `model.batch` 인덱스를 참조하던 크래시(`.ips` 확인)를 스냅샷 엔트리(`StackEntry`) 방식으로 즉시 수정해 `BatchPeekTests` 7/7 및 `CompareUITests`·`ProToolsUITests`·`SwipeUITests` 9/9 통과를 확인했다.
  - **1.0.4(40) 커밋 전 전체 시뮬레이터 회귀(`BOKKI-Filter-Test`)**: `BOKKIFilterTests` **1,322개 중 1,306 통과 · 0 실패 · 16 건너뜀**(151개 스위트), `BOKKIFilterUITests` **73개 중 58 통과 · 0 실패 · 15 건너뜀**(`StoreShots`/iPad 10건 + `[MARKET_DISABLED]` 5건 건너뜀; 1차 56/2/15 → `BatchPeek` 수정 후 실패 2건 포함 9/9 통과).
- **동영상 첫 프레임 하단 필터 썸네일 즉시 표시 및 재생 중 슬라이더 지연 제거**(2026-12-25, 대표 지시, 미커밋):
  - **첫 프레임 썸네일 표시**: `iPhone 18 Pro Max` 실기기 타이밍 로그(`Documents/import-timing.json`: `playing +37.7ms` · `poster +39.0ms` 직후 `storedStill(.matchSource)` 및 `engine.load` 대기에서 멈춰 `thumbnails` 미실행)를 근거로 ① 열기 시작 시 기존 샘플 `thumbnailTask` 즉시 취소 및 `FilterEngine.thumbnail` 취소 즉시 반환 ② `VideoFilter.posterFrame`(960px `CGImage`, 생성기 취소·GOP 폴백) + `FilterEngine.loadPoster`(JPEG 왕복 및 액터 내 동기 Vision 얼굴 검출 생략, 240px `thumbnail` 1회 베이크, 사진 전용 룩 제외) 도입 ③ `show(..., waitsForRow: false, posterImage:)`를 먼저 호출해 `Original`과 하단 필터 미리보기를 즉시 표시하고, Rec.709 SDR은 항등인 `storedStill` 생략·비-Rec.709 HDR/Log `storedStill`(1.5초 타임아웃 보호)과 `OsmoSlate` QR 스캔은 썸네일 표시 뒤에 후속 처리하도록 개편했다.
  - **재생 중 슬라이더·비교선·트림 지연 제거**: ① `strength`·`usesFaces`를 `compositionKey`에서 분리해 잠금 상자 `VideoLookControls`로 매 프레임 읽게 하여 강도 슬라이더 드래그 시 80ms 대기·`AVVideoComposition` 재생성·`AVPlayerItem.videoComposition` 교체 정지(틱당 300~500ms)를 0ms로 제거 ② `VideoFilter.grader`에서 얼굴 보호·글로우가 없는 룩은 얼굴 추적을 아예 건너뛰고, 있는 룩도 실시간 재생(`realtimeFaces: true`)에서는 320px 축소본 비동기 `CameraFaceRegionTracker.latestFaces`를 사용해 렌더 스레드 블로킹을 제거 ③ 공유 비캐시 Metal `CIContext` 및 로컬 `AVPlayer`(`automaticallyWaitsToMinimizeStalling = false`, `preferredForwardBufferDuration = 0.1`), `TrimEditor` 드래그 시 QA1820 chase-time 탐색 병합을 적용했다.
  - **검증 및 설치**: `BOKKI-Filter-Test` 단위 7스위트 **81 통과 · 0 실패**(신규 `openingAVideoPopulatesFirstFrameThumbnailsAndOriginal`·`strengthAndFacesSlidersUpdateVideoPreviewWithoutRebuildingComposition` 포함), 영상 UI(`MovieToolsUITests`·`LayoutUITests`) **6 통과 · 0 실패**, `iPhone 18 Pro Max`(`00008160-000E195A1140000A`, `databaseSequenceNumber: 3604`) 제자리 설치 및 실행 확인.
- **Filter Market·프로필 임시 주석 비활성화(`[MARKET_DISABLED]`) · 구매 아이콘 우상단 이동 · 프로필 유료/무료 모드 표시**(2026-12-25, 대표 지시, 미커밋): 좌상단 가방(구매, `bokki.filter.purchases.open`) 버튼을 우상단 프로필 버튼 바로 왼쪽(`Save` 오른쪽)으로 옮겨 프로필 비활성화 동안 구매 아이콘이 우상단 맨 오른쪽에 오게 했고, 프로필 시트(`PointsView`)에는 현재 모드(`Free` / `PRO Trial` / `PRO`, `PointsHistory.planSummary`) 표시와 구매 창 연결을 미리 구현해 두었다. `"Market"` 그룹 칩, 우상단 프로필 버튼, 설정 `"Profile"` 행(GeoNames 각주는 유지), 마켓/포인트 시트, 앱 시작 시 `checkMarketNews()`, 마켓 필터 링크 열기는 모두 `[MARKET_DISABLED]` 주석으로 비활성화했다(`MarketUITests` 5건 `XCTSkip`).
- **하단 바 우측 `Undo · Redo · Reset` 추가(`EditorHistory.swift`) 및 여러 장 좌우 하단 썸네일(`BatchPeek`) 탭 이동**(2026-12-25, 대표 승인, 미커밋): 하단 바 왼쪽 `[Looks | Tools]` 옆 같은 줄 오른쪽 끝에 `Undo`(`bokki.filter.undo`)·`Redo`(`bokki.filter.redo`)·`Reset`(`bokki.filter.reset`)을 44pt 이상 비겹침 터치 영역으로 배치했고(사진 높이 변화 0pt, 슬라이더·드래그·타이핑 1단계 병합, `Reset` 후 `Undo` 복구), 여러 장을 불러왔을 때 좌하단·우하단 작은 미리보기 썸네일(`bokki.filter.batch.previous`·`bokki.filter.batch.next`, ≥44pt)을 눌러도 좌우 항목으로 넘어가도록 구현했다. 시뮬레이터 단위·UI 시험 및 스크린샷 검수 후 11 Pro 제자리 업데이트 반영.
- **BOKKIBYOA `1.0.0` 정식 전환 · `VisionCutout` `Float32` 실기기 버그 수정 · `iPhone 11 Pro` 실기기 업데이트 및 종합 자동 검증**(2026-12-25, 미커밋):
  - `project.yml`의 `BOKKIBYOA`를 정식 `1.0.0`(`7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b`)으로 올리고 시뮬레이터 BYOA·레이아웃 38/38 통과(`HubKeychain.load` 유지: 서버 `GET /v1/app/session`이 아직 `chart`·`plan`만 허용).
  - `iPhone 11 Pro`(`00008030-001628201AD2802E`, iOS 27.2.1)에 Gallery Light + `A1` + `BOKKIBYOA 1.0.0` + `appattest-environment=production` + `BOKKI_BYOA_HOST=bokki-byoa.axony99.workers.dev` 개발본을 **기존 컨테이너 보존 제자리 업데이트**(`BokkiBYOA.install.bokki-byoa.axony99.workers.dev` 및 `Documents/creator-probe.txt` 유지 확인).
  - 11 Pro 실기기 1차 벤치에서 `VNInstanceMaskObservation`이 `OneComponent32Float` 버퍼를 내어 `VisionCutout.subject`가 `nil`로 떨어지고(`Subject`·`Sokcho`·`FrostedPoster`가 밝기 `autoMask` 91.8%로 후퇴, 포스터 하단 블루 배경 0.06%) 있던 문제를 발견해 `VisionCutout.greyMask(from:)`(`Cutout.swift`)와 단위 시험(`CutoutTests.visionFloat32AndUInt8MaskBuffersConvertToGreyImages`, 시뮬레이터 3스위트 43/43 통과, 전체 단위 총 1,313개/1,297 통과 기준)으로 즉시 수정·재설치했다. 수정 후 11 Pro 실기기에서 `vision_subject_coverage = 22.85%`, 포스터 하단 블루 배경 **54.04%**, 1800px 미리보기 **+31.48ms**(목표 ≤+40ms 통과), 12MP HEIC 콜드 저장 0.568s → 1.182s(추가 메모리 +71.1MB, 5.51MB 정상 파일) 확인.
  - 11 Pro 실기기 자동 벤치(`FilterBench`): Chart 34 실파일(`phone.cube`·`pad.cube`, 각 1,186,312B 33³ sRGB) 격리 가져오기 243.5ms·동일 제목 2개 별도 ID 복원·사진 HEIC 저장(`mean_dE = 12.29`)·SDR 영상(`4.042s → 4.041s`, 오디오 1트랙)·HLG 10비트 HDR(`ITU_R_2020`+`ITU_R_2100_HLG` 10비트 보존) 통과; MobileSAM CPU(`load 426.7ms / embed 744.3ms / mask 327.3ms`, 20.95%); 하드웨어 인코더 3종(`h264_8`·`hevc_8`·`hevc_10` 모두 `using_hardware = true`); 영상 내보내기 `verify` 유효 15/15(`4.09×~9.23×`) 및 취소·복구 `cancel` 5지점 + 후속 4건 전원 통과; `bokki-byoa-filter://connect` 딥링크 기동 및 일반 기동 성공.
- **Gallery Light + `A1` 단순화 레이아웃(`Looks | Tools` 2모드 분리)**(2026-12-24, 미커밋): 대표 승인("좋다 진행해") 반영. 모든 기존 메뉴와 `bokki.filter.*` 식별자를 유지하면서 `#F6F6F4` 중립 배경·`#141413` 잉크·시스템 산세리프·`"Save"` 캡슐 버튼·화이트 글래스 코너 버튼·드래그 중에만 보이는 Before/After 배지·연결선 없는 4:5 필름 타일·밑줄 그룹 탭·2줄 고정 헤더(인라인 강도)·기본 접힌 Scopes·4×2 `Tools` 카드 격자·하단 `[Looks | Tools]` 스위처를 구현했다. 시뮬레이터(`BOKKI-Filter-Test`) 회귀:
  - `BOKKIFilterTests`: **1,296 통과 · 0 실패 · 16 건너뜀**(1,312개, 동적 파라미터 포함 1,386회 실행, `AlbumBatchTests` 기존 QoS 경고 1건; 12-25 `CutoutTests` +1건 추가 후 1,297/0/16).
  - `BOKKIFilterUITests`: **61 통과 · 0 실패 · 10 건너뜀**(71개: 전체 실행 60/1/10 → `AlbumUITests`에서 기본 접힌 `facts`를 `Tools → Scopes`로 열어 확인하도록 보완 후 2/2 통과). 세로·가로·`AccessibilityXXXL`·`qr-trim-hint` 스크린샷 육안 검수 완료.
- Chart 34 sRGB `.cube` 실파일(`phone.cube`·`pad.cube`, 각 1,186,312바이트·33³·`TITLE "BOKKI Photo Look v1"`·값 0~1·`#BOKKI_BACK` 없음)과 기존 사진 적용·저장 기록을 대조했다([인계 기록](next-prompt.md)). 2026-12-23 시뮬레이터 단위 검증(`UserLooksTests`·`ChartLUTVideoTests`)에 이어 2026-12-25 11 Pro 실기기에서 실파일 가져오기·재열기·사진 HEIC·SDR 영상·HLG 10비트 HDR 태그 보존을 모두 확인했다.
- BYOA 연동 점검(2026-12-25): 공용 `BOKKI BYOA 1.0(26)`은 2026-12-24 App Store 출시(`READY_FOR_SALE`) 완료됐고 라이브 허브(`bokki-byoa.axony99.workers.dev/.well-known/oauth-authorization-server`, `/browser`)·방침 4경로·마켓 목록 모두 HTTP 200, `check_bokki_looks.py` 5앱 차이 0을 재확인했다. 단, **11 Pro에 깔린 `BOKKI BYOA`(`com.bokki.byoa.manager`)가 아직 구형 개발판 `0.1.0(7)`**이라 실제 관리 코드 Paste 시험 전에 App Store `1.0(26)`으로 업데이트해야 한다.

### 남은 개발과 결정

1. **BYOA 실기기 검증**. 18 Pro Max의 관리 앱 1.0(26)에서 등록하고 승인된 외부 AI의 단회 미리보기 수신·취소·수동 저장을 확인한다. 11 Pro는 관리 앱 업데이트 후 진행한다.
2. **대표 결정 대기**: Chart 34처럼 `TITLE "BOKKI Photo Look v1"`이 같은 `.cube` 2개가 `Yours`에 동일 이름으로 표시되는 점을 구분하도록(예: 파일명 병기·접미사) 바꿀지 여부. (Release `BOKKI_BYOA_HOST` 주입 및 TestFlight `1.0.4(40)` 커밋·업로드는 2026-12-26 완료)
3. 프로스티드 포스터의 실기기 Vision 분리 및 1800px/12MP 성능 측정은 11 Pro에서 완료했다(2.1절). 남은 것은 대표의 11 Pro 화면 육안 검수(3절)와 출시·운영 결정(1·6절)이다.
4. Chart에서 자동으로 LUT를 보내는 기능은 미구현이다. 브리지 AI01은 12월 20일 정정으로 보류 중이다.
5. `server/` 테스트의 `api.test.js`·`attest.test.js` 2건은 `server/node_modules/@cloudflare/workerd-darwin-arm64/bin/workerd` 바이너리 부재(2026-12-20 18:49 빈 폴더)로 실행 불가 상태다(순수 단위 28건 통과, 서버 코드 변경 없음).

### 다음 시험 순서

- [x] ~~RC6에서 중단된 영상 시험을 먼저 재현하고 전체 단위·UI를 실행한다.~~ (2026-12-23 완료: 단위 1,295/0/16, UI 61/0/10; 2026-12-24~25 Gallery Light + `A1` + SDK `1.0.0` + `Float32` 수정 반영 후 단위 1,297/0/16, UI 61/0/10)
- [x] ~~실기기에서 Chart 34 sRGB 실파일 가져오기·재열기·강도 0/10 사진·SDR 영상·오디오·HLG 10비트 HDR 태그 보존을 자동 검증한다.~~ (2026-12-25 11 Pro `-BokkiBench chart34` 완료: 4.1·4.2절. `Yours` 동일 제목 UI 육안 확인과 D-Log 실물 짝 촬영은 별도)
- [ ] 11 Pro에서 `BOKKI BYOA`를 App Store `1.0(26)`으로 업데이트한 뒤 관리 코드 등록(Paste) → 승인한 외부 AI `preview_look` 수신 → 미리보기 → 취소·수동 저장 경계를 확인한다(Filter는 이미 `1.0.0` SDK 운영 호스트 빌드가 설치되어 열려 있음).
- [ ] 3절의 Gallery Light + `A1` 실기기 터치·육안 확인 및 사진·영상·QR·Creator·편집 실기기 회귀, PostHog 실기기 이벤트 확인을 마친다. 결과는 4절에 기록한다.

## 1. 대표가 할 일 / 대표 결정 대기

질문은 질문 도구로 한국어 객관식(추천 먼저)으로 묻는다. 아래 선택지는 그대로 쓸 수 있게 적었다.

- [ ] **39 이후 AI Agents** — 연결 화면과 미리보기 승인·취소 승인 완료. 설치별 마켓 계정과 구분되는 BYOA 기기 인증 경로 개발. 2026-12-19 공용 BYOA가 Filter `preview_look` 전용 발급자 등록(30일 유효) 및 관리 기능 운영 활성화를 보고했다. 지정 호스트를 포함한 production App Attest 서명의 1.0.4(39) 개발본을 11 Pro에 업데이트 설치했다. 대표 직접 Connect this app 승인으로 운영 기기 인증 1·활성 Filter 세션 1·`preview_look` 단일 권한을 공용 BYOA가 확인했다. 관리 코드 등록·AI 계정 승인과 실제 도구 호출 대기. 키 회수·재접속·동시 요청·승인 후 변경·실기기 확인 및 배포 전 개인정보 문서 재검토 필요.
- [ ] BYOA 실기기 관리 위임 수정(2026-12-19) — 대표 제공 11 Pro 화면 녹화에서 기기 인증 성공 후 관리 코드 확인 창 없이 관리 앱 전환·Paste 비활성·관리 앱 0개 확인. 서버 관리 코드 발급·등록 0. BYOA 공용 SDK에서 같은 행의 두 버튼 동작 분리, 사용자 확인→코드 발급 성공→붙여넣기 저장→관리 앱 자동 전환으로 보완. Filter는 AI Agents 전면 화면에서 현재 사진의 기존 `preview_look` 후보를 5초 간격·최대 12회 조회하고 수신된 미리보기를 표시하도록 보완. macOS actor 합성 8/8 및 최신 iOS Debug 서명 빌드 통과. 11 Pro 잠금 반환·수정본 업데이트 후 실제 관리 등록과 외부 AI 단회 요청 검증 필요.
- [ ] BYOA 관리자→Filter 직접 열기(2026-12-20) — `bokki-byoa-filter://connect`의 신규 URL scheme을 등록했고 기존 AI Agents 설정 화면으로만 연결한다. 전용 iOS 27.0 시뮬레이터에서 FilterLinkTests 12/12, UI 수동 진입·취소/적용 및 링크 진입 2/2, 기존 사진과 선택한 Seoul 룩 유지 강화 UI 재검사 1/1 통과. 중복 주소를 받은 뒤 돌아와 같은 사진·룩 유지, 스크린샷 확인 완료. 실기기에서 운영 관리 앱의 Open 단계 및 승인 흐름을 확인한다. 시험 결과 외장 `tmp/byoa-connect-link/link-test.xcresult`, `warm-link.xcresult`.
- [ ] BYOA 담당 세션이 운영 Worker `031052a2` 반영 및 Filter 발급자 425일 갱신을 보고했다. 공용 소스에서 전체 발급자 순회 및 Filter 세션 조회 허용을 확인했다. 실기기에서 기존 세션의 로컬 기한이 지난 뒤 서버 기한을 조회하여 복원하는지와 회수 시 복원되지 않는지 확인한다.
- [ ] BYOA 외부 AI 실제 연동 후속(2026-12-20) — 공용 `Docs/MANAGER-01.md`에 일반 고객용 관리 앱의 제품 열기 및 원격 MCP 미지원 피클의 브라우저 연결 경로(다른 기기에서 10자리 요청→iPhone 관리 앱 승인→브라우저 승인 확인)가 준비됐다. Filter 기기 인증 성공과 관리 위임·외부 AI grant·실제 요청 수신은 별개다. BYOA 담당에게 최신 운영 배포/무료 D1 한도·실제 비식별 권한 집계를 재확인하고 최신 서명 관리 앱으로 업데이트한 뒤 대표가 직접 등록 및 서비스 권한 승인한다. 승인된 외부 에이전트의 `preview_look` 후보 요청을 합성 사진에서 확인하고 AI Agents 수신 표시/기존 룩 유지/수동 저장 경계를 대조한다. 실제 사용자 계정·미디어·비밀의 외부 전송 또는 유료 호출 없음. Talk 내부용 계정은 사용하지 않는다.

2026-12-20 13:02 KST 재개 환경 — main `9cc4f65` 원격 일치 확인, 기존 문서 두 파일의 미커밋 변경 보존. 다른 세션의 승인된 정리 뒤 외장 HDD 약 261GiB·내장 약 132GiB 여유(계속 변동), Filter RC6 빌드·선택 시험을 마치고 작업 볼륨 정상 분리. `PreservedEvidence20261220`, 배포본·서명 앱·시험 결과·원본과 소스 보존. 11 Pro는 사용하지 않았으며 기기 일정·잠금·대표의 직접 승인과 최신 관리 앱 빌드 확인 뒤 설치한다.

**대표가 직접 할 일**
- [ ] **실기기 확인**(아래 3): 먼저 3.1(TestFlight 1.0.3(35))의 민감 사진 검사·카카오톡 버튼, 그다음 3.2(다음 빌드 후보, main)의 꾸미기 글자·도구 줄. 결과를 날짜·기기·빌드와 함께 알려 주면 이 파일에서 지운다.
- [ ] **D-Log 짝 영상 촬영**(Osmo Action 6): 삼각대로 같은 위치·화각에서 D-Log와 일반 모드 짝을 찍어 카드 원본으로 준다. 촬영 조건은 [dlog-action6.md](dlog-action6.md) 끝. 받으면 3.7의 `dlog_fit.py`를 돌린다.
- [ ] **출시 후 운영 점검** — 6의 User filters 운영(`community_pull.py --shipped`는 승인 룩이 있을 때만), 아래 카카오 결정, App Attest 증명 비율 보기.

**대표 결정 대기**
- [ ] **카카오톡 OPEN IN APP 버튼을 실제 사이트에 올리기**(대표 확정 2026-12-14: 3.1 카카오톡 실기기 확인 통과 후 올림): 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함, 미리보기 kakao-test.bokkiyaw.pages.dev)에만 있다. 1.0.2 이하 앱은 `bokkifilter://`를 모른다.
- [ ] **App Attest를 강제로 켤 때(`ATTEST_REQUIRED=1`)**: 관리 페이지 Points 탭(또는 `GET /v1/admin/attest`)의 날짜별 증명 비율을 보고 정한다(대표 2026-12-02). 선택지: ① (추천) 최근 7일 좋아요·받기의 증명 비율이 95% 이상이면 켠다 ② 계속 기록만 ③ 지금 켠다. 켜면 증명 없는 행동은 포인트가 없고, 증명한 계정 만들기는 IP당 하루 30개([community.md](community.md) "켜는 순서"). 앱은 1.0.1(2026-12-01 판매)부터 증명을 보낸다.
- [ ] **지우개 모델**: MI-GAN 512(MIT)를 직접 Core ML로 바꿔 아이폰 11 Pro CPU에서 512×512 한 번이 1초 안이면 PatchMatch 대신 쓸까. ① (추천) 재 보고 정한다 ② PatchMatch 그대로 ③ LaMa(약 40MB 6비트)도 같이 잰다. 조건은 [release.md](release.md) "지우개 모델".
- [ ] **보정 Done 뒤 원본으로 되돌리기 버튼**(Photos의 Revert 같은 것, 새 컨트롤): ① (추천) 지금은 만들지 않음(Undo·프로젝트로 충분) ② Retouch 화면에 Revert 추가.
- [ ] **워터마크를 HDR 게인맵에도 찍을까**: 지금은 SDR 표시 기준이라 게인맵에는 안 찍힌다. 3.5 "사진 일반"의 HDR 워터마크 확인 뒤 ① (추천) 그대로(SDR에만) ② 게인맵에도 찍는다.
- [ ] **맥(아이패드 앱 그대로)에서 App Store 제공 켜기**: 3.2의 맥 확인이 끝난 뒤 ① (추천) 켠다 ② 아이폰·아이패드만.
- [ ] **UI/UX 레퍼런스 사이트 목록을 AGENTS.md·docs에 상설 링크로 둘지**(비야 브리지 20261208-2041 회신): ① (추천) 두지 않음(브리지 done 문서로 충분) ② docs에 링크 한 줄.

**조건이 생기면 하는 결정(지금은 할 것 없음)**
- 계정을 지운 사람의 승인된 룩: 대표가 새 이름을 지어 다음 업데이트에 넣는다(대표 2026-12-02). `python3 Scripts/community_pull.py --rename <등록 id>="새 이름"`. 승인된 룩이 0개라 지금은 없음.
- 개인정보 라벨 Coarse Location: 심사에서 국가 항목을 물으면 그때 더한다(대표 2026-12-02). 지금은 그대로.
- 사진 앱 공유 시트 확장([idea.md](idea.md) 1.1 후보)을 시작할 때: 대표 계정으로 개발자 포털에서 App Group `group.com.bokki.filter`를 만들고 `com.bokki.filter`와 확장 번들 ID에 연결한다(API로 못 만든다).

## 2. 구현 현황과 후속 개발 조건

### 2.1 프로스티드 글래스 분할 포스터 — 1단계 구현 끝(2026-12-10, ec14aa1), 남은 확인

- **한 것**: `Decoration.poster`, Decorate > Frame "Frosted" 타일(`bokki.filter.decor.frame.frosted`) + 단어 칸(`…frostedWord`, 기본 BLOOM, 24자), 다른 프레임과 하나만 선택, 엔진 `FilterEngine.finishing`(자르기 → 포스터 → 마무리, 포스터 없으면 바이트 동일)을 미리보기·저장 둘 다에, 마스크는 `cutout.mask` 또는 `splitMask`, `renderKey`에는 `DecorDesk.poster`만. 설계는 architecture.md "프로스티드" 문단.
- **시험**: `FrostedPosterStageOneTests` 12개 신규, 해당 3스위트 65/65 통과, `DecorateUITests` 5/5 통과(새 `testFrostedPosterTileAndWord`, 스크린샷 육안 확인 2026-12-10). **2026-12-25 iPhone 11 Pro(iOS 27.2.1) 실기기 검증 및 수정 완료**: `VNInstanceMaskObservation` `OneComponent32Float` 버퍼에서 `.L8` 변환이 `nil`을 내던 버그를 `VisionCutout.greyMask(from:)`로 고쳐 인물 마스크 분리(`22.85%`)와 하단 블루 배경(`0.06% → 54.04%`, 인물·타이포 `45.96%`)을 확인했고, 1800px 미리보기 추가 시간 **+31.48ms**(29.68ms → 61.16ms, 목표 ≤+40ms 통과), 12MP(`4032×3024`) 콜드 저장 0.568s → 1.182s(콜드 Vision 분리 포함 +0.614s, 추가 피크 메모리 +71.06MB, 저장 HEIC 5,513,806B 유효)를 측정했다(`CutoutTests` 포함 43/43 통과).
- **남은 것**:
  - [ ] 실기기 UI에서 대표가 사진 앱 저장 결과를 눈으로 한 번 확인한다(3.2 프로스티드 포스터 항목).

### 2.2 PostHog 분석 마무리 (구현 끝, 2026-12-10, 2d827e1)

- **목적**: 익명 사용 기록(`app_open`·`screen_view`·`feature_used`·`error`·`perf`)으로 사용 패턴·오류·성능을 본다(비야 브리지 `inbox/20261208-0946-posthog-analytics-sdk.md`, 대표 2026-12-08). 새 컨트롤 없음. 키가 없으면 SDK를 켜지 않는다.
- **구현(2026-12-10)**: `BOKKIFilter/Analytics/FilterAnalytics.swift`(닫힌 이벤트·속성 허용 목록·구간화·키 처리·PostHog 연결)·`FilterAnalytics+Editor.swift`(화면·패널 판별, 저장 결과), `Config/PostHog.xcconfig`(키 비움, git이 무시하는 `PostHog.local.xcconfig`를 읽음), `project.yml`(posthog-ios 3.59.3 이상, 앱 대상만), `Info.plist`(`PostHogAPIKey`·`PostHogHost`), `PrivacyInfo.xcprivacy`(Product Interaction·Performance Data·Other Diagnostic Data, 연결 안 됨·추적 아님). 자동 수집·세션 리플레이·설문·오류 자동 수집은 모두 끔, `personProfiles = .never`, GeoIP 끔, `distinct_id`는 설치마다 무작위 UUID(마켓 계정과 무관). 키가 비었거나 XCTest 아래이거나 `-Bokki…` 인자로 띄운 디버그 실행이면 SDK를 켜지 않는다. 설계는 architecture.md "분석".
- **요청과 다르게 한 것(대표 확정 2026-12-14)**: ① 라벨 항목 3개(`Product Interaction`·`Performance Data`·`Other Diagnostic Data`) 유지 확정. ② `look_kind` 값은 BOKKI CAM과 같은 `city_lut`·`recipe`·`custom`·`none`에 `community`를 더했다.
- **연결 안 한 이벤트**: look reset, points earn, chart target_send(이 앱에 해당 동작 없음).
- **남은 것**: 대표 할 일 1(키·라벨 3항목·웹 방침), 키를 넣은 디버그 빌드로 실기기 확인 3.2 "분석", 키 없는 빌드에서 네트워크 요청 0 실기기 확인(코드상 키 없음 시 SDK 미시작 재확인 2026-12-14).
- **끝난 기준**: 키 없는 빌드에서 네트워크 요청 0, 키 넣은 디버그 빌드에서 PostHog Live events에 `app: "bokki-filter"` 이벤트가 오고 금지 필드(사진·파일 이름·룩 이름·닉네임·토큰·UUID 꼴 문자열)가 없다.

### 2.3 그 밖의 코드

- [ ] FX1228 · Chart 담당 보고상 QR 36/36 일치. 108개 색 비교 중 10개는 채널 오차 3 초과. Valparaiso 강도 10 청록의 R 차이부터 확인하고 실기기 사진·영상 저장 및 Editor·Encoder 지원을 대조한다.

- [ ] **strict concurrency 남은 경고 하나**(2026-11-24부터 앱 대상 `SWIFT_STRICT_CONCURRENCY: complete`, 경고만): `VideoFilter.previewComposition`의 `AVMutableVideoComposition`(iOS 26 지원 중단). 새 `AVVideoComposition(applyingFiltersTo:)`는 만든 뒤 `renderSize`·색 태그를 바꿀 수 없어 작은 미리보기 크기와 HDR 태그를 못 준다. 맞는 대체 API가 생기면 바꾸고 HDR 영상 미리보기(3.5)를 다시 본다. `PictureSurface`의 `loop`·`firstFrame`은 `nonisolated(unsafe)`로 고쳤다: 실기기 영상 반복 재생은 3.5에서 본다.

## 3. 실기기 검증

- [ ] 46에서 BYOA 관리 앱 미설치 시 스토어 안내, 설치 시 연결·승인·복귀와 기존 세션 복원을 확인한다.
- [ ] 46 편집 화면을 iPhone·iPad에서 큰 글자와 VoiceOver로 확인한다. 가로·세로 하단 탭, 도구 선택, Film·Digi, 저장 성공 체크와 부분 실패 안내를 비교한다.
- [ ] CAM에 요청한 공용 oldPrint 세로선 제거 반영 후 Naples 사진 미리보기와 저장본을 비교한다.
- [ ] 아이패드·아이폰에서 누끼 선택 영역과 배경 전환 시 썸네일 체크와 상단 편집 대상 표시, 재탭 시 해제, 비교·저장 시 안내 제외 확인.
- [ ] 44에서 아이패드 세로·가로와 레이어 Filter 탭의 Film·Digi, 함수 기호와 PRO 오른쪽 아래 고정, Favorites 옆 ƒ(x) 그룹의 첫 항목과 영상 제외 조건, 새 먼지 효과의 선 제거 및 기존 편집 복원을 확인한다.

- [ ] 42 이후 개발본에서 손상된 동영상 가져오기 후 기존 편집 유지, 단일 Temp 재저장, 앨범·혼합 미디어 전환, 사진 권한 회수 시 실제 저장 수를 확인한다.
- [ ] 4K 영상 장식 60개와 구간 전환, 연속 내보내기의 메모리 최고값·해제, Trim 목표 용량, 테두리 포함 HDR 사진의 밝기와 확대 크기를 실기기에서 대조한다.
- [ ] BYOA 장기 자동 갱신과 재연결 유예 기간 경계에서 실기기 동작 확인.
- [ ] BYOA 승인 중 회수·재등록 시 앞선 명령이 사라지는지 확인한다. 기존 42의 실기기 검증과 별도다.

- [ ] **2026-12-26 Decorate 120Hz GPU NLE 캔버스 · 손글씨 세그먼트 · 이모티콘 · 동영상 세그먼트 타임라인** — 실기기(`iPhone 18 Pro Max` ProMotion 120Hz · `iPhone 11 Pro` 60Hz)에서 ① 텍스트·이모티콘·스티커·손글씨 세그먼트 드래그/두 손가락 핀치·회전/우하단 핸들(`↘`) 조작 시 지연 없이 손끝을 즉시 따라오는지 ② 좌상단 삭제(`×`)·우상단 복제(`+`)·좌하단 좌우반전(`⇄`) 코너 핸들과 인스펙터(`Duplicate`·`Flip`·`Center`·`Back`·`Front`·`Delete`, `Opacity` 10~100%), 가로/세로 정중앙 및 45° 각도 마그네틱 스냅 가이드라인·햅틱 ③ `Draw` 탭에서 여러 획 필기 후 `Move`로 전환해 손글씨 세그먼트를 비정방(16:9·4:3) 사진/영상 위에서 회전·확대해도 왜곡이 없는지 및 `+ New` 별도 세그먼트 분리 ④ 단일 동영상(SDR·HLG HDR)에서 `Decorate` 진입(4탭 `Text | Emoji | Stickers | Draw`), `Timeline` 시작~끝 핸들 드래그 시 실시간 프레임 스크러빙·재생 중 등장/퇴장·저장 영상의 구간별 오버레이 합성과 오디오/HDR 태그 보존을 확인한다.

- [ ] **2026-12-24~25 Gallery Light + `A1` 단순화 레이아웃(`Looks | Tools` 2모드) · 하단 우측 `Undo · Redo · Reset` · 여러 장 좌우 하단 썸네일 탭 이동 · 동영상 첫 프레임 썸네일 및 재생 중 슬라이더 반응** — 실기기(`iPhone 18 Pro Max`·`iPhone 11 Pro`) 세로·가로에서 `#F6F6F4` 중립 배경과 사진 색감, `"Save"` 캡슐 버튼·화이트 글래스 코너 버튼, 비교선 드래그 중에만 뜨는 Before/After 배지, 4:5 필름 타일과 밑줄 그룹 탭, 동영상(SDR·Dolby Vision HDR) 열기 직후 첫 프레임 하단 필터 썸네일 즉시 표시, 재생 중 인라인 강도 슬라이더·전후 비교선·Adjust·Enhance·Trim 드래그 시 끊김 없는 실시간 반영, `Looks ↔ Tools` 전환 시 사진 고정, 하단 우측 `Undo · Redo · Reset` 터치감과 `Reset` 후 `Undo` 복구, 여러 장 열었을 때 좌하단·우하단 작은 썸네일 탭으로 좌우 넘기기, 4×2 `Tools` 카드(8종) 및 `Scopes` 기본 접힘/열기, Dynamic Type 큰 글자와 iPad/Duo 배치를 확인한다.

- [ ] BYOA-MANAGER-02 · 운영 인증 후 관리 상태·권한 수·만료·오류, 미설치 안내 및 관리 앱 전환·복귀 후 편집 유지 실기 검증. Filter 자체 PIN 없음.

- [ ] 39 이후 개발본 · Export options → AI Agents에서 단일 사진 및 일반 영상 추천을 취소한 뒤 편집 보존, 승인 후 편집만 변경, 기존 저장 버튼으로 결과 확인. 작은 화면 및 iPad에서 글자·스크롤 확인.

- [ ] REAL5 · 12월 18일 CAM 실촬영 재개. 대표가 기기에서 직접 지정한 시험용 원본과 처리본만 비교한다. 공용 11 Pro에서 새 시험 촬영만 기기 안에서 쓴다. 같은 SDR 사진 한 장 및 SDR 영상 한 편을 CAM과 Filter의 기존 저장 경로에서 각 5종 0.8·얼굴 보호 끔·원본 크기로 처리한다. Chart는 저장 기능이 없으므로 같은 원본·동일 영상 프레임의 사진 미리보기로 구분한다. 기기 내 동일 테스트 호스트 연결을 먼저 확인하며 기존 사진 탐색과 식별자·미디어 전송은 금지한다. BOKKIFilterTests/VideoPreviewTests.swift의 SavedLookComparison으로 방향과 크기, 실제 공통 PTS를 확인하고 긴 변 640 이하 Display P3 8비트 채널 절대차 평균·p95·최댓값만 기록한다. 서로 다른 결과는 원본/보정 전후, 색 태그, 재인코딩을 구분해 원인 수정 후 재측정한다.
- [ ] QR v2 · Filter 39, Chart 1.1.1(8) 지원. 실물 기기의 Normal 영상에서 5개 도시·강도 1/8/10·프로젝트 재열기·저장본 중복 방지와 v1·M·0 기존 색 유지 확인.

- [ ] 2026-12-18 Seoul·Otaru·Jeonju·Rome·Tokyo 장면 분석 · 새 SDR 사진과 영상, 어두운 실내에서 창밖으로 움직이는 영상에서 강도 0·8·10 미리보기와 저장본, 깜박임과 재생 속도를 11 Pro·18 Pro Max에서 확인한다. 구형 프로젝트·QR·HDR 색 유지와 새 프로젝트 재열기도 확인한다.

- [ ] 2026-12-18 미리보기 고정 · 작은 iPhone과 iPad에서 사진·재생 중 영상의 Original ↔ 도시 룩 반복 선택, 사진·영상 길게 누르기와 해제 직후 빠른 룩 전환, 같은 영상 재열기, 비교선 이동, 여러 장 도구 줄 가로 스크롤과 카운터 고정, 큰 글자와 동작 줄이기를 확인한다.

- [ ] ADAPT1217 · 사진과 영상을 함께 선택해 Match colors를 켜고 혼합광 실내·설경·단색광을 비교한다. 클립의 밝은 표본이 흰색으로 날아가는지, 색온도와 노출이 흔들리는지 본다. 단일 선택·꺼짐은 기존 결과와 비교한다.
- [ ] 적응형 도시 5종의 실제 촬영본과 Chart 표본 차이, P3 M 강도 0 입력 변환 유지, 기기에서 구형·Seoul 전용·5종 프로젝트 수동 및 자동 저장 후 재열기를 대조한다.

- [ ] 2026-12-15 Creator 실기기 검증. 11 Pro의 이전 개발판은 첫 안내에서 테스트 전용 파일 선택 대기 중이다. TestFlight 38에서 CAM 링크 수신 후 2분 안에 + → Files로 BOKKI Creator 또는 부모를 선택해 자동으로 이어 열기, 시간 초과 후 연결만 하기, 재실행 후 UUID 링크와 단일 파일 열기 확인. Photos 제한·거부·삭제·클라우드 전용·폴더 이동·교체, 처리본 누락과 연사, 기존 편집/저장 보호, 자동 저장 없음, 수동 프로젝트에 원본 사본 없음 확인. 출시 전에 홈페이지 담당과 로컬 폴더 북마크·Photos 참조 보관 설명을 대조한다.
- [ ] 2026-12-15 다섯 앱 실기기 검증. 단일 QR 영상 프로젝트를 수동·자동 저장하고 재실행 후 룩 변경·강도 0·Trim·기종별 LUT 누락 차단을 확인한다. Chart로 연 미인식·기처리 영상 안내, Creator의 Photos 거부·제한 후 재열기와 클라우드 원본 안내를 확인한다.
- [ ] 18 Pro Max 연결 후 전용 기기 잠금과 공용 빌드 잠금으로 순차 검사. 먼저 합성 SDR 709/601·HLG·10비트·세로 29.97·오디오와 고성능 5개 룩 표시 조건을 확인한다. 실촬영은 해당 기기 사용 승인 후 CAM의 단일 테스트 프로젝트에서 새 원본·처리본의 색상 태그를 읽고 HLG 기록 여부를 우선 확인한다. Filter에서 처리본 중복 적용 방지, 원본 수동 저장 및 재열기, Editor → Encoder에서 복사·렌더·혼합별 시간·색·QR·렌즈 표식을 비교한다. 실물은 기기에만 두며 접근 권한이 없으면 해당 단계만 보류한다.
- [ ] 2026-12-15 CAM → Filter → Editor: CAM 원본과 처리본 한 장씩, 구형 파일·부분 룩·RAW 짝·강도 0과 소수값·고성능 미지원 기기 확인. 원본만 룩 복원, 처리본 중복 안내, Chart 보정 한 번, 즐겨찾기 보존, 저장 후 HEIC/JPEG/MOV 재가져오기, Editor 단일 MOV와 혼합 영상의 표시·HDR·회전·소리 확인. Pocket 3 긴 파일명, QR 영상의 Trim 안내, Natural 원본·현상본 짝과 촬영 시각 중복도 확인.

- [ ] 2026-12-15 BOKKI LOOK: Pocket 3·Action 6 각각 Normal/D-Log M 첫 2초 QR, 0·8·10 강도, 잘못된 QR, 파일 누락 시 저장·공유 차단, 등록·교체·재실행, 미리보기와 저장 일치, 저장본 재가져오기 시 QR 중복 적용 방지, 기존 프로젝트·일괄·즐겨찾기 유지 확인. Chart 링크로 처음 실행·구매 화면 종료·빈 편집기에서 선택기 열림, 편집·저장 중 기존 작업 유지 확인.


**공통**: 공용 아이폰 11 Pro(00008030-001628201AD2802E)는 `mkdir /tmp/bokki-device-00008030-001628201AD2802E.lock`으로 잡고 끝나면 `rmdir`. 확인하면 날짜·기기(iOS 버전)·빌드·숫자(시간·메모리)를 적고 항목을 지운다. 실패하면 증상·재현 단계·스크린샷 경로를 항목 아래에 적고 남긴다. 판매 중 1.0.3(35), TestFlight 1.0.4(37). 빌드에 무엇이 들었는지는 [release.md](release.md) "TestFlight 기록".

### 3.1 1.0.3(35)에서 먼저 볼 것 (App Store 1.0.3이나 TestFlight 35)

- [ ] **올리기 전 민감 사진 검사**(`SensitivePhotoCheck`, 1.0.3(34)부터 권한 들어감, 2026-12-03 서명 확인): 아이폰 설정 > 개인정보 보호 > 민감한 콘텐츠 경고를 **켠** 채 ① 마켓 Share로 보통 사진(풍경·음식)을 올린다 → 그대로 올라간다 ② 프로필 사진을 보통 사진으로 바꾼다 → 바뀐다 ③ 경고를 끈 채 같은 것 → 그대로 올라간다. 기록: 기기·iOS·빌드, 올리기 걸린 시간(검사로 늘었는지). 민감한 사진은 시험하지 않는다(필요하면 Apple 시험 방법 확인 뒤).
- [ ] **카카오톡에서 필터 링크**(앱 전용 주소 `bokkifilter://f/<id>`, 1.0.3(35)): ① TestFlight 35를 깐 아이폰(지난번 아이폰 18 Pro Max)에서 카카오톡 채팅에 `https://bokkiyaw.com/f/<마켓에 있는 id>`를 보내고 누른다 → 홈페이지 카드가 열린다(카카오톡이 자기 안 브라우저로 엶, 예상된 동작) ② 시험 사이트 kakao-test.bokkiyaw.pages.dev의 같은 카드에서 OPEN IN APP 버튼 → 앱이 열리고 마켓 위에 그 룩 카드가 뜬다(앱이 꺼져 있을 때·켜져 있을 때) ③ 메모 앱에서 같은 https 링크 → 앱이 바로 열린다(Associated Domains). 지난 기록(2026-12-04, 아이폰 18 Pro Max, 맥에서 설치한 커밋 전 1.0.3(34)): 메모 앱 → 앱 열림, 카카오톡 → 홈페이지 카드, `kakaotalk://web/openExternal` 버튼 → 앱 못 엶(실제로 눌렀는지 미확인), `bokkifilter://` 버튼 → 앱 열림. 통과하면 1의 카카오 결정으로.
- [ ] **Share Link·필터 링크**(1.0.3(34)부터): 마켓 카드 … 메뉴 → "Share Link" → 공유 시트에 `https://bokkiyaw.com/f/<id>`. 메시지로 보낸 링크를 앱이 깔린 다른 폰에서 누르면 그 룩 카드가 열리는지, 지운 룩의 링크는 "This look is no longer on the Filter Market."인지, 앱 없는 기기·PC 브라우저에서는 전후 사진 카드인지.

### 3.2 TestFlight 1.0.4(38)에서 볼 것 (또는 디버그 빌드)

- [ ] **Adjust Auto 보정 UX·안전성**(2026-12-14, 미커밋): `Adjust` 탭 `Auto` 실행 중 로딩 표시(`ProgressView`)가 보이고, 적용 직후 가장 크게 바뀐 슬라이더로 포커스·스크롤이 이동하는지. 측정 중 다른 사진으로 넘기면 이전 사진의 Auto 값이 덮어씌워지지 않는지.
- [ ] **한국 감성 10종·Korea 칩·장면 태그(A안)**(2026-12-14): 아이폰 11 Pro, 디버그 빌드. ① 칩 줄에서 `Favorites` 바로 뒤 `Korea` 칩을 누르면 한국 도시 룩 13종(영상에선 Sokcho 제외 12종)이 보이고, 기존 느낌별 그룹(Clean·Warm·Cinematic·Cool)에도 그대로 있는지 ② 무료 7종(`Jeonju·Gangneung·Geoje·Suncheon·Mokpo·Chuncheon·Pohang`)은 PRO 배지 없이 워터마크 저장, PRO 3종(`Gyeongju·Yeosu·Gunsan`)은 PRO 표시 ③ 각 룩 선택 시 사진 정보 줄 아래에 장면 태그 1줄(`City · Street · Everyday` 등), Dynamic Type 최대·좁은 화면에서 2개 축약·말줄임, Original·가져온 `.cube`에는 줄 없음 ④ Filter Market 카드에도 베이스 룩 장면 태그 1줄 표시 ⑤ 각 룩 미리보기=저장(사진 12MP, 4K 30초 영상), 12MP 저장 시간·아이폰 11 Pro 메모리 증가 기록.
- [ ] **프로스티드 포스터 1단계**(2026-12-10, Backdrop 안내 2026-12-14): 아이폰 11 Pro, 디버그 빌드. 단계와 기대:
  1. 인물 사진 → Decorate → Frame → "Frosted" → 위 절반은 사진 그대로, 아래 절반은 파란 프로스트 포스터, 피사체는 우윳빛 유리, "BLOOM"이 피사체 뒤로 지나간다. 다른 프레임 타일은 꺼진다.
  2. 누끼가 있는 상태에서 포스터를 켜고 Cutout 탭을 열면 `Background` 타일 줄이 흐리게 보이고 "Covered by the Frosted poster while it is on." 안내 한 줄이 뜬다.
  3. 단어 칸에 다른 단어(예: SEOUL)를 넣는다 → 1초 안에 사진의 글자가 바뀐다. 스티커를 끌 때 사진이 깜박이거나 다시 그려지지 않는다.
  4. 자르기(4:5 등)를 한 뒤 Frosted → 경계가 잘린 사진의 절반, 유리가 피사체 위에 있다(어긋나지 않음).
  5. 저장 → 사진 앱의 결과가 화면과 같다(경계 위치·글자·유리). 12MP 저장 시간이 포스터 없을 때보다 15% 넘게 늘지 않는지 잰다.
  6. 사람이 없는 풍경 사진 → 아래 패널 전체가 프로스트로 나온다(오류 없음).
- [ ] **편집기 도구 줄과 꾸미기 글자**(f5acdef, 2026-12-09): 아이폰 11 Pro에서 2026-12-09 기기 UI 시험이 시작되지 못했다("Timed out while enabling automation mode", 15:12 UI 자동화를 켠 뒤에도; 폰 화면이 꺼졌거나 암호·신뢰 창 가능성). 대표가 나중에 손으로 보기로 함. 단계와 기대:
  1. 사진을 열고 이름 아래 도구 줄을 본다 → 버튼마다 44pt, 한 줄에 다 안 들어가면 옆으로 밀어 넘어가고 끝 도구(Faces·즐겨찾기·Decorate 등)까지 닿는다. 맨 왼쪽 접기(화살표) 버튼은 밀어도 제자리.
  2. 원본 비교를 켜 "Before" 배지가 뜨게 한다 → 왼쪽 위 프로젝트 저장·닫기(X) 두 버튼과 겹치지 않는다(옆에 자리가 없으면 버튼 아래로).
  3. Decorate → Text → Add Text → 키보드가 **바로** 뜨고 새 글자 상자에 입력된다(예전: 새 글자가 바로 지워짐).
  4. 키보드가 뜬 채로 Add Text를 다시 누른다 → 앞의 빈 글자 상자가 남지 않는다(지워진다).
  5. 글자를 입력하고 Done → 사진에 글자가 남고, 저장 사진에도 같은 자리·글꼴.
  기록: iOS·빌드(커밋), 세로·가로 각각.
  기기 UI 시험으로 다시 하려면: 폰 화면을 켜 두고 잠금 해제·"이 컴퓨터 신뢰"를 처리한 뒤 `DecorateUITests`·`LayoutUITests`를 기기 대상으로.
- [ ] **구매 직후 바로 열림**(80052c0, 2026-12-05, `Store.Entitlements.merging`): 샌드박스 계정으로 체험 시작·구매 → 닫자마자 화면이 체험·잠금 해제 상태(PRO 도구 진하게). 환불(샌드박스) 뒤 앱으로 돌아오면 PRO가 다시 잠기고 "Your purchase was refunded…".
- [ ] **Duo·아이패드·맥 배치**(2026-12-06~09): 시뮬레이터(BOKKI-Filter-Duo 접힘·반펼침·펼침, BOKKI-Filter-iPad13 세로·가로)에서 "Before" 배지가 버튼과 안 겹치는 것, Duo 펼침 옆 패널에서 도구 줄 밀어 넘기기·접기 버튼 고정·넘어간 즐겨찾기·Decorate 누르기·Add Text 키보드를 봤다(2026-12-09, iOS 27.0). 남은 것: **실기기 아이패드**에서 분할 화면(1/3·1/2·2/3)과 Stage Manager 창 크기 바꾸기 → 배치가 넓은↔쌓는 모양으로 바뀌고 잘리는 컨트롤이 없는지, 사진을 연 채 바꿔도 편집이 남는지.
- [ ] **맥(아이패드 앱 그대로)**: 맥북 에어(Apple silicon, 개발용 기기로 등록, 대표 승인)에서 디버그 빌드(`platform=macOS,variant=Designed for iPad`; 실행은 `.app`을 `Wrapper/`에 넣고 `WrappedBundle` 링크를 둔 묶음을 `open`). 2026-12-06에 본 것: 사진·룩 목록·그래프, 구매 화면(값이 스토어에서 옴), 파일 선택 창, 창 크기 바꾸기(1024×800, 856×995 모두 넓은 배치), 누끼 Subject. 남은 것: ① 저장(사진 보관함 권한 창, 사진 앱에 들어가는지) ② 영상 열기·룩·저장 ③ 마켓 목록·계정 만들기·좋아요 ④ 샌드박스 구매·복원 ⑤ 좁은 창(쌓는 배치)으로 줄였을 때 ⑥ 2.5의 Float32 마스크(Subject·Sokcho). 통과하면 1의 "맥 제공" 결정.
- [ ] **프로스티드 포스터**(2.1 구현 뒤): 아이폰 11 Pro에서 인물 사진 → Decorate → Frame → Frosted: 위는 사진, 아래는 유리 포스터에 "BLOOM", 경계가 부드럽고 피사체가 위아래로 이어지는지. 단어를 바꾸면 바로 다시 그려지는지, 3:4로 자른 뒤에도 50% 선이 저장 캔버스 기준인지, 저장 사진이 미리보기와 같은지, 누끼가 없을 때·사람이 없는 사진에서도 빈 그림 없이 나오는지, 프로젝트 저장·다시 열기. 12MP와 48MP 사진의 저장 시간·최고 메모리(`-BokkiBench`나 Xcode 메모리 게이지)를 포스터 켬/끔으로 각각 적는다. 무료 계정에서 타일이 흐리고 "part of PRO" 한 줄.
- [ ] **분석**(2.2 구현 뒤, 키를 넣은 디버그 빌드): 앱을 열고 사진 열기·룩 바꾸기·저장·마켓 열기 → PostHog Live events에 `app_open`·`screen_view`·`feature_used`·`perf`가 오는지, 속성에 사진·파일 이름·룩 이름·닉네임·토큰이 없는지. 키 없는 빌드에서는 `us.i.posthog.com` 요청이 0인지(Xcode 네트워크 또는 프록시). (구현 커밋 후 세부 갱신)

### 3.3 1.0.2(33)부터 들어간 것 (TestFlight 35 또는 App Store 1.0.2로 본다)

- [ ] **프로젝트 카드·임시 프로젝트**: 첫 화면 왼쪽 위에 저장된 프로젝트가 모두 세로 카드(그림·이름·개수·날짜)로 서고, 많으면 아래로 스크롤되며 + 버튼을 가리지 않는지(아이폰 11 Pro·가로·큰 글씨). 누끼·빛 효과를 준 작업마다 "Temp · IMG_xxxx"(여러 장이면 " +N")가 하나씩 남고 앞의 것이 지워지지 않는지, 사진 선택기로 고른 사진에서 보관함 권한을 처음 한 번 묻는지(거절하면 날짜·시각 이름), 임시 프로젝트를 다시 열어 고치면 새 카드가 생기지 않고 그 카드가 고쳐지는지, 카드 그림이 룩이 걸린 모습인지, 옛 프로젝트는 첫 사진이 보이는지, 길게 눌러 지우기.
- [ ] **누끼 화면·레이어 미리보기·Subject**: 누끼 화면 사진 아래 한 줄에 Subject · 도구 탭 · Done이 빛 패널과 같은 모양인지. Pick·Lasso의 Add·Remove 두 버튼이 한 번에 바뀌는지, Lasso Remove로 그린 부분이 빠지는지(Undo 한 번에 돌아옴), Clear·Undo·Redo가 사진 오른쪽 끝에 맞는지, 아이폰 11 Pro·큰 글씨에서 줄이 넘치지 않고 아이콘으로 줄어드는지. 뒷모습 고양이처럼 Apple이 못 찾는 사진에서 Subject가 무언가를 고르는지, 정말 못 고르면 시트 위에 안내가 뜨는지. 아이폰 18 Pro에서 룩 줄에 Athens·Edinburgh·London·Marseille·Seville이 보이고 아이폰 11 Pro에서는 안 보이는지(고성능 룩).
- [ ] **꾸미기·콜라주**(글자 포커스는 3.2): 이름 아래 Decorate로 패널이 열리고 사진 크기가 그대로인지. 글꼴 5개(특히 Script·Marker)가 저장 사진에도 같은 모양인지, 손가락으로 옮기기·두 손가락 크기·회전·모서리 핸들이 부드러운지(아이폰 11 Pro), 다시 누르면 편집. 스티커 12개가 사진 위와 저장 파일에서 같은 자리·크기인지(12MP·48MP). 낙서 Pen·Highlighter·Neon이 저장 파일에서 화면과 같은 굵기·빛인지, Undo. 프레임 White·Polaroid·Film·Shot info가 저장 파일 둘레에 붙고 사진 자체는 줄지 않는지, Shot info에 기종·렌즈·조리개·셔터·ISO가 맞게 나오는지(아이폰·미러리스 사진 각각, 정보 없는 스크린샷은 날짜만). 프로젝트로 저장했다 다시 열면 꾸미기가 돌아오는지, 자동 프로젝트에도 남는지. 콜라주: Collage 메뉴 → 2–9장, 템플릿·Freestyle·비율·간격·모서리·배경, 칸마다 룩, 누르고 끌어 자리 바꾸기, Save가 사진 앱에 4096px 한 장으로 들어가는지와 9장 걸리는 시간.
- [ ] **영상 도구·알고리즘 룩**: 영상의 반짝이 → Trim: 손잡이를 끄는 동안 그 프레임이 보이고, 놓으면 고른 구간만 반복 재생, 저장한 영상(단일·일괄 각 항목)이 그 구간만이고 소리가 맞는지. Enhance: 어두운 실내 영상에서 Low light·Reduce noise·Colour boost가 미리보기와 저장에서 같은지, 아이폰 11 Pro에서 4K 30초 저장 시간이 보정 없을 때보다 얼마나 느린지(숫자). Join: 영상 셋을 일괄로 열어 0.5 s 교차 페이드로 이어 붙여 보관함에 저장되는지, 세로·가로가 섞이면 첫 영상 크기 안에 맞춰지는지, 파일 앱 음악과 음악 보관함 노래(기기에 받은 곡)가 반복·끝 페이드로 들어가는지, 보호된·클라우드 곡은 안내, 음악 보관함 권한 문구. 사진: Light 탭 Flash(누끼 있을 때 그림자), Film 탭 Digicam·Comic이 12MP에서 미리보기와 저장이 같은지, 레이어마다 걸리는지.
- [ ] **자르기·조정·Auto**: 자르기·조정 버튼이 패널을 여는지. 비율 칩(1:1·4:5·9:16…)·모서리 끌기·90° 회전·뒤집기·Straighten이 손에 맞는지(손잡이 크기, 끄는 동안 격자). Done 뒤 사진이 잘린 모양이고 분할선 비교가 맞는지. 잘라 저장한 HEIC가 HDR(게인맵)을 지키는지(사진 앱 HDR 표시). 세로 영상을 1:1로 잘라 저장하면 사진 앱에서 정사각형으로 재생되는지(시뮬레이터는 영상 합성을 그리지 않아 실기기에서만). 조정 슬라이더(특히 Grain·Sharpness)가 영상 미리보기에서 끊기지 않는지(아이폰 11 Pro). Auto가 어두운 사진·푸른 실내 사진에서 자연스러운지. 일괄에서 자르기가 모든 사진에 같이 걸리는지, 프로젝트를 다시 열면 남는지.
- [ ] **보정·지우개·배경 사진·Upscale**: 인물 사진에서 마술봉 → Beauty의 Smooth·Brighten이 얼굴·목 피부만 바꾸고 눈·입술·머리카락은 그대로인지(얼굴 찾기는 실기기에서만), Spot으로 여드름을 누르면 둘레 피부로 자연스럽게 덮이는지(머리선·눈썹 가장자리의 섞인 원반은 알려진 한계: 거슬리면 1의 지우개 모델 결정 근거로), Erase 붓·올가미로 지나가는 사람·글자를 지우면 손을 뗀 뒤 몇 초 안에 채워지는지(아이폰 11 Pro 걸린 시간 기록), 오래된 스캔 사진에서 Restore Colour·Find Scratches, 눈 버튼 누르고 있기 비교, Undo·Redo, 저장 파일에 보정이 들어가고 EXIF가 남는지. 누끼 뒤 Light → Cutout → Background "Photo"로 다른 사진을 고르면 배경이 바뀌고 Fill·Fit·Match colours가 먹는지, 프로젝트로 저장했다 열어도 남는지. 저장 옵션 "Upscale ×2"로 저장하면 가로세로가 두 배이고 가장자리가 뭉개지지 않는지(12MP 저장 시간 기록).
- [ ] **RAW 레시피·쌓기**: BOKKI CAM으로 Natural RAW를 찍어 DNG와 결과 HEIC를 사진 선택기로 함께 열면 결과는 빠지고 "1 developed copy was left out…" 한 줄, DNG는 결과와 같은 밝기·롤오프로 열리는지(RAW 슬라이더 50 근처). DNG만 따로 열면 레시피 없이 열리는지(결과를 먼저 연 뒤 열면 레시피로). Files에서 `.bokki.json`과 DNG를 같이 고르면 json은 사진으로 안 열리는지. RAW로 저장한 HEIC를 다시 DNG와 함께 열면 같은 현상인지(슬라이더 값 포함), 프로젝트로 저장했다 앱을 끄고 다시 열어도 같은지. 연속 Bayer DNG 3장을 함께 열면 RAW 줄에 "Stack 3"(ProRAW·크기 다른 것·2초 넘게 떨어진 것은 안 보임), 누르면 맨 앞에 합친 한 장, 정보 줄 "· 3 stacked", 노이즈가 줄고 움직인 물체에 고스트가 없는지. 12MP 3장 쌓기 시간·메모리(아이폰 11 Pro), 저장 결과가 화면과 같은지, 일괄·프로젝트에 남는지.
- [ ] **마켓 Choose Photo·차단 해제·User filters**: Share 시트에서 "Choose Photo"로 다른 사진을 고르면 미리보기와 올린 카드의 전후 사진이 그 사진인지, 샘플을 연 채로도 고르면 Share가 눌리는지, 취소하면 열린 사진 그대로인지, HEIC·48MP도 몇 초 안에 미리보기. 카드 … 메뉴로 한 사람을 차단 → 프로필 시트 "Blocked creators"에 닉네임·국기 → Unblock 뒤 목록에서 빠지고 당겨서 새로 고침하면 그 사람 룩이 돌아오는지, 같은 iCloud의 다른 기기에서도 맞는지, 아무도 없으면 안내 문구, VoiceOver가 "Unblock <닉네임>". `UserFilters.json`에 승인된 룩이 들어간 빌드에서(지금은 0개라 승인 룩이 생긴 뒤) 그룹 줄에 "User filters"가 Yours 앞에 보이는지(없으면 칩도 없음), 무료 계정에서 PRO 표시·워터마크 없이 저장, 이름 옆 국기, 조절 버튼이 복사본을 만들고 원본은 그대로, 휴지통 없음.
- [ ] **비교선 손잡이·누끼 붓**: 가로 사진에서 비교선을 화면 끝까지 끌면 선은 끝에 붙고 동그란 손잡이는 화면 안(가장자리에서 반 손가락)에 남아 다시 잡히는지, 화면 가장자리 쓸기와 섞이지 않는지. 손잡이를 화면 밖에서 놓거나 전화·시스템 제스처로 끊은 뒤 0.5초 지나 사진을 쓸면 항목이 넘어가는지. Blend width를 켠 누끼에서 붓으로 칠하는 동안 빨간 면이 끊기지 않고 따라오며, 손을 떼면 흐린 가장자리·흰 띠가 새 모양으로 바뀌는지.
- [ ] **무료 룩**: 구매 전에 Rome·Los Angeles·Maldives·Berlin·Singapore·Porto·Miami·Prague·Nice·Brussels·Rio·Dublin·Amsterdam(`ProLooks.alsoFree`)에 PRO 표시가 없고 워터마크로 저장되는지, 다른 룩은 PRO인지, 이 룩들은 포인트로 열 수 없는지(서버 1a5d5a86부터 Dublin·Amsterdam 포함).
- [ ] **디자인 토큰**(1.0.2(32)부터): 사진 뒤 바탕이 옅은지, 진행·저장 배지와 프로젝트 카드가 얇은 테두리+작은 그림자, 룩 이름 semibold, 흰 패널(곡선·포인트·프로필·마켓 계정)의 얇은 테두리가 밝은 사진 위에서 너무 진하지 않은지.

### 3.4 1.0.1(22)~1.0.2(32)에 들어간 것

- [ ] **번들 룩 Sokcho와 색 표 둘인 룩**(`SplitLook`, 사진 전용): Clean 묶음 Jeju 다음에 Sokcho(🇰🇷, PRO). 역광 인물 사진에서 사람은 밝아지고 배경(벽·창)은 날아가지 않는지, 경계가 사람 윤곽을 따르는지(실기기는 Vision; 시뮬레이터는 어두움+초점 마스크로만 확인: 사람 0.40, 배경 유지), 사람 없는 풍경에서 얼룩이 없는지, 12MP 이상 저장에서 경계 번짐·띠가 없는지, 처음 고를 때 멈칫하는 시간(시뮬레이터 디버그 약 1.4초, 사진마다 한 번). 무료 사용자는 구매 안내, 포인트 200으로 열림. 나누지 못한 사진은 저장이 "This look could not separate the subject…". `#BOKKI_BACK` 줄이 든 `.cube`(예: Chengdu)를 가져와도 같고, 깨진 `#BOKKI_BACK` 큐브는 "… table for the background is incomplete or out of range …"로 거절. 강도·썸네일 줄·일괄 저장·단축어에서도 같은 그림인지. 영상을 열면 Sokcho·그 커스텀·두 표 큐브가 룩 줄에서 빠지고, 그런 룩을 고른 프로젝트에 영상이 있으면 Original로 열리는지. 커스텀 룩 이름 후보(서울 기준 첫 후보 Busan)는 그대로인지.
- [ ] **보관함·일괄 목록**: 큰 앨범(수천 장)을 처음 눌러도 목록이 바로 뜨는지(시뮬레이터 4,512장 약 30초 → 0.07초, 다시 열면 0.3ms), 두 번째부터 더 빠른지. 우리 결과(`BOKKI-…`, 결과 앨범 `… · BOKKI`)가 섞인 앨범을 일괄 저장하면 그 결과는 다시 필터되지 않고 끝 문구에 "N items were already BOKKI Filter results and were left out.", 맨 앞에 있으면 말없이 다음 사진이 열리고, 넘기기(양쪽)도 그 결과를 건너뛰는지, 전부 우리 결과뿐이면 "Nothing was saved. …". 목록·"Filter N items?" 개수에는 포함된다(의도). 일괄 저장 뒤 다시 열면 방금 만든 결과가 목록·개수에서 빠지는지.
- [ ] **넘기기와 저장**(여러 장): 사진과 영상을 섞어 가져와 넘기고(영상으로, 다시 사진으로) 항목이 보이자마자 Save → 매번 저장되고 결과에 고른 룩이 들어 있으며 길게 눌러 여는 메뉴도 나오는지(사진만 여러 장도). 빠르게 연달아 넘겨도 썸네일 줄이 그 사진 것으로 채워지는지. iCloud에만 있는 사진이 섞인 묶음에서 다음 장을 받는 동안 슬라이더를 움직이거나 X를 눌러도 앞 장의 편집이 앞 장에 남는지. 아이폰으로 찍은 영상을 Low·Medium·High·목표 용량으로 저장한 크기와 화질, 여러 영상을 "전체 합계" 용량으로 저장할 때 우리 결과 영상이 섞여 있어도 용량이 요청대로인지. 빠진 항목만 있는 저장의 끝 문구가 짧게 뜨는지.
- [ ] **자동 저장("Autosave")**: 레이어·빛 효과를 준 뒤 홈으로 나가 강제 종료하고 다시 켜면 프로젝트에 "Autosave"가 있고 열면 그대로인지, X로 닫아도 남는지. 큰 영상이나 여러 장에 누끼·빛 효과를 걸고 닫기·다른 사진 열기·앱 나가기를 빠르게 해도 멈추지 않고 마지막 작업으로 열리는지(보관함 영상·파일 앱 영상). 사진 앱에서 고른 여러 장(iCloud 포함)에서 버벅이거나 "Autosave failed"가 뜨지 않는지, 같은 사진들을 다시 열어도 Autosave가 레이어 없는 것으로 덮이지 않는지. 200장 넘는 자동 저장을 다시 열면 줄었다고 뜨는지.
- [ ] **레이어(누끼로 나눈 사진)**: 올가미로 사람을 나눈 뒤 사진 오른쪽 위 미리보기 둘(Selected·Background, 국기 포함)이 별 버튼 오른쪽에 작게 나란히 서고 눌리는지(가로·아이패드·큰 글씨, 비교선·넘기기와 안 겹침), 나눈 직후 아무것도 선택되지 않은지, 고른 것을 다시 누르면 전체 사진(전체 효과·날짜 도장·하트와 저장)으로 돌아오는지, 처음 보는 사람이 돌아가는 법을 알 수 있는지. 레이어를 고르면 다른 레이어가 반쯤 어두워지고 경계에 흰 점선(밝은 하늘·야경에서도 보임), Selected일 때 사진 네모 테두리에도 점선, 비교선을 끌어도 어긋나지 않음, 테두리(Glow·Dashed·Shadow)가 Selected 몫으로 밝게 남음, 머리카락 가장자리 선이 지저분하지 않음, 길게 눌러 원본 보기, 빛 패널을 열면 미리보기 둘이 사진 오른쪽 위에 보임. 별 패널 Filter 탭·메인 룩 목록·강도에서 레이어마다 다른 룩·Strength, Light·Lens·Film에서 레이어마다 다른 효과 → 경계가 Blend width만큼 부드럽고 저장이 미리보기와 같은지, 아이폰 11 Pro에서 슬라이더가 끊기지 않는지(레이어 효과가 있으면 두 번 그린다), 레이어와 룩을 바꿔도 미리보기 크기가 변하지 않는지(큰 글씨 포함). 3장을 열고 첫 장만 나눠 효과를 준 뒤 다음 장에서 필터를 바꾸고 돌아오면 첫 장이 그대로이고, 전체 저장 세 장이 각각 화면과 같은지. 프로젝트 저장·다시 열기, 누끼 Clear하면 Whole로 돌아옴, 빌드 24에서 "Chosen part"로 저장한 프로젝트가 레이어로 열리는지.
- [ ] **누끼 배경·테두리**: 별 패널 Cutout 탭에서 배경 Transparent·White·Black·Colour(Colour 타일을 누르면 색 배경이 골라지는지, VoiceOver 포함)와 테두리 다섯 가지(Solid·Glow·Dashed·Double·Shadow, 색·너비). Width를 가장 얇게: 배경이 뿌예지지 않고 선이 인물에 붙어 가늘며 안쪽 회색 띠가 없는지, 가장 굵게도. 사람·머리카락·옷자락·팔과 몸 사이 틈에서 테두리가 곧게 이어지고 손가락·가는 물건이 너무 깎이지 않는지, 사진 가장자리에 선이 생기지 않는지, 가장자리에 닿은 인물 테두리에 반투명 띠가 없는지, Pick·붓으로 고친 직후 버벅임(아이폰 11: 모양을 새로 추적). Width를 끄는 동안 점선은 앞 것이 보이다가 손을 떼면 맞는지, 원본 비교 중에는 어두워지지 않는지, 아이폰 11 Pro에서 Width(특히 Dashed) 끌기가 따라오는지. Shadow의 Angle을 돌리면 그림자가 화살표 방향으로 돌고, 전체(레이어 안 고름)에서 맨 아래 Angle 줄이 잘리지 않으며(작은 화면·큰 글씨) 프로젝트를 다시 열어도 남는지. 투명 저장본이 PNG로 들어가 투명이 유지되고 촬영 정보가 남는지, 투명 배경 + 날짜 도장 저장본에 날짜가 보이는지, HDR 원본을 투명으로 저장한 색, 48MP 저장 시간·메모리.
- [ ] **누끼 도구 화면**: Pick의 Add/Remove — Remove로 선택된 사람·물체를 누르면 그것만 빠지고 붉은 테두리가 남지 않는지(아이폰 11은 CPU라 속도 기록), 선택 밖을 누르면 안내만, Undo 한 번에 돌아옴. Blend width를 끌 때 분홍 면 가장자리가 바로 흐려지고 아이폰 11 Pro에서도 따라오는지, 왼쪽 끝에서 "Off", 사진 가장자리에 닿은 부분은 흐려지지 않음. 올가미 화면 배치: Blend width 줄이 홈 표시줄과 겹치지 않고, 스위치 모양이 같고 글자가 안 잘리며, 붓 Picked colour일 때 Size·Range 두 슬라이더를 손가락으로 조절할 만한지, 사진에서 아래로 긋는 올가미·붓이 시트를 끌어내리지 않는지, 아래 가장자리를 칠하다 도구 줄이 눌리지 않는지, 가로·큰 글씨에서 도구 줄·슬라이더가 잘리지 않는지.
- [ ] **PRO 효과를 뺀 저장**(1.0.1(29)): 체험이 끝난 계정에서 무료 룩 사진에 빛 효과(날짜 도장 포함)·누끼·Chart를 걸고 저장 → 구매 화면 제목 아래에 무엇이 PRO인지 한 줄, 버튼 아래 "Save Without PRO Effects" → 누르면 닫히고 그 효과 없이 워터마크로 저장되며 화면의 편집은 그대로. X로 닫으면 저장 안 됨. PRO 룩·영상·여러 장에는 버튼이 없음. 큰 글씨·가로에서 잘리지 않음.
- [ ] **패널 글자 크기**(1.0.1(29)): 설정 > 손쉬운 사용 > 더 큰 텍스트를 가장 크게 두고 빛 효과 패널의 Light·Lens·Film, Cutout, Filter 탭 → 글자가 커지되 슬라이더를 끌 만하고 아이폰 11 Pro와 가로에서 이름이 잘리지 않는지, 기본 크기는 전과 같은지.
- [ ] **편집기 배치**: 위쪽 줄 — 사진 저장은 디스켓(꺼진 상태에서 흐림, 길게 누르면 메뉴), 새 룩 저장은 화살표, 프로필 사진이 있으면 오른쪽 위(바꾸고 지운 직후 포함), 좌우 여백. 닫기(X)가 프로젝트 저장 버튼 바로 오른쪽이고 가로·아이패드에서도 안 겹침. 여러 장을 가져오면 도구 줄 오른쪽에 "1 / N"이 넘길 때 바뀌고 도구와 안 겹침(작은 화면·아이패드 가로·큰 글자), 빛 효과를 열면 사진 위에. 도구 줄 맨 왼쪽 화살표로 그래프·이름을 접고 펴면 세로에서 사진이 커지고 영상 재생이 이어지며 룩을 바꿔도 접힌 상태 유지, 누르고 있을 때 "As it came"이 어색하지 않음, 빛 효과를 열면 잠시 펼쳐짐. 여러 장일 때 사진 아래 좌우 빈 곳에 앞·뒤 항목의 작은 미리보기(영상은 첫 장면)가 보이고 넘기면 바뀌는지, 가로로 긴 사진 3장이면 사진 아래 좌우 모서리에 보이는지(시뮬레이터 샘플은 모두 세로라 못 봄), 긴 4K 영상과 iCloud 영상이 섞여도 메모리·발열이 튀지 않는지.
- [ ] **구매 화면과 가로 사진**: 가로 사진을 연 채 가방 버튼으로 구매 화면을 열면 글·버튼·닫기가 화면 안(아이패드 포함). 마켓 Share 화면과 마켓 카드가 가로 사진 룩에서 옆으로 넘치지 않고, 카드 크게 보기·길게 눌러 원본·하트가 되는지.
- [ ] **마켓 사진 빨리 뜨기**(서버 3d39ad7e, 앱 1.0.1(23)): 마켓을 처음 열 때 카드 사진이 빨리 뜨는지(두 번째 사람부터 서버 캐시: `curl -sI https://market.bokkiyaw.com/v1/filters/<id>/photo/after`의 `x-photo-cache: hit`), 앱을 완전히 끄고 다시 열면 사진이 바로 보이는지, 비행기 모드 오류 문구가 전과 같은지, 내 룩을 지우거나 숨겨진 룩이 목록에서 사라지는지.
- [ ] **리딤코드**(1.0.1(22)): TestFlight 빌드에서 샌드박스 오퍼 코드로, 체험 전·체험 끝 상태에서 "Redeem Code" → 등록 → 구매 화면이 닫히고 PRO가 열리는지, 시트를 그냥 닫으면 아무 문구도 없는지, App Store 앱에서 등록한 뒤 돌아와도(앱 종료 상태 포함) 풀리는지, 지우고 다시 깔아 "Restore Purchases"로 돌아오는지. 실제 코드는 배포 앱에서 등록 링크로 확인한다.
- [ ] **App Attest**(서버 2026-11-25): TestFlight·App Store 빌드에서 새 계정과 예전 계정으로 좋아요·Get을 하고 관리 페이지 Points 탭의 Proven이 올라가는지(실패하면 `wrangler tail`의 "attest refused" 이유: aaguid·팀 ID), 앱을 지우고 다시 깔아도 Proven인지, 비행기 모드 좋아요 오류 문구가 전과 같은지, 네트워크가 느릴 때 5초 안에 진행되는지, 기기 시계를 10분 틀어 둔 채 좋아요·받기를 해도 증명 비율이 떨어지지 않는지.
- [ ] **마켓 국기·관리 페이지**: 다른 나라 사람의 룩을 받아 칩·이름 줄에 그 사람 국기가 뜨는지. 신고로 숨겨진 룩의 승인 요청 카드에 "Hidden on the market" 줄과 신고 수(관리 페이지, 서버 ee2ac7de).
- [ ] **이름 검사**: "Bamboo Observatory"·"Shiiitake"는 받고 "Jerrrkoff"처럼 글자를 늘린 금지어는 막는지(닉네임·등록 이름). 등록 요청과 삭제를 거의 동시에 해도 포인트가 그대로인지. EXIF가 이상한 사진에 워터마크 카메라 줄을 켜도 멈추지 않는지.

### 3.5 영상·HDR·RAW·사진 처리

- [ ] **HDR(HLG·PQ) 영상**: 아이폰으로 찍은 HDR 영상에 ① 룩을 걸어 저장 ② LOG 변환을 켜고 저장 → 둘 다 저장되고 밝기·색이 미리보기(재생·썸네일 줄·그래프)와 같은지(전에는 셋 다 훨씬 어두웠다, `VideoFilter.previewTags`: HDR 원본은 자기 태그·그 밖은 Rec.709). Match colors로 여러 개를 저장해도 HDR 영상이 어둡게 맞춰지지 않는지. SDR·Apple Log 영상 미리보기는 전과 같은지. 달라 보이면 `previewTags`와 `previewComposition` 끝부분만 되돌린다. 합성 시험 영상 저장은 아이폰 11 Pro 단위 시험으로 통과했다(4.1).
- [ ] **영상 반복 재생**(`PictureSurface`의 `nonisolated(unsafe)` 고침 뒤): 짧은 영상을 열어 두고 몇 바퀴 반복 재생 → 끊김·첫 프레임 튐 없이 도는지, 다른 영상으로 바꿔도 앞 영상 반복이 남지 않는지.
- [ ] **영상 저장 일반**: 세로로 찍은 영상에 얼굴 룩(Seoul)·Motion(0이 아닌 각도)·Hexagon·Separate people을 걸어 저장본이 미리보기와 같은지, 가로 영상도, 영상을 바꿔 열었을 때 앞 영상의 사람 모양이 남지 않는지. 세로 4K를 1080p로 저장해 사진 앱·다른 편집 앱에서 제자리에 보이고 길이가 같은지. 1초짜리 영상 저장이 룩 실패로 통째로 끊기지 않는지(프레임 3개까지 경고). 공간 영상(아이폰 15 Pro 이상)·10비트 H.264 저장에 2D·8비트 경고. 긴 4K 저장 중 앱을 내려 시스템이 멈추게 하거나 저장 공간을 채우면 1초 안팎에 오류로 끝나고 돌지 않는지. Apple Log 자동 인식·중간 회색·변환 곡선. 4K HDR 내보내기 속도(숫자). BOKKI CAM 메타데이터 왕복, BOKKI 차트를 찍은 영상에서 차트를 찾는지. 재생 중 비교선, 강도를 바꿀 때 걸리는 시간.
- [ ] **Blur(사진 Lens 탭·영상 반짝이 패널)**: 사진 전체에 9종을 각각, Motion의 Direction도 돌려 보고, 올가미로 고른 뒤 "Everything else"와 "Chosen part"를 따로(경계가 어색하지 않은지, 큰 사진 저장이 미리보기와 같은지, Hexagon 저장본 가장자리에 검은 칸이 없는지, Pixel·Crystal 가장자리 칸이 비거나 검지 않은지, 아이폰 11 Pro에서 Bokeh·Disc 슬라이더가 끊기지 않는지). 영상: 6종과 Strength·Direction을 움직일 때 미리보기가 끊기지 않는지, "Separate people"을 켜면 사람이 선명하고 배경만 흐려지며 움직일 때 경계가 깜빡이지 않는지(시뮬레이터는 Vision 분리가 불안정), 긴 영상 저장 시간과 아이폰 11 Pro 메모리·발열(숫자), 저장 영상이 미리보기와 같은지, 누르고 있을 때 "As it came"에는 블러가 없는지.
- [ ] **백그라운드 저장**(`BackgroundExport.registerLaunchHandler()`): 앱을 완전히 새로 실행 → 긴 영상(또는 여러 장) 저장 시작 → 홈으로 → 시스템 진행 표시가 뜨고 앱이 죽지 않고 Console에 BGTaskScheduler 오류가 없는지(시뮬레이터로는 판정 불가). 영상·일괄 저장을 앱을 내렸다 올리며 여러 번 해도 매번 진행 표시가 뜨는지, 긴 일괄이 끝나는지. 큰 사진 한 장 저장 중 잠금 버튼을 눌렀다 돌아오면 저장이 끝나는지.
- [ ] **RAW 현상**(2026-11-22 아이폰 11 Pro, 자체 엔진 Boost 0.2): 밝은 장면은 시스템 렌더에 가장 가까웠고(평균 241 대 242), 어두운 장면(인도 저녁)은 45 대 49로 조금 어둡다. ProRAW(Apple 경로)는 `SystemBrightness`로 134 → 117(시스템 114). 로그 평균 기준이라 어두운 장면에서 Apple 경로가 오히려 어둡다(31 대 49). 장면이 몇 장뿐이라 더 많은 RAW(밤·역광·실내)로 평균을 다시 잰다. RAW 슬라이더: 놓으면 다시 현상되고 룩·강도는 그대로, 프로젝트 저장·복원에 값이 남는지. 12MP·48MP 내보내기 시간·메모리(12MP 지난번 1.3~2.2초). 일괄 저장의 RAW는 슬라이더 값이 아닌 기본값으로 현상된다(의도). DNG를 Original로 두고 RAW 슬라이더를 바꿔 저장하면 화면과 같은지(안 바꾸면 DNG 그대로).
- [ ] **사진 일반**: 48MP 빠른 경로의 모양과 속도, 12MP 첫 미리보기가 약 1초였는데 잡음인지. HDR·RAW 미리보기. HDR 사진의 워터마크(사진 앱·다른 앱 셋에서 보기, 1의 게인맵 결정 근거). 얼굴 피부 보호가 실제로 효과가 있는지(Seoul·Stockholm 인물). 얼굴이 나온 사진 + Seoul 또는 Stockholm에서 강도 슬라이더를 끄는 동안 글로우·피부 보호가 얼굴 자리에 있고 손을 떼면 그대로인지. 아주 작은 사진(100×100)의 무료 저장에도 워터마크, 아주 큰 사진(1억 2천만 화소 넘는 파노라마)은 "This photo is too large to filter on this device.".
- [ ] **성능(릴리스 빌드, 아이폰 11 Pro)**: 앱을 완전히 새로 실행하고 바로 사진을 연다 → 엔진 준비(디버그 약 8초)를 기다리지 않고 사진과 썸네일 줄이 나오고 첫 룩 선택이 끊기지 않는지(디버그 첫 미리보기 0.8~1.4초). 슬라이더 반응: 누끼 Strength·Blend width, 불빛, 필터 강도를 빠르게 끌 때 따라오는지, 보케·프리즘·플레어를 켠 사진에서도, 손을 뗀 뒤 선명해지기까지 시간. 색 편집기 슬라이더·곡선을 빠르게 끌 때 끊기지 않는지(끄는 동안 1024px, 멈추고 0.35초 뒤 전체 크기).

### 3.6 1.0(17)~(21) 기본 기능 (App Store 앱으로 본다)

- [ ] **구매·체험·워터마크**: 가방 버튼 → 상태·체험·구매(가격은 App Store 값)·구매 이력·Restore가 맞고 샌드박스 구매·환불 뒤 이력에 나타나는지. "Try it free for 7 days"를 누르면 그 버튼에만 대기 표시, Unlock은 흐려지기만, Restore는 둘 다 안 돎, 체험 버튼 아래 "Apple will ask you to confirm. It's free, and nothing is charged."와 Apple 확인 창 0원. 체험 안 함·체험 끝 계정은 앱을 열 때마다 어두운 화면 → 구매 화면(닫으면 홈), 체험 중·구매 계정은 홈이 바로(덮개가 짧게 깜빡이는 정도). 아이폰 SE·가로·아이패드·큰 글씨에서 잘리지 않음. 실행 직후 PRO 도구를 누르면 "Checking…" 뒤 맞는 안내. 체험 끝 계정: PRO 룩은 고르고 미리볼 수 있고 저장하면 구매 화면, 일반 룩 사진 한 장은 워터마크(오른쪽 아래 "BOKKI Filter · 룩 이름"과 카메라 정보, 사진 색에 맞춘 70% 글자 — 어두운·밝은 사진, 48MP·HEIC·HDR), 영상·여러 장·팔레트·올가미·반짝임·프로젝트 저장은 구매 화면, 구매하면 워터마크가 사라짐. 무료 사용자는 이름 아래 팔레트·올가미·반짝이·새 룩 저장이 흐리고 누르면 "… is part of PRO." 한 줄(구매 화면 없음), 체험 중엔 진하게. BOKKI Cam 색 기준이 있는 사진에서 무료는 Chart가 꺼져 흐리고 "Colour chart correction is part of PRO.". 가져온 큐브를 체험 중 조정한 뒤 체험이 끝나면 그 룩 저장은 구매 화면(조정 안 한 큐브는 워터마크). 무료 계정에서 PRO 룩(예: Paris) 저장 → 구매 화면, 200포인트로 연 뒤에는 저장. 체험 중 시계를 하루 전으로 돌리고 비행기 모드로 저장 → 끝난 것으로 보고 구매 화면, 네트워크를 켜면 체험으로 돌아옴(App Store 로그인 창이 뜨는지도). 샌드박스 환불 → 다시 잠기고 "Your purchase was refunded…".
- [ ] **커스텀 룩 무료 한도**(지금 규칙: `CustomAllowance` — 무료는 만들기 0개, 마켓에서 받은 것 1개(가장 오래된 것)만 워터마크로 저장, PRO 바탕 룩은 PRO나 포인트가 있어야 씀): 체험이 끝난 뒤 체험 중 만든 룩을 저장하면 구매 화면인지, 마켓에서 받은 룩 중 가장 오래된 하나는 워터마크로 저장되는지, 두 번째 받기는 "The free version keeps one look from the Filter Market. …"로 막히는지, PRO 바탕 마켓 룩은 PRO 표시가 있고 Get은 "This look is made on <룩>, a PRO look. …" 안내만인지. 받은 룩을 지우면 받은 칸이 다시 비는지. (확인 필요: 예전 항목 "체험 중 만든 룩 중 가장 먼저 만든 것 하나만 워터마크"와 "PRO 바탕 룩 하나를 받을 수 있음"은 1.0(21)·2026-11-22 규칙으로 바뀐 것으로 보고 지금 규칙으로 고쳐 적었다.)
- [ ] **편집 화면 기본**: 바로 편집 화면, 가운데 +(Photos·Files·Album or day·Projects·Sample, 닫으면 샘플 썸네일로), 비교선(처음 가운데, 왼쪽 Before·오른쪽 After, 평소 30%·잡으면 100%, 양 끝까지, 영상 재생 중에도 따라감, 선 근처 스와이프는 선을 끔, 멈춘 영상에서 빠르게 끌 때 따라옴), 미리보기 꾹 누르기(원본이 보이는 동안 틀·이름 줄·슬라이더가 안 움직이고 "As it came"만, 영상도), 닫기(X)로 여러 장·영상까지 닫히고 저장 중엔 막힘, 여러 개 선택(사진+영상 섞어 스와이프하면 앞뒤 항목·룩·강도 유지, "2 / 5", iCloud 받는 동안 저장 꺼짐, 한 개만이면 스와이프가 다음 룩), VoiceOver로 묶음의 다음 사진(동작 메뉴·세 손가락 쓸기). 프로젝트: 사진 여러 장과 사진 앱 영상을 섞어 저장 → 완전히 끄고 다시 열기, 원본을 지우면 없는 개수를 알리고 저장할 때 보던 항목이 열림, 누끼 두 룩이 살아 있음, 200장 넘으면 "Only the first 200 items were kept", iCloud 사진이 섞인 저장 중 한 장이 실패해도 나머지 저장·개수 표시, 저장 중 새 사진을 고르면 조용히 멈춤, 룩을 지운 뒤 그 룩 프로젝트를 열면 안내. 즐겨찾기: 하트·Favorites에서 강도·얼굴 효과·조정값이 되살아나고 재시작 뒤에도 남는지, 강도를 끌고 놓은 값. 이름 줄: 새 룩 저장·휴지통 아이콘 때문에 긴 이름(Sagamihara)이 잘리지 않는지, 삭제하면 Original로, 받은 룩을 지우면 마켓 카드가 다시 Get, 손대지 않은 Custom에선 안내. 저장 버튼의 도시 목록은 기준 룩 나라 도시만, 이미 쓴 도시·번들 이름은 빠짐. 룩 목록 PRO 표시가 썸네일 오른쪽 위, 이름이 안 잘림(큰 글씨·아이패드). 이름 아래 사진 정보가 가로·아이패드에서도 아랫줄. 큰 글씨와 가로에서 편집기 모양, 가져오는 중 저장 꺼짐.
- [ ] **색 편집**: 전체 화면에서 미리보기가 위에 고정되고 아래만 스크롤, 슬라이더가 바로 따라옴, 미리보기를 누르면 원본(영상, 아이패드 가로). 곡선 점 7개 잡기, 저장한 룩·영상 내보내기·마켓 받기 뒤에도 곡선. 색 범위 6개·More·Auto가 자연스러운지. Finish: Miami·Brussels·Florence는 그 룩 값(블룸 80, Comic, Sketch)으로 시작하고 첫 변경 뒤에도 같음, Original은 모두 0, Face glow는 얼굴만(Seoul은 40부터, 얼굴 없으면 그대로, 영상도). Style details: Ink width·Light steps·Brush strokes 등을 최고값까지 움직여도 깨지거나 느려지지 않는지(4K 영상, 48MP), 움직이면 메뉴가 "Custom", 저장·재시작·마켓 뒤 값 유지, 예전 Comic 룩 그대로. 마감을 넣은 커스텀 룩으로 사진·영상(Old print 없이)·일괄 저장, Oil·Watercolor 미리보기 속도. 빛 효과를 켠 채 커스텀 룩을 저장했다 다시 골라도 빛 효과가 안 바뀌고, 마켓에서 받은 룩에 빛 효과가 따라오지 않음.
- [ ] **누끼 기본**: Pick — Sensitivity 100%면 사람 전체, 50%면 몸, 0%면 코트만, 손으로 탭해 사람 고르기·걸리는 시간·여러 번 탭해 더하기(Bench: CPU 0.8초, 약 150MB), Subject 버튼이 사람을 한 번에(발열), Pick이 거의 빈/꽉 찬 마스크를 내면 Apple 피사체 찾기로 넘어감(아이폰 11 Pro). Lasso — 대충 그려도 경계에 맞는지(사람·컵·나무·머리카락), Magnetic·Sensitivity, 흐린 곳에서 튀지 않음, 같은 사진 두 번째부터 빨라짐, 아이폰 11 한 번 시간. Colour 도구 — 하늘·옷을 탭하면 같은 색, Range, 되돌리기 한 번, Brush·Erase의 "Pick a colour from the photo"가 그 색에만, 48MP 첫 탭 시간. Brush·Erase — 손가락 아래 원이 실제 폭(붓 실선·지우개 점선), 빠르게 칠할 때 따라옴, 모두 지우면 전체가 룩으로. 확대 — 두 손가락 확대·이동, 확대하면 붓이 가늘어짐, 칠하다 두 번째 손가락을 대면 그 붓질이 사라짐, Undo/Redo 한 단계씩. 두 룩(Selected·Background)이 저장본에도 그 부분에만, 기준 룩이 Original일 때도. 약한 룩(Kyoto)·강한 룩에서 저장본이 미리보기와 같은지(48MP는 마스크를 늘려 씀). 누끼한 사진에서 영상으로 넘겼다 돌아오면 누끼가 남는지.
- [ ] **빛 효과(Light·Lens·Film)**: 반짝이 버튼 → 사진 크기 그대로이고 아래가 패널로, 슬라이더가 바로 보임, 탭 쪽 좌우 쓸기로 Light·Lens·Film, 세로로 쓸면 그 탭 안 스크롤, Done·Reset, 효과를 켜면 그것만 펼치고 앞의 것은 한 줄로(이름을 누르면 다시), 맨 아래 카드가 흐려지며 끝남, 아이폰 가로·아이패드에서도 오른쪽 패널을 덮는지. 햇살·플레어 Auto가 해·조명 쪽, Set 직후 그림이 Auto와 같고 사진을 끌면 따라오며 저장이 미리보기와 같고 끄는 동안 넘기기·원본 보기가 끼어들지 않음, 플레어 Set은 어두운 곳에서도 보임, 햇살 Set은 점을 옮기면 빛줄기 방향이 바뀜, 빛샘 "Another shape". 보케 모양 넷, 누끼 없이는 Background blur가 꺼지고 안내, 사람을 고르면 뒤만 흐림. Trails Colour가 Hue 색으로, Glitter 몇 점만 반짝·"Another pattern". Prism·Glow·Haze(누끼한 사람은 맑게)·Dust and scratches(얼굴 위는 덜). Date stamp가 촬영 날짜(없으면 파일 날짜), 워터마크와 안 겹침. 탭을 오가도 효과 유지, 48MP 저장 속도와 미리보기=저장, 프로젝트 저장 뒤 그대로, 시트가 사진을 가리지 않음.
- [ ] **마켓 기본**: 화면 — 아이폰 세로·가로·아이패드·큰 글씨에서 큰 첫 카드·2열 카드·알약, 꾹 누르면 원본, Get(받았으면 Use). 카드 크게 보기의 비교선·Strength(근사)·Get. Share — 정렬 줄 Share → 내 룩 목록 → 공유 시트, 샘플·사진이 없으면 안내, 내 룩이 없으면 만드는 법, 미리보기 두 장에 위치·EXIF 없음. Profile — 나라·닉네임 저장, 중복·잘못된 이름, 30일 잠김 안내, 처음 Share에 닉네임이 채워짐. 프로필 사진: 툴바 사람 버튼 → 동그라미 → 처음엔 규칙 창 → 사진 고르기 → 동그라미에 보이고, 다시 누르면 Choose Photo·Remove Photo, 마켓 카드 닉네임 옆과 제작자 페이지에 보임, 다른 기기(다른 계정)에서 "…" → Report Profile Photo → 신고하면 그 화면에서 사라지고 관리 페이지 Profile photos 탭에 나타남. 계정이 없으면 포인트 얻는 법, 있으면 닉네임·포인트·On the way, Earned·Spent 최신순, 좁은 아이폰·큰 글씨에서 툴바가 안 넘침, Profile 아래 GeoNames 출처. 내 카드 … → Delete from the market: 마켓과 계정에서 사라지고 이미 받은 다른 기기에는 남음. Get — BOKKI 룩 3개는 "Get"(0포인트), 다른 사람 룩은 "Get · 200 points" → 확인 창 → −200·만든 사람 +100, 다시 받기 무료, 모자라면 "You need 200 points to get this look.", 내역에 "Got … from the market"·"Someone got your …". 포인트 적립 — 다른 계정이 좋아요·받기 → 24시간 뒤 +10씩, 하루 상한 1000, 같은 사람이 내 룩 여러 개에 눌러도 20에서 멈춤, 내 룩엔 안 쌓임. 등록 요청 — 무료 계정은 "Registering comes with the BOKKI Filter unlock.", 모자라면 "Needs 200 points. You have N.", 보내면 "Waiting for review", 관리 페이지 승인·이름 재요청·거절(환불)이 앱에 반영(`ASC_*` 비밀값 값은 이 시험으로 처음 확인). 200포인트로 PRO 룩 열기. 신고 3번이면 숨김, 차단한 사람 룩이 사라짐(닉네임을 바꿔도), "See all by" 제작자 페이지(좋아요/취소가 바로 반영되고 목록과 같음), 자기 카드에는 좋아요·신고·차단 없음, 신고한 룩이 새로고침 뒤에도 안 보임. 받은 룩 워터마크 "BOKKI Filter · 닉네임 · 도시", 받은 룩은 색 편집이 막힘, 마켓 받은 룩의 조절 버튼·팔레트는 원본을 두고 첫 변경에서 도시 이름의 새 룩이 "Yours"에(무료이고 이미 하나 있으면 안내 한 줄), 받은 룩에도 디스켓. 새 포인트가 생기면 Market 칩에 점, 열면 사라짐. 좋아요·등록 요청 Send는 보내는 동안 꺼짐, … 메뉴가 잘 눌림. iCloud 키체인: 같은 Apple 계정의 두 번째 기기·재설치에서 같은 계정, 키체인을 끄면 새 계정. 고성능이 꺼진 기기에서 단계·접기 필터 카드에 안내. 마켓 시트를 연 채 정렬을 빠르게 바꾸거나 닫거나 당겨 새로고침해도 목록이 채워지고 "can't be reached"가 남지 않음. 마켓 사진이 다시 볼 때 바로 나옴(캐시).
- [ ] **사진 보관함·일괄**: 앨범·날짜 목록, iCloud 원본 내려받기, 결과 앨범 "<이름> · BOKKI". 권한 거부·제한된 접근·작업 중 권한 회수(멈추고 안내). 수천~1만 장 앨범에서 목록·썸네일·개수 속도. 묶음 저장 중 취소: 그때까지 만든 사진(최대 7장)이 들어가고, 100장 일괄 중 취소하면 "Stopped. N items were already saved to Photos."가 사진 앱 개수와 맞음, 시스템이 시간을 거둘 때도 끝남. 묶음 저장 실제 시간, 50개 초과(시작 확인), 영상이 섞인 일괄, 저장 공간이 가득 찼을 때 문구. Match colors "평균"으로 iCloud 사진 10장 이상: 다시 내려받지 않고 임시 파일이 남지 않음. Files에서 큰 파일 여러 개를 고른 뒤 바로 다른 것을 열면 복사가 멈추는지, 일부가 iCloud에만 있는 파일을 섞으면 건너뛴 개수와 이유.
- [ ] **단축어 "Apply Look"**: 없어진 룩을 고르면 구매 확인 전에 "This look is not available any more.", 1시간 넘게 간격을 두고 두 번 돌려도 첫 결과에 문제 없음, 단축어 직후 앱을 열어도 단축어가 결과를 가져감, 일부 파일이 손상되면 "N of M files could not be filtered…"가 단축어 앱에 보이는지(안 보이면 다른 방식 필요), 전부 성공하면 빈 안내가 없음, 사진만이면 백그라운드로 끝나고 영상이 섞이면 앱으로 이어짐. 구매 화면이 떠 있는 동안 다른 앱에서 사진을 보내면 닫을 때 "A new picture is coming in, so nothing was saved. Tap Save again.". 무료 상태에서 영상 저장 → 구매 화면 → 체험이나 구매 → 닫으면 저장이 이어지는지.

### 3.7 실물이 필요한 색 맞춤

- [ ] **D-Log(Osmo Action 6)**: 대표가 삼각대 짝 영상을 주면(1) `python3 tools/dlog_fit.py --out dlog-action6.json --report report.json LOG.MP4 NORMAL.MP4 …`로 맞추고 `DLogConversion.action6` 값을 바꾼다([dlog-action6.md](dlog-action6.md)). 2026-11-30 실내 D-Log 한 개(짝 없음, Mimo 내보내기)와 손으로 찍은 카드 원본 5개는 같은 자리 비교가 안 돼 쓰지 않았다.
- [ ] **Apple Log 2**: 애플이 공개한 원색과 대조한다. 지금은 Apple Log 변환으로 근사한다.

### 3.8 스토어 소재 (실기기 캡처)

- [ ] 영상에 룩이 걸린 장면과 "Fast video, sound untouched" 스크린샷, 미리보기 영상의 영상 구간(시뮬레이터는 영상 합성을 그리지 않는다).
- [ ] 스토어 문구에 넣을 영상 속도 숫자: 최신 기기에서 잰 릴리스 빌드 `FilterBench` 값만 쓴다(디버그·아이폰 11 Pro 값은 내부 기록, [release.md](release.md) "기기 속도").

## 4. 시험 현황

2026-12-19 21시대 · 공용 BYOA 운영 전환 후 Filter 1.0.4(39) Debug 본 앱 빌드 성공. Team/App ID·서명 무결성·production App Attest·운영 호스트 일치·두 기기 개발 프로파일을 확인. 대표 승인 후 iPhone 11 Pro에서 기존 37을 39로 업데이트하고 운영 호스트를 포함한 BYOA Manager 0.1.0(1)도 업데이트. Filter 앱 실행 성공. 앱 데이터 삭제 및 실물 미디어 조회 없음. 11 Pro 잠금 반환. 이날 서명 빌드와 설치 로그는 외장 tmp/live-manager1219에 보존했다. 대표가 관리 앱 연결 완료를 알린 뒤 11 Pro 두 앱의 설치 버전을 재확인했다. BYOA 담당이 운영 D1의 Filter 활성 발급자는 존재하나 기기·앱 세션·관리 권한·MCP/bridge 권한·실행 기록이 각각 0임을 비식별 집계로 확인했다. 과거 challenge 소비 및 HTTP 결과는 기록되지 않아 사용자 연결 화면의 단계·오류 확인 대기. 실제 AI 연동은 아직 미확인.

2026-12-19 18:47 · BYOA 관리 앱 연동 최신 개발본, 전용 시뮬레이터 단위 10/10 및 UI 2/2 통과. AI Agents의 Open BOKKI BYOA 버튼으로 관리 앱 전면 실행, 복귀 후 편집 유지와 추천 취소·적용 확인. iPhone 18 Pro Max 별도 Filter Lab 단위 10/10, 관리 앱 0.1.0(1) 개발 서명 설치, 공용 SDK URL 호출 성공·관리 앱 프로세스 확인·합성 사진 렌더 키 복귀 일치. XCUITest 실기기 초기화 시간 초과, 실기기 전환은 격리 디버그 검사로 확인. iPhone 11 Pro도 18:50 기준 단위 10/10, 관리 앱 설치·URL opened·프로세스 확인·복귀 편집 키 returned-unchanged 통과. 두 기기 반환. Filter 전용 발급자 개발판 서버 44/44(공용 세션 보고), 운영 등록·관리 서버 활성화 및 실제 기기 증명·PIN·AI 계정 연결은 당시 미확인.

### 4.1 최근 숫자

2026-12-27 빌드 42 이후 코드 리뷰 · `BOKKI-Filter-Test` 선택 회귀. 아래 수치는 통과/실패/건너뜀이며 실행 간 중복이 있다.
- 단위 1차 9스위트 187/0/0, 추가 14스위트 174/0/1(PhotoKit 생성 시험은 별도 설정 필요), BYOA 25/0/0. 서버 격리 설치 85/0/0. 전체 회귀 및 실기기 메모리 측정은 미실시.
- UI 첫 실행 3/3/0. 앨범 5개·혼합 배치 넘기기·영상 타임라인 통과. 디버그 사진 열기 순서와 시험 준비 조건, 이름 입력 창 대상 지정을 고친 뒤 사진 장식·추천 취소 및 적용·프로젝트 재열기 재시험 3/0/0. 스크린샷 확인.
- 마켓 변경을 운영에 반영할 때는 Worker보다 먼저 D1 마이그레이션 `0009_pending_media_deletes.sql`을 적용한다. 이번 작업에서는 운영 변경 없음.

2026-12-28 BYOA 담당 실기기 보고 · iPhone 18 Pro Max, Filter 43 + BYOA 30. 피클 번호 승인, 실행 권한 조기 만료 후 번호 없이 재승인, 샘플 Seoul 미리보기 1건 완료. 파일 전송 없음. 42 전용 로컬 2분 만료와 Face ID는 제외.

2026-12-27 BYOA 담당 실기기 기록 · iPhone 18 Pro Max, TestFlight Filter 1.0.4(42) + BYOA 1.0.1(27). 로컬 2분 만료 후 기존 서버 세션 복원, 피클 격리 HTTPS 연결, 내장 샘플 Seoul 100% `preview_look` 단회 승인 및 완료 영수증 확인. 사진·파일 전송 없음. 취소·수동 저장 및 장기 갱신은 미검증.

2026-12-26 Decorate 120Hz GPU NLE 캔버스 · 손글씨 세그먼트 · 이모티콘 · 동영상 세그먼트 타임라인 시뮬레이터 검증(`BOKKI-Filter-Test`) · `DecorationTests`·`EditorHistoryTests`·`ProjectsTests`·`VideoPreviewTests` 4스위트 **63 통과 · 0 실패 · 0 건너뜀**(등방 손글씨 세그먼트 생성/병합/Undo, 중앙 X·Y 및 45° 자석 스냅, 이모지·복제·좌우반전·레이어 순서·불투명도·레거시 프로젝트 JSON 호환, `VideoFilter.export(decor:)` 구간별 `DecorTimeRange` 하드웨어 합성 픽셀 검증 포함), `DecorateUITests` **7 통과 · 0 실패 · 0 건너뜀**(`testEmojiHandwritingMoveAndNLEInspector`·`testVideoDecorateAndSegmentTimeline` 신규 2건 포함, 사진 5탭 무말줄임 및 동영상 타임라인 인스펙터 스크린샷 육안 검수 완료). 다음 TestFlight(`1.0.4(42)`) 업로드 전 전체 단위·UI 풀 스위트 회귀 1회 예정.

2026-12-25 iPhone 11 Pro(iOS 27.2.1) 실기기 업데이트·종합 벤치 및 `BOKKIBYOA 1.0.0` 전환 · `project.yml`을 `BOKKIBYOA 1.0.0`(`7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b`)으로 올린 뒤 `BOKKI-Filter-Test`에서 `FilterPreviewAgentTests`·`FilterLinkTests`·`EditorLayoutTests`·`ExportUITests` AI Agents 3건 합계 **38 통과 · 0 실패 · 0 건너뜀**, `VisionCutout.greyMask(from:)` 수정 후 `CutoutTests`·`FrostedPosterTests`·`FrostedPosterStageOneTests` **43 통과 · 0 실패 · 0 건너뜀**(전체 단위 기준 1,297 통과 · 0 실패 · 16 건너뜀). 이어서 `iPhone 11 Pro`(`00008030-001628201AD2802E`, iOS 27.2.1)에 production App Attest + `BOKKI_BYOA_HOST=bokki-byoa.axony99.workers.dev` Debug 본 앱을 제자리 설치(`BokkiBYOA.install.*`·`Documents/creator-probe.txt` 유지)하고 `FilterBench` 9종을 실행했다:
- **Chart 34 실파일(`chart34`)**: `phone.cube`·`pad.cube`(각 1,186,312B, 33³ sRGB) 격리 가져오기 243.52ms, 2건 별도 ID 복원(`distinct_ids = true`), 인물 사진 `s0 ↔ s10` `mean_dE = 12.29`(`max_dE = 16.13`) 및 HEIC 저장 3,678,671B, SDR 영상 `4.042s → 4.041s`(오디오 1트랙 보존), HLG 10비트 HDR 영상(`verify-hlg10.mov`) 1920×1080 10비트 `ITU_R_2020` / `ITU_R_2100_HLG` 태그 보존 통과.
- **프로스티드 포스터(`poster`)**: `Float32` Vision 마스크 수정 전 `vision_subject_size = nil`(하단 블루 0.06%) → 수정 후 `1347x1800`(`coverage = 22.85%`), 하단 블루 **54.04%**·피사체/타이포 **45.96%**, 1800px 미리보기 29.68ms → 61.16ms(**+31.48ms**, 목표 ≤+40ms 통과), 12MP(`4032×3024`) 콜드 저장 0.568s → 1.182s(추가 피크 메모리 +71.06MB, `5,513,806`B HEIC 유효).
- **MobileSAM(`sam`)·파싱(`parse`)·인코더(`encoders`)·12MP 사진(`photo`)·미리보기 색(`preview`)**: `sam_units = 0` CPU(`load 426.7ms`, `embed 744.3ms / 707.8ms`, `mask 327.3ms`, `coverage = 20.95%`, `93.6 → 185.1MB`); 룩 파싱 95.9ms(웜 78.5~85.8ms), 63썸네일 597.2ms, 12MP HEIC 저장 286.2ms(252.7MB); `h264_8`·`hevc_8`·`hevc_10` 모두 `using_hardware = true, status = 0`.
- **영상 내보내기(`verify`)·취소(`cancel`)**: 유효 클립 5종(`h264-audio`·`hevc-audio`·`multi-audio`·`sdr10`·`hlg10`) × `look/plain/zero` **15/15 통과**(`4.09×~9.23×` 실시간, `thermal = 0`; 기존 비표준 `verify-h264-hlg8.mov`는 `plain`에서도 iOS AVFoundation `-11821` 거절 확인). 취소 지연 5지점(`0.0, 0.3, 1.0, 3.0, 5.0s`) 및 취소 직후 4K·오디오 4건 내보내기(`4.67×~5.76×`) 전원 통과.
- **BYOA·외부 상태**: `bokki-byoa-filter://connect` 딥링크 실행 및 일반 실행 정상, 라이브 허브·방침·마켓 HTTP 200(7/7), `check_bokki_looks.py` 5앱 차이 0. 11 Pro의 `BOKKI BYOA`가 아직 `0.1.0(7)`이라 실제 관리 코드 Paste 및 외부 AI `preview_look` 수신은 대표의 `1.0(26)` 업데이트 후 진행한다.

2026-12-23 RC6 전체 회귀 및 Chart 34 LUT 검증 · `BOKKI-Filter-Test`(iPhone 18 Pro, iOS 27.0)에서 `BOKKIBYOA 1.0.0-rc.6`(`fe08c2fc8e790b39c65397a39771f3d3676061f7`) `build-for-testing` 성공 후 `test-without-building` 실행. **전체 단위**: **1,295 통과 · 0 실패 · 16 건너뜀**(1,311개/150스위트, 360.1초, `xcresulttool` 기준; `AlbumBatchTests.swift` QoS 우선순위 역전 런타임 경고 1건, 건너뜀은 `MarketE2ETests` 및 실물·성능 조건 시험). `TestClip.paint()` 픽셀 동일 최적화(앱 코드 무변경) 후 `aSizePresetHoldsTheRateOfAVeryNoisyMovie()` 통과(`noisy mid wanted 4665600.0 out 4705188.0`, 비율 1.0085). 신규 `UserLooksTests.chartStyleDuplicateTitlesSurviveRestartWithDistinctIDs` 및 `ChartLUTVideoTests` 2/2 통과(강도 0/10 SDR 사진·영상·교차 색차/타이밍/오디오, D-Log 미중복·분리, HLG 10비트 HDR 태그 보존). **전체 UI**: **61 통과 · 0 실패 · 10 건너뜀**(71개, 1,412.2초, 첫 실행 통과; `ExportUITests` 7/7·`DecorateUITests` 5/5·`LayoutUITests` 9/1 skip·`MarketUITests` 5/5·`MovieToolsUITests` 5/5·`RetouchUITests` 2/2·`SwipeUITests` 2/2 등 포함). **정적 연동·공개 상태**: `check_bokki_looks.py` CAM 64/영상 57/Filter 64/Color 57 차이 0, `bokki_bridge_status.py` 보류 AI01만 존재, 웹 방침 4개 경로 및 마켓 목록 HTTP 200. **서버 테스트**: 순수 단위 28 통과, `api.test.js`·`attest.test.js` 2건은 `server/node_modules/@cloudflare/workerd-darwin-arm64/bin/workerd` 부재로 실패(서버 소스 변경 없음). 시뮬레이터 컨테이너 `Documents/Projects/` 기존 71개 폴더는 보존했으며 호스트 실행 시 배경 썸네일 로그(`CVPixelBufferCreate err -6680`)의 원인이다. 실기기·실제 BYOA 관리 등록·외부 AI `preview_look`·PostHog Live events는 미실행.

2026-12-20 RC6 원격 SDK · BOKKI-Filter-Test에서 앱·시험 타깃 build-for-testing 성공. 선택 단위 38 통과·0 실패·0 건너뜀. AI Agents UI 3건 첫 실행 2 통과·1 실패·0 건너뜀, 실패한 관리 앱 왕복 1건 단독 재실행 통과. 전체 단위는 1,177개 통과를 기록한 뒤 `aSizePresetHoldsTheRateOfAVeryNoisyMovie` 실행 중 맥 부하 평균 187에서 장시간 대기해 중단했고 완료 집계가 아니다. 전체 UI·실기기·실제 외부 AI 호출은 미실행. RC6 로그와 xcresult는 외장 `tmp/rc6-*`에 보존했다.

2026-12-19 BYOA-MANAGER-02 · 전용 시뮬레이터 FilterPreviewAgentTests 8/8, ExportUITests.testAgentReviewCancelAndApply 1/1, 실패·건너뜀 0. 미인증 영어 안내와 내장 사진 미리보기 확인. 사용자 인증 후 관리 상태 수치는 미검증.

2026-12-19 10:30 · Filter Lab 1.0.4(39) 이후 개발본, 공용 SDK DeviceTicket.swift 포함. FilterPreviewAgentTests 11 Pro와 18 Pro Max 각각 8 통과·0 실패·0 건너뜀. 합성 키 ID와 승인 거절로 두 기기 모두 declined. tmp/dev1219/hub11·hub18.xcresult. 운영 rc.5는 기기 발급 미지원. Filter 본 앱 preview_look 전용 발급자 미등록, 실제 App Attest, PIN·Face ID, 실계정 조회 미검증.

2026-12-19 BYOA rc.5 · 외장 tmp/byoa05filter에서 FilterPreviewAgent와 공용 로컬 SDK를 macOS SwiftPM으로 빌드해 합성 4 통과·0 실패·0 건너뜀. 전환 후 공개 healthz 200 connection-only. 활성 발급자 없음, 실계정 연결·기능 조회와 당시 iOS 재빌드는 미확인.

2026-12-19 · 1.0.4(39) 이후 개발본, 독립 Filter Lab (기존 설치본 유지, URL·문서 등록·분석 키 제외). iPhone 11 Pro 27.2.1 / 18 Pro Max 27.3에서 합성 단위 6개 스위트 각각 69 통과·0 실패·0 건너뜀(D-Log 관련 별도 제외). 최초 양쪽 67/68, 영상 추천 nil 발생. 재생 끝·구간 경계 처리와 프레임 재시도 추가 후 재검증. 기기별 SDR 5종 × 0/0.8/1 사진·영상 15조합, QR v2 Normal P3/A6 × 5종 강도 8 재저장·재열기 10조합 포함. 실제 CAM 촬영본 직접 비교, 실제 계정·Photos·배포 서명 검증은 제외. 결과는 외장 tmp/dev1219/{11,18}fixed.xcresult의 Swift Testing 기준. 수정 전 UI 단독 실행은 18 Pro Max 취소·적용 통과, 11 Pro는 목록 스크롤 누락으로 실패해 시험 보완. 수정 후 UI 각 0 통과·실행기 초기화 실패 1·0 건너뜀(동일 검사 재시도 포함 중복 제외). 두 기기 모두 automation mode 시간 초과, 18 재시도 정체 중지. 기기에서 자동화 가능 상태 확인 후 ExportUITests/testAgentReviewCancelAndApply 재실행 필요.

2026-12-18 39 이후 AI Agents 설정 · 전용 시뮬레이터 단위 7개 스위트 79 통과·0 실패·0 건너뜀. FilterPreviewAgent·CreatorProject·CameraCaptureLook·ApplyLookIntent·PhotoExport·VideoPreview·VideoExport 포함. QR v2 Normal 5종 × P3/A6 강도 8 합성 MOV 10건에서 편집·재열기·재인식 차단 확인. UI 최초 2 통과·1 실패 후 가로 720p 옵션 가림을 해소해 재검 3 통과·0 실패·0 건너뜀. TestFlight 사전점검 12 통과. 미배포. CAM 엔진 5종 후속 ID·알고리즘 및 Chart 합성 대조 대기. 운영 소유자 인증·실계정 에이전트 연결 및 기기 간 왕복은 미확인.

2026-12-18 39 이후 개발본 · BOKKIBYOA rc.3 연결 빌드, FilterPreviewAgentTests 4건과 VideoPreviewTests 11건 합계 15 통과·0 실패·0 건너뜀. 미리보기 전환 UI 2 통과·0 실패·0 건너뜀. 합성 후보·중복·변경·상태 및 비활성 경로 검사. 공개 상태 및 MCP 리소스 메타데이터 GET은 첫 HTTP 오류 후 User-Agent 명시 재조회에서 두 건 모두 200, connection-only. 로그인·실계정·코드 교환·사용자 승인·배경 수신은 미검증.

2026-12-18 1.0.4(39) 전체 회귀 · BOKKI-Filter-Test 동일 빌드 재검사 반영 단위 1,288 통과·0 실패·6 건너뜀, UI 58 통과·0 실패·10 건너뜀. 최초 단위 승인 대기 1건 실패, 재검 중 환불도 실패해 각각 독립 통과 후 StoreKit 13건 묶음 전부 통과. UI 실행 중단 후 통과한 10건을 제외한 58건 실행, 영상·레이어·리터치 실패분 모두 재검 통과. 원본과 Seoul 전환 첨부 화면 대조. 서버 미변경으로 서버 시험 미실행.

2026-12-18 REAL5 준비·QRADAPT1218 · Filter 개발본 BOKKI-Filter-Test 시뮬레이터 CameraCaptureLookTests·VideoPreviewTests·SavedLookComparisonTests 27 통과·0 실패·0 건너뜀. v2 문자열 100조합, Rome QR 합성 영상의 얼굴 보호 기본값·강도 변경·JSON 복원·내보내기 후 재인식 방지, 도시 5종 15조합, 비교 도구의 동일 영상 3시점과 변경 사진·크기 불일치 판별 포함. Chart 담당 별도 보고는 v1 2508·v2 100 및 v2 5종×2기종 강도 8 합성 MOV 판독 통과. Filter v2 지원판 먼저 배포. CAM 지시에 따라 실촬영 보류, 실물 앱 간 저장본 비교 결과 없음.

2026-12-18 5종 연결 후 · BOKKI-Filter-Test에서 VideoPreviewTests·VideoReviewFixTests 첫 실행 21 통과·1 실패, Otaru 강도 1 사진 미리보기 색공간 수정 후 재실행 22 통과·0 실패·0 건너뜀. 5종 × 강도 0·0.8·1 15개 조합은 22건에 포함된 매개변수 시험이다. 세 영역 평균 RGB 거리 최대값은 사진 미리보기↔저장 0.694, 영상 미리보기↔저장 5.930, 사진↔영상 미리보기 2.939(기준 12 미만). Otaru 1 사진↔영상 미리보기는 12.13에서 2.88로 감소. 구형·Seoul 단독·5종 프로젝트 JSON 복원 통과. 합성 자료이며 실촬영, 전체 회귀와 UI 재실행은 별도.

2026-12-18 Seoul 연결 후 · BOKKI-Filter-Test에서 개별 필터 지정 시 단위 검사 0건이어서 같은 빌드로 묶음 재실행. VideoPreviewTests 11 통과, 앱 업데이트로 중단된 VideoReviewFixTests 동일 빌드 재실행 11 통과. 합계 22 통과·0 실패·0 건너뜀. 일괄 사진·영상 위치 UI 재검사 1 통과·0 실패·0 건너뜀, 첨부 화면 확인. seoulSceneChange는 640×360 30fps 회색 70→222→70 합성 영상과 동일 프레임 사진에서 강도 0·0.8·1을 비교했다. sRGB 0~255 평균 RGB 거리의 검사 기준은 사진·영상 각각 미리보기와 저장, 사진과 영상 미리보기 간 12 미만, 반복 프레임 2 미만, 기존 룩과의 차이는 강도 0에서 0.1 미만, 나머지 두 강도에서 1 초과다. 장면 분석 선택값을 프로젝트 JSON으로 복원했다. 실촬영과 구분한다.

2026-12-18 영상 비교 전환 · BOKKI-Filter-Test 전용 시뮬레이터에서 Seoul 연결 전 VideoPreviewTests·VideoReviewFixTests 20 통과·0 실패·0 건너뜀. LayoutUITests 2 통과·0 실패·0 건너뜀. 단일 사진, 일괄 사진과 영상에서 Original ↔ Seoul 3회 전환 시 미리보기 위치·크기와 일괄 번호 중심 오차 0.5pt 이내. 일괄 사진·영상 화면 첨부 확인. 재생기 자체의 색과 실기기 검사는 별도.

2026-12-17 편집기 UI · BOKKI-Filter-Test 단위 25 통과·0 실패·0 건너뜀. UI 최종 실행 10 통과·1 실패·1 건너뜀(iPad 전용), 샘플 닫기 단독 재검사 통과. 첫 실행의 비교선 드래그 실패는 단독 및 최종 실행 통과. Original ↔ Seoul 전환 3회 사진 위치·크기 오차 0.5pt 이내. 세로·가로 화면 첨부 확인. 실기기 미실행.

2026-12-17 ADAPT1217 · Filter 로컬 개발본(38 이후) 전용 시뮬레이터에서 ToneMatchTests·PhotoReviewToneTests·PropertyGeometryTests·VideoPreviewTests 74건 중 73 통과, 1 실패, 0 건너뜀. QR 합성본에서 잘못 포함한 CAM 표식을 제거한 뒤 해당 1건 통과. 5종의 동일 프레임을 사진과 영상으로 처리해 강도 0.8 미리보기·저장 결과를 3개 영역에서 비교했다. 영상 강도 0 원본 전달 및 P3 N Rome 8 QR 앞 1초 제거 후 수동 적용과 비교했다. UI·서버·실기기 미실행.

Creator의 실제 PhotoKit 경로는 전용 BOKKI-Filter-Test에 Photos 읽기·쓰기 권한을 준 다음 `TEST_RUNNER_BOKKI_CREATOR_PHOTOS=1 lockf /tmp/bokki-build.lock Scripts/dev.sh unit -jobs 1 -parallel-testing-enabled NO -only-testing:BOKKIFilterTests`로 검사한다. 이 옵션은 실행마다 합성 JPEG와 MOV 한 쌍을 전용 시뮬레이터에 남긴다. 새로 생성된 두 항목만 식별자로 조회한다.

| 묶음 | 날짜·커밋 | 결과 | 비고 |
|---|---|---|---|
| 하단 우측 `Undo · Redo · Reset` 단위·UI | 2026-12-25 BOKKI-Filter-Test & 11 Pro(미커밋) | 단위 17 통과·0 실패(`EditorHistoryTests` 5·`EditorLayoutTests` 12), UI 4 통과·0 실패 | 슬라이더·글자 입력 병합, `Reset` 후 `Undo` 복구, PRO 만료 시 잠금 효과 제외, 세로·가로 44pt 터치 및 스크린샷 검수, 11 Pro 제자리 설치 |
| 11 Pro 실기기 종합 벤치 + `BOKKIBYOA 1.0.0` + `Float32` Vision 수정 | 2026-12-25 iPhone 11 Pro(iOS 27.2.1) & BOKKI-Filter-Test(미커밋) | 시뮬레이터 38/38 + 43/43, 11 Pro `FilterBench` 9종 전원 통과 | Chart 34 실파일(사진·SDR·HLG10 10비트 태그), 포스터(`22.85%` 인물 분리·하단 블루 `54.04%`·미리보기 `+31.5ms`), SAM(`327ms`), 하드웨어 인코더 3종, `verify` 15/15, `cancel` 5+4건, `bokki-byoa-filter://connect` 및 기존 BYOA 설치 표식 보존 |
| Gallery Light + `A1` 전체 회귀 | 2026-12-24 BOKKI-Filter-Test(미커밋) | 단위 1,296 통과·0 실패·16 건너뜀, UI 61 통과·0 실패·10 건너뜀 | 단위 1,312개(동적 포함 1,386회 실행). UI 전체 60/1/10 → `AlbumUITests` 보완 후 2/2 통과. 세로·가로·`AccessibilityXXXL` 스크린샷 검수 |
| 1.0.4(38) 전체 회귀 | 2026-12-15 BOKKI-Filter-Test | 단위 1,278 통과·0 실패·5 건너뜀, UI 재검사 반영 56 통과·0 실패·10 건너뜀 | 합성 PhotoKit 포함. UI 초기화 시간 초과 후 전체 재실행에서 55 통과·1 실패·10 건너뜀. 저장 메뉴 한 건은 동일 빌드 단독 재실행 통과. 서버 변경 없어 미실행. |
| R1 1.0.4(37) 격리 호스트 | 2026-12-15 11 Pro | 단위 73 통과·0 실패·0 건너뜀 | 합성 Creator 한 쌍의 권한 거부 → 제한 허용 → 처리본 선택 → Rome 강도 3.5 → 가로·세로 EditorView 크기 계산 → 모의 Photos 저장 파일 디코딩 → 프로젝트 참조 재열기. 원본 문서 유지. QR Trim·저장 취소·재시도 포함. 27건과 겹치는 항목이 있어 합산하지 않는다. 원래 앱의 비식별 마지막 상태 folderRequired 유지 |
| R1 11 Pro UI | 2026-12-15 11 Pro | 5건 실행 전 중단 | 격리 앱의 UI 자동화 활성화 시간 초과가 두 번 발생. 실제 터치·작은 화면 버튼 접근·첫 Files 직접 선택은 후속 실기기 검증. 원래 앱을 교체하거나 기기 설정을 변경하지 않았다. 별도 Filter Test 11 및 검사 실행기는 삭제하지 않았다 |
| R1 영상 | 2026-12-15 BOKKI-Filter-Test | 17 통과·0 실패·0 건너뜀 | 미리보기 행렬 보완 후 VideoPreviewTests와 VideoReviewFixTests 재검사 |
| MAX11 1.0.4(37) 격리 호스트 | 2026-12-15 11 Pro | 수정 후 단위 27 통과·0 실패·0 건너뜀 | 기존 설치본을 유지한 Filter Test 11에서 합성 파일·모의 보관함 사용. 첫 실행 137건 통과 후 발견한 색차 1건과 실행 중단 2건 포함 재검사. 4개 위치 최대 RGB 거리(허용 12 미만)는 무태그 SDR 20.703 → 3.212, 601 3.212, HLG 0.551, 광색역 SDR 2.974. 10비트·고잡음·29.97 시각과 회전·소리·Creator·QR도 통과. 실제 HDR 촬영과 구분 |
| R1 Creator·Chart | 2026-12-15 BOKKI-Filter-Test | 단위 67 통과·0 실패·0 건너뜀, UI 3 통과·0 실패·0 건너뜀 | 선택 권한·제한·기기 정책 및 재열기, QR 처리·충돌·미인식, 합성 PhotoKit. 권한·미인식·폴더 선택·Trim 안내 캡처 4장 확인. SDR 미리보기 행렬 보완 전 단위 결과 |
| ALIGN1215 Files 선택 보호 | 2026-12-15 BOKKI-Filter-Test | 단위 38 통과·0 실패·0 건너뜀 | 선택기 표시 상태에서 다른 CAM 링크, 프로젝트 문서, Chart, 마켓 링크가 기존 요청을 가로채지 않는지 모델에서 검사했다. 합성 JPEG·MOV PhotoKit 재열기 포함. 앞선 38건과 중복. 실제 선택기에서 앱 전환은 실기기 확인 대기 |
| Creator 첫 연결 재시도 | 2026-12-15 BOKKI-Filter-Test | 단위 38 통과·0 실패·0 건너뜀, UI 1 통과·0 실패·0 건너뜀 | 실제 PhotoKit 합성 JPEG를 폴더 선택 직후 열고 29.97 MOV를 저장한 연결로 열었다. 단일 파일 경로도 검증. 다른 UUID, 시간 초과, Chart 전환 확인. creator-files-hint 화면 확인. 11 Pro의 첫 링크 검사 이후 변경 |
| CAM 1.0.3(161) → Filter 1.0.4(37) 개발판 | 2026-12-15 iPhone 11 Pro | 실기기 링크 수신 확인 | 새 HEIC 원본·처리본 한 쌍을 가리키는 격리 Creator 프로젝트. 첫 전환은 발신 성공만 확인. Filter를 `-BokkiAccess trial -BokkiBenchCreator`로 다시 실행한 뒤 같은 프로젝트 재전환에서 `Documents/creator-probe.txt`가 ready → folderRequired로 바뀜. 폴더 권한 요청 안내 단계까지 확인. 상태 파일에는 고정 문자열 하나만 기록 |
| Filter Debug 1.0.4(37) 로컬 | 2026-12-15 iPhone 11 Pro | 28 통과·0 실패·0 건너뜀 | CreatorProjectTests·FilterLinkTests·WiringTests. 비식별 상태값 검사 포함. 앱 실행 시 ready 확인 |
| Filter 전체 UI | 2026-12-15 BOKKI-Filter-Test | 55 통과·0 실패·10 건너뜀 | Creator 최초 폴더 안내, QR Trim 안내 포함. 별도 화면 촬영과 iPad 전용 검사 제외 |
| Filter 전체 단위 147스위트 | 2026-12-15 BOKKI-Filter-Test | 1,274 통과·0 실패·5 건너뜀 | Apple Log 미리보기 시 일괄 수동 변환 누락을 수정하고 전체 재실행. 합성 JPEG·29.97 MOV 각각 PhotoKit 등록 → Creator 파일 열기 → Rome 8 → 3.5 수동 프로젝트 저장 → 재열기 확인. 참조만 저장, CAM 문서 유지. 실촬영·실제 앱 전환은 별도 |
| CREATOR1215 Filter Debug 1.0.4(37) 로컬 | 2026-12-15 iPhone 11 Pro | 단위 24 + 52 통과·0 실패·0 건너뜀 | 첫 실행에서 메서드 이름만으로 선택되지 않은 두 건은 두 번째 실행에서 ProjectsTests와 VideoReviewFixTests 전체를 선택해 로그로 확인했다. 모의 보관함·임시 폴더·합성 영상, 29.97 프레임별 시각·방향·오디오·렌즈 보정, QR 저장 후 재열기, 10비트 및 HDR 태그 확인. 실촬영 Photos 연결은 별도 |
| CREATOR1215 Filter 로컬 | 2026-12-15 BOKKI-Filter-Test | 단위 134 통과·0 실패·0 건너뜀, UI 1 통과·0 실패·0 건너뜀 | 폴더·직접 열기·권한 거부·누락·모호한 짝·기존 편집 보호, 기존 앨범·프로젝트·영상 회귀. creator-files-hint 캡처 확인. 앞선 FIVE1215와 중복된 검사는 합산하지 않는다 |
| 앱 간 합성 연동 | 2026-12-15 macOS | 4개 대조 통과 | CAM CreatorLibrary로 작성한 동일 v1 JSON을 Filter·Encoder 판독 코드와 Editor 코어에서 읽어 처리본·촬영 순서 및 사진 1초 배치와 재열기 확인. Filter의 실제 합성 출력 두 개를 Editor → Encoder로 복사해 30·8프레임 전체 시각, 독립 표식 및 마지막 복사 바이트 일치 확인. 실제 앱 전환은 미검증 |
| FIVE1215 단위 20스위트와 Trim UI (BOKKI-Filter-Test) | 2026-12-15 개발판 | 단위 180 통과·0 실패·0 건너뜀, UI 1 통과·0 실패·0 건너뜀 | QR 프로젝트, 강도·Trim, 파일명 교차 거부, 잘못된 LUT 교체 방지, Chart 링크, HDR 태그, 사진, 혼합·영상 회귀. 합성 30000/1001 MOV의 복사본 SHA-256 동일·CAM 검사기 30패킷 일치. 렌더는 30프레임 시각·방향·오디오 동일, 렌즈 적용과 원본 표시 제거 확인. 원본에 색 태그가 없어 이 쌍의 색 태그는 미검증 |
| CAM·Chart 연동 단위 8스위트와 Trim UI (BOKKI-Filter-Test) | 2026-12-15 미커밋 | 단위 71 통과·0 실패·0 건너뜀, UI 1 통과·0 실패·0 건너뜀 | CAM 제공 5·6필드를 넣은 합성 JPEG·HEIC, MOV 재열기, Natural 짝 충돌, QR을 넣은 MOV와 합성 LUT 검증. UI는 데모 영상으로 qr-trim-hint 캡처에서 Rome 8과 두 줄 안내 확인. 실촬영 왕복은 3절 참조 |
| 단위 전체(Swift Testing, 시뮬레이터 BOKKI-Filter-Test) | 2026-12-14(한국 10종·Korea 칩·장면 태그·Backdrop 반영, 미커밋) | 1259개 중 1254 통과·0 실패·5 건너뜀 | 최초 실행 시 `StoreKitTests.startingTheTrialThenRunningOut()` 1건 부하 SIGTERM → `StoreKitTests` 단독 재실행 13/13 통과 |
| UI 전체(XCTest, 시뮬레이터 BOKKI-Filter-Test) | 2026-12-14(같은 변경, 미커밋) | 63개 중 53 통과·0 실패·10 건너뜀 | 건너뜀 10개는 스토어 캡처·레이아웃 투어·iPad 전용. 최초 실행 시 `MarketUITests.testTheMarketOpensFromTheGroupsAndSaysWhenItIsNotThereYet` 1건 부하 타임아웃 → 단독 재실행 통과. `korea-chip-scene-tags` 스크린샷 육안 확인 완료 |
| 한국 10종·Korea 칩·장면 태그·Backdrop·PostHog 단위 7스위트 | 2026-12-14(미커밋) | 60 통과·0 실패·0 건너뜀 | `ProLooksTests`·`KoreanPackAndGroupTests`·`LoadLooksTests`·`BaseLooksFileTests`·`RecipeRangesTests`·`CutoutStyleTests`·`FilterAnalyticsTests` |
| `FrostedPosterTests`·`FrostedPosterStageOneTests`·`DecorationTests` | 2026-12-10, ec14aa1 | 65 통과·0 실패 | 포스터 0·1단계(1단계 신규 12개) |
| `DecorateUITests` | 2026-12-10, ec14aa1 | 5 통과·0 실패 | 새 `testFrostedPosterTileAndWord`, 스크린샷 육안 확인. UI 전체는 포스터 1단계 뒤 돌리지 않음 |
| `FilterAnalyticsTests` | 2026-12-10 | 16 통과·0 실패·0 건너뜀 | PostHog, 전체 실행에서도 통과 |
| UI 전체(XCTest) | 2026-12-09, f5acdef 뒤 다시 | 61개 중 51 통과·0 실패·10 건너뜀 | 첫 실행은 부하로 시험 실행기가 실패해 다시 돌림. 건너뜀 10개는 스토어 캡처 등. 약 24분 |
| 서버(`cd server && npm test`) | 2026-12-14(한국 10종 `base-looks.json` 갱신 뒤) | 83 통과·0 실패·0 건너뜀 | 속성 테스트 `test/property.test.js` 포함(실패하면 `PROPERTY_SEED`·`PROPERTY_CASE`를 낸다) |
| 마켓 E2E(`Scripts/market_e2e.sh`) | 2026-11-25 | 1 통과 | |
| 실기기 단위(아이폰 11 Pro iOS 27.2.1, 디버그 80052c0) | 2026-12-06 | `StoreKitTests` 13·`JustBoughtTests` 6 통과, 2026-11-28에 실패한 `aMovieGetsOneFixedGainForAllItsFrames`·`anAccountIsMadeOnceAndItsTokenGoesOnlyInTheHeader`·`theProfileChecksTheNicknameAndWaitsForTheAccount` 통과 | 전체는 돌리지 않음 |
| 실기기 단위 전체(같은 폰, c19190f) | 2026-11-28 | `StoreKitTests`를 뺀 880개 중 859 통과·10 실패·11 건너뜀 | 그 뒤 영상 트랙·HDR·`aSizePresetSetsTheRate`는 고쳐 통과. (확인 필요: 남은 실패 4개의 이름이 기록에 없다. 다음에 전체를 돌려 다시 센다.) |
| 실기기 UI(아이폰 11 Pro) | 2026-12-09 | 시작 못 함 | "Timed out while enabling automation mode"(UI 자동화를 켠 뒤에도). 3.2 참고 |

### 4.2 측정 기록 (실기기, 숫자로 비교할 때 쓴다)

- 2026-12-25 아이폰 11 Pro(iOS 27.2.1) 디버그(`-BokkiBench poster,chart34,sam,parse,encoders,photo,verify,cancel`): 프로스티드 포스터 1800px 미리보기 29.7ms → 61.2ms(+31.5ms), 12MP(`4032×3024`) 콜드 저장 0.568s → 1.182s(콜드 Vision 분리 포함 +0.614s, 피크 메모리 232.7 → 303.7MB / +71.1MB, 수정 전 폴백은 2.791s·+176.3MB). Chart 34 33³ `.cube`(1.19MB) 파싱·복사 243.5ms. MobileSAM CPU 로드 426.7ms·임베딩 744.3ms(재호출 707.8ms)·마스크 327.3ms(185.1MB). 63썸네일 597.2ms, 12MP 일반 HEIC 저장 286.2ms(252.7MB), 4K·HD 영상 내보내기 4.09×~9.23× 실시간(`thermal = 0`).
- 2026-12-01 아이폰 11 Pro 디버그(`-BokkiBench brush,memory`): 누끼 붓 한 움직임 메인 12.1ms(빨간 면 2.1·흐린 면 4.4·이음 띠 5.4) → 획 중 흐린 면·띠를 빼 2.3ms. 48MP ProRAW(6048×8064) + 누끼(바깥 다른 룩): 현상 최고 821MB, 한 장 저장 최고 1,436MB·24초, 50장 배치 50/50 성공·최고 1,450MB(늘지 않음)·1,229초·끝 214MB·발열 serious. 12MP RAW 한 장 754MB, 50장 739MB·128초.
- 영상 게인 시험(2026-12-01): 평평한 회색 시험 영상은 원본 비트레이트가 수 kbps라 "Same as source"가 그 값을 지켜 기기 하드웨어 인코더가 첫 프레임을 거칠게 만든다(원본 100 → 첫 프레임 118, 뒤 123). 게인은 고정. 시험은 `.high` 크기로 본다.
- 저장 용량(심한 노이즈 HEVC): 상한을 건 뒤 2.22배 → 1.00배(2026-11-28).

### 4.3 가끔 실패하는 시험

- **`ProToolsUITests.testEachLayerTakesItsOwnLookAndEffectsInTheLightPanel`**: 증상 — 첫 화면에서 2분 동안 썸네일이 하나도 안 그려지고 사진이 안 열림. 빈도 — 부하가 높을 때 15번 중 1번(2026-12-03, 기록 `/Volumes/BOKKIFilterWork/tmp/flaky-1203`), 부하가 낮을 때 25번 모두 통과. 2026-12-06 Duo 시뮬레이터(부하 100 안팎)에서 같은 증상을 `sample`로 보니 앱은 `CameraFaceRegionDetector.detect`의 Vision 모델 준비를 기다리며 CPU 0%였고, 부하가 내려가자 열렸다(앱이 막힌 것은 확인 안 됨). 다음 — 또 나오면 멈춘 순간 `sample <pid> 5`를 떠서 같은 스택인지 본다. 같으면 첫 썸네일이 얼굴 찾기 준비를 기다리지 않게(얼굴 없이 먼저 그리고 나중에 다시) 고칠지 본다.
- **`StoreKitTests`**: ① 30번 반복 중 1번 `startTrial()` 직후 access가 notStarted로 남음 — 구매 직후 `currentEntitlements`가 늦는 것으로 보고 2026-12-05 확인된 거래를 바로 세게 고쳤다(`Store.Entitlements.merging`, 80052c0, 대표 승인). 또 나오면 다른 원인. ② Ask to Buy가 바로 구매된 것 2번(시험 설정이 늦게 적용된 것으로 추정). ③ 2026-12-01 6묶음을 함께 돈 시뮬레이터 1회에서 `aRefundTakesAccessAway`·`restoreWithNothingToRestoreSaysSo` 실패(앞 시험의 구매가 남은 것으로 보임, 부하 높음), 단독 실행에서는 다시 안 나옴. `askToBuyIsPendingNotAFailure`는 2026-11-25 수정 뒤 통과가 이어졌다. 다음 — ③이 또 나오면 `makeStore`의 "구매가 비기를 기다림"을 환불·복원 시험에도 쓰는지 본다. 실기기는 2026-12-06 13/13 통과.
- **부하로 인한 실패 일반**: 맥 부하가 높으면 "Failed to terminate"·시뮬레이터 실행 실패·시험 실행기 실패가 난다. 코드 문제로 단정하지 말고 그 시험만 다시 돌린다(AGENTS.md).
- **실기기 UI 시험 시작 실패**: 아이폰 11 Pro에서 "Timed out while enabling automation mode"(2026-12-09). 다음 — 폰 화면을 켜 두고 잠금 해제, "이 컴퓨터 신뢰", 설정 > 개발자 > UI 자동화를 확인한 뒤 짧은 묶음 하나(`LayoutUITests`)로 다시.

## 5. BOKKI CAM에 넘길 것 (그 저장소에서, 그 규칙대로)

- [ ] **불빛 그리기 비용**: 보케(배경 흐림 포함)와 렌즈 플레어가 슬라이더 한 칸에 각각 약 30ms(시뮬레이터, 프리즘은 약 3ms). 같은 사진이면 밝은 점 분석을 다시 쓰거나 작은 그림에서 찾으면 가벼워진다.
- [ ] **영상 Metal 경로**(`LiveLightTrailRenderer`)가 Trails의 Colour·Hue를 그리지 않는다. 이 앱은 불빛을 사진에만 쓰므로 지금은 영향 없음. 영상에 불빛을 넣을 때([idea.md](idea.md)) 요청한다.
- [ ] **RAW 레시피**(2026-12-02 연결): 이 앱이 결과에 쓰는 레시피(`author: filter`, 룩 id·강도 포함)를 BOKKI CAM은 아직 읽지 않는다. CAM이 쌓기(`uniform3`·`hdrBracket3`) 때 나머지 프레임을 DNG로 보관함에 남기는지 확인(남기지 않으면 이 앱의 Stack은 사람이 따로 찍은 연속 DNG에만 쓰인다). 레시피에 Apple 경로의 Boost 값 자리가 없어 이 앱은 Apple 경로 레시피에서 자기 Boost를 쓴다.
- [ ] **`CameraLUTRenderer.prepare`가 큰 큐브에서 느렸다**: Float 변경(PERF1117) 뒤 다시 재서 필요하면 넘긴다.

## 6. 운영 (서버·마켓·모니터) 확인 항목

- [ ] **오류 알림 메일**: Cloudflare 모니터 "Filter Market server error"(Workers Logs `level = error`, 1분, support@bokkiyaw.com, 2026-12-04)가 실제 오류로 메일을 보내는지는 아직 못 봤다. 처음 오류가 나면 메일이 왔는지 확인하고 날짜를 적는다.
- [ ] **App Attest 증명 비율**: 관리 페이지 Points 탭 / `GET /v1/admin/attest`의 날짜별 비율을 주마다 본다 → 1의 `ATTEST_REQUIRED` 결정.
- [ ] **User filters 운영**([community.md](community.md) "정식 등록 요청"): Access 서비스 토큰 `bokki-filter-community-pull`(1년, **2027-12 초 만료**)과 관리자 주소 Service Auth 정책을 만들었고 `/v1/admin/approved`가 200(2026-12-03, 승인된 룩 0개). 승인된 룩이 생기면 `python3 Scripts/community_pull.py`로 넣고(계정을 지운 사람 것은 `--rename`), 그 업데이트가 출시되면 `--shipped`. 2027-11 안에 토큰을 바꾼다.
- [ ] **사진 백업 cron**: 15분 cron `syncPhotoBackup`이 원본 버킷의 `backup-sync/` 표시를 비우는지 가끔 본다(`npx wrangler r2 object list bokki-market-photos --prefix backup-sync/` 같은 조회, 표시가 계속 쌓이면 오류 줄 확인).
- [ ] **접속 제한**: Cloudflare Rate limiting(IP당 10초 120회, 2026-12-03 설정)이 실제로 429를 내는지는 확인하지 않았다. (확인 필요: 한 번 짧게 시험할지, 대시보드 이벤트로만 볼지.)
- [ ] **인기순 cron**: 15분 `rescore`가 지난 하루 한도 행을 지우고 점수를 낮추는지(2026-12-04 첫 실행에서 10→0 확인). 순위가 이상하면 `score != likes + uses` 룩 수를 본다.
- [ ] **PostHog 사용량**(1.0.4(37)부터 활성): 무료 범위 안에서만 쓴다. `screen_view`가 월 20만 건을 넘으면 50%로 낮춘다([release.md](release.md) "분석").

## 7. 참고: 의도된 제한과 다시 시도하지 말 것

**의도된 제한(바꾸려면 대표 결정)**
- 누끼는 사진 한 장 저장에만 쓴다. 일괄·영상은 누끼 없이 저장한다. 즐겨찾기는 누끼를 저장하지 않고, 프로젝트만 저장한다.
- 불빛·누끼·곡선·색 범위는 영상에 적용하지 않는다.
- 색 표 둘인 룩(`SplitLook`)은 사진 전용이다(대표 2026-11-30). 영상 룩 줄에 나오지 않고 영상 저장·일괄은 거절한다. 영상에서 쓰려면 프레임마다 나누는 방법(깜빡임·속도)을 먼저 정해야 한다.
- 프로스티드 포스터는 사진 전용, 값은 고정(대표 2026-12-10).
- 프로젝트 이름 바꾸기는 없다(첫 화면 카드는 2026-12-02부터 모두 보인다).
- 사진을 닫은 뒤에도 아래쪽 컨트롤이 비활성 표시 없이 보인다. 사진이 없으면 동작하지 않는다.
- MobileSAM은 CPU 전용이다. A13에서 GPU·ANE는 빈 마스크를 냈다. 더 느린 기기가 나오면 사진을 연 직후 백그라운드로 미리 인코딩한다(`samCache` 자리).
- 기준 컷 차트는 반사광 등으로 맞춤이 나쁘면 거절만 한다(`ChartReference.Failure.notTrusted`). 이상치를 빼고 다시 맞추지 않는다.
- 룩 뒤 축소 순서는 룩 먼저(대표 2026-12-02; 축소 먼저가 10~13% 빠르지만 픽셀이 달라지고 메모리를 더 씀).

**다시 시도하지 말 것(재 봤고 이득 없음)**
- 커스텀 룩 마감을 엔진의 `CameraLUTFinish.setUserFinish`로 넘기기(2026-12-05 검토): 얼굴 빛(faceGlow)은 엔진의 사용자 표에 없고, 영상에서 사진 전용 스타일을 빼는 것과 두 표 룩을 합친 뒤 한 번 그리는 순서를 엔진 쪽에서 따로 맞춰야 해서 `UserFinish.apply` 두 곳을 그대로 둔다.
- 항목당 에셋 로드 공유(약 2ms), 색 공간 조회 캐시.
- 썸네일 줄을 한 장에 나란히 놓고 한 번에 그리기(2026-11-30): 49개 347ms → 250ms(1.4배)뿐이고, 위치에 따라 달라지는 룩(Otaru Snow 등)은 픽셀이 달라졌다.
- 보관함 리소스 읽기를 모든 코어로 나누기(2026-11-30): 4,512장 25.8초 → 24.2초(1.1배).
- `ToneMeasure.movie`의 프레임 시간 허용 오차: 이미 기본값(무제한)이다.
- BEN3 배경 제거(대표 2026-12-10 보류): [idea.md](idea.md).
