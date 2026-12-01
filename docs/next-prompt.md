# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-30 밤. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다. 할 일 목록은 [todo.md](todo.md)에만 있고, 빌드별 변경은 [release.md](release.md) "TestFlight 기록"에 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md(액션 아이템 전체)를 읽어.

할 일(순서대로):
0. git status로 미커밋 변경을 본다. 2026-11-30 코드 리뷰 수정 10건이 이 저장소와 BOKKI CAM에 미커밋으로 있을 수 있다(todo.md 3 "지금 할 것"). 시험을 돌려 숫자로 보고하고, 커밋은 내가 요청할 때만.
1. 1.0.1(28) 심사 상태 확인(읽기 전용): Scripts/testflight.env를 불러온 뒤 Scripts/testflight/asc.py의 api("GET", ...)로 앱 6835251448의 appStoreVersions·reviewSubmissions를 본다. 출시됐으면 next-prompt·release.md를 고치고 마켓 동작을 확인해.
2. 실기기 검증: todo.md 5.2. 맨 위(2026-11-30 리뷰 수정·Sokcho·색 표 둘인 룩·보관함)는 다음 TestFlight 뒤에, 1.0.1(28)에 든 것은 지금 볼 수 있다. 공용 아이폰 11 Pro는 기기 잠금을 잡고 쓰고, 손으로만 볼 수 있는 항목은 나에게 목록으로 알려 줘. 승인 전에 문제가 나오면 곧바로 알려 줘(승인되면 자동 출시).
3. 다음 TestFlight를 언제 올릴지 나에게 물어(1.0.1(31) 뒤의 main이 아직 어느 빌드에도 없다).
4. 그다음 코드: todo.md 3(App Attest 켜기, 민감 사진 검사, 필터 링크 공유, User filters 그룹).

내가 직접 할 일(너는 확인만 알려 줘): Cloudflare Rate limiting·Access 허용 대상, 홈페이지 App Store 링크.

끝나면 시험 결과를 통과·실패·건너뜀 숫자로 보고하고(돌리지 않은 것은 돌리지 않았다고), todo에서 끝낸 것을 지우고 이 파일의 "지금 상태"를 고쳐. 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-30 밤)

**출시**
- **1.0(21) 판매 중**(READY_FOR_SALE). 앱 무료(175개 국가), 7일 체험 + 한 번 구매. 가격은 App Store Connect에서만 정한다.
- **1.0.1(28) 심사 중**: 2026-11-30 밤 조회도 IN_REVIEW(reviewSubmission c7869790, AFTER_APPROVAL이라 승인되면 자동 출시). 대표 결정: 28을 끝까지 두고, 29~31의 수정과 그 뒤 main은 다음 버전으로 낸다.
- 개인정보 라벨은 2026-11-28에 "기기 ID"까지 다섯 가지로 게시했다.

**코드와 빌드**
- main은 origin에 푸시돼 있다(git log -1로 확인). 마지막 TestFlight는 1.0.1(31)(40fef2e). 그 뒤 커밋(65f9851 보관함 목록·속성 테스트, b33730f·fa7423e 색 표 둘인 룩·리뷰 수정, fb9f359 Sokcho, 2026-12-01 리뷰 수정 10건, 디자인 PR #1(73e29d8, Apple 참고 토큰·배지·카드))은 아직 빌드에 없다.
- 2026-11-30 코드 리뷰 수정 10건은 2026-12-01에 커밋했다(BOKKI CAM 8d35786). 전체 단위 1030 통과·0 실패.
- 번들 룩 Sokcho(색 표 둘, PRO, 사진 전용): 엔진은 BOKKI CAM 4054489(LUTSOKCHO1130), 이 앱은 fb9f359. 이름은 대표 결정(Busan은 마켓에 이미 있다). 표 둘인 룩은 모두 사진 전용(대표 2026-11-30).
- 빌드 27~31은 손으로 확인하지 않았다. 시험 숫자는 [todo.md](todo.md) 5.1에만 적는다.

**서버** (`https://market.bokkiyaw.com`)
- 배포 34e2e350-a2da-40f3-9c9b-e074b1064235(2026-12-01, 서버 코드는 6df32398과 같음, 공개 목록 200). 그 앞 6df32398(2026-11-30, Sokcho를 PRO로 넣은 base-looks), 60a3a680(속성 테스트·리뷰 수정). D1 마이그레이션 0006까지, 비밀값 `AVATAR_KEY`·`ATTEST_KEY`. App Attest는 기록만(`ATTEST_REQUIRED=0`).
- 공식 계정 `BOKKI`의 룩 3개(Busan·Incheon·Daegu). 토큰 파일 내용은 출력하지 않는다.
- `ASC_*` 비밀값은 이름만 등록(값 미확인). Access·HTTPS는 동작, Rate limiting은 확인 못 함.

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소): 개인정보 방침 2026-11-28 배포. 제품 페이지의 App Store 링크는 아직(대표 할 일).

**기기·디스크**: 외장 볼륨 `/Volumes/BOKKIFilterWork`. 시뮬레이터는 BOKKI-Filter-Test만(스토어 촬영용 iPad13·Duo는 남겨 둠).
