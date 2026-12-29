# BOKKI Filter 출시와 운영

> 2026-12-29 · 한국·미국 공개판 1.0.5(44), 1.0.6(46) 심사 대기.

## 1.0.6(46) 심사 제출

- 2026-12-29 20:10:30 KST 제출. App Store Connect에서 버전과 심사 요청 모두 `WAITING_FOR_REVIEW`, 승인 후 자동 출시(`AFTER_APPROVAL`) 확인.
- 심사 요청 ID `30938242-d60c-4380-9fd9-70c8f20abedd`. [18개 언어 업데이트 문구](../store/whats-new-1.0.6.json)와 [심사 메모](../store/review-notes-1.0.6.txt)를 등록했다.
- 기기마다 달라지는 필터 개수 표기를 빼고 새 편집 화면으로 교체했다. 언어별 iPhone 8장, iPad 8장, iPhone Duo 3장으로 총 54세트 342장의 처리 상태·순서·체크섬을 확인했다. 기존 미리보기 영상 94건은 파일 변경 없이 처리 완료를 확인했다.
- 외장 볼륨 `/Volumes/BOKKIFilterWork/Store106/`의 `backup/`에 교체 전 원본, `render/`에 제출 이미지, `verify.log`에 검증 결과를 보관했다.

[개인정보 응답](app-store-privacy-label.md) · [검증 현황](todo.md)

## App Store Connect

| 항목 | 값 |
|---|---|
| 앱 이름 | BOKKI Filter |
| 앱 레코드 ID | 6835251448 (2026-11-16 생성, 기본 언어 영어(미국), SKU `BOKKIFILTER`) |
| 번들 ID | `com.bokki.filter` (App ID 리소스 55K978RB8S) |
| 팀 | 4FWG8XXYM7 |
| TestFlight 내부 그룹 | BOKKI Filter Team (`3bd82c77-4056-4dea-818f-e7321088391d`) |
| 버전 | `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` — 원본은 `project.yml` |

### 인앱 상품

| 상품 ID | 종류 | 가격 | 표시 이름 |
|---|---|---|---|
| `com.bokki.filter.trial7` | 비소모성 | 무료(0) | 7-day Trial |
| `com.bokki.filter.unlock` | 비소모성 | App Store Connect에서 정함(출시 가격과 나중 가격) | BOKKI Filter Unlock |

- 0원 비소모성 체험은 App Review 지침 3.1.1의 "Non-Consumable IAP at Price Tier 0, named like '14-day Trial'" 방식입니다. 심사 메모에 이 설명을 적습니다.
- 두 상품 모두 가족 공유 끔. 로컬 시험용 값은 `BOKKIFilter/Products.storekit`(앱 타깃에서 제외, 스킴과 테스트에서만 사용).

### 심사 메모

2026-12-28 12:26 KST · 1.0.5(44) 18개 언어 업데이트 문구와 심사 메모 반영 후 제출. WAITING_FOR_REVIEW, 승인 후 자동 출시. [18개 언어 문구](../store/whats-new-1.0.5.json)와 [심사 메모](../store/review-notes-1.0.5.txt). 요청 ID 06011570-2cf5-49e0-b9b3-b61289cdc0ad.

아래 글 뒤에 [app-store-privacy-label.md](app-store-privacy-label.md) 3의 Filter Market 설명(사용자 생성 콘텐츠·포인트)을 붙인다. 2026-11-21에 마켓·워터마크·+ 메뉴 Sample을 반영해 고쳤고, 제출 전에 대표가 읽어 본다.

> BOKKI Filter is free to download. The 7-day trial is the free non-consumable "7-day Trial" (com.bokki.filter.trial7), as described in App Review Guideline 3.1.1. After the trial, previews stay free, a single photo can still be saved or shared with a small BOKKI Filter watermark, and PRO looks, PRO tools (colour editing, light effects, cut-out, projects), videos and batches ask for the one-time unlock (com.bokki.filter.unlock). Purchases, purchase history and Restore Purchases are behind the bag button left of the app name. To try it, tap + in the middle of the screen and choose "Sample" (two photos and a video); Save then offers the free trial. To see the watermark save without the trial, pick one photo from Photos with + instead, keep a look without a PRO badge, and tap Save. Photo and video processing happens on the device. The optional Filter Market (user-shared looks, points) is explained in the notes below.
- **오퍼 코드(2026-11-26 생성)**: `com.bokki.filter.unlock`의 무료 오퍼 "Friends and testers"(모든 고객·175개 지역, 가격 지점 없음), 직접 정한 코드 1개(500명, 기한 없음). 코드 글자는 저장소에 적지 않고 App Store Connect의 Offer Codes에서 본다. 직접 정한 코드는 등록 링크(`https://apps.apple.com/redeem?ctx=offercodes&id=6835251448&code=…`)나 앱의 "Redeem Code"로 쓴다(App Store의 코드 입력 화면은 일회용 코드용). 남은 인원을 막으려면 오퍼나 코드를 Deactivate한다. 이미 등록한 사람의 PRO는 회수되지 않는다. 자체 코드 방식과 심사 중에만 숨기는 스위치는 만들지 않는다(심사 지침 3.1.1·2.3.1).
- **업데이트 문구**: 버전마다 `store/whats-new-<버전>.json`(언어별 "새로운 기능", en-US는 TestFlight "테스트할 내용"에도 씀)을 쓰고 `python3 Scripts/testflight/whats_new_upload.py --version <버전> --build <번호>`로 넣는다. 버전이 없으면 만들지만 빌드 연결과 심사 제출은 하지 않는다. 가격은 쓰지 않는다.

## TestFlight

BOKKI CAM의 파이프라인을 옮겨 왔습니다(`Scripts/testflight_release.sh`, `Scripts/testflight/asc.py`, `adopt-app.sh`, 설정 `Scripts/testflight.env`).

```bash
./Scripts/testflight_release.sh --check
```

```bash
./Scripts/testflight_release.sh
```

