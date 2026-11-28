# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-28. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md를 읽어.
- 남은 일과 실기기 검증은 docs/todo.md에만 있다.
- 승인된 컨트롤은 docs/approvals.md에 있다.
- 설계는 docs/architecture.md에 있다.

지금 상태(2026-11-28):
- 1.0(빌드 21)은 App Store에서 판매 중이다.
- 최신 TestFlight는 1.0.1(27)이다(c19190f 코드, 전체 리뷰 수정 포함). main은 origin에 푸시돼 있다.
- 1.0.1(27)은 심사 대기(WAITING_FOR_REVIEW, 2026-11-28 19:43 제출)이고, 승인되면 자동 출시된다.
- 서버는 c05fedc5로 배포돼 있다.
- 빌드 27은 손으로 확인하지 않았다. 실기기 단위 시험만 돌렸다(todo.md 5.1, 2026-11-28). HDR 영상 저장은 합성 영상 시험으로 아이폰 11 Pro에서 통과했고, 직접 찍은 영상의 밝기·색은 아직 안 봤다.

남은 일(순서대로):
1. 1.0.1(27) 실기기 검증: docs/todo.md 5.2. 2026-11-28 "리뷰 수정"과 "전체 리뷰" 항목부터 보고, 이어서 레이어 보관·자동 저장·위쪽 줄. 공용 아이폰 11 Pro는 기기 잠금을 잡고 쓰고, 손으로만 볼 수 있는 항목은 나에게 목록으로 알려 줘.
2. 출시 전에 할 것(이미 제출함): App Attest 키는 "Device ID"로 신고하기로 함(2026-11-28, 앱 파일·문서는 반영, App Store Connect 라벨도 2026-11-28 게시), 웹사이트 개인정보 방침은 2026-11-28에 배포함.
3. 심사 결과 확인. 실기기에서 문제가 나오면 승인 전에 나에게 알려 줘(제출 취소는 내가 정한다).
4. 출시 뒤 코드: todo.md 3(체험 끝난 사진의 PRO 효과 저장 안내, 다이내믹 타입, 넘기기·Save 막힘, HDR Log 변환 색공간 확인, App Attest 켜기, 민감 사진 검사, 필터 링크 공유).

내가 직접 할 일(너는 확인만 알려 줘): Cloudflare Rate limiting·Access 허용 대상, 홈페이지 App Store 링크.

시작할 때 git status로 다른 세션의 미커밋 변경이 있는지 보고, 외장 볼륨 /Volumes/BOKKIFilterWork가 붙어 있는지 확인해.

끝나면 다음을 해 줘.
- 시험 결과를 통과·실패·건너뜀 숫자로 보고해. 돌리지 않은 것은 돌리지 않았다고 써.
- 문서를 갱신해: todo에서 끝낸 것을 지우고, 이 파일의 "지금 상태"를 고쳐.
- 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-28)

**전체 코드 리뷰 수정**(2026-11-28, 커밋·푸시함)
- 앞 리뷰 수정과 팔레트(전체일 때만)는 `2d620ff`로 커밋·푸시했다. 그 뒤 앱 전체를 6개 영역(구매·사진·영상·프로젝트/누끼·마켓·화면)으로 리뷰했고 P0는 없었다. 고친 것은 architecture.md의 "2026-11-28 전체 리뷰" 줄들과 community.md에 있다.
- 대표 결정(2026-11-28): 조정한 가져온 큐브는 PRO, 색 기준표 보정(Chart)은 PRO, RAW를 바꿔 Original로 저장하면 화면대로, 마켓 차단 해제 화면은 나중에.
- 시험: 단위 893개 중 889개 통과, 실패 0, 건너뜀 4. UI 전체 46개 중 35개 통과, 9개 건너뜀, 2개 실패(부하 중 ProTools 레이어·Swipe)였고, 그 2개만 다시 돌려 모두 통과. 서버 62개 통과.
- 서버 수정은 2026-11-28에 배포했다(버전 c05fedc5-461d-4a46-95f4-f2eca99b8c2f, 스키마 변경 없음, 공개 목록 200). 실기기 항목은 todo.md 5.2의 "전체 리뷰", 남긴 코드 일은 todo.md 3.
- App Attest는 라벨의 "Device ID"로 신고한다(2026-11-28 결정). `PrivacyInfo.xcprivacy`에 더했고(다음 빌드부터), App Store Connect 라벨에도 2026-11-28에 "기기 ID"를 넣어 게시했다(다섯 가지).
- **1.0.1(27)이 최신 TestFlight다**(2026-11-28, c19190f, VALID, 내부 그룹, What to Test 갱신). 전체 리뷰 수정까지 들어 있다. 시험은 위의 숫자(689e455 코드, 이후 앱·서버 코드 변경 없음)이고 올리기 전에 다시 돌리지 않았다.

