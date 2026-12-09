---
id: 20261208-2122-frosted-glass-split-poster-effect
created_at: 2026-12-08T21:22+09:00
status: done
title: 프로스티드 글래스 분할 포스터 효과 — 적용 방안과 0단계 구현 지시서
from: 비야
basis: 대표 직접 지시 (2026-12-08 저녁) — Threads @cicichang.journal 글 https://www.threads.com/@cicichang.journal/post/DgqxAd4kiXP (위 원본 사진, 아래 반투명 프로스티드 글래스 피사체 + 블루 스파클 배경, 피사체 앞뒤로 겹치는 대형 이탤릭 세리프 타이포 에디토리얼 포스터)를 보내며 「이거 bokki filter 적용 방안 찾아서 브릿지 추가」
finished_at: 2026-12-10
commit: 2d827e1
---

## 0. 한 줄 요약

이 효과는 **겹 다섯 장**이다 — ① 위쪽은 사진 그대로 ② 아래쪽은 콘플라워 블루 그라데이션 + 헤이즈 + 스파클 ③ 대형 이탤릭 세리프 타이포가 피사체 **뒤로 지나가고** 피사체 위로 28%만 비침 ④ 피사체는 반투명 밀키 유리(테두리 빛 + 분홍/파랑 틴트 + 디테일 투과) ⑤ 위아래 경계는 3% 높이의 부드러운 그라데이션. **생성형 API·새 모델은 쓰지 않는다.** 마스크는 이미 앱에 있는 Vision(`VisionCutout`)과 MobileSAM이고, 그리기는 Core Image 기본 필터와 Core Text뿐이다(새 Metal 셰이더 없음). 화면에 새로 보이는 것은 **Decorate > Frame 탭의 타일 하나와 단어 입력칸 하나**이고, 그 둘은 대표 승인 사항이다. 그래서 이 문서에서 실제로 하는 일은 **0단계 — 값 타입·그리기 함수·단위 테스트까지 만들고 화면에는 붙이지 않는다**(새 컨트롤 0). 타일·입력칸은 대표 결정을 받은 뒤 새 지시서로 올린다.

## 1. 확인한 사실 (2026-12-08)

| 항목 | 확인한 것 | 출처 |
| --- | --- | --- |
| 레퍼런스 글 | `@cicichang.journal` / `DgqxAd4kiXP`. 본문 「怎麼感覺貓咪靈魂出竅了 😂 … P.S Prompt留言區」 | 글 본문 (2026-12-08 확인) |
| 그 글의 성격 | 글쓴이가 **프롬프트로 만든 생성형 이미지**라고 직접 적었다(댓글에 프롬프트 공개). 우리가 만드는 것은 **같은 화면 구성**을 사용자의 진짜 사진에 얹는 도구이지, 그 프롬프트·이미지를 옮기는 것이 아니다 | 같은 글 |
| 저장소 상태 | `main` `468c262`(2026-12-08 21:19 KST), 앱 1.0.3(35), 브리지 inbox에 4건 대기 | `gh api` |

**지금 앱에 이미 있는 부품**

| 부품 | 파일 | 이 효과에서 쓰는 곳 |
| --- | --- | --- |
| 피사체 마스크(프롬프트 없음) | `Cutout.swift` `VisionCutout.subject` (사진마다 1회, 실패 시 `SplitLook.autoMask`) | 프로스트 피사체, 타이포 깊이 |
| 탭·올가미 마스크 | `MobileSAM.swift`, `MaskCanvas` | 누끼를 이미 떠 둔 사진은 그것을 그대로 |
| 마스크 합성(페더) | `SplitLook.blend(front:back:mask:extent:)`, `Cutout.keep(extent:)` | 반투명 합성의 기본형 |
| 배경 타입·테두리 | `CutoutStyle`(`Backdrop`, `CutoutOutline` glow) | 1단계에서 「프로스트 배경」이 덮는 자리 |
| 비율 칩 | `PictureGeometry.choosing(_:)` — Original·Free·1:1·4:5·3:4·9:16·16:9 | **포스터 비율(3:4)은 새 컨트롤 없이 이미 된다** |
| 글자·프레임 그리기 | `DecorRenderer`(Core Graphics·Core Text만), `Decoration`, `FrameStyle` | 타이포·프레임 자리, 저장 경로 |
| 입자 | `CameraGlitter`(Light 탭 Glitter) | 참고만(사진 전체에 뿌리는 것이라 포스터 입자와 다르다) |

