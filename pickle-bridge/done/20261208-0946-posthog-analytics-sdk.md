---
id: 20261208-0946-posthog-analytics-sdk
created_at: 2026-12-08T09:46+09:00
status: done
title: PostHog iOS SDK를 붙여 사용 이벤트·오류·성능을 익명으로 보내기 (필터·내보내기·마켓)
from: 비야
basis: 대표 직접 지시 (2026-12-08 오전) — 「우리 복희 엔코더를 비롯한 모든 개발 중인 앱에 포스트혹을 다 연결을 해서 사용자 패턴이나 로그나 오류나 이런 거 다 받았으면 좋겠는데」 / 같은 지시 「전부 브릿지에 추가해 줘」
finished_at: 2026-12-10
commit: 2d827e1
---

## 0. 한 줄 요약

BOKKI Filter에는 지금 **분석 SDK가 하나도 없습니다**(PostHog·Sentry 0건). 이번에 ① **PostHog iOS SDK를 SPM으로** 붙이고(XcodeGen `project.yml`에 원격 패키지 추가), ② 얇은 래퍼 `FilterAnalytics` 하나로 **앱 시작·화면 진입·핵심 기능 사용·오류·성능**을 익명으로 보냅니다. ③ **새 버튼·새 설정 스위치를 만들지 않습니다**(이 저장소 규칙: 승인된 컨트롤만). ④ 사진·영상·파일 이름·룩 이름·마켓 닉네임은 어디에도 싣지 않습니다.

## 1. 근거와 경계

- 근거는 **2026-12-08 대표 직접 지시**입니다. 이 저장소 `AGENTS.md`의 「컨트롤은 승인된 것만 둔다」는 **새 UI를 만들지 않는 방식**으로 지킵니다(수집은 토큰이 있으면 항상 켜짐, 고지는 문서·방침으로).
- 「엔진은 여기서 고치지 않는다」(`CameraLUTKit`·도시 목록·레시피 원본은 BOKKI CAM) — **엔진·패키지는 건드리지 않습니다**. 이벤트는 앱 target 코드에서만.
- 저장소가 **공개**입니다. 키·서버 주소·실제 좌표·계정을 문서·커밋에 쓰지 않습니다.

## 2. 지금 저장소에서 확인한 사실 (2026-12-08 09:45, `origin/main` `80052c0`)

| 곳 | 지금 있는 것 | 이번에 볼 점 |
|---|---|---|
| `project.yml` | XcodeGen. `.xcodeproj`는 **저장소에 없음**(`Scripts/dev.sh generate`로 생성). `deploymentTarget iOS: "26.0"`, 앱 `PRODUCT_BUNDLE_IDENTIFIER: com.bokki.filter`, `MARKETING_VERSION 1.0.3`/`CURRENT_PROJECT_VERSION 35` | **원격 패키지(`packages:` url/from)와 xcconfig 연결이 모두 여기서** 정해진다 |
| `project.yml` `packages:` | `CameraLUTKit`·`CameraQualityKit`·`BokkiEncoderKit` — 전부 `path:`(로컬 체크아웃) | PostHog만 `url:`로 추가. **로컬 패키지들을 url로 바꾸지 않는다** |
| `project.yml` `settings.configs.Release.BOKKI_MARKET_URL` | `""`(base) → Release에서만 실제 주소 | **같은 방식으로 키를 넣지 않는다** — 빈 값이 xcconfig 값을 덮는다(3.1절 함정) |
| `BOKKIFilter/Info.plist` | `BokkiMarketURL: $(BOKKI_MARKET_URL)` — 빌드 설정에서 `$(…)`로 받는 관례가 이미 있음 | 같은 관례로 `PostHogAPIKey: $(POSTHOG_API_KEY)`를 넣는다 |
| `BOKKIFilter/PrivacyInfo.xcprivacy` | 수집 5종(UserID·Photos·OtherUserContent·PurchaseHistory·DeviceID), 전부 **앱 기능**, `NSPrivacyTracking false` | **ProductInteraction(제품 상호작용)을 신고 추가** — 신원 비연결·추적 아님·목적 앱 기능 + 분석 |
| `docs/app-store-privacy-label.md` | 「진단·사용 데이터·광고 ID: **앱에 분석·충돌 보고·광고 SDK가 없다**」 | **이 줄이 이제 틀린다.** 8절대로 고친다 |
| `BOKKIFilter/` | `EditorModel+*.swift`(가져오기·자르기·합성·장식·영화), `BatchExport`·`BackgroundExport`, `Views/LookCarousel`·`MarketViews`·`PointsView`·`PaywallView`·`ExportOptionsView`·`CityPicker` | 5절 화면·기능 목록의 근거 |
| `AGENTS.md` | 빌드는 `/tmp/bokki-filter-build.lock`(`dev.sh`가 처리), 파일 추가 뒤 `Scripts/dev.sh generate`, 시뮬레이터 `BOKKI-Filter-Test`, 실기기 공용 아이폰 11 Pro | **새 Swift 파일을 더하면 generate를 반드시** |
| 저장소 규칙 | 커밋·푸시·배포는 요청 시. 문구는 `docs/` 한 곳에만 | 브리지 문서 규약은 `pickle-bridge/README.md` |