**출시**
- **1.0.1(27) 심사 대기**(2026-11-28 19:43 제출, reviewSubmission f9a9bd71, WAITING_FOR_REVIEW, 버전 ae4514b3, AFTER_APPROVAL). 실기기 검증 전에 제출했다.
- **1.0(21)이 App Store에서 판매 중이다**(2026-11-25 App Store Connect 조회: READY_FOR_SALE, 인앱 상품 `trial7`·`unlock` APPROVED, 공개 조회에도 1.0이 나온다). 2026-11-23 제출분이고 승인 후 자동 출시였다.
- 앱은 무료(판매 175개 국가), 7일 체험 + 한 번 구매 잠금 해제.

**코드와 빌드**
- **브랜치**: `main` 하나(로컬·원격 모두). 워크트리·stash 없음.
- **1.0.1(23)이 TestFlight에 있다**(2026-11-26, d6f5a5d, VALID, 내부 그룹, 22에 마켓 사진 기기 저장을 더한 것). 그 전 1.0.1(22)는 ce62ba6. 출시본 이후의 변경(HDR 영상 태그, Blur, App Attest 앱 쪽 등)과 Redeem Code 버튼, 그래프·이름 접기 화살표, 일괄 "1 / N" 표시가 들어갔다. 2026-11-26 빌드 23으로 심사 제출(reviewSubmission 4e9355db) 뒤 대표 요청으로 취소했다.
- **1.0.1(26)** TestFlight(2026-11-27, f70746d, VALID, 내부 그룹). 내용은 release.md 기록과 아래 "빌드 26에 들어간 변경". "새로운 기능" 18개 언어와 What to Test를 올렸다. 심사는 다시 제출하지 않았다.
- **1.0.1(25)**(2026-11-26, 3721664, VALID, 내부 그룹). 24의 "빛 효과의 자리"와 Pick 탭을 레이어 방식으로 바꿨다: 올가미는 나누기만 하고, 사진 위 미리보기(Whole·Selected·Background)로 고른 레이어에 필터와 빛 효과를 따로 주며, Cutout 탭에서 배경(투명·흰색·검정·색)과 테두리(5종)를 넣는다. "새로운 기능" 18개 언어와 What to Test를 갱신했다.
- **빌드 26에 들어간 변경(2026-11-26 밤~27 아침)**: 올가미 도구 줄과 슬라이더를 사진 아래로, Pick의 Add/Remove, 고른 레이어만 보이기, 미리보기 Selected·Background 둘, 곧고 둥근 테두리, 그림자 Angle, Blend width 미리보기(분홍 면+흰 띠)와 "Off", 분리한 사진은 자기 편집 보관, "Autosave" 자동 프로젝트, 저장 아이콘 맞바꿈, 프로필 사진 버튼, 위쪽 줄 여백 8pt. 시험 결과는 todo.md 6의 맨 위 줄, 실기기 확인은 5.2. 서버는 바꾸지 않았다.
- **1.0.1(24)**(2026-11-26, f259157, VALID, 내부 그룹). 23에 빛 효과의 자리(효과마다 Whole picture·Chosen part·Everything else)와 Light 패널 맨 왼쪽 Pick 탭(누끼 도구 공용, 메인 사진 위에서 바로 고름)을 더했다. "새로운 기능" 18개 언어와 What to Test에 한 줄을 넣었다. 18개 언어 "새로운 기능"(친근하고 자세하게)과 기능별로 자세히 고친 앱 설명(`store/l10n/*.json`, `Scripts/testflight/listing_upload.py`), 심사 메모에 1.0.1 변경(Blur, 접기 화살표, 1 / N, Redeem Code = Apple 오퍼 코드 시트)을 더했다.
- **가격**: Pro 잠금 해제를 $1.99(한국 ₩3,300)로 내렸다(2026-11-26, App Store Connect, 대표 결정). 앱은 `displayPrice`만 보여 줘 업데이트 없이 반영된다.
- **오퍼 코드**: `unlock`에 무료 오퍼 "Friends and testers"와 직접 정한 코드 1개(500명, 기한 없음)를 만들었다(release.md). 만든 직후 등록은 "구입할 수 없음"이었다(반영까지 최대 1시간). 다시 시도한 결과는 아직 모른다.
- **마켓 사진 속도**(2026-11-26): 서버는 사진을 Cloudflare 캐시에서 내준다(배포함). 앱은 받은 사진을 기기에 남긴다(`PhotoShelf`, 다음 빌드부터).
- **테스트**(2026-11-27, 빌드 26 코드): 단위 821개 통과. UI 전체 34개 통과·9개 건너뜀·2개 실패(Blend 미리보기 전 코드, 부하 중), 최종 코드로 실패한 두 묶음 10개를 다시 돌려 모두 통과. 서버는 바꾸지 않아 돌리지 않았다(마지막: 53개 통과).
- **TestFlight**: 마지막 빌드는 1.0.1(27). 기록은 [release.md](release.md) "TestFlight 기록".
- **대표 아이폰 18 Pro Max**(00008160-000E195A1140000A): 2026-11-27 아침에 Release 빌드를 직접 설치했다(Blend width 미리보기 전 코드). TestFlight 26을 받으면 최신이 된다.

