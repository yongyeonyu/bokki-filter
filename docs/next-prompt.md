# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-12-09(Duo·아이패드·맥 배치, 꾸미기 포커스). 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다. 할 일 목록은 [todo.md](todo.md)에만 있고, 빌드별 변경은 [release.md](release.md) "TestFlight 기록"에 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md(액션 아이템 전체)를 읽어.

할 일(순서대로):
0. git status로 미커밋 변경을 본다. 커밋·푸시는 내가 요청할 때만.
1. 하위 브랜치(꾸미기·영상·자르기·보정·RAW·마켓·device-debug)는 모두 main에 합쳤고 세션은 닫았다. 다음 빌드(1.0.3 후보) 전에 todo.md 5.2의 "다음 빌드" 항목을 실기기로 본다. 공용 아이폰 11 Pro는 기기 잠금을 잡고 쓴다.
1-1. 실기기 확인은 TestFlight 1.0.3(35)로 한다.
2. 민감 사진 검사의 실기기 결과를 나에게 묻는다(todo.md 3). 카카오톡 버튼은 1.0.3 출시 뒤 실제 사이트에 올릴지 묻는다.
3. 1.0.3 심사 제출은 내가 요청할 때만 한다.

내가 직접 할 일: 실기기 확인. (Cloudflare는 2026-12-03에 끝냄: 접속 제한 IP당 10초 120회, 관리자 이메일 둘, 서비스 토큰.)

끝나면 시험 결과를 통과·실패·건너뜀 숫자로 보고하고(돌리지 않은 것은 돌리지 않았다고), todo에서 끝낸 것을 지우고 이 파일의 "지금 상태"를 고쳐. 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만 해.
```

## 지금 상태 (2026-12-09)

**2026-12-06~09 기기 지원(대표 결정: 아이폰·아이폰 Duo·아이패드·맥, 맥은 아이패드 앱 그대로)**: Duo 접힘·반펼침·펼침과 아이패드 13형 세로·가로를 시뮬레이터에서 보고 고쳤다. "Before" 배지는 왼쪽 위 두 버튼(프로젝트 저장·닫기)을 비켜 서고, 옆에 자리가 없으면 버튼 아래로 내려선다. 도구 줄은 버튼마다 44pt로 두고, 한 줄에 안 들어가면 옆으로 밀어 넘긴다(대표 2026-12-09). 맥북 에어(개발용 기기로 등록)에서 디버그 빌드로 핵심 화면을 봤다. 남은 맥 확인과 App Store Connect 맥 제공 켜기는 todo.md 5.

**2026-12-09 꾸미기**: 전체 UI 시험에서 `DecorateUITests.testTextStickersDrawingAndFrames`가 실패했고, 80052c0 코드에서도 똑같이 실패했다(이번 배치 변경과 무관). 원인: 키보드가 뜨면 화면 높이가 줄어 `EditorMetrics.scrollsControls`가 바뀌고, 패널 덮개가 `Group { if … }`에 붙어 있어 패널이 새로 만들어지며 포커스가 풀려 새 빈 글자가 지워졌다. `EditorView`의 그 자리를 `VStack`으로 바꿨고, 포커스는 입력칸이 붙은 뒤 `DecorDesk.wantsTyping`으로 잡는다. Add Text를 다시 누르면 앞의 빈 글자도 지운다. 시험(고친 뒤): 전체 단위 1205 통과·0 실패·6 건너뜀, 꾸미기 글자·앨범 UI 재실행 2/2 통과, 전체 UI(마지막 수정 뒤 다시) 61개 중 51 통과·0 실패·10 건너뜀. Duo 시뮬레이터 펼침에서 도구 줄 밀어 넘기기와 Add Text 키보드를 눈으로 봤다. 아이폰 11 Pro에는 디버그 빌드를 설치·실행했지만 기기 UI 시험은 UI 자동화를 켠 뒤(15:12)에도 "Timed out while enabling automation mode"로 시작하지 못했다(폰 화면이 꺼졌거나 암호·신뢰 창이 떠 있을 가능성; 대표가 나중에 보기로 함): 손으로 보는 것은 todo.md 5.

**2026-12-04 리뷰**: 오늘 서버 변경을 리뷰하고 고쳤다: 백업 쓰기·지우기 실패를 cron이 고치는 `syncPhotoBackup`(cdfd4d2). 서버 83 통과. 서버 be1b3f61-8e6b-4ac3-a590-0d10dd850460 배포(2026-12-04, 공개 목록 200).

**2026-12-05 서버**: 마이그레이션 0008(`DROP INDEX filters_popular`, 쓰이지 않던 옛 인기순 인덱스)을 원격 D1에 적용. 코드 변경 없음이라 배포 없음. filters 인덱스는 filters_new·filters_account·filters_score만 남음, 공개 목록 200. 서버 83 통과.

**2026-12-04 심사**: 1.0.3(35) 심사 제출(WAITING_FOR_REVIEW, reviewSubmission 40a13bec, 승인 뒤 자동 출시). 출시되면 카카오톡 OPEN IN APP 버튼을 실제 사이트에 올릴지 대표에게 묻는다.

**2026-12-04 서버**: 인기순 점수 저장(52ef09c). 원격 D1에 마이그레이션 0007 적용, 서버 a6da2dfc-1630-4b97-806f-ee48c1ed54bb 배포(cron `*/15 * * * *`, 06:30 UTC 첫 실행에서 지난 한도 행 10→0 확인), 공개 목록 popular·new 200. 이어서 Workers Logs(호출 기록 끔)와 500·cron 실패의 오류 줄: 서버 b2fc072f-550f-4e1e-9f55-bbd786183bdb. Cloudflare 모니터 "Filter Market server error"(Workers Logs level=error, 1분, support@bokkiyaw.com). 사진 백업: R2 `bokki-market-photos-backup-wnam`(WNAM)에 같이 쓰고 지움, 기존 7개 복사, 서버 d25dfe93-88c9-4192-b756-5f226edfefaa.

**2026-12-04**: TestFlight 1.0.3(35)(3fcf817, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261203T163713Z/verification.json`): 앱 전용 주소 `bokkifilter://f/<id>`. 카카오톡 버튼은 시험 주소(kakao-test.bokkiyaw.pages.dev, 사이트 브랜치 `filter/kakao-open` 8bb5fef, 푸시 안 함)에만 있다. 심사 제출은 안 함.

