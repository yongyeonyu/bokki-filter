# 할 일 (2026-11-20 기준)

> 코드·문서로 남은 일은 이 파일 하나에만 적습니다. 끝난 항목은 지웁니다(기록은 git log). 실기기에서만 확인할 수 있는 항목과 테스트 현황은 [test.md](test.md). 설계는 [architecture.md](architecture.md), 출시 절차는 [release.md](release.md), 다음 버전 아이디어는 [idea.md](idea.md).

## 1. 출시까지 (대표 결정·승인 필요)

- [ ] **심사 제출**: 앱 버전 1.0과 인앱 상품 2개(`trial7`, `unlock`, 둘 다 Ready to Submit)를 함께. 심사 메모는 release.md. 제출 전에 test.md 2의 실기기 항목 중 막히는 것이 없는지 대표가 판단.
- [ ] 현재 TestFlight 1.0(6)으로 test.md 2의 실기기 확인(대표·내부 테스터).

## 2. 코드에 남은 것

**단축어 (`ApplyLookIntent`)**
- [ ] 실패 안내(`failureNote`)가 단축어 앱에 실제로 보이는지는 실기기 확인(test.md 2). 안 보이면 다른 방식으로 알리기.
- [ ] 결과물이 다음 실행의 정리 전까지 `export-intent-*` 폴더에 남는다.
- [ ] 구매·체험 확인 전에 큐브를 전부 읽는다 → 모르는 룩이면 `LookQuery.catalog`로 먼저 실패.

**무료 저장·워터마크 (2026-11-19)**
- [ ] 단축어(`IntentStore.allowsExport`)는 구매 전이면 그대로 막힌다. 워터마크로 허용할지.
- [ ] 워터마크는 HDR 게인맵에는 안 찍힌다(SDR 표시 기준). 실기기에서 HDR 사진 확인.
- [ ] 스토어 문구·심사 메모(release.md)와 개인정보/가격 안내를 "사진 한 장은 무료 저장(워터마크)"로 고쳐야 한다.

**보관함 (`PhotoLibrarySource`)**
- [ ] 엔진 준비(`warm_up`)가 앱 시작 때 백그라운드로 미리 되는지, 첫 룩 선택이 그 시간 동안 막히는지 코드로 확인. 릴리스 빌드로 다시 재려면 `FilterBench`를 릴리스에서도 쓸 수 있게 하거나 TestFlight 빌드로 직접 본다(test.md 2).
- [ ] 항목 목록이 자산마다 리소스를 읽어 1만 장이면 몇 초 걸린다.

**색·톤** (D-Log·Apple Log 2 실물 맞춤은 test.md 3)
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
- [ ] `StoreKitTests.askToBuyIsPendingNotAFailure` 간헐 실패 원인(앞 테스트의 StoreKit 세션 상태 잔존?).
- [ ] `-BokkiDemoBatch` 디버그 내보내기가 로그를 남기지 않는다(DEBUG 전용, 원인 미확인).
- [ ] `PhotoReviewEngineTests.swift:39`의 회색 픽스처가 sRGB가 아니다(상대 비교라 통과 중).
- [ ] 계측 테스트(`PhotoReviewPerfTests`, `EditorReviewPerfTests`)를 저장소에 둘지.

**BOKKI CAM에 넘길 것**
- [ ] `CameraLUTRenderer.prepare`가 큰 큐브에서 느렸다. Float 변경(PERF1117) 뒤 다시 재서 필요하면 전달.

**다시 시도하지 말 것 (재 봤고 이득 없음)**
- 항목당 에셋 로드 공유(약 2ms), 색 공간 조회 캐시.
- `ToneMeasure.movie`의 프레임 시간 허용 오차: 이미 기본값(무제한)이라 바꿀 것이 없다.

## 3. PRO 기능에서 남은 것 (계획: plan-pro.md, 2026-11-19에 구현)

- [ ] 올가미는 더하기만 한다(빼기는 지우개). 고리로 빼기가 필요하면 대표 확인 후.
- [ ] MobileSAM은 실기기에서 첫 마스크 시간(인코더 1회)과 메모리(약 300MB)를 재야 한다. 느리면 인코딩을 사진을 연 직후 백그라운드로 미리 돌린다(`samCache` 자리).
- [ ] 누끼는 사진 한 장 저장에만 쓴다(일괄·영상은 누끼 없이). 프로젝트에도 마스크는 저장하지 않는다.
- [ ] 곡선(`toneCurve`, CURVE1120)의 BOKKI CAM 쪽 변경은 그 저장소에 커밋되지 않은 채다(엔진 소스·테스트·docs/lut-recipe.md). 커밋은 BOKKI CAM 규칙대로. 마켓 서버(`server/src/recipe.js`)도 배포해야 공유한 곡선이 남는다.
- [ ] 불빛·누끼·곡선·색 범위는 영상에 적용하지 않는다.
- [ ] 프로젝트: 첫 화면 카드는 최근 3개, 나머지는 + 메뉴의 Projects다. 이름 바꾸기는 없다.
- [ ] 즐겨찾기는 누끼(부분 선택)를 저장하지 않는다(프로젝트만 저장한다).
- [ ] 닫은 뒤 편집 화면의 아래쪽 컨트롤이 비활성 표시 없이 그대로 보인다(사진이 없으면 동작 안 함).
- [ ] 단축어(`IntentStore.allowsExport`)는 구매 전이면 그대로 막힌다. 워터마크로 허용할지.

