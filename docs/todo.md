# 액션 아이템과 검증 (2026-12-10 기준)

> 이 저장소의 남은 일은 이 파일 하나에만 적는다: 대표 할 일·결정, 구현할 것, 실기기 검증, 시험 현황, BOKKI CAM에 넘길 것, 운영 확인. 다른 문서(next-prompt, release, architecture, community, idea)에는 할 일 목록을 두지 않고 여기로 링크한다.
> - 끝낸 것은 지운다(기록은 git log, 빌드별 변경은 [release.md](release.md) "TestFlight 기록").
> - 실기기에서 확인한 항목은 결과(날짜·기기·빌드·숫자)를 커밋 메시지나 [next-prompt.md](next-prompt.md)에 남기고 여기서 지운다.
> - 설계는 [architecture.md](architecture.md), 마켓은 [community.md](community.md), 다음 버전 아이디어는 [idea.md](idea.md). 엔진·카메라 앱의 남은 일은 BOKKI CAM 저장소의 `test.md`에만 있다.
> - 확실하지 않은 항목은 지우지 않고 "(확인 필요: …)"를 붙인다.

## 1. 대표가 할 일 / 대표 결정 대기

질문은 질문 도구로 한국어 객관식(추천 먼저)으로 묻는다. 아래 선택지는 그대로 쓸 수 있게 적었다.

**대표가 직접 할 일**
- [ ] **실기기 확인**(아래 3): 먼저 3.1(TestFlight 1.0.3(35))의 민감 사진 검사·카카오톡 버튼, 그다음 3.2(다음 빌드 후보, main)의 꾸미기 글자·도구 줄. 결과를 날짜·기기·빌드와 함께 알려 주면 이 파일에서 지운다.
- [ ] **PostHog 분석 켜기**(구현 끝 2026-12-10, 2.2): ① 맥에서 `Config/PostHog.local.xcconfig`를 만들고 `POSTHOG_API_KEY = <프로젝트 키>` 한 줄(저장소·문서·대화에 키를 쓰지 않는다) ② App Store Connect 앱 개인정보 라벨에 세 항목(Product Interaction·Performance Data·Other Diagnostic Data, 계정에 연결 안 됨, 추적 아님)을 더해 게시([app-store-privacy-label.md](app-store-privacy-label.md)) ③ 웹 방침 `bokkiyaw.com/privacy/filter/`의 "분석 도구 없음"을 고쳐 배포(사이트 저장소 `~/Documents/bokkiyaw-site`). ②③은 키를 넣은 첫 빌드를 TestFlight·심사에 올리기 **전에** 끝낸다. (구현 커밋 후 세부 갱신)
- [ ] **D-Log 짝 영상 촬영**(Osmo Action 6): 삼각대로 같은 위치·화각에서 D-Log와 일반 모드 짝을 찍어 카드 원본으로 준다. 촬영 조건은 [dlog-action6.md](dlog-action6.md) 끝. 받으면 3.7의 `dlog_fit.py`를 돌린다.
- [ ] **1.0.3 출시 뒤 할 일**(1.0.3은 2026-12-10 App Store Connect 조회로 READY_FOR_SALE, 1.0.4 버전은 PREPARE_FOR_SUBMISSION으로 만들어져 있다): 6의 User filters 운영(`community_pull.py --shipped`는 승인 룩이 있을 때만), 아래 카카오 결정, App Attest 증명 비율 보기.

