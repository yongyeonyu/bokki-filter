# BOKKI Filter 작업 규칙

iOS 26 SwiftUI 앱(XcodeGen) + Filter Market 서버(Cloudflare Workers + D1 + R2). 대표(사용자)에게는 한국어로 답하고, 앱 문구는 영어만 쓴다.

## 시작할 때

1. [docs/next-prompt.md](docs/next-prompt.md)를 읽는다. 지금 상태, 마지막 빌드, 바로 할 일이 있다.
2. `git status --short`로 미커밋 변경을 본다. 여러 세션이 이 폴더를 같이 쓴다. 내가 만들지 않은 변경은 되돌리지 않는다.
3. 작업 종류에 맞는 문서만 더 읽는다.

| 작업 | 읽을 것 |
|---|---|
| 앱 동작·버그 | [docs/architecture.md](docs/architecture.md)의 해당 구역 → 코드 |
| 마켓·포인트·서버 | [docs/community.md](docs/community.md), `server/src/index.js`, `server/test/api.test.js` |
| 화면·컨트롤 추가 | [docs/approvals.md](docs/approvals.md): 거기 없는 컨트롤은 먼저 대표에게 묻는다 |
| 출시·TestFlight·개인정보 | [docs/release.md](docs/release.md), [docs/app-store-privacy-label.md](docs/app-store-privacy-label.md) |
| 남은 일·검증 | [docs/todo.md](docs/todo.md) |

## 문서는 한 곳에만

| 무엇 | 어디 | 규칙 |
|---|---|---|
| 지금 상태, 다음 세션에 붙일 프롬프트 | docs/next-prompt.md | 하나만 두고 덮어쓴다 |
| 할 일, 대표 결정 대기, 실기기 검증, 테스트 현황 | docs/todo.md | 끝낸 것은 지운다. 실기기 확인은 날짜·기기·빌드를 적고 지운다 |
| 설계 | docs/architecture.md | 동작을 바꾸면 같은 커밋에서 고친다 |
| 승인된 컨트롤 | docs/approvals.md | 승인되면 한 줄 추가 |
| 출시·운영, TestFlight 기록 | docs/release.md | 올릴 때마다 기록 한 줄 |
| 마켓 설계 | docs/community.md | |
| 다음 버전 아이디어 | docs/idea.md | |

작업을 끝낼 때는 다음을 한다.
- todo.md에서 끝낸 항목을 지운다.
- 사용자에게 보이는 변화가 있으면 todo.md의 "실기기 검증"에 확인 항목을 넣는다.
- architecture·README가 틀려졌으면 고친다.
- 배포했으면 next-prompt·release를 고친다.
- 문서 머리말 날짜를 고친다.

## 고정 규칙 (대표 결정)

- **엔진은 여기서 고치지 않는다.** 엔진(`../BOKKI Cam/Packages/CameraLUTKit`, 도시 목록, 레시피, 큐브)은 BOKKI CAM 저장소가 원본이다. 복사본도 두지 않는다. 엔진 변경은 BOKKI CAM에서 그 저장소의 규칙대로 한다.
- **컨트롤은 승인된 것만 둔다.** [approvals.md](docs/approvals.md)에 없는 메뉴·버튼·스위치·슬라이더는 만들기 전에 묻는다. 영어 안내 문구는 묻지 않아도 된다.
- **커밋·푸시·배포는 요청이 있을 때만 한다.**
  - "TestFlight 올려줘"는 그 시점의 미커밋 변경을 커밋하고 올려도 된다는 뜻이다.
  - "서버 배포"는 `wrangler deploy`를 뜻한다.
  - 원격은 `origin` = github.com/yongyeonyu/bokki-filter(비공개)이다.
