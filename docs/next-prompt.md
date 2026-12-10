# 다음 세션 프롬프트

> 이 파일은 하나만 두고 덮어쓴다. 마지막 갱신: 2026-12-10(프로스티드 포스터 1단계 뒤, 7cbc7d8). 할 일·실기기 검증·시험 현황은 [todo.md](todo.md)에만, 빌드·배포 기록은 [release.md](release.md)에만, 설계는 [architecture.md](architecture.md)에만 있다. 아래 "붙여 넣을 프롬프트"를 새 대화에 그대로 붙이면 이어서 할 수 있다.

## 붙여 넣을 프롬프트

```text
BOKKI Filter(~/Documents/BOKKI Filter) 작업을 main에서 이어서 해 줘.

시작:
1. AGENTS.md를 읽고 규칙을 따른다(한국어 답, 앱 문구는 영어, 커밋·푸시·TestFlight·서버 배포·심사 제출은 내가 요청할 때만, 질문은 질문 도구로 한국어 객관식 2~4개·추천 먼저).
2. git pull --rebase, git status --short. 내가 만들지 않은 변경은 되돌리지 않는다.
3. pickle-bridge/inbox/의 status: pending 문서를 파일 이름 순서로 처리한다(pickle-bridge/README.md).
4. docs/next-prompt.md "지금 상태"와 docs/todo.md를 읽는다.

할 일(순서대로, 세부는 todo.md 해당 절):
1. todo.md 2.1 — 프로스티드 포스터 1단계는 구현·시험 끝(2026-12-10, ec14aa1). 남은 것은 실기기 확인(3.2: 피사체 분리·블루 배경·저장 결과·성능 숫자).
2. todo.md 2.2 — PostHog 분석 마무리: 키 없는 빌드에서 SDK가 꺼져 있는지 다시 보고, 키·라벨·웹 방침은 대표 할 일로 남긴다.
3. todo.md 1 — 대표 결정 대기 항목을 질문 도구로 묻는다(카카오톡 버튼은 1.0.3 출시가 확인됐으니 3.1 카카오톡 확인 결과부터 묻는다).
4. BOKKI CAM 엔진에 한국 감성 10종 룩·sceneTags가 들어왔는지 본다(git -C "../BOKKI Cam" log, CameraLUTKit에서 sceneTags 검색). 들어왔으면 todo.md 2.3·2.4를 한다. 엔진은 여기서 고치지 않는다.
5. 실기기 확인은 내가 한다(todo.md 3). 공용 아이폰 11 Pro는 쓰기 전에 나에게 먼저 알리고, 기기 잠금을 잡는다.

끝나면: 시험 결과를 통과·실패·건너뜀 숫자로 보고(돌리지 않은 것은 돌리지 않았다고), todo.md에서 끝낸 것을 지우고 새 실기기 항목을 넣고, architecture·approvals를 고치고, 이 파일의 "지금 상태"를 덮어쓴다.
```

## 지금 상태 (2026-12-10)

**출시**
- App Store: **1.0.3(35) 판매 중**(2026-12-10 App Store Connect 조회 READY_FOR_SALE). 1.0.4 버전은 PREPARE_FOR_SUBMISSION으로 만들어져 있고 빌드는 아직 안 붙였다.
- 다음 TestFlight는 1.0.4다. 올릴 때는 AGENTS.md "TestFlight 올리기" 순서를 따른다(`--check` → 마무리 검증 → 커밋 → 올리기 → VALID·내부 그룹·영수증 확인 → release.md 한 줄).
- 1.0.3 이후 main에 들어간 앱 변경(다음 빌드 후보, 아직 TestFlight 아님):
  - f5acdef: 도구 줄 44pt와 옆으로 밀기, Before 배지 자리, Add Text 포커스.
  - Duo·아이패드·맥 레이아웃.
  - PostHog 분석: 키가 없으면 꺼짐.
  - 프로스티드 포스터 1단계: Decorate > Frame "Frosted" 타일과 단어 칸, 미리보기·저장 연결(ec14aa1).

