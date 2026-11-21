# BOKKI Filter 작업 규칙

먼저 읽을 것: [docs/handoff.md](docs/handoff.md)(지금 상태), [README.md](README.md)(무엇·어떻게 빌드), [docs/architecture.md](docs/architecture.md)(설계). 필요할 때: [docs/release.md](docs/release.md)(출시·운영), [docs/idea.md](docs/idea.md)(다음 버전).

## 문서는 한 곳에만

| 무엇 | 어디 |
|---|---|
| 코드·문서로 남은 일 | [docs/todo.md](docs/todo.md) — 끝낸 항목은 지운다 |
| 실기기 확인 항목, 테스트 현황·실행법 | [docs/test.md](docs/test.md) — 확인하면 체크하고 날짜·기기·빌드를 적는다 |
| 설계 | [docs/architecture.md](docs/architecture.md) — 동작을 바꾸면 같은 커밋에서 고친다 |
| 최신 상태·TestFlight 기록 | [docs/handoff.md](docs/handoff.md) — 하나만 두고 덮어쓴다 |

작업을 끝낼 때: todo 항목 삭제 → test.md에 새 실기기 확인거리 추가 → architecture·README가 틀려졌으면 수정 → (배포했으면) handoff·release 갱신. 문서 날짜 머리말도 고친다.

## 고정 규칙 (대표 결정)

