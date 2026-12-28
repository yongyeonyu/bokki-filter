# 커뮤니티 필터 설계

> 2026-12-23 · Chart 파일 가져오기는 기기에 보관하는 개인 룩이다. 이 동작으로 마켓에 게시되거나 포인트가 발생하지 않는다. 마켓 계정과 BYOA 등록은 독립적으로 관리한다.

2026-11-20 (갱신 2026-12-10: 필터 링크·App Attest 상태, 계정을 지운 사람의 룩 결정 반영). 사용자가 만든 필터를 올리고, 순위를 보고, 내려받고, 포인트를 모아 보상을 받는 기능의 설계. 앱 쪽 구조는 [architecture.md](architecture.md), 운영·배포는 [release.md](release.md).

## 한눈에

```
앱 (iOS)                                Cloudflare
┌───────────────────────────┐  HTTPS   ┌──────────────────────────────────┐
│ CommunityClient (actor)    │ ───────▶ │ Worker  server/src/index.js       │
│  - 계정 토큰: 키체인        │          │  ├─ /v1/*   앱 API                 │
│ NameRules  (닉네임·욕 검사) │          │  ├─ /admin  관리 웹페이지(토큰)     │
│ CityNames  (도시 이름·제안) │          │  └─ 같은 NameRules·도시 목록으로 재검사│
│ CustomAllowance (무료 2개)  │          │ D1   계정·필터·좋아요·포인트·요청     │
│ Community 화면들            │          │ R2   미리보기 사진(메타데이터 제거)   │
└───────────────────────────┘          └──────────────────────────────────┘
        ▲                                          │ 승인된 등록 요청
        │ 다음 업데이트에 번들                       ▼
 BOKKIFilter/Resources/UserFilters.json ◀── Scripts/community_pull.py
```

- 규칙 데이터는 한 곳: `Shared/name-rules.json`(욕·예약어), `Shared/cities.json`(GeoNames 도시). 앱은 리소스로, 서버는 import로 같은 파일을 씁니다. 앱 검사는 편의, 서버 검사가 최종입니다.
- 필터 엔진은 그대로입니다. 올라가는 것은 "기준 룩 id + 레시피 + 빛 효과"(사용자 레시피, `setUserRecipe`)이고 큐브·엔진 코드는 오가지 않습니다.

## 계정과 닉네임

- 계정은 익명입니다. 처음 커뮤니티 기능을 쓸 때 `POST /v1/accounts`로 만들고, 서버가 준 32바이트 토큰을 키체인에 둡니다. 서버는 토큰의 SHA-256만 저장합니다. 이메일·이름·기기 식별자는 받지 않습니다.
- 올리기·좋아요·신고 전에 닉네임과 이용 약관(불쾌한 콘텐츠 무관용, 지침 1.2) 동의가 필요합니다.
- 닉네임 규칙(`NameRules.nickname`):
  - 3~16자. 영문 대소문자·숫자·`_`·`.`만(ASCII). 첫 글자는 영문.
  - `_`·`.`은 연속하거나 끝에 올 수 없습니다.
  - 대소문자를 가리지 않고 고유합니다(서버의 `nickname_key` = 소문자).
  - 예약어(admin, bokki, official, support, moderator, apple 등)와 욕은 금지합니다. 예약어는 일부로 포함돼도 금지합니다(`bokki_official`).
  - 영어 외 문자를 막으므로 태국어 결합 문자, 제로폭 문자, 오른쪽→왼쪽 문자가 텍스트 칸을 뚫는 일이 없습니다.
- 계정 지우기(`DELETE /v1/me`, 지침 5.1.1(v)): 내 필터·사진·좋아요·포인트·차단을 모두 지웁니다. 남의 포인트 기록에 남은 내 id(`만든 사람:누른 사람`, `필터:산 사람`)와 내 필터 id는 한 batch 안에서 `deleted-<무작위>`로 바꿉니다. 행마다 무작위라 `UNIQUE(kind, ref)`가 깨지지 않고, 판매 기록은 필터 id를 남겨 만든 사람의 내역에 룩 이름이 계속 보입니다. D1을 먼저 지우고 R2 사진은 그 뒤에 지웁니다(사진 지우기가 실패해도 D1 확인에서 404라 나가지 않음).

## 필터 이름 = 닉네임 + 도시

사용자가 만든 필터를 올리는 곳의 이름은 **Filter Market**입니다.

- 올릴 때 이름은 직접 쓰지 않고 도시 목록에서 고릅니다. 보이는 이름은 `🇰🇷 U_MO_C · Daegu`입니다. 닉네임 앞의 국기는 계정의 나라입니다.
- 처음 설치하고 첫 화면이 뜨기 전에 나라와 닉네임을 묻는 한 장짜리 화면이 나옵니다(2026-11-20 대표 결정).
  - 나라는 기기 지역으로 미리 골라 둡니다.
  - 닉네임은 비워 둘 수 있습니다. 그러면 서버가 기본 닉네임을 줍니다. 형식은 형용사 + 동물 + 숫자 3자리(`CalmOtter482`)로, 규칙을 지키고 고유합니다.
  - 인터넷이 없으면 고른 값만 기기에 두고, 처음 연결될 때 계정을 만듭니다.
  - 앱 사용을 막지 않습니다. "Skip"을 눌러도 나라는 기기 지역, 닉네임은 기본값으로 정해집니다(지침 5.1.1: 핵심 기능에 가입을 강요하지 않음).
  - 이메일·이름 같은 개인정보는 받지 않습니다.
- Filter Market에 올릴 때도 닉네임과 나라를 바꿀 수 있습니다. 바꾸면 계정의 값이 바뀝니다.
- 도시 목록은 GeoNames `cities15000`(CC BY 4.0) 가운데 인구 10만 이상인 6,188곳이며, 200KB입니다(`Scripts/make_cities.py`). 앱에 출처를 표시합니다(About).
- 고를 수 있는 도시(`CityNames.choices`, 2026-11-20 대표 결정):
  - 기준 룩 나라에서 앱에 아직 룩이 없는 도시만, 인구순으로 고릅니다. 2026-12-28 개발본은 Busan을 포함한 번들 룩을 제외해 서울 기준으로 Incheon, Daegu, Daejeon 순입니다.
  - Original에서 시작했다면(기준 룩 없음) 계정 나라의 도시에서 고릅니다.