**지금 없는 것**: 상/하 분할 합성, 프로스트(유리) 처리, 그라데이션 배경, 글자의 깊이(피사체 뒤). 이 넷이 이 문서의 대상이다.

## 2. 효과를 다섯 겹으로 나눈다

아래에서 위로(그리는 순서):

| # | 겹 | 무엇 | 크기·위치 |
| --- | --- | --- | --- |
| L1 | 블루 배경 | 콘플라워 블루 세로 그라데이션 + 흰 헤이즈 + 스파클 입자 | 아래 패널 전체 |
| L2 | 타이포(뒤) | 대형 이탤릭 세리프 한 단어, **피사체 마스크를 뺀 부분만** | 아래 패널, 가로 0.88, 세로 가운데 |
| L3 | 프로스트 피사체 | 사진을 마스크로 잘라 밀키 유리로 처리, 테두리에 빛 | 아래 패널, 원래 자리 그대로 |
| L4 | 타이포(앞) | 같은 단어를 피사체 위에 28%만(유리 속으로 비치는 느낌) | L2와 같은 자리 |
| L5 | 원본/포스터 분할 | 위쪽은 사진, 아래쪽은 L1~L4를 합친 패널, 경계는 부드럽게 | 캔버스 높이 50% |

피사체를 아래 패널로 따로 그리는 게 아니라, **같은 자리에 같은 크기로** 놓고 위아래만 다르게 보여 준다(그래서 인물이 잘리지 않고 이어진다). 레퍼런스도 그렇게 보인다.

## 3. 지금 파이프라인 어디에 들어가나

지금 순서(`FilterEngine.graded` → `exportWithFacts`, 2026-12-08 코드 기준):

```
톤 조정 → 룩(두 표면 나누기) → 누끼 blend → 누끼 배경 → 빛 효과 → 누끼 마감(투명·테두리)
  → PictureEdit.finish (자르기 → 선명·비네트·그레인)
  → DecorRenderer.applied (프레임·글자·낙서)
  → 크기 조절 → 워터마크
```

포스터는 **자르기 뒤, 선명·그레인 앞**에 들어간다. 이유는 분할 위치가 **저장되는 캔버스 기준**이어야 하기 때문이다(자르기를 나중에 하면 50% 선이 사용자가 상자를 움직일 때 같이 흔들린다).

그 자리를 만들려면 `exportWithFacts`의 한 줄을 셋으로 나눠 부른다. `PictureEdit.finish`는 그대로 두어 다른 호출자(영상 등)는 영향이 없다.

```swift
// 지금 (FilterEngine.exportWithFacts)
whole = light.activePicture.map { $0.finish(whole) } ?? whole

// 바꿀 모양 — 포스터가 없으면 지금과 같은 순서·같은 결과
if let picture = light.activePicture {
    let framed = picture.geometry.isIdentity ? whole : picture.geometry.apply(to: whole)
    let postered = decor?.poster.map { FrostedPoster.apply($0, to: framed, mask: posterMask(for: photo, framed: framed, cutout: cutout)) } ?? framed
    whole = picture.adjust.finish(postered, time: 0)
}
```

