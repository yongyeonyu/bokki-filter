---
id: 20261208-2114-korean-cinematic-10-looks-benchmark
created_at: 2026-12-08T21:14+09:00
status: done
title: 한국 감성 시네마틱 10종 룩 — 벤치마크(Boori 10 Pack)와 우리 설계·앱 쪽 배치
from: 비야
basis: 대표 직접 지시 (2026-12-08 21:12) — Boori LUT 팩 링크를 보내며 「이거처럼 필터 만들게 bokki filter에 브릿지로 얼려」
finished_at: 2026-12-09
commit: b6ea78a
---

## 0. 한 줄 요약

폰으로 찍은 **Rec.709 영상에 한 번 눌러 바로** 얹는 한국 감성 시네마틱 **10종 룩**을 만든다. 색은 **BOKKI 엔진의 자체 수식(레시피)으로 처음부터 설계**하고(타사 파일·수치 복제·역공학 없음), 룩마다 **어울리는 장면 태그**를 붙인다. 엔진(큐브·레시피·룩 목록)은 **BOKKI CAM 저장소**가 원본이므로 이 저장소에서는 엔진을 고치지 않고, 형제 저장소 브릿지에 함께 올린 지시서 `20261208-2114-korean-cinematic-10-looks`(id)의 결과를 받아 **앱 쪽 배치(그룹·무료/PRO·문서·테스트)**를 한다.

이 문서는 **2단계 문서**다. 9절 "지금 할 일"은 엔진과 무관하게 오늘 할 수 있는 것(설계 문서 고정, todo 등록)이고, 9.2절은 엔진 룩이 도착한 뒤 할 일이다.

## 1. 벤치마크 — 사실 (2026-12-08 확인)

| 항목 | 확인한 값 | 출처 |
| --- | --- | --- |
| 상품 | `Cinematic Creative LUT Master 10 Pack` (제작 Boori, boorilog.com) | 상품 페이지 2026-12-08 |
| 가격 | 정가 ₩300,000 / 2주년 기념가 **₩49,000** | 같은 페이지 |
| 구성 | LUT 10개 + 11쪽 가이드 PDF. 디지털 파일, 결제 후 메일로 다운로드 링크(48시간 내 1회 재전송), **구매 후 환불 불가** | 같은 페이지 |
| 대상 영상 | **표준 색감(Rec.709)** 영상용. 스마트폰·카메라 기본 설정 영상은 변환 없이 바로, **HDR·Log로 찍은 영상만 먼저 표준으로 변환** | 같은 페이지 "구매 전 확인" |
| 쓰는 곳 | DaVinci Resolve, Premiere Pro, Final Cut Pro, CapCut(PC), VN, VLLO 등 편집 앱에서 외부 LUT 불러오기 | 같은 페이지 |
| 무드 10 | 달빛 · 감성 · 구름 · 하루 · 희 · 조은 · 네온 · 노을빛 · 새벽 · 여운 (각각 장면 예: 야경·밤 산책 / 도시·겨울·브이로그 / 회상 / 음식·테이블 / 낮 야외·인물 / 여행·가족·기념일 / 여름·바닷가·청춘영화 / 일상·인물·브이로그 / 블루아워·새벽·안개 / 골목·오래된 공간) | 같은 페이지 |

**주의 — 대표님 브리프의 표현 하나를 정정한다.** 이 팩은 "Log/HDR 변환이 필요한 전문가용"이 아니다. 판매자가 직접 **표준(Rec.709) 영상용**이라고 적고 있고, Log·HDR로 찍은 영상만 먼저 변환하라고 안내한다. 그래서 우리 문구는 "저쪽은 Log를 요구한다"가 아니라 **"폰으로 찍은 그대로, 앱 안에서 한 번에"**로 쓴다(3절). 사실과 다른 비교 문구는 쓰지 않는다.

## 2. 지금 이 저장소의 상태 (2026-12-08, `origin/main` `8e802f2`)

