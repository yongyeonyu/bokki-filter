# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-12-14(한국 감성 10종 배치·Korea 칩·장면 태그 A안·포스터 Backdrop 안내 구현 뒤, 미커밋). 할 일·실기기 검증·시험 현황은 [todo.md](todo.md)에만, 빌드·배포 기록은 [release.md](release.md)에만, 설계는 [architecture.md](architecture.md)에만 있다. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘.

시작:
1. AGENTS.md를 읽고 규칙을 따른다(한국어 답, 앱 문구는 영어, 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만, 질문은 질문 도구로 한국어 객관식 2~4개·추천 먼저).
2. git status --short. 내가 만들지 않은 변경은 되돌리지 않는다.
3. pickle-bridge/inbox/의 status: pending 문서를 파일 이름 순서로 처리한다(pickle-bridge/README.md).
4. docs/next-prompt.md "지금 상태"와 docs/todo.md를 읽는다.

할 일(순서대로, 세부는 todo.md 해당 절):
1. 한국 10종·Korea 칩·장면 태그(A안)·포스터 Backdrop 안내(2026-12-14 구현, 미커밋): 대표 확인 뒤 커밋 및 서버 배포(`cd server && npx wrangler deploy`, `Shared/base-looks.json` 반영)를 요청받으면 실행한다.
2. PostHog 1.0.4 활성화(대표 확정 2026-12-14, 라벨 3항목 유지): 대표 할 일(`Config/PostHog.local.xcconfig` 키 설정, App Store Connect 개인정보 라벨 3항목 게시, `bokkiyaw-site` 개인정보 방침 수정·배포)이 끝나면 키를 넣은 빌드로 실기기 확인(todo.md 3.2).
3. 1.0.4 TestFlight 전 마무리 검증: 전체 단위 테스트 + 전체 UI 테스트 실행, 실기기 검증(todo.md 3.1·3.2 — 공용 아이폰 11 Pro 사용 전 대표 알림·잠금).
4. 카카오톡 OPEN IN APP 버튼: 3.1 실기기 카카오톡 확인이 통과하면 `bokkiyaw-site` `filter/kakao-open` 배포를 대표와 진행한다.

끝나면: 시험 결과를 통과·실패·건너뜀 숫자로 보고(돌리지 않은 것은 돌리지 않았다고), todo.md에서 끝낸 것을 지우고 새 실기기 항목을 넣고, architecture·approvals를 고치고, 이 파일의 "지금 상태"를 덮어쓴다.
```

## 지금 상태 (2026-12-14)

**출시**
- App Store: **1.0.3(35) 판매 중**(2026-12-10 App Store Connect 조회 READY_FOR_SALE). 1.0.4 버전은 PREPARE_FOR_SUBMISSION으로 만들어져 있고 빌드는 아직 안 붙였다.
- 다음 TestFlight는 1.0.4다. 올릴 때는 AGENTS.md "TestFlight 올리기" 순서를 따른다(`--check` → 마무리 검증 → 커밋 → 올리기 → VALID·내부 그룹·영수증 확인 → release.md 한 줄).
- 1.0.3 이후 main에 들어간 앱 변경(다음 빌드 후보, 아직 TestFlight 아님):
  - f5acdef: 도구 줄 44pt와 옆으로 밀기, Before 배지 자리, Add Text 포커스.
  - Duo·아이패드·맥 레이아웃.
  - PostHog 분석: 키가 없으면 꺼짐(1.0.4에 켜기로 확정, 라벨 3항목 유지).
  - 프로스티드 포스터 1단계: Decorate > Frame "Frosted" 타일과 단어 칸, 미리보기·저장 연결(ec14aa1).
  - **2026-12-14 미커밋 구현**:
    - 한국 감성 10종 룩 배치(`Shared/base-looks.json` 64종, 무료 7종 `Jeonju·Gangneung·Geoje·Suncheon·Mokpo·Chuncheon·Pohang` / PRO 3종 `Gyeongju·Yeosu·Gunsan`).
    - 새 `"Korea"` 그룹 칩(`Favorites` 바로 뒤, 한국 도시 룩 13종 전체 수집, 기존 느낌별 그룹 유지).
    - 장면 태그 A안 UI(`LookSceneTags`·`SceneTagsLine`: 편집기 사진 정보 줄 아래 + Filter Market 카드, 좁으면 2개 축약·말줄임, 태그 없으면 미표시).
    - 프로스티드 포스터 켜짐 시 Cutout 탭 `Background` 줄 흐림(opacity 0.4) + 한 줄 안내(`CutoutStylePanel.backdropCoveredNote`).
    - 전용 시뮬레이터 `BOKKI-Filter-Test` 재생성(`E5284FAB-C400-4484-9D02-BCE1794633F4`, 대표 승인 2026-12-14, `Scripts/dev.sh`·`AGENTS.md` 갱신).

**main과 시험**
- 2026-12-14 미커밋 변경 전체 마무리 검증 완료:
  - 전체 단위 테스트: **1,259개 중 1,254 통과 · 0 실패 · 5 건너뜀** (`StoreKitTests` 부하 SIGTERM 1건 단독 재실행 13/13 통과).
  - 전체 UI 테스트: **63개 중 53 통과 · 0 실패 · 10 건너뜀** (`MarketUITests` 부하 타임아웃 1건 단독 재실행 통과, `korea-chip-scene-tags` 스크린샷 육안 확인 완료).
  - 서버 테스트(`cd server && npm test`): **83 통과 · 0 실패 · 0 건너뜀**.

**서버** (`https://market.bokkiyaw.com`)
- 최신 배포는 be1b3f61(2026-12-04, D1 마이그레이션 0008).
- **주의**: `Shared/base-looks.json`에 한국 10종과 무료 7종/PRO 3종 판정이 들어갔으므로, 1.0.4 앱 배포 전 대표 요청 시 `cd server && npx wrangler deploy`로 서버도 함께 배포해야 포인트 열기 판정이 맞는다.
- `ATTEST_REQUIRED=0`: 1.0.3 출시 뒤 증명 비율을 보고 대표가 정한다.

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- 개인정보 방침과 제품 페이지의 App Store 링크를 배포했다.
- 카카오톡 OPEN IN APP 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함)에 있으며, 3.1 실기기 카카오톡 확인 통과 후 배포하기로 확정(2026-12-14).
- PostHog 키를 넣은 빌드 전에 방침의 "분석 도구 없음"을 고쳐 배포해야 한다.

**기기·디스크**
- 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`에 둔다.
- 시뮬레이터는 `BOKKI-Filter-Test`(`E5284FAB-C400-4484-9D02-BCE1794633F4`, iPhone 18 Pro, iOS 27.0)만 쓴다.