## 3. 붙이는 방법

### 3.1 SDK와 키

1. `project.yml`의 `packages:`에 추가:
   ```yaml
   PostHog:
     url: https://github.com/PostHog/posthog-ios.git
     from: 3.59.3
   ```
   앱 target `dependencies:`에 `- package: PostHog` / `product: PostHog`를 더합니다(**테스트 target에는 넣지 않음** — 시험 중 SDK가 뜨면 안 됨).
2. 새 파일 `Config/PostHog.xcconfig`(커밋, **값 비움**):
   ```
   // PostHog 프로젝트 키. 값은 로컬 파일에만 둔다(공개 저장소). 비어 있으면 SDK를 켜지 않는다.
   POSTHOG_HOST = us.i.posthog.com
   POSTHOG_API_KEY =
   #include? "PostHog.local.xcconfig"
   ```
   `Config/PostHog.local.xcconfig`는 `.gitignore`에 넣습니다(대표가 값을 넣음).
3. `project.yml` **프로젝트 수준** `configFiles:`(Debug·Release 둘 다 위 파일)로 base configuration을 잡습니다.
   > **함정**: 지금 `BOKKI_MARKET_URL`처럼 `settings.base`에 빈 값을 두는 방식으로 `POSTHOG_API_KEY`를 **project.yml에 쓰지 마십시오.** pbxproj에 박힌 빈 값이 xcconfig 값을 덮어 키가 죽습니다. project.yml에는 이 이름을 **아예 두지 않습니다**.
   > 생성 뒤 `Scripts/dev.sh generate`를 돌리고, 생성된 `project.pbxproj`에서 PostHog 패키지 참조와 앱 target의 `baseConfigurationReference`가 실제로 잡혔는지 확인하십시오. 안 잡히면 XcodeGen 문법이 다른 것이니 회신에 그 사실을 적고 다른 방법(패키지 추가는 `project.yml`, xcconfig는 target `settings.configFiles`)을 쓰십시오.
4. `BOKKIFilter/Info.plist`에 `PostHogAPIKey: $(POSTHOG_API_KEY)`·`PostHogHost: $(POSTHOG_HOST)`를 더합니다.
5. 읽는 쪽은 `Bundle.main.object(forInfoDictionaryKey:)`로 읽고 **빈 값·`$(`가 남은 값은 없는 것으로** 봅니다. 없으면 SDK를 켜지 않고 모든 이벤트 함수가 조용히 반환합니다.

### 3.2 래퍼

새 파일 `BOKKIFilter/Analytics/FilterAnalytics.swift`(앱 target):

```swift
/// 사용 흐름 이벤트(PHG1208A01). SDK는 앱 시작 때 한 번만. 자동 화면·생명주기·요소 수집은 끄고 화면 이름은
/// 이 파일의 닫힌 목록에서만. 사진·영상·파일 이름·룩 이름·닉네임은 속성에 넣지 않는다.
enum FilterAnalytics {
    enum Screen: String { case home, editor, export, market, points, paywall, album,
                               collage, cutout, decor, movie }
    static func start()
    static func screen(_ s: Screen, from: Screen?)
    static func feature(_ f: String, _ action: String, result: String, _ extra: [String: Any] = [:])
    static func error(_ error: Error, feature: String)
    static func perf(_ operation: String, ms: Int, _ extra: [String: Any] = [:])
}
```