- 미리보기 경로(`FilterEngine.preview` 계열)도 같은 세 줄을 쓴다. 미리보기와 저장이 같은 함수를 지나야 그림이 같다.
- 마스크: 누끼가 있으면 `cutout.mask`(사용자가 올가미로 고친 것), 없으면 `VisionCutout.subject` → `SplitLook.autoMask`(이미 있는 사다리, `SplitLook.mask(for:context:)`와 같은 규칙·`workSide` 960). 자르기가 있으므로 마스크도 **같은 `picture.geometry.apply(to:)`를 통과**시킨다(`CIImage(cgImage: mask)`에 그대로 걸면 된다).
- 마스크는 `ImageCache`에 (photo, geometry key, 마스크 revision)으로 둔다. 사진마다 한 번.

## 4. 값 (Codable — 새 화면 없음, 화면은 1단계)

```swift
/// 위는 사진, 아래는 프로스티드 글래스 포스터 (2026-12-08, 대표 지시).
struct FrostedPoster: Codable, Equatable, Sendable {
    var split = 0.5          // 경계의 높이 몫 (0 위, 1 아래)
    var feather = 0.03       // 경계 그라데이션 폭, 캔버스 높이의 몫
    var glass = 0.55         // 유리 정도: 흐림·탈색·흰 베일을 한 손잡이로
    var glow = 0.75          // 테두리 빛
    var sparkle = 0.6        // 입자 세기
    var word = "BLOOM"       // 한 단어(비우면 타이포 없음)
    var face = PosterFace.serifItalic
    var depth = PosterDepth.behind   // behind / crossing / above

    var key: String { "fp\(split),\(feather),\(glass),\(glow),\(sparkle),\(word),\(face.rawValue),\(depth.rawValue)" }
    var sanitized: FrostedPoster { /* 범위 자르기, 글자 수 24자 자르기 */ }
}
enum PosterFace: String, Codable, Sendable { case serifItalic, sans, serif }
enum PosterDepth: String, Codable, Sendable { case behind, crossing, above }
```

| 값 | 시작값 | 범위 | 뜻 |
| --- | --- | --- | --- |
| `split` | 0.50 | 0.30~0.70 | 레퍼런스는 가운데. 1단계에서는 **고정**(슬라이더 없음) |
| `feather` | 0.030 | 0.015~0.06 | 경계가 보이지 않는 최소. 12MP 세로(높이 4000)에서 약 120px 폭 |
| `glass` | 0.55 | 0~1 | 흐림 σ·탈색·흰 베일을 함께 조절 |
| `glow` | 0.75 | 0~1 | 테두리 빛 세기 |
| `sparkle` | 0.60 | 0~1 | 입자 개수·밝기 |
| `word` | `BLOOM` | 0~24자 | 데모·스토어 그림에 바로 보이도록 기본값을 둔다. 사람은 무엇이든 쓴다 |
| `depth` | `.behind` | 3 | `.behind` 뒤로 / `.crossing` 상단은 앞·하단은 뒤 / `.above` 위 |

**저장 자리**: `Decoration.poster: FrostedPoster?` (옵션이라 옛 프로젝트는 그대로 열린다 — 합성 Codable이 `decodeIfPresent`로 읽는다). `ProjectFile.decor`에 그대로 실리고, `Decoration.isEmpty`·`sanitized`에 `poster`를 넣는다. 미리보기 키(`light.key`가 들어가는 자리)에 `poster.key`를 넣어, 단어만 바꿔도 다시 그린다.

**PRO**: 새 판정을 만들지 않는다. `ProTool.decorate`(Decorate) 안에 들어가므로 지금 규칙대로 PRO이고, 무료 사용자는 흐림 + 한 줄 안내(`part of PRO`)를 그대로 쓴다.

## 5. 그리기 — Core Image 기본 필터만 (새 셰이더 없음)

`CIContext`는 엔진이 이미 쓰는 것을 넘겨받는다. 모든 수치는 **짧은 변·높이·너비의 몫**이라 미리보기와 저장이 같은 비율이다(앱의 기존 관례).