## 4. 1.1 (출시 뒤)

- [ ] **영상의 빛줄기 색**: BOKKI CAM의 영상 Metal 경로(`LiveLightTrailRenderer`)가 아직 Trails의 Colour·Hue를 그리지 않는다. 이 앱의 불빛은 사진만이라 지금은 영향 없음. 영상에 불빛을 넣을 때 CAM에 요청.

- [ ] 룩 뒤 축소 순서(대표 결정 2026-11-17: 1.0은 룩 먼저 그대로). 순서를 바꾸면 48MP에서 빨라지지만 픽셀이 달라지므로, 실기기로 속도·화질을 잰 뒤 다시 결정.
- [ ] 사진 앱 공유 시트 확장. 먼저 대표 계정으로 개발자 포털에서 App Group `group.com.bokki.filter`를 만들고 `com.bokki.filter`와 확장 번들 ID에 연결(API로는 못 만듦).
- [ ] 스토어 소재(실기기 캡처)와 영상 속도 숫자: test.md 4.

## 4. Filter Market에서 남은 것 (설계: community.md, 2026-11-20 구현)

- [ ] **검토 결과의 남은 항목은 [action-items.md](action-items.md)에 있다**(App Attest, 배포, 기기 내 민감 사진 검사, 링크 공유, 대시보드 설정). 마켓을 켜기 전에 A 항목을 끝낸다.

- [ ] **배포 마무리**: 서버는 2026-11-20 배포함([action-items.md](action-items.md) A5). 남은 것: `ASC_*` 비밀값 3개(대표가 App Store Connect에서 인앱 구입 키를 만들어 `npx wrangler secret put`), 개인정보 라벨·방침 갱신 뒤 `project.yml`의 `BOKKI_MARKET_URL`을 `https://market.bokkiyaw.com`으로, 대시보드의 호출 수 제한·Access.
- [ ] `Scripts/community_pull.py`와 "User filters" 그룹(`Resources/UserFilters.json`, 모두에게 무료, 국기 표시). 관리 페이지의 Approved → 다음 업데이트 → Shipped 흐름의 앱 쪽.
- [ ] 개인정보 방침 웹페이지는 사이트 저장소(`~/Documents/bokkiyaw-site/site/privacy/filter/index.html`)에서 고쳤고(영어·한국어) 2026-11-20 커밋(7f87094)하고 **실제 사이트(bokkiyaw.com)에 배포했다**. 남은 것: App Store Connect의 개인정보 라벨을 [app-store-privacy-label.md](app-store-privacy-label.md)대로 바꾼다(심사 제출 전). `BOKKI_MARKET_URL`은 Release 빌드에 이미 들어갔다(1.0(10)).
- [ ] 정보 화면(About)에 GeoNames(CC BY 4.0) 출처 표시. 지금은 도시 고르기 화면 아래에만 있다.
- [ ] (선택) 엔진의 `CameraLUTFinish.setUserFinish(_:forIdentifier:)`가 열렸으니, 커스텀 룩의 마감을 엔진이 직접 그리게 하면 `FilterEngine.graded`·`VideoFilter.grader`의 `UserFinish.apply` 중복 호출을 뺄 수 있다. 다만 얼굴 빛(`faceGlow`)과 영상의 사진 전용 스타일 제외는 앱에서 계속 해야 하고, 로컬 톤·고성능 분기가 바뀌므로 실기기 화질·속도 확인 뒤에.
- [ ] 엔진에는 있지만 앱에 나오지 않는 룩 5개(Athens, Edinburgh, London, Marseille, Seville: 큐브 파일이 없는 수식 룩, 고성능 전용). 앱에서 보일지, 마켓 기준 룩으로 둘지 대표 결정(`Shared/base-looks.json`에는 들어 있다).
- [ ] 공유 미리보기는 열린 사진(사용자 사진)으로 만든다. 샘플은 막지만, 샘플을 프로젝트로 저장했다 열면 사용자 사진으로 본다. 공유 시트에서 사진을 따로 고르게 할지는 대표 확인.
- [ ] 등록 요청은 구매(`unlock`) 사용자만 된다. 체험 중에는 안 되는 것을 마켓 화면이 문구로 알리는지 실제 서버로 확인.
- [ ] 계정은 기기 키체인에만 있다. 앱을 지웠다 깔면 새 계정(포인트·내 필터와 연결이 끊김). 복구 방법(구매 영수증으로 묶기 등)은 대표 결정 필요.
- [ ] 마켓 목록 사진은 매번 내려받는다(캐시 없음). 많아지면 `URLCache` 크기를 정한다.

- 불빛 효과의 그리기 시간 (BOKKI CAM 요청): 슬라이더 한 칸을 그릴 때 보케(배경 흐림 포함)와 렌즈 플레어가 각각 시뮬레이터에서 ~30ms로 가장 무겁다(프리즘 ~3ms). 사진이 조금만 바뀌어도 매번 밝은 점을 다시 찾는 것으로 보인다. 엔진에서 분석 결과를 같은 사진이면 다시 쓰거나 작은 그림에서 찾게 하면 누끼·불빛 슬라이더가 더 가벼워진다.
