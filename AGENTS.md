# BOKKI Filter 작업 규칙

먼저 읽을 것: [README.md](README.md)(무엇·어떻게 빌드), [docs/architecture.md](docs/architecture.md)(설계), [docs/release.md](docs/release.md)(출시·운영), [docs/todo.md](docs/todo.md)(남은 일 — 여기에만 적고, 끝낸 항목은 지운다).

## 고정 규칙

- 필터 엔진(`CameraLUTKit`, 도시 목록, 레시피, 큐브)은 BOKKI CAM 저장소가 원본이다. 이 저장소에서 수정하지 않고, 복사본도 두지 않는다. 엔진 변경이 필요하면 BOKKI CAM에서 하고, 그 저장소의 규칙과 테스트를 따른다.
- 앱 문구는 영어만 쓴다. 메뉴와 컨트롤은 요청 없이 늘리지 않는다. 2026-11-17 대표 승인으로 추가된 것: 전후 비교 버튼(`bokki.filter.compare`), 선택 메뉴의 "Album or day", 옵션의 "Match colors" 구역과 "Total for all videos" 스위치, 50개 초과 일괄의 시작 확인. 이 밖의 새 컨트롤은 다시 확인받는다.
- 커밋, 푸시, 배포는 요청이 있을 때만 한다. 원격은 `origin` = github.com/yongyeonyu/bokki-filter(비공개).
- 가격은 앱·사이트·문구에 숫자로 쓰지 않는다. 앱은 `Product.displayPrice`만 쓴다.
- D-Log 변환에 "정확한", "공식"이라고 쓰지 않는다([docs/dlog-action6.md](docs/dlog-action6.md)).

## 기기와 디스크 (여러 세션이 한 맥을 같이 쓴다)

- 빌드 산출물, 임시 파일, 로그, 시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(외장형HDD의 `BOKKIFilterWork3.sparsebundle`, HFS+)에 만든다. 맥북 디스크에 만들지 않고, 다 쓰면 지운다.
  - 마운트: `hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle"`
  - `-derivedDataPath /Volumes/BOKKIFilterWork/DerivedData`, `TMPDIR=/Volumes/BOKKIFilterWork/tmp/`
  - 외장 디스크 자체는 exFAT이라 직접 빌드하면 `._` 파일 때문에 서명이 깨진다. 반드시 스파스 번들 안에서. 이 디스크에서 APFS 번들은 마운트되지 않으니 새로 만들면 HFS+J로.
- 시뮬레이터는 BOKKI Filter 전용 `BOKKI-Filter-Test`(DCAAAB62-0561-446E-AF6D-1BD0F5D8DC22, iPhone 18 Pro, iOS 27.0)만 쓴다. `verify-local`은 taption_encoder 푸시 전 검사용이라 절대 쓰지 않는다. 새 시뮬레이터 생성·삭제는 대표 승인 후.
- 빌드·테스트는 한 번에 하나: `until mkdir /tmp/bokki-filter-build.lock 2>/dev/null; do sleep 20; done` … 끝나면 `rmdir`(trap으로 항상). 다른 세션이 "빌드 일시 중지"를 요청하면 새 빌드를 시작하지 않는다.
- 맥 부하가 높을 때 테스트가 "Failed to terminate", 시뮬레이터 실행 실패로 떨어지면 코드 문제로 단정하지 말고 그 테스트만 다시 돌려 확인한다.

## 코드 규칙

- 상태는 `@MainActor` `EditorModel`. 오래 걸리는 작업은 `FilterEngine` actor나 분리된 Task에서 하고, await 뒤에는 "아직 같은 항목인가"(토큰·URL)와 취소를 확인한 뒤에만 상태를 쓴다.
- 저장은 한 번에 하나. 저장 중에는 가져오기와 두 번째 저장을 막는다. 모든 저장·공유 경로는 `save(to:)`의 구매 확인을 지난다.
- 디버그 실행 인자(`-BokkiAccess`, `-BokkiDemo*`, `-BokkiBench*`)와 `FilterBench`는 `#if DEBUG` 안에만 둔다.
- 원본 화질 유지가 기본값이다. 크기·용량 옵션의 기본은 항상 "Same as source".
- 파일 메타데이터에서 읽은 값(색 기준 JSON, XMP, `.cube`)은 신뢰하지 않는다: 버전·범위·크기를 검사하고 실패하면 무시하거나 명확한 오류를 낸다.
- 접근성 식별자 `bokki.filter.*`는 UI 테스트가 쓰므로 이름을 바꾸지 않는다. 아이콘 버튼에는 라벨, 선택 상태에는 `.isSelected`, 탭 영역은 44pt 이상.
- 새 동작에는 단위 테스트(Swift Testing)를 붙인다. 순수 계산(비트레이트, 크기, 색 행렬, 체험 판정)은 함수로 빼서 직접 시험한다.
- 파일을 추가·삭제하면 `xcodegen generate`.

## 검증

- 빌드 → 해당 테스트 → (끝에) 전체 단위 테스트 + UI 테스트. 결과는 숫자로 보고한다(통과/실패/건너뜀).
- 화면이 바뀌면 아이폰 세로·가로, 아이패드, 큰 글씨를 캡처해 직접 본다.
- 개인정보 처리 내용(권한, 저장 데이터, 네트워크)이 바뀌면 `PrivacyInfo.xcprivacy`, docs/release.md, 웹사이트 방침 페이지를 같이 고친다.
- TestFlight 완료는 업로드 + VALID + 내부 그룹 노출 + 영수증까지 확인했을 때만.

## 여러 에이전트로 나눠 작업할 때

- 파일 소유를 나눈다(한 파일은 한 에이전트). 남의 파일 수정이 필요하면 보고로 넘긴다.
- 리뷰 에이전트는 읽기 전용, 수정 에이전트는 자기 파일만. 리뷰 결과는 코드에서 다시 확인한 뒤 반영한다(리뷰가 틀린 경우가 있다: 예로 0원 체험 상품은 지침 3.1.1이 허용한다).