**대표 결정 대기**
- [ ] **카카오톡 OPEN IN APP 버튼을 실제 사이트에 올릴까**(조건: 1.0.3 출시(2026-12-10 확인, 충족) + 3.1의 카카오톡 확인 통과): ① (추천) 3.1 카카오톡 확인이 통과하면 바로 올린다 ② 1.0.4가 나간 뒤 올린다(옛 앱 비율이 더 줄 때까지) ③ 올리지 않는다. 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함, 미리보기 kakao-test.bokkiyaw.pages.dev)에만 있다. 1.0.2 이하 앱은 `bokkifilter://`를 모른다.
- [ ] **App Attest를 강제로 켤 때(`ATTEST_REQUIRED=1`)**: 관리 페이지 Points 탭(또는 `GET /v1/admin/attest`)의 날짜별 증명 비율을 보고 정한다(대표 2026-12-02). 선택지: ① (추천) 최근 7일 좋아요·받기의 증명 비율이 95% 이상이면 켠다 ② 계속 기록만 ③ 지금 켠다. 켜면 증명 없는 행동은 포인트가 없고, 증명한 계정 만들기는 IP당 하루 30개([community.md](community.md) "켜는 순서"). 앱은 1.0.1(2026-12-01 판매)부터 증명을 보낸다.
- [ ] **한국 감성 10종(엔진 도착 뒤, 2.3)**: ① 이름 10개(Mokpo·Chuncheon·Gyeongju·Jeonju·Gangneung·Geoje·Yeosu·Suncheon·Pohang·Gunsan)를 그대로 쓸지 ② 무료 3종: (추천) Mokpo·Jeonju·Geoje / 다른 조합 / 모두 PRO ③ 새 그룹 "Korea" 칩: (추천) 만들지 않음 / 만든다(새 컨트롤) ④ Jeonju가 Seoul과 OKLab 거리 3.0 미만이면: (추천) Seoul과 합친다 / 색을 더 벌린다. 설계는 [look-pack-korean-cinematic-10.md](look-pack-korean-cinematic-10.md).
- [ ] **프로스티드 포스터 1단계의 Backdrop 줄**(2.1 구현 중 정함): 포스터가 켜지면 누끼 Cutout 탭의 Backdrop(투명·색·사진) 줄은 포스터 배경에 덮여 효과가 없다. ① (추천) 포스터가 켜지면 Backdrop 줄을 흐리게 하고 한 줄 안내 ② 그대로 둔다 ③ 포스터가 켜지면 Backdrop을 숨긴다. 시뮬레이터 화면을 보여 주고 묻는다.
- [ ] **지우개 모델**: MI-GAN 512(MIT)를 직접 Core ML로 바꿔 아이폰 11 Pro CPU에서 512×512 한 번이 1초 안이면 PatchMatch 대신 쓸까. ① (추천) 재 보고 정한다 ② PatchMatch 그대로 ③ LaMa(약 40MB 6비트)도 같이 잰다. 조건은 [release.md](release.md) "지우개 모델".
- [ ] **보정 Done 뒤 원본으로 되돌리기 버튼**(Photos의 Revert 같은 것, 새 컨트롤): ① (추천) 지금은 만들지 않음(Undo·프로젝트로 충분) ② Retouch 화면에 Revert 추가.
- [ ] **워터마크를 HDR 게인맵에도 찍을까**: 지금은 SDR 표시 기준이라 게인맵에는 안 찍힌다. 3.5 "사진 일반"의 HDR 워터마크 확인 뒤 ① (추천) 그대로(SDR에만) ② 게인맵에도 찍는다.
- [ ] **맥(아이패드 앱 그대로)에서 App Store 제공 켜기**: 3.2의 맥 확인이 끝난 뒤 ① (추천) 켠다 ② 아이폰·아이패드만.
- [ ] **UI/UX 레퍼런스 사이트 목록을 AGENTS.md·docs에 상설 링크로 둘지**(비야 브리지 20261208-2041 회신): ① (추천) 두지 않음(브리지 done 문서로 충분) ② docs에 링크 한 줄.

**조건이 생기면 하는 결정(지금은 할 것 없음)**
- 계정을 지운 사람의 승인된 룩: 대표가 새 이름을 지어 다음 업데이트에 넣는다(대표 2026-12-02). `python3 Scripts/community_pull.py --rename <등록 id>="새 이름"`. 승인된 룩이 0개라 지금은 없음.
- 개인정보 라벨 Coarse Location: 심사에서 국가 항목을 물으면 그때 더한다(대표 2026-12-02). 지금은 그대로.
- 사진 앱 공유 시트 확장([idea.md](idea.md) 1.1 후보)을 시작할 때: 대표 계정으로 개발자 포털에서 App Group `group.com.bokki.filter`를 만들고 `com.bokki.filter`와 확장 번들 ID에 연결한다(API로 못 만든다).

## 2. 구현할 것 (순서대로)

### 2.1 프로스티드 글래스 분할 포스터 — 1단계(화면에 연결)

