# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-26. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘. 브랜치는 main 하나다.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md를 읽어.
- 남은 일과 실기기 검증은 docs/todo.md에만 있다.
- 승인된 컨트롤은 docs/approvals.md에 있다.
- 설계는 docs/architecture.md에 있다.

중요: 1.0(빌드 21)은 App Store에서 판매 중이고, 1.0.1(22)이 TestFlight에 있다(심사 제출 전).

시작할 때 git status로 다른 세션의 미커밋 변경이 있는지 보고, 외장 볼륨 /Volumes/BOKKIFilterWork가 붙어 있는지 확인해.

이번에 할 일: 1.0.1(23) TestFlight 업로드를 이어서 해 줘. 내가 2026-11-26에 "빌드 23 올리기"를 요청했고, 옆 세션이 시작했다가 넘기는 것이다.
- 끝난 것: Scripts/testflight_release.sh --check 13개 통과(2913f3b, 작업 트리 깨끗함). 아직 업로드하지 않았다.
- 돌던 것: 같은 코드로 전체 단위 → 서버 → UI 시험을 15:07에 백그라운드로 시작했다. 로그는 /Volumes/BOKKIFilterWork/tmp/b23-unit.log, b23-server.log, b23-ui.log이다.
  넘길 때까지의 결과: 단위 784개 실행 통과(조건부 시험은 건너뜀), 서버 53개 통과·실패 0. UI는 실행 중이었다.
  먼저 /tmp/bokki-filter-build.lock과 pgrep -fl "Scripts/dev.sh"로 아직 도는지 본다. 돌고 있으면 겹쳐 돌리지 말고 기다린다. 중간에 끊겼으면 결과가 없는 것만 다시 돌린다.
  UI 결과는 /Volumes/BOKKIFilterWork/DerivedData/Logs/Test의 최신 xcresult와 ui-last.txt로 확인한다. 실패한 시험은 그것만 다시 돌리고, 계속 실패하면 원인을 보고 올리기 전에 알려 줘.
- 남은 것: 시험 통과 → Scripts/testflight_release.sh(백그라운드) → 업로드 성공, VALID, 내부 그룹 "BOKKI Filter Team" 노출, verification.json 확인 → project.yml의 빌드 번호, release.md의 TestFlight 기록 한 줄, 이 파일의 "지금 상태"를 커밋·푸시.
- TestFlight "테스트할 내용"은 store/whats-new-1.0.1.json과 Scripts/testflight/whats_new_upload.py를 쓴다. 문구에 마켓 사진 기기 저장이 필요한지 먼저 보고, 올리기 전에 --dry-run으로 확인해.
- 심사 제출과 App Store 버전에 빌드를 붙이는 것은 하지 말고 나에게 물어봐.

끝나면 다음을 해 줘.
- 시험 결과를 통과·실패·건너뜀 숫자로 보고해.
- 문서를 갱신해: todo에서 끝낸 것을 지우고, 이 파일의 "지금 상태"를 고쳐.
- 위에 적은 것 밖의 커밋·푸시·서버 배포는 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-26)

**출시**
- **1.0(21)이 App Store에서 판매 중이다**(2026-11-25 App Store Connect 조회: READY_FOR_SALE, 인앱 상품 `trial7`·`unlock` APPROVED, 공개 조회에도 1.0이 나온다). 2026-11-23 제출분이고 승인 후 자동 출시였다.
- 앱은 무료(판매 175개 국가), 7일 체험 + 한 번 구매 잠금 해제.

**코드와 빌드**
- **브랜치**: `main` 하나(로컬·원격 모두). 워크트리·stash 없음.
- **1.0.1(22)이 TestFlight에 있다**(2026-11-26, ce62ba6, VALID, 내부 그룹). 출시본 이후의 변경(HDR 영상 태그, Blur, App Attest 앱 쪽 등)과 Redeem Code 버튼, 그래프·이름 접기 화살표, 일괄 "1 / N" 표시가 들어갔다. 심사 제출은 아직이다. App Store 버전 1.0.1을 만들고(PREPARE_FOR_SUBMISSION, 빌드는 아직 붙이지 않음) 18개 언어 "새로운 기능"과 TestFlight "테스트할 내용"을 넣었다(`store/whats-new-1.0.1.json`, `Scripts/testflight/whats_new_upload.py`).
- **가격**: Pro 잠금 해제를 $1.99(한국 ₩3,300)로 내렸다(2026-11-26, App Store Connect, 대표 결정). 앱은 `displayPrice`만 보여 줘 업데이트 없이 반영된다.
- **오퍼 코드**: `unlock`에 무료 오퍼 "Friends and testers"와 직접 정한 코드 1개(500명, 기한 없음)를 만들었다(release.md). 만든 직후 등록은 "구입할 수 없음"이었다(반영까지 최대 1시간). 다시 시도한 결과는 아직 모른다.
- **마켓 사진 속도**(2026-11-26): 서버는 사진을 Cloudflare 캐시에서 내준다(배포함). 앱은 받은 사진을 기기에 남긴다(`PhotoShelf`, 다음 빌드부터).
- **테스트**(2026-11-26): 단위 784개 모두 통과. UI 44개: 전체 실행에서 34개 통과·9개 건너뜀·1개 실패(시험 문제, 고친 뒤 다시 통과). 서버 53개(2026-11-26).
- **TestFlight**: 마지막 빌드는 1.0.1(22). 기록은 [release.md](release.md) "TestFlight 기록".
- **대표 아이폰 18 Pro Max**(00008160-000E195A1140000A)에는 2026-11-21 무렵의 디버그 빌드가 깔려 있다(`BOKKI_MARKET_URL` 지정). 그 뒤 새로 깔았는지는 확인하지 않았다.

**서버** (`https://market.bokkiyaw.com`, 마지막 배포 버전 3d39ad7e-31da-473c-b827-5bcc740778b0(2026-11-26, 마켓 사진 엣지 캐시; 그 전 6159e141은 App Attest 기록 전용, workers.dev 끔), D1 마이그레이션 0006까지, 비밀값 `AVATAR_KEY`·`ATTEST_KEY` 설정됨)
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
2. 1.0.1(23)을 TestFlight에 올리고(위 프롬프트), 그 빌드를 [todo.md](todo.md) 5.2대로 실기기에서 확인한 뒤 심사 제출을 정한다. 제출 전에 App Attest 저장 값의 개인정보 라벨·방침 표기를 확인한다(todo.md 3).
3. todo.md 3의 마켓 작업: App Attest 켜기, 기기 내 민감 사진 검사(`SensitiveContentAnalysis`).
