# BOKKI Filter

2026-12-28 개발 안내 · [새 채팅 인계](docs/next-prompt.md) · [완료·개발·검증 구분](docs/todo.md) · [출시 기록](docs/release.md)

2026-12-28 기준 한국·미국 공개판은 1.0.4(43)입니다. 신규 함수 필터 12종, PRO 배지 위치와 레이어 선택 표시 개선은 심사 대기 중인 1.0.5(44)에 포함됩니다.

BOKKI Chart에서 사진용 프로필 **sRGB · BOKKI Filter**로 내보낸 파일은 사진을 연 뒤 룩 목록의 **All → Import**에서 선택합니다. 가져온 `.cube`는 **Yours**에 보관됩니다.

이미 찍은 사진과 영상에 BOKKI CAM의 도시 필터를 입히는 iPhone·iPad 앱입니다. 원본 화질(해상도, 프레임 수, 비트레이트, 형식, 비트 심도, HDR, 메타데이터)을 그대로 지키고, BOKKI Chart 기준 컷이나 BOKKI CAM 색 정보가 있으면 필터 전에 색을 보정합니다.

- 판매는 무료 다운로드, 7일 체험과 1회 구매 방식입니다. 가격은 App Store Connect에서 정하고 앱은 `Product.displayPrice`를 표시합니다.
- 체험이 끝나면 미리보기는 계속 되고, 사진 한 장은 워터마크로 저장됩니다. PRO 룩·도구, 영상, 여러 장은 구매 화면이 뜹니다(이름 아래 PRO 도구는 흐리게 보이고 누르면 "is part of PRO" 안내가 뜹니다). 무료 사용자에게는 실행할 때마다 구매 화면이 뜹니다. 그룹마다 룩의 20% 이상이 무료입니다.
- 기기: iPhone, iPad(모든 방향, 분할 화면), iPhone Duo(접힘·펼침). iOS / iPadOS 26 이상. 앱 문구는 영어만.

## 기능

BOKKI CAM 연동(개발판): CAM에서 촬영한 한 장이나 한 편을 열면 촬영 룩과 강도, 색 기준 적용 상태를 확인할 수 있다. 새 형식으로 미적용이 명시된 원본은 촬영 룩을 편집할 수 있다. 처리본은 같은 룩을 다시 선택하면 중복 안내가 나온다. 기록이 없는 파일은 기존 방식으로 열린다.

BOKKI LOOK (2026-12-15): BOKKI Chart에서 Osmo Pocket 3 또는 Action 6, 색 모드와 도시 룩을 고르고 같은 영상 맨 앞에 QR을 2초 촬영한 뒤 한 편씩 연다. D-Log M은 해당 기기의 Rec.709 변환 파일을 Pocket3-DLogM-709.cube 또는 Action6-DLogM-709.cube로 이름을 바꿔 All 그룹의 룩 줄 끝 Import로 먼저 등록한다. `DJI OSMO Pocket 3 D-Log M to Rec.709 V1.cube`와 `DJI OSMO Action 6 D-LogM to Rec.709 LUT-11.17.cube`는 이름 변경 없이 인식한다. 등록 전에는 D-Log M QR 영상의 저장·공유가 차단된다. 정보 줄에서 QR과 변환 상태를 확인한 뒤 직접 저장한다. 앞부분은 자동으로 잘리지 않는다. 다른 편집기에서 처리 표시가 사라진 뒤 다시 인식되는 것을 막으려면 Trim에서 QR이 사라진 프레임부터 남긴다.