SDK 설정(다른 BOKKI 앱과 같은 값):

```swift
config.captureScreenViews = false
config.captureApplicationLifecycleEvents = false
config.captureElementInteractions = false
config.sessionReplay = false          // 편집 화면에 사진·영상이 그대로 담긴다 — 금지
config.preloadFeatureFlags = false
config.personProfiles = .never
config.setBeforeSend { /* 7절 화이트리스트를 통과한 이벤트만 */ }
```

- `PostHogSDK.shared.setup(config)`는 **앱 `init`에서 1회**. XCTest에서는 켜지 않습니다.
- 시험은 recorder sink로(가짜 전송). SDK 없이 시험되게 하십시오.

## 4. 공통 스키마 (다른 BOKKI 앱과 같은 이름·같은 속성)

| 이벤트 | 언제 | 필수 속성 |
|---|---|---|
| `app_open` | 콜드 스타트로 처음 전면 | `launch_ms`, `is_first_open`, `build_channel`, `entry`(direct·filter_link·share_extension·album) |
| `screen_view` | 화면이 처음 보임 | `screen`, `from_screen`, `stay_ms` |
| `feature_used` | 기능이 끝남 | `feature`, `action`, `result`(ok·fail·cancel), `value_bucket` |
| `error` | 사용자에게 실패가 보임 | `error_domain`, `error_code`, `error_type`, `feature` |
| `perf` | 오래 걸리는 작업이 끝남 | `operation`, `duration_ms`, `size_bucket`, `result` |

모든 이벤트: `app: "bokki-filter"`, `schema: 1`, `app_version`, `build`, `build_channel`, `locale`, `$process_person_profile: false`. `distinct_id`는 **설치 단위 무작위 UUID**(UserDefaults `filter_analytics_install_id`, IDFV·IDFA·App Attest 키 금지 — 마켓 계정 ID와 **절대 섞지 않음**).

## 5. 이 앱에서 보낼 이벤트 (닫힌 목록)

### `screen_view.screen`
`home` · `editor` · `export` · `market` · `points` · `paywall` · `album` · `collage` · `cutout` · `decor` · `movie`

### `feature_used.feature` / `action`
| feature | action | 붙일 것 |
|---|---|---|
| `import` | `photo`·`video`·`album`·`batch` | `value_bucket`=항목 수, `result` |
| `look` | `select`·`strength_change`·`favorite`·`reset` | `look_kind`=city·base·skin·custom, `value_bucket`=강도 구간 |
| `edit` | `crop`·`light`·`color`·`cutout`·`collage`·`decor`·`picture`·`movie` | — |
| `dlog` | `convert` | `result` |
| `export` | `start`·`cancel`·`finish`·`batch`·`background` | `size_bucket`, `media`=photo·video, `duration_bucket` |
| `market` | `open`·`share_look`·`like`·`download`·`report`·`block`·`register` | `result` |
| `points` | `view`·`earn` | `value_bucket`=포인트 구간(숫자 그대로 금지) |
| `paywall` | `shown`·`purchase_start`·`purchase_finish`·`restore` | `result` |
| `chart` | `open`·`target_send` | — (BOKKI CAM에 차트를 보내는 길) |

- **룩·도시의 실제 이름을 넣지 않습니다.** `look_kind`(닫힌 목록)와 강도 구간만.
- `dlog`는 `docs/dlog-action6.md` 규칙을 따릅니다 — 문구·속성에 「정확한」·「공식」을 쓰지 않습니다.
- 가격은 숫자로 쓰지 않습니다(이 저장소 고정 규칙). `value_bucket`도 금액이 아니라 개수·구간입니다.

## 6. 오류·성능

- **오류**: 사용자에게 실패가 보이는 지점(내보내기 실패, 배경 저장 실패, 마켓 요청 실패, App Attest 실패, 가져오기 실패)에서 `error` 한 건 — `error_domain`·`error_code`·`error_type`·`feature`만. **`localizedDescription` 금지**(파일 이름이 섞임).
- PostHog Error Tracking은 이 앱에서 **쓰지 않습니다**(autoCapture 끔). 이유: 사진·영상 파이프라인 오류의 예외 객체에 파일 경로가 붙기 쉽습니다. `error` 이벤트 + 기존 화면 안내로 충분합니다. 이 판단을 회신에 한 줄 적으십시오.
- **성능**: `perf`로 ① 앱 시작 ② 내보내기 1건(사진/영상) ③ 배치 내보내기 1회 ④ 편집 화면 첫 프레임. 측정 지점이 없는 항목은 빼고 「안 쟀음」.