### 5.1 L1 배경

| 단계 | 필터 | 파라미터(시작값) |
| --- | --- | --- |
| 세로 그라데이션 | `CILinearGradient` | `point0` (0,0) → `point1` (0,H); 색 0 = (0.87, 0.91, 0.98), 색 1 = (0.66, 0.74, 0.93) · `cropped(to: canvas)` |
| 헤이즈 | `CIRadialGradient` | 중심 (0.55W, 0.30H), r0 0, r1 0.70×short, 흰색 α0.30 → α0 |
| 헤이즈 합성 | `CIScreenBlendMode` | 배경 위에 |
| 스파클 | Core Graphics로 그린 투명 `CGImage` | 아래 문단 |
| 스파클 합성 | `CISourceOverCompositing` | |

- **스파클**: 4갈래 작은 별 + 점. 개수 `clamp(면적/9000, 40, 500)`×`sparkle`, 크기 0.002~0.012×short, 밝기 0.25~0.95, 색 흰색~연한 하늘. 자리는 **정규 좌표**로 뽑고, 시드는 `poster.key` 하나(`SplitMix64` 같은 작은 결정적 난수). 사진 픽셀에서 시드를 만들면 미리보기와 저장이 달라지므로 **픽셀을 시드로 쓰지 않는다**. 결과 `CGImage`는 `(key, 픽셀크기)`로 캐시.

### 5.2 L3 프로스트 피사체

`G` = 자른 캔버스의 (룩·빛·누끼가 이미 걸린) 사진, `M` = 마스크(0…255), `short` = 캔버스 짧은 변.

| 단계 | 필터 | 파라미터(시작값) |
| --- | --- | --- |
| ⓪ 마스크 | `CIImage(cgImage: mask)` (색 변환 없이) → 캔버스로 확대 → `applyingGaussianBlur(σ = 0.0025×short)` | `Cutout`/`SplitLook`의 페더와 같은 값 |
| ① 흐림 | `CIGaussianBlur` | σ = 0.006×short×glass (12MP에서 ≈24px, 1800px에서 ≈11px) → `cropped` |
| ② 탈색 | `CIColorControls` | saturation 1 → 0.45×glass, brightness +0.05×glass, contrast 0.92 |
| ③ 흰 베일 | `CIBlendWithAlphaMask`(background = ②, image = `CIImage(color: 0.94,0.95,0.98)`, mask = 상수 α 0.42×glass) | 밀키한 속 |
| ④ 디테일 투과 | `CIDifferenceBlendMode`(G, ①) → `CIColorMatrix`(RGB ×0.30) → `CIAdditionCompositing` | 눈·입·윤곽이 유리 너머로 남는다 |
| ⑤ 분홍/파랑 틴트 | G의 luma(`CIColorMatrix` 0.2126/0.7152/0.0722) → `CIToneCurve`로 밝은 쪽/어두운 쪽 마스크 → 분홍 (0.99,0.84,0.90) α0.18 / 파랑 (0.74,0.82,0.96) α0.22 | 레퍼런스의 따뜻한 살구빛 + 찬 그림자 |
| ⑥ 마스크로 자르기 | `CIBlendWithAlphaMask`(background = L1, image = ⑤, mask = ⓪) | 아래 패널에만 |

### 5.3 테두리 빛 (Rim / Sobel)

| 단계 | 필터 |
| --- | --- |
| 기울기 | `CIConvolution3X3` Sobel X, Sobel Y를 각각 → `CIAdditionCompositing` |
| 번짐 | `CIGaussianBlur` σ = 0.008×short |
| 세기 | `CIColorMatrix` (세 채널 = 세기×glow) — 흰색 |
| 안/밖 | 마스크를 곱해 **안쪽 α0.85**, 바깥은 마스크를 반전해 α0.35(유리 테두리에서 배경으로 새는 빛) |
| 합성 | `CIScreenBlendMode` 로 L3 위에 |

