# 포털 권한 작업 프롬프트 (2026-12-02)

> 다른 에이전트에게 그대로 붙여 넣는다. 끝나면 이 파일은 지운다.

```text
BOKKI Filter(~/Documents/BOKKI Filter, main) 작업이다. AGENTS.md를 먼저 읽고 규칙을 따른다. 대표에게는 한국어로, 질문은 질문 도구로(객관식 2~4개, 추천을 맨 앞에) 묻는다.

목표: App ID `com.bokki.filter`에 기능 둘을 켜고, 앱에 권한과 코드를 붙인다. 근거는 docs/todo.md의 "올리기 전 기기 내 민감 사진 검사"와 "필터 링크 공유" 항목이다.

1. 포털(대표가 직접 하거나, 대표가 허락하면 App Store Connect API로)
   - developer.apple.com → Certificates, Identifiers & Profiles → Identifiers → com.bokki.filter → Capabilities.
   - "Sensitive Content Analysis"와 "Associated Domains"를 켜고 Save.
   - 켜면 지금 App Store 프로파일이 INVALID가 된다. 다음 업로드 때 `asc.py`가 날짜 붙은 새 프로파일을 만든다(App Attest 때와 같다). 예전 프로파일은 지우지 않는다.
   - API로 App ID 기능 목록을 조회해 둘 다 켜졌는지 확인한다. 켜지기 전에는 2단계를 하지 않는다. 권한을 먼저 넣으면 서명이 깨진다.

2. 앱
   - `project.yml` 권한에 다음 둘을 넣고 `Scripts/dev.sh generate`를 돌린다.
     - `com.apple.developer.sensitivecontentanalysis.client: [analysis]`
     - `com.apple.developer.associated-domains: [applinks:bokkiyaw.com]`
   - 마켓에 올리기 전에 `SCSensitivityAnalyzer`로 미리보기 사진 두 장을 검사한다.
     - 민감하다고 나오면 올리지 않고 영어로 이유를 알린다.
     - 정책이 `.disabled`이면 검사 없이 지금처럼 올린다(서버 신고·숨김은 그대로 둔다).
     - 판정·문구는 순수 함수로 빼서 Swift Testing으로 시험한다.
   - 새 버튼·스위치는 만들지 않는다. 영어 안내 문구는 괜찮다.
   - 개인정보: `PrivacyInfo.xcprivacy`, docs/release.md, 웹사이트 방침(~/Documents/bokkiyaw-site, site/privacy/filter/)에 기기 내 검사 한 줄이 필요한지 본다. 사이트 배포는 대표 승인 후에만 한다.

3. 필터 링크 웹 카드
   - 앱의 "Share Link"(마켓 카드 … 메뉴)가 `https://bokkiyaw.com/f/<id>`를 보낸다. 사이트 브랜치 `filter/links`(worktree ~/Documents/bokkiyaw-site/.claude/worktrees/filter-links)가 아직 main에 없어 웹에서는 404다.
   - 대표에게 합치기·배포를 묻고, 승인되면 main에 합친다. 순서는 `bash scripts/deploy.sh`(미리보기) → `--production`이다.
   - 배포 뒤 다음을 curl로 확인한다.
     - `https://bokkiyaw.com/.well-known/apple-app-site-association`이 JSON으로 오는지
     - `/f/<실제 id>`가 200인지

4. 검증과 문서
   - 전체 단위 테스트와 `Scripts/dev.sh ui`를 돌리고 통과·실패·건너뜀 숫자로 보고한다.
   - `Scripts/testflight_release.sh --check`가 새 프로파일로 통과하는지 본다.
   - docs/todo.md의 두 항목을 지우거나 고친다. architecture.md·community.md를 고치고, todo.md "실기기 검증"에 확인 항목을 넣는다. next-prompt.md도 고친다.
   - 커밋·푸시·TestFlight는 대표가 요청할 때만 한다.
```
