# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-12-15(1.0.4(37) PostHog 키 포함 TestFlight VALID·서버 `11b29729`·웹 방침 `469ccc6` 배포 완료). 할 일·실기기 검증·시험 현황은 [todo.md](todo.md)에만, 빌드·배포 기록은 [release.md](release.md)에만, 설계는 [architecture.md](architecture.md)에만 있다. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘.

시작:
1. AGENTS.md를 읽고 규칙을 따른다(한국어 답, 앱 문구는 영어, 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만, 질문은 질문 도구로 한국어 객관식 2~4개·추천 먼저).
2. git status --short. 내가 만들지 않은 변경은 되돌리지 않는다.
3. pickle-bridge/inbox/의 status: pending 문서를 파일 이름 순서로 처리한다(pickle-bridge/README.md).
4. docs/next-prompt.md "지금 상태"와 docs/todo.md를 읽는다.

할 일(순서대로, 세부는 todo.md 해당 절):
1. 1.0.4(37) TestFlight 실기기 검증(todo.md 3.1·3.2): 한국 10종·Korea 칩·장면 태그(A안)·프로스티드 포스터 1단계(Cutout Backdrop 안내 포함)·PostHog Live events 확인·도구 줄/Add Text·카카오톡 링크 등. 공용 아이폰 11 Pro 사용 전 대표 알림·잠금.
2. 1.0.4 심사 제출 전 대표 확인: App Store Connect 앱 개인정보 라벨 3항목(`Product Interaction`·`Performance Data`·`Other Diagnostic Data`, 비연결·비추적) 게시 확인(웹 포털 직접 게시, Apple API 미지원). (`Config/PostHog.local.xcconfig` 설정과 웹 방침 `469ccc6` 배포는 완료.)
3. 카카오톡 OPEN IN APP 버튼: 3.1 실기기 카카오톡 확인이 통과하면 `bokkiyaw-site` `filter/kakao-open` 배포를 대표와 진행한다.

끝나면: 시험 결과를 통과·실패·건너뜀 숫자로 보고(돌리지 않은 것은 돌리지 않았다고), todo.md에서 끝낸 것을 지우고 새 실기기 항목을 넣고, architecture·approvals를 고치고, 이 파일의 "지금 상태"를 덮어쓴다.
```

## 지금 상태 (2026-12-15)

**로컬 개발판 · 미배포** — CAMLOOK1215 촬영 룩 연동, Chart의 BOKKI LOOK QR과 기종별 입력 변환, `bokkifilter://chart` 선택기 연결을 구현했다. 합성 JPEG·HEIC·MOV로 저장본 재열기를 확인했고, Natural DNG와 현상본의 짝이 모호하면 모두 남긴다. 단일 영상 프로젝트는 QR 입력 설정과 Trim을 복원한다. 단일 MOV 재인코딩은 공용 BokkiEncoderCore의 CameraMetadata.swift가 필요하다. Encoder·CAM·Filter·Editor·Color는 [공통 기준](../BOKKI%20Cam/docs/bokki-apps.md)을 확인한다. 판매판과 TestFlight 37에는 포함되지 않았다. 현재 변경에는 다른 세션 작업도 섞여 있다. 실기기 확인 항목은 [todo.md](todo.md) 3절에 있다.

**Creator 개발판** — Files에서 기기 내부 BOKKI CAM → BOKKI Creator 폴더 또는 단일 .bokkicreator를 연다. Filter는 CAM 프로젝트를 읽기만 한다. 현재 판매판·TestFlight와 구분한다.

**출시**
- App Store: **1.0.3(35) 판매 중**(2026-12-10 READY_FOR_SALE).
- TestFlight: **1.0.4(37) VALID · 내부 그룹 "BOKKI Filter Team" 노출 완료**(2026-12-14, 커밋 `df50512` + 로컬 `Config/PostHog.local.xcconfig` 키 포함, ASC build id `5b3e9531-d4b8-4495-9902-b830832cf4fa`, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261214T095234Z/verification.json`). (직전 1.0.4(36)은 키 없는 빌드 `87d0e6b0-190d-41ff-aa9b-ee36c92bd3be`.)
  - 포함 내용: 한국 감성 10종(무료 7·PRO 3), 새 `"Korea"` 그룹 칩, 장면 태그(A안), 프로스티드 포스터 1단계(Cutout Backdrop 흐림·안내 포함), PostHog 분석 SDK(**활성**), 도구 줄 44pt/스크롤·Add Text 포커스·Duo/iPad/Mac 레이아웃.
- 1.0.4 심사 제출 전 남은 것: 실기기 검증(todo.md 3.1·3.2) 및 App Store Connect 앱 개인정보 라벨 3항목 대표 직접 게시.

**main과 시험 (2026-12-14, edfb587 기준)**
- 전체 단위 테스트: **1,259개 중 1,254 통과 · 0 실패 · 5 건너뜀** (`StoreKitTests` 부하 SIGTERM 1건 단독 재실행 13/13 통과).
- 전체 UI 테스트: **63개 중 53 통과 · 0 실패 · 10 건너뜀** (`MarketUITests` 부하 타임아웃 1건 단독 재실행 통과, `korea-chip-scene-tags` 스크린샷 육안 확인 완료).
- 서버 테스트(`cd server && npm test`): **83 통과 · 0 실패 · 0 건너뜀**.

**서버** (`https://market.bokkiyaw.com`)
- 최신 배포: **2026-12-14 Worker `11b29729-8715-4daf-88e3-816ef8910c68`** (한국 10종·무료 7종/PRO 3종 `Shared/base-looks.json` 64종 반영, 서버 83 통과, 공개 목록 HTTP 200 확인). D1 마이그레이션 0008.
- `ATTEST_REQUIRED=0`: 1.0.3 출시 뒤 증명 비율을 보고 대표가 정한다.

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- BOKKI Filter 개인정보 방침(`/privacy/filter/`, `/ko/privacy/filter/`)에 PostHog 익명 분석 문구 반영 및 **프로덕션 배포 완료**(2026-12-14, 커밋 `469ccc6`, `https://d02cfee0.bokkiyaw.pages.dev`).
- 카카오톡 OPEN IN APP 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함)에 있으며, 3.1 실기기 카카오톡 확인 통과 후 배포하기로 확정(2026-12-14).

**기기·디스크**
- 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`에 둔다.
- 시뮬레이터는 `BOKKI-Filter-Test`(`E5284FAB-C400-4484-9D02-BCE1794633F4`, iPhone 18 Pro, iOS 27.0)만 쓴다.