`CutoutStyle.finishing`의 Glow 테두리와 **다른 것**이다(그것은 피사체 둘레에 그리는 선, 이것은 유리 표면의 빛). 포스터가 켜져 있으면 누끼의 Outline은 그대로 두되, 하단 패널의 `Backdrop`(투명·색·사진)은 포스터 배경이 덮는다 — 어색하면 1단계에서 「포스터가 켜지면 Backdrop 줄을 흐리게」를 대표 결정으로 올린다(이 문서에서는 정하지 않는다).

### 5.4 L2·L4 타이포와 깊이

- Core Text로 투명 캔버스에 한 단어를 그린다(`DecorRenderer.font/.textSize/.drawText`와 같은 방식). 이탤릭 세리프는 `CTFontCreateWithFontDescriptor`에 `.traitItalic`(Georgia Bold Italic 계열). 대문자만, 자간 −0.03em, 색 (0.99,0.97,0.95) α0.93.
- 크기: 대문자 높이 = 캔버스 **너비**의 0.26(3:4 세로에서 단어가 폭을 거의 채운다). 패널 안쪽 여백 0.04. 두 줄까지.
- 깊이 세 가지:
  - `.behind`: `T × (1 − M)` — 피사체 뒤로 완전히 사라진다(레퍼런스 기본).
  - `.crossing`: 단어의 위쪽 40%는 `T × 1`(피사체 앞), 아래쪽 60%는 `T × (1 − M)` — 글자가 피사체를 **가로지르며** 앞뒤가 바뀐다.
  - `.above`: 예전 방식 그대로 위에(비교용).
- `T_front = T × M × 0.28`은 `.behind`·`.crossing` 모두에 더한다(유리 속으로 비치는 잔상). 이 0.28이 레퍼런스의 「앞뒤로 겹치는」 느낌의 핵심이다.
- 글자 층은 CG(위가 아래로)로 그리므로 CI로 올릴 때 y를 뒤집는다(`DecorRenderer.applied`와 같은 변환).

### 5.5 L5 분할

| 단계 | 필터 |
| --- | --- |
| 경계 마스크 | Core Graphics로 1×H 세로 그라데이션을 그리고, 값을 **smoothstep**으로 미리 휘어 굽는다(선형은 양 끝에서 띠가 보인다). 위 0, 아래 1 |
| 합성 | `CIBlendWithMask`(image = 포스터 패널, background = G, mask = 경계) → `cropped(to: canvas)` |

경계 마스크는 (높이, `split`, `feather`)로 캐시한다. 폭 1px를 늘려 쓰면 된다.

### 5.6 뼈대

```swift
enum FrostedPoster {
    static func apply(_ poster: FrostedPoster, to image: CIImage, mask: CGImage?, context: CIContext) -> CIImage {
        let clean = poster.sanitized
        let canvas = image.extent
        guard !canvas.isInfinite, canvas.width > 1, canvas.height > 1 else { return image }
        let backdrop = background(clean, canvas: canvas)          // 5.1
        let subject = frosted(image, mask: mask, poster: clean, canvas: canvas) // 5.2 + 5.3
        let type = typography(clean, canvas: canvas)              // 5.4 (CGImage, 캐시)
        var panel = backdrop
        if let type, clean.depth == .crossing { panel = frontHalf(type, over: panel, canvas: canvas) }
        panel = subject.composited(over: panel)
        if let type { panel = withType(type, mask: mask, poster: clean, over: panel, canvas: canvas) }
        return split(image, panel: panel, poster: clean, canvas: canvas) // 5.5
    }
}
```

## 6. 미리보기 = 저장