**서버** (`https://market.bokkiyaw.com`, 마지막 배포 버전 c05fedc5-461d-4a46-95f4-f2eca99b8c2f(2026-11-28, 전체 리뷰: 숨김·신고·삭제 순서·Apple 네트워크 오류 busy; 그 전 3d39ad7e는 마켓 사진 엣지 캐시; 그 전 6159e141은 App Attest 기록 전용, workers.dev 끔), D1 마이그레이션 0006까지, 비밀값 `AVATAR_KEY`·`ATTEST_KEY` 설정됨)
- 포인트: 좋아요·받기는 쌍마다 10점, 하루 1000점까지.
- Get 가격: BOKKI(staff) 룩은 0, 그 밖은 200포인트이고 만든 사람에게 100이 간다. 다시 받기는 무료.
- `/v1/me`에 포인트 내역(최근 100줄)이 붙는다. 무료 룩 11개는 포인트로 열 수 없다.
- 공식 계정 `BOKKI`가 룩 3개(Busan·Incheon·Daegu)를 올려 두었다. 토큰은 `~/.bokki-filter-market-official-token`에 있고, 내용은 출력하지 않는다.
- `ASC_*` 비밀값 3개는 이름이 등록돼 있다(2026-11-25, 값이 맞는지는 등록 요청으로 확인하지 않음). 관리 주소의 Access와 HTTPS 전환은 동작한다. Rate limiting은 확인하지 못했다.

**스토어**
- 18개 언어 문구(`store/l10n`, `Scripts/testflight/listing_upload.py`), 상품 이름, 스크린샷(iPhone 6.7" 9장·iPad 8장·Duo 3장, `Scripts/store_shots.py`·`testflight/screenshots_upload.py`), 미리보기 영상(`testflight/preview_upload.py`, Duo 제외)이 올라간 채 심사를 통과했다. 이미지 원본 `store/shots-*`는 git에서 뺐다.
- 판매 중인 버전의 스크린샷·설명은 새 버전을 만들어야 바꿀 수 있다(프로모션 문구 제외).

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- Filter 제품·지원·개인정보 페이지가 배포돼 있다(2026-11-23, d48bb13). 제품 페이지에는 아직 "Coming to the App Store"가 남아 있어 App Store 링크(`https://apps.apple.com/app/id6835251448`)로 바꿔야 한다.
- **2026-11-28 개인정보 방침 배포**: Filter 방침에 프로젝트·Autosave 사본, 마켓 사진 캐시, App Attest를 넣었다(시행일 2026-11-28). 사이트 커밋 `53f299b`(배포돼 있던 Plan 커밋 `9a0093d` 위, `origin/main`에 푸시, Pages 096a2237. 작업용 워크트리와 브랜치 `filter-privacy-101`은 2026-11-28에 정리함).
- 그 저장소의 로컬 `main`은 원격과 갈라져 있었다(2026-11-23). 배포 전에는 Pages의 마지막 production 커밋을 확인하고(`wrangler pages deployment list`) 그 커밋을 포함한 깨끗한 커밋에서 올린다. 2026-11-28에 `origin/main`을 배포 커밋 `53f299b`까지 푸시했다. 실제 사이트 배포는 대표 승인 후.

**기기·디스크**
- 외장 볼륨 `/Volumes/BOKKIFilterWork`는 붙어 있고 빌드 잠금은 없다(2026-11-25).
- 시뮬레이터: 평소엔 BOKKI-Filter-Test만. 스토어 촬영용으로 BOKKI-Filter-iPad13, BOKKI-Filter-Duo(iOS 27.1, 2026-11-23 대표 승인으로 만듦, 남겨 둠)가 있다.

## 바로 할 수 있는 일 (추천 순)

1. 출시 직후 확인: Cloudflare Rate limiting·Access 허용 대상, 마켓 동작, 홈페이지의 App Store 링크.
2. 심사 대기 중인 1.0.1(27)을 [todo.md](todo.md) 5.2대로 실기기에서 본다.
3. todo.md 3의 마켓 작업: App Attest 켜기, 기기 내 민감 사진 검사(`SensitiveContentAnalysis`).