- 순서: `xcodegen generate` → 사전 점검 → 빌드 번호 +1(`project.yml`을 고치고 다시 생성) → Release archive → 서명 자산 확인(API 키로 App Store 프로필 생성) → export → 업로드 → `VALID` 대기 → 내부 그룹 추가와 확인 → `verification.json`.
- 완료 판정: 업로드 성공 + `processingState == VALID` + 내부 그룹 빌드 목록에 해당 빌드 + 영수증. 넷 중 하나라도 없으면 완료가 아닙니다.
- 산출물: `/Volumes/BOKKIFilterWork/testflight/<시각>/`(외장 볼륨). 다 쓰면 지웁니다.
- 서명 키: `~/.appstoreconnect/private_keys/AuthKey_AGB82JKGT3.p8`(저장소 밖, 권한 600). 앱 레코드 만들기만 API로 안 됩니다(403) — 웹에서 만들었습니다.
- 빌드 번호를 올린 `project.yml`은 커밋하고, 아래 "TestFlight 기록"에 한 줄을 더합니다.

## 개인정보와 심사 필수 항목

- `BOKKIFilter/PrivacyInfo.xcprivacy`: 추적 없음. 수집 데이터는 Filter Market용 다섯 가지(2026-11-20, Device ID는 2026-11-28 추가): User ID(무작위 계정 id·닉네임·나라), Photos(공유한 룩의 미리보기 두 장, 메타데이터 없이 다시 씀), Other User Content(올린 룩·좋아요·내려받기·신고·등록 요청·포인트), Purchase History(등록 요청 전 서명된 구매 거래를 애플에 확인), Device ID(App Attest 키 식별자·공개키). 모두 계정에 연결, 앱 기능용. 분석(2026-12-09, PHG1208A01) 세 가지 더: Product Interaction·Performance Data·Other Diagnostic Data — 계정에 연결 안 됨, 추적 아님, 목적 분석·앱 기능. 필수 사유 API — UserDefaults(CA92.1), 디스크 용량(E174.1), 시스템 가동 시간(35F9.1, 엔진의 `systemUptime`), 파일 타임스탬프(C617.1). 엔진이나 앱이 새 API를 쓰면 같이 고칩니다.
- 사진 보관함: 저장은 추가 전용 권한(`.addOnly`)만. "Album or day"를 쓸 때만 읽기·쓰기 권한(`.readWrite`)을 요청해 고른 앨범·날짜의 항목을 읽고, 결과를 "<이름> · BOKKI" 앨범에 넣는다. 읽은 항목은 기기 안에서만 처리하고 밖으로 보내지 않는다. 권한이 거부되면 앨범 없이 저장한다.
- 단축어 "Apply Look"(App Intents): 받은 파일을 기기 안에서 필터해 돌려준다. 새로 저장하거나 보내는 데이터 없음.
- 음악 보관함(2026-12-01, 영상 Join): 사용자가 "From Music Library"를 누를 때만 `MPMediaPickerController`가 권한을 묻는다(`NSAppleMusicUsageDescription`). 고른 곡(기기에 받은 것만)은 이어 붙인 영상의 소리로만 쓰고 밖으로 보내지 않는다. 파일 앱에서 고른 음악은 임시 폴더에 복사해 쓴다. 수집 데이터가 아니라 개인정보 라벨은 그대로; 웹사이트 방침에 한 줄 넣을지는 대표 확인.
- `Info.plist`: `ITSAppUsesNonExemptEncryption = NO`, `NSPhotoLibraryAddUsageDescription`, `NSPhotoLibraryUsageDescription`, `NSAppleMusicUsageDescription`, `BGTaskSchedulerPermittedIdentifiers`(`com.bokki.filter.export.*`), `UIBackgroundModes: processing`, 다중 창 끔.
- 2026-12-15 개발판의 Creator 폴더 접근 북마크는 앱 기본 설정에 저장하고 새 폴더 선택 시 교체한다. 단일 파일은 연결할 필요가 없다. CAM이 쓴 프로젝트는 읽기만 한다. Filter 프로젝트를 따로 저장할 때는 해당 Photos 항목의 로컬 식별자를 앱 안에 보관한다. 프로젝트명·경로·식별자·미디어를 네트워크나 분석 이벤트로 내보내지 않는다. 신규 권한이나 수집 항목은 없다.
- 2026-12-15 개발판의 기존 프로젝트 편집 설정에 Trim 구간, LOG 상태, 인식한 BOKKI LOOK v1 설정을 포함한다. 입력 LUT를 프로젝트에 복제하지 않는다. 앱 내부 프로젝트의 보관·삭제 범위와 네트워크 전송 항목은 그대로다.
- 기기에만 남는 사본(2026-11-28 정리): 프로젝트와 자동 저장("Autosave")은 사진·Files 영상의 사본을 `Documents/Projects`에 둔다(사진 앱 영상은 식별자만). 마켓에서 받은 미리보기 사진은 기기에 최대 80MB까지 남긴다(`PhotoShelf`). 어느 것도 밖으로 보내지 않는다.
- App Attest: 서버는 계정마다 키 식별자·공개키·카운터를 두고(계정 삭제 때 함께 삭제), 앱은 키 이름을 이 기기에만 두는 키체인에 둔다. 라벨에서는 "Device ID"로 신고한다(2026-11-28 대표 결정).
- Filter Market 서버(`server/`, Cloudflare): 위 데이터만 저장한다. IP 주소는 저장하지 않고, 계정 만들기 횟수 제한에 날마다 바뀌는 소금을 친 해시만 하루 쓴다. 계정 삭제(앱의 마켓 계정 화면)는 계정·필터·사진·기록을 지운다. 토큰은 해시만 저장한다.
- **분석(PostHog, 2026-12-09, PHG1208A01 대표 2026-12-08)**: `FilterAnalytics`가 익명 사용 기록(`app_open`·`screen_view`·`feature_used`·`error`·`perf`)을 PostHog 미국(`us.i.posthog.com`)으로 보낸다. 설계와 보내지 않는 것은 [architecture.md](architecture.md) "분석". 앱에 끄는 스위치는 없다(승인된 컨트롤만; 고지는 방침·라벨로).
  - **키**: `Config/PostHog.xcconfig`(커밋, 값 비움)가 git이 무시하는 `Config/PostHog.local.xcconfig`를 읽는다. 대표가 맥에서 이 파일을 만들고 `POSTHOG_API_KEY = <프로젝트 키>` 한 줄을 넣는다. 키는 저장소·문서·커밋에 쓰지 않는다. 비어 있으면 SDK를 켜지 않는다. `project.yml`에는 `POSTHOG_API_KEY`를 두지 않는다(빈 값이 xcconfig를 덮는다).
  - TestFlight 39는 분석이 활성화됐다. 웹 방침에 분석 설명을 반영했다. 공개 전 ASC의 분석 세 항목 게시 여부를 재확인한다.
  - 같은 PostHog 프로젝트를 BOKKI 앱들이 같이 쓴다(`app: "bokki-filter"`로 구분). 무료 범위 안에서만 쓰고, 이벤트 100%·세션 리플레이 0%. `screen_view`가 월 20만 건을 넘으면 그때 50%로 낮춘다.