- 모든 값이 **몫**이고, 스파클 시드가 `poster.key`뿐이라 크기만 다르고 자리가 같다. 글자 크기도 너비의 몫.
- 마스크는 사진마다 한 번(`ImageCache`), 스파클·글자 `CGImage`는 `(key, 픽셀크기)`로 캐시.
- 슬라이더를 끄는 동안(`EditorModel.dragging`, 긴 변 1024)에도 같은 함수가 돈다. 유리 흐림 σ가 몫이라 작은 그림에서도 같은 느낌.
- 영상에는 없다(v1). 프레임마다 마스크가 필요해 별도 판단이다 — `docs/idea.md`에만 적는다.

## 7. 화면·컨트롤: 기존 안에서 되는 것 / 승인이 필요한 것

| 요구 | 지금 승인된 것만으로 | 판정 |
| --- | --- | --- |
| 3:4 포스터 비율 | Crop 탭 비율 칩(3:4·4:5·1:1·9:16·Original) 그대로 | **된다** — 새 컨트롤 0 |
| 피사체 분리 | Cutout(Subject·올가미) 또는 자동(Vision) | **된다** — 새 컨트롤 0 |
| 대형 단어 | Decorate > Text(Georgia·Serif, 입력칸) | 절반 — **피사체 뒤로 못 간다**(한 층뿐) |
| 스파클 | Light > Glitter | 절반 — 사진 전체에 뿌리는 것이라 패널 입자와 다르다 |
| 블루 그라데이션 배경 | Cutout > Background = **한 색**뿐 | **안 된다** |
| 프로스트 유리 몸체 | Outline Glow로 흉내만 | **안 된다** |
| 상/하 분할 합성 | 비교선(`SplitCompare`)은 비교용 | **안 된다** |
| 포스터를 켜는 자리 | 없음 | **안 된다 — 승인 필요** |

**승인이 필요한 것(최소)**

1. Decorate > Frame 탭에 타일 하나: **"Frosted"** (`bokki.filter.decor.frame.frosted`) — Frame 탭의 None·White·Polaroid·Film·Shot info 옆. 프레임과 같은 자리라 사진 좌표계·저장 경로가 이미 다 있다.
2. 그 타일을 고르면 타일 줄 아래에 **단어 입력칸 하나**(Text 탭의 입력칸과 같은 모양). 글꼴은 이탤릭 세리프 고정 — **칩 없음**.
3. 슬라이더는 **v1에 넣지 않는다**(분할 위치·유리 정도 모두 고정값). 나중에 원하시면 "Split"·"Glass" 두 개를 더한다.

새 컨트롤 수 = **2**(타일 1 + 입력칸 1). 그 밖의 모든 값은 코드 안의 시작값이다.

## 8. 대표 결정 (객관식, 추천 먼저)

- **A. 들어가는 자리** — ① (추천) Decorate > Frame 탭 "Frosted" 타일 + 단어 칸 ② Cutout > Background 타일로 넣기(누끼를 떠야만 열림) ③ 둘 다 ④ 보류
- **B. 손잡이** — ① (추천) v1 고정 프리셋(슬라이더 0) ② "Split" 슬라이더 1개 추가 ③ "Split"+"Glass" 두 개 추가
- **C. 무료/PRO** — ① (추천) PRO(Decorate 안이므로 새 판정 없음, 무료는 흐림 + 한 줄 안내) ② 무료로 열기
- **D. 기본 단어** — ① (추천) `BLOOM`(켜자마자 효과가 보인다) ② 빈 값(직접 입력) ③ 다른 단어

## 9. 할 일 — 이 문서에서 하는 것(0단계, 승인 전)