**main과 시험**
- 마지막 전체 시험(f5acdef):
  - 단위 1205 통과·0 실패·6 건너뜀.
  - UI 61개 중 51 통과·0 실패·10 건너뜀. 건너뛴 10은 스토어 캡처 전용이다.
- 그 뒤 추가:
  - `FrostedPosterTests` 22/22.
  - `FilterAnalyticsTests` 16/16.
  - 전체 단위(PostHog·포스터 1단계 포함, ec14aa1): 1255개 중 1240 통과·0 실패·15 건너뜀.
  - `FrostedPosterStageOneTests`·`FrostedPosterTests`·`DecorationTests` 65/65, `DecorateUITests` 5/5.
  - 포스터 1단계 뒤 전체 UI 시험은 아직 안 돌렸다(1.0.4 TestFlight 전 마무리 검증에서 돌린다).
- 아이폰 11 Pro 기기 UI 시험은 2026-12-09에 UI 자동화를 켠 뒤에도 "Timed out while enabling automation mode"로 시작하지 못했다. 대표가 손으로 보기로 했다(todo.md 3.2).
- Duo 시뮬레이터 펼침에서 도구 줄과 Add Text는 눈으로 봤다(통과).

**비야 브리지 (2026-12-09~10 처리)**
- UI/UX 레퍼런스: 참고 자료라 끝냈다.
- 한국 감성 10종 룩과 장면 태그 A안(대표 승인 2026-12-08): 앱 쪽은 엔진 대기다. 설계는 [look-pack-korean-cinematic-10.md](look-pack-korean-cinematic-10.md), 할 일은 todo.md 2.3·2.4.
- BEN3 배경 제거:
  - 맥에서 오프라인 비교를 했다. 사람은 Vision과 IoU 0.93~0.99이고, 탁상 사진은 BEN3만 물건을 모두 잡았다. 모델은 464MB다.
  - **대표 결정 2026-12-10: 보류**([idea.md](idea.md)).
  - 비교 산출물은 `/Volumes/BOKKIFilterWork/tmp/ben3-compare/`에 있다(저장소 밖).
- 프로스티드 포스터: 1단계까지 구현했다(2026-12-10). 시뮬레이터에서는 피사체 분리가 안 돼 패널 전체가 프로스트였다. 실기기 확인은 todo.md 3.2.
- PostHog(PHG1208A01): 구현했다. 키·App Store 라벨·웹 방침은 대표 할 일이다(todo.md 1·2.2).

**서버** (`https://market.bokkiyaw.com`)
- 최신 배포는 be1b3f61(2026-12-04, 서버 83 통과, 공개 목록 200). D1 마이그레이션은 0008까지 적용했다.
- `ATTEST_REQUIRED=0`: 1.0.3 출시 뒤 증명 비율을 보고 대표가 정한다.
- 기록은 release.md "Filter Market 서버".

**웹사이트** (`~/Documents/bokkiyaw-site`, 별도 저장소)
- 개인정보 방침과 제품 페이지의 App Store 링크를 배포했다.
- 카카오톡 OPEN IN APP 버튼은 사이트 브랜치 `filter/kakao-open` 8bb5fef(푸시 안 함)에만 있다. 대표 결정을 기다린다(todo.md 1).
- PostHog 키를 넣은 빌드 전에 방침의 "분석 도구 없음"을 고쳐야 한다.

**기기·디스크**
- 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`에 둔다.
- 시뮬레이터는 BOKKI-Filter-Test만 쓴다(스토어 촬영용 iPad13·Duo는 남겨 둠).
- 맥 부하가 높으면(다른 프로젝트 빌드) UI 시험 러너가 "Timed out waiting for AX loaded notification"으로 떨어진다. 부하가 내려간 뒤 다시 돌린다.
