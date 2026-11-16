# 인수인계 프롬프트 (새 대화에 그대로 붙여 넣기)

> 이 파일은 최신 인수인계 하나만 둡니다. 새로 쓸 때 덮어씁니다. 마지막 갱신: 2026-11-17.

---

BOKKI Filter(`~/Documents/BOKKI Filter`, iOS 26 SwiftUI, XcodeGen) 출시 작업을 이어서 해 줘. 먼저 `AGENTS.md`, `README.md`, `docs/architecture.md`, `docs/release.md`, `docs/idea.md`를 읽어. 규칙 요약: 엔진(`../BOKKI Cam/Packages/CameraLUTKit`)은 여기서 고치지 않음, 앱 문구 영어만, 승인된 것 외 컨트롤 추가 금지, 커밋·푸시·배포는 요청 시에만, 빌드·임시·시뮬레이터 산출물은 외장 볼륨 `/Volumes/BOKKIFilterWork`(맥북 디스크 금지, 다 쓰면 지우고 `hdiutil compact`), 시뮬레이터는 BOKKI Filter 전용 3대만(`BOKKI-Filter-Test` DCAAAB62-…, 스토어 촬영용 `BOKKI-Filter-ProMax` CA56F921-…, `BOKKI-Filter-iPad13` 39843F96-…), 빌드는 `/tmp/bokki-filter-build.lock`으로 한 번에 하나, 공용 아이폰 11 Pro는 `/tmp/bokki-device-00008030-001628201AD2802E.lock`. 계획은 높은 모델, 하위 에이전트는 낮은 모델로. 대표에게 물을 것은 객관식, 답은 한국어.

## 지금 상태 (2026-11-17)

- 차별점(대표 결정): "LUT 적용"이 아니라 사진을 읽는 알고리즘 룩 + 자체 인코더 엔진으로 영상도 빠르고 쉽게. 추가 아이디어를 전부 1.0에 넣기로 함.
- 1.0에 새로 들어간 것(모두 main에 푸시):
  - 전후 비교 세로선(툴바 `bokki.filter.compare`, 사진·재생 중 영상).
  - Match colors: 묶음의 노출·화이트밸런스를 연 항목 또는 평균에 맞춘 뒤 룩(`ToneMatch`, `ToneMeasure`, 옵션 시트).
  - Album or day: 사진 보관함의 앨범·날짜를 골라 한 번에, 결과는 "<이름> · BOKKI" 앨범(`PhotoLibrarySource`, `AlbumPickerView`, `EditorModel+Album`). 50개 초과는 시작 확인.
  - 스트리밍 일괄(`BatchItem`, `BatchExport.run(items:)`): 항목을 하나씩 가져와 처리·전달, 개수 제한 없음. 진행 문구 "3 of 12 · about 2 min left", 영상 목표 용량을 묶음 전체로 나누기.
  - Apple Log 자동 인식·변환(`LogDetection`, `DLogConversion.appleLog`), 항목별 판정. D-Log는 수동 LOG 버튼 유지.
  - 저장 결과 표시(`ExportFacts`): "Saved to Photos · Audio copied · 10-bit HEVC · 42 s".
  - 단축어 "Apply Look"(`ApplyLookIntent`), 앱과 단축어를 통틀어 저장은 한 번에 하나(`ExportGate`).
  - 엔진 HDR 보존(BOKKI Cam main, HDRCUBE1116)이 반영됨.
- App Store Connect: 앱 6835251448, 인앱 상품 2개 Ready to Submit(`com.bokki.filter.trial7` 무료, `com.bokki.filter.unlock`), 심사용 스크린샷 포함.
- 웹사이트: Filter 제품·지원·개인정보 페이지 실제 배포됨(200). 새 기능·읽기 권한 반영은 아직.
- 스토어 소재: `store/final/`(iPhone 6.9" 7장, iPad 13" 5장 — iPad는 새 기능 장면 아직, 미리보기 영상 초안), `store/listing.md`(새 기능 반영). 업로드 전 대표 확인.

## 남은 일

1. **실기기에서 가장 먼저**: 영상 편집 화면에서 룩을 바꾸면 재생 화면이 바뀌는지, 영상의 전후 비교 세로선. 시뮬레이터에서는 룩 합성을 건 뒤 재생기가 멈춰 바뀌지 않음(프레임 자체는 `VideoPreviewTests`에서 맞음). 기기에서도 안 바뀌면 `EditorModel+Video.apply`의 합성 교체 방식을 고쳐야 함.
2. 공유 시트 확장: App Group `group.com.bokki.filter`를 개발자 포털에서 만들어야 시작 가능(API로 불가).
3. 실기기 확인 목록은 `docs/release.md` "남은 일" 참고(실제 보관함·iCloud·앨범 생성, Apple Log 촬영본, 긴 일괄 백그라운드, 단축어).
4. 스토어: iPad 새 기능 장면, 미리보기 영상 재편집(영상 구간은 실기기 녹화로), 대표 확인 후 업로드. 얼굴 보호 켬/끔 비교는 시뮬레이터 캡처에서 차이가 안 보여 뺌 — 얼굴 보호가 실제로 얼마나 작동하는지 기기에서 확인.
5. 웹사이트: Filter 페이지와 개인정보 방침에 새 기능(보관함 읽기, 단축어) 반영 후 배포(대표 승인, `/tmp/bokkiyaw-site.lock`).
6. 아이폰 11 Pro로 `FilterBench` 속도 측정해 `docs/release.md`에만 기록.
7. 심사 제출(대표 확인).

## 마지막 실행

- 2026-11-17 `BOKKI-Filter-Test`: 단위 344개(43 스위트) 전부 통과. UI 22개 — 16 통과, 6 건너뜀(레이아웃 투어 4, 스토어 촬영 1, 아이패드 전용 1), 실패 0(전후 비교 테스트 1개는 한 번 실패 후 원인 수정, 2회 연속 통과).
- TestFlight: 아래 "TestFlight 기록" 참고.
- 촬영·빌드 보조 스크립트는 외장 볼륨 `/Volumes/BOKKIFilterWork/shots/`(build.sh, unit.sh, ui.sh, scene.sh, quick.sh, compose.py). 볼륨을 비우면 사라지므로 필요하면 다시 만든다.

## TestFlight 기록

- 1.0(2): 2026-11-16, VALID, 내부 그룹.
- 1.0(3): 2026-11-17, Delivery 8e5dc1ab-d2ed-45cc-b523-ad6aa0472425, VALID, 내부 그룹(BOKKI Filter Internal), 영수증 확인. 새 기능 전부 포함(공유 시트 확장 제외).