| 항목 | 지금 | 근거 |
| --- | --- | --- |
| 번들 룩 | **53개**, 모두 도시 이름 (`CameraLUTPresets.cities`) | 엔진 `Packages/CameraLUTKit/.../CameraLUTPresets.swift` |
| 그룹 | Clean 8 · Warm 4 · Cinematic 11 · Cool 6 · Mono 8 · Art 6 · Styles 11 (느낌별, `LUTGROUP1101`) | 같은 파일 `groups` |
| 한국 도시 룩 | **Seoul · Jeju · Sokcho** 3개. (Busan·Incheon·Daegu는 마켓의 공식 계정 BOKKI 룩 3개) | `Shared/base-looks.json`, `docs/release.md` |
| 무료 룩 | 15/53 (Clean 2/8·Warm 1/4·Cinematic 3/11·Cool 2/6·Mono 2/8·Art 2/6·Styles 3/11) — 그룸마다 5분의 1 이상, `ProLooks.alsoFree`·`freeShare` | `ProLooks.swift`, `base-looks.json` |
| 수식 룩(큐브 없음) | 13개 (Jeju·Sapporo·Otaru·Miami·Kyoto·Zurich·Nice·Tromso·Athens·Edinburgh·London·Seville·Las Vegas) — `replacesCube` | `CameraLUTRecipe.table`·`Presets` 주석 |
| 사진 전용 | Naples(인쇄), Sokcho(표 둘) 2개 | `CameraLUTPresets.photoOnly` |
| Log | Apple Log 자동 인식, DJI D-Log는 Log 버튼 | README |
| 개인 `.cube` | 가져오기 가능(최대 65³, 32MB) — 이미 있는 기능 | README |
| 버전 | 1.0.3(35) | `project.yml` |
| 무료 판정 동기화 | `Shared/base-looks.json`의 `pro`가 `ProLooks.isPro`와 어긋나면 `BaseLooksFileTests` 실패 → `Scripts/make_base_looks.py --pro <file>`로 다시 만든다 | `BOKKIFilterTests/RecipeRangesTests.swift` |

## 3. 우리 포지셔닝 (그대로 쓸 문장 / 쓰지 않을 문장)

**쓴다 (사실)**
- "폰으로 찍은 영상에 룩을 한 번 눌러 얹는다. 편집 앱에 파일을 불러오는 과정이 없다."
- "사진과 영상 모두. 영상은 해상도·프레임 수·비트레이트·HDR·메타데이터를 원본 그대로 둔다."
- "Rec.709(폰 기본 설정) 영상은 그대로, Apple Log는 자동으로, D-Log는 Log 버튼으로 먼저 변환한 뒤 룩."
- "장면을 고르지 않아도 된다 — 룩마다 어울리는 장면 태그(야경·음식·인물·여행·새벽…)를 붙였다."
- "룩 63종 중 이 10종은 한국의 빛으로 묶은 팩."

**쓰지 않는다**
- 경쟁 제품 이름·"~처럼"·"~보다" 비교 문구 (앱·스토어·사이트 어디에도).
- "저쪽은 Log를 요구한다" 같은 사실과 다른 비교.
- 타사 LUT를 사서 재현·복제했다는 뉘앙스, 타사 무드 이름(달빛·감성·구름…)을 **우리 룩 이름으로** 쓰는 것(브랜드 충돌).

## 4. 기존 53종과 겹침 점검 — 겹칠수록 차별점을 못 박는다

같은 그룹 안에서 가장 가까운 기존 룩과 **평균 OKLab 거리 ×100 ≥ 3.0**을 기준으로 삼는다(엔진의 기존 관행 값: Otaru 대 Santorini 1.71 / 5.97).

