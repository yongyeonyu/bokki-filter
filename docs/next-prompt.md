# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-26. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md를 읽어.
- 남은 일과 실기기 검증은 docs/todo.md에만 있다.
- 승인된 컨트롤은 docs/approvals.md에 있다.
- 설계는 docs/architecture.md에 있다.

중요: 1.0(빌드 21)은 App Store에서 판매 중이다. 다음 업로드는 버전 번호(project.yml의 MARKETING_VERSION)를 올려야 하니, 올리기 전에 번호를 객관식으로 물어봐.

시작할 때 git status로 다른 세션의 미커밋 변경이 있는지 보고, 외장 볼륨 /Volumes/BOKKIFilterWork가 붙어 있는지 확인해.

이번에 할 일: <여기에 적기. 예: todo.md 1의 남은 일(Cloudflare Rate limiting 확인, 홈페이지 App Store 링크) / 1.0 이후 변경의 실기기 검증과 다음 버전 TestFlight / todo.md 3의 App Attest>

끝나면 다음을 해 줘.
- 전체 단위·UI 테스트(서버를 고쳤으면 npm test까지)를 돌리고 결과를 숫자로 보고해.
- 문서를 갱신해: todo에서 끝낸 것을 지우고, architecture를 고치고, 이 파일의 "지금 상태"를 고쳐.
- 커밋·푸시·TestFlight·서버 배포는 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-26)

**출시**
- **1.0(21)이 App Store에서 판매 중이다**(2026-11-25 App Store Connect 조회: READY_FOR_SALE, 인앱 상품 `trial7`·`unlock` APPROVED, 공개 조회에도 1.0이 나온다). 2026-11-23 제출분이고 승인 후 자동 출시였다.
- 앱은 무료(판매 175개 국가), 7일 체험 + 한 번 구매 잠금 해제.

**코드와 빌드**
- **브랜치**: `main` 하나(로컬·원격 모두). 워크트리·stash 없음.
- **출시본 이후 main에 쌓인 것(a612fd1 이후, 아직 TestFlight에 올리지 않음)**: HDR 영상 미리보기 색 태그, 소스 리뷰 수정(백그라운드 작업 등록·얼굴 상자·부분 영상 실패 규칙 등), strict concurrency, 사진 Blur 9종(Light 패널 Lens 탭), 영상 Blur(사람 분리), Duo 배지 비켜 서기, 큐브·색 기준 한도, App Attest(서버는 배포함, 앱은 App ID에서 켜는 것부터, todo.md 3). 스토어 스크린샷·영상 업로드 스크립트도 이 구간에 있다.
- **테스트**(2026-11-26): 단위 771개 중 767개 통과, 실패 0, 건너뜀 4. UI 43개: 전체 실행(42개 때) 27개 통과·9개 건너뜀·6개 실패, 6개는 다시 돌려 모두 통과. 구매 화면 잘림을 고친 뒤에는 구매·마켓 UI 6개만 돌려 통과(todo.md 5.1). 서버 52개, 마켓 E2E 1개 통과(2026-11-25).
- **TestFlight**: 마지막 빌드는 1.0(21)(a612fd1). 기록은 [release.md](release.md) "TestFlight 기록".
- **대표 아이폰 18 Pro Max**(00008160-000E195A1140000A)에는 2026-11-21 무렵의 디버그 빌드가 깔려 있다(`BOKKI_MARKET_URL` 지정). 그 뒤 새로 깔았는지는 확인하지 않았다.

**서버** (`https://market.bokkiyaw.com`, 마지막 배포 버전 6159e141-a1c9-4a5a-88e2-2af9b890a292(2026-11-25, App Attest 기록 전용, workers.dev 끔), D1 마이그레이션 0006까지, 비밀값 `AVATAR_KEY`·`ATTEST_KEY` 설정됨)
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
- 그 저장소의 로컬 `main`은 원격과 갈라져 있었다(2026-11-23). 배포는 `origin/main`의 깨끗한 워크트리에서만 한다. 실제 사이트 배포는 대표 승인 후.

**기기·디스크**
- 외장 볼륨 `/Volumes/BOKKIFilterWork`는 붙어 있고 빌드 잠금은 없다(2026-11-25).
- 시뮬레이터: 평소엔 BOKKI-Filter-Test만. 스토어 촬영용으로 BOKKI-Filter-iPad13, BOKKI-Filter-Duo(iOS 27.1, 2026-11-23 대표 승인으로 만듦, 남겨 둠)가 있다.

## 바로 할 수 있는 일 (추천 순)

1. 출시 직후 확인: Cloudflare Rate limiting·Access 허용 대상, 마켓 동작, 홈페이지의 App Store 링크.
2. 출시본 이후 변경(Blur 등)을 [todo.md](todo.md) 5.2대로 실기기에서 확인하고 다음 버전을 TestFlight에 올린다.
3. todo.md 3의 마켓 작업: App Attest 켜기, 기기 내 민감 사진 검사(`SensitiveContentAnalysis`).