- **목적**: 위는 사진, 아래는 프로스티드 유리 포스터(블루 배경·스파클·한 단어·유리 피사체)로 나눈 한 장을 만든다(비야 브리지 `inbox/20261208-2122-frosted-glass-split-poster-effect.md`, 대표 결정 2026-12-10).
- **대표 결정(2026-12-10)**: 자리는 Decorate > Frame 탭의 **"Frosted" 타일** + 타일 아래 **단어 입력칸 하나**(새 컨트롤 2개). 값은 **고정 프리셋**(슬라이더 없음). **PRO**(Decorate 안이라 새 판정 없음, 무료는 흐림 + "part of PRO" 한 줄). 기본 단어 **"BLOOM"**. → [approvals.md](approvals.md)에 한 줄 추가(구현 커밋과 같이).
- **0단계(끝남, 2d827e1)**: `BOKKIFilter/FrostedPoster.swift`(값 타입 `FrostedPoster`·`PosterFace`·`PosterDepth`, 그리기 `FrostedPoster.apply(_:to:mask:)`, Core Image 기본 필터만), `BOKKIFilterTests/FrostedPosterTests.swift` 22/22 통과(2026-12-10). 화면·`Decoration`에는 연결하지 않았다. 0단계 측정(시뮬레이터, 합성 이미지): 미리보기 1350×1800에서 포스터가 +28.0ms(목표 +40ms 안), 3000×4000에서 +161.5ms(실제 저장 경로가 아닌 합성 기준이라 "+15%" 목표는 1단계에서 실제 저장으로 다시 잰다), 미리보기 300×400과 저장 600×800의 차이 평균 0.32/255. 지시서와 다르게 한 곳: 테두리 빛은 Sobel 대신 |M(x+d)−M(x−d)|, 스파클 개수는 긴 변 1800 기준 면적, 틴트는 luma 가중 `CIColorMatrix`. 설계 정본은 처리 뒤 `pickle-bridge/done/20261208-2122-frosted-glass-split-poster-effect.md`와 architecture.md의 해당 문단이다(따로 design 문서를 만들지 않는다).
- **바꿀 파일**:
  - `BOKKIFilter/Decoration.swift`: `Decoration.poster: FrostedPoster?`(옵션, 옛 프로젝트는 `decodeIfPresent`로 그대로 열림), `isEmpty`·`sanitized`에 `poster` 포함.
  - `BOKKIFilter/Views/DecorPanel.swift`: Frame 탭 타일 줄에 "Frosted"(`bokki.filter.decor.frame.frosted`), 고르면 타일 줄 아래 단어 입력칸(Text 탭 입력칸과 같은 모양, `bokki.filter.decor.frame.frostedWord`, 24자 자르기). 글꼴 칩·슬라이더 없음. 다른 프레임(White·Polaroid·Film·Shot info)과 동시에 켤지 정한다(추천: Frosted를 고르면 다른 프레임은 꺼짐, 같은 타일 줄이므로 하나만).
  - `BOKKIFilter/EditorModel+Decor.swift`: 포스터 켜기·끄기·단어 바꾸기, PRO 판정은 기존 `ProTool.decorate`.
  - `BOKKIFilter/FilterEngine.swift`: `exportWithFacts`(647행 근처 `light.activePicture.map { $0.finish(whole) }`)와 미리보기 경로(584행 근처)를 **자르기(`picture.geometry.apply`) → `FrostedPoster.apply` → `picture.adjust.finish`** 셋으로 나눈다. 포스터가 없으면 지금과 같은 순서·같은 결과. `PictureEdit.finish` 자체는 바꾸지 않는다(영상 등 다른 호출자).
  - 마스크: 누끼가 있으면 `cutout.mask`(사용자가 고친 것), 없으면 `SplitLook.mask(for:context:)`의 사다리(`VisionCutout.subject` → `SplitLook.autoMask`, `workSide` 960). 마스크도 같은 `picture.geometry.apply(to:)`를 지난다. `ImageCache`에 (사진, geometry key, 마스크 revision)으로 사진마다 한 번.
  - `BOKKIFilter/EditorModel+Preview.swift`: 미리보기 키에 `poster.key`(단어만 바꿔도 다시 그림). 끄는 동안(`dragging`, 긴 변 1024)에도 같은 함수.
  - 프로젝트 저장(`ProjectFile.decor`)은 `Decoration`에 실리므로 따로 고칠 것 없음(시험으로 확인).