| 무드(참고) | 새 룩 | 그룹 | 가장 가까운 기존 룩 | 차별점(못 박을 것) |
| --- | --- | --- | --- | --- |
| 달빛 · 조용한 야경 | **Mokpo** | Cinematic | Bangkok(밤), Stockholm, Tromso, Prague, Tokyo, Miami | 네온을 만들지 않는다. 가로등의 따뜻한 빛만 살리고 하이라이트를 낮춰(-0.08) 어둠이 검게 뭉개지지 않게, 밤하늘·그늘은 옅어진다 |
| 감성 · 맑고 차분한 쿨톤 | **Chuncheon** | Cool | Helsinki(파랑 강조), Oslo, Nice, Sapporo, Otaru | 색을 파랗게 돌리지 않는다. 채도만 낮춘 담백(대비 +0.06), 흰색 살짝 쿨, 따뜻한 색도 살아 있음 |
| 구름 · 포근한 필름·회상 | **Gyeongju** | Cinematic | Copenhagen(분홍·라일락), Jeju(선명한 초록·빨강), Porto, Kyoto | 색은 돌리지 않고 대비 -0.14·암부 +0.13·halation 0.4로만 "필름처럼". 밀키한 하이라이트 |
| 하루 · 깨끗한 데일리·음식 | **Jeonju** | Clean | **Seoul(가장 위험)**, Bangkok | 음식의 빨강·주황만 정확히 살리고(채도 1.14/1.10) 흰 접시·그림자는 중립, 하이라이트 보호. 측정 거리 3.0 미만이면 **Seoul과 병합 후보**로 보고 |
| 희 · 밝고 화사한 낮 | **Gangneung** | Clean | Otaru(눈, 노출 +0.86), Santorini, Copenhagen, Athens, Seoul | 노출 +0.18만 올리고 흰색은 살짝 쿨하게, 하늘은 옅게, 피부는 밝고 따뜻하게. 눈 장면 룩이 아님 |
| 조은 · 따뜻한 여행·가족 | **Geoje** | Warm | Rome·Paris(큐브 금색), Marrakech(테라코타), Jeju, Zurich | 골드가 아니라 **따뜻한 낮**. 초록이 금색으로 살짝 기울고, 피부 채도 유지, 대비 낮음 |
| 네온 · 청량한 쿨톤 청춘 | **Yeosu** | Cinematic | Kyoto(가을 염색 필름), Tokyo, Miami, Singapore, Bali | 전기 네온이 아니다. 청록 그림자 + 따뜻한 피부, 여름 바다. 대비 +0.12의 보통 세기 |
| 노을빛 · 따뜻한 인물·일상 | **Suncheon** | Warm | Paris, Jeju, Zurich, Geoje(새 룩) | 해가 낮은 장면용: 하이라이트 온기 +0.02, halation 0.15, 피부 우선. Geoje(여행 낮)와는 대비·온기 위치로 구분 |
| 새벽 · 블루아워·안개 | **Pohang** | Cool | Nice(개인 날→맑게), Helsinki, Oslo, Stockholm, Tromso | **대비를 낮추고**(-0.06) 암부를 들어 올린(+0.12) 안개. Helsinki(파랑 강조)·Tromso(낮을 밤으로)와 반대 방향 |
| 여운 · 빈티지 골목 | **Gunsan** | Cinematic | Hanoi, Havana, Porto, Manila, Istanbul | 스타일(필름·세피아·디지카)을 쓰지 않는다. 채도만 낮추고 비네트 0.3 + 약한 halation. 오래된 공간의 차가운 그늘 + 바랜 온기 |

**이름은 대표 결정이다**(기존 관행: "이름은 대표 결정"). 위 10개는 이 앱의 규칙(도시 이름, 중국 도시 금지)과 아직 안 쓴 한국 도시로 골랐고, 엔진에 `renamed` 표가 있어 나중에 이름을 바꿔도 저장된 선택이 따라온다. 그러니 **만들면서 이름을 기다리지 않는다**.

## 5. 10종 설계 — 색 목표 (엔진 시작값은 형제 지시서에 코드로)