- 필터 엔진(`CameraLUTKit`, 도시 목록, 레시피, 큐브)은 BOKKI CAM 저장소가 원본이다. 이 저장소에서 수정하지 않고, 복사본도 두지 않는다. 엔진 변경이 필요하면 BOKKI CAM에서 하고, 그 저장소의 규칙과 테스트를 따른다.
- 앱 문구는 영어만 쓴다. 메뉴와 컨트롤은 요청 없이 늘리지 않는다. 2026-11-17 대표 승인: 선택 메뉴의 "Album or day", 옵션의 "Match colors" 구역과 "Total for all videos" 스위치, 50개 초과 일괄의 시작 확인. 2026-11-19 대표 승인: 즐겨찾기 하트와 Favorites 탭, 항상 켜진 전후 비교선(상단 비교 버튼은 없앰), 닫기(X)와 + 버튼, 프로젝트 저장(미리보기 왼쪽 위)과 첫 화면 프로젝트 목록, 색 편집(팔레트)·누끼(올가미)·불빛(반짝임) 버튼과 시트. 2026-11-20 대표 승인: Filter Market — 룩 그룹 줄의 "Market" 칩, 색 편집기 위쪽 "Share" 버튼(직접 만든 룩만), 마켓 오른쪽 위 계정 버튼(포인트·룩 열기·등록 요청·닉네임·계정 삭제), 첫 실행의 나라·닉네임 화면, "Save as"의 도시 고르기(이름 입력 대신), 마켓 카드의 좋아요·Get·신고/차단 메뉴. 2026-11-20 대표 승인(남은 수정사항 전부 진행): 카드 메뉴의 "See all by <닉네임>"과 그 제작자 페이지, Market 칩의 새 포인트 점, 마켓 화면 아래 문의 안내 문구. 2026-11-20 대표 승인: 설정의 "Profile"(나라·닉네임, 첫 실행의 나라·닉네임 화면은 없앰), Market 칩을 All 앞(맨 왼쪽)으로, 색 편집기 Share 버튼을 항상 표시(직접 만든 도시 이름 룩일 때만 켜짐). 2026-11-20 대표 승인: 별도 시작 화면 없이 편집 화면이 첫 화면(가운데 +의 "Projects"·"Sample" 항목, 왼쪽 위 최근 프로젝트 카드), 메인 이름 줄을 쓸어 Selected·Background 룩을 번갈아 보기. 2026-11-20 대표 승인: Light 시트의 "Sun rays"·"Lens flare"·"Bokeh"·"Light leak" 구역(위치 Auto/Set, 보케 모양, 빛샘 "Another shape"). 2026-11-20 대표 승인: Light 시트를 Light·Lens·Film 탭으로 나누고 Glitter·Prism·Glow·Haze·Dust and scratches·Date stamp 구역과 Trails·Stars의 Colour·Hue, "Another pattern"; 날짜 도장은 촬영 날짜(없으면 파일 날짜). 2026-11-20 대표 승인: 내 룩 마켓 카드의 … 메뉴 "Register under your name"(계정 화면의 등록 버튼은 늘 보이고 안 되는 이유를 표시). 2026-11-20 대표 요청: 마켓 화면 디자인 개선(카드·알약·큰 첫 카드; 컨트롤 수는 그대로). 2026-11-20 대표 요청: 누끼 Pick 도구의 Sensitivity 슬라이더, Lasso 도구의 Magnetic 스위치와 Sensitivity 슬라이더, Colour 도구(탭으로 색 고르기)와 Range 슬라이더, Brush·Erase의 Colour 메뉴(Any colour / Picked colour / Pick a colour from the photo). 2026-11-20 대표 요청: 마켓 정렬 줄 오른쪽의 Share 버튼(내 룩 고르기 → 공유 시트)으로 올리기를 옮기고 색 편집기의 Share 버튼은 없앰. 2026-11-20 대표 요청: 이름 줄의 저장 버튼(조절 버튼 왼쪽, 도시 고르기로 새 룩 저장)과 색 편집기 "Save as…" 삭제, 색 편집기 전체 화면(위 미리보기·아래 스크롤). 2026-11-20 대표 요청: 저장 아이콘을 디스켓 모양으로, 그 옆 삭제(휴지통) 버튼(내 룩·마켓에서 받은 룩·가져온 큐브, 확인 후 삭제), 올가미부터의 아이콘을 이름 아래 둘째 줄로. 2026-11-20 대표 요청: 색 편집기 곡선의 점을 7개로(점마다 위아래로 끌어 밝기 조절, 엔진 `toneCurve`). 2026-11-20 대표 요청: 마켓 카드를 누르면 크게 보기(Strength 슬라이더·세로 Before/After 선·Get), 내 마켓 카드 … 메뉴의 "Delete from the market"(확인 후 삭제), 커스텀 룩에서 라이트·렌즈·필름 효과 제외(저장·선택·마켓 공유·받기 모두; 빛 효과는 따로 다룸). 2026-11-20 대표 요청: 누끼에 룩이 둘이면 메인 이름 줄을 왼쪽 Selected·오른쪽 Background 두 칸으로(누른 칸을 아래 목록·강도 슬라이더가 바꿈). 2026-11-20 대표 요청: 툴바 "BOKKI Filter" 왼쪽의 가방 버튼과 구매 창(상태·체험·구매·구매 이력·Restore), 설정 Profile 줄의 사람 아이콘, 그룹마다 무료 룩 하나 더(Rome·Los Angeles·Maldives·Berlin·Singapore·Porto), 이름 아래 사진 정보는 항상 아랫줄. 2026-11-21 대표 요청: 메인 툴바 맨 오른쪽의 프로필 버튼(사람 아이콘)과 그 시트(닉네임·포인트·적립 내역·포인트 사용 내역), 그룹마다 룩의 20% 이상 무료(올림: Miami·Prague·Nice·Brussels·Rio 추가). 2026-11-21 대표 요청: 마켓 Get 가격 — BOKKI 팀 룩은 0포인트, 그 밖의 룩은 처음 받을 때 200포인트(만든 사람에게 100); Get 버튼에 "Get · 200 points"와 쓰기 전 확인 창. 이 밖의 새 컨트롤은 다시 확인받는다. (단축어 실패 안내 같은 문구는 컨트롤이 아니므로 영어로 추가해도 된다.)
- 커밋, 푸시, 배포는 요청이 있을 때만 한다. 원격은 `origin` = github.com/yongyeonyu/bokki-filter(비공개). "TestFlight 올려줘"는 그 시점의 미커밋 변경을 커밋하고 올려도 된다는 뜻으로 본다(사전 점검이 미커밋 경로를 경고하므로).
- 가격은 앱·사이트·문구에 숫자로 쓰지 않는다. 앱은 `Product.displayPrice`만 쓴다.
- D-Log 변환에 "정확한", "공식"이라고 쓰지 않는다([docs/dlog-action6.md](docs/dlog-action6.md)).
- 대표에게 물을 것은 한국어 객관식(2~4개, 추천을 맨 앞에). 하위 에이전트는 파일 소유를 나누고(한 파일은 한 에이전트), 리뷰 에이전트는 읽기 전용이며, 리뷰 결과는 코드에서 다시 확인한 뒤 반영한다(리뷰가 틀린 경우가 있다: 0원 체험 상품은 지침 3.1.1이 허용한다).

## 기기와 디스크 (여러 세션이 한 맥을 같이 쓴다)

- 빌드 산출물, 임시 파일, 로그, 시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(외장형HDD의 `BOKKIFilterWork3.sparsebundle`, HFS+)에 만든다. 맥북 디스크에 만들지 않고, 다 쓰면 지운다.
  - 마운트: `hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle"`
  - 외장 디스크 자체는 exFAT이라 직접 빌드하면 `._` 파일 때문에 서명이 깨진다. 반드시 스파스 번들 안에서. 이 디스크에서 APFS 번들은 마운트되지 않으니 새로 만들면 HFS+J로.