- **범위**: 사진만. 영상에는 걸지 않는다(영상 Decorate 경로에서 Frosted 타일을 숨기거나 흐리게, 프레임 탭이 영상에 없으면 할 것 없음 — 코드로 확인). 일괄 저장은 지금 Decorate와 같은 규칙을 따른다.
- **단계**: ① `Decoration.poster` + Codable 시험 ② 엔진 세 줄 나누기 + "포스터 없음 = 지금과 바이트 동일" 시험 ③ 마스크 사다리·캐시 ④ 패널 타일·입력칸 ⑤ 미리보기 키 ⑥ approvals·architecture("꾸미기" 절과 내보내기 순서) 갱신 ⑦ 단위 시험·UI 시험 ⑧ 실기기(3.2).
- **단위 시험**(`FrostedPosterTests`에 더하기 또는 `DecorationTests`): 옛 프로젝트 JSON(포스터 없음)이 그대로 열림, 포스터 왕복 Codable, `sanitized`(24자·범위), 포스터 없음일 때 내보내기 결과가 바뀌지 않음, 자르기 뒤 분할 위치가 저장 캔버스의 50%, 마스크 없음(피사체 못 찾음)에서도 아래 패널 전체가 프로스트, 같은 값으로 두 번 그리면 바이트 동일, 위쪽 절반이 원본과 바이트 동일, 미리보기와 저장을 같은 크기로 줄여 평균 픽셀 차이 ≤ 2/255.
- **UI 시험**(`DecorateUITests`): `-BokkiAccess trial -BokkiDemoPhoto`로 열고 Decorate → Frame → Frosted → 단어칸에 "BLOOM"이 들어 있는지 → 단어를 바꾸고 → 스크린샷 첨부(`XCTAttachment`) → Save가 성공하는지. 무료(`notStarted` 끝난 체험)에서 타일이 흐리고 "part of PRO" 한 줄. 스크린샷은 xcresult에서 꺼내 직접 본다(AGENTS.md 함정).
- **끝난 기준**: 단위 해당 스위트 통과·0 실패, 전체 단위 0 실패, `DecorateUITests` 통과와 스크린샷 육안 확인, 미리보기 1800px 추가 시간 ≤ +40ms(시뮬레이터 숫자 기록), 12MP 저장 시간 증가 ≤ 15%, 메모리 증가 ≤ 60MB(못 재면 못 쟀다고 적는다), approvals·architecture 갱신, 3.2에 실기기 항목.

### 2.2 PostHog 분석 마무리 (구현 끝, 2026-12-10, 2d827e1)

- **목적**: 익명 사용 기록(`app_open`·`screen_view`·`feature_used`·`error`·`perf`)으로 사용 패턴·오류·성능을 본다(비야 브리지 `inbox/20261208-0946-posthog-analytics-sdk.md`, 대표 2026-12-08). 새 컨트롤 없음. 키가 없으면 SDK를 켜지 않는다.
- **구현(2026-12-10)**: `BOKKIFilter/Analytics/FilterAnalytics.swift`(닫힌 이벤트·속성 허용 목록·구간화·키 처리·PostHog 연결)·`FilterAnalytics+Editor.swift`(화면·패널 판별, 저장 결과), `Config/PostHog.xcconfig`(키 비움, git이 무시하는 `PostHog.local.xcconfig`를 읽음), `project.yml`(posthog-ios 3.59.3 이상, 앱 대상만), `Info.plist`(`PostHogAPIKey`·`PostHogHost`), `PrivacyInfo.xcprivacy`(Product Interaction·Performance Data·Other Diagnostic Data, 연결 안 됨·추적 아님). 자동 수집·세션 리플레이·설문·오류 자동 수집은 모두 끔, `personProfiles = .never`, GeoIP 끔, `distinct_id`는 설치마다 무작위 UUID(마켓 계정과 무관). 키가 비었거나 XCTest 아래이거나 `-Bokki…` 인자로 띄운 디버그 실행이면 SDK를 켜지 않는다. 설계는 architecture.md "분석".
- **요청과 다르게 한 것(대표 확인)**: ① 라벨 항목을 셋으로(요청은 Product Interaction 하나): `perf`는 Apple 정의상 성능 데이터, `error`는 진단 데이터라서. 하나로 줄이려면 그 두 이벤트와 plist 두 항목을 같이 뺀다. ② `look_kind` 값은 BOKKI CAM과 같은 `city_lut`·`recipe`·`custom`·`none`에 `community`를 더했다.
- **연결 안 한 이벤트**: look reset, points earn, chart target_send(이 앱에 해당 동작 없음).
- **남은 것**: 대표 할 일 1(키·라벨 3항목·웹 방침), 키를 넣은 디버그 빌드로 실기기 확인 3.2 "분석", 키 없는 빌드에서 네트워크 요청 0 확인.
- **끝난 기준**: 키 없는 빌드에서 네트워크 요청 0, 키 넣은 디버그 빌드에서 PostHog Live events에 `app: "bokki-filter"` 이벤트가 오고 금지 필드(사진·파일 이름·룩 이름·닉네임·토큰·UUID 꼴 문자열)가 없다.