1. `docs/idea.md`에 한 줄: 「프로스티드 글래스 분할 포스터(2026-12-08 대표 지시) — 0단계 그리기 엔진, 화면은 대표 결정 대기」.
2. `docs/design-frosted-poster.md`를 만들어 2~6절을 설계 정본으로 옮긴다(이 브리지 문서는 처리 뒤 `done/`으로 가므로 살아 있는 문서는 `docs/`에 둔다).
3. `BOKKIFilter/FrostedPoster.swift` — 4절 값 타입 + 5절 그리기. **화면·`Decoration`에 연결하지 않는다**(`Decoration.poster`도 아직 넣지 않는다 — 1단계).
4. `BOKKIFilterTests/FrostedPosterTests.swift` — 10절의 시험. 순수 계산은 함수로 빼서 직접 시험한다(앱의 기존 관례): 경계 마스크 값, 스파클 결정성, 글자 크기, 값 자르기(sanitized), 그리고 「위쪽 1px 줄은 원본과 같고 아래쪽 1px 줄은 포스터와 같다」·「`split` 0과 1의 극단」.
5. `Scripts/dev.sh generate` → `Scripts/dev.sh unit -only-testing:BOKKIFilterTests/FrostedPosterTests`.
6. `docs/todo.md`에 「프로스티드 포스터 — 1단계(타일·단어 칸) 대표 결정 대기」 한 줄.
7. 끝나면 회신에 **숫자**를 적는다: 시험 통과/실패, 미리보기 1800px에서 포스터 단계가 더한 시간, 12MP 저장에서 더한 시간(둘 다 재서 적는다. 못 쟀으면 못 쟀다고 쓴다).

**1단계(대표 결정 뒤 새 지시서)**: Frame 탭 타일·단어 칸, `Decoration.poster` 연결, `ProjectFile` 저장, 미리보기 키, 무료/PRO 표시, `approvals.md` 한 줄, 실기기 확인, 스토어 그림.

## 10. 확인 기준 (숫자로 보고)

- `FrostedPosterTests` 통과 N·실패 0. 돌리지 않은 것은 돌리지 않았다고 쓴다.
- 미리보기(긴 변 1800)에서 포스터가 더한 시간: 목표 **+40ms 이내**(아이폰 18 Pro 시뮬레이터 측정값 기록, A13은 실기기에서).
- 12MP 저장 시간 증가: 목표 **+15% 이내**.
- 미리보기와 저장을 같은 비율로 줄여 비교했을 때 평균 픽셀 차이 **≤ 2/255**(경계·입자 자리 포함).
- 메모리 증가 **≤ 60MB**(12MP 한 장, 마스크·캐시 포함).
- 같은 사진·같은 값으로 두 번 그리면 **바이트가 같다**(스파클 결정성).
- 위쪽 절반은 원본과 **바이트가 같다**(분할 위쪽에 손대지 않았는지).
- 마스크가 없을 때(피사체 못 찾음)도 **빈 그림 없이** 아래 패널 전체가 프로스트로 나온다.

## 11. 하지 말 것

- **생성형 AI API·새 모델 다운로드를 쓰지 않는다**(0원 원칙). Vision·이미 번들된 MobileSAM 밖의 모델을 넣지 않는다.
- 레퍼런스 글쓴이의 **프롬프트·이미지를 옮기지 않는다**. 앱·스토어 문구에 그 사람의 이름·계정을 쓰지 않는다.
- **새 컨트롤(타일·입력칸·슬라이더)을 승인 없이 만들지 않는다**. 0단계는 화면에 아무것도 더하지 않는다.
- 엔진(`CameraLUTKit`·큐브·룩 목록)은 이 저장소에서 고치지 않는다. 이 효과를 **룩(LUT)로 만들지 않는다** — 룩은 색 표이고 이것은 구성이다.
- `DecorRenderer`에 Core Image·Vision을 끌어들이지 않는다(그 파일은 Core Graphics·Core Text만 쓰는 규칙이다). 포스터는 별도 파일에서 엔진이 부른다.
- `PictureEdit.finish`의 동작을 바꾸지 않는다(부르는 자리만 나눈다). 영상 경로에 포스터를 넣지 않는다.
- 재지 않은 성능 숫자를 문서·회신·스토어 문구에 쓰지 않는다.
- 서버 배포·TestFlight·파일 삭제는 지시가 있어도 대표 확인 뒤에 한다.

## 12. 참고