| 새 룩 | 장면 태그(영어 UI 문구) | 색 목표 |
| --- | --- | --- |
| Mokpo | Night · Night walk · City lights | 밤. 네온 없이 나트륨 가로등만 따뜻하게, 피부는 살아 있게, 하늘·그늘은 가라앉고 옅어짐. 비네트 0.28·bloom 0.18 |
| Chuncheon | City · Winter · Vlog | 맑고 차분한 쿨톤. 채도 낮춤, 흰색 살짝 쿨, 파랑 캐스트 없음, 대비 낮게 |
| Gyeongju | Film · Memory · Quiet | 잔잔한 필름. 암부 들어 올림 + 하이라이트 눌림, 색은 그대로, halation 0.4 |
| Jeonju | Food · Table · Everyday | 깨끗한 데일리·음식. 빨강·주황·초록만 정확히, 접시·그림자는 중립, 반짝이는 기름은 날아가지 않게 |
| Gangneung | Daylight · Outdoors · Portrait | 밝고 화사한 낮. +0.18 노출, 옅은 하늘, 밝고 따뜻한 피부, 부드러운 상단 |
| Geoje | Travel · Family · Anniversary | 따뜻한 낮. 초록이 살짝 금색, 피부 채도 유지, 과하지 않은 온기 |
| Yeosu | Summer · Seaside · Youth | 청량한 쿨톤 청춘영화. 청록 그림자, 따뜻한 피부, 여름 바다, halation 0.25 |
| Suncheon | Sunset · Portrait · Vlog | 해가 낮은 온기. 하이라이트 온기, 피부 우선, 약한 halation |
| Pohang | Dawn · Blue hour · Fog | 블루아워·안개. 암부를 들어 올린 저대비, 푸른 기운, 피부는 살아 있게 |
| Gunsan | Alley · Old places · Vintage | 오래된 골목. 채도 낮춤, 차가운 그늘 + 바랜 온기, 비네트 0.3 |

**왜 수식(레시피)인가** — ① 큐브 파일이 없어 3D LUT 파일을 배포·복제할 일이 없다(우리가 처음부터 설계했다는 것이 구조로 남는다), ② OKLab에서 색 구간별로 다루므로 피부 보호(`skinProtection`)가 룩 자체에 들어간다, ③ 모든 기기에서 같은 결과(고성능 전용 기능 없음), ④ 영상에도 그대로(사진 전용 아님). 33-point 큐브 생성(`Scripts/generate_world_luts.py` 방식)은 곡선 모양이 더 필요할 때의 대안으로 남긴다.

## 6. 무료·PRO·그룹 배치

| 그룹 | 지금 | +10 후 | 무료(제안) | 비율 |
| --- | --- | --- | --- | --- |
| Clean | 8 (Seoul·Bangkok 무료) | 10 (+Jeonju·Gangneung) | 3 (Seoul·Bangkok·**Jeonju**) | 30% |
| Warm | 4 (Rome 무료) | 6 (+Geoje·Suncheon) | 2 (Rome·**Geoje**) | 33% |
| Cinematic | 11 (LA·Miami·Prague) | 15 (+Mokpo·Gyeongju·Yeosu·Gunsan) | 4 (+**Mokpo**) | 27% |
| Cool | 6 (Maldives·Nice) | 8 (+Chuncheon·Pohang) | 2 | 25% |
| Mono·Art·Styles | 그대로 | 그대로 | 그대로 | ≥25% |

- **제안: 10종 중 3종 무료**(Mokpo·Jeonju·Geoje), 7종 PRO. 30%가 맛보기로 열리고, 다섯 그룹 모두 5분의 1 이상을 지킨다.
- 무료/PRO는 **대표 결정**이다(`ProLooks.alsoFree` + `base-looks.json` + 서버 `pro`). 지금은 이 제안을 기본값으로 두고, 대표가 다르게 정하면 숫자만 바꾼다.
- **새 그룹 "Korea"는 만들지 않는 것을 추천**한다. 그룹은 느낌별(`LUTGROUP1101`)이고 그룹 줄에 칩이 하나 늘면 새 컨트롤(대표 승인 필요)이다. 팩이라는 성격은 **장면 태그 + 스토어 문구**로 낸다. 새 칩을 원하시면 8절 A안과 함께 대표 결정으로 올린다.

## 7. 장면 태그 — 세 안 (새로 보이는 것이므로 대표 승인 필요)