| 영역 | 내용 |
|---|---|
| 필터 | 도시 필터 76개(기기·미디어별 제한 적용, BOKKI CAM과 같은 목록, 그룹: ƒ(x)·Korea·Clean·Warm·Cinematic·Cool 등, 장면 태그 표시), 강도 0~10, 얼굴 피부 보호, 직접 만든 룩(무료는 받은 것 1개만, 만들기·편집은 PRO, PRO 무제한; 이름은 도시; 받은 룩은 고치면 복사본으로 저장), `.cube` 3D LUT 가져오기(최대 65³, 32MB) |
| 영상 | 영상 트랙만 하드웨어 재인코딩(원본 설정 유지), 오디오·타임코드·메타데이터·자막 트랙은 무인코딩 복사, 픽셀이 안 바뀌면 원본 파일 그대로 |
| 사진 | HEIC→HEIC, JPEG→JPEG(품질 1.0), 그 외→HEIC, 10비트·HDR 게인맵·EXIF/GPS/XMP 유지 |
| 색 보정 | BOKKI CAM이 기록한 색 기준(XMP / QuickTime 메타데이터) 자동 사용, BOKKI Chart 화면을 찍은 "기준 컷" 지정 |
| 일괄 | 사진·영상을 섞어 개수 제한 없이(50개 초과는 시작 전에 확인), 항목을 하나씩 받아 처리. 항목별 실패는 건너뛰고 요약. 사진 보관함의 앨범·날짜를 통째로 골라 "<이름> · BOKKI" 앨범에 저장 |
| 색감 맞추기 | Match colors: 묶음의 노출·화이트밸런스를 연 항목이나 묶음의 중앙값에 맞춘 뒤 룩 |
| 색 편집 (PRO) | 곡선·색 범위·마감 스타일 등으로 룩을 고쳐 저장 |
| 누끼·레이어 (PRO) | 올가미·Pick(MobileSAM, Vision)으로 나눠 레이어마다 룩·빛 효과, 배경(투명·흰색·검정·색)과 테두리 |
| 빛 효과 (PRO) | Light·Lens·Film 패널(햇살·플레어·보케·Blur 등). 영상에는 Blur |
| 꾸미기·콜라주 (PRO) | 120Hz GPU NLE 캔버스(단일 사진·단일 동영상): 텍스트·이모티콘(프리셋 24종+자유 입력)·스티커·이동/크기/회전 가능한 손글씨 세그먼트(`Draw \| Move`), 4모서리 핸들·복제·좌우반전·레이어 순서·불투명도·중앙/45° 마그네틱 스냅, 동영상 세그먼트 등장 구간 `Timeline`(In/Out), 사진 프레임·프로스티드 포스터, 콜라주 |
| RAW | DNG 현상과 "RAW" 슬라이더 |
| BOKKI Creator (개발판) | Files에서 기기 내부 BOKKI CAM → BOKKI Creator 폴더 연결 또는 .bokkicreator 파일 열기. 같은 기기의 사진·영상만 참조 |
| 프로젝트 (PRO) | 편집 상태 저장·다시 열기, 자동 저장("Autosave"), 단일 영상의 Trim·QR 입력 설정 복원 |
| 비교 | 전후 비교 세로선(사진, 재생 중 영상), 길게 눌러 원본 보기 |
| 크기 | 영상 해상도(원본·4K·1440p·1080p·720p·480p), 영상 용량(원본·Low·Medium·High·목표 MB), 맞춤(fit·fill·stretch), 사진 긴 변(원본·4096·2048·1080). 기본값은 항상 원본 |
| 저장 | 사진 보관함(추가 전용 권한), 파일 앱, 공유. 긴 영상은 `BGContinuedProcessingTask`로 백그라운드 계속 |
| 샘플 | 앱에 포함된 사진 2장(거리 인물, 비 오는 밤)과 영상 1개 — 첫 화면 + 메뉴의 "Sample" |
| Apple Log | 자동 인식해 변환한 뒤 룩 적용 |
| 단축어 | "Apply Look" 한 가지(App Intents) |
| Filter Market | 직접 만든 룩(이름은 도시)을 올리고 남의 룩을 내려받기, 프로필 사진(선택)·좋아요·포인트(받기 200포인트, BOKKI 룩 무료)·등록 요청([docs/community.md](docs/community.md)). 서버 `https://market.bokkiyaw.com` (현재 UI 진입점은 `[MARKET_DISABLED]` 임시 주석 비활성화) |
| D-Log | DJI Osmo Action 6 D-Log 변환(눈으로 맞춘 임시값, [docs/dlog-action6.md](docs/dlog-action6.md)) |

## 저장소 구조