- 고유성:
  - 같은 도시는 여러 사람이 만들 수 있습니다. 홍길동의 Daegu와 김갑수의 Daegu가 함께 있을 수 있습니다.
  - 한 사람이 같은 도시를 두 번 만들 수는 없습니다. 앱에서는 내 커스텀 룩 이름과 겹치는 도시를 목록에서 뺍니다. 서버에서는 `(account_id, city_id)`에 고유 제약을 둡니다.
- 앱 안의 커스텀 룩 이름도 도시만 됩니다(2026-11-20 대표 결정).
  - 색 편집에서 처음 바꾸면, 고를 수 있는 첫 도시로 만들어집니다(서울 기준 → "Incheon").
  - "Save as"는 도시 고르기입니다.
  - 고를 도시가 남지 않으면 안내합니다: "Every city in this country is taken. Remove one to make another."
  - 내려받은 필터(`U_MO_C · Daegu`)는 내 이름과 따로 셉니다. 남의 Daegu를 받아도 내 Daegu를 만들 수 있습니다.
  - 자유 이름은 승인된 정식 등록 필터만 가집니다(아래).

## 이름의 세 종류와 워터마크

| 룩 | 보이는 이름 | 워터마크(무료 저장) |
|---|---|---|
| 내 커스텀 | 도시 (`Daegu`) | `Daegu` |
| 내려받은 필터 | 만든 사람 + 도시 (`U_MO_C · Daegu`) | `U_MO_C · Daegu` |
| 정식 등록(User filters) | 요청한 이름만, 사용자 이름 없음 (`화랑이`) | (무료 룩이라 워터마크 없음) |

- 워터마크는 지금의 BOKKI Filter 표시 옆에 룩 이름을 함께 넣습니다. 이름은 `WatermarkText`(순수 함수)로 만듭니다.

## 욕·비속어 필터 (`NameRules.isClean`)

1. 정규화: 소문자 → 리트 문자 풀기(`0→o 1→i 3→e 4→a 5→s 7→t @→a $→s !→i`) → `_` `.` 숫자 사이 구분자 제거 → 같은 글자를 금지어보다 많이 반복해도 그 단어로 본다("jerrrkoff"는 jerkoff, 단어에 두 번 있는 글자를 한 번 쓴 것은 다른 단어). 이 늘여 쓴 철자는 한 낱말 안에서만 찾는다: 띄어쓰기를 사이에 두고 만난 글자("Bamboo Observatory", "Beef Fennel")는 늘여 쓴 것이 아니다. 늘여 쓴 `allow` 단어 안의 일치("Shiiitake", "Therapisst")는 봐준다. 평범하게 쓴 금지어는 전과 같이 띄어 써도 막는다("Jerk off"). 악센트를 단 접기 글자(ǿ, ł́)도 악센트를 뗀 뒤 다시 접는다.
2. 비교:
   - LDNOOBW 목록(CC BY 4.0)의 영어 단어는 부분 일치로 막습니다. 짧은 단어(3자 이하)는 단어 경계가 맞을 때만 막습니다.
   - 영어 외 언어의 원문 단어는 영어만 허용하므로 들어올 수 없습니다. 대신 로마자로 쓴 욕은 직접 만든 목록으로 부분 일치로 막습니다.
     - 한국어: sibal, ssibal, shibal, gaesaekki, byeongsin, jiral 등
     - 일본어: kusoyaro, baka(경계 일치)
     - 중국어: caonima, shabi
     - 스페인어·포르투갈어·프랑스어 등은 LDNOOBW에 이미 라틴 문자 단어로 들어 있습니다.
3. 오탐이 나는 단어(Scunthorpe 문제)는 `allow` 목록에 둡니다(예: `scunthorpe`, `assam`, `cassandra`, `shitake`).

## 무료와 PRO

| | 무료 | PRO |
|---|---|---|
| 커스텀 룩 | 내려받은 것 1개(만들기·편집은 PRO), 저장하면 워터마크 | 무제한 |
| 색 편집기 | 만든 칸이 비었거나 내가 만든 룩일 때 열림 | 무제한 |
| 올리기·좋아요·내려받기 | 됨(내려받기는 받은 칸 1개 한도에 셈) | 됨 |
| 포인트 쓰기 | 200 points → PRO 도시 룩 1개 영구 열기 | 200 points → 정식 등록 요청 |

- 판정은 순수 함수 `CustomAllowance`(만든 수·받은 수·PRO 여부 → 허용·안내 문구)로 빼서 시험합니다.
- 포인트로 연 룩은 `ProLooks.isPro`와 워터마크 판정에서 무료 룩처럼 다룹니다. 서버 기록이 원본이고, 앱은 `GET /v1/me`로 되살립니다(다른 기기·재설치).
- 가격은 앱·서버 어디에도 숫자로 쓰지 않습니다. 포인트는 돈이 아닙니다: 사거나 현금으로 바꿀 수 없고, 앱 안에서만 씁니다.

## 포인트

- 남의 계정이 내 필터를 처음 좋아요하면 +10(만든 사람과 누른 사람 한 쌍마다). 내려받기 +10은 무료로 받는 룩(BOKKI 팀 룩)만입니다. 남의 룩은 처음 Get할 때 200 points이고, 만든 사람이 100 points를 받습니다(`sale`, 2026-11-21 대표). 같은 계정의 두 번째 기록·취소 후 다시 누르기·자기 필터는 세지 않습니다.
- 부정 방지:
  - 계정당 하루 적립 상한은 1000점(100번)입니다.
  - 생긴 지 24시간이 안 된 계정의 행동은 "대기"로 쌓았다가 24시간 뒤에 반영합니다.
  - 계정 만들기는 IP당 하루 5개까지입니다(IP는 하루 단위 솔트로 해시해 두고 원문은 남기지 않습니다). 만들어진 계정만 셉니다: 나라·닉네임 검사, 이미 있는 닉네임(409)은 먼저 답하고 세지 않으며, 한도를 넘은 요청은 App Attest 증명을 쓰지 않고 429입니다. 동시에 여러 개가 들어와 한도를 넘으면 넘은 계정은 지우고 429입니다.
  - 관리 페이지에 적립이 몰린 필터를 보여 줍니다.
