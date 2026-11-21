# 인수인계 프롬프트 (새 대화에 그대로 붙여 넣기)

> 이 파일은 최신 인수인계 하나만 둡니다. 새로 쓸 때 덮어씁니다. 마지막 갱신: 2026-11-21.

---

BOKKI Filter(`~/Documents/BOKKI Filter`, iOS 26 SwiftUI, XcodeGen) 출시 작업을 이어서 해 줘. 먼저 `AGENTS.md`, `README.md`, `docs/todo.md`, `docs/test.md`, `docs/architecture.md`를 읽어(출시 작업이면 `docs/release.md`도). 코드로 남은 일은 `docs/todo.md`, 실기기 확인과 테스트 현황은 `docs/test.md`에만 있고, 끝낸 항목은 거기서 지우거나 체크해.

규칙 요약: 엔진(`../BOKKI Cam/Packages/CameraLUTKit`)은 여기서 고치지 않음, 앱 문구 영어만, 승인된 것 외 컨트롤 추가 금지, 커밋·푸시·배포는 요청 시에만, 빌드·임시·시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(맥북 디스크 금지, 다 쓰면 `Scripts/dev.sh clean`), 빌드·테스트는 `Scripts/dev.sh`(잠금·시뮬레이터 고정 포함), 시뮬레이터는 BOKKI Filter 전용만(`BOKKI-Filter-Test` DCAAAB62-…, 스토어 촬영용 `BOKKI-Filter-ProMax` CA56F921-…, `BOKKI-Filter-iPad13` 39843F96-…), 공용 아이폰 11 Pro는 `/tmp/bokki-device-00008030-001628201AD2802E.lock`. 계획은 높은 모델, 하위 에이전트는 낮은 모델로. 대표에게 물을 것은 한국어 객관식(2~4개, 추천을 맨 앞에).

## 지금 상태

