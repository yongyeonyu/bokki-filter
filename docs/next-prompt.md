# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-11-22. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 이어서 해 줘.

먼저 AGENTS.md를 읽고 규칙을 따라. 그다음 docs/next-prompt.md의 "지금 상태"와 docs/todo.md를 읽어.
- 남은 일과 실기기 검증은 docs/todo.md에만 있다.
- 승인된 컨트롤은 docs/approvals.md에 있다.
- 설계는 docs/architecture.md에 있다.

시작할 때 git status로 다른 세션의 미커밋 변경이 있는지 보고, 외장 볼륨 /Volumes/BOKKIFilterWork가 붙어 있는지 확인해.

이번에 할 일: <여기에 적기. 예: todo.md 3의 App Attest 설계와 구현 / todo.md 5.2 "먼저 볼 것"의 실기기 검증 결과 반영 / 심사 제출 준비>

끝나면 다음을 해 줘.
- 전체 단위·UI 테스트(서버를 고쳤으면 npm test까지)를 돌리고 결과를 숫자로 보고해.
- 문서를 갱신해: todo에서 끝낸 것을 지우고, architecture를 고치고, 이 파일의 "지금 상태"를 고쳐.
- 커밋·푸시·TestFlight·서버 배포는 내가 요청할 때만 해.
```

## 지금 상태 (2026-11-22)

**코드와 빌드**
- **main**: 2462a09(출시 전 전체 점검 수정) 뒤에 2026-11-21 커밋 하나(푸시 끝): 누른 구매 버튼만 도는 표시, 체험 버튼 아래 "Apple will ask you to confirm…" 안내, 실행 때 구매 화면이 홈보다 먼저(launchCover), 프로필 사진(앱·서버, 서버 키 AES-GCM 암호화, 마켓에 공개, 신고 3건 숨김), 무료일 때 PRO 도구 흐리게+안내 한 줄. 결정은 approvals.md 2026-11-21 줄들.
- **테스트(a612fd1)**: 단위 736개, UI 37개 중 31개 통과(건너뜀 6, 실패 0), 서버 45개 통과.
- **TestFlight**: 1.0(21)이 내부 그룹에 있다(a612fd1, 2026-11-22). 1.0(20)에 인라인 Light 패널, 무료는 받은 룩 1개만(색 편집기·저장·Tune은 PRO), 일괄 옆 미리보기가 더해졌다. main의 코드는 모두 들어가 있다. 기록은 [release.md](release.md) "TestFlight 기록"에 있다.
- **대표 아이폰 18 Pro Max**(00008160-000E195A1140000A)에 이 커밋의 디버그 빌드가 깔려 있다. 마켓을 열려고 `BOKKI_MARKET_URL=https://market.bokkiyaw.com`을 xcodebuild 인자로 줘서 빌드했다(디버그는 원래 비어 있음). 샌드박스 계정에 "구입 요청(Ask to Buy)"이 켜져 있어 체험이 허락 대기로 멈춘다(앱 문제 아님).

**서버** (`https://market.bokkiyaw.com`, 마지막 배포 버전 0db03973-871b-4352-804c-72ff3b98f500(2026-11-24, 룩 목록 tokyo_street·hanoi_90s 반영), D1 마이그레이션 0005까지, 비밀값 `AVATAR_KEY` 설정됨)
- 포인트: 좋아요·받기는 쌍마다 10점, 하루 1000점까지.
- Get 가격: BOKKI(staff) 룩은 0, 그 밖은 200포인트이고 만든 사람에게 100이 간다. 다시 받기는 무료.
- `/v1/me`에 포인트 내역(최근 100줄)이 붙는다. 무료 룩 11개는 포인트로 열 수 없다.
- 공식 계정 `BOKKI`가 룩 3개(Busan·Incheon·Daegu)를 올려 두었다. 토큰은 `~/.bokki-filter-market-official-token`에 있고, 내용은 출력하지 않는다.
- `ASC_*` 비밀값이 없어서 등록 요청은 막혀 있다(대표가 할 일).

**스토어와 기기**
- **App Store Connect**: 1.0과 인앱 상품 2개를 2026-11-23 제출했고 심사 대기 중(WAITING_FOR_REVIEW)이다. 문구는 18개 언어(`store/l10n`, `Scripts/testflight/listing_upload.py`)로 올렸다(2026-11-22, 이야기형 소개). 스크린샷 9장(이야기형, 언어별 자막, PRO 상태 전후 비교)을 18개 언어 iPhone 6.7" 세트에 올렸다(2026-11-23, `Scripts/store_shots.py`·`screenshots_upload.py`, 원본은 `store/shots-v2/`). 미리보기 영상(기존 `store/final/preview-iphone.mp4`)은 18개 언어에 붙였다(`preview_upload.py`). iPad 8장·Duo 3장도 18개 언어에 올렸다(Duo는 영상 없음). 인앱 상품 2개는 올라가 있다. 상품 이름(18개 언어), 1.0(21) 빌드 연결, 저작권, 카테고리(Photo & Video), 심사 연락처·메모도 들어가 있다. 남은 것: 개인정보 라벨(대표가 ASC에서), 새 이야기형 영상·헤더 이미지(선택), 심사 제출(대표). 개인정보 라벨은 아직 마켓 반영 전이다.
- **웹사이트**: Filter 제품·지원·개인정보 페이지가 실제 사이트에 배포돼 있다(2026-11-23, 사이트 커밋 d48bb13: 이야기형 소개, 새 스크린샷 6장, 마켓·포인트 FAQ, 사이트맵). ASC의 지원·마케팅·개인정보 URL은 18개 언어 모두 이 페이지를 가리키고, 앱의 구매 화면 링크도 같다. 앱 출시 뒤 제품 페이지에 App Store 링크를 넣는다.
- **기기**: 공용 아이폰 11 Pro에 디버그 빌드가 깔려 있다(Pick CPU 측정용). 기기 잠금은 풀려 있다.

## 바로 할 수 있는 일 (추천 순)

1. 대표가 1.0(20)으로 [todo.md](todo.md) 5.2 "먼저 볼 것"을 확인하면, 그 결과를 반영한다.
3. todo.md 3의 마켓 출시 전 작업을 한다: App Attest, 기기 내 민감 사진 검사(`SensitiveContentAnalysis`).
4. 대표 결정이 필요한 것(todo.md 2)을 질문 도구로 하나씩 묻는다.
