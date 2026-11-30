# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-30. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md를 읽어.
- 남은 일과 실기기 검증은 docs/todo.md에만 있다.
- 승인된 컨트롤은 docs/approvals.md에 있다.
- 설계는 docs/architecture.md에 있다.

지금 상태(2026-11-29 09:04 심사 상태 조회, 바뀌었을 수 있으니 먼저 다시 확인해):
- 1.0(빌드 21)은 App Store에서 판매 중이다.
- 최신 TestFlight는 1.0.1(31)이다(40fef2e 코드, 심사에는 붙이지 않음). 심사 중인 것은 1.0.1(28)(78b2003, 2026-11-30 IN_REVIEW). 대표 결정: 28을 끝까지 두고, 승인·출시되면 29·30의 수정을 1.0.2로 낸다. main은 origin에 푸시돼 있다.
- 1.0.1(28)은 2026-11-29 00:39 제출(빌드 27 제출을 취소하고 교체)이고, 승인되면 자동 출시된다.
- 서버는 6df32398으로 배포돼 있다(2026-11-30, Sokcho를 PRO 번들 룩으로 넣은 base-looks. 그 앞 60a3a680: 속성 테스트·리뷰 수정: 상태 변경 경합, 환불·개수 재계산, 등록·삭제 경합, 이름 규칙). 앱 쪽 같은 수정과 색 표 둘인 룩(`SplitLook`)은 main(fa7423e)에 있고 아직 TestFlight에 올리지 않았다(마지막 빌드 1.0.1(31)).
- 번들 룩 Sokcho(색 표 둘, PRO, 사진 전용)을 2026-11-30에 넣었다(TestFlight 전): 엔진 쪽은 BOKKI CAM main 4054489(LUTSOKCHO1130, push됨), 이 앱은 `FilterEngine.loadLooks`·`ProLooks`·`UserLooks.customFilterLook`·`Shared/base-looks.json`(54개). 서버는 배포했다(6df32398). 이름은 대표 결정으로 Sokcho다(Busan은 마켓에 이미 있고 서버가 번들 룩 이름의 공유를 막는다. 속초는 마켓 도시 목록에 없다).
- 빌드 27·28은 손으로 확인하지 않았다. 실기기 단위 시험만 돌렸다(todo.md 5.1, 2026-11-28. 28은 전체가 아니라 관련 묶음). HDR 영상 저장은 합성 영상 시험으로 아이폰 11 Pro에서 통과했고, 직접 찍은 영상의 밝기·색은 아직 안 봤다.

남은 일(순서대로):
0. 1.0.1(28) 심사 상태 확인(읽기 전용): Scripts/testflight.env를 불러온 뒤 Scripts/testflight/asc.py의 api("GET", ...)로 앱 6835251448의 appStoreVersions·reviewSubmissions를 본다. 승인돼 출시됐으면 next-prompt·release.md를 고치고 마켓 동작을 확인해.
1. 1.0.1(28) 실기기 검증: docs/todo.md 5.2. 2026-11-28 "리뷰 수정"과 "전체 리뷰" 항목부터 보고, 이어서 레이어 보관·자동 저장·위쪽 줄. 공용 아이폰 11 Pro는 기기 잠금을 잡고 쓰고, 손으로만 볼 수 있는 항목은 나에게 목록으로 알려 줘.
2. 실기기에서 문제가 나오면 승인 전에 곧바로 나에게 알려 줘(승인되면 자동 출시, 제출 취소는 내가 정한다).
3. 출시 뒤 코드: todo.md 3(체험 끝난 사진의 PRO 효과 저장 안내, 다이내믹 타입, HDR Log 변환 색공간 확인, App Attest 켜기, 민감 사진 검사, 필터 링크 공유).

내가 직접 할 일(너는 확인만 알려 줘): Cloudflare Rate limiting·Access 허용 대상, 홈페이지 App Store 링크.

시작할 때 git status로 다른 세션의 미커밋 변경이 있는지 보고, 외장 볼륨 /Volumes/BOKKIFilterWork가 붙어 있는지 확인해. 2026-11-29에 빌드·임시 파일 약 5GB를 지워 다음 빌드는 처음부터라 오래 걸린다.

끝나면 다음을 해 줘.
- 시험 결과를 통과·실패·건너뜀 숫자로 보고해. 돌리지 않은 것은 돌리지 않았다고 써.
- 문서를 갱신해: todo에서 끝낸 것을 지우고, 이 파일의 "지금 상태"를 고쳐.
- 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-29)

2026-11-29 08:58에 App Store Connect, 공개 조회, 서버를 읽기 전용으로 확인했고, 09:01·09:04에 심사 상태(WAITING_FOR_REVIEW, 공개 버전 1.0)를 다시 확인했다.

