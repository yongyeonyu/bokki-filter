# BOKKI Filter 출시와 운영

## App Store Connect

| 항목 | 값 |
|---|---|
| 앱 이름 | BOKKI Filter |
| 앱 레코드 ID | 6835251448 (2026-11-16 생성, 기본 언어 영어(미국), SKU `BOKKIFILTER`) |
| 번들 ID | `com.bokki.filter` (App ID 리소스 55K978RB8S) |
| 팀 | 4FWG8XXYM7 |
| TestFlight 내부 그룹 | BOKKI Filter Internal (`cbac7083-446a-4cbf-97d1-c5110b97a23c`) |
| 버전 | `MARKETING_VERSION`, `CURRENT_PROJECT_VERSION` — 원본은 `project.yml` |

### 인앱 상품 (App Store Connect에서 직접 만들어야 함)

| 상품 ID | 종류 | 가격 | 표시 이름 |
|---|---|---|---|
| `com.bokki.filter.trial7` | 비소모성 | 무료(0) | 7-day Trial |
| `com.bokki.filter.unlock` | 비소모성 | 출시 $9.99 (나중에 $14.99) | BOKKI Filter Unlock |

- 0원 비소모성 체험은 App Review 지침 3.1.1의 "Non-Consumable IAP at Price Tier 0, named like '14-day Trial'" 방식입니다. 심사 메모에 이 설명을 적습니다.
- 두 상품 모두 가족 공유 끔. 로컬 시험용 값은 `BOKKIFilter/Products.storekit`(앱 타깃에서 제외, 스킴과 테스트에서만 사용).

### 심사 메모 초안

> BOKKI Filter is free to download. The 7-day trial is the free non-consumable "7-day Trial" (com.bokki.filter.trial7), as described in App Review Guideline 3.1.1. After the trial, previews stay free and saving or sharing asks for the one-time unlock (com.bokki.filter.unlock). Restore Purchases is on the unlock screen. To try it, tap "Try a sample" on the start screen, pick a look, then tap Save. All processing happens on the device; the app has no account and no server.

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
- 빌드 번호를 올린 `project.yml`은 커밋합니다.

## 개인정보와 심사 필수 항목

- `BOKKIFilter/PrivacyInfo.xcprivacy`: 추적 없음, 수집 데이터 없음. 필수 사유 API — UserDefaults(CA92.1), 디스크 용량(E174.1), 시스템 가동 시간(35F9.1, 엔진의 `systemUptime`), 파일 타임스탬프(C617.1). 엔진이나 앱이 새 API를 쓰면 같이 고칩니다.
- 사진 보관함: 저장은 추가 전용 권한(`.addOnly`)만. "Album or day"를 쓸 때만 읽기·쓰기 권한(`.readWrite`)을 요청해 고른 앨범·날짜의 항목을 읽고, 결과를 "<이름> · BOKKI" 앨범에 넣는다. 읽은 항목은 기기 안에서만 처리하고 밖으로 보내지 않는다. 권한이 거부되면 앨범 없이 저장한다.
- 단축어 "Apply Look"(App Intents): 받은 파일을 기기 안에서 필터해 돌려준다. 새로 저장하거나 보내는 데이터 없음.
- `Info.plist`: `ITSAppUsesNonExemptEncryption = NO`, `NSPhotoLibraryAddUsageDescription`, `NSPhotoLibraryUsageDescription`, `BGTaskSchedulerPermittedIdentifiers`(`com.bokki.filter.export.*`), `UIBackgroundModes: processing`, 다중 창 끔.
- App Privacy(스토어 설문): "데이터를 수집하지 않음".
- 연령 등급: 해당 항목 없음(사용자 생성 콘텐츠 공유 기능 없음, 웹 접근 없음).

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

- `store/source/`: ElevenLabs로 만든 원본 사진·영상(소재만, git 제외). 스크린샷과 미리보기 영상은 반드시 실제 앱 화면으로 만듭니다.
- `store/qa-layout/`: 레이아웃 점검 캡처(git 제외).
- 필요한 스크린샷: iPhone(6.9"), iPad(13"), iPhone Duo. 업로드 전에 대표에게 보여 주고 확인받습니다.
- 문구에 "정확한/공식 D-Log 변환", "실험실 측정" 같은 표현을 쓰지 않습니다.

## 남은 일 (2026-11-17 기준)

- 인앱 상품 2개는 만들었고 Ready to Submit(심사용 스크린샷 포함). 첫 심사 때 앱 버전과 함께 제출.
- 스토어(2026-11-17 업로드): en-US 문구·부제·URL, 스크린샷 iPhone 6.9" 7장 + iPad 13" 7장, 미리보기 영상 1개(사진 룩 넘기기 → 전후 비교 → 앨범 선택, 29.5초). 원본은 `store/final/`, 문구는 `store/listing.md`. 영상에 룩이 걸린 장면은 시뮬레이터로 못 찍어 뺐다(다음 업데이트에 실기기 캡처로).
- 웹사이트(2026-11-17 배포, 546349e): Filter 제품·지원 페이지와 개인정보 방침에 앨범·날짜 읽기 권한, 색감 맞추기, 전후 비교, Apple Log, 단축어 반영. 방침 시행일 2026-11-17.
- 영상 룩 미리보기: 2026-11-17 대표가 아이폰(빌드 3)에서 룩을 바꾸면 재생 화면이 바뀌는 것을 확인. 시뮬레이터(iOS 27.0)에서만 재생기가 합성을 그리지 않는다 — 시뮬레이터 화면으로 영상 룩을 판단하지 말고 `VideoPreviewTests`(프레임을 직접 읽음)나 실기기로 확인한다. 영상의 전후 비교 세로선은 아직 기기에서 확인 전.
- 실기기 확인: 실제 사진 보관함(앨범·날짜 목록, iCloud 원본 내려받기, 결과 앨범 생성, 권한 거부 경로), Apple Log 촬영본 자동 인식과 중간 회색, 재생 중 전후 비교 세로선, 긴 일괄의 백그라운드 진행, 단축어 실행(사진은 백그라운드, 영상은 앱으로 이어짐), CAM 메타데이터 왕복, 4K HDR 속도.
- 공유 시트 확장(사진 앱 공유 → 앱에서 열기): 대표 결정으로 1.0에서 빼고 1.1로. 미구현. 확장과 앱이 파일을 주고받으려면 App Group(`group.com.bokki.filter`)이 필요한데 App Store Connect API로는 만들 수 없다(`/v1/appGroups` 없음). 개발자 포털(Certificates, Identifiers & Profiles → Identifiers → App Groups)에서 대표 계정으로 만들고 `com.bokki.filter`와 확장 번들 ID에 연결한 뒤 구현한다. 단축어 "Apply Look"은 확장 없이 들어가 있다.