- 잔액은 원장(`points` 테이블)의 합입니다. 쓰기는 한 트랜잭션에서 잔액을 확인하고 음수 행을 넣습니다(D1 `batch`).

## 정식 등록 요청 (PRO)

```
PRO 사용자: 내 필터 + 원하는 이름(아무 언어, 1~20 글자) + 나라 → 200 points 차감
   └─ pending ──관리자──▶ approved ──community_pull.py──▶ shipped(앱 버전 기록)
          │                   
          ├─▶ needs_rename(관리자 메모) ──사용자가 새 이름──▶ pending (추가 차감 없음)
          └─▶ rejected(메모) → 200 points 돌려줌
```

- 등록 요청에는 나라를 고릅니다(ISO 3166 두 글자). 기본값은 기기 지역입니다. 승인된 룩은 그 나라 국기를 답니다(`UserFilters.json`의 `country`).
- 내려받은 룩의 칩·이름 줄·레이어 미리보기에는 만든 사람 계정의 나라 국기를 답니다(2026-11-29, `UserLooks.flag(forLook:)`; 받을 때 `creator.country`를 저장. 그 전에 받은 룩은 국기 없음).
- 관리 페이지의 등록 요청 카드는 그 룩이 마켓에서 숨겨져 있거나 신고가 있으면 빨간 한 줄로 알립니다(숨김이면 Reported에서 다시 보이게 한 뒤 승인).
- 등록 이름(`NameRules.registrationName`)은 언어를 가리지 않습니다(2026-11-20 대표 결정). 화면을 뚫는 글자만 막습니다:
  - 1~20 글자(문자소 단위).
  - 제어 문자, 제로폭 문자, 방향 바꾸기 문자(U+200B–U+200F, U+202A–U+202E, U+2066–U+2069), 변형 선택자 남용을 막습니다.
  - 한 글자에 붙는 결합 부호는 2개까지만 허용합니다. 그래서 태국어·한글 조합은 되고, 자고(Zalgo) 문자는 안 됩니다.
  - 이모지는 금지합니다.
  - 라틴 문자 부분은 욕 검사를 합니다.
  - 나머지 언어는 관리자가 보고, 이상하면 재등록을 요청합니다.
- PRO 확인: 앱이 StoreKit `Transaction`의 서명된 JWS를 보내면, 서버는 App Store Server API로 거래를 확인합니다. 키는 `wrangler secret`에 두고 코드·저장소에는 두지 않습니다. 확인할 수 없으면 요청을 받지 않습니다(fail closed).
- 반영(2026-12-01 구현):
  1. `python3 Scripts/community_pull.py`가 `GET /v1/admin/approved`를 받아 새 항목을 `BOKKIFilter/Resources/UserFilters.json`에 더합니다: 등록 id, 등록 이름, 나라, 기준 룩, 레시피(마감 포함, 빛 효과는 뺌), `since`(처음 실리는 앱 버전, 기본 `project.yml`의 MARKETING_VERSION). 만든 사람 닉네임은 앱에 넣지 않습니다(보이지 않고, 계정을 지운 사람의 룩도 같은 모양으로 다루려고. 그 룩의 이름은 아래 3의 `--rename`). 이미 있는 항목은 그대로 두어 파일은 늘기만 합니다. 앱과 같은 규칙(대략)을 먼저 보고 어긋난 항목은 빼고 알립니다. `--check`는 파일만 검사, `--dry-run`은 쓰지 않음, `--from FILE`은 저장해 둔 승인 목록 JSON으로.
  2. 관리 API 앞에는 Cloudflare Access가 있어 스크립트는 서비스 토큰이 필요합니다(`CF_ACCESS_CLIENT_ID`·`CF_ACCESS_CLIENT_SECRET` 또는 `~/.bokki-filter-market-access` 두 줄). 관리 토큰은 `~/.bokki-filter-market-admin-token`에서 읽고 출력하지 않습니다. JSON이 아닌 답(Access 로그인 화면)이면 그렇게 알리고 멈춥니다.
  3. 앱은 이것을 "User filters" 그룹으로 모두에게 무료로 보여 줍니다(`CommunityLooks`, [architecture.md](architecture.md)). 레시피는 마켓에서 받은 룩과 같은 `sanitized` 검사를 지나고, 룩은 고칠 수 없으며 편집은 복사본으로 열립니다.
  - 계정을 지운 사람의 승인된 룩(승인 목록에 `creator`가 없음)은 대표가 이름을 새로 지어 다음 업데이트에 넣는다(대표 2026-12-02). 이름을 주기 전에는 스크립트가 빼고 알린다. `python3 Scripts/community_pull.py --rename <등록 id>="새 이름"`으로 그 이름으로 넣고 국기는 없앤다(`country: null`, 앱은 국기 없이 보인다). 다른 룩도 `--rename`으로 이름을 바꿀 수 있고(국기는 그대로), `--no-flag <등록 id>`는 국기만 뺀다. 둘 다 이미 파일에 있는 룩에도 쓰인다. 만든 사람 닉네임은 원래 앱에 넣지 않는다.
  4. 업데이트가 App Store에 나간 뒤 `python3 Scripts/community_pull.py --shipped [--version X]`가 그 버전의 `since` 항목을 `POST /v1/admin/shipped`로 보내 `shipped`와 버전을 기록합니다.

## 관리 웹페이지 (`/admin`)

- Worker가 직접 내주는 한 장짜리 HTML입니다. `ADMIN_TOKEN`(wrangler secret)을 넣어야 열리고, 토큰은 그 탭의 sessionStorage에만 둡니다. 모든 관리 API는 `Authorization: Bearer`를 상수 시간으로 비교합니다.
- 탭:
  - Requests: 대기 중 요청과 미리보기, 레시피 JSON을 보여 줍니다. 승인·재등록 요청(메모)·거절을 합니다.
  - Reported: 신고된 필터를 보여 줍니다. 숨기기·되살리기·계정 정지를 합니다.
  - Points: 적립 상위를 봅니다.