### 2.3 한국 감성 10종 룩 — 앱 쪽 배치 (엔진 BOKKI CAM 대기)

- **목적**: BOKKI CAM 엔진에 들어올 10종(Mokpo·Chuncheon·Gyeongju·Jeonju·Gangneung·Geoje·Yeosu·Suncheon·Pohang·Gunsan)을 이 앱의 룩 줄·무료 판정·서버에 맞춘다. 설계 정본 [look-pack-korean-cinematic-10.md](look-pack-korean-cinematic-10.md), 할 일 원문은 `pickle-bridge/done/20261208-2114-korean-cinematic-10-looks-benchmark.md` 8.2절.
- **시작 조건**: BOKKI CAM이 `CameraLUTKit`에 10종을 넣고 `ENGSHARE1102`대로 알려 온 뒤(2026-12-09 확인: 엔진에 10종 0건, 그쪽 지시서 pending). 엔진·큐브·`Shared/base-looks.json`을 손으로 고치지 않는다.
- **바꿀 파일과 단계**:
  1. `Scripts/make_base_looks.py --pro <file>`로 `Shared/base-looks.json` 재생성(`BaseLooksFileTests`가 "missing from the file"로 실패하면 이것).
  2. `BOKKIFilter/ProLooks.swift` `alsoFree`에 대표가 정한 무료 3종(기본 제안 Mokpo·Jeonju·Geoje)과 `base-looks.json`의 `pro: false`를 같이 고친다. `freeShare`(그룹별 5분의 1 이상) 확인.
  3. 서버 `pro` 반영 배포는 **대표 요청 시에만**(`cd server && npx wrangler deploy`, 공개 목록 200 확인, 버전 ID를 next-prompt에). 앱만 먼저 나가면 서버가 옛 판정으로 포인트 열기를 판단한다.
  4. 문서: README "도시 필터 53개" → 63개, architecture 룩 목록 문단에 10종 한 줄, next-prompt 상태.
- **단위 시험**: `LooksTests`·`ProLooksTests`·`BaseLooksFileTests`·`RecipeRangesTests`, 필요하면 `VideoExportTests`에 새 룩 1종(영상 경로).
- **끝난 기준**: 설계 문서 9절 숫자(구별 거리 ≥ 3.0, 피부 hue 이동 ≤ 8°, 12MP 저장 증가 ≤ 10%, 4K 30초 10종 저장 성공, 아이폰 11 Pro 메모리 증가 ≤ 50MB)를 보고, 3에 실기기 항목(룩 줄 순서·무료 표시·각 룩 미리보기=저장)을 넣는다.

### 2.4 장면 태그 표시 (A안, 대표 승인 2026-12-08 — 엔진 BOKKI CAM 대기)

- **목적**: 룩 이름·강도 아래 **사진 정보 줄**에 장면 태그 한 줄("Night · Night walk · City lights"), Filter Market 카드에 같은 줄. 새 칩·버튼 없음. 원문은 `pickle-bridge/done/20261208-2128-korean-looks-scene-tags-a-confirmed.md` 2절.
- **시작 조건**: BOKKI CAM `CameraLUTKit`의 `sceneTags` 표(룩 id → 태그 3개, 기존 53종 포함)가 main에 들어온 뒤(2026-12-09 소스 검색 0건). 태그 값은 이 저장소에 복사·하드코딩하지 않고, 문구를 번역·요약하지 않는다.
- **단계**: ① 엔진 표에서 3개를 받아 ` · `로 이어 한 줄(그 줄의 기존 작은 글씨, 1줄, 넘치면 태그 2개까지, 말줄임) ② 마켓 카드에 같은 줄(카드 크기·그리드 열 수는 바꾸지 않고 카드 안 여백으로 흡수) ③ 태그 없는 룩(가져온 `.cube` 등)은 줄을 그리지 않는다(빈 줄·구분점 없음). 표시 문자열은 순수 함수로 뺀다.
- **단위 시험**: 표시 문자열 3개·2개 잘림·빈 값. `LooksTests`·`ProLooksTests`·`BaseLooksFileTests` 그대로 통과.
- **UI 시험·화면**: 룩 줄 1줄, Dynamic Type 최대에서 잘림 없음, 다크 모드 대비, 마켓 카드 같은 줄 — 시뮬레이터 스크린샷 경로를 적는다. 실기기는 못 하면 "돌리지 않았다".
- **끝난 기준**: 위 시험 통과, architecture 갱신, 3에 실기기 항목.