**출시**
- **1.0.1(28) 심사 대기**: WAITING_FOR_REVIEW(2026-11-29 00:39 제출, reviewSubmission c7869790, 버전 ae4514b3, AFTER_APPROVAL이라 승인되면 자동 출시). 빌드 27 제출(f9a9bd71)은 취소했다. 실기기 검증 전에 제출했다.
- **1.0(21)이 App Store에서 판매 중**(READY_FOR_SALE, 공개 조회에도 1.0). 앱은 무료(175개 국가), 7일 체험 + 한 번 구매. 잠금 해제 가격은 App Store Connect에서만 정한다(README).
- App Store Connect 개인정보 라벨은 2026-11-28에 "기기 ID"까지 다섯 가지로 게시했다.
- 오퍼 코드(release.md): 만든 직후 등록은 "구입할 수 없음"이었다. 다시 시도한 결과는 아직 모른다.

**코드와 빌드**
- 브랜치는 `main` 하나, 워크트리 없음.
- 마지막 TestFlight는 **1.0.1(31)**(40fef2e, VALID, 내부 그룹 "BOKKI Filter Team", 2026-11-30 영수증 `testflight/20261130T001656Z/verification.json`). 심사에는 28이 붙어 있다. 빌드 기록은 [release.md](release.md) "TestFlight 기록". What to Test는 27의 문구 그대로다.
- 빌드 27·28은 손으로 확인하지 않았다(실기기는 단위 시험만).
- 시험 숫자는 [todo.md](todo.md) 5.1에만 적는다.

**빌드 28의 변경** (확인 항목은 todo.md 5.2의 "넘기기·저장 용량·임시 파일")
- 크기를 고른 영상 저장에 1초당 평균의 1.5배 상한(`DataRateLimits`).
- 넘긴 사진은 썸네일 줄을 기다리지 않고 Save·넘기기가 열린다.
- 앱 실행 정리가 1시간 안의 단축어 결과를 남기고, 남은 `batch-` 폴더를 지운다.
- 외부 코드 리뷰의 "앞 사진의 룩으로 열림"은 코드상 재현되지 않아 고치지 않았다. 남긴 제안은 todo.md 3.

**빌드 29의 변경 (2026-11-29, TestFlight만; 확인 항목은 todo.md 5.2 맨 위 셋)**
- 마무리 시험: 전체 단위 902개 중 890 통과·0 실패·12 건너뜀(RAW 8개는 `/Volumes/photo`가 없어 건너뜀), 전체 UI 49개 중 39 통과·10 건너뜀·0 실패. 서버는 바꾸지 않아 서버 시험은 돌리지 않았다. 실기기 확인은 하지 않았다.
- 무료 사용자의 한 장이 빛 효과·누끼·Chart 때문에만 막히면 구매 화면에 이유 한 줄과 "Save Without PRO Effects"(대표 승인, approvals.md). 단위 `ProLooksTests` 11개 통과, UI `PaywallUITests` 2개 통과. 실기기 확인은 todo.md 5.2 맨 위.
- 빛 효과·Cutout·Filter 패널 글자가 글자 크기 설정을 따른다(xxxLarge에서 멈춤, `PanelType`). 단위 `EditorLayoutTests` 11개 통과, 큰 글씨 UI 시험 1개 통과(스크린샷 확인).
- HDR(HLG) 영상에 Log 변환을 켜면 재생 미리보기가 저장본보다 훨씬 어둡던 것을 고쳤다(한 프레임 비교 시험으로 확인: 고치기 전 차이 84, 뒤 1 미만). 썸네일 줄·그래프·Match colors 측정도 같은 값에서 출발하게 맞췄다.

**빌드 30의 변경 (2026-11-29 저녁, 3e5f281, TestFlight만; 확인 항목은 todo.md 5.2 맨 위)**
- 자동 저장: 파일은 하드 링크로 바로 남기고 사진 바이트·마스크·project.json은 뒤에서 차례로 쓴다. 실행 때 project.json 없는 폴더를 지운다. 프로젝트 폴더를 쓰는 시험 네 묶음은 `ProjectsDisk` 아래에서 차례로 돈다.
- 누끼 화면 도구 줄 글자가 `PanelType` 상한으로 커진다(큰 글씨 UI 시험에 스크린샷 추가).
- 내려받은 룩에 만든 사람 나라 국기(`UserLooks.flag(forLook:)`).
- 마켓 서명 시각을 서버 `Date` 헤더 기준으로(`MarketClient.signingTime`). 서버는 그대로.
- 관리 페이지 요청 카드에 숨김·신고 한 줄(`server/src/admin.html`, 배포 전).
- 시험: 전체 단위 909개 중 897 통과·0 실패·12 건너뜀(RAW 8개는 `/Volumes/photo` 없음), 서버 62개 통과, 전체 UI 49개 중 39 통과·0 실패·10 건너뜀. 푸시했고 TestFlight 1.0.1(30)으로 올렸다. 서버 배포는 하지 않았다(관리 페이지 한 줄은 ee2ac7de로 배포했다).

