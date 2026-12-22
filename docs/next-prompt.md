# 다음 세션 프롬프트

2026-12-23 갱신 · [개발 및 시험 목록](todo.md) · [구조](architecture.md) · [출시](release.md)

## 새 채팅에 붙여 넣기

```text
BOKKI Filter main 개발을 이어서 진행해줘. AGENTS.md, docs/next-prompt.md, docs/todo.md, docs/architecture.md를 읽고 git status와 origin/main을 확인해. 9cc4f65는 마지막 앱 코드 기준이야. 기존 작업과 사용자 데이터를 보존해.

먼저 외장 HDD와 /Volumes/BOKKIFilterWork의 실제 마운트·여유, 공용 작업 일정을 확인해. 빌드에는 공용 lockf -k /tmp/bokki-build.lock과 Filter 전용 잠금, -jobs 1을 사용하고 컴파일 후 공용 잠금을 반환해. 지정 시뮬레이터만 사용해.

todo.md의 다음 시험 순서대로 RC6 중단 영상 시험과 전체 회귀, BYOA 관리 등록과 실제 preview_look 수신, Chart 34 LUT 재열기와 SDR 영상, 기존 편집·앱 연동을 검증해. 11 Pro는 사용 전 알리고 일정·잠금을 확인해. 합성 자료만 쓰고 PIN·Face ID·외부 서비스 승인은 내가 직접 처리해. 개인 미디어 전송과 유료 호출은 하지 마.

실패하면 재현 근거에 따라 수정하고 다시 확인해. Chart AI01은 보류야. 출시 전 개인정보와 남은 실기기 항목을 정리하고 통과·실패·건너뜀·미실행을 구분해 문서를 갱신해. 커밋·푸시·배포·심사 제출은 별도 지시가 있을 때만 해.
```

## Chart → Filter 실기기 기록

2026-12-21 [Chart 시험 기록](<../../BOKKI Color/docs/chart-development.md>)과 외장 결과를 12월 23일 대조했다. 사진 쌍에서 만든 sRGB LUT를 파일로 내보내 Filter 1.0.4(39)에 가져온 뒤 강도 10으로 HEIC를 저장했다. 표는 Seoul 10 직접 출력 대비 평균 ΔE00이다. 인물은 LUT 생성에 사용하지 않았다.

| Chart 1.1.1 빌드 | 기기 | 노을 | 거리 인물 |
|---|---|---:|---:|
| 32 | iPhone 18 Pro Max | 0.659 | 0.989 |
| 34 | iPhone 18 Pro Max | 0.3858 | 0.7742 |
| 34 | iPad Pro | 0.3863 | 0.7733 |

34의 두 LUT는 1,186,312바이트 전체가 같았다. 근거는 `/Volumes/ChartPhoto29/Chart34/evidence/cube-comparison.txt`와 같은 폴더의 phone.txt, results.txt, cross.txt다. 이번에는 기존 기록을 검토했다. 자동 전송이나 영상 결과까지 검증한 것은 아니다.

## 12월 20일 작업 기록과 빌드 근거

**저장소** — `main` `9cc4f6532a83b61c1b4fafd32f795a4a2054eb3d`(Integrate BYOA RC6 and AI preview settings), 2026-12-20 GitHub main 푸시 및 원격 HEAD 일치 확인.  `pickle-bridge/inbox` pending 없음.

**39 이후 BYOA 개발본** — 공용 Swift SDK `1.0.0-rc.6` 고정 원격 의존성(태그·실제 Xcode 해석 커밋 `fe08c2fc8e790b39c65397a39771f3d3676061f7` 일치). 12월 20일 앱·시험 타깃 빌드 성공, 핵심 단위 38/38 통과, AI Agents UI 2건 첫 실행 통과·1건 단독 재실행 통과. 전체 단위·UI 회귀는 아직 완료되지 않았다. 운영 허브는 rc.5 connection-only이며 관리 앱 최신 UI는 타입 검사만 통과한 상태다. 11 Pro에서 이전 개발본의 App Attest 기기 인증·`preview_look` 전용 세션 1건을 운영에서 확인했다. 관리 코드 버튼 문제는 SDK에서 수정했고, Filter의 전면 미리보기 후보 조회와 `bokki-byoa-filter://connect` 직접 설정 연결을 추가했다. 관리 등록·외부 에이전트 실제 호출은 미확인, 상세 검증은 [todo.md](todo.md). 공개 배포 전 개인정보 문서와 사용자 승인 경계를 확인한다. 기본 호스트 공란이며 판매판·TestFlight 39는 기존 버전이다.

**TestFlight 1.0.4(39)** — 원본·룩 비교 위치 안정화, 새 SDR 편집의 서울·오타루·전주·로마·도쿄 장면 분석 및 Chart QR v2 수신. 기존 프로젝트와 HDR은 기존 동작을 유지한다. 실촬영 동일 원본 비교는 사용자 선택 대기.

**38부터 지원** — CAMLOOK1215 촬영 룩 연동, Chart의 BOKKI LOOK QR과 기종별 입력 변환, `bokkifilter://chart` 선택기 연결을 구현했다. 합성 JPEG·HEIC·MOV로 저장본 재열기를 확인했고, Natural DNG와 현상본의 짝이 모호하면 모두 남긴다. 단일 영상 프로젝트는 QR 입력 설정과 Trim을 복원한다. 단일 MOV 재인코딩은 공용 BokkiEncoderCore의 CameraMetadata.swift가 필요하다. Encoder·CAM·Filter·Editor·Color는 [공통 기준](../BOKKI%20Cam/docs/bokki-apps.md)을 확인한다. 판매판과 TestFlight 37에는 포함되지 않았다. 실기기 확인 항목은 [todo.md](todo.md) 3절에 있다.

**Creator 내부 테스트** — Files에서 기기 내부 BOKKI CAM → BOKKI Creator 폴더 또는 단일 .bokkicreator를 연다. Filter는 CAM 프로젝트를 읽기만 한다. TestFlight 38부터 포함한다.

**출시**
- App Store: **1.0.3(35) 판매 중**(2026-12-10 READY_FOR_SALE).
- TestFlight: **1.0.4(39) VALID · 내부 그룹 "BOKKI Filter Team" 노출 확인**(2026-12-18, 커밋 `4e990d7`, ASC build id `a509ce66-9fd7-41e2-9110-c55f363eb224`, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261218T070526Z/verification.json`).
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
- 2026-12-20 추가 정리에서 TestFlight 38 IPA와 67개 파일 SHA-256 일치한 중복 압축 해제본, 종료 빌드의 `.o`/`.swiftmodule`을 제거했다. 서명 앱·배포 IPA·xcresult·RC6 Package.resolved는 보존했고 이미지를 정상 분리·압축하여 물리 203.25MiB 회수했다. 13:02 재확인 외장 HDD 약 261GiB, 내장 약 132GiB 여유이며 다른 세션 정리와 빌드로 변동 중이다. Filter RC6 빌드·선택 시험 후 작업 볼륨을 정상 분리했다. `PreservedEvidence20261220` 및 출시·시험 증거는 보존했다. 재개 직전 공간과 공용 컴파일 상태를 다시 확인한다.
- 11 Pro(AGENTS.md의 공용 기기) 잠금은 11:41 확인 시 보이지 않았다. 과거 22:00 잠금으로 수정 앱 설치가 지연됐으므로 현재 소유자와 일정 재확인 후 사용한다. 18 Pro Max도 기기 일정과 잠금을 동일하게 확인한다. 이전 승인 범위에 맞춰 기존 앱 데이터 보존, 새 시험 자료만 사용한다.