### 2.5 그 밖의 코드

- [ ] **strict concurrency 남은 경고 하나**(2026-11-24부터 앱 대상 `SWIFT_STRICT_CONCURRENCY: complete`, 경고만): `VideoFilter.previewComposition`의 `AVMutableVideoComposition`(iOS 26 지원 중단). 새 `AVVideoComposition(applyingFiltersTo:)`는 만든 뒤 `renderSize`·색 태그를 바꿀 수 없어 작은 미리보기 크기와 HDR 태그를 못 준다. 맞는 대체 API가 생기면 바꾸고 HDR 영상 미리보기(3.5)를 다시 본다. `PictureSurface`의 `loop`·`firstFrame`은 `nonisolated(unsafe)`로 고쳤다: 실기기 영상 반복 재생은 3.5에서 본다.
- [ ] **맥 Vision 마스크 Float32** (확인 필요): BEN3 비교 때 맥에서 Vision 마스크가 Float32라 앱의 `.L8` 변환이 nil을 냈다(브리지 20261208-2118 회신). 맥의 아이패드 앱에서 누끼 Subject는 2026-12-06에 동작했으므로 비교 도구(맥 네이티브)에서만일 수 있다. 3.2 맥 확인 때 Subject·Sokcho(두 표 룩 자동 마스크)가 빈 마스크로 떨어지지 않는지 본다. 떨어지면 `.L8` 변환에 Float32 경로를 더하고 시험을 붙인다.

## 3. 실기기 검증

**공통**: 공용 아이폰 11 Pro(00008030-001628201AD2802E)는 `mkdir /tmp/bokki-device-00008030-001628201AD2802E.lock`으로 잡고 끝나면 `rmdir`. 확인하면 날짜·기기(iOS 버전)·빌드·숫자(시간·메모리)를 적고 항목을 지운다. 실패하면 증상·재현 단계·스크린샷 경로를 항목 아래에 적고 남긴다. 판매 중 1.0.2(33)(심사 중 1.0.3(35)). 빌드에 무엇이 들었는지는 [release.md](release.md) "TestFlight 기록".

### 3.1 1.0.3(35)에서 먼저 볼 것 (App Store 1.0.3이나 TestFlight 35)

- [ ] **올리기 전 민감 사진 검사**(`SensitivePhotoCheck`, 1.0.3(34)부터 권한 들어감, 2026-12-03 서명 확인): 아이폰 설정 > 개인정보 보호 > 민감한 콘텐츠 경고를 **켠** 채 ① 마켓 Share로 보통 사진(풍경·음식)을 올린다 → 그대로 올라간다 ② 프로필 사진을 보통 사진으로 바꾼다 → 바뀐다 ③ 경고를 끈 채 같은 것 → 그대로 올라간다. 기록: 기기·iOS·빌드, 올리기 걸린 시간(검사로 늘었는지). 민감한 사진은 시험하지 않는다(필요하면 Apple 시험 방법 확인 뒤).
- [ ] **카카오톡에서 필터 링크**(앱 전용 주소 `bokkifilter://f/<id>`, 1.0.3(35)): ① TestFlight 35를 깐 아이폰(지난번 아이폰 18 Pro Max)에서 카카오톡 채팅에 `https://bokkiyaw.com/f/<마켓에 있는 id>`를 보내고 누른다 → 홈페이지 카드가 열린다(카카오톡이 자기 안 브라우저로 엶, 예상된 동작) ② 시험 사이트 kakao-test.bokkiyaw.pages.dev의 같은 카드에서 OPEN IN APP 버튼 → 앱이 열리고 마켓 위에 그 룩 카드가 뜬다(앱이 꺼져 있을 때·켜져 있을 때) ③ 메모 앱에서 같은 https 링크 → 앱이 바로 열린다(Associated Domains). 지난 기록(2026-12-04, 아이폰 18 Pro Max, 맥에서 설치한 커밋 전 1.0.3(34)): 메모 앱 → 앱 열림, 카카오톡 → 홈페이지 카드, `kakaotalk://web/openExternal` 버튼 → 앱 못 엶(실제로 눌렀는지 미확인), `bokkifilter://` 버튼 → 앱 열림. 통과하면 1의 카카오 결정으로.
- [ ] **Share Link·필터 링크**(1.0.3(34)부터): 마켓 카드 … 메뉴 → "Share Link" → 공유 시트에 `https://bokkiyaw.com/f/<id>`. 메시지로 보낸 링크를 앱이 깔린 다른 폰에서 누르면 그 룩 카드가 열리는지, 지운 룩의 링크는 "This look is no longer on the Filter Market."인지, 앱 없는 기기·PC 브라우저에서는 전후 사진 카드인지.