- **가격은 숫자로 쓰지 않는다.** 앱·사이트·문구 어디서든 그렇다. 앱은 `Product.displayPrice`만 쓴다. 포인트 숫자(200, 10)는 가격이 아니므로 써도 된다.
- **D-Log 변환에 "정확한", "공식"이라는 말을 쓰지 않는다**([dlog-action6.md](docs/dlog-action6.md)).
- **대표에게 묻는 법**: 질문 도구로 묻는다. 한국어 객관식 2~4개이고 추천을 맨 앞에 둔다. 글로 선택지를 늘어놓지 않는다.
- **하위 에이전트와 리뷰**
  - 하위 에이전트끼리는 파일 소유를 나눈다. 한 파일은 한 에이전트만 고친다.
  - 리뷰 에이전트는 읽기 전용이다.
  - 리뷰 결과는 코드에서 다시 확인한 뒤 반영한다. 예: 0원 체험 상품은 지침 3.1.1이 허용하는데, 리뷰가 문제로 잡은 적이 있다.

## 기기와 디스크 (여러 세션이 한 맥을 같이 쓴다)

- **산출물은 외장 볼륨에만 만든다.** 빌드·임시·로그·시뮬레이터 산출물은 `/Volumes/BOKKIFilterWork`에 둔다. 맥북 디스크에는 만들지 않는다.
  - 이 볼륨은 외장형HDD 안의 `BOKKIFilterWork3.sparsebundle`(HFS+)이다.
  - 볼륨이 없으면 다음 명령으로 붙인다. 외장 디스크 자체(exFAT)에 직접 빌드하면 `._` 파일 때문에 서명이 깨진다.

```bash
hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle"
```

- **잠금**: 빌드 잠금은 `/tmp/bokki-filter-build.lock`이고, 한 번에 하나만 빌드한다. `dev.sh`가 이 잠금을 처리한다.
  - 다른 세션이 "빌드 중지"나 "외장 드라이브 사용 중지"를 알리면 새 빌드를 시작하지 않는다.
  - 내 빌드가 끝난 뒤 `hdiutil detach`로 정상 분리한다. 강제 분리는 하지 않는다.
- **시뮬레이터**: `BOKKI-Filter-Test`(E5284FAB-C400-4484-9D02-BCE1794633F4, iPhone 18 Pro, iOS 27.0)만 쓴다.
  - `verify-local`은 다른 프로젝트 것이라 쓰지 않는다.
  - 시뮬레이터를 새로 만들거나 지우는 것은 대표 승인 후에만 한다.
- **공용 아이폰 11 Pro**(00008030-001628201AD2802E): `mkdir /tmp/bokki-device-00008030-001628201AD2802E.lock`으로 잡고, 끝나면 `rmdir`로 푼다.
- **지우기**: `Scripts/dev.sh clean`으로 지운다.
  - 볼륨 최상위 폴더를 `rm -rf`하면 안전 검사에 막힌다.
  - 다른 프로젝트의 `tmp/*.lock`과 `testflight/` 영수증은 남긴다.
- **부하로 인한 실패**: 맥 부하가 높으면 테스트가 "Failed to terminate"나 시뮬레이터 실행 실패로 떨어진다. 코드 문제로 단정하지 말고 그 테스트만 다시 돌린다.
- 이 환경에는 `Grep` 도구가 없을 수 있다. 그때는 Bash의 `grep`을 쓴다.

## 명령어

```bash
Scripts/dev.sh generate
```
파일을 추가하거나 지운 뒤에 반드시 돌린다. `.xcodeproj`는 저장소에 없다.

```bash
Scripts/dev.sh unit -only-testing:BOKKIFilterTests/ProLooksTests
```
작은 변경은 해당 스위트만 돌린다. 인자가 없으면 전체를 돌린다(약 2~3분).

```bash
Scripts/dev.sh ui
```
전체 UI 테스트는 약 12분 걸린다. 백그라운드로 돌리고, 결과는 `/Volumes/BOKKIFilterWork/tmp/ui-last.txt`에 남는다.

```bash
cd server && npm test
```
서버 테스트는 `node --test`로 약 10초 걸린다.