- 계정 토큰: iCloud 키체인(동기화). 같은 Apple 계정의 다른 기기와만 공유되고 우리 서버·분석에는 보내지 않는다. 서버에는 해시만 있다.
- Filter Market 서버: 2026-11-20 첫 배포, 2026-11-21 마이그레이션 0004와 Worker 82c3d57c 배포, 같은 날 프로필 사진(마이그레이션 0005, 비밀값 `AVATAR_KEY`, Worker 4d4bc6bb) 배포, 2026-11-25 App Attest(마이그레이션 0006, 비밀값 `ATTEST_KEY`, `workers_dev = false`, Worker 6159e141-a1c9-4a5a-88e2-2af9b890a292) 배포, 최신 배포는 2026-12-14 Worker 11b29729-8715-4daf-88e3-816ef8910c68(한국 감성 10종·무료 7종/PRO 3종 `Shared/base-looks.json` 64종 반영, edfb587, 서버 83 통과, 공개 목록 200), 그 앞 2026-12-04 Worker be1b3f61-8e6b-4ac3-a590-0d10dd850460(백업 쓰기·지우기 실패를 cron이 고치는 `syncPhotoBackup`, cdfd4d2, 서버 83 통과, 공개 목록 200), 그 앞 2026-12-04 d25dfe93(사진 백업)·b2fc072f(오류 줄)·a6da2dfc(인기순 점수, 마이그레이션 0007), 2026-12-02 1a5d5a86(DER 서명 태그 검사·신고 수·Dublin·Amsterdam 무료, 커밋 e6f939c), 그 앞 2026-12-01 34e2e350-a2da-40f3-9c9b-e074b1064235(코드는 2026-11-30 6df32398과 같음), 주소 `https://market.bokkiyaw.com`(Worker `bokki-filter-market`, D1 `bokki-market`, R2 `bokki-market-photos`). 코드 배포는 `cd server && npx wrangler deploy`, 스키마는 `npx wrangler d1 migrations apply bokki-market --remote`. 빌드 임시 파일은 `TMPDIR=/Volumes/BOKKIFilterWork/tmp/`. 공식 계정 `BOKKI`(KR, id ba264353cac0e278158bd0f2; 사용자 닉네임으로는 막힌 이름이라 D1에서 바꿈), 토큰은 `~/.bokki-filter-market-official-token`(권한 600). 2026-11-20 이 계정으로 일반 LUT 3개(Busan 스플릿 톤, Incheon 차가운 크롬, Daegu 바랜 세이지 매트)를 올림; 사진·레시피는 `BOKKIFilterTests/MarketSeedTests`(`TEST_RUNNER_BOKKI_SEED_OUT`)로 다시 만들 수 있다.
- Filter Market 서버를 열 때 Cloudflare 대시보드에서(코드 밖 설정): ① Rate limiting 규칙: `/v1/*`에 IP당 분당 120회 정도. ② Cloudflare Access: `/admin*`과 `/v1/admin/*`을 대표 이메일만. ③ 비밀값 `ADMIN_TOKEN`(32자 이상), `IP_SALT`, `ASC_*`, `ATTEST_KEY`(App Attest 도전값 서명, 무작위 32자 이상), `AVATAR_KEY`(32바이트 base64; 바꾸면 올린 프로필 사진을 못 연다. 사본은 `~/.bokki-filter-market-avatar-key`, 권한 600, 내용은 출력하지 않는다).
- App Privacy(스토어 설문) — 입력 값·연령 등급·심사 메모 글은 [app-store-privacy-label.md](app-store-privacy-label.md). **마켓 주소를 넣은 빌드부터** 아래처럼(2026-11-28 정리, `PrivacyInfo.xcprivacy`와 같은 다섯 가지): 모두 "사용자에게 연결됨", 목적 "앱 기능", 추적 "아니오".
  - User ID: 마켓 계정 ID와 닉네임(핸들).
  - Photos or Videos: 공유한 룩의 미리보기 사진 2장(메타데이터 없이 새로 만든 사본).
  - Other User Content: 공유한 룩, 좋아요·내려받기·신고·차단, 포인트, 등록 요청.
  - Purchase History: 구매 확인에 쓰는 거래 번호(서버가 Apple에 확인).
  - Device ID: App Attest 키 식별자·공개키.
  - 국가는 사용자가 고르는 프로필 항목이라 Location이 아니라고 본다. 심사에서 물으면 그대로 답하고, 필요하면 Coarse Location을 추가한다 **[결정]**.
  - 그 전 빌드(마켓 주소 없음)는 "데이터를 수집하지 않음" 그대로.
  - **PostHog 키를 넣은 빌드부터** 분석 세 가지를 더한다: Product Interaction, Performance Data, Other Diagnostic Data — "사용자에게 연결 안 됨", 목적 "분석"·"앱 기능", 추적 "아니오"(2026-12-09 초안, 대표 게시 전).
  - 웹 방침: https://bokkiyaw.com/privacy/filter/ 에 "Filter Market (optional)" 구역을 넣었다(영어·한국어, 시행일 2026-11-20, 사이트 저장소에서 수정). 사이트 배포는 2026-11-20 끝(production). 스토어 라벨은 2026-11-28에 다섯 가지로 게시했다.
- 연령 등급: 해당 항목 없음(웹 접근 없음). 마켓을 켜는 빌드부터는 사용자 생성 콘텐츠가 있다: 신고·차단·3회 신고 숨김·관리자 검토가 있음을 설문과 심사 메모에 적는다(지침 1.2).