### 3.2 다음 빌드 후보 (main, TestFlight 전 — 디버그 빌드 설치로 본다)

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

### 4.1 최근 숫자

| 묶음 | 날짜·커밋 | 결과 | 비고 |
|---|---|---|---|
| 단위 전체(Swift Testing, 시뮬레이터 BOKKI-Filter-Test) | 2026-12-10, f5acdef + PostHog + 포스터 0단계(커밋 전 작업본) | 1243개 중 1228 통과·0 실패·15 건너뜀 | 건너뜀은 RAW·실기기 전용 등. 맥 부하로 약 69분. 그 앞 2026-12-09 f5acdef 1205·0·6 |
| `FrostedPosterTests` | 2026-12-10, 2d827e1 | 22 통과·0 실패 | 프로스티드 포스터 0단계 |
| `FilterAnalyticsTests` | 2026-12-10 | 16 통과·0 실패·0 건너뜀 | PostHog, 전체 실행에서도 통과 |
| UI 전체(XCTest) | 2026-12-09, f5acdef 뒤 다시 | 61개 중 51 통과·0 실패·10 건너뜀 | 첫 실행은 부하로 시험 실행기가 실패해 다시 돌림. 건너뜀 10개는 스토어 캡처 등. 약 24분 |
| 서버(`cd server && npm test`) | 2026-12-04(리뷰 수정 뒤), 2026-12-05 재확인 | 83 통과·0 실패·0 건너뜀 | 속성 테스트 `test/property.test.js` 포함(실패하면 `PROPERTY_SEED`·`PROPERTY_CASE`를 낸다) |
| 마켓 E2E(`Scripts/market_e2e.sh`) | 2026-11-25 | 1 통과 | |
| 실기기 단위(아이폰 11 Pro iOS 27.2.1, 디버그 80052c0) | 2026-12-06 | `StoreKitTests` 13·`JustBoughtTests` 6 통과, 2026-11-28에 실패한 `aMovieGetsOneFixedGainForAllItsFrames`·`anAccountIsMadeOnceAndItsTokenGoesOnlyInTheHeader`·`theProfileChecksTheNicknameAndWaitsForTheAccount` 통과 | 전체는 돌리지 않음 |
| 실기기 단위 전체(같은 폰, c19190f) | 2026-11-28 | `StoreKitTests`를 뺀 880개 중 859 통과·10 실패·11 건너뜀 | 그 뒤 영상 트랙·HDR·`aSizePresetSetsTheRate`는 고쳐 통과. (확인 필요: 남은 실패 4개의 이름이 기록에 없다. 다음에 전체를 돌려 다시 센다.) |
| 실기기 UI(아이폰 11 Pro) | 2026-12-09 | 시작 못 함 | "Timed out while enabling automation mode"(UI 자동화를 켠 뒤에도). 3.2 참고 |

### 4.2 측정 기록 (실기기, 숫자로 비교할 때 쓴다)

- 2026-12-01 아이폰 11 Pro 디버그(`-BokkiBench brush,memory`): 누끼 붓 한 움직임 메인 12.1ms(빨간 면 2.1·흐린 면 4.4·이음 띠 5.4) → 획 중 흐린 면·띠를 빼 2.3ms. 48MP ProRAW(6048×8064) + 누끼(바깥 다른 룩): 현상 최고 821MB, 한 장 저장 최고 1,436MB·24초, 50장 배치 50/50 성공·최고 1,450MB(늘지 않음)·1,229초·끝 214MB·발열 serious. 12MP RAW 한 장 754MB, 50장 739MB·128초.
- 영상 게인 시험(2026-12-01): 평평한 회색 시험 영상은 원본 비트레이트가 수 kbps라 "Same as source"가 그 값을 지켜 기기 하드웨어 인코더가 첫 프레임을 거칠게 만든다(원본 100 → 첫 프레임 118, 뒤 123). 게인은 고정. 시험은 `.high` 크기로 본다.
- 저장 용량(심한 노이즈 HEVC): 상한을 건 뒤 2.22배 → 1.00배(2026-11-28).

