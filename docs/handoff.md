# 인수인계 프롬프트 (새 대화에 그대로 붙여 넣기)

> 이 파일은 최신 인수인계 하나만 둡니다. 새로 쓸 때 덮어씁니다. 마지막 갱신: 2026-11-17.

---

BOKKI Filter(`~/Documents/BOKKI Filter`, iOS 26 SwiftUI, XcodeGen) 출시 작업을 이어서 해 줘. 먼저 `AGENTS.md`, `README.md`, `docs/todo.md`, `docs/architecture.md`, `docs/release.md`를 읽어. 남은 일은 `docs/todo.md`에만 있고, 끝낸 항목은 거기서 지워.

규칙 요약: 엔진(`../BOKKI Cam/Packages/CameraLUTKit`)은 여기서 고치지 않음, 앱 문구 영어만, 승인된 것 외 컨트롤 추가 금지, 커밋·푸시·배포는 요청 시에만, 빌드·임시·시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(맥북 디스크 금지, 다 쓰면 지우고 `hdiutil compact`), 시뮬레이터는 BOKKI Filter 전용 3대만(`BOKKI-Filter-Test` DCAAAB62-…, 스토어 촬영용 `BOKKI-Filter-ProMax` CA56F921-…, `BOKKI-Filter-iPad13` 39843F96-…), 빌드는 `/tmp/bokki-filter-build.lock`으로 한 번에 하나, 공용 아이폰 11 Pro는 `/tmp/bokki-device-00008030-001628201AD2802E.lock`. 계획은 높은 모델, 하위 에이전트는 낮은 모델로. 대표에게 물을 것은 한국어 객관식(2~4개, 추천을 맨 앞에).

## 지금 상태

- 코드: 1.0 기능이 모두 main에 있다. 그 위에 리뷰·성능 수정이 올라가 있다(a0469f1 편집기·보관함, 50ca64a 영상·내보내기, 69b6f77 사진·색, 그 뒤 마무리 커밋: 구매 복원 조회, 취소 시 대기분 저장, 공유 중 폴더 보호).
- 엔진: BOKKI Cam main의 `.cubebin` 번들, Float 큐브 값, HDR 할레이션·블룸 변경에 맞춰 빌드·테스트됨. Filter 쪽 수정은 `UserLooks.swift` 한 줄뿐이었다.
- TestFlight: 1.0(5)가 내부 그룹에 있다(1.0(4) + 단축어 실패 알림, 커밋 5dfe7ec).
- App Store Connect: 문구·스크린샷 14장·미리보기 영상·인앱 상품 2개가 올라가 있고 심사 제출만 남았다.
- 웹사이트: Filter 제품·지원·개인정보 페이지가 새 기능까지 반영돼 배포돼 있다.

## 마지막 실행

- 2026-11-17 `BOKKI-Filter-Test`, BOKKI Cam main: 단위 452개(52 스위트) 중 451 통과, 실패 1, 건너뜀 2(`BOKKI_PERF=1`일 때만 도는 계측). 실패한 `StoreKitTests.askToBuyIsPendingNotAFailure`는 맥 부하 평균 100 이상에서 전체 실행 때만 떨어졌고, 그 스위트만 3번 다시 돌려 모두 통과했다(todo.md 3). UI 22개 — 16 통과, 6 건너뜀(레이아웃 투어 4, 스토어 촬영 1, 아이패드 전용 1), 실패 0.
- 보조 스크립트는 외장 볼륨 `/Volumes/BOKKIFilterWork/shots/`(build.sh, unit.sh, ui.sh, scene.sh, compose.py, cam-branch.sh). 볼륨을 비우면 사라지므로 필요하면 다시 만든다.
- 시뮬레이터(iOS 27.0)의 재생기는 영상 합성을 그리지 않는다. 영상 룩은 `VideoPreviewTests`(프레임을 직접 읽음)나 실기기로 본다.

## TestFlight 기록

- 1.0(3): 2026-11-17, Delivery 8e5dc1ab-d2ed-45cc-b523-ad6aa0472425, VALID, 내부 그룹(BOKKI Filter Internal), 영수증 확인.
- 1.0(4): 2026-11-17, Delivery 95aa0f06-d691-4fcd-a516-e05b8295565e, VALID, 내부 그룹(BOKKI Filter Internal), 영수증 확인.
- 1.0(5): 2026-11-17, Delivery e0e10bc3-f09f-4a7c-bae8-38d0a7be2c4d, VALID, 내부 그룹, 영수증 확인.