## 7. 개인정보 경계

**절대 넣지 않는 것**: 사진·영상 내용, 파일 이름·경로·URL, 룩 이름·레시피 값, 마켓 **닉네임·계정 ID·App Attest 키**, 위치, 사용자가 쓴 글(신고 사유·등록 요청 이름), 구매 영수증 번호·가격.
- 자유 입력이 닿는 곳은 마켓의 **신고 사유·등록 요청** 둘입니다. **길이 구간만** 넣고 본문은 넣지 않습니다.
- 세션 리플레이 금지(편집 화면이 곧 사진·영상), 자동 화면 이름 금지.
- `setBeforeSend`에서 **허용 키 화이트리스트**를 통과한 속성만 남깁니다(모르는 키는 버림).
- 마켓 계정 ID와 분석 `distinct_id`를 **절대 같은 값으로 쓰지 않습니다**(지금 서버 계정 체계와 섞이면 라벨이 「연결됨」으로 바뀝니다).

## 8. 문서·라벨·사이트 (같은 커밋)

1. **`BOKKIFilter/PrivacyInfo.xcprivacy`**: `ProductInteraction`을 수집 항목으로 **추가**(신원 비연결·추적 아님·목적 앱 기능 + 분석). 기존 5종은 그대로.
2. **`docs/app-store-privacy-label.md`**: 「진단·사용 데이터·광고 ID: 앱에 분석·충돌 보고·광고 SDK가 없다」를 「**분석: PostHog로 익명 사용 기록(제품 상호작용)을 보낸다 — 신원 비연결·추적 아님·목적: 분석**」으로 고치고, 라벨 표에 한 줄(진단 데이터 아님, 제품 상호작용)을 더합니다. **앱 개인정보 라벨은 대표가 ASC에서 직접 고칩니다** — 이 문서는 초안·근거입니다.
3. **`docs/architecture.md`**(또는 `README.md`)에 분석 경로 한 절: 어디서 시작하고, 무엇을 보내고, 무엇을 보내지 않는지. 문구는 한 곳에만.
4. **`docs/approvals.md`**: 「새 컨트롤 없음 — 분석은 설정 스위치 없이 항상 켜짐」을 한 줄로 남깁니다(규칙: 승인된 컨트롤만).
5. **`bokkiyaw-site`의 `/privacy/filter/`**: 지금 「분석 도구·추적 기능 없음 / no analytics or tracking」으로 적혀 있어 **틀리게 됩니다**. 다른 저장소이므로 이 세션에서 고치지 말고 회신에 「사이트 문구 갱신 필요」를 한 줄 적으십시오(비야가 별도 지시서로 올림).

## 9. 비용·샘플링

- 같은 PostHog 프로젝트(미국)를 BOKKI 앱들이 같이 씁니다. `app: "bokki-filter"`가 반드시 붙어야 합니다.
- 무료 범위(스타트업 크레딧 + 제품별 월 한도) **안에서만**. 유료 전환·한도 상향·결제 금지.
- 샘플링: 이벤트 100%, 세션 리플레이 0%. `screen_view`가 월 20만 건을 넘으면 그때만 50%로 낮추고 회신에 적습니다.

## 10. 하지 말 것

- 새 버튼·새 스위치·새 화면을 만들지 않습니다(규칙: 승인된 컨트롤만). 고지는 문서로.
- 엔진(`CameraLUTKit`·도시 목록·레시피·큐브)과 로컬 패키지들을 건드리지 않습니다.
- 키를 커밋되는 파일(project.yml·Info.plist·코드)에 넣지 않습니다. `project.yml`의 `settings.base`에 `POSTHOG_API_KEY`를 두지 않습니다(3.1절 함정).
- 세션 리플레이·자동 화면 수집을 켜지 않습니다.
- 마켓 서버(`server/`)·배포·TestFlight를 건드리지 않습니다(요청 시에만).
- 사진·영상·파일 이름·닉네임·계정 ID를 속성에 넣지 않습니다.

