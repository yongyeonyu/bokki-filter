# BOKKI CAM에 요청: 스타일 세부 값 열기 (2026-11-20)

> BOKKI Filter → BOKKI CAM(`Packages/CameraLUTKit`). 엔진 변경은 BOKKI CAM 저장소에서 그 저장소의 규칙과 테스트로 한다. 이 문서는 요청서일 뿐이고, 엔진 코드 복사본이 아니다. 끝나면 이 문서를 지우고 todo.md 4의 해당 항목을 앱 작업으로 바꾼다.

## 왜

BOKKI Filter 색 편집기의 Finish에서 커스텀 룩의 마감을 직접 고칠 수 있다(`UserFinish`).
- 비네팅·블룸·할레이션·종이·로컬 톤은 `CameraLUTFinish`의 public 값이라 이미 조정된다.
- 스타일(Comic, Sketch, Watercolor, Oil 등)은 이름으로 고르기만 된다. `CameraLUTStylize`의 필드와 초기화가 `internal`이라 앱이 값을 바꿀 수 없다.

대표 요청: 알고리즘으로 만든 효과는 전부 세부까지 조정할 수 있어야 한다. 시작값은 고른 룩의 값(예: Brussels라면 `.comic`의 값 그대로)이어야 한다.

## 요청 (엔진, `CameraLUTStylize.swift`)

1. **필드 공개**: 아래 필드를 모두 `public var`로. 이름과 의미, 기본값은 그대로 둔다.
   - 매끄럽게: `radius`, `sharpness`, `strokes`
   - 칠: `lightnessSteps`, `chromaStep`, `huePoints`, `softness`, `chroma`, `lift`
   - 선: `ink`, `inkDarkness`, `inkWidth`, `inkLow`, `inkHigh`, `hatch`, `hatchPeriod`, `pooling`, `poolingWidth`, `rim`
   - 종이·질감: `paperWhite`, `impasto`, `granulation`, `bleed`, `halftone`, `halftonePeriod`, `print`
   - 지키기: `skinKeep`, `skyKeep`, `primaries`
   - 현상: `grain`, `colourNoise`, `sharpen`
2. **public init**: 지금 프리셋이 쓰는 멤버별 초기화를 기본값 그대로 `public init(...)`로 연다.
3. **범위를 엔진이 정해 공개**: 필드마다 안전한 `[최저, 최고]`.
   - 예: `public static let ranges: [String: ClosedRange<Double>]`(키는 필드 이름), 또는 필드별 상수.
   - 앱과 Filter Market 서버(`Shared/recipe-ranges.json`)가 이 값을 그대로 옮겨 쓴다.
   - 기준은 다음 셋이다:
     - 화면이 깨지지 않을 것;
     - 4K 영상 한 프레임과 48MP 사진에서 시간이 터지지 않을 것(특히 `radius`, `inkWidth`, `bleed`, `hatchPeriod`, `halftonePeriod`, `poolingWidth`);
     - 지금 프리셋 값이 모두 범위 안일 것.
4. **`apply` 안에서 범위로 자르기**: 파일·마켓에서 온 값은 믿을 수 없다. 범위 밖·NaN·무한대는 `apply` 전에 잘라 낸다(예: `public var sanitized: CameraLUTStylize`).
5. **`Codable`**: `CameraLUTStylize`(가능하면 `CameraLUTFinish`도)에 `Codable`을 붙인다. 없는 키는 기본값으로 읽어, 필드가 늘어도 예전 JSON이 읽히게 한다.
6. **사진 전용 여부를 값으로**: 지금은 `CameraLUTPresets.isPhotoOnly`가 룩 id(Naples)로 판단한다. 스타일 값 자체로 알 수 있게 `public var isPhotoOnly: Bool`을 둔다(예: `print > 0`). 앱은 영상에서 이것이 참인 스타일을 뺀다.
7. **프리셋 목록 공개(있으면 좋음)**: `private static let all`을 이름과 함께 public으로.
   - 예: `public static let named: [(id: String, preset: CameraLUTStylize)]`, id는 `comic`, `animation`, `sketch`, `watercolor`, `oil`, `game`, `colourSteps`, `pop`, `film`, `digicam`, `oldPrint`.
   - 지금 앱의 `UserFinish.Style`은 이 목록을 손으로 옮겨 두었다.

### 선택: 엔진이 커스텀 룩의 마감을 직접 그리기

지금 앱은 엔진이 그린 뒤 같은 `CameraLUTFinish.apply`를 한 번 더 부른다(`FilterEngine.graded`, `VideoFilter.grader`).
- `CameraLUTRecipe.setUserRecipe`처럼 `CameraLUTFinish.setUserFinish(_:forIdentifier:)`가 있으면 엔진의 표 조회가 사용자 값을 먼저 본다.
- 그러면 앱이 덧그리는 코드가 빠진다.
- 로컬 톤·고성능 분기(`CameraLUTHighPerformance`)도 번들 룩과 똑같이 따른다.

## 바뀌면 안 되는 것

- 프리셋 값과 BOKKI CAM의 화면·저장 결과(공개만 하고 동작은 그대로).
- 라이브 셰이더 경로(`gradesLive`, `liveGrain`, `liveColourNoise`)의 판단.

## 엔진 쪽 테스트 제안

- 모든 프리셋의 모든 필드가 `ranges` 안에 있다.
- `sanitized`가 범위 밖·NaN·무한대를 잘라 내고, 프리셋은 그대로 둔다.
- `Codable` 왕복이 같은 값이고, 빈 JSON `{}`가 기본값이 된다.
- 범위 최고값으로 1080p와 4K 한 프레임 `apply` 시간 상한(계측 테스트는 기존 방식대로 선택 실행).

## 엔진이 끝나면 앱에서 할 일 (BOKKI Filter)

- Finish 아래 "Style details" 접기: 고른 스타일의 값으로 시작하고, 위 묶음(매끄럽게·칠·선·종이·지키기·현상) 그대로 슬라이더(정수 단계는 반올림, `strokes`는 스위치).
- `UserFinish.style`(이름)을 스타일 값 전체로 바꾸고 예전 저장값(이름)을 읽어 옮긴다.
- `Shared/recipe-ranges.json`에 `stylize` 범위를 넣고, 서버 `cleanFinish`가 같은 범위로 자른다. 앱·서버 범위가 같은지 테스트한다(`UserFinishTests.theFinishRangesAreTheServers`).