### 4.3 가끔 실패하는 시험

- **`ProToolsUITests.testEachLayerTakesItsOwnLookAndEffectsInTheLightPanel`**: 증상 — 첫 화면에서 2분 동안 썸네일이 하나도 안 그려지고 사진이 안 열림. 빈도 — 부하가 높을 때 15번 중 1번(2026-12-03, 기록 `/Volumes/BOKKIFilterWork/tmp/flaky-1203`), 부하가 낮을 때 25번 모두 통과. 2026-12-06 Duo 시뮬레이터(부하 100 안팎)에서 같은 증상을 `sample`로 보니 앱은 `CameraFaceRegionDetector.detect`의 Vision 모델 준비를 기다리며 CPU 0%였고, 부하가 내려가자 열렸다(앱이 막힌 것은 확인 안 됨). 다음 — 또 나오면 멈춘 순간 `sample <pid> 5`를 떠서 같은 스택인지 본다. 같으면 첫 썸네일이 얼굴 찾기 준비를 기다리지 않게(얼굴 없이 먼저 그리고 나중에 다시) 고칠지 본다.
- **`StoreKitTests`**: ① 30번 반복 중 1번 `startTrial()` 직후 access가 notStarted로 남음 — 구매 직후 `currentEntitlements`가 늦는 것으로 보고 2026-12-05 확인된 거래를 바로 세게 고쳤다(`Store.Entitlements.merging`, 80052c0, 대표 승인). 또 나오면 다른 원인. ② Ask to Buy가 바로 구매된 것 2번(시험 설정이 늦게 적용된 것으로 추정). ③ 2026-12-01 6묶음을 함께 돈 시뮬레이터 1회에서 `aRefundTakesAccessAway`·`restoreWithNothingToRestoreSaysSo` 실패(앞 시험의 구매가 남은 것으로 보임, 부하 높음), 단독 실행에서는 다시 안 나옴. `askToBuyIsPendingNotAFailure`는 2026-11-25 수정 뒤 통과가 이어졌다. 다음 — ③이 또 나오면 `makeStore`의 "구매가 비기를 기다림"을 환불·복원 시험에도 쓰는지 본다. 실기기는 2026-12-06 13/13 통과.
- **부하로 인한 실패 일반**: 맥 부하가 높으면 "Failed to terminate"·시뮬레이터 실행 실패·시험 실행기 실패가 난다. 코드 문제로 단정하지 말고 그 시험만 다시 돌린다(AGENTS.md).
- **실기기 UI 시험 시작 실패**: 아이폰 11 Pro에서 "Timed out while enabling automation mode"(2026-12-09). 다음 — 폰 화면을 켜 두고 잠금 해제, "이 컴퓨터 신뢰", 설정 > 개발자 > UI 자동화를 확인한 뒤 짧은 묶음 하나(`LayoutUITests`)로 다시.

## 5. BOKKI CAM에 넘길 것 (그 저장소에서, 그 규칙대로)

- [ ] **한국 감성 10종 룩**: BOKKI CAM inbox `20261208-2114-korean-cinematic-10-looks`(2026-12-09 pending, 엔진에 0건). 들어오면 2.3.
- [ ] **장면 태그 표 `sceneTags`**: BOKKI CAM inbox `20261208-2128-korean-looks-scene-tags-a-confirmed`(2026-12-09 pending, 엔진에 0건, 기존 53종 태그 포함). 들어오면 2.4.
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
- [ ] **한국 10종 서버 `pro` 반영**: 2.3 뒤 대표 요청 시 배포(배포 없이 앱만 나가면 포인트 열기 판정이 옛 것).
- [ ] **PostHog 사용량**(2.2 뒤): 무료 범위 안에서만 쓴다. `screen_view`가 월 20만 건을 넘으면 50%로 낮춘다([release.md](release.md) "분석").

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