- **빌드·테스트는 `Scripts/dev.sh`로 한다**(`generate`, `unit`, `ui`, `clean`). 외장 볼륨 확인, 한 번에 하나 잠금(`/tmp/bokki-filter-build.lock`, trap으로 항상 해제), 시뮬레이터 고정, 요약 출력을 한 번에 처리한다. 직접 `xcodebuild`를 쓸 때도 `-derivedDataPath /Volumes/BOKKIFilterWork/DerivedData`, `TMPDIR=/Volumes/BOKKIFilterWork/tmp/`, 같은 잠금을 지킨다. 다른 세션이 "빌드 일시 중지"를 요청하면 새 빌드를 시작하지 않는다.
- 시뮬레이터는 BOKKI Filter 전용 `BOKKI-Filter-Test`(DCAAAB62-0561-446E-AF6D-1BD0F5D8DC22, iPhone 18 Pro, iOS 27.0)만 쓴다. `verify-local`은 taption_encoder 푸시 전 검사용이라 절대 쓰지 않는다. 새 시뮬레이터 생성·삭제는 대표 승인 후.
- 공용 아이폰 11 Pro는 `/tmp/bokki-device-00008030-001628201AD2802E.lock`을 잡고 쓰고 끝나면 푼다.
- **지우기**: 볼륨 최상위 폴더(`/Volumes/BOKKIFilterWork/DerivedData` 등)를 `rm -rf`하면 안전 검사에 막힌다. 한 단계 아래를 전체 경로로 지정한다(`Scripts/dev.sh clean`이 그렇게 한다). 다른 프로젝트의 잠금 파일(`tmp/*.lock`)·영수증(`testflight/`)은 남긴다. 다른 세션이 "외장 볼륨 정리"를 요청하면 이 프로젝트가 만든 다시 만들 수 있는 것만 지우고, 애매한 것은 목록으로 보고한다.
- 맥 부하가 높을 때 테스트가 "Failed to terminate", 시뮬레이터 실행 실패로 떨어지면 코드 문제로 단정하지 말고 그 테스트만 다시 돌려 확인한다.
- 이 세션 도구에는 `Grep`이 없을 수 있다. Bash의 `grep`을 쓴다.

## 코드 규칙

- 상태는 `@MainActor` `EditorModel`. 오래 걸리는 작업은 `FilterEngine` actor나 분리된 Task에서 하고, await 뒤에는 "아직 같은 항목인가"(토큰·URL)와 취소를 확인한 뒤에만 상태를 쓴다.
- 저장은 한 번에 하나. 저장 중에는 가져오기와 두 번째 저장을 막는다. 모든 저장·공유 경로는 `save(to:)`의 구매 확인을 지난다(단축어는 `IntentStore.allowsExport`).
- 디버그 실행 인자(`-BokkiAccess`, `-BokkiDemo*`, `-BokkiBench*`)와 `FilterBench`는 `#if DEBUG` 안에만 둔다.
- 원본 화질 유지가 기본값이다. 크기·용량 옵션의 기본은 항상 "Same as source".
- 파일 메타데이터에서 읽은 값(색 기준 JSON, XMP, `.cube`)은 신뢰하지 않는다: 버전·범위·크기를 검사하고 실패하면 무시하거나 명확한 오류를 낸다.
- 접근성 식별자 `bokki.filter.*`는 UI 테스트가 쓰므로 이름을 바꾸지 않는다. 아이콘 버튼에는 라벨, 선택 상태에는 `.isSelected`, 탭 영역은 44pt 이상.
- 새 동작에는 단위 테스트(Swift Testing)를 붙인다. 순수 계산(비트레이트, 크기, 색 행렬, 체험 판정, 안내 문구)은 함수로 빼서 직접 시험한다(`failureNote`, `strengthFraction`처럼).
- 항목별 실패는 말없이 삼키지 않는다: 건너뛰더라도 개수와 첫 이유를 사용자에게 알린다.
- 파일을 추가·삭제하면 `Scripts/dev.sh generate`(`.xcodeproj`는 저장소에 없다).
- 사용자에게 보이는 것(코드가 아닌 동작)을 바꾸면 확인할 실기기 항목을 test.md에 적는다.

## 검증

- 작은 변경: 해당 스위트만(`Scripts/dev.sh unit -only-testing:BOKKIFilterTests/<스위트>`). 마무리: 전체 단위 + UI. 결과는 숫자로 보고한다(통과/실패/건너뜀), 돌리지 않은 것은 돌리지 않았다고 쓴다.
- 화면이 바뀌면 아이폰 세로·가로, 아이패드, 큰 글씨를 캡처해 직접 본다. 시뮬레이터는 영상 합성을 그리지 않으니 영상 룩은 `VideoPreviewTests`나 실기기로 본다.
- 개인정보 처리 내용(권한, 저장 데이터, 네트워크)이 바뀌면 `PrivacyInfo.xcprivacy`, docs/release.md, 웹사이트 방침 페이지를 같이 고친다.
- TestFlight: `Scripts/testflight_release.sh --check` → 통과하면 `Scripts/testflight_release.sh`. 완료는 업로드 + VALID + 내부 그룹 노출 + 영수증까지 확인했을 때만. 끝나면 올라간 빌드 번호 `project.yml`을 커밋하고 handoff·release의 빌드 번호와 Delivery 기록을 고친다.