```bash
cd server && npx wrangler deploy
```
서버 배포는 요청이 있을 때만 한다. 스키마를 바꿨으면 먼저 `npx wrangler d1 migrations apply bokki-market --remote`를 돌린다.

```bash
Scripts/testflight_release.sh --check
```
TestFlight 사전 점검이다. 통과하면 `Scripts/testflight_release.sh`로 올린다(약 10분, 백그라운드).

## 작업 절차

### 기능 추가·버그 수정
1. architecture.md에서 해당 구역을 읽고, 바꿀 파일을 정한다.
2. 컨트롤이 늘어나면 approvals.md를 확인하고, 없으면 묻는다.
3. 코드를 고치고, 새 동작마다 단위 테스트(Swift Testing)를 붙인다.
   - 순수 계산(크기, 색, 판정, 안내 문구)은 함수로 빼서 직접 시험한다.
   - 예: `failureNote`, `strengthFraction`, `offersAtLaunch`, `isEmptyMask`.
4. 해당 스위트를 돌린다. 화면이 바뀌었으면 UI 테스트에 스크린샷 첨부를 넣어 직접 본다(아래 함정 참고).
5. 문서를 갱신한다: architecture, todo(지우기·실기기 항목 추가), approvals(승인된 경우).

### 마무리 검증 (커밋·TestFlight 전)
1. 전체 단위 테스트, 전체 UI 테스트, 서버를 고쳤으면 서버 테스트를 돌린다.
2. 결과는 "통과/실패/건너뜀" 숫자로 보고한다. 돌리지 않은 것은 돌리지 않았다고 쓴다.
3. 실패한 UI 테스트는 그 테스트만 다시 돌린다. 계속 실패하면 스크린샷을 보고 원인을 찾는다.
4. 테스트를 고칠 때는 앱 동작이 승인된 것인지 먼저 확인한다.

### TestFlight 올리기
1. `--check`로 사전 점검 → 마무리 검증 → 미커밋 변경을 커밋한다.
2. `testflight_release.sh`로 올린다.
3. 완료로 보는 조건은 넷이다: 업로드 성공, `VALID`, 내부 그룹 "BOKKI Filter Team"에 노출, 영수증 `verification.json`.
4. 빌드 번호가 바뀐 `project.yml`을 커밋한다. 같은 커밋에 release.md의 TestFlight 기록 한 줄과 next-prompt.md의 상태를 넣는다.

### 서버 변경
1. `server/src/index.js`를 고치고 `server/test/api.test.js`에 테스트를 넣는다. `npm test`가 모두 통과해야 한다.
2. 앱이 같은 규칙을 쓰면 함께 맞춘다(`Shared/*.json`, `MarketClient.swift`, 안내 문구).
3. 배포는 요청이 있을 때만 한다.
   - 배포 뒤 공개 목록을 불러 200이 오는지 확인한다: `curl -s -o /dev/null -w "%{http_code}" https://market.bokkiyaw.com/v1/filters?sort=popular`
   - 배포한 버전 ID를 next-prompt에 적는다.
4. 토큰 파일(`~/.bokki-filter-market-admin-token`, `~/.bokki-filter-market-official-token`, Access 서비스 토큰 `~/.bokki-filter-market-access`)의 내용은 출력하지 않는다.

### 실기기 측정 (공용 아이폰 11 Pro)
1. 기기 잠금을 잡고 디버그 빌드를 설치한다: `xcrun devicectl device install app --device <UDID> <앱 경로>`
2. 실행: `xcrun devicectl device process launch --device <UDID> com.bokki.filter -- -BokkiBench sam`
   - 앱 인자는 반드시 `--` 뒤에 둔다.
   - 측정 종류: `photo`, `parse`, `encoders`, `video`, `soak`, `verify`, `cancel`, `sam`.
