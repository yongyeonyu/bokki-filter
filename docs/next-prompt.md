# 다음 세션 프롬프트

2026-12-26 갱신 · [개발 및 시험 목록](todo.md) · [구조](architecture.md) · [출시](release.md)

## 새 채팅에 붙여 넣기

```text
BOKKI Filter main 개발을 이어서 진행해줘. AGENTS.md, docs/next-prompt.md, docs/todo.md, docs/architecture.md를 먼저 읽고 git status --short와 origin/main, 디자인 워크트리가 모두 Clean인지 확인해.

현재 상태:
- App Store 공개판: 1.0.3(35)
- TestFlight 내부판: 1.0.4(41) VALID · "BOKKI Filter Team" 노출 완료 (커밋 18fd0e8 / dde7ac9: BYOA 백그라운드 preview_look 후보 유지·App Attest 키 회전 복구·회수 세션 정리, Gallery Light + A1 전체 UI 마감, 하단 우측 Undo·Redo·Reset, 좌우 하단 BatchPeek 탭 이동, Filter Market [MARKET_DISABLED] 주석 비활성화 및 구매 아이콘 우상단 이동, 동영상 첫 프레임 썸네일 즉시 표시 및 재생 중 슬라이더 무지연 반영, VisionCutout Float32 수정, BOKKIBYOA 1.0.0 + Release BOKKI_BYOA_HOST 주입)
- main 최신 커밋(41 이후 추가 반영, GitHub 푸시 완료): Decorate 120Hz GPU NLE 캔버스 풀세트 및 동영상 세그먼트 타임라인 확장 — 항목별 CGImage 스프라이트 캐시(DecorSpriteCache) + 제스처 중 CPU 재래스터화 0회 순수 GPU 행렬 변환(LiveItemTransform) + 실시간 한 획 LiveStrokeCanvas, 등방 손글씨 세그먼트(.drawing, Draw | Move 전환·+ New), Emoji 탭(24종 2열 가로 그리드 + 자유 입력, 5탭 UISegmentedControl 무말줄임), 4모서리 NLE 핸들(삭제·복제·좌우반전·크기/회전) + 두 손가락 동시 핀치/회전 + 인스펙터(Duplicate·Flip·Center·Back·Front·Delete·Opacity 10~100%) + 중앙 X/Y 및 45° 마그네틱 스냅·햅틱, 단일 동영상 Decorate 활성화 + 세그먼트 등장 구간 Timeline(In/Out 핸들·실시간 프레임 탐색) + VideoDecorCompositor Metal GPU 하드웨어 내보내기 합성. (BOKKI-Filter-Test 단위 4스위트 63/63 통과, DecorateUITests 7/7 통과 및 스크린샷 육안 검수 완료)

기존 작업과 사용자 데이터를 보존하고, 산출물은 반드시 외장 볼륨(/Volumes/BOKKIFilterWork, 필요 시 hdiutil attach "/Volumes/외장형HDD/BOKKIFilterWork3.sparsebundle", 사용 후 Scripts/dev.sh clean 및 hdiutil detach)만 사용해. 시뮬레이터는 BOKKI-Filter-Test(E5284FAB-C400-4484-9D02-BCE1794633F4)만 사용해.

다음 우선순위 작업:
1. 대표 지시에 따라 전체 단위·전체 UI 풀 스위트 회귀 1회 실행 후 TestFlight 1.0.4(42) 업로드(또는 실기기 직접 설치)로 120Hz NLE Decorate(사진·동영상 타임라인) 실기기 터치 체감 및 저장 검증
2. 실기기(BOKKI BYOA 1.0(26)이 설치된 iPhone 18 Pro Max 또는 11 Pro 업데이트 후)에서 Connect this app → Let BYOA manage AI connections → BOKKI BYOA 붙여넣기 등록 → 승인된 외부 AI preview_look 단회 수신 → 취소·수동 저장 확인 및 BYOA 세션과 FILTER_AUTHORITY 일일 자동 갱신(renews: true, ~2027-01-18 만료 전) 조율
3. 실기기에서 Gallery Light UI·동영상 미리보기·프로스티드 포스터 및 docs/todo.md 3절 대화형 회귀 마무리
4. 1.0.4 심사 제출 전 App Store Connect 앱 개인정보 라벨 PostHog 분석 3항목(Product Interaction·Performance Data·Other Diagnostic Data) 대표 직접 게시 및 실기기 이벤트 확인

개인 미디어 외부 전송과 유료 호출은 하지 마. 커밋·푸시·배포·심사 제출은 별도 지시가 있을 때만 진행해.
```