## 11. 확인 기준 (이것이 되면 끝)

1. `Scripts/dev.sh generate` 뒤 빌드가 통과하고, 생성된 프로젝트에 PostHog 패키지와 xcconfig가 잡혀 있다.
2. 키가 있는 빌드에서 앱을 켜면 `app_open` 1건이 도착한다.
3. 홈 → 사진 가져오기 → 룩 선택 → 내보내기 화면이 `screen_view`(`home`→`editor`→`export`)로 도착한다.
4. 사진 1장을 내보내면 `feature_used`(`export`/`finish`/`ok`)와 `perf`(`export`)가 도착하고, **파일 이름·사진 이름이 없다**.
5. 룩 강도를 바꾸면 `feature_used`(`look`/`strength_change`)가 도착하고 **룩 이름·도시 이름이 없다**(`look_kind`만).
6. 키가 없는 빌드에서 SDK가 켜지지 않고 앱이 정상 동작한다.
7. 전체 단위 테스트 통과(숫자로 보고), UI 테스트는 화면이 바뀌지 않았으므로 생략 가능 — 생략했으면 그렇게 적는다.
8. `PrivacyInfo.xcprivacy`·`docs/app-store-privacy-label.md`·`docs/approvals.md`가 8절대로 바뀌었다.
9. 커밋 전 diff에 `phc_`·서버 주소·좌표가 **0건**이다.

## 12. 참고

- `pickle-bridge/README.md`, `AGENTS.md`(고정 규칙·빌드 잠금·dev.sh)
- `project.yml`, `BOKKIFilter/Info.plist`, `BOKKIFilter/PrivacyInfo.xcprivacy`, `docs/app-store-privacy-label.md`
- 같은 조직의 선례: `taption-encoder`의 `ProductAnalytics.swift`, `BOKKI-CAM`의 `ProductDiagnostics.swift` (SDK 설정·리다크터·시험 sink)

## 클로드 코드 회신

- 처리: 완료(앱 코드). 키·App Store 라벨·웹 방침은 대표 확인 필요
- 시작·끝: 2026-12-09 ~ 2026-12-10 (KST)
- 커밋: `2d827e1` 작업, `6ff3a32` 문서 정리, 이 문서 이동 커밋
- 바꾼 파일: `project.yml`(posthog-ios 3.59.3 이상, 앱 대상만), `Config/PostHog.xcconfig`(키 비움), `.gitignore`, `BOKKIFilter/Analytics/FilterAnalytics.swift`·`FilterAnalytics+Editor.swift`, `BOKKIFilter/PrivacyInfo.xcprivacy`, `Info.plist`, 훅(앱 시작·화면·가져오기·저장·마켓·즐겨찾기·구매·기준 컷·강도·LOG), `docs/architecture.md` "분석", `docs/release.md`, `docs/app-store-privacy-label.md`, `docs/approvals.md`(새 컨트롤 없음)
- 검증: `FilterAnalyticsTests` 16 통과·0 실패, 전체 단위 1243개 중 1228 통과·0 실패·15 건너뜀(시뮬레이터). UI 시험은 화면 변경이 없어 돌리지 않았다. 실기기 미확인
- 이벤트: `app_open`·`screen_view`·`feature_used`·`error`·`perf`(BOKKI CAM과 같은 이름, `app: bokki-filter`). 허용 목록 밖 속성은 버리고, 문자열은 짧은 토큰만. 개인 프로필·GeoIP·자동 수집·세션 리플레이·오류 자동 수집 끔
- 요청과 다르게 한 것: 개인정보 항목을 셋으로 선언(Product Interaction·Performance Data·Other Diagnostic Data — `perf`·`error`가 Apple 정의상 성능·진단이라서). `look_kind`는 BOKKI CAM 값 + `community`
- 남은 것·확인 필요(대표): ① `Config/PostHog.local.xcconfig`에 키 ② 키 넣은 빌드를 올리기 전에 App Store 라벨 세 항목 게시 ③ 웹 방침 `/privacy/filter/`의 "분석 도구 없음" 수정·배포(사이트 저장소) ④ 키 넣은 디버그 빌드로 실기기에서 이벤트 도착·금지 필드 없음 확인(todo.md 3.2)