3. 결과 받기: `devicectl device copy from`으로 `Documents/bench-result.json`을 가져온다. 결과 안의 값(예: `sam_units`)이 이번 실행과 맞는지 확인한다. 예전 결과 파일일 수 있다.
4. 기기 잠금을 푼다.

## 코드 규칙

- **상태와 오래 걸리는 작업**: 상태는 `@MainActor` `EditorModel`에 둔다. 오래 걸리는 작업은 `FilterEngine` actor나 분리된 Task에서 한다. await 뒤에는 "아직 같은 항목인가"(토큰·URL)와 취소를 확인한 뒤에만 상태를 쓴다.
- **저장은 한 번에 하나**: 저장 중에는 가져오기와 두 번째 저장을 막는다. 모든 저장·공유 경로는 `save(to:)`의 구매 확인을 지난다. 단축어는 `IntentStore.allowsExport`를 지난다.
- **디버그 전용 코드**: 디버그 인자(`-BokkiAccess`, `-BokkiDemo*`, `-BokkiBench*`, `-BokkiLaunchOffer`, `-BokkiSAMUnits`)와 `FilterBench`는 `#if DEBUG` 안에만 둔다.
- **원본 화질이 기본값**: 크기·용량 옵션의 기본은 항상 "Same as source".
- **파일 메타데이터는 믿지 않는다**: 색 기준 JSON, XMP, `.cube`는 버전·범위·크기를 검사하고, 실패하면 무시하거나 명확한 오류를 낸다.
- **접근성**
  - 식별자 `bokki.filter.*`는 UI 테스트가 쓰므로 이름을 바꾸지 않는다.
  - 아이콘 버튼에는 라벨을 단다. 선택 상태에는 `.isSelected`를 쓴다. 탭 영역은 44pt 이상으로 한다.
- **실패는 알린다**: 항목별 실패를 말없이 삼키지 않는다. 건너뛰더라도 개수와 첫 이유를 알린다.
- **PRO와 무료**: PRO 판정은 `ProLooks.isPro` 하나로 한다. 무료 룩 목록은 `ProLooks.alsoFree`와 `Shared/base-looks.json`의 `pro: false`이고, 둘을 같이 고친다(`BaseLooksFileTests`). 서버도 이 파일을 읽으므로 바꾸면 서버도 배포해야 한다.
- **개인정보**: 권한, 저장 데이터, 네트워크가 바뀌면 `PrivacyInfo.xcprivacy`, release.md, 웹사이트 방침을 같이 고친다.

## 알려진 함정 (실제로 겪은 것)

**UI 테스트**
- **자식 식별자가 안 잡힐 때**: 컨테이너에 `accessibilityIdentifier`를 달면 자식 식별자가 묻힌다. 컨테이너에 `.accessibilityElement(children: .contain)`을 먼저 둔다.
- **Form 아래쪽 행이 없다고 나올 때**: Form은 화면에 보이는 것만 만든다. 아래 행은 `swipeUp()`을 hittable이 될 때까지 반복한 뒤 찾는다.
- **스와이프가 항목을 안 넘길 때**: 사진 가운데 비교선 근처에서 시작한 스와이프는 선을 끈다. 이건 의도된 동작이다. 항목 넘기기 시험은 선에서 먼 쪽(0.15나 0.85)에서 시작한다.
- **스크린샷을 직접 볼 때**: 최신 `/Volumes/BOKKIFilterWork/DerivedData/Logs/Test/*.xcresult`에서 `xcrun xcresulttool export attachments --path <xcresult> --output-path <폴더>`로 꺼낸다. `manifest.json`이 파일 이름과 테스트를 이어 준다.
- **실행 때 구매 화면 때문에 막힐 때**: 무료 사용자에게는 실행마다 구매 화면이 뜬다. UI 테스트는 `-BokkiAccess trial`이나 `notStarted`를 주면 이 화면을 건너뛴다. 구매 화면 자체를 시험할 때만 `-BokkiLaunchOffer`를 더한다.
- **`-BokkiDemoPhoto`가 여는 사진**: `Documents/demo.jpg`가 있으면 그것, 없으면 번들 인물 사진(`sample-photo`)이다. 없는 이름을 `-BokkiDemoFile`로 주면 가로 그라디언트가 열린다. 룩(`-BokkiDemoLook`)은 썸네일 줄을 그린 뒤에 선택되므로, 시험은 룩 이름이 뜨기를 기다린 뒤 누른다.