**2026-12-03**: 1.0.2(33)은 판매 중(READY_FOR_SALE). TestFlight 1.0.3(34)(fcf75f9, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261202T224017Z/verification.json`): Associated Domains·Sensitive Content Analysis 권한이 서명에 들어갔다. 심사 제출은 안 함.

**합치기(2026-12-02)**: 하위 세션 브랜치 7개를 모두 main에 합쳤다(마지막 6377632). 각 세션은 닫았고 브랜치 `claude/*`는 남아 있다(지워도 된다, 대표 결정). 합친 main의 단위 1191개 1187 통과·0 실패·4 건너뜀, UI 61개 51 통과·0 실패·10 건너뜀, 서버 79 통과. 룩 뒤 축소 순서는 지금처럼 룩 먼저로 정했다(대표 2026-12-02, 실측: 축소 먼저가 10~13% 빠르지만 픽셀이 달라지고 메모리는 더 씀).

**출시(2026-12-02)**: TestFlight 1.0.2(33)(229f641, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261202T043723Z/verification.json`)에 합친 main 전부가 들어갔다. 서버는 5ee9e4c1-9ea5-4f64-85cc-fa5d4da898b6(2026-12-02, 공개 목록 200, 차단 목록 포함). 2026-12-02 1.0.2(33) 심사 제출. 사이트: 개인정보 방침(음악 보관함·파일 이름), 필터 링크 카드 `/f/<id>`·AASA, 제품 페이지 App Store 링크 배포. 포털: Associated Domains는 켰고(권한 넣음), Sensitive Content Analysis도 대표가 포털에서 켜서 권한을 넣었다. 둘 다 1.0.2(33)에는 없고 1.0.3(34)부터다.

**출시**
- **1.0(21)**부터 앱 무료(175개 국가), 7일 체험 + 한 번 구매. 가격은 App Store Connect에서만 정한다.
- 1.0.1·1.0.2는 출시돼 새 빌드를 더 못 올린다.
- **TestFlight 1.0.2(32)**(2026-12-01, 22e65e9, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261201T050509Z/verification.json`): 31 뒤 main 전부(Sokcho·리뷰 수정·디자인 PR #1 포함). 심사 제출은 안 함.
- 개인정보 라벨은 2026-11-28에 "기기 ID"까지 다섯 가지로 게시했다.

**코드와 빌드**
- main의 앱 코드는 모두 1.0.2(32)에 들어 있다. 22e65e9 뒤 커밋(버전·문서)은 origin에 푸시하지 않았을 수 있다(git status로 확인).
- 2026-11-30 코드 리뷰 수정 10건은 2026-12-01에 커밋했다(BOKKI CAM 8d35786). 전체 단위 1030 통과·0 실패.
- 번들 룩 Sokcho(색 표 둘, PRO, 사진 전용): 엔진은 BOKKI CAM 4054489(LUTSOKCHO1130), 이 앱은 fb9f359. 이름은 대표 결정(Busan은 마켓에 이미 있다). 표 둘인 룩은 모두 사진 전용(대표 2026-11-30).
- 빌드 27~31은 손으로 확인하지 않았다. 시험 숫자는 [todo.md](todo.md) 5.1에만 적는다.

**서버** (`https://market.bokkiyaw.com`)
- 배포 1a5d5a86-cf15-4527-8351-60ca8143176b(2026-12-02, 공개 목록 200): DER 서명 태그 검사, 프로필 사진 신고 수 다시 세기, Dublin·Amsterdam 무료(base-looks). 이 코드는 아직 커밋하지 않았다. 그 앞 34e2e350(2026-12-01, 6df32398과 같음). 그 앞 6df32398(2026-11-30, Sokcho를 PRO로 넣은 base-looks), 60a3a680(속성 테스트·리뷰 수정). D1 마이그레이션 0008까지(2026-12-05), 비밀값 `AVATAR_KEY`·`ATTEST_KEY`. App Attest는 기록만(`ATTEST_REQUIRED=0`).
- 공식 계정 `BOKKI`의 룩 3개(Busan·Incheon·Daegu). 토큰 파일 내용은 출력하지 않는다.
- `ASC_*` 비밀값은 이름만 등록(값 미확인). Access·HTTPS는 동작, Rate limiting은 확인 못 함.

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소): 개인정보 방침 2026-11-28 배포. 제품 페이지의 App Store 링크는 아직(대표 할 일).

**기기·디스크**: 외장 볼륨 `/Volumes/BOKKIFilterWork`. 시뮬레이터는 BOKKI-Filter-Test만(스토어 촬영용 iPad13·Duo는 남겨 둠).
