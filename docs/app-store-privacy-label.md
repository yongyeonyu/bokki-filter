# App Store Connect 개인정보 라벨과 심사 메모

2026-12-27 갱신 · 앱 ID 6835251448 · [Filter 방침](https://bokkiyaw.com/privacy/filter/) · [BYOA 방침](https://bokkiyaw.com/privacy/byoa/)

- 2026-12-26 [미국 App Store 공개 라벨](https://apps.apple.com/us/app/bokki-filter/id6835251448)에는 마켓 5종만 표시된다. 분석 3종은 보이지 않는다. App Store Connect는 로그인 화면으로 이동해 초안과 게시 이력은 확인하지 못했다.
- 내부 1.0.4(41) 배포 IPA에서 PostHog 키와 BYOA 호스트 설정을 확인했다. 실기기 이벤트 수신은 미확인이다. 심사 준비 시 실제 제출본과 아래 분석 3종을 대조하고 게시 상태를 재조회한다.
- BYOA는 내부 41에 포함됐다. 공개 전 등록·요청 ID와 상태, 승인 결과의 실제 전송 범위를 확인한다. 허브 결과 파일의 최대 1시간 다운로드 기간과 연결 해제 시 기록 삭제를 구분한다. Filter의 로컬 원본과 외부 수신자가 보관한 사본은 별도다.

## 1. 설문 답

**"이 앱에서 데이터를 수집합니까?"** → **예**

마켓만 사용하면 앞 5종, PostHog 활성 시에는 총 8종을 검토한다. 마켓의 다섯 가지는 같은 답이다: **사용자에게 연결됨: 예 / 추적에 사용: 아니오 / 목적: 앱 기능(App Functionality) 하나만.** 분석의 세 가지(표 아래 세 줄)는 **사용자에게 연결됨: 아니오 / 추적에 사용: 아니오 / 목적: 분석(Analytics)과 앱 기능(App Functionality)**이다.

| App Store Connect의 분류 | 항목 | 우리가 보내는 것 | 서버에 있는 곳 |
|---|---|---|---|
| 식별자 (Identifiers) | **사용자 ID (User ID)** | 마켓 계정의 무작위 ID, 토큰(해시만 보관), 닉네임(화면 이름). 닉네임은 Apple 정의의 "화면 이름·핸들"이라 이 항목이다 | `accounts` |
| 식별자 (Identifiers) | **기기 ID (Device ID)** | App Attest 키 식별자·공개키·카운터(앱이 기기에서 만든 키. 광고 ID는 아니다) | `attest_keys` |
| 사용자 콘텐츠 (User Content) | **사진 또는 비디오 (Photos or Videos)** | 공유한 룩의 미리보기 사진 2장과 프로필 사진(고른 경우, 512px 정사각형). 모두 메타데이터 없이 새로 만든 사본이고, 프로필 사진은 서버 키로 암호화해 둔다 | R2 `bokki-market-photos` |
| 사용자 콘텐츠 | **기타 사용자 콘텐츠 (Other User Content)** | 공유한 룩(도시 이름, 색·효과 설정, 기본 룩), 좋아요, 받아 간 기록, 신고, 차단, 포인트, 등록 요청(고른 이름·국가) | `filters`, `likes`, `uses`, `reports`, `blocks`, `points`, `registrations` |
| 구매 (Purchases) | **구매 내역 (Purchase History)** | 잠금 해제 구매의 거래 번호(서명된 구매 기록을 보내 서버가 Apple에 확인, 결제 정보는 받지 않음) | `accounts.paid_transaction` |
| 사용 데이터 (Usage Data) | **제품 상호작용 (Product Interaction)** | 분석: 앱 시작, 본 화면, 쓴 기능과 결과(`app_open`·`screen_view`·`feature_used`). 닫힌 낱말과 구간만(개수·크기·길이·포인트는 구간). 이 설치의 무작위 ID로 묶고 마켓 계정과 섞지 않는다 | PostHog(미국) |
| 진단 (Diagnostics) | **성능 데이터 (Performance Data)** | 분석: 앱 시작 시간, 내보내기·가져오기에 걸린 시간(`perf`) | PostHog(미국) |
| 진단 (Diagnostics) | **기타 진단 데이터 (Other Diagnostic Data)** | 분석: 사용자에게 보인 실패의 오류 도메인·코드·종류(`error`). 오류 문장은 보내지 않는다(파일 이름이 섞일 수 있음) | PostHog(미국) |

**고르지 않는 것**과 이유:

- 연락처 정보(이름·이메일·전화): 받지 않는다. 로그인이 없다.
- 위치(정확한·대략적): 위치 서비스를 쓰지 않는다. 나라는 사용자가 목록에서 고르는 프로필 항목이다. **[결정]** 심사에서 "대략적인 위치"를 요구하면 그때 추가하고, 추가해도 연결됨·추적 아님·앱 기능으로 답한다.
- 분석: PostHog로 익명 사용 기록(제품 상호작용)과 성능·오류 기록을 보낸다(위 표 아래 세 줄) — 신원 비연결·추적 아님·목적: 분석. 사람 프로필·GeoIP·세션 리플레이·자동 화면 수집을 끄고, 사진·영상·파일 이름·룩과 도시 이름·닉네임·계정 ID·쓴 글·가격은 보내지 않는다. 다른 진단(충돌 데이터)과 광고 ID는 고르지 않는다: 충돌 보고·광고 SDK가 없고 PostHog의 오류 자동 수집도 끈다. 우리 마켓 서버는 요청 로그를 분석에 쓰지 않는다.
- **[확정 2026-12-14]** `perf`(앱 시작 시간·작업 시간)와 `error`(오류 코드)는 Apple 정의의 성능 데이터·기타 진단 데이터에 해당하므로 세 항목(`Product Interaction`·`Performance Data`·`Other Diagnostic Data`) 그대로 유지하기로 대표가 확정했다.
- 사진 보관함의 다른 사진: 마켓에 보내지 않는다(고른 사진 1장에서 만든 미리보기 2장만).
- 건강, 금융, 연락처, 검색 기록, 민감 정보: 해당 없음.

**제3자 파트너**: 마켓 서버는 Cloudflare가 우리를 대신해 처리하는 호스팅이다. 광고·분석 제3자가 아니므로 "추적"에 해당하지 않고 따로 적을 것이 없다. 방침 페이지에는 서비스 제공업체로 밝혔다. PostHog(미국)는 우리를 대신해 사용 기록을 처리하는 분석 제공업체다. 다른 회사의 데이터와 합치지 않고 광고에 쓰지 않으므로 "추적"이 아니다. 방침 페이지에 서비스 제공업체로 더해야 한다(아래 2).

## 2. 같이 바꿀 것

- **개인정보 처리방침 URL**: https://bokkiyaw.com/privacy/filter/ (그대로).
- **연령 등급 설문(2026-11-23 API로 입력 완료)**: 사용자 생성 콘텐츠(마켓에서 사람들이 공유한 룩·사진을 봄)가 있다고 답한다. 메시지·채팅·웹 접근은 없다. 등급이 올라가면 그대로 받는다. 어린이 카테고리 아님.
- **수출 규정**: `ITSAppUsesNonExemptEncryption = NO` 그대로(표준 HTTPS만 쓴다).
- **빌드의 `PrivacyInfo.xcprivacy`**: 2026-12-09부터 여덟 가지(마켓 다섯 + 분석 셋)가 들어 있다. 라벨과 다르게 하면 업로드 때 경고가 나므로 같게 유지한다.
- **웹 방침(분석, 배포 끝 2026-12-14)**: `bokkiyaw-site` 커밋 `469ccc6`으로 https://bokkiyaw.com/privacy/filter/ 와 `/ko/privacy/filter/` 에 PostHog(미국) 익명 사용·성능·오류 종류 기록, Filter Market 계정 비연결, 앱 내 스위치 없음, 비추적 문구를 영어·한국어로 반영해 프로덕션 배포했다.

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
2. 해당 버전의 수집 항목과 게시 응답을 대조하고 차이가 있으면 수정·게시 후 재조회한다.
3. (끝) `BOKKI_MARKET_URL`은 1.0(10)부터 Release 빌드에 들어 있다.
4. `ASC_*` 비밀값을 넣고(등록 요청용) 실기기에서 [todo.md](todo.md) 3.6의 마켓 항목 확인.
5. 심사 메모(위 3)를 붙여 제출.

## BYOA 연결 개발본 (2026-12-27 갱신)

내부 42의 `preview_look`은 제안과 상태, 승인 시 임의 영수증 UUID, 거절 시 거절 상태만 허브에 전달한다. 룩 사진·영상 및 편집 설정을 보내지 않으며 파일 업로드가 없다. 만료 확인은 기존 세션으로 허브 기한을 조회한다. 신규 권한·저장소·분석 이벤트는 추가하지 않는다.

Debug 기본 호스트는 공란이며 Release에는 운영 호스트가 설정된다. 판매판·TestFlight 39에는 BYOA가 없다. 개발용 본 앱에 운영 호스트와 production App Attest를 주입한 11 Pro 시험에서 기기 인증과 `preview_look` 단일 권한을 확인했다. 공용 BYOA 허브는 2026-12-21 운영 버전 `ab968d8a-e55f-4382-9ff4-1db8589861e4`에서 보관·해제 정책(`COMMON-DATA-RETENTION.md`: 결과 파일 1시간 만료 정리, 개별 앱 해제 시 해당 데이터 정리)을 적용했고, `ASC-PRIVACY-20261221.md` 대조 기준 Filter 공개 1.0.3(35)은 마켓 5종만 게시 상태다(1.0.4 분석 3종은 심사 전 대표 직접 게시 필요). 2026-12-23 웹 방침 4개 경로(`privacy/filter`, `ko/privacy/filter`, `privacy/byoa`, `ko/privacy/byoa`) 모두 HTTP 200을 확인했다. 공개 빌드 활성화 전 BYOA 담당의 기기 증명·설치별 익명 계정 및 세션·후보 UUID·접속 권한 보존과 회수 정책을 확인해서 기존 Device ID, User ID, Product Interaction 등 해당 분류와 웹 개인정보 방침을 함께 갱신한다. 실제 사진·영상, 경로, PIN, 생체정보는 BYOA 연결 경로에 포함하지 않는다.