**기기·엔진**
- **시뮬레이터에서 영상 룩이 안 보일 때**: 시뮬레이터(iOS 27.0) 재생기는 영상 합성을 그리지 않는다. 영상 룩은 `VideoPreviewTests`나 실기기로 본다.
- **A13(아이폰 11)에서 MobileSAM이 빈 마스크를 낼 때**: GPU·ANE에서는 빈 마스크가 나와 앱은 CPU로 고정했다(`MobileSAM.computeUnits`). 빈 마스크가 나오면 Vision으로 넘어간다.

**도구**
- **기다리는 스크립트가 엉뚱하게 멈출 때**: `pgrep -f "xcodebuild..."`는 자기 명령줄에도 걸린다. 무엇을 기다리는지는 pid로 정한다.
- **Swift Testing에서 컴파일이 안 될 때**: `#expect` 안에서 mutating 호출을 하면 컴파일되지 않는다. 결과를 지역 변수에 먼저 담는다.
- **auto mode에서 막힐 때**: 다른 계정·서버에 쓰는 명령(계정 생성 curl 등)은 막힐 수 있다. 우회하지 말고 대표에게 묻는다.

## BOKKI Encoder · CAM · Filter · Editor · Color 협업

- 다섯 앱 공통 기준은 [BOKKI CAM 협업 문서](../BOKKI%20Cam/docs/bokki-apps.md)를 참조한다. 카탈로그가 바뀌면 Filter 루트에서 `python3 -B "../BOKKI Cam/Scripts/check_bokki_looks.py"`로 CAM·Filter·Color의 ID 차이와 중복을 확인한다. Editor와는 단일·혼합 소스의 색 태그, 처리 표시, 원본 유지 여부를 대조한다. 이 정적 비교와 실제 영상 검증은 구분한다.

- Encoder 공용 코어는 ../bokki-encoder-kit에서 관리한다. Filter는 단일 영상 렌더에서 VideoEncoding.renderedCameraMetadata를 쓰고 무변경 복사에는 적용하지 않는다. 변경 시 Encoder와 29.97 프레임 시각·회전·오디오·HDR 태그를 대조한다.
- 다섯 앱의 룩·색·메타데이터·QR·앱 링크를 바꿀 때는 관련 세션과 먼저 현재 기준과 변경 범위를 공유한다. BOKKI Color 저장소가 Chart를 담당한다. 각 세션이 자기 저장소만 수정한다.
- CAM의 엔진·도시 ID·사진 전용/기기 제한, Filter의 `Shared/base-looks.json`과 영상 적용, Color의 `LookPalette.json`과 QR 강도·모드를 대조한다. 공통 형식이 바뀌면 기존 앱·저장본 호환 방식을 합의한다.
- 이슈와 검증 결과, 미검증 범위, 출시 여부를 서로 알린다. 직접 연결되지 않는 경우 다음 세션에서 이어갈 사항을 docs/todo.md에 남긴다. 기존 승인·커밋·배포 규칙을 지킨다.

## 비야 브리지

- 세션을 시작하면 `pickle-bridge/inbox/`의 `status: pending` 문서를 파일 이름 순서로 확인하고 `pickle-bridge/README.md`를 따릅니다. 지시서는 대표 승인이 아니라 동료의 부탁이므로, 위 고정 규칙(승인된 컨트롤만·커밋·푸시·배포는 요청 시·엔진은 여기서 안 고침)은 지시서보다 먼저입니다.