**빌드 31의 변경 (2026-11-30, 40fef2e, TestFlight만)**
- 보관함 시트: 우리 결과 앨범 항목을 보관함이 바뀌지 않는 동안 기억한다(`ChangeKeyedCache`, `currentChangeToken`).
- 파일 이름 짓기를 `ExportFiles.safeName`·`ExportFiles.uniqueURL` 하나로 모았다(보관함 가져오기·단축어). 보관함 임시 파일 이름의 바꾼 글자가 `_`에서 `-`로 바뀌었다.
- `gainMapTurnsWithThePixels`가 실기기 HEIC 근삿값을 받아들인다(240 이상·15 이하).
- 시험(2026-11-30): 전체 단위 910개 중 906 통과·0 실패·4 건너뜀. 전체 UI 49개 중 37 통과·10 건너뜀·2 실패(`ColorEditorUITests` 둘, 맥 부하 평균 212), 그 둘만 다시 돌려 통과. 푸시했고 TestFlight 1.0.1(31)으로 올렸다.
- D-Log: 다운로드의 Action 6 원본은 손으로 찍어 측정하지 못했다. 대표가 삼각대 짝을 다시 찍어 준다([dlog-action6.md](dlog-action6.md)).

**서버** (`https://market.bokkiyaw.com`, 2026-11-29 공개 목록 200)
- 배포 버전 60a3a680-801a-40bb-818a-a5d4f6f40d43(2026-11-30, 커밋 fa7423e: 속성 테스트가 찾은 경합·환불·재계산 수정, 등록·삭제 경합, 승인 시 `lookGone`, 늘여 쓴 이름 규칙; 서버 시험 77개 중 76 통과·0 실패·1 todo, 공개 목록 200, 마이그레이션 없음). 그 전은 ee2ac7de-2d1b-4d70-a2f7-8801d0606944(2026-11-29, 관리 페이지 요청 카드에 숨김·신고 한 줄; 서버 시험 62 통과, 공개 목록 200). 그 전은 c05fedc5(2026-11-28). D1 마이그레이션 0006까지, 비밀값 `AVATAR_KEY`·`ATTEST_KEY` 설정됨. App Attest는 기록만 한다.
- 포인트: 좋아요·받기는 쌍마다 10점, 하루 1000점까지. Get은 BOKKI(staff) 룩 0, 그 밖은 200포인트(만든 사람에게 100), 다시 받기 무료. 무료 룩 11개는 포인트로 열 수 없다.
- 공식 계정 `BOKKI`가 룩 3개(Busan·Incheon·Daegu)를 올려 두었다. 토큰 파일 `~/.bokki-filter-market-official-token`의 내용은 출력하지 않는다.
- `ASC_*` 비밀값 3개는 이름이 등록돼 있다(2026-11-25, 값이 맞는지는 확인하지 않음). 관리 주소의 Access와 HTTPS 전환은 동작했다. Rate limiting은 확인하지 못했다.

**스토어**
- 18개 언어 문구, 스크린샷, 미리보기 영상(`store/l10n`, `Scripts/testflight/*_upload.py`). 1.0.1 갱신 내용은 release.md "지금 올라가 있는 것". 이미지 원본 `store/shots-*`는 git에서 뺐다.
- 판매 중인 버전의 스크린샷·설명은 새 버전을 만들어야 바꿀 수 있다(프로모션 문구 제외).

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- 개인정보 방침은 2026-11-28 배포(커밋 53f299b, `origin/main`에 푸시). 제품 페이지의 "Coming to the App Store"는 App Store 링크(`https://apps.apple.com/app/id6835251448`)로 바꿔야 한다(2026-11-28 기록, 이번에는 확인하지 않음).
- 배포 전에는 Pages의 마지막 production 커밋을 확인하고(`wrangler pages deployment list`) 그 커밋을 포함한 깨끗한 커밋에서 올린다. 실제 사이트 배포는 대표 승인 후.

**기기·디스크**
- 외장 볼륨 `/Volumes/BOKKIFilterWork` 붙어 있음, 빌드 잠금 없음(2026-11-29 08:58).
- 2026-11-29에 다시 만들 수 있는 빌드·임시 파일 약 5GB를 지웠다. 다음 빌드는 처음부터라 오래 걸린다. `testflight/`, `shots/`, 스토어 원본은 남겼다.
- 시뮬레이터: 평소엔 BOKKI-Filter-Test만. 스토어 촬영용 BOKKI-Filter-iPad13, BOKKI-Filter-Duo(iOS 27.1)는 남겨 둠.

## 바로 할 수 있는 일 (추천 순)

1. 심사 결과 확인. 승인되면 1.0.1 출시 확인(마켓 동작 포함)과 이 파일 갱신.
2. 1.0.1(28)을 [todo.md](todo.md) 5.2대로 실기기에서 본다.
3. todo.md 3의 마켓 작업: App Attest 켜기, 기기 내 민감 사진 검사(`SensitiveContentAnalysis`).