- 코드: 1.0 기능이 모두 main에 있다. 그 위에 리뷰·성능 수정이 올라가 있다(a0469f1 편집기·보관함, 50ca64a 영상·내보내기, 69b6f77 사진·색, 그 뒤 마무리 커밋: 구매 복원 조회, 취소 시 대기분 저장, 공유 중 폴더 보호).
- 엔진: BOKKI Cam main의 `.cubebin` 번들, Float 큐브 값, HDR 할레이션·블룸 변경에 맞춰 빌드·테스트됨. Filter 쪽 수정은 `UserLooks.swift` 한 줄뿐이었다.
- TestFlight: 1.0(18)이 내부 그룹에 있다(1.0(17) 뒤로 들어간 것: 메인 툴바 오른쪽 프로필 버튼과 포인트 시트(닉네임·포인트·적립·사용 내역), 그룹마다 20% 이상 무료(Miami·Prague·Nice·Brussels·Rio), 마켓 Get 가격 표시 "Get · 200 points"와 확인 창(BOKKI 룩은 무료), 단축어 룩 확인·오래된 결과 정리, 마켓 사진 캐시, Profile의 GeoNames 출처). 1.0(17): 1.0(16) 뒤로 들어간 것: 제목 왼쪽 가방 버튼의 구매 창과 무료 사용자에게 실행마다 뜨는 구매 안내, 설정 Profile의 사람 아이콘, 그룹마다 무료 룩 하나 더(Rome·Los Angeles·Maldives·Berlin·Singapore·Porto), 이름 아래 사진 정보는 항상 아랫줄, 누끼 Pick이 CPU로(아이폰 11 수정), 마켓 포인트 좋아요·받기 10점(하루 1000, 서버 2026-11-21 배포), 최적화 2차). 1.0(16): 1.0(15) 뒤로 들어간 것: 색 편집기 전체 화면·디스켓 저장·휴지통 삭제·7점 곡선, 마켓 카드 크게 보기와 내 카드 삭제, 커스텀 룩에서 빛 효과 제외, 누끼 두 룩의 Selected·Background 칩, 비교선이 가운데에서 시작; 서버 `toneCurve`는 2026-11-20 배포). 1.0(15): 1.0(14) 뒤로 들어간 것: 마켓 정렬 줄의 Share 버튼(내 룩 고르기 → 공유 시트)과 색 편집기 Share 삭제, 빈 마켓의 점선 카드 틀, 붓·지우개 원, Colour 도구와 Range, Brush·Erase의 색 메뉴. 1.0(13) 뒤로 1.0(14)에 들어간 것: 마켓 화면 새 디자인(큰 첫 카드·알약·카드, 계정·공유 화면), 내 룩 카드 메뉴의 등록 요청(안 될 때 이유 표시), 누끼 Blend width 테두리, Pick Sensitivity, Lasso의 Magnetic·Sensitivity, 슬라이더를 끄는 동안 작은 그림으로 미리보기. 1.0(12) 뒤로 1.0(13)에 들어간 것: 첫 화면이 편집 화면(가운데 +, 왼쪽 위 최근 프로젝트 카드, 사진이 없을 때 기본 사진으로 룩 미리보기), 첫 실행 나라·닉네임 화면 대신 설정의 Profile, Market 칩 맨 왼쪽, 색 편집기 Share 항상 표시, 누끼의 Selected 룩이 메인 룩·이름 줄을 쓸어 Background 보기·프로젝트에 누끼 저장, Light 시트를 Light·Lens·Film 탭으로 나누고 빛 효과 12가지(BOKKI CAM 엔진 8973e51). Filter Market 주소는 Release 빌드에 들어 있다(서버·방침은 docs/action-items.md 맨 위). 실기기 확인 항목은 test.md. 구매 확인 키(`ASC_*`)가 아직 없어 등록 요청은 막혀 있다.
- App Store Connect: 문구·스크린샷 14장·미리보기 영상·인앱 상품 2개가 올라가 있고 심사 제출만 남았다.
- 웹사이트: Filter 제품·지원·개인정보 페이지가 새 기능까지 반영돼 배포돼 있다.
- 서버(market.bokkiyaw.com): 2026-11-21 두 번째 배포(버전 b1e33931, D1 마이그레이션 0003 적용): 마켓 Get 가격 — BOKKI 계정(staff) 룩 0, 그 밖 200포인트(만든 사람 100), 다시 받기 무료. 앱의 가격 표시·확인 창은 1.0(18)에 들어갔다(드라이브가 돌아온 뒤 단위 650개·UI 31개(6 건너뜀) 통과와 시뮬레이터 화면("Get · 200 points", 확인 창)을 확인). 그 전 배포(버전 b6a40e43): `/v1/me`에 포인트 내역 `history`(최근 100줄)가 붙고, Miami·Prague·Nice·Brussels·Rio가 무료 룩이라 포인트로 열 수 없다. 앱 쪽 프로필 버튼·무료 룩 변경도 1.0(18)에 들어갔다. 1.0(17) 이하는 이 5개를 PRO로 보이고 포인트로 열면 서버가 거절한다.

## 마지막 실행

- 2026-11-18 `BOKKI-Filter-Test`: 단위 453개(52 스위트) 모두 통과, 건너뜀 2(`BOKKI_PERF=1`일 때만 도는 계측). UI는 2026-11-17에 22개 중 16 통과, 6 건너뜀, 실패 0이고 그 뒤 다시 돌리지 않음. 간헐 실패하던 `StoreKitTests.askToBuyIsPendingNotAFailure`는 이번에 통과(맥 부하가 높을 때만 떨어짐, todo.md).
- 외장 볼륨은 2026-11-18에 정리했다(DerivedData, tmp, shots). `shots/`의 보조 스크립트는 사라졌고 그 역할은 저장소의 `Scripts/dev.sh`가 한다. 스토어용 최종 소재는 저장소의 `store/final/`(git 제외)에 있다.
- 시뮬레이터(iOS 27.0)의 재생기는 영상 합성을 그리지 않는다. 영상 룩은 `VideoPreviewTests`(프레임을 직접 읽음)나 실기기로 본다.

## TestFlight 기록