```
BOKKIFilter/            앱 코드 (SwiftUI, @Observable)
  Views/                화면 조각 (시작, 편집기, 툴바, 캐러셀, 컨트롤, 옵션, 구매, 진행)
  EditorModel*.swift    편집기 상태와 가져오기·영상·내보내기
  FilterEngine.swift    사진 미리보기·내보내기 (actor)
  VideoFilter*.swift    영상 내보내기 (reader/writer, 무인코딩 복사)
  ColorReference.swift  색 기준 읽기·쓰기    ChartReference.swift  기준 컷 차트 분석
  Store.swift, TimeFloor.swift  체험·구매
  Analytics/            익명 사용 기록(PostHog, 키가 있을 때만; docs/architecture.md "분석")
  Samples/              앱에 넣는 샘플 사진·영상
BOKKIFilterTests/       단위 테스트 (Swift Testing)
BOKKIFilterUITests/     UI 테스트 (XCTest)
Config/                 PostHog.xcconfig(키는 비움; 키는 git이 무시하는 PostHog.local.xcconfig에)
Scripts/                dev.sh(빌드·테스트·정리), TestFlight 파이프라인(BOKKI CAM 것을 옮김), make_*.py(Shared/ 데이터 만들기)
Shared/                 앱과 서버가 같이 읽는 규칙 데이터(이름 규칙, 도시, 레시피 범위, 번들 룩)
server/                 Filter Market 서버 (Cloudflare Workers + D1 + R2, `npm test`)
docs/                   next-prompt.md(지금 상태·다음 프롬프트), todo.md(할 일·검증), approvals.md(승인된 컨트롤), architecture.md, community.md(마켓 설계), release.md, app-store-privacy-label.md, idea.md, dlog-action6.md
store/                  스토어 소재 (source/, qa-layout/은 git에 넣지 않음)
tools/dlog_fit.py       D-Log 짝 영상 맞춤 스크립트
```

## 의존성

`~/Documents` 아래에 나란히 있어야 빌드됩니다. 경로 참조라 엔진을 고치면 다음 빌드에 바로 반영됩니다.

- `../BOKKI Cam/Packages/CameraLUTKit` — 필터 엔진, 도시 목록, 색 기준 계약(`CameraColorReference`). **원본은 BOKKI CAM. 여기서 고치지 않습니다.**
- `../BOKKI Cam/Packages/CameraQualityKit` — 차트 분석(`CameraMediaProcessing`)
- `../BOKKI Cam/ShotGuide/LUTs` — 큐브 파일
- `../bokki-encoder-kit` — 인코더 설정 도우미(`BokkiEncoderCore`)
- PostHog iOS SDK(SPM, `https://github.com/PostHog/posthog-ios.git`, 3.59.3 이상) — 앱 target만

## 빌드와 테스트

`.xcodeproj`는 `project.yml`에서 만들고 저장소에 넣지 않습니다. 빌드 산출물은 외장 볼륨에 둡니다(맥북 디스크에 만들지 않음, [AGENTS.md](AGENTS.md)).

```bash
Scripts/dev.sh generate
```

```bash
Scripts/dev.sh unit
```

```bash
Scripts/dev.sh ui
```

`Scripts/dev.sh`가 외장 볼륨 확인, 한 번에 하나 잠금, 시뮬레이터 고정(`BOKKI-Filter-Test`)을 처리하고 통과/실패/건너뜀을 요약합니다. 스위트 하나만: `Scripts/dev.sh unit -only-testing:BOKKIFilterTests/<스위트>`. `Scripts/dev.sh clean`은 빌드 중에는 정리를 거부하고 시험 기록·공용 임시 파일·배포 영수증을 보존합니다. `--scratch-only`를 붙이면 Filter 전용 임시 폴더만 정리합니다. 테스트 현황과 실기기 검증은 [docs/todo.md](docs/todo.md) 4.

## 남은 일과 시험

남은 일, 대표 결정 대기, 실기기 검증, 테스트 현황은 [docs/todo.md](docs/todo.md) 하나에 있습니다. 지금 상태와 다음 세션에 붙일 프롬프트는 [docs/next-prompt.md](docs/next-prompt.md).

## 출시

App Store Connect 앱, 인앱 상품, TestFlight, 개인정보, 웹사이트, 스토어 소재는 [docs/release.md](docs/release.md)에 모았습니다.
