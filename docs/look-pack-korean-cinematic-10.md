# 한국 감성 시네마틱 10종 룩 팩 (설계 정본)

> 2026-12-23 · 한국 10종은 Filter 내부 시험판 1.0.4(39)에 포함됐다. Chart 비교의 기준인 Seoul은 기존 룩이다. 해당 비교로 새 10종의 실기기 품질을 판정하지 않는다.

> 이전 기록: 2026-12-14. 출처: 비야 브리지 `20261208-2114-korean-cinematic-10-looks-benchmark`(4·5·6·7·9절을 옮김). 엔진(레시피·룩 목록·장면 태그 표)은 BOKKI CAM 저장소가 원본이고, 이 저장소는 앱 쪽 배치·UI만 담당한다. 장면 태그는 A안(대표 승인 2026-12-08), 새 `"Korea"` 그룹 칩과 무료 7종/PRO 3종 배치는 2026-12-14 대표 확정([approvals.md](approvals.md)).
>
> **지금 상태(2026-12-14)**: **구현·테스트·배포 완료.** BOKKI CAM `CameraLUTKit`에 10종·64종 `sceneTags(for:)`가 반영되었고(`99ea3aa`), 이 저장소에서 `Shared/base-looks.json`(64종)·`ProLooks.alsoFree`(무료 7종 `Jeonju·Gangneung·Geoje·Suncheon·Mokpo·Chuncheon·Pohang`, PRO 3종 `Gyeongju·Yeosu·Gunsan`)·새 `"Korea"` 그룹 칩(한국 도시 13종 수집, `Favorites` 바로 뒤)·장면 태그 A안 UI(편집기 사진 정보 줄 + Filter Market 카드)를 구현해 전체 단위/UI/서버 테스트 통과 후 Filter Market 서버(`11b29729`)와 TestFlight `1.0.4(36)`·`1.0.4(37)`에 반영했다. 남은 실기기 확인은 [todo.md](todo.md) 3.2.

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

- **확정(2026-12-14 대표 결정)**: **10종 중 7종 무료**(`Jeonju·Gangneung·Geoje·Suncheon·Mokpo·Chuncheon·Pohang`), **3종 PRO**(`Gyeongju·Yeosu·Gunsan`). `ProLooks.alsoFree` + `Shared/base-looks.json` + Filter Market 서버(`11b29729`) 반영 완료.
- **새 그룹 `"Korea"` 칩 추가(2026-12-14 대표 승인, [approvals.md](approvals.md))**: `Favorites` 바로 뒤에 배치해 한국 도시 룩 전체 13종(기존 `Seoul·Jeju·Sokcho` + 새 10종; 영상에서는 `Sokcho` 제외)을 모아 보여 주며, 기존 느낌별 그룹에도 그대로 둔다.

## 7. 장면 태그 — A안 확정 (대표 승인 2026-12-08)

| 안 | 무엇 | 비용·영향 | 판정 |
| --- | --- | --- | --- |
| **A** | 엔진에 `sceneTags` 표(룩 id → 3개 태그)를 두고, 앱은 룩 이름 아래 한 줄 작은 글씨("Night · Night walk · City lights")와 Filter Market 카드에 같은 줄. 기존 53종 태그도 함께 채운다 | 엔진 공개 API 추가 → BOKKI CAM 화면은 바꾸지 않음. 앱은 표시 한 줄 추가(새 컨트롤 아님) | **채택**(대표 2026-12-08, [approvals.md](approvals.md)) |
| B | UI 변경 없이 `store/listing.md`·마켓 설명·docs에만 장면 추천을 적는다 | 0 | A 승인으로 종료(스토어·마켓 설명 문구는 그대로 두어도 된다) |
| C | 룩 줄 위에 장면 칩(야경·음식·인물…) 필터 줄 | 새 칩 = 가장 큰 UI 변경, 목록이 두 겹 | 채택하지 않음 |

A안의 위치는 룩 이름·강도 줄의 **사진 정보 줄**이다(새 버튼 없음, 아이콘 없음). 큰 글씨·좁은 화면에서 줄이 넘치면 태그를 2개까지만 보여 주고 나머지는 자른다. 태그가 없는 룩(가져온 `.cube` 등)은 줄을 그리지 않는다. 태그 문구의 정본은 엔진 표이고 이 저장소에 복사·번역하지 않는다.

## 9. 확인 기준 (숫자로 보고)

- 엔진: 새 10종 각각 `isIdentity == false`, bands ≤ 6, `RecipeRangesTests` 범위 통과, 단위 테스트 N 통과·0 실패.
- 구별: 같은 그룹 최근접 기존 룩과 **평균 OKLab 거리 ×100 ≥ 3.0**. 미달이면 그 룩은 병합 후보로 보고(특히 Jeonju 대 Seoul).
- 피부: 인물 샘플에서 얼굴 영역 hue 이동 ≤ 8°, 채도 ≤ 1.15배(`skinProtection` 0.55~0.9 룩).
- 사진: 미리보기와 저장 결과 픽셀 동일, 12MP 저장 시간 증가 ≤ 10%.
- 영상: 4K 30초 1편을 10종 각각 저장 성공, 증가 시간 기록, 오디오·메타데이터·HDR 보존 확인.
- 성능: 아이폰 11 Pro에서 룩 선택·슬라이더 끌기 끊김 없음(측정값 기록), 메모리 증가 ≤ 50MB.
- 앱 쪽: `BaseLooksFileTests`·`ProLooksTests`·`LooksTests` 통과, 룩 줄 그룹 순서와 무료 표시 육안 확인.
- 돌리지 않은 것은 "돌리지 않았다"고 쓴다.