## 2026-12-26 Decorate 120Hz GPU NLE 캔버스 · 손글씨 세그먼트 · 이모티콘 · 동영상 세그먼트 타임라인 (`1.0.4(41)` 이후 `main` 푸시)

- **병목 제거 및 120Hz GPU 아키텍처(`DecoratedPicture.swift`, `DecorRenderer.swift`)**:
  - 기존 드래그 매 틱마다 전체 캔버스(`1170×1560`, 3x 기준 약 `7.3MB`) CPU `CGContext` 할당·네온 그림자 블러·전체 텍스트/스티커 재래스터화 및 `ForEach` 배열 재정렬이 일어나던 구조를 전면 교체했다.
  - 정적 프레임 배경(`DecorBackdropImage`), 항목별 여백 포함 `CGImage` 스프라이트 LRU 캐시(`DecorSpriteCache` → `DecorRenderer.itemSprite`), 제스처 중 모델 변이 없는 순수 GPU 어핀 행렬 변환(`LiveItemTransform`, `.transaction { $0.animation = nil }`, 제스처 종료 시 `commitTransform` 1회 커밋), 실시간 한 획 전용 `LiveStrokeCanvas`로 분리해 터치 이동·확대·회전 중 CPU 재래스터화 0회를 달성했다.
- **NLE 오브젝트 조작·손글씨 세그먼트·이모티콘·동영상 타임라인(`Decoration.swift`, `EditorModel+Decor.swift`, `DecorPanel.swift`, `VideoFilter*.swift`, `BatchExport.swift`)**:
  - **손글씨 세그먼트(`.drawing`)**: 짧은 변 기준 등방 좌표로 묶어 비정방(16:9·4:3) 사진·영상에서도 회전 시 왜곡 없이 이동·크기 조절·회전·색상 변경 가능(`Draw | Move` 스위치 + `+ New` 새 세그먼트 분리, 기존 프로젝트 `strokes` 하위 호환 유지).
  - **`Emoji` 탭**: 사진 5탭(`Text | Emoji | Stickers | Draw | Frame`, `DecorTabSegmentedControl` `apportionsSegmentWidthsByContent = true`로 `"Stickers"` 잘림 0) · 동영상 4탭(`Text | Emoji | Stickers | Draw`), 크리에이터 프리셋 24종 2열 가로 그리드 + 자유 이모지 입력칸(`Add`).
  - **NLE 핸들·인스펙터·마그네틱 스냅**: 4모서리 핸들(`×` 삭제 · `+` 복제 · `⇄` 좌우반전 · `↘` 크기/회전) + 두 손가락 동시 핀치/회전, 인스펙터(`Duplicate`·`Flip`·`Center`·`Back`·`Front`·`Delete`, `Opacity` 10~100%), 가로/세로 중앙선(`±6pt`) 및 45° 각도(`±3.5°`) 자석 스냅 가이드라인·각도 배지·햅틱.
  - **동영상 Decorate + 세그먼트 타임라인**: 단일 동영상 `Decorate` 활성화, `AVPlayer` 30fps 동기화 `DecoratedVideoOverlay`, 인스펙터 최상단 `Timeline` In/Out 핸들 바(`DecorTimeRange`, 드래그 시 QA1820 프레임 스크러빙 + `Full clip`), 동영상 저장 시 `VideoDecorCompositor` 프리베이크 `CIImage` + `FrameLoop` Metal GPU 구간별 하드웨어 합성.
- **검증(`BOKKI-Filter-Test`) 및 볼륨 정리**:
  - 단위 4스위트(`DecorationTests`·`EditorHistoryTests`·`ProjectsTests`·`VideoPreviewTests`) **63 통과 · 0 실패 · 0 건너뜀**.
  - UI(`DecorateUITests`) **7 통과 · 0 실패 · 0 건너뜀**(`decor-nle-emoji-handwriting`, `decor-nle-video-timeline` 등 스크린샷 육안 검수 완료).
  - `Scripts/dev.sh clean` 후 `/Volumes/BOKKIFilterWork` 정상 분리(`disk23` ejected) 완료. 다음 TestFlight(`1.0.4(42)`) 업로드 직전 전체 단위·전체 UI 풀 스위트 회귀 1회를 돌린다.