| 안 | 무엇 | 비용·영향 | 판정 |
| --- | --- | --- | --- |
| **A (추천)** | 엔진에 `sceneTags` 표(룩 id → 3개 태그)를 두고, 앱은 룩 이름 아래 한 줄 작은 글씨("Night · Night walk · City lights")와 Filter Market 카드에 같은 줄. 기존 53종 태그도 함께 채운다 | 엔진 공개 API 추가 → BOKKI CAM 화면은 바꾸지 않음. 앱은 표시 한 줄 추가(새 컨트롤 아님, 승인 필요) | 승인되면 채택 |
| B | UI 변경 없이 `store/listing.md`·마켓 설명·docs에만 장면 추천을 적는다 | 0 | **지금 바로 할 수 있는 것**: A 승인 전까지 이걸로 간다 |
| C | 룩 줄 위에 장면 칩(야경·음식·인물…) 필터 줄 | 새 칩 = 가장 큰 UI 변경, 목록이 두 겹 | 추천하지 않음 |

A안의 위치는 룩 이름·강도 줄의 **사진 정보 줄**에 붙이는 것이 가장 작다(새 버튼 없음, 아이콘 없음). 큰 글씨·좁은 화면에서 줄이 넘치면 태그를 2개까지만 보여 주고 나머지는 자른다.

## 8. 이 저장소에서 할 일

### 8.1 지금 (엔진과 무관 — 이번 세션)
1. 이 문서의 5·6·7절을 `docs/look-pack-korean-cinematic-10.md`로 옮겨 **설계의 정본**으로 남긴다(이 브릿지 문서는 처리 뒤 `done/`으로 가므로, 살아 있는 문서는 `docs/`에 둔다). 표는 그대로: 10종·장면 태그·색 목표·겹침·무료/PRO·측정 기준.
2. `docs/todo.md`에 한 줄: **"한국 감성 10종 룩 팩 (2026-12-08, 엔진 BOKKI CAM 대기) — 엔진 룩 도착 뒤 base-looks·무료 3종·문서·실기기 확인"**. 실기기 확인 항목은 엔진 룩이 들어온 빌드에서 넣는다.
3. `docs/idea.md`나 `docs/architecture.md`는 **아직 고치지 않는다**(동작이 바뀐 것이 없다).
4. 엔진·큐브·`Shared/base-looks.json`은 **건드리지 않는다**(9.2절).

### 8.2 엔진 룩이 도착한 뒤 (BOKKI CAM이 10종을 넣고 `ENGSHARE1102`대로 알려 온 다음)
1. `Scripts/make_base_looks.py --pro <file>`로 `Shared/base-looks.json`을 다시 만든다. `BaseLooksFileTests`가 "missing from the file"로 실패하면 이걸 돌리라는 뜻이다.
2. `ProLooks.alsoFree`에 무료 3종(Mokpo·Jeonju·Geoje)을 넣고 `freeShare` 계산을 확인한다(그룹별 5분의 1 이상).
3. 서버 `pro` 반영·배포는 **대표 요청 시에만**(`wrangler deploy`, 배포 뒤 공개 목록 200 확인). 배포 없이 앱만 먼저 내면 서버가 옛 판정으로 포인트 열기를 판단한다.
4. `README.md` "도시 필터 53개" → 63개, `docs/architecture.md` 룩 목록 문단에 10종 한 줄, `docs/next-prompt.md` 상태 갱신.
5. 장면 태그: 7절 A안이 승인되면 앱 표시를 붙이고, `docs/approvals.md`에 날짜와 함께 한 줄 추가. 승인 전에는 B안(스토어·마켓 문구)만.
6. 테스트: `LooksTests`·`ProLooksTests`·`BaseLooksFileTests`·`RecipeRangesTests`, 필요하면 `VideoExportTests`에 새 룩 1종을 넣어 영상 경로 확인.

## 9. 확인 기준 (숫자로 보고)

- 엔진: 새 10종 각각 `isIdentity == false`, bands ≤ 6, `RecipeRangesTests` 범위 통과, 단위 테스트 N 통과·0 실패.
- 구별: 같은 그룹 최근접 기존 룩과 **평균 OKLab 거리 ×100 ≥ 3.0**. 미달이면 그 룩은 병합 후보로 보고(특히 Jeonju 대 Seoul).
- 피부: 인물 샘플에서 얼굴 영역 hue 이동 ≤ 8°, 채도 ≤ 1.15배(`skinProtection` 0.55~0.9 룩).
- 사진: 미리보기와 저장 결과 픽셀 동일, 12MP 저장 시간 증가 ≤ 10%.
- 영상: 4K 30초 1편을 10종 각각 저장 성공, 증가 시간 기록, 오디오·메타데이터·HDR 보존 확인.
- 성능: 아이폰 11 Pro에서 룩 선택·슬라이더 끌기 끊김 없음(측정값 기록), 메모리 증가 ≤ 50MB.
- 앱 쪽: `BaseLooksFileTests`·`ProLooksTests`·`LooksTests` 통과, 룩 줄 그룹 순서와 무료 표시 육안 확인.
- 돌리지 않은 것은 "돌리지 않았다"고 쓴다.

