# BOKKI CAM에 요청: 빛 효과 4가지 추가 (2026-11-20)

> BOKKI Filter → BOKKI CAM(`Packages/CameraLUTKit`). 엔진 변경은 BOKKI CAM 저장소에서 그 저장소의 규칙과 테스트로 한다. 이 문서는 요청서일 뿐이고, 엔진 코드 복사본이 아니다. 끝나면 이 문서를 지우고 todo.md에 앱 작업으로 바꿔 적는다.

## 왜

BOKKI Filter의 Light 시트(스파클 버튼)에는 지금 엔진의 Trails(`CameraLightStreak`)와 Stars(`CameraStarlight`)만 있다.

대표 요청: 알고리즘으로 만든 빛 효과가 다른 필터 앱에 없는 우리 차별점이므로 크게 늘린다. 상용(Luminar Neo의 Sunrays·Glow, Dehancer의 Bloom·Halation, Huji·1998 Cam의 빛샘)과 오픈소스(Core Image 생성기, G'MIC의 light leaks·bokeh)를 조사한 뒤 다음 4가지를 먼저 고르셨다([idea.md](idea.md)).

1. **빛샘(Light leak)**: 필름이 새어 든 빛처럼 가장자리에서 번지는 따뜻한 색.
2. **햇살(Sun rays)**: 밝은 곳에서 퍼지는 빛 줄기.
3. **렌즈 플레어(Lens flare)**: 강한 빛에서 화면 가운데를 지나 늘어서는 고스트와 고리.
4. **보케(Bokeh)**: 밝은 점을 렌즈 모양의 큰 빛망울로 바꾸고, 원하면 고른 부분 밖(배경)을 렌즈처럼 흐린다.

이미지 소재(오버레이 PNG)를 쓰지 않고 전부 수식으로 그린다. 저작권 문제와 앱 용량 문제가 없고, 값으로 저장되어 Filter Market에 올릴 수 있기 때문이다. 다른 프로그램의 코드는 옮기지 않는다(아이디어만 참고, 특히 G'MIC은 라이선스 확인 전에는 코드를 보지 않는다).

## 공통 요청

지금 `CameraLightStreak`·`CameraStarlight`와 같은 모양으로 만든다.

- `public struct`, `Equatable`, `Sendable`, `Codable`. 없는 키는 기본값으로 읽어 필드가 늘어도 예전 JSON이 읽히게 한다.
- `public init(...)`, `public static let default`, `public var normalized`(범위 밖·NaN·무한대를 잘라 냄), `public var isEmpty`.
- `public func apply(to image: CIImage, canvas: CGRect) -> CIImage`. 크기는 사진 짧은 변의 비율로 받아 미리보기(약 1080)와 48MP 저장이 같아 보이게 한다.
- **범위를 엔진이 공개**: 필드마다 안전한 `[최저, 최고]`를 public으로(예: `public static let ranges: [String: ClosedRange<Double>]`). 앱과 Filter Market 서버(`Shared/recipe-ranges.json`의 `light`)가 그대로 옮겨 쓴다. 기준은 화면이 깨지지 않을 것, 48MP 사진 저장 시간이 터지지 않을 것, 기본값이 범위 안일 것.
- **같은 값이면 같은 그림**: 무작위가 들어가는 효과(빛샘의 모양, 보케 모양의 흔들림)는 `seed: Int`를 값으로 가진다. 같은 seed는 미리보기·저장·다른 기기·마켓에서 받은 뒤에도 같은 그림이어야 한다(시스템 난수 금지).
- **위치**: 위치를 받는 효과는 `center: CGPoint?`(0…1, 왼쪽 위 기준, 앱의 누끼·탭 좌표와 같음)와 nil일 때의 자동(가장 밝은 곳)을 둔다. 자동 위치 찾기는 공용 함수로 공개해 앱이 시트에서 점을 미리 보여 줄 수 있게 한다(예: `public static func brightestPoint(in image: CIImage, canvas: CGRect) -> CGPoint?`).
- **HDR**: 지금 Finish의 글로우처럼(HDRGLOW1117) 1 위의 값을 자르지 않고 더한다.
- **사진 먼저**: 1단계는 사진만. 영상은 Trails의 `trailPlan`처럼 Metal 경로가 따로 필요하므로 2단계로 미룬다. 각 효과에 `public var isPhotoOnly: Bool`(1단계는 true)을 둔다.
- **순서**: 룩(큐브·Finish) 뒤, 지금 Trails·Stars 앞뒤 어디에 둘지 엔진이 정해 문서화한다. 앱은 `LightEffects.apply`에서 그 순서대로 부른다(제안: 보케 → 햇살 → 플레어 → Trails → Stars → 빛샘. 빛샘은 필름 위에 얹히는 빛이라 마지막).

## 효과별 요청

### 1. 빛샘 `CameraLightLeak`

| 필드 | 뜻 | 제안 범위 | 기본 |
|---|---|---|---|
| `edge` | 빛이 들어오는 자리, 테두리를 한 바퀴 0…1(0 = 왼쪽 위에서 시계 방향) | 0…1 | 0.85 |
| `size` | 번지는 크기, 짧은 변 비율 | 0.1…1.2 | 0.6 |
| `hue` | 색. 0 = 주황(필름 빛샘), 양쪽으로 빨강·노랑·분홍까지 | -1…1 | 0 |
| `intensity` | 세기 | 0…1 | 0.6 |
| `seed` | 모양(여러 덩어리의 배치) | 정수 | 1 |

- 가장자리에서 안쪽으로 줄어드는 부드러운 색 덩어리 2~4개를 스크린(또는 HDR 더하기)으로 얹는다. 덩어리 위치와 크기는 `seed`로 정한다.
- 가장 밝은 부분은 거의 흰색으로 타고, 바깥으로 갈수록 색이 진해지는 필름 빛샘의 모양이 목표.

### 2. 햇살 `CameraSunRays`

| 필드 | 뜻 | 제안 범위 | 기본 |
|---|---|---|---|
| `center` | 빛이 나오는 자리(nil = 자동, 가장 밝은 곳) | 0…1 | nil |
| `length` | 줄기 길이, 짧은 변 비율 | 0…1.5 | 0.6 |
| `rays` | 줄기의 결(가늘게 끊긴 정도) | 0…1 | 0.5 |
| `warmth` | 색 온도(0 = 그 빛의 색 그대로, 1 = 노을빛) | 0…1 | 0.3 |
| `intensity` | 세기 | 0…1 | 0.6 |

- 밝은 부분만 뽑아(지금 Trails의 `threshold`·`surroundCut` 같은 처리) 중심에서 바깥으로 방사 흐림을 준다. 그래서 나뭇잎·창틀 사이로 빛이 새는 사진에서 줄기가 그 틈을 따라 생긴다.
- 밝은 곳이 없는 사진에서는 거의 아무것도 그리지 않는다(빈 하늘에 가짜 해를 그리지 않음).

### 3. 렌즈 플레어 `CameraLensFlare`

| 필드 | 뜻 | 제안 범위 | 기본 |
|---|---|---|---|
| `center` | 광원 자리(nil = 자동) | 0…1 | nil |
| `ghosts` | 고스트 개수 | 0…8(정수) | 4 |
| `spread` | 고스트가 늘어서는 길이(광원에서 화면 가운데를 지나 반대편까지 = 1) | 0…1.5 | 1 |
| `shape` | 고스트 모양: 0 = 원, 1 = 육각(조리개) | 0…1 | 0.5 |
| `halo` | 광원 둘레 고리(무지개빛 할로) | 0…1 | 0.4 |
| `tint` | 색: -1 = 차가운 파랑, 0 = 광원 색, 1 = 따뜻한 | -1…1 | 0 |
| `intensity` | 세기 | 0…1 | 0.5 |

- 고스트는 광원의 색과 밝기를 따라간다(광원이 약하면 고스트도 약함).
- 참고: Core Image `CIStarShineGenerator`, `CILenticularHaloGenerator`. 그대로 쓰든 직접 그리든 엔진이 정한다.

### 4. 보케 `CameraBokeh`

| 필드 | 뜻 | 제안 범위 | 기본 |
|---|---|---|---|
| `size` | 빛망울 크기, 짧은 변 비율 | 0…0.08 | 0.03 |
| `shape` | 모양: 원·육각·하트·별 | 열거(`circle`, `hexagon`, `heart`, `star`) | `circle` |
| `threshold` | 빛망울이 되는 밝기 | 0.5…1 | 0.8 |
| `intensity` | 빛망울 세기 | 0…1 | 0.6 |
| `backgroundBlur` | 배경을 렌즈처럼 흐리는 정도(마스크가 있을 때만) | 0…1 | 0 |

- 밝은 점만 뽑아 모양 커널로 퍼뜨린다. 흐림 안의 밝은 점도 같은 모양이 되어야 "렌즈 흐림"으로 보인다(평범한 가우시안 흐림과의 차이).
- **마스크 입력**: `public func apply(to image: CIImage, canvas: CGRect, keep mask: CIImage?) -> CIImage`. 마스크는 흰색 = 선명하게 둘 곳(앱의 누끼 Selected 부분), 검정 = 흐릴 곳. 경계는 마스크의 회색을 따라 부드럽게. 마스크가 없으면 `backgroundBlur`는 무시하고 빛망울만 그린다.
- 마스크 크기는 사진과 다를 수 있다(앱 마스크는 긴 변 768). 엔진이 늘려 맞춘다.
- 참고: Core Image `CIBokehBlur`, `CIDepthOfField`.

## 바뀌면 안 되는 것

- 지금 Trails·Stars의 값과 결과, BOKKI CAM의 화면과 저장 결과.
- 번들 룩(큐브·Finish)의 결과. 새 효과는 사용자가 켤 때만 그려진다.

## 엔진 쪽 테스트 제안

- 각 효과의 기본값이 `ranges` 안에 있고, `normalized`가 범위 밖·NaN·무한대를 자르며 기본값은 그대로 둔다.
- `Codable` 왕복이 같은 값이고, 빈 JSON `{}`가 기본값이 된다.
- `isEmpty`면 `apply`가 입력을 그대로 돌려준다.
- 같은 값·같은 seed로 두 번 그리면 같은 픽셀(재현성), seed가 다르면 다른 그림(빛샘).
- 크기 비율: 같은 사진을 1080과 4배 크기로 그려 줄여 비교하면 거의 같다.
- 자동 위치: 한 점만 밝은 합성 사진에서 `brightestPoint`가 그 점을 찾는다. 밝은 곳이 없는 사진에서 햇살·플레어가 거의 아무것도 그리지 않는다.
- 보케: 마스크 흰 부분의 픽셀은 바뀌지 않고(빛망울 제외), 검정 부분만 흐려진다.
- 범위 최고값으로 48MP 한 장 `apply` 시간 상한(계측 테스트는 기존 방식대로 선택 실행).

## 엔진이 끝나면 앱에서 할 일 (BOKKI Filter)

- `LightEffects`에 네 효과를 더하고(`leak`, `sunRays`, `flare`, `bokeh`), `key`·`sanitized`·`apply`·`Codable`(예전 저장값 그대로 읽기)을 늘린다.
- Light 시트에 섹션 4개(Trails·Stars와 같은 켜기 스위치 + 슬라이더). 위치를 받는 효과는 미리보기에서 점을 끌어 옮기거나 "Auto". 새 컨트롤이므로 대표 확인 후 AGENTS.md 승인 목록에 적는다.
- 보케의 배경 흐림은 누끼 마스크(`activeCutout`)를 엔진에 넘긴다. 누끼가 없으면 그 슬라이더는 꺼 두고 "Cut out a subject first" 안내.
- 프로젝트·즐겨찾기에 이미 `light`가 저장되므로 새 필드도 따라간다(`ProjectFile.light`).
- Filter Market: `Shared/recipe-ranges.json`의 `light`에 네 효과의 범위를 넣고, 서버 `cleanLight`가 같은 범위로 자른다. 앱·서버 범위가 같은지 테스트한다.
- 영상: 1단계는 사진만이므로 영상이 열려 있으면 이 섹션들을 숨긴다(지금 Light 시트와 같다).
- 단위 테스트(값 자르기, 저장 왕복, 키 변화)와 test.md 실기기 항목(48MP 저장 속도, 저장본이 미리보기와 같은지, 마켓 왕복).