- `AGENTS.md`(고정 규칙·문서 자리), `docs/approvals.md`(승인된 컨트롤), `docs/architecture.md`(`SplitLook`·`자르기·조정`·`꾸미기·콜라주` 절), `pickle-bridge/README.md`
- 코드: `BOKKIFilter/Cutout.swift`(`VisionCutout`·`MaskEdges`·`Cutout.keep`), `SplitLook.swift`(`mask(for:context:subject:)`·`blend`), `CutoutStyle.swift`(`Backdrop`·`CutoutOutline`), `FilterEngine.swift`(`graded`, `exportWithFacts`), `PictureEdit.swift`(`PictureEdit.finish`·`PictureGeometry`), `Decoration.swift`(`Decoration`·`FrameStyle`·`DecorFont`), `DecorRenderer.swift`(`applied`·`font`·`drawText`), `EditorModel+Decor.swift`, `EditorModel+Preview.swift`
- 레퍼런스: <https://www.threads.com/@cicichang.journal/post/DgqxAd4kiXP> (2026-12-08 확인 — 글쓴이가 프롬프트 생성 이미지라고 밝힌 글)
- 형제 지시서: 같은 날 inbox의 `20261208-2118-ben3-background-removal-apply`(피사체 마스크 품질). BEN3가 들어오면 프로스트 테두리가 더 정확해지지만, 이 효과는 **지금 마스크로도 된다**(경계가 흐린 것이 유리에 유리하다).

## 처리

- 이 문서는 **0단계 구현 지시서**다. 9절 1~7만 실행하고, 1단계(타일·단어 칸)는 대표 결정 뒤 **새 지시서**로 올린다. 문서를 `blocked`로 세우지 말고 0단계를 마친 뒤 회신에 「1단계 대기」를 적는다.
- 완료하면 `finished_at`·`commit`을 채우고 `done/`으로 옮긴다.
- 수치·레퍼런스는 2026-12-08 확인 기준이다.

## 클로드 코드 회신

- 처리: 완료(0단계). 8절 대표 결정은 2026-12-10에 받았다: Decorate > Frame "Frosted" 타일 + 단어 칸, 고정 프리셋(슬라이더 0), PRO, 기본 단어 BLOOM. 1단계는 todo.md 2.1에서 한다
- 시작·끝: 2026-12-09 ~ 2026-12-10 (KST)
- 커밋: `2d827e1` 작업, 이 문서 이동 커밋
- 바꾼 파일: `BOKKIFilter/FrostedPoster.swift`(새 파일), `BOKKIFilterTests/FrostedPosterTests.swift`(새 파일), `docs/architecture.md`(0단계 문단), `docs/approvals.md`(2026-12-10 승인 한 줄). 화면·`Decoration`·`FilterEngine`에는 연결하지 않았다(새 컨트롤 0)
- 검증: `FrostedPosterTests` 22 통과·0 실패·0 건너뜀(시뮬레이터). 전체 단위 1243개 중 1228 통과·0 실패·15 건너뜀. 미리보기 1350×1800 +28.0ms, 3000×4000 합성 +161.5ms(실제 저장 경로 기준 +15%는 1단계에서 잰다), 미리보기·저장 차이 평균 0.32/255. 실기기 미확인
- 지시서와 다르게 한 것: 테두리 빛은 Sobel 대신 |M(x+d)−M(x−d)|(양수, 해상도 무관), 스파클 개수는 긴 변 1800 기준 면적, 틴트는 luma 가중 `CIColorMatrix`, `context` 인자는 빼고 지연 `CIImage`를 돌려준다. `docs/design-frosted-poster.md`는 만들지 않았다(이 문서와 architecture.md가 정본)
- 남은 것·확인 필요: 1단계 구현, 포스터를 켰을 때 Backdrop 줄을 흐리게 할지(5.3), 아이폰 11 Pro 12MP·48MP 시간·메모리