## 10. 하지 말 것 (안전선)

- **타사 LUT 파일을 사지 않고, 열어 보지 않고, 수치·프리셋을 옮기지 않는다.** 참고하는 것은 공개된 상품 소개 문구에서 읽히는 **무드 방향**까지다. 위 수치는 엔진 범위 안에서 처음부터 설계한 시작값이다.
- 타사 무드 이름(달빛·감성·구름·하루·희·조은·네온·노을빛·새벽·여운)을 **우리 룩 이름·앱 문구·스토어 문구에 쓰지 않는다**.
- 경쟁사 이름·"~처럼"·"~보다" 비교를 앱·스토어·사이트에 쓰지 않는다. 가격 숫자도 쓰지 않는다(앱은 `Product.displayPrice`만).
- **엔진(`CameraLUTKit`·큐브·룩 목록·그룹)을 이 저장소에서 고치지 않는다**(복사본도 두지 않는다). 엔진 작업은 BOKKI CAM 저장소에서 그쪽 규칙대로 한다.
- 개인이 이미 산 `.cube`는 앱 가져오기로 **본인 기기에서만** 쓸 수 있다(이미 있는 기능). 그 파일을 룩으로 등록·배포·마켓 업로드하지 않는다.
- 새 UI 컨트롤(장면 칩·새 그룹 칩·태그 버튼)을 승인 없이 만들지 않는다.
- 서버 배포·TestFlight·파일 삭제는 지시가 있어도 대표 확인 뒤에 한다.

## 11. 참고

- `pickle-bridge/README.md`, `AGENTS.md`(고정 규칙·문서 자리), `docs/architecture.md`(룩·PRO 판정), `docs/idea.md`(Meitu 벤치마킹), `docs/approvals.md`
- 엔진: `../BOKKI Cam/Packages/CameraLUTKit/Sources/CameraLUTRender/CameraLUTRecipe.swift`(레시피 표), `CameraLUTFinish.swift`(마감), `CameraLUTPresets.swift`(도시·그룹·국기)
- 형제 지시서: BOKKI CAM 저장소 `pickle-bridge/inbox/20261208-2114-korean-cinematic-10-looks.md` (엔진 코드·측정). 같은 10종을 만드는 다른 지시서가 인박스에 보이면 중복이다.
- 벤치마크 원문: `https://www.boorilog.com/products/boori-cinematic-color-lut-pack` (2026-12-08 확인, 가격·문구는 바뀔 수 있다)

## 클로드 코드 회신

- 처리: 일부 (8.1 완료, 8.2는 엔진 대기)
- 시작·끝: 2026-12-09 (KST)
- 커밋: `b6ea78a` 작업, 이 문서 이동 커밋
- 바꾼 파일: `docs/look-pack-korean-cinematic-10.md`(4·5·6·7·9절을 옮긴 설계 정본), `docs/todo.md`(3절 "한국 감성 10종 룩 팩" 한 줄)
- 검증: 문서만 바꿔 시험은 돌리지 않았다.
- 남은 것·확인 필요: BOKKI CAM 저장소의 같은 지시서(`20261208-2114-korean-cinematic-10-looks`)가 2026-12-09 현재 그쪽 inbox에서 pending이고, 엔진(`CameraLUTKit`)에 10종이 아직 없다. 엔진 룩이 도착하면 8.2(base-looks 재생성·무료 3종·README·architecture·테스트)를 한다. 무료/PRO 확정과 서버 배포는 대표 결정. 엔진·`Shared/base-looks.json`은 건드리지 않았다.
