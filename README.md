# BOKKI Filter

사진과 동영상에 필터를 입히는 앱입니다. 지금은 사진 선택, 도시 필터 적용, 공유까지 됩니다. 동영상, D-Log, Custom, 가져온 LUT는 아직 없습니다.

## 만들려는 것

- 도시 필터: 고정 프리셋으로 배포하고, 사용자가 바꿀 수 없습니다.
- 사용자 정의 필터 1개.
- 외부에서 가져온 LUT: 레시피로 튜닝할 수 있습니다.
- 사진과 동영상 모두 필터 적용. DJI Osmo Pocket 3, Osmo Action의 D-Log 원본 지원.
- LUT 적용과 인코딩이 빨라야 합니다.

## 정해진 규칙

- 앱 문구는 영어만 씁니다.
- 필터 이름은 도시 이름이고, 중국 도시(홍콩, 마카오 포함)는 쓰지 않습니다.
- 메뉴와 컨트롤은 요청 없이 늘리지 않습니다.
- 색이 바뀌면 재인코딩이 필요합니다. 무인코딩은 자르기, 합치기처럼 색을 건드리지 않는 작업에만 씁니다.

## 구조

- **필터 엔진은 받아 쓰기만 합니다.** 원본은 BOKKI CAM 저장소이고, 여기서 수정하지 않습니다.
  - 엔진과 도시 목록: `../BOKKI Cam/Packages/CameraLUTKit`
  - 큐브 파일: `../BOKKI Cam/ShotGuide/LUTs`
  - 두 폴더가 `~/Documents`에 나란히 있어야 빌드됩니다. 엔진을 고치면 다음 빌드에 바로 반영됩니다.
- 무손실 편집 엔진 후보: `../BOKKI Editor`의 `BOKKICore`. 아직 연결하지 않았습니다.

## 빌드

`project.yml`에서 프로젝트를 만듭니다. `.xcodeproj`는 저장소에 넣지 않습니다.

```bash
xcodegen generate
```

```bash
xcodebuild -project BOKKIFilter.xcodeproj -scheme BOKKIFilter -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
```

## 가격 구조 (미정)

유료 다운로드의 프로모 코드는 버전·플랫폼당 최대 100개, 4주 유효입니다. 인앱 결제는 프로모 코드가 2026-03-26에 종료되어 오퍼 코드(앱당 분기 100만 개, 최대 6개월)를 씁니다.

## 아직 안 한 것

번들 ID `com.bokki.filter`는 프로젝트에만 적었고, App Store Connect에는 등록하지 않았습니다. D-Log 변환, 내보내기 경로, 화면은 시작 전입니다.
