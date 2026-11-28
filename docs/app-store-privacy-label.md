# App Store Connect: 개인정보 라벨과 심사 메모 (Filter Market 빌드용, 2026-11-28)

> **언제**: `BOKKI_MARKET_URL`을 넣은 첫 빌드를 심사에 내기 전. 그 빌드가 아닌 지금 올라간 빌드까지는 "데이터를 수집하지 않음" 그대로 둔다. 앱 개인정보(App Privacy)는 앱 버전과 별개로 App Store Connect > 앱 > **앱 개인정보**에서 고치고 **게시**를 눌러야 반영된다. 웹 방침(https://bokkiyaw.com/privacy/filter/)은 2026-11-20 배포 끝. `PrivacyInfo.xcprivacy`는 같은 다섯 가지다. **Device ID는 2026-11-28 대표 결정으로 더했다**: App Store Connect에도 2026-11-28에 넣어 게시했다(게시 뒤 화면에서 다섯 가지, 모두 앱 기능·신원에 연결·추적 없음 확인). 제출한 1.0.1(27)의 파일에는 네 가지만 있다(다음 빌드부터 다섯 가지).

## 1. 설문 답

**"이 앱에서 데이터를 수집합니까?"** → **예**

아래 다섯 가지만 고른다. 다섯 가지 모두 같은 답이다: **사용자에게 연결됨: 예 / 추적에 사용: 아니오 / 목적: 앱 기능(App Functionality) 하나만.**

| App Store Connect의 분류 | 항목 | 우리가 보내는 것 | 서버에 있는 곳 |
|---|---|---|---|
| 식별자 (Identifiers) | **사용자 ID (User ID)** | 마켓 계정의 무작위 ID, 토큰(해시만 보관), 닉네임(화면 이름). 닉네임은 Apple 정의의 "화면 이름·핸들"이라 이 항목이다 | `accounts` |
| 식별자 (Identifiers) | **기기 ID (Device ID)** | App Attest 키 식별자·공개키·카운터(앱이 기기에서 만든 키. 광고 ID는 아니다) | `attest_keys` |
| 사용자 콘텐츠 (User Content) | **사진 또는 비디오 (Photos or Videos)** | 공유한 룩의 미리보기 사진 2장과 프로필 사진(고른 경우, 512px 정사각형). 모두 메타데이터 없이 새로 만든 사본이고, 프로필 사진은 서버 키로 암호화해 둔다 | R2 `bokki-market-photos` |
| 사용자 콘텐츠 | **기타 사용자 콘텐츠 (Other User Content)** | 공유한 룩(도시 이름, 색·효과 설정, 기본 룩), 좋아요, 받아 간 기록, 신고, 차단, 포인트, 등록 요청(고른 이름·국가) | `filters`, `likes`, `uses`, `reports`, `blocks`, `points`, `registrations` |
| 구매 (Purchases) | **구매 내역 (Purchase History)** | 잠금 해제 구매의 거래 번호(서명된 구매 기록을 보내 서버가 Apple에 확인, 결제 정보는 받지 않음) | `accounts.paid_transaction` |

**고르지 않는 것**과 이유:

- 연락처 정보(이름·이메일·전화): 받지 않는다. 로그인이 없다.
- 위치(정확한·대략적): 위치 서비스를 쓰지 않는다. 나라는 사용자가 목록에서 고르는 프로필 항목이다. **[결정]** 심사에서 "대략적인 위치"를 요구하면 그때 추가하고, 추가해도 연결됨·추적 아님·앱 기능으로 답한다.
- 진단·사용 데이터·광고 ID: 앱에 분석·충돌 보고·광고 SDK가 없다. 우리 서버는 요청 로그를 분석에 쓰지 않는다.
- 사진 보관함의 다른 사진: 마켓에 보내지 않는다(고른 사진 1장에서 만든 미리보기 2장만).
- 건강, 금융, 연락처, 검색 기록, 민감 정보: 해당 없음.

**제3자 파트너**: 마켓 서버는 Cloudflare가 우리를 대신해 처리하는 호스팅이다. 광고·분석 제3자가 아니므로 "추적"에 해당하지 않고 따로 적을 것이 없다. 방침 페이지에는 서비스 제공업체로 밝혔다.

## 2. 같이 바꿀 것

- **개인정보 처리방침 URL**: https://bokkiyaw.com/privacy/filter/ (그대로).
- **연령 등급 설문(2026-11-23 API로 입력 완료)**: 사용자 생성 콘텐츠(마켓에서 사람들이 공유한 룩·사진을 봄)가 있다고 답한다. 메시지·채팅·웹 접근은 없다. 등급이 올라가면 그대로 받는다. 어린이 카테고리 아님.
- **수출 규정**: `ITSAppUsesNonExemptEncryption = NO` 그대로(표준 HTTPS만 쓴다).
- **빌드의 `PrivacyInfo.xcprivacy`**: 다섯 가지가 들어 있다. 라벨과 다르게 하면 업로드 때 경고가 나므로 같게 유지한다.

## 3. 심사 메모에 덧붙일 글(영어, 그대로 붙여 넣기)

```text
Filter Market (new in this build)
BOKKI Filter now has an optional Filter Market where people share looks they tuned and use looks others shared. Nothing is required to use the rest of the app, and there is no sign-in: the app creates an anonymous account (random ID, optional nickname, country) the first time the Filter Market is used (like, get or share); nothing is asked when the app opens, and the nickname and country can be set in Profile (the person button at the top right, or the gear options sheet). No demo account is needed.

User-generated content (Guideline 1.2):
- Shared looks come with two small preview photos made from the sharer's own photo. The photos are re-created from pixels (no EXIF or location). Before anyone can share, they accept the market rules, which forbid nudity, hate, harassment and photos of people who have not agreed.
- Reporting: every look has a "…" menu with Report (reasons: hateful or offensive, sexual, shows someone without consent, spam, other).
- Profile photos (optional): a person may pick one photo for their market profile; it is cropped and re-encoded on the device (no metadata) and shown next to their nickname. The same "…" menu has Report Profile Photo; three reports hide it, and the admin page lists every new profile photo.
- Blocking: the same menu has Block <nickname>. Blocked people disappear from every list, on every device of that account.
- A look reported by three accounts that are at least a day old and have accepted the rules is hidden automatically; the market operator has an admin page that lists every newly shared look with its photos and every report, and can hide a look or ban an account.
- Contact: support@bokkiyaw.com, shown on the market screen.
- A person can delete their account and everything they shared from the market's account screen ("Delete my account").

Points (Guideline 3.1.1):
- Points are earned only when other people like or get a look you shared (10 points each per person, at most 1000 a day). They can't be bought, sold, gifted or exchanged for money, and have no use outside the app.
- Getting a look shared by another person costs 200 points the first time (100 of them go to the person who shared it); looks shared by the BOKKI team are free, and getting a look again is free. The app asks before spending points.
- Without the unlock, 200 points open one PRO look permanently, as an alternative to the one-time unlock; with the unlock, 200 points submit a look to be registered under a name the person chooses, which we review and may ship in a later update. A request that is turned down gives the points back. No price is shown anywhere in the app for points.
- The unlock itself is still only sold through In-App Purchase.

Network: the app talks to https://market.bokkiyaw.com only when the Filter Market is opened or used; for a person who already has a market account it also refreshes their points when the app opens.
```

## 4. 순서 정리

1. (끝) 웹 방침 배포.
2. 이 문서의 1·2를 App Store Connect에 입력하고 **게시**.
3. (끝) `BOKKI_MARKET_URL`은 1.0(10)부터 Release 빌드에 들어 있다.
4. `ASC_*` 비밀값을 넣고(등록 요청용) 실기기에서 [todo.md](todo.md) 5.2의 마켓 항목 확인.
5. 심사 메모(위 3)를 붙여 제출.