- 1.0(3): 2026-11-17, Delivery 8e5dc1ab-d2ed-45cc-b523-ad6aa0472425, VALID, 내부 그룹(BOKKI Filter Team), 영수증 확인.
- 1.0(4): 2026-11-17, Delivery 95aa0f06-d691-4fcd-a516-e05b8295565e, VALID, 내부 그룹(BOKKI Filter Team), 영수증 확인.
- 1.0(5): 2026-11-17, Delivery e0e10bc3-f09f-4a7c-bae8-38d0a7be2c4d, VALID, 내부 그룹, 영수증 확인.
- 1.0(6): 2026-11-19, Delivery 3526266a-2d12-4937-b3c3-91e59b4a3f15, VALID, 내부 그룹, 영수증 확인.
- 1.0(7): 2026-11-19, Delivery b8c7aa28-d7d5-4ed4-8920-0277f3974407, VALID, 내부 그룹, 영수증 확인.
- 1.0(8): 2026-11-19, Delivery 81dc36dc-2c03-4785-a3f5-f5f2f8a8b63f, VALID, 내부 그룹, 영수증 확인.
- 1.0(9): 2026-11-19, Delivery 07cd8619-a92f-4343-b214-0c677c92dcd2, VALID, 내부 그룹(스크립트 확인 시점엔 목록에 늦게 떠서 다시 조회해 확인), 영수증 run.log.
- 1.0(10): 2026-11-20, Delivery 43a106af-afcd-48c0-8f01-7b3244af4c69, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261119T183314Z/verification.json`. Filter Market 주소가 들어간 첫 빌드.
- 1.0(11): 2026-11-20, Delivery 8577778a-5adf-4493-adab-734df6f303a0, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261119T184135Z/verification.json`. 커밋 24ed60b 위에서 올림(작업 트리 깨끗).
- 1.0(12): 2026-11-20, Delivery a9bea548-c7d3-4ac3-80c1-76b4365113aa, VALID, 내부 그룹. 올가미 부분 룩이 Original 위에서도 적용되는 수정.
- 1.0(18): 2026-11-21, Delivery c2724fb3-6aab-42b9-bd9e-6ee3602e9875, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261121T053743Z/verification.json`. 커밋 5fe0d00 위에서 올림(작업 트리 깨끗).
- 1.0(17): 2026-11-21, Delivery 67620089-ad38-49d9-a320-d2da1359e350, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261120T153049Z/verification.json`. 커밋 c497e3c 위에서 올림(작업 트리 깨끗).
- 1.0(16): 2026-11-20, Delivery 5774ae40-21a1-48b1-a0ab-ac6d681c287c, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261120T105829Z/verification.json`. 앞 커밋 위에서 올림.
- 1.0(15): 2026-11-20, Delivery a94c9be0-f018-4365-851b-9829a65e8895, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261120T052841Z/verification.json`. 커밋 5b74e73 위에서 올림.
- 1.0(14): 2026-11-20, Delivery d0c1911f-9bf0-4bce-9d43-ad16be54e093, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261120T040902Z/verification.json`. 커밋 a0182a6 위에서 올림.
- 1.0(13): 2026-11-20, Delivery a2a1f714-89c5-400b-95a0-f8a620f0bdbf, VALID, 내부 그룹, 영수증 `/Volumes/BOKKIFilterWork/testflight/20261120T020928Z/verification.json`. 커밋 2dd21b4 위에서 올림(작업 트리 깨끗).

## 2026-11-19 TestFlight 그룹 수정

기존 "BOKKI Filter Internal" 그룹은 이름만 내부였고 실제로는 외부 그룹(`isInternalGroup: false`)이며 테스터가 0명이라 TestFlight 앱에 빌드가 안 보였다. 진짜 내부 그룹 "BOKKI Filter Team"(`3bd82c77-4056-4dea-818f-e7321088391d`, 모든 빌드 접근)을 만들고 계정 소유자를 테스터로 추가(초대 메일 발송, 상태 INVITED). 1.0(2)~(9)이 이 그룹에 들어 있다. `Scripts/testflight.env`의 그룹 ID도 바꿨다. 기존 외부 그룹은 그대로 둠.