- 실제 사진 테스트: 요청 필터는 공개 상태 그대로라 앱에서 내려받아 써 볼 수 있습니다. 숨긴 필터는 디버그 빌드의 `-BokkiCommunityAdmin` 인자(관리 토큰은 앱에 넣지 않고, 필터 id로 직접 받는 길만 엶)로 엽니다.

## 신고와 숨김 (지침 1.2)

- 모든 필터에 Report(사유 선택)와 Block user(그 사람 필터를 내 목록에서 숨김, 계정 id로 서버 `blocks`에 저장해 다른 기기에서도 유지)가 있습니다. 해제는 프로필 시트의 "Blocked creators" 목록에서 Unblock으로 합니다(2026-12-02).
- 서로 다른 계정 3명이 신고하면 자동으로 숨기고, 관리자가 확인합니다. 숨긴 필터는 목록·순위·내려받기에서 빠집니다.
- 내가 신고한 룩은 목록·만든 사람 페이지를 다시 불러와도 나에게는 빠지고, 내가 신고한 프로필 사진은 나에게 사람 기호로 보입니다(차단처럼 서버에서 거름).
- 관리자가 "Show again"을 누르면 그 룩(프로필 사진)의 신고 기록을 지우고 신고 수를 0으로 합니다. 다시 숨기려면 새 신고 3개가 필요합니다(스키마 변경 없음). 그래서 그 전에 신고한 사람에게도 다시 보입니다.
- 숨긴 룩(신고·관리자)은 등록 요청을 받지 않고(409 `hidden`), 대기 중 요청도 숨김이 풀릴 때까지 승인되지 않습니다(409 `hidden`). 관리 요청 목록에 `hidden`과 `reports`가 함께 옵니다.
- 내 필터는 언제든 지울 수 있습니다(사진도 R2에서 지움).
- 지원 연락처는 앱과 웹사이트에 공개합니다.

## 미리보기 사진

- 사용자가 고른 자기 사진에 필터를 입힌 것과 원본, 두 장을 긴 변 1080px JPEG로 올립니다.
- `CGImage`에서 새로 인코딩해 EXIF·GPS·XMP를 모두 뺍니다.
- 서버는 JPEG 시그니처, 크기 상한(각 600KB), 픽셀 크기(긴 변 ≤ 1080)를 다시 확인합니다.
- R2 키는 무작위 id입니다. 목록 응답에는 Worker를 거치는 URL만 줍니다(숨긴 필터의 사진은 내주지 않음).
- 사진 응답(2026-11-26): Worker가 매번 D1에서 필터가 보이는지 확인한 뒤, Cloudflare 캐시(`caches.default`, 7일, 키 `/__photo/{id}/{which}.jpg`)에 있으면 그것을, 없으면 R2에서 읽어 캐시에 넣고 보냅니다(`x-photo-cache: hit/miss`, 앱에는 `max-age=86400`). 사진은 id마다 바뀌지 않아 낡을 일이 없고, 숨기거나 지운 필터는 D1 확인에서 먼저 404라 캐시에 남은 사본도 나가지 않습니다. 앱은 받은 사진을 기기에도 남깁니다([architecture.md](architecture.md) 마켓).

- 백업(2026-12-04 대표): 미리보기 사진과 암호화한 프로필 사진은 다른 지역의 두 번째 R2 버킷 `bokki-market-photos-backup-wnam`(WNAM, 원본 `bokki-market-photos`는 APAC)에도 씁니다(`withPhotoBackup`, 바인딩 `PHOTOS_BACKUP`). 지울 때는 두 곳을 같이 지워 백업이 지운 사진을 남기지 않습니다(개인정보 방침 변경 없음). 원본에서 사진이 없어지면 백업에서 읽어 보내고, 오류 줄을 남겨 오류 알림이 갑니다. 백업 쓰기·지우기 실패는 요청을 실패시키지 않고 오류 줄로 알립니다. 그때 원본 버킷에 표시 파일 `backup-sync/<키>`를 남기고, 15분 cron(`syncPhotoBackup`)이 백업을 원본에 맞춥니다: 원본에 있으면 복사하고, 없으면(지운 사진) 백업에서도 지운 뒤 표시를 지웁니다. 실패하면 표시는 다음 실행까지 남습니다. 그래서 백업에 지운 사진이 남는 것은 길어야 다음 성공한 cron까지입니다. 막는 것: 버킷·파일을 실수로 잃는 것. 못 막는 것: 서버 코드가 잘못 지우는 것. 2026-12-04에 그때까지의 7개(룩 3개의 사진 6장, 프로필 사진 1장)를 복사했습니다(D1에서 키를 뽑아 `wrangler r2 object get/put`). 이름 `bokki-market-photos-backup`은 APAC에 묶여 쓰지 않습니다(R2는 처음 만든 지역을 같은 이름에 계속 씀).

## 프로필 사진 (2026-11-21 대표)

- Profile 화면의 사람 동그라미를 누르면 사진을 고른다(PhotosPicker, 사진 보관함 권한 없음). 앱이 가운데를 정사각형으로 잘라 512px JPEG로 새로 인코딩한다(EXIF·GPS·XMP 없음, 300KB 이하).
- 마켓의 룩 카드(닉네임 옆)와 만든 사람 페이지에 보인다. 공개 범위는 마켓 전체.
- **암호화 저장**: Worker가 비밀값 `AVATAR_KEY`(32바이트, base64)로 AES-GCM 암호화해 R2 `avatars/<계정 id>.bin`에 둔다(IV 12바이트 + 암호문). 추가 데이터로 계정 id와 버전을 묶어, 한 사람의 저장본을 다른 사람 것으로 내줄 수 없다. 보여 줄 때만 Worker가 풀어 `private` 캐시로 보낸다(공유 캐시에 남지 않음). 키가 없으면 기능이 꺼지고 503 `avatarOff`.
- 규칙: 약관 동의·정지 안 된 계정만, 하루 10번까지 바꾸기. 서버가 JPEG·메타데이터 없음·긴 변 512·300KB를 다시 확인한다. 새 사진은 새 주소(`?v=버전`)라 예전 사진이 남지 않는다.
- 신고: 룩 카드 "…" 메뉴의 Report Profile Photo. 룩과 같은 규칙으로 하루 넘은·약관 동의한 계정 3명이면 자동 숨김. 숨긴 사진은 본인에게만 보이고(`avatarHidden`), 새 사진을 올리면 다시 보인다. 관리 페이지 "Profile photos" 탭에서 최근 50개와 신고된 것을 보고 숨김·다시 보이기·삭제·정지.
- 사진 지우기(Remove Photo)와 계정 지우기는 저장본도 지운다.