## 웹사이트 (bokkiyaw.com, 저장소 `~/Documents/bokkiyaw-site`)

| 페이지 | 주소 |
|---|---|
| 제품 | https://bokkiyaw.com/products/filter/ |
| 지원 | https://bokkiyaw.com/support/filter/ |
| 개인정보 처리방침 | https://bokkiyaw.com/privacy/filter/ (영어 + 한국어) |
| 지원 메일 | support@bokkiyaw.com |

- 앱의 구매 화면 링크(`AppLinks` in `PaywallView.swift`)와 App Store Connect의 개인정보·지원 URL이 이 주소를 씁니다. 주소를 바꾸지 않습니다.
- 사이트에는 가격을 쓰지 않습니다("7일 무료, 이후 1회 구매"). 가격을 올려도 사이트는 그대로입니다.
- 앱 동작이 바뀌어 개인정보 처리 내용이 달라지면(권한, 저장 데이터, 네트워크) 방침 페이지를 같이 고칩니다.
- 사이트 배포: `bash scripts/deploy.sh`(미리보기). 실제 사이트는 대표 승인 후 메인 세션만 `--production`.

## 스토어 소재

- 2026-12-27 1.0.4 설명·홍보 문구·새로운 기능 18개 언어 및 심사 메모 수정. 비활성 마켓 안내를 삭제하고 iPhone 8번 마켓 이미지만 언어별로 백업 후 제외했다. iPhone 8장, iPad 8장, Duo 3장 기준이다. 기존 스크린샷 묶음을 그대로 재업로드하지 않는다. 백업은 외장 StorePreview1227/before104에 있다.
- 2026-12-27 대표 시안 승인 후 1.0.4에 21초 미리보기 등록. iPhone 886×1920, iPad 1200×1600, iPhone Duo 1920×886 각각 18개 언어(ko 한국어, 나머지 영어)와 iPhone 6.1형 ko·en-US 추가분까지 총 56건. 첫 순서·기존 영상 보존·크기·체크섬 확인. 파일·영상 모두 COMPLETE 56/56. Apple 변환본 504프레임씩 확인, macOS AVPlayer에서 한국어·영어 4규격 8건 모두 스트리밍 종료 확인. 원본과 검증 기록은 /Volumes/BOKKIFilterWork/StorePreview1227/에 보관.

- `store/source/`: ElevenLabs로 만든 원본 사진·영상(소재만, git 제외). 스크린샷과 미리보기 영상은 반드시 실제 앱 화면으로 만듭니다.
- `store/qa-layout/`: 레이아웃 점검 캡처(git 제외).
- 스크린샷: iPhone 6.7" 9장(이야기형·언어별 자막)을 18개 언어에, iPad(13") 8장은 18개 언어에, iPhone Duo 3장(자막 없는 화면 캡처, 2848×2007 안팎)은 18개 언어에 올렸다(2026-11-23). Duo는 시뮬레이터 BOKKI-Filter-Duo(iOS 27.1)로 `simctl launch`+화면 캡처, iPad는 `BOKKI_SIM=<udid> Scripts/dev.sh ui`와 `STORE_CANVAS=2064x2752 python3 Scripts/store_shots.py`. 화면은 `StoreShotsUITests`가 PRO(unlocked)·상태 표시줄 9:41로 캡처하고 `Scripts/store_shots.py`가 합성한다. 새로 올리기 전에 대표에게 보여 주고 확인받습니다.
- 시뮬레이터(iOS 27.0)의 재생기는 영상 합성을 그리지 않아, 영상에 룩이 걸린 장면은 실기기에서 찍습니다.
- 문구에 "정확한/공식 D-Log 변환", "실험실 측정" 같은 표현을 쓰지 않습니다.

## 기기 속도 (내부 기록 — 스토어·사이트·문구에는 쓰지 않음)

2026-11-17, 아이폰 11 Pro, `FilterBench`(**디버그 빌드**, 릴리스보다 느릴 수 있음). 입력은 시뮬레이터에서 쓰던 약 4초 4K 영상과 데모 사진을 4032×3024로 늘린 12MP 사진이다. 실제 촬영본이 아니므로 숫자는 참고용이고 마케팅에 쓰지 못한다.

- 영상 내보내기(약 4초 4K, 룩 있음): 처음 두 번 1.7배속, 이후 3.4~3.7배속(약 1.1초). 룩 없음(다시 인코딩만) 5.6배속. 하드웨어 H.264·HEVC 8/10비트 인코더 모두 사용.
- 4K 한 프레임의 룩 처리 중앙값: 12~24ms(룩마다 다름, 가장 느린 것 mumbai_watercolor 23.8ms), 열 상태 정상.
- 사진: 열기 392ms, HEIC 내보내기 297ms, 룩 50개 썸네일 2.2초, 미리보기는 처음 보는 룩에서 35~57ms이고 일부 룩은 첫 렌더에 0.8~1.4초(셰이더 준비로 추정), 다시 그리면 14~38ms.
- 엔진 준비(`warm_up`) 8.1초, 룩 목록 읽기 64~88ms.
- 메모리: 영상 내보내기 최대 약 125MB, 사진 열린 상태 약 273MB.

## 지금 올라가 있는 것