## 2026-12-26 TestFlight `1.0.4(41)` · `1.0.4(40)` 업로드·`VALID` 완료 · BYOA 연결/후보 유지 복구 · Gallery Light 전체 UI 마감 · 동영상 미리보기 즉시 반영

- **TestFlight `1.0.4(41)` `VALID` 및 내부 그룹 `"BOKKI Filter Team"` 노출 확인(2026-12-26, 커밋 `18fd0e8` / `dde7ac9`, Delivery `bf329232-0850-4e9d-9900-c5c48b762698`)**:
  - 영수증: `/Volumes/BOKKIFilterWork/testflight/20261226T073325Z/verification.json`.
  - BYOA 연결·수신 복구 4건 반영: ① 같은 iPhone에서 `BOKKI BYOA`·외부 AI 앱으로 전환(`scenePhase != .active`)해도 서버의 `preview_look` 후보를 빈 배열로 지우지 않고 5분 유효 기간 유지·전면 복귀 시 동일 `command` UUID로 즉시 `inbox` 수신 ② `Debug`→`TestFlight` 제자리 업데이트 또는 최초 증명 중단으로 기존 App Attest `keyID`가 거부(`401`, `DCError.invalidKey`, `DCError.invalidInput`)될 때 1회 자동 하드웨어 키 회전 및 미확립 키 정리 ③ 일시적 `.inactive` 전환 시 `hub`·연결 태스크 유지 ④ 서버 회수(`401`) 세션 자동 정리(`validatedManagementHub()`) 및 원인별 영어 안내 문구.
  - **1.0.4(41) 마무리 시뮬레이터 전체 회귀(`BOKKI-Filter-Test`)**: `BOKKIFilterTests` **1,327개 중 1,311 통과 · 0 실패 · 16 건너뜀**(151스위트, 첫 실행), `BOKKIFilterUITests` **73개 중 58 통과 · 0 실패 · 15 건너뜀**(첫 실행; `StoreShots`/iPad 10건 + `[MARKET_DISABLED]` 5건 건너뜀).
- **TestFlight `1.0.4(40)` `VALID` 및 내부 그룹 `"BOKKI Filter Team"` 노출 확인(2026-12-26, 커밋 `d577257`, Delivery `63157cd7-82fc-40be-921e-6a41aaacac88`)**:
  - 영수증: `/Volumes/BOKKIFilterWork/testflight/20261226T043133Z/verification.json`.
  - Release 구성에 `BOKKI_BYOA_HOST=bokki-byoa.axony99.workers.dev` 반영 완료(`BOKKIBYOA 1.0.0` 정식 태그 `7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b`).
  - **두 실기기 설치 이력**: `iPhone 18 Pro Max`(`00008160-000E195A1140000A`, `BOKKI BYOA 1.0(26)` 설치 확인) 및 `iPhone 11 Pro`(`00008030-001628201AD2802E`) 하드웨어 벤치(Chart 34 실파일 사진·SDR·HLG10 10비트, 프로스티드 포스터 `VisionCutout` `Float32` 수정 후 `+31.48ms` 미리보기·12MP 저장, MobileSAM CPU, 하드웨어 인코더 3종, 영상 `verify` 15/15·`cancel` 5지점) 완료.
- **출시·서버·웹사이트 현황**:
  - App Store: **1.0.3(35) 판매 중**(2026-12-10 `READY_FOR_SALE`).
  - TestFlight: **1.0.4(41) VALID · "BOKKI Filter Team" 노출 완료**(2026-12-26). `main`에는 그 위로 120Hz NLE Decorate + 동영상 타임라인 커밋이 추가되어 있음.
  - Filter Market 서버(`https://market.bokkiyaw.com`): Worker `11b29729-8715-4daf-88e3-816ef8910c68`(2026-12-14, 64종 반영, HTTP 200). 앱 내 진입점은 `[MARKET_DISABLED]` 주석 비활성화 상태.
  - 웹사이트(`~/Documents/bokkiyaw-site`): `/privacy/filter/` 영·한 PostHog 익명 분석 문구 프로덕션 배포 완료(`469ccc6`). 1.0.4 심사 제출 전 App Store Connect 개인정보 라벨 3항목 대표 직접 게시 필요.