## API (v1)

| 메서드 | 경로 | 내용 |
|---|---|---|
| POST | /v1/accounts | 계정 만들기 → `{id, token}` |
| GET | /v1/me | 닉네임, 포인트(확정·대기), 연 룩, 내 필터, 내 요청 |
| PUT | /v1/me | 닉네임·나라 바꾸기, 약관 동의 `{nickname?, country?, acceptTerms?}` → /v1/me와 같은 응답 |
| DELETE | /v1/me | 계정과 모든 데이터 지우기 |
| PUT/DELETE | /v1/me/avatar | 프로필 사진 올리기(본문 = JPEG)/지우기 → /v1/me와 같은 응답 |
| GET | /v1/creators/:id/avatar | 프로필 사진(풀어서 보냄, 숨김·정지면 404) |
| POST | /v1/creators/:id/avatar/report | 프로필 사진 신고 `{reason}` |
| POST | /v1/me/paid | StoreKit JWS로 구매 확인 `{signedTransaction}`. 확실한 거절은 403 `notPaid`·409 `purchaseUsed`(앱은 이번 실행 동안 같은 구매를 다시 보내지 않음), 애플 연결 실패·키 없음은 503 `busy` |
| POST | /v1/attest/challenge | App Attest 도전값 |
| POST | /v1/me/attest | 있던 계정의 키 증명 |
| GET | /v1/filters?sort=popular\|new&cursor= | 목록(20개씩). popular = 저장한 점수 `score`(아래 "인기순") |
| GET | /v1/filters/:id | 한 개(레시피는 무료 룩만, 값 있는 룩은 Get으로) |
| GET | /v1/filters/:id/photo/:which | after/before 사진 |
| POST | /v1/filters | 올리기(multipart: meta JSON + after.jpg + before.jpg) |
| DELETE | /v1/filters/:id | 내 필터 지우기 |
| PUT/DELETE | /v1/filters/:id/like | 좋아요/취소 |
| POST | /v1/filters/:id/use | Get: 레시피를 받음. 남의 룩은 처음 한 번 200 points(만든 사람 100) |
| POST | /v1/filters/:id/report | 신고 `{reason}` |
| GET | /v1/creators/:id | 만든 사람 페이지(보이는 룩 60개까지) |
| PUT/DELETE | /v1/blocks/:id | 차단/해제(서버에 저장, `GET /v1/me`의 `blocked`와 지금 이름·나라를 단 `blockedCreators`) |
| POST | /v1/unlocks | 무료: 200 points로 PRO 룩 열기 `{lookId}` |
| POST | /v1/registrations | PRO: 등록 요청 `{filterId, name, country}` |
| PUT | /v1/registrations/:id | 재등록(새 이름) |
| GET | /admin | 관리 페이지 |
| GET/POST | /v1/admin/* | 관리 API(요청·신고·숨김·정지·승인 목록 내보내기·shipped 기록) |

- 모든 입력은 신뢰하지 않습니다:
  - 레시피는 필드별 범위를 검사해 앱과 같은 규칙으로 잘라 냅니다.
  - 기준 룩 id는 앱의 번들 룩 목록과 대조합니다.
  - JSON은 16KB가 상한입니다.
- 올리기는 계정당 하루 10개, 신고는 하루 20개까지입니다.
- 오류는 `{error: "code", message: "English sentence"}` 형식이고, 앱은 그 문구를 그대로 보여 줍니다.
- 애플 App Store Server API 호출이 네트워크 오류로 실패하거나 응답을 못 읽으면 500이 아니라 503 `busy`입니다(`apple.js`의 `network`).
- 인기순(2026-12-04 대표): 점수 = 좋아요 + 받기 + 3 × 최근 7일의 좋아요·받기. 목록마다 세지 않고 `filters.score`(마이그레이션 0007)에 두고 인덱스 `filters_score`로 읽습니다(한 페이지에 약 20행). 좋아요·받기와 그 취소, 계정 지우기는 그 룩의 점수를 바로 다시 셉니다(`recount`). 7일이 지나 낮아지는 점수는 15분마다 도는 cron(`wrangler.toml` `[triggers]`, `rescore`)이 `score != likes + uses`인 룩만 다시 셉니다. 그래서 순위는 최대 15분 늦게 내려갈 수 있습니다. 같은 cron이 지난 하루 한도 행(`limits`)을 지웁니다. 로그인한 사람이 신고한 룩을 거르는 데는 `reports_account` 인덱스를 씁니다. 옛 인덱스 `filters_popular`(likes + uses 순)는 마이그레이션 0008(2026-12-05)에서 지웠습니다.
- 로그와 오류 알림(2026-12-04 대표): `wrangler.toml` `[observability]`로 Workers Logs를 켰습니다. 요청마다 남는 호출 기록(`invocation_logs`)은 껐습니다. 이 기록에는 요청 헤더(계정 토큰, IP)가 들어가기 때문입니다. 그래서 Worker가 직접 쓰는 줄만 남습니다: 500의 `server error: 메서드 경로:`, cron 실패의 `cron failed:`, 외래 키 경쟁, 증명 거절. 경로만 쓰고 쿼리·본문은 쓰지 않습니다. Cloudflare 대시보드 관찰 가능성 → 모니터(베타)의 "Filter Market server error" 모니터가 1분마다 Workers Logs에서 `level = error`이고 `scriptName = bokki-filter-market`인 줄을 세어, 1개 이상이면 support@bokkiyaw.com으로 메일을 보냅니다(같은 알림은 1시간에 한 번).
- 앱의 목록은 세대 번호(`MarketState.generation`)를 가집니다. 정렬을 바꾸거나 당겨서 새로 고치면 페이지를 받는 중이어도 새 목록을 시작하고, 늦게 온 옛 목록의 페이지는 버립니다.

## App Attest (2026-11-25 대표 결정: 기록 후 전환, 증명·서명까지. 서버 2026-11-25 배포, 앱은 1.0.1(2026-12-01 판매)부터. 지금 기록만 `ATTEST_REQUIRED=0`)

### 막는 것과 못 막는 것
- 막는 것: 진짜 앱이 아닌 스크립트가 계정을 만들고 좋아요·받기로 포인트를 만드는 것. 계정 토큰을 빼내 스크립트에 넣어도 포인트가 생기지 않습니다.
- 못 막는 것: 진짜 기기에서 진짜 앱으로 계정을 여러 개 만드는 것. 지금의 IP 한도·24시간 대기·쌍마다 한 번 규칙이 계속 맡습니다. 애플의 위험 지표(receipt, 기기의 최근 30일 키 개수)는 실제 악용이 보이면 2단계로 붙입니다.

### 흐름
1. 도전값: `POST /v1/attest/challenge` → `{challenge}`. 32바이트 난수와 만료(5분)를 `ATTEST_KEY`로 서명한 값이라 D1에 쓰지 않습니다.
2. 키 증명: 앱이 `generateKey` → `attestKey(SHA256(challenge))` 후 보냅니다. 새 계정은 `POST /v1/accounts`의 `attest: {keyId, attestation, challenge}`에, 있던 계정은 `POST /v1/me/attest`에 담습니다. 같은 `keyId`는 한 번만 받으므로 도전값을 다시 써도 소용없습니다. 검증을 통과한 증명은 공개키마다 한 요청만 차지합니다(`limits` 표에 `INSERT OR IGNORE` 한 문장, 도전값 수명의 두 배 동안). 그래서 증명 하나를 여러 계정 만들기에 동시에 보내도 하나만 증명한 계정의 한도를 받습니다.
3. 요청 서명: 포인트가 생기는 좋아요·받기에 헤더 `X-Bokki-Key`, `X-Bokki-Time`, `X-Bokki-Assertion`을 붙입니다. 서명하는 값은 `메서드\n경로\n본문 SHA-256\n토큰 SHA-256\n시각`의 SHA-256입니다. 시각은 ±5분, 카운터는 저장값보다 커야 합니다(조건부 UPDATE 한 문장). 왕복을 늘리지 않으려고 쓰기에는 도전값 대신 시각과 카운터를 씁니다. 앱은 서버 답의 `Date` 헤더로 기기 시계와의 차이를 기억해, 서명 시각을 서버 시각으로 맞춥니다(2026-11-29, `MarketClient.signingTime`; 기기 시계가 틀려도 거절되지 않게). 서버는 바뀌지 않았습니다.
4. 증명이 없거나 틀려도 **요청은 지금처럼 성공**하고, 포인트(`earn`)만 만들지 않습니다. 앱에 새 문구나 컨트롤은 없습니다. 서버가 모르는 키면 응답에 `rekey: true`를 넣고, 앱은 키를 버려 다음 요청 때 새로 만듭니다. 올리기·신고는 포인트가 없어 서명하지 않습니다.
5. 서명 확인(`proven`)은 본문을 요청의 복사본(`request.clone()`)에서 읽어 해시합니다. 그래서 본문이 있는 라우트도 증명 앞뒤 어디서든 자기 본문을 읽을 수 있습니다(2026-12-01). 이미 본문을 읽은 요청으로 부르면 코드 실수라 예외(500)로 드러납니다.
6. 증명 기록은 요청을 실패시키지 않습니다. 키 저장(`attest_keys`)이나 날짜별 수(`attest_stats`) 쓰기가 실패하면 로그만 남깁니다. 키를 못 남긴 계정 만들기·키 증명은 `attested: false`로 성공합니다.

### 서버 검증 (`server/src/attest.js`)
- 인증서는 라이브러리 없이 DER를 읽어 WebCrypto로 확인합니다. 시험용 루트(`ATTEST_TEST_ROOT`)는 `ALLOW_DEV_ATTEST=1`일 때만 씁니다.
- 증명: CBOR `apple-appattest`. 인증서 사슬을 Apple App Attestation 루트(저장소에 넣는 공개 인증서)까지 확인. `nonce = SHA256(authData ‖ SHA256(challenge))`가 인증서 확장 `1.2.840.113635.100.8.2`와 같음. 공개키 SHA-256 = `keyId` = `credentialId`. RP ID = SHA256(`팀ID.com.bokki.filter`). 카운터 0. aaguid는 운영(`appattest` + 0 7개)만, 개발 값은 로컬 `ALLOW_DEV_ATTEST=1`에서만. 문서마다 개발 aaguid 표기가 달라(`appattestdevelop`/`appattestsandbox`) 실기기 값으로 확인합니다.
- 서명: 저장한 공개키로 `SHA256(authenticatorData ‖ clientDataHash)` 확인, RP ID 확인, 카운터 증가.

### 저장 (마이그레이션 0006)
- `attest_keys(key_id PK, account_id → accounts ON DELETE CASCADE, public_key, counter, created_at)`. 계정당 10개까지(iCloud 키체인으로 같은 계정을 여러 기기가 씀). 10개를 넘으면 가장 오래된 키를 지웁니다. 계정을 지우면 함께 지워집니다.
- 경쟁(2026-11-30 속성 테스트): 요청 상태는 읽은 상태일 때만 바뀌고(진 쪽은 409), 좋아요·받기·신고 수는 행을 다시 세며, 지워진 룩·계정과 엇갈린 요청은 404, 거절된 프로필 수정은 아무것도 바꾸지 않는다.
- `attest_stats(day, action, proven, count)`: 날짜별 증명 비율(계정·주소는 남기지 않음). 계정은 만들 때마다, 좋아요·받기는 **새로 생긴 기록이면서 포인트가 생길 수 있는 것**만 셉니다(반복, 자기 룩, 약관 미동의, 포인트로 사는 받기는 제외. 하루 상한·같은 사람 쌍의 중복은 따지지 않음). 관리 페이지 Points 탭과 `GET /v1/admin/attest`.

### 앱
- `keyId`는 계정 토큰과 달리 **동기화하지 않는** 키체인 항목에 둡니다. 키는 재설치·기기 옮기기·백업 복원에서 사라지므로, `serverUnavailable`은 같은 키로 나중에 다시, 그 밖의 오류는 `keyId`를 버리고 새로 만듭니다.
- `DCAppAttestService.isSupported`가 거짓이면(시뮬레이터 등) 증명 없이 보냅니다.
- 증명은 요청을 오래 잡지 않습니다. 애플 호출과 `/v1/attest/challenge`·`/v1/me/attest`를 합쳐 5초(`MarketAttest.timeLimit`)가 지나면 증명 없이 보내고, 실패나 시간 초과 뒤 5분(`retryAfter`)은 다시 시도하지 않습니다. 취소는 실패로 치지 않습니다.
- 있던 계정의 키 증명은 서버가 답한 경우에만 "이번 실행에서 보냈음"으로 기억합니다. 실패·취소한 것은 다시 보내고, `rekey`나 서명 오류로 키를 버리면 기억도 지웁니다.
- 서명 생성과 전송은 `MarketClient` actor에서 순서대로 합니다(카운터가 뒤바뀌지 않게).
- 권한 `com.apple.developer.devicecheck.appattest-environment`를 더하고 App ID에 App Attest를 켭니다. TestFlight·App Store 빌드는 운영 환경을 씁니다.

### 켜는 순서
1. App Store Connect(개발자 사이트)에서 App ID `com.bokki.filter`에 App Attest를 켠다(대표). 켜기 전에는 권한이 든 기기·배포 서명이 실패할 수 있습니다.
2. 비밀값 `ATTEST_KEY`를 넣고 마이그레이션 0006, 서버 배포(2026-11-25 함): `ATTEST_REQUIRED=0`: 검증하고 기록만 합니다. 포인트는 지금처럼.
3. 새 버전 출시(1.0.1, 2026-12-01 판매로 끝). 증명 비율을 관리 페이지에서 봅니다.
4. `ATTEST_REQUIRED=1`: 증명 없는 행동은 포인트 없음. 증명한 계정 만들기는 IP당 하루 30개, 증명 없는 것은 5개 그대로. 언제 켤지는 비율을 보고 대표가 정한다(2026-12-02, [todo.md](todo.md) 1).

시험: `server/test/attest.test.js`에 시험용 루트로 만든 증명·서명(정상, 다른 nonce, 다른 앱 ID, 카운터 재사용, 시각 벗어남, 증명 없음)을 넣습니다. 실제 증명은 실기기에서만 확인할 수 있습니다. 개인정보: 키 식별자와 공개키를 계정에 저장하므로 release.md·개인정보 라벨·웹사이트 방침을 구현 때 같이 확인합니다.

## 포인트와 PRO의 규칙 (2026-11-20 검토 뒤)

- 적립은 "(만든 사람, 누른 사람)" 한 쌍마다 좋아요 10점 + 내려받기 10점까지만(2026-11-20 1점에서 10점으로, 하루 상한 1000점 = 100번). 만든 사람이 필터를 더 올리거나 지웠다 다시 올려도 같은 사람에게서 더 받지 못한다. 약관에 동의하지 않았거나 정지된 계정의 행동은 포인트가 없다. 판매(남이 내 룩을 200점에 받을 때 100점)는 하루 상한 밖이다(2026-11-21 대표 결정: 부계정 악용은 실제로 보이면 그때 막는다).
- 필터마다 열린 등록 요청은 하나(마이그레이션 0004 부분 유일 인덱스; 동시에 두 번 보내도 한 번만 차감, 나머지는 409 `alreadyRequested`). 구매 하나에 계정 3개 제한은 조건부 UPDATE 한 문장. 올리기는 `meta`가 객체여야 하고 본문이 `RULES.maxUpload`를 넘으면 413.
- 포인트로 룩을 열거나 등록 요청을 할 때 차감과 기록은 한 트랜잭션이다(`DB.batch`).
- 커스텀 룩(내려받은 것 포함)은 기준 룩이 PRO면 PRO다. 구매·체험이 없으면 저장은 구매 화면을 거치고, 기준 룩을 포인트로 열었다면 그 위의 룩도 열린다. 기준이 없는(Original) 커스텀 1개는 무료. 마켓 카드는 PRO 기준 룩이면 PRO 표시를 보이고, PRO가 없는 사람의 Get은 안내만 한다.

## 검토 뒤 바뀐 것 (2026-11-20 검토)

- 차단은 계정 id로 서버에 저장된다. 포인트 열기는 PRO 룩만. 구매 하나는 계정 3개, 등록 요청 때 환불 여부를 다시 확인. 승인된 요청은 필터·계정이 지워져도 남는다(닉네임만 지움). 신고 숨김은 24시간 이상 된 계정의 신고만 센다. 자기 필터에는 좋아요를 못 누른다. 계정 삭제는 남의 필터의 좋아요·사용·신고 수를 다시 센다.
- 등록 요청(2026-11-30 리뷰): 포인트 차감과 요청 행은 그 룩이 그 순간에도 있고, 본인 것이고, 숨겨지지 않았을 때만 한 배치로 같이 쓰인다(`spend`의 `ownShownLook`). 요청 도중 룩이 지워지면 404, 숨겨지면 409 `hidden`이고 차감은 없다. 승인 대기 중인 요청의 룩이 없으면 승인은 409 `lookGone`(거절하면 환불). 승인된 뒤 지워진 룩은 전처럼 출시된다. FOREIGN KEY 실패는 404로 답하되 경로와 메시지를 로그에 남긴다.
- 토큰은 iCloud 키체인에 동기화되어 새 기기가 같은 계정을 이어받는다.
- 제작자 페이지, 새 포인트 점은 대표 승인(2026-11-20).

## 필터 링크 (2026-12-01, 보내기·앱 열기 2026-12-02~04)

- 주소: `https://bokkiyaw.com/f/<필터 id>`. 앱은 이 링크를 열면 마켓을 열고 그 룩의 카드(`MarketDetailView`)를 띄웁니다(`FilterLink`, `openFilterLink`).
- 웹사이트(`bokkiyaw-site`, 브랜치 `filter/links`): `site/f/index.html` 한 장이 주소에서 id를 읽어 `GET /v1/filters/:id`와 사진 두 장으로 전후 카드를 그립니다(이름, 만든 사람 국기·닉네임, 좋아요 수, App Store 링크, Smart App Banner). `_redirects`의 `/f/* /f/index.html 200`, 검색 제외(`noindex`). `/.well-known/apple-app-site-association`은 `4FWG8XXYM7.com.bokki.filter`의 `/f/*`이고 `_headers`가 JSON으로 내줍니다.
- 서버: 브라우저가 읽을 수 있게 `GET /v1/filters/:id` 하나에만, 사이트(`bokkiyaw.com`, `www`, `*.bokkiyaw.pages.dev` 미리보기)에만 `Access-Control-Allow-Origin`을 붙입니다(`forSite`; 404도 붙여 카드가 "no longer on the Filter Market"을 말할 수 있게). 다른 API·사진·관리 API는 그대로입니다.
- 보내기: 마켓 카드 … 메뉴의 "Share Link"(대표 승인 2026-12-02, 1.0.3(34)부터). 앱 열기: App ID Associated Domains(포털, 2026-12-02) + 권한 `applinks:bokkiyaw.com`(1.0.3(34)부터). 사이트 카드·AASA와 서버 CORS는 2026-12-02 배포.
- 카카오톡: 카카오톡 안의 브라우저는 유니버설 링크로 앱을 열지 않고 사이트 카드를 연다. 그래서 앱 전용 주소 `bokkifilter://f/<id>`(1.0.3(35)부터, 같은 카드를 엶)를 만들었고, 사이트 카드의 OPEN IN APP 버튼은 사이트 브랜치 `filter/kakao-open`(시험 주소 kakao-test.bokkiyaw.pages.dev)에만 있다. 실제 사이트에는 1.0.3 출시 뒤 대표 승인으로 올린다(옛 앱은 이 주소를 모른다). 확인·결정은 [todo.md](todo.md) 1·3.1.
- 올리기 전 기기 내 민감 사진 검사(`SensitivePhotoCheck`, 1.0.3(34)부터)는 [architecture.md](architecture.md) 마켓 절에 있다. 서버 신고·숨김은 그대로 최종 방어선이다.

## 개인정보 변화

새로 다루는 데이터: 닉네임, 올린 사진 두 장, 익명 계정 id, 좋아요·내려받기·신고 기록, 포인트. 추적이나 광고는 하지 않습니다. 반영할 곳: `PrivacyInfo.xcprivacy`(User ID, Photos or Videos, Other User Content — 앱 기능용, 추적 아님), App Store 개인정보 라벨, release.md, 웹사이트 방침.

## 대표 결정 (2026-11-20)

- 내려받은 남의 필터 자체는 고칠 수 없습니다(2026-11-22 대표). 편집하면 복사본으로 열려, 첫 변경에서 내가 만든 새 필터로 따로 저장됩니다(만든 칸을 씁니다). 받은 원본은 그대로입니다.
- 닉네임은 30일에 한 번 바꿀 수 있습니다. 기본 닉네임에서 처음 바꾸는 것은 바로 됩니다. 서버가 `nickname_changed_at`으로 막습니다.
- Original에서 시작한 커스텀은 계정 나라의 빈 도시에서 고릅니다.
- 포인트: 생긴 지 24시간 안 된 계정의 행동은 대기했다가 반영합니다. 한 사람이 하루에 받는 포인트는 1000점이 상한입니다.
- 정식 등록되면 마켓 원본은 그대로 두고 이름만 등록 이름으로 바꿉니다. `U_MO_C · Daegu`가 `U_MO_C · Hwarang`이 됩니다. 좋아요·내려받기·포인트는 계속 쌓이고, 앱의 User filters에는 `Hwarang`으로 들어갑니다.
- Filter Market 탭은 Popular·New 둘입니다. 나라로 거르는 기능은 없습니다.
- 무료 사용자가 내려받은 필터를 지우면 받은 칸이 다시 빕니다. 내려받기 포인트는 계정마다 처음 한 번만 셉니다.
- 마켓 미리보기 사진에는 워터마크를 넣지 않습니다.

## 구현 메모 (2026-11-20)

- 처음 정한 순서(규칙 데이터 → 서버 → 무료·PRO 한도 → Community 화면 → `community_pull.py`·User filters)는 모두 구현했습니다(서버 첫 배포 2026-11-20, User filters 2026-12-01). 시험 숫자는 [todo.md](todo.md) 4.
- 등록 요청은 구매(`unlock`) 확인이 된 계정만 됩니다. 7일 체험은 해당하지 않습니다. 서버가 App Store Server API로 거래를 확인하고, 확인이 안 되면 막습니다.
- 마켓 올리기는 레시피와 마감(비네팅·블룸·할레이션·종이·로컬 톤·얼굴 빛·스타일, 레시피 JSON의 `finish`)을 담습니다. 라이트·렌즈·필름 효과는 커스텀 룩에서 빠집니다(2026-11-20 대표 결정, 올리기·받기 모두).
- 미리보기 사진은 사용자가 연 자기 사진입니다. 앱 샘플 사진으로는 공유할 수 없습니다(2026-11-20 대표). 공유 시트의 "Choose Photo"로 다른 사진을 고를 수 있고(대표 2026-12-02), 기본은 열린 사진입니다(`EditorModel.sharePhotoSource`: 고른 사진 → 열린 사진(샘플이 아닐 때) → 없음). 고른 사진은 그 공유에만 쓰고 시트가 닫히면 잊습니다.
- 미리보기 JPEG는 앱이 APP0·APP2(ICC)만 남기고 다시 씁니다. ImageIO는 속성을 주지 않아도 EXIF·IPTC 블록을 씁니다.
- 계정 토큰은 iCloud 키체인에 동기화됩니다. 같은 Apple 계정의 기기·재설치에서 같은 계정을 이어받습니다(iCloud 키체인을 끄면 새 계정).