- **App Store: 1.0(21) 판매 중**(2026-11-25 확인, 2026-11-23 제출). 인앱 상품 2개 승인됨. 앱 무료, 175개 국가.
- **1.0.2(33)**(2026-12-02 제출, 판매됨). 그 앞 **1.0.1(28)**(2026-11-29 제출, reviewSubmission c7869790, 승인 뒤 자동 출시. 2026-12-01 조회: READY_FOR_SALE). 1.0.1 기차가 닫혀 다음 빌드는 1.0.2다. 27·23 제출은 대표 요청으로 취소했다. 앱 설명·"새로운 기능"·심사 메모는 18개 언어로 올려 두었다(`listing_upload.py`).
- 스토어 소재: 18개 언어 문구, 스크린샷(iPhone 6.7" 9장·iPad 8장·Duo 3장), 미리보기 영상(문구는 `store/l10n`, `store/listing.md`).
- **1.0.1 스토어 갱신**(2026-11-28): 레이어 새 기능 미리보기 영상(23.9초, 886×1920, `store/final/preview-iphone-101.mp4`, git 제외)을 18개 언어 iPhone 6.7" 미리보기의 맨 앞에 넣었다(기존 영상은 두 번째). `StoreShotsUITests.testTheNewLayerToolsForThePreview`를 `simctl io recordVideo`로 찍고, 고정 프레임으로 바꾼 뒤 멈춘 구간을 0.8초로 줄이고 Pick 대기·홈 화면을 잘라 만들었다(`BOKKI_MARKS`가 시작·끝 시각을 남긴다). "새로운 기능"(13줄)과 앱 설명의 PRO 구역(빛 위치 지정·레이어·배경과 테두리·Autosave)을 18개 언어로 고쳐 올렸다. `listing_upload.py`·`preview_upload.py`(`--first`)는 이제 DEVELOPER_REJECTED 버전에도 쓴다. TestFlight 1.0.1(26)의 What to Test도 같은 영어 문구로 바뀌었다(26에 없는 리뷰 수정 몇 줄이 들어 있다).
- 웹사이트: Filter 제품·지원 페이지(2026-11-23 배포)와 개인정보 방침(2026-11-28 배포, 사이트 커밋 53f299b: 기기 안 사본·App Attest). 제품 페이지의 App Store 링크는 2026-12-02에 배포했다.
- **1.0.3(35) 판매 중**(2026-12-10 App Store Connect 조회: READY_FOR_SALE. 1.0.4 버전은 PREPARE_FOR_SUBMISSION으로 만들어져 있다). 심사 제출 기록(2026-12-04, 대표 요청. reviewSubmission 40a13bec-b77a-434e-a56d-2f432ca532a6, 버전 dcf63659, WAITING_FOR_REVIEW, 승인 뒤 자동 출시). 새로운 기능 18개 언어 `store/whats-new-1.0.3.json`, 심사 메모 `store/review-notes-1.0.3.txt`. 실기기 확인(민감 사진 검사·카카오톡 버튼, TestFlight 35)은 제출 전에 보고받지 않았다. 1.0.2(33)는 그 앞 판매 빌드다.

## 남은 일

남은 일과 실기기 검증은 [todo.md](todo.md)에만 적습니다.


## 제3자 모델

- MobileSAM(Core ML 변환, Apache-2.0)이 앱 번들에 들어 있다. 저작자 표시는 `BOKKIFilter/Models/MobileSAM/NOTICE.md`. 사진은 기기 밖으로 나가지 않는다(개인정보 방침 변경 없음). 앱 용량이 약 24MB 늘었다.
- **지우개 모델(2026-12-01 검토, 넣지 않음)**: 후보 둘. LaMa(Apache-2.0) Core ML 변환은 187MB(FP32)·약 40MB(6비트 팔레트), MI-GAN(Picsart AI Research, MIT, 약 590만 파라미터, FP16 512 약 16MB)은 작다. 이번에는 넣지 않았다: 출처가 분명한 Core ML 파일이 없고(MI-GAN Core ML 변환 저장소는 원본 라이선스를 가리키기만 함), 아이폰 11 Pro(A13, MobileSAM처럼 CPU 고정) 속도를 재지 못했다. 대신 모델 없는 PatchMatch 채우기(`Inpaint.swift`)를 넣었다. 넣으려면: MI-GAN 512를 직접 변환하고 MIT 고지(NOTICE)를 붙인 뒤 A13 CPU에서 512×512 한 번이 1초 안인지 재고, 앱 용량 증가를 여기에 적는다. 보정·지우개·배경 사진·Upscale은 모두 기기 안에서만 돌아 개인정보 라벨·`PrivacyInfo.xcprivacy`는 바꾸지 않았다.

## TestFlight 기록

모두 VALID, 내부 그룹 "BOKKI Filter Team"(`3bd82c77-4056-4dea-818f-e7321088391d`). 영수증은 `/Volumes/BOKKIFilterWork/testflight/<시각>/verification.json`. 새 빌드는 맨 위에 한 줄 추가한다.

| 빌드 | 날짜 | 커밋 | Delivery | 주요 변경 |
|---|---|---|---|---|
| 1.0.6(46) | 2026-12-29 | 4f4533f | 0f6359a5-0f0b-4780-93b5-5fd9e2fb1dfe | VALID, BOKKI Filter Team 확인. 45와 동일한 Filter 앱 소스. 단위 1348/0/6, UI 61/0/15. 영수증 20261229T045012Z |
| 1.0.6(45) | 2026-12-29 | aa2b136 | 1551bde4-7b8f-4b88-a352-7502359014e3 | VALID, BOKKI Filter Team 확인. 편집 화면 간소화·저장 체크·BYOA 1.0.1, IPA bokkibyoa 확인. 단위 1348/0/6, UI 59/2/15 후 실패 2건 재시험 모두 통과. 영수증 20261229T013657Z |
| 1.0.5(44) | 2026-12-28 | 912fbf0 | 39b7ee1d-07aa-4a28-a916-52b7a7d813c3 | VALID, BOKKI Filter Team 확인. 신규 함수 룩 12종·PRO 우하단·레이어 선택 표시. 단위 1346/0/6, UI 61/0/15. 영수증 20261228T001641Z |
| 1.0.4(43) | 2026-12-27 | dc968f9 | 6c3787f3-b44d-45d4-b070-542262d917a6 | APP_STORE_ELIGIBLE·VALID, BOKKI Filter Team 확인, 영수증 20261227T082630Z. 1.0.4에 연결. 단위 1341/0/6, UI 60/0/15. 개인정보 8종 게시 확인 후 2026-12-27 18:36:19 KST 심사 제출. reviewSubmission 3ef98c9b-292e-45bd-aa4d-b34ba3a1ee2f, WAITING_FOR_REVIEW, 승인 후 자동 출시. |
| 1.0.4(42) | 2026-12-27 | dfc50c9 | 7313e6d9-3587-4006-972c-a6b3b866b001 | 내부 시험 전용 내보내기. 승인·거절 상태만 전송, 로컬 기한 최대 120초, 서버 확인 후 복원, Decorate 변경 포함. 단위 1332/0/6, UI 56/4/15, 재시험 2건 통과 및 2건 미해결. 영수증 `20261226T175807Z`. |
| 1.0.4(41) | 2026-12-26 | dde7ac9 | bf329232-0850-4e9d-9900-c5c48b762698 | BYOA 연결·수신 복구 4건: ① 같은 iPhone에서 `BOKKI BYOA`·외부 AI 앱 전환(`scenePhase != .active`) 시 서버 `preview_look` 후보를 빈 배열로 지우지 않고 5분 유효 기간 유지·복귀 시 동일 `command` UUID로 즉시 `inbox` 수신 ② `Debug`→`TestFlight` 제자리 업데이트 또는 최초 증명 중단으로 기존 App Attest `keyID`가 거부(`401`, `DCError.invalidKey`, `DCError.invalidInput`)될 때 1회 자동 하드웨어 키 회전 및 미확립 키 정리 ③ 일시적 `.inactive` 전환 시 `hub`·연결 태스크 유지 ④ 서버 회수(`401`) 세션 자동 정리(`validatedManagementHub()`) 및 원인별 영어 안내 문구. 단위 1327 중 1311 통과·0 실패·16 건너뜀(첫 실행), UI 73 중 58 통과·0 실패·15 건너뜀(첫 실행), 서버 무변경. VALID 및 BOKKI Filter Team 확인. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261226T073325Z/verification.json` |
| 1.0.4(40) | 2026-12-26 | d577257 | 63157cd7-82fc-40be-9218-6a41aaacac88 | Gallery Light + `A1`(`Looks \| Tools`) 전체 UI 개편·마감 통일, 하단 우측 `Undo · Redo · Reset`, 여러 장 좌우 하단 `BatchPeek` 탭 이동(배치 닫기 크래시 수정 포함), Filter Market·프로필 임시 주석 비활성화(`[MARKET_DISABLED]`) 및 구매 아이콘 우상단 이동, 동영상 첫 프레임 썸네일 즉시 표시 및 재생 중 슬라이더(`VideoLookControls`·비동기 Vision·트림 탐색 병합) 무지연 반영, `VisionCutout` `Float32` 실기기 마스크 수정, `BOKKIBYOA 1.0.0` 정식 전환 및 Release `BOKKI_BYOA_HOST` 주입. 단위 1322 중 1306 통과·0 실패·16 건너뜀, UI 73 중 58 통과·0 실패·15 건너뜀(1차 56/2/15 → `BatchPeek` 수정 후 9/9 통과), 서버 무변경(공개 목록 HTTP 200). VALID 및 BOKKI Filter Team 확인. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261226T043133Z/verification.json` |
| 1.0.1(28) | 2026-11-29 | 78b2003 | 75efcb4a-a894-42a9-b0f4-8bf681e37484 | 크기를 고른 영상 저장의 용량 상한, 넘긴 사진의 Save·넘기기가 바로 열림, 실행 정리가 최근 단축어 결과를 남김, Device ID 선언. What to Test는 갱신하지 않음. 단위 892 통과·1 실패(StoreKit 재실행 통과)·4 건너뜀, UI 37 통과(부하 실패 6개 재실행 포함)·10 건너뜀 |
| 1.0.1(29) | 2026-11-29 | 98c3822 | ded7c0e7-3770-4bc9-8d23-1e3d3d165b77 | PRO 효과를 뺀 저장(구매 화면의 이유 한 줄과 "Save Without PRO Effects"), 빛 효과·Cutout·Filter 패널 글자 크기, HDR 영상 Log 변환의 미리보기·썸네일·그래프·Match colors가 저장본과 같은 값에서 출발. 심사에는 붙이지 않음(28이 심사 대기). What to Test는 갱신하지 않음. 단위 890 통과·0 실패·12 건너뜀, UI 39 통과·0 실패·10 건너뜀 |
| 1.0.1(30) | 2026-11-29 | 867beb2 | de42ef32-7d3f-4515-84c1-199a3f89f50b | 자동 저장을 뒤에서 쓰기(하드 링크, 미완성 폴더 정리), 누끼 도구 줄 글자 크기, 내려받은 룩에 만든 사람 국기, 마켓 서명 시각을 서버 Date 헤더 기준으로. 심사에는 붙이지 않음(28이 심사 대기). What to Test는 갱신하지 않음. 단위 897 통과·0 실패·12 건너뜀, UI 39 통과·0 실패·10 건너뜀, 서버 62 통과 |
| 1.0.1(31) | 2026-11-30 | 40fef2e | 36520520-f5ee-456b-853f-66180e18e69a | 보관함 시트가 우리 결과 앨범 목록을 보관함이 바뀌지 않는 동안 기억, 파일 이름 짓기 한 곳으로(가져오기·단축어), 게인맵 시험 허용 오차. 심사에는 붙이지 않음(28 심사 중). What to Test는 갱신하지 않음. 단위 906 통과·0 실패·4 건너뜀, UI 37 통과·2 실패(부하, 다시 돌려 통과)·10 건너뜀 |
| 1.0.2(32) | 2026-12-01 | 22e65e9 | 798c70bb-3a06-42f0-bd3e-c72e41a94b3b | 1.0.1 출시로 버전을 1.0.2로. 31 뒤 main 전부: 속성 테스트 수정, 보관함 목록, 색 표 둘인 룩(`SplitLook`)·번들 룩 Sokcho(사진 전용), 리뷰 수정 10건, 디자인 PR #1. What to Test는 갱신하지 않음. 단위 1030 통과·0 실패(디자인 합친 뒤 2묶음 29개 재실행), UI 39 통과·0 실패·10 건너뜀 |
| 1.0.3(35) | 2026-12-04 | 3fcf817 | 0fe9b879-64fb-4e3d-8727-825ad33de7dd | 앱 전용 주소 `bokkifilter://f/<id>`(카카오톡 안의 브라우저에서 앱 열기). 단위 1198 중 1194 통과·0 실패·4 건너뜀, UI 61 중 51 통과·0 실패·10 건너뜀, 서버 안 돌림(변경 없음). 영수증 `/Volumes/BOKKIFilterWork/testflight/20261203T163713Z/verification.json`. 2026-12-04 심사 제출 |
| 1.0.4(36) | 2026-12-14 | edfb587 | 87d0e6b0-190d-41ff-aa9b-ee36c92bd3be | 한국 감성 10종(무료 7·PRO 3)·Korea 칩·장면 태그(A안)·프로스티드 포스터 1단계(Cutout Backdrop 안내 포함)·PostHog 분석 SDK(로컬 키 미설정으로 비활성)·도구 줄/Add Text/Duo·iPad·Mac 레이아웃. 단위 1259 중 1254 통과·0 실패·5 건너뜀(StoreKitTests 1건 단독 재실행 13/13), UI 63 중 53 통과·0 실패·10 건너뜀(MarketUITests 1건 단독 재실행 통과), 서버 83/83 통과. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261214T083134Z/verification.json` |
| 1.0.4(37) | 2026-12-14 | df50512 | 5b3e9531-d4b8-4495-9902-b830832cf4fa | 1.0.4(36)과 동일 코드 + `Config/PostHog.local.xcconfig` 키 포함(PostHog 익명 분석 활성). 웹 방침(`bokkiyaw-site` 469ccc6) 프로덕션 배포 완료. App Store Connect 앱 개인정보 라벨 3항목은 심사 제출 전 대표 직접 게시 필요. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261214T095234Z/verification.json` |
| 1.0.4(39) | 2026-12-18 | 4e990d7 | a509ce66-9fd7-41e2-9110-c55f363eb224 | 미리보기 안정화·적응형 SDR 5종·Chart QR v2. 재검사 반영 단위 1288/0/6, UI 58/0/10. VALID 및 BOKKI Filter Team 확인. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261218T070526Z/verification.json`. |
| 1.0.4(38) | 2026-12-15 | 4215dee | f42b885a-cfa0-460a-b52c-183f53723197 | CAM 촬영 룩·Creator 읽기 전용 연결·Chart QR과 입력 LUT·SDR 미리보기 개선. 단위 1278 통과·0 실패·5 건너뜀, UI 저장 메뉴 재검사 반영 56 통과·0 실패·10 건너뜀. VALID 및 BOKKI Filter Team 확인. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261215T064749Z/verification.json`. 심사 미제출. |
| 1.0.3(34) | 2026-12-03 | fcf75f9 | f4eea4ef-1321-45c1-b08d-749b7a1d6fe3 | Share Link 버튼, 필터 링크로 앱 열기(Associated Domains), 올리기 전 민감 사진 검사(Sensitive Content Analysis). 새 프로파일·앱 서명에 두 권한이 들어간 것을 확인. 단위 1196 중 1192 통과·0 실패·4 건너뜀(첫 실행 1 실패 뒤 전체 재실행), UI 61 중 50 통과·1 실패·10 건너뜀(실패 1개는 재실행 2번 통과), 서버 79 통과. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261202T224017Z/verification.json`(그룹 목록에 늦게 나타나 스크립트가 멈춰, 다시 조회한 뒤 손으로 씀). |
| 1.0.2(33) | 2026-12-02 | 229f641 | 588d8182-13ae-46b0-8ffe-ba87449ad454 | 하위 브랜치 7개 합친 main: 꾸미기·콜라주, 영상 자르기·잇기·음악, 자르기·조정·Auto, 보정·지우개·배경·Upscale, RAW 레시피·여러 장 쌓기, 마켓(Choose Photo·차단 해제·User filters·필터 링크), 비교선 손잡이·누끼 붓, 프로젝트 카드·임시 프로젝트. 서버 5ee9e4c1과 함께. 영수증 `/Volumes/BOKKIFilterWork/testflight/20261202T043723Z/verification.json`. 2026-12-02 심사 제출(새로운 기능 18개 언어 `store/whats-new-1.0.2.json`, 심사 메모 `store/review-notes-1.0.2.txt`). |
| 1.0.1(27) | 2026-11-28 | c19190f | ddfbf23f-ca8a-4fd4-9a1e-e1548234c142 | 리뷰 수정(사진별 편집 보관, 영상·사진 저장, 구매·PRO 판정, 프로젝트·마켓·접근성), 햇살·플레어 손 배치와 레이어 디밍, What to Test(en-US) 갱신 |
| 1.0.1(26) | 2026-11-27 | f70746d | 088f685a-a9f4-4215-806a-831e126021b5 | 올가미 도구를 사진 아래로·Pick Add/Remove·Blend 미리보기, 레이어 미리보기 둘·고른 레이어만, 곧고 둥근 테두리·그림자 Angle, 분리한 사진별 편집 보관·Autosave, 저장 아이콘 맞바꿈·프로필 사진·위쪽 여백. "새로운 기능" 18개 언어 갱신. 단위 821 통과, UI 전체 34 통과·2 실패·9 건너뜀 뒤 실패 묶음 10개 재실행 모두 통과 |
| 1.0.1(25) | 2026-11-26 | 3721664 | 4ad8ad36-3787-47e8-bb61-219ede7ebd67 | 올가미는 레이어 나누기만, 사진 위 Whole·Selected·Background 미리보기, 레이어마다 필터·빛 효과, Cutout 탭의 배경(투명 PNG·흰색·검정·색)과 테두리 5종. "새로운 기능" 18개 언어 갱신. 단위 794 통과·4 건너뜀, UI 45 중 36 통과·9 건너뜀·0 실패 |
| 1.0.1(24) | 2026-11-26 | f259157 | d7b39df7-510b-471f-b3d5-70f841331322 | 빛 효과의 자리(Whole picture·Chosen part·Everything else)와 Light 패널 Pick 탭(누끼 도구 공용). "새로운 기능"·What to Test에 한 줄. 단위 789 통과, UI 46 중 37 통과·9 건너뜀·0 실패 |
| 1.0.1(23) | 2026-11-26 | d6f5a5d | 456fd29f-4cbf-469c-8e11-e1b2d307daf2 | 마켓 사진 기기 저장(서버 엣지 캐시는 배포 3d39ad7e), 업데이트 문구에 마켓 사진 한 줄. 단위 784 통과, UI 44 중 35 통과·9 건너뜀·0 실패, 서버 53 통과 |
| 1.0.1(22) | 2026-11-26 | ce62ba6 | 1bf4ba9f-e15c-4939-9a04-5bcfbd554cbd | Redeem Code 버튼, 그래프·이름 접기 화살표, 일괄 "1 / N" 표시, App Attest 켠 App ID로 새 App Store 프로파일(이름에 날짜) |
| 1.0(21) | 2026-11-22 | a612fd1 | 55772ab5-41c1-4d0c-9954-1e8a51e0e1a2 | 인라인 Light 패널, 무료는 받은 룩 1개만(색 편집기·저장·Tune은 PRO), 일괄 옆 미리보기 |
| 1.0(20) | 2026-11-22 | 41329c8 | 1caed963-fd28-47fb-884a-d54a56aeb3c7 | RAW(DNG) 현상(자체 Metal 엔진 → CIRAWFilter → ImageIO)과 "RAW" 슬라이더, 프로젝트에 값 저장 |
| 1.0(19) | 2026-11-21 | 777bfca | 41ae180e-6051-44df-a09c-42967c15ba77 | 출시 전 점검 수정(저장·체험 시계·영상·마켓 이중 지급), 누른 구매 버튼만 대기 표시, 체험 안내 문구, 실행 때 구매 화면 먼저, 프로필 사진, 무료일 때 PRO 도구 흐리게 |
| 1.0(18) | 2026-11-21 | 5fe0d00 | c2724fb3-6aab-42b9-bd9e-6ee3602e9875 | 프로필·포인트 시트, 그룹별 20% 무료(Miami·Prague·Nice·Brussels·Rio), 마켓 Get 가격과 확인 창, 단축어 룩 확인, 마켓 사진 캐시, GeoNames 출처 |
| 1.0(17) | 2026-11-21 | c497e3c | 67620089-ad38-49d9-a320-d2da1359e350 | 가방 버튼 구매 창, 실행 때 구매 화면, 무료 룩 6개, 사진 정보 아랫줄, Pick CPU(아이폰 11), 포인트 10점, 최적화 2차 |
| 1.0(16) | 2026-11-20 | e3c9881 앞 | 5774ae40-21a1-48b1-a0ab-ac6d681c287c | 색 편집기 전체 화면, 디스켓·휴지통, 곡선 7점, 마켓 크게 보기·내 카드 삭제, 커스텀 룩 빛 효과 제외, 누끼 두 칸, 비교선 가운데 시작 |
| 1.0(15) | 2026-11-20 | 5b74e73 | a94c9be0-f018-4365-851b-9829a65e8895 | 마켓 Share 버튼, 빈 마켓 틀, 붓 원, Colour 도구·Range, 붓 색 메뉴 |
| 1.0(14) | 2026-11-20 | a0182a6 | d0c1911f-9bf0-4bce-9d43-ad16be54e093 | 마켓 새 디자인, 등록 요청 메뉴, Blend width 테두리, Pick·Lasso Sensitivity·Magnetic |
| 1.0(13) | 2026-11-20 | 2dd21b4 | a2a1f714-89c5-400b-95a0-f8a620f0bdbf | 편집 화면이 첫 화면, Profile, Market 칩 맨 왼쪽, 누끼 Selected 룩, Light·Lens·Film 탭 |
| 1.0(12) | 2026-11-20 | | a9bea548-c7d3-4ac3-80c1-76b4365113aa | 올가미 부분 룩이 Original 위에서도 적용 |
| 1.0(11) | 2026-11-20 | 24ed60b | 8577778a-5adf-4493-adab-734df6f303a0 | |
| 1.0(10) | 2026-11-20 | | 43a106af-afcd-48c0-8f01-7b3244af4c69 | Filter Market 주소가 들어간 첫 빌드 |
| 1.0(9) | 2026-11-19 | | 07cd8619-a92f-4343-b214-0c677c92dcd2 | |
| 1.0(8) | 2026-11-19 | | 81dc36dc-2c03-4785-a3f5-f5f2f8a8b63f | |
| 1.0(7) | 2026-11-19 | | b8c7aa28-d7d5-4ed4-8920-0277f3974407 | |
| 1.0(6) | 2026-11-19 | | 3526266a-2d12-4937-b3c3-91e59b4a3f15 | |
| 1.0(5) | 2026-11-17 | | e0e10bc3-f09f-4a7c-bae8-38d0a7be2c4d | |
| 1.0(4) | 2026-11-17 | | 95aa0f06-d691-4fcd-a516-e05b8295565e | |
| 1.0(3) | 2026-11-17 | | 8e5dc1ab-d2ed-45cc-b523-ad6aa0472425 | |

2026-11-19: 예전 "BOKKI Filter Internal" 그룹은 이름만 내부이고 실제로는 외부 그룹(테스터 0명)이어서, 진짜 내부 그룹 "BOKKI Filter Team"을 만들었다. 예전 그룹은 그대로 두었다(`Scripts/testflight.env`의 그룹 ID는 새 것).

2026-12-19 개발본 BYOA 기기 인증 준비: 호스트 공란이라 네트워크 비활성. 활성화 전 Filter 본 앱 production App Attest, 기기 증명·익명 사용자/세션·불투명 룩 후보 ID의 보존·회수 정책을 BYOA 담당과 확인하고 앱 개인정보 항목 및 웹 방침을 함께 갱신한다. 사진·영상 원본과 PIN·생체값은 Filter BYOA에 전송하지 않는다.

2026-12-20 개발본 BYOA SDK `1.0.0-rc.6` 고정 원격 의존성으로 전환. 2026-12-23 시뮬레이터 전체 회귀(단위 1,295 통과·0 실패·16 건너뜀, UI 61 통과·0 실패·10 건너뜀) 통과 및 로컬 `../BOKKI BYOA` 정식 `1.0.0` 소스 호환 대조 완료(호출 API 깨짐 없음). 기본 호스트 공란 유지, SDK `1.0.0` 전환·실기기 관리 등록·실제 에이전트 호출은 별도 검증 범위. 판매판 및 TestFlight 기록은 그대로다. 자세한 검증은 [todo.md](todo.md).
