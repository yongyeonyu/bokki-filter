# BOKKI Filter 구조

코드를 고치기 전에 읽는 설계 요약입니다(2026-11-21 출시 점검 반영). 바꿀 때 이 문서도 같이 고칩니다.

## 화면과 상태

- `ContentView`는 얇은 루트입니다. 상태는 `@Observable @MainActor` `EditorModel` 하나가 들고, 화면은 `Views/` 조각이 읽습니다.
- `EditorModel`은 조정자입니다. 색 기준·차트 상태와 영상 세션 상태는 작은 타입으로 나눠 들고(`EditorSessions.swift`), 화면용 전달 속성을 둡니다.
- 레이아웃은 크기로만 정합니다(`EditorLayout.swift`): `.stacked`(세로, 좁은 폭) · `.landscape`(아이폰 가로) · `.wide`(아이패드 가로, 듀오 펼침 가로). 회전이나 창 크기 변경에도 상태를 잃지 않습니다. 아이패드 세로와 듀오 펼침 세로는 `.stacked`.
- 창은 하나만 씁니다(`UIApplicationSupportsMultipleScenes` 끔). 두 창이 같은 임시 폴더를 지우는 문제를 막습니다.
- 가져오기가 겹칠 때: 가져오기마다 번호(`importGeneration`)를 받고, 가장 최근 것만 화면과 일괄 상태를 바꿉니다. 밀려난 가져오기는 자기가 받은 파일만 지웁니다. 가져오는 동안 열려 있던 일괄 상태는 `committedBatch`에 두었다가 실패하거나 밀려나면 그대로 되돌립니다. 보관함 항목은 일괄 상태를 바꾸기 전에 먼저 받습니다.
- "Opening" 표시(`importProgress`)는 첫 미리보기가 보이면 끝납니다(썸네일 줄이 다 될 때까지 기다리지 않음). 그동안 저장 버튼은 꺼져 있고, 모델도 저장을 받지 않습니다(`isOpeningItem` = `importProgress` 또는 넘긴 항목을 여는 `previewTask`; `startSave`, `save(to:)`, `paywallDismissed`와 저장 버튼이 같이 본다). 넘긴 항목이 열리는 동안 저장하면 룩이 Original로 저장되던 문제를 막는다(2026-11-21). `previewTask`는 관찰되는 속성이다(`@ObservationIgnored`를 붙이지 않는다): "Opening"이 먼저 끝나므로(`importProgress` nil에 nil을 또 써도 알림이 없다) 작업이 끝난 것을 알려야 저장 버튼이 다시 켜진다. 안 알리면 한 번 넘긴 뒤 버튼이 꺼진 채 남는다(2026-11-26).

## 사진 (`FilterEngine`, actor)

1. 원본을 읽어 방향을 바로 세운 `CIImage`로 만듭니다. 미리보기 1800px, 썸네일 240px.
2. 색 기준이 있으면 필터 전에 3×3 행렬(선형 Display P3)을 적용합니다. 엔진 호출은 항상 `includesCorrection: false`이고 파일별 행렬을 직접 적용합니다. 엔진의 전역 훅(`CameraLUTInputCorrection.install`)은 일괄 처리에서 파일마다 값이 달라 쓰지 않습니다.
3. 필터(`CameraLUTRender`) → 크기 조절(Lanczos, 확대 안 함) → 인코딩.
4. 형식: HEIC→HEIC, JPEG→JPEG(품질 1.0), 그 외→HEIC. 원본이 10비트 이상이거나 HDR이면 10비트. 게인맵은 원본 것을 방향에 맞춰 돌려 붙입니다. EXIF/GPS/XMP는 유지하고 크기·방향 태그는 새 값으로 씁니다.
5. Original + 보정 없음 + 크기 그대로면 원본 바이트를 그대로 돌려줍니다.
6. 너무 큰 사진(약 120MP, 10비트는 60MP 초과)은 메모리 보호를 위해 거절하고 이유를 보여 줍니다.
7. 투명한 부분이 있는 사진(PNG 등)은 흰 바탕에 합친 뒤 필터를 입힙니다.

HDR·넓은 색역(2026-11-25 시뮬레이터 측정, `HighlightSurvivalTests`): PQ 사진의 SDR 흰색 2배(1.97)는 Original 1.95, Seoul 1.89, Jeju 2.01, Sapporo 1.95로 남습니다. P3 초록은 Original·Seoul·Jeju에서 sRGB 밖에 남고(Jeju는 파랑 값이 바뀜), Sapporo에서는 sRGB 안으로 들어옵니다. 다른 룩은 재지 않았습니다.

## 영상 (`VideoFilter*`)

- 하이브리드: 영상 트랙만 `AVAssetReader` → Core Image 렌더 → `AVAssetWriter`(하드웨어 HEVC/H.264)로 다시 인코딩하고, 오디오·타임코드·메타데이터·자막 트랙은 `outputSettings: nil`로 무인코딩 복사합니다.
- 원본 설정 유지: 해상도, 프레임 타이밍, 비트레이트(못 읽으면 픽셀×fps×bpp 보호값), 코덱(H.264면 H.264, 그 외 HEVC), 비트 심도(hvcC·avcC로 판별, ProRes는 10비트; H.264는 H.264로 두므로 8비트보다 깊으면 8비트로 저장하고 경고), 색 태그, HDR 정적 메타데이터, 생성 날짜.
- 비트레이트 상한: 하드웨어 HEVC가 받는 범위로 자릅니다. ProRes 같은 원본은 원본 비트레이트가 아니라 bpp 식으로 정합니다.
- 픽셀이 안 바뀌면(Original, 보정 없음, 크기 그대로) 원본 파일을 그대로 저장합니다.
- 크기 조절은 같은 렌더 단계의 Core Image로 합니다(HDR을 톤매핑하는 `AVVideoComposition` 스케일러는 쓰지 않음). 레터박스 오프셋과 크기는 짝수.
- 동시에 처리하는 프레임 수는 해상도에 따라 줄입니다(8K에서 1).
- 사진 전용 필터(`CameraLUTPresets.isPhotoOnly`)는 영상에 쓰지 않습니다.
- 영상 트랙은 어디서나 `mainVideoTrack`(첫 켜진 영상 트랙, 없으면 첫 트랙) 하나로 고른다(정보·Log 판정·포스터·내보내기). 포스터는 첫 프레임 시각에서 뜬다. 내보내는 동안 200ms마다 writer 상태를 보고, writer가 혼자 실패하거나 취소되면 모든 파이프를 끝내 멈춘 채 기다리지 않는다(`Pipes.watch`).
- 경고로 알리는 것: Dolby Vision이 HLG로 바뀜, 공간(MV-HEVC) 영상이 2D가 됨, H.264 10비트·HDR이 8비트가 됨, 4:2:2/4:4:4가 4:2:0으로 바뀜(H.264 포함), 복사하지 못한 트랙, 일부 프레임 필터 실패(프레임 3개까지는 경고, 그보다 많으면 저장 실패. 전체의 1%를 넘어도 실패지만 프레임이 100개 이상일 때만 본다: `VideoLimits.gradeVerdict`).

## 색 기준 (`ColorReference.swift`, 계약은 엔진의 `CameraColorReference`)

- 사진: XMP 네임스페이스 `https://bokki.app/ns/colorreference/1.0/`, 접두사 `bokkicr`, 속성 `bokkicr:ColorReference`(JSON).
- 영상: QuickTime 키 `mdta/com.bokki.colorreference`(JSON).
- 내용: 스키마 버전, 3×3 행렬(행 우선), chartID, focus, deviceModel, cameraID, 생성 시각, `appliedToPixels`.
- 읽을 때 검사: 버전 1만, 유한한 값 ±4 이내, 행 합 범위, |det| > 0.05, 문자열 길이 제한. 통과 못 하면 무시합니다.
- 이중 보정 방지: `appliedToPixels == true`면 다시 적용하지 않습니다. 보정을 적용해 저장하면 `true`로 기록하고, 보정 없이 필터를 구워 저장하면 기준 태그를 지웁니다. 영상도 같다(`videoMetadataWriter(lookBaked:)`, `BatchExport.changesMoviePixels`: 강도 0 초과 룩·Log 변환·항등이 아닌 맞춤이면 "픽셀이 바뀜"). 적용됨 표시가 있거나 읽을 수 없는 기준 항목은 남긴다.
- 우선순위: 파일 자체의 기준 > 같은 일괄 작업의 기준 컷.

## 기준 컷 (`ChartReference.swift`)

- BOKKI Chart의 "Chart for BOKKI Filter" 화면(검은 바탕, 네 모서리 흰 표식 + ColorChecker 24패치, `ChartTargets.json` = cc24_after2014)을 찍은 사진이나 영상 프레임에서 행렬을 구합니다.
- 표식 4개 → 호모그래피 → 패치 샘플링 → ΔE2000 → 가중 릿지 최소제곱 3×3. 노출 차이는 행렬에 넣지 않습니다(밝기 이득 제거).
- 받아들이는 조건: 표식 발견, 사각형이 볼록·충분히 큼, 신뢰 패치 수, 평균 ΔE(보정 후) ≤ 6이고 보정 전의 0.9배 이하, 최대 ≤ 20, 밝기 상관 ≥ 0.9, 행 합 0.8~1.25.
- 화면은 인쇄 카드가 아니므로 "정확한 측정"이라고 쓰지 않습니다. CAM이 RAW로 측정한 메타데이터보다 정확도가 낮습니다.

## 체험과 구매 (`Store.swift`, `TimeFloor.swift`)

- 구매 전(체험 전·후)에도 사진 한 장(`batch`가 비고 영상이 아님)은 `runSave`가 `watermarked`로 저장합니다. `Watermark.swift`가 크기를 정한 뒤 우하단에 "BOKKI Filter · 룩 이름"과 EXIF 카메라 줄을 사진 색(그 자리 평균색의 같은 색조, 밝으면 어둡게·어두우면 밝게)으로 70% 불투명하게 찍습니다. 작은 사진(짧은 변 120px 미만이거나 두 줄이 안 들어감)은 한 줄(룩 이름, 안 들어가면 "BOKKI Filter")로 줄여 최소 6pt까지 줄여서라도 찍습니다(`Watermark.layout`). 워터마크 저장 판정은 순수 함수 `freeWatermarkedSave`입니다. 영상·여러 장·단축어는 그대로 구매가 필요합니다.

- StoreKit 2. 체험 시작 = 0원 비소모성 체험 상품 거래의 `originalPurchaseDate`(재설치·다른 기기에서도 같음). App Review 지침 3.1.1의 방식입니다.
- 시계를 되돌려도 체험이 늘지 않도록 키체인에 "본 적 있는 가장 늦은 시각"(`TimeFloor`)을 두고, 판정 시각은 max(저장값, 시계, 새로 받은 App Store 시각)입니다. 저장값은 시계를 따라 자유롭게 올라가고, 새 App Store 시각도 저장값을 올립니다(2026-11-21). 시계가 저장값이나 체험 시작보다 10분(`TimeFloor.tolerance`) 넘게 뒤면 의심스러운 시계(`clockIsSuspect`)이고, 새 App Store 시각이 올 때까지 진행 중인 체험은 끝난 것으로 봅니다(구매자는 상관없음). 판정은 순수 함수 `Access.decide`.
- 시계를 잠깐 미래(예: 2030년)로 돌렸던 정직한 사용자가 잠기지 않게: 시계가 의심스럽고 구매하지 않았을 때만, 15분에 한 번까지 `AppTransaction.refresh()`로 새로 서명된 App Store 시각 T를 받고(`askForTrustedTimeIfNeeded`, `refreshEntitlements`와 `allowsExport`에서), 저장값이 T보다 10분 넘게 미래면 T로 내립니다. 받은 T는 단조 시계로 앞으로 옮기며 15분만 씁니다(`TrustedTime`). 오프라인이면 온라인이 될 때까지 체험은 끝난 상태입니다.
- 키체인 쓰기가 거부되면(서명 안 된 빌드 등) 그 실행 동안 메모리 값으로 계속합니다. 키체인 왕복 테스트는 서명된 빌드에서만 돌고 시뮬레이터 테스트에서는 건너뜁니다.
- 저장·공유 경로는 모두 `save(to:)`의 권한 확인을 지납니다. 환불·취소는 `Transaction.updates`로 반영됩니다.
- 권한 조회가 겹치면 나중에 시작한 것이 이깁니다(`refreshSerial`, `appliedSerial`): 더 늦게 시작한 조회가 이미 답을 낸 뒤에 끝난 조회 결과는 버립니다. 늦게 시작한 조회가 아직 읽는 중이면 먼저 끝난 답을 일단 적용합니다(구매 복원이 자기 답을 보고 판단하도록). 서명된 App Store 시각 요청은 시계가 의심스러울 때만, 15분에 한 번까지입니다.
- 테스트가 구매 확인을 바꿔 끼우는 `EditorModel.exportGate`는 `#if DEBUG` 안에만 있습니다. 릴리스 빌드에는 `store.allowsExport()`를 건너뛰는 길이 없습니다.
- 구매 화면: 가격은 `displayPrice`, 구매 복원, 개인정보 처리방침·이용약관(Apple 표준 EULA)·지원 링크.
- `-BokkiAccess` 등 디버그 실행 인자는 `#if DEBUG` 안에만 있습니다.

## 저장 (`EditorModel+Export`, `ExportDelivery`, `ExportFiles`, `BackgroundExport`)

- 내보내기마다 `export-<UUID>` 폴더. 취소·실패 시 지우고, 실행 중인 내보내기 폴더는 정리 대상에서 뺍니다.
- 한 번에 하나만 저장합니다. 저장 중에는 가져오기와 두 번째 저장을 막습니다.
- 저장 작업은 어느 경로로 시작하든 `exportTask`에 있습니다(버튼의 `startSave`, 직접 기다리는 `save(to:)`). 그래서 저장 버튼의 중지와 시스템의 백그라운드 시간 회수(`ExportRun`)가 둘 다에 닿습니다.
- 사진 보관함 권한(추가 전용)은 내보내기 전에 묻습니다. 거부되면 결과를 버리지 않습니다.
- `BGContinuedProcessingTask`의 launch handler는 앱 실행이 끝나기 전에 등록해야 한다: `AppDelegate.didFinishLaunching`이 `BackgroundExport.registerLaunchHandler()`를 한 번 부르고(결과는 기억해 두고, 실패하면 디버그에서 한 줄 남긴다), `begin()`은 등록하지 않고 제출만 한다. 등록이 안 됐으면 제출하지 않고 앞서 하던 대로 앞에서 저장한다.
- 긴 영상은 `BGContinuedProcessingTask`로 시스템 진행 표시와 함께 계속합니다. 백그라운드 GPU 권한(entitlement)은 쓰지 않으므로, 시스템이 작업을 끝내면 이유를 알려 줍니다(`ExportRun.Expiry`: 일반 백그라운드 시간이 끝남 / 백그라운드에서 멈춤). 만료 처리기는 반환 전에 작업을 끝냅니다(`MainActor.assumeIsolated`). 저장·공유 시트가 열리지 못하면 취소와 구분해 알립니다(`FolderExportOutcome.couldNotOpen`). 식별자는 하나(`com.bokki.filter.export.run`)를 처음 내보낼 때 한 번 등록해 계속 씁니다(등록은 해제할 수 없고 내보내기는 한 번에 하나라서).
- 구매 화면 때문에 기다리던 저장은 화면이 닫힐 때 이어서 합니다. 그사이 새 사진을 가져오기 시작했으면 저장하지 않고 "A new picture is coming in, so nothing was saved. Tap Save again."을 띄웁니다(바뀌는 사진을 대신 저장하지 않음).
- 앱과 단축어(`ApplyLookIntent`)는 한 프로세스에서 `ExportGate.shared`로 한 번에 하나만 내보냅니다. 저장(`perform`)이 먼저 잡고 모든 출구에서 놓습니다. 단축어가 잡고 있으면 "BOKKI Filter is busy saving…"를 보이고 아무것도 하지 않습니다. 테스트의 모델은 `processGate`를 자기 것으로 바꿉니다.
- 단축어의 룩 목록(`LookQuery.catalog`)은 프로세스에서 한 번만 읽어 둡니다. 실행하면 이 목록으로 룩 이름부터 확인하고(`isKnown`, 없으면 바로 "This look is not available any more."), 큐브는 저장 잠금과 구매 확인을 지난 뒤에 읽습니다.
- 단축어 결과는 `export-intent-<UUID>` 폴더에 남겨 단축어 앱이 가져가게 합니다. 다음 단축어 실행이 만든 지 1시간(`ExportFiles.intentOutputLifetime`)이 지난 폴더를 지우고, 그 전이면 앱 시작 정리(`ExportFiles.removeAll`)가 지웁니다.
- 단축어는 파일마다 따로 처리해(`BatchExport.run`) 성공한 것만 돌려주고, 일부가 실패하면 결과 대화(`ProvidesDialog`)로 "N of M files could not be filtered and are left out. <첫 이유>"를 알립니다(`failureNote`). 전부 성공하면 빈 대화입니다. 전부 실패하면 오류로 끝납니다. 단축어 앱이 이 대화를 실제로 보여 주는지는 실기기 확인 대기([todo.md](todo.md) 5.2).

## 일괄 처리 (`BatchExport`, `BatchItem`, `ToneMeasure`)

- 항목(`BatchItem`)은 차례가 올 때 가져옵니다(fetch → 만들기 → sink 또는 보관 → 가져오기가 만든 임시 원본 삭제). 항목 하나가 실패하면 이유와 함께 세고 계속합니다. 취소하면 멈추고 치웁니다. 취소·시간 초과·권한 상실로 멈추면 이미 넘긴 개수를 알리고(`DeliveredCount`, `stoppedText`), 일괄 메모("Colors could not be matched…" 등)를 결과 문구에 붙입니다(`Produced.notes`). 진행은 항목 무게(영상은 초, 사진은 1) 안에서 가져오기 15% + 내보내기 85%이고 뒤로 가지 않습니다(`Meter`).
- 사진 앱으로 가는 사진은 최대 8장(또는 200MB)씩 한 번의 보관함 변경으로 넘깁니다(`groupSink`). 취소해도 이미 만든 대기분은 넘긴 뒤 멈추고, 넘기는 중인 변경은 취소로 끊기지 않습니다(권한이 사라진 경우는 넘기지 않음).
- 공유 시트가 읽는 `batch-*` 폴더는 시트가 닫힐 때까지 잡아 둡니다(`EditorModel.lastShared` → `BatchExport.hold/release`). 그동안 시작하는 다른 일괄(단축어)은 그 폴더를 지우지 않습니다.
- 사진 보관함으로 저장하면 sink가 항목마다 `photoSaver.save([file], toAlbum: batchAlbumTitle)`를 부르고 파일을 지웁니다. 파일·공유는 끝까지 모았다가 한 번에 넘기므로, 시작 전에 원본 크기 합으로 빈 공간을 확인합니다.
- 진행 문구(`EditorModel.remainingText`): "3 of 12 · about 2 min left". 5초가 지나고 3%를 넘기기 전에는 시간을 말하지 않습니다.
- Match colors(`ToneMatch`, `ExportSettings.toneMatch`): 순서는 색 기준 → Log 변환 → 톤 맞춤 → 필터. 항목마다 자기 통계(사진: 작은 복사본, 영상: 길이에 걸친 최대 5장)를 한 번 재고, 목표(`.openItem` = 열린 항목, `.average` = 모든 항목의 평균)로 가는 곱셈 하나(영상은 클립 전체에 같은 값)를 필터 앞에 적용합니다. 평균은 첫 패스에서 모든 항목을 가져와 재므로 진행의 처음 15%를 씁니다. 통계는 `MatchStatsCache`에 항목별로 남겨 두 번 재지 않습니다. 목표를 믿을 수 없으면 맞추지 않고 경고 하나를 더합니다. 항목이 하나뿐인 저장은 이 설정을 무시합니다.
- 영상 총 목표 크기(`ExportSettings.totalTarget`): 켜면 목표 MB를 영상 길이 비율로 나눕니다(`ExportSettings.share`). 항목마다 `targetIsReachable`을 따로 봅니다. 해상도는 어떤 항목도 키우지 않습니다(`outputSize`).
- Apple Log: 영상마다 `LogDetection`으로 찾고(찾으면 항상 Apple Log 변환, D-Log를 겹치지 않음), 못 찾았을 때만 LOG 버튼(D-Log)을 따릅니다. 변환한 영상은 SDR Rec.709로 태그를 씁니다(`SourceColor.convertedToRec709`). 썸네일과 그래프도 같은 변환을 거칩니다.
- 나란히 보기(split)는 미리보기 합성 핸들러에서만 읽습니다. 내보내기는 읽지 않습니다.

## 앨범·날짜 일괄 (`EditorModel+Album`, `PhotoLibrarySource`, `AlbumPickerView`)

- 가운데 +와 편집 툴바의 "Choose" 메뉴에 "Album or day"(`bokki.filter.add.album`)가 있고, 시트에서 고르면 `openLibraryGroup`이 다른 가져오기와 같은 길(`beginImport` → `open(items:group:)`)로 `ImportedItem.asset`을 엽니다. 저장 중에는 막힙니다.
- 열 때는 편집기에 띄울 첫 항목만 `libraryReader.fetch`로 가져옵니다. 나머지는 일괄 저장이 그 항목에 이를 때 가져옵니다(`BatchItem.fetch`). 처음 가져온 파일은 `keptAsset`으로 남겨 저장이 다시 받지 않게 하고, 일괄이 바뀌면 지웁니다.
- 앨범·날짜가 아닌 가져오기(선택, 파일, 샘플)는 `batchAlbumTitle`과 `batchGroupTitle`을 비웁니다. 가져오기가 밀려나 이전 일괄로 돌아가면 이 값도 같이 돌아갑니다(`BatchState`).
- 일괄 도중 보관함 권한이 회수되면(`PhotoLibraryReader.accessFailure`) 항목별 실패로 세지 않고 일괄을 멈춘 뒤 설정 안내를 보입니다. 이미 저장된 것은 남습니다.
- 결과는 `<제목> · BOKKI` 앨범으로 갑니다(항목 하나짜리 그룹도). 앨범에는 읽기·쓰기 권한이 필요하고 저장 전에 먼저 묻습니다. 거부되고 추가 권한만 있으면 앨범 없이 저장하고 끝 문구가 그렇게 말합니다(`canPutInAlbum`).
- 항목이 50개를 넘으면 구매 확인 뒤, 작업 전에 "Filter N items?"를 한 번 묻습니다(`batchConfirmThreshold`, `batchNotice`). 시간 추정은 말하지 않습니다.
- 평균으로 맞추기(`.average`)는 첫 패스에서 모든 항목을 한 번씩 가져와 잽니다. 그때 받은 파일은 디스크 512MB까지 `KeptSources`에 두었다가 그 항목 차례에 그대로 쓰고(다시 받지 않음), 넘치는 것만 지웠다가 다시 받습니다. 끝나거나 멈추면 쓰지 않은 파일은 지웁니다(통계는 `matchStats`에 남음).
- 미리보기의 Match colors: `.average`이고 일괄의 모든 항목 통계가 `matchStats`에 있을 때만 열린 항목에 평균 쪽 보정(`matchAdjustment`)을 보여 줍니다. 미리보기를 위해 새로 재지 않습니다. `.openItem`은 열린 항목에 변화가 없습니다. 열린 항목은 `batch[batchPosition]`입니다.
- 디버그: `-BokkiDemoAlbum <Documents 안 폴더>`(없으면 그라디언트 JPEG 5장)와 `-BokkiDemoOpenAlbum`.

## 즐겨찾기 (`Favorites.swift`, `EditorModel+Favorites.swift`)

- 하트가 룩을 룩 이름 기준으로 저장합니다(룩당 하나): 강도, 얼굴 효과, 직접 조정할 수 있는 룩은 조정값(`CameraLUTRecipe`, `UserLooks.sanitized` 범위). UserDefaults `bokki.filter.favorites.v1`, 읽을 때 `Favorites.sanitized`가 범위·중복·개수(200)를 정리합니다. 가득 차면 없어진 룩의 하트를 먼저 비우고, 그래도 차 있으면 "Favorites are full (200)…"으로 알립니다(`Favorites.adding`).
- 즐겨찾기인 룩이 열려 있는 동안 강도·얼굴·조정값을 바꾸면 저장값이 따라갑니다(`syncFavorite`; 슬라이더를 끄는 동안은 쓰지 않고 손을 뗄 때 한 번). 내 룩 목록·레시피·마감·빛 효과는 UserDefaults의 JSON을 한 번 풀어 두고 쓸 때 함께 바꿉니다(`DecodedDefaults`, 저장소를 붙잡아 동일성으로 비교). Favorites 탭(All 다음)에서 룩을 고르면 저장값이 되살아납니다(`choose`); 다른 탭에서 고르면 현재 설정을 그대로 둡니다.

## PRO 기능 (2026-11-19)

- **무엇이 PRO인가**: `ProLooks.isPro` — 수식(레시피)·마감 효과가 있는 번들 룩과 커스텀 룩. 일반 `.cube` 룩은 무료. 커스텀 룩은 무료 사용자에게 가장 먼저 만든 것 하나와 가장 먼저 받은 것 하나(`UserLooks.keptFreeIDs`, 바탕과 상관없이)만 무료이고 나머지는 모두 PRO(2026-11-22 대표 결정). 색 편집기 열기와 새 룩 저장(`openColorEditor`, `openTune`, `forkLook`, `saveCustom`, `startSaveAs`)은 `proTool`/`allows`(`EditorModel+Favorites`)를 지난다: 무료는 모두 막히고(`CustomAllowance.freeMadeLimit`=0, `allows`는 `store.hasPro`) `CustomAllowance.fullMessage` 한 줄(자세한 개수는 아래 "개수" 문단). 빛 효과·누끼는 그대로 PRO. 그 밖에 그룹마다 룩의 5분의 1 이상(올림, `ProLooks.freeShare`)이 무료가 되도록 `ProLooks.alsoFree`(2026-11-20: Rome·Los Angeles·Maldives·Berlin·Singapore·Porto, 2026-11-21: Miami·Prague·Nice·Brussels·Rio; Clean은 Seoul·Bangkok). 무료가 바뀌면 `Shared/base-looks.json`의 `pro`도 같이 바꾸고 서버를 배포한다(포인트로 여는 룩 판정). 제목 왼쪽 가방 버튼(`bokki.filter.purchases.open`) → `PurchasesView`: 지금 상태(체험·구매·무료), 체험 시작·구매(`displayPrice`), 구매 이력(`Store.purchaseHistory` = `Transaction.all`, 환불 표시), Restore Purchases, App Store 관리 링크. 어두운 바탕·샴페인 골드의 유료 사진 앱식 구성(위 큰 사진 = 열린 사진이나 샘플, 혜택 5줄, Lifetime 가격 카드, Unlock PRO 버튼, 체험 버튼). 무료 사용자(체험 안 함·끝남)는 실행할 때마다 이 화면이 뜬다(`offerAtLaunch`; 디버그 `-BokkiAccess`일 때는 `-BokkiLaunchOffer`가 있어야). 홈보다 먼저 보이도록(2026-11-21 대표) 실행 때 `launchCover`(구매 화면 색)가 편집기를 가리고, `Store.load(accessKnown:)`가 권한을 읽자마자(상품 로딩 전) 판정해 화면을 애니메이션 없이 띄운다. 화면이 닫히거나 띄우지 않기로 하면 덮개가 걷히고, 권한 읽기가 늦어도 2초 뒤에는 걷힌다. 버튼을 누르면 누른 버튼에만 대기 표시(`PurchaseButton.spins`), 체험 버튼 아래에는 Apple 0원 확인 창 안내(`trialConfirmNote`). 체험(7일)과 구매는 `Store.hasPro`. 체험이 끝난 뒤: 일반 LUT 한 장은 워터마크 저장, PRO 룩 저장·영상·여러 장·불빛·누끼·색 편집·프로젝트는 구매 화면(`EditorModel.requirePro`). 환불이나 Apple 계정 변경으로 구매가 사라지면 `Store.refreshEntitlements`가 알아채 `accessNotice`("The unlock is no longer on this Apple Account…")로 한 번 알린다.
- **비교선**(`PictureSurface`): 항상 켜져 있고 0~1 전 범위(`SplitCompare`), 처음·닫은 뒤에는 가운데(`SplitCompare.start` 0.5), 잡을 때 100%·평소 30%. 선을 잡은 손가락의 스와이프는 페이지/룩 이동이 아니다: 선을 만지거나 놓은 시각(`grabbedAt`)에서 0.5초 안에 끝난 스와이프만 걸러 낸다(시스템이 제스처를 끊어도 플래그가 남지 않는다). 선이 0이면 영상 프레임 합성을 건너뛴다. 멈춘 영상의 선 끌기는 한 번에 하나의 되감기만 하고 그 사이 요청은 하나로 합친다(`RedrawGate`). 썸네일은 고른 룩 → 화면의 그룹 → 나머지 순으로 그린다(`thumbnailOrder`). 그래프의 룩 이전 색상띠는 엔진이 한 번만 만든다.
- **닫기**(`EditorModel+Close`): 열린 항목·일괄·참조·누끼를 모두 정리하고 편집 화면에 + 버튼만 남긴다(시작 화면은 없다: 앱은 항상 편집 화면으로 열린다).
- **일괄 넘겨 보기**(`EditorModel+Preview`): `batchPosition`이 열린 항목이다. 저장은 항상 전체 `batch`를 돈다.
- **옆 미리보기**(`Views/BatchPeek`): 일괄이 2개 이상이면 사진 좌우 빈 공간(아래쪽)에 앞 2개·뒤 2개 항목을 작은 카드로 겹쳐 보여 준다(`neighbours`, 터치 없음). 자리는 `placement`가 정한다: 세로로 긴 사진은 좌우 빈 공간(`beside`), 가로로 긴 사진은 위아래 빈 공간의 아래쪽 모서리(`below`), 빈 공간이 없으면 사진 아래쪽 모서리 위에 더 작은 카드(`over`). 섬네일은 카드가 뜰 때 만든다: 파일은 ImageIO(영상이면 첫 프레임), 보관함은 `PHImageManager`(네트워크 안 씀), 선택 항목은 사진이면 데이터에서, 영상이면 선택기가 건넨 파일에서 첫 프레임(`MovieStill`: 복사본을 만들지 않고, 영상을 데이터로 받지 않는다. 전에는 영상 전체를 메모리에 읽고도 빈 카드였다, 2026-11-26). 못 만들면 빈 카드.
- **불빛**(`LightEffects`, `LightPanel`): (블러(`BlurEffect.swift`, 2026-11-24)는 엔진 것이 아니라 앱의 Core Image다: `LayerBlur`가 올가미 등으로 고른 부분(`selected`)과 나머지(`rest`)에 각자 종류·세기(`PartBlur`, 0~1)를 가지고, 누끼가 없으면 `rest`가 사진 전체이고 `selected`는 기다린다. 두 층은 `Cutout.keep` 마스크로 `CIBlendWithMask`로 합친다. Motion은 각도(`PartBlur.angle`, 0~360°) 슬라이더가 있다. 종류 9개(`BlurKind`: Bokeh·Gaussian·Motion·Hexagon·Pixel·Box·Disc·Zoom·Crystal)는 크기를 사진 짧은 변의 비율(`reach`)로 정해 어떤 해상도에서도 같게 보이고, 블러는 가장자리를 붙들어(`clampedToExtent`) 읽는다. 저장·프로젝트는 `LightEffects.blur`(없으면 꺼짐), 마켓에는 올라가지 않는다. 영상에는 이 블러 하나만 건다(2026-11-25): 영상을 열면 Light 버튼이 Blur만 있는 패널을 열고, 종류는 가벼운 6개(`BlurKind.videoKinds`; 그 밖은 Gaussian으로 읽음, `LayerBlur.forVideo`)다. 값은 잠금 있는 `VideoBlur` 상자에 두고 프레임 처리기가 프레임마다 읽는다(`SplitPosition`처럼): 슬라이더를 움직이면 상자 값을 바꾸고 멈춘 영상은 `refreshVideoFrame`으로 다시 그리며 합성을 새로 만들지 않는다. 룩 뒤에 그리고, 누르고 있는 "As it came" 합성(`corrected: false`)에는 걸지 않는다. "Separate people"을 켜면 프레임마다 Vision 사람 분리(`PersonMatte`, `VNGeneratePersonSegmentationRequest`, 긴 변 512로 줄여 읽음; 미리보기 `.fast`, 저장 `.balanced`)가 '고른 부분'("People")을 만들고, 못 읽은 프레임은 직전 마스크를 쓰며 처음부터 못 읽으면 사람을 나누지 않은 것처럼 전체에 건다. 저장은 `VideoFilter.export(blur:)`가 룩 뒤에 같은 그림을 그린다(블러만 있어도 원본 파일을 돌려주지 않는다). 시뮬레이터의 Vision 사람 분리는 "E5RT is not supported"로 불안정해 사람 찾기 시험은 실기기에서만 돈다.) 엔진의 빛·렌즈·필름 효과 12가지를 룩 뒤에 사진에만 건다(미리보기·저장 같은 경로). 영상에는 블러만 건다(위). 패널(`LightPanel`, 2026-11-22: 시트가 아니라 사진 아래 인라인. 열면 그래프·이름·강도·룩 자리를 덮고, 아래 컨트롤은 그대로 배치된 채 투명이라 영역 크기가 같아 사진 크기가 안 변한다(`EditorView`의 `lightPanelOver`); 맨 위는 낮은 한 줄(Reset·탭·Done 텍스트 버튼), 그 아래 탭 쪽을 좌우로 쓸어 넘긴다(맨 아래는 마스크로 흐려짐). 효과는 한 번에 하나만 펼친다: 켜면 그것이 열리고 앞서 열려 있던 것은 이름 한 줄로 접히며, 켜진 효과의 이름을 누르면 열고 닫는다(`LightPanel.open`)(`TabView` 페이지); Done이나 `showsLight=false`로 닫음)은 탭 셋: Light(빛줄기·별빛 — 각각 색 입히기 Colour·Hue, 햇살, 렌즈 플레어, 글리터), Lens(블러, 보케, 프리즘, 글로우, 안개), Film(빛샘, 먼지·스크래치, 날짜 도장). 그리는 순서(`LightEffects.apply`): 블러 → 안개 → 보케 → 글로우 → 햇살 → 플레어 → 빛줄기 → 별빛 → 글리터 → 프리즘 → 빛샘 → 먼지 → 날짜. `LightEffects.Context`가 사진에서 오는 것을 넘긴다: 누끼의 고른 부분(`Cutout.keep(extent:)`, 경계를 부드럽게 한 마스크; 보케 배경 흐림은 이것을 선명하게 두고 안개는 덜 얹는다; 누끼가 없으면 보케 흐림 슬라이더를 끄고 안내), 얼굴(먼지가 피함), 날짜. 날짜 도장의 날짜는 `SourceInfo.stampDate`: EXIF `DateTimeOriginal`→`DateTimeDigitized`→TIFF `DateTime`을 카메라 시계 그대로(GMT로 읽고 GMT로 찍어 날짜가 밀리지 않음), 없으면 파일 수정 날짜(파일로 연 사진·일괄 항목), 그것도 없으면 오늘. 무료 워터마크는 최종 크기에서 날짜 도장 상자(`stampBox`)와 닿으면 그 위로 올라간다(`Watermark.place`). 햇살·플레어의 위치는 nil(Auto, 가장 밝은 곳) 또는 0~1 좌표. 슬라이더 범위는 엔진의 `ranges`. 저장된 예전 값(새 키 없음)은 "꺼짐", 빛줄기·별빛의 색은 0으로 읽는다. 마켓은 같은 범위를 `Shared/recipe-ranges.json`의 `light`(엔진 기본값이 세 번째 값, 열거값 목록 포함)로 서버 `cleanLight`가 자른다(`UserFinishTests`가 둘이 같은지 본다).
- **색 편집**(`CustomRecipe`, `ColorEditorParts`, `LookTuning`): 커스텀 슬롯과 이름 붙인 커스텀 룩(`user-custom-<UUID>`, 항등 큐브 + 레시피)은 레시피 전 항목을 `CustomRecipe.sanitized` 범위로 저장하고, 가져온 큐브는 여섯 슬라이더만(`UserLooks.sanitized(_:for:)`). 곡선은 점 7개(1/8…7/8, `CustomRecipe.draggedCurve`)로 엔진 `CameraLUTRecipe.toneCurve`(BOKKI CAM CURVE1120: OKLab 밝기에 더하는 손 곡선, 앱은 점마다 ±0.3)를 바꾼다. 마켓에는 `Shared/recipe-ranges.json`의 "toneCurve"로 같은 범위가 서버에서 잘린다(`server/src/recipe.js`). Shadows·Contrast·Highlights는 슬라이더로만, 색 범위는 6개 밴드, Auto는 `CustomRecipe.automatic`(사진 톤 측정). 조절 버튼으로 여는 편집기는 전체 화면(`fullScreenCover`): 위에 Reset·Auto·Done 줄, 그 아래 미리보기(`TuningPreview`, 높이의 약 42%, 누르고 있으면 원본), 아래는 스크롤되는 그래프·곡선·슬라이더. 넓은 가로 화면(폭 700pt 초과)은 미리보기 왼쪽, 조절 오른쪽.
- **프로젝트**(`Projects`, `EditorModel+Projects`): `Documents/Projects/<UUID>/project.json` + `item-N.*`. 사진·Files 영상은 복사, 사진 앱 영상은 식별자만. 읽을 때 `Projects.sanitized`가 버전·경로·범위를 검사한다. 저장은 200개까지만 복사하고 알린다(`cappedText`), 닫기·다른 프로젝트 열기가 저장을 멈춘다. 열 때 없는 항목은 개수로 알리고(`missingText`), 열린 항목은 같은 항목으로 맞춘다(`mappedPosition`). 프로젝트 상태는 그 프로젝트의 가져오기가 실제로 열렸을 때만 입힌다. 마스크를 못 읽으면 알린다.
- **누끼**(`Cutout`, `MaskCanvas`, `VisionCutout`): 회색 마스크를 가장자리에서 양쪽으로 가우시안 블러(너비 = 짧은 변 비율)하고 `CIBlendWithAlphaMask`로 "룩 적용"과 "룩 앞 그림"을 섞는다. `inside`는 선택한 부분이 가질 룩의 몫(화면 "Selected filter", 기본 1), `outside`는 바깥이 가질 룩의 몫(화면 "Background filter", 기본 0). 매트 알파 = outside + (inside − outside) × 마스크. 각 부분은 자기 룩을 가질 수 있다(`insideLook`/`outsideLook`, nil이면 사진 전체의 룩을 따른다; `FilterEngine.graded`가 부분별 룩을 따로 렌더해 `blend(inside:outside:original:)`로 마스크 경계에서 섞는다. 사진 전체 룩이 Original이어도 부분 룩은 적용된다). 슬라이더 앞 국기를 누르면 아래에서 룩 목록이 올라오고 그림이 작아진다(`LookChoice`). 필터·Blend width 슬라이더를 누르고 있는 동안 화면은 분홍 면 대신 가장자리만 흰색으로 그린다(`cutoutOutline`): 마스크를 실제 이음과 같은 너비로 블러한 a·(1−a) 띠라 Blend width를 올릴수록 넓고 부드러워진다(0이면 가는 선). 룩 → 누끼 → 불빛 순서. 마스크가 비면 누끼는 없는 것으로 본다(`activeCutout`). 붓·지우개 한 획 동안(`beginCutoutStroke`…`endCutoutStroke`)은 `dragging`을 켜 미리보기를 작은 크기로 그리고, 고른 비율(`coverage`, 마스크 전체 훑기)은 획이 끝날 때 센다(일반 붓은 칠하는 즉시 "고름"). 외곽선 캐시는 Blend width를 0.0025 단위로 묶는다(`outlineFeather`). 올가미 선·붓 원은 `StrokeTrace`를 읽는 `StrokeMarks`만 다시 그린다(시트 전체가 아님). 사진의 밝기(`MaskEdges.brightnessCache`, 크기 2개)와 자석 올가미의 가장자리 지도(`MagneticLasso.edgeCache`)는 사진마다 한 번 만들고 새 사진이면 비운다(`ImageCache`, 사진을 붙잡아 동일성으로 비교). 픽셀 읽기는 `MaskEdges.context` 하나를 쓴다.
- **MobileSAM**(`MobileSAM.swift`, `Models/MobileSAM/`): 탭한 곳의 윤곽. 인코더(1024 정사각, 한 사진에 1번, `samCache`)와 작은 디코더(탭마다). 디코더의 "마스크 없음" 입력은 한 번만 채우고, 출력은 메모리에서 한 번에 읽는다(`MobileSAM.floats`, Float32·Float16, 그 밖은 하나씩). 점 하나를 사인·코사인 + "앞쪽 점" 임베딩으로 프롬프트를 만들고(`pointToken`), 모델이 내놓는 세 윤곽(부분·물체·전체) 중 모델이 0.9 이상 믿는 것 가운데 가장 큰 것을 고른다(`choose`: 코트를 누르면 사람 전체). Pick 도구의 Sensitivity 슬라이더(`pickSensitivity`, 0·50·100%, 기본 100%=위 규칙 그대로)는 얼마나 가져갈지 정한다: 50%는 가운데 크기의 윤곽(물건), 0%는 가장 작은 윤곽(부분 — 코트만). 이미 고른 것은 바뀌지 않고 다음 탭부터 적용된다(되돌리기로 취소). 올가미는 상자를 쓰므로 Pick의 Sensitivity와는 무관하다.
- **색으로 고르기**(`ColourRange`): 사진을 마스크 크기(긴 변 768)로 줄여 CIELAB으로 한 번 바꿔 둔다(`cutoutLab`, 사진마다). Colour 도구는 탭한 곳 5×5의 평균 색에서 ΔE가 Range 안인 모든 픽셀을 고른다(Range 0~100% → ΔE 4~50, 끝 30%는 부드럽게 줄어듦; 선택에 더하기, 한 단계). Range를 놓으면 그 마지막 색 선택을 같은 자리에서 다시 한다(`redoColourRange`: 바로 전 마스크로 되돌리고 새 범위로 더함, 되돌리기 단계는 그대로; 다른 편집·되돌리기 뒤에는 하지 않음). Brush·Erase의 Colour 메뉴(Any colour / Picked colour / Pick a colour from the photo)에서 Picked colour면 그 색 마스크로 붓을 잘라(`MaskCanvas.stroke(within:)`, `clip(to:mask:)`) 그 색에만 칠하고 그 색만 지운다. 색 마스크는 색·범위가 같으면 다시 쓴다(`colourMaskCache`).
- **자석 올가미**(`MagneticLasso`, Lasso 도구의 Magnetic 스위치, 기본 켜짐): 손으로 그린 선을 사진의 가장자리로 끌어붙인다. 사진을 긴 변 800으로 줄여 밝기의 Sobel 기울기로 가장자리 세기(0~1, 98번째 백분위로 정규화)를 만들고, 선을 3px 간격으로 다시 찍은 뒤 점마다 선의 수직 방향으로 ±reach만큼 후보를 두고 비터비(동적 계획법)로 가장 센 가장자리를 따라가는 매끈한 선을 고른다(옆 점과 2px 넘게 어긋나지 않고, 많이 움직이면 비용, 그린 선에서 멀수록 작은 비용). 고리는 두 바퀴를 돌려 끝과 시작이 만나게 한다. Sensitivity(Lasso 쪽 `lassoSensitivity`, 기본 50%)는 닿는 거리(긴 변의 1%~6%)와 약한 가장자리를 따를지(문턱 0.5~0)를 함께 정한다. 가장자리가 없으면 그린 자리에 남는다. Magnetic이 켜져 있으면 그 선이 곧 선택이다(MobileSAM을 거치지 않음); 끄면 이전 방식(MobileSAM이 고리 안의 것을 찾고 못 찾으면 고리 그대로). Apple의 전경 인식(`VNGenerateForegroundInstanceMaskRequest`, `VisionCutout`)은 "Subject" 버튼과 MobileSAM 실패 시의 대체로 이미 쓰인다. `MLComputeUnits.cpuOnly`(A13에서 GPU·ANE가 빈 마스크를 내서; 변환이 검증된 설정). 출처·라이선스(Apache-2.0)는 `Models/MobileSAM/NOTICE.md`. 네트워크 없음, 약 24MB가 앱에 들어간다. 탭 없는 "Subject"와 MobileSAM 실패 시에는 `VisionCutout`. 프롬프트는 점(앞·뒤)과 상자를 함께 받는다(`Prompt`, `tokens`: 상자가 없으면 SAM처럼 빈 점 하나를 덧붙인다, 최대 10개).
- **올가미**(`EditorModel.selectInLoop`): 그린 고리의 상자를 MobileSAM 상자 프롬프트로 넣어 물체를 찾고(가장 믿는 윤곽), 고리 안(선 바깥으로 짧은 변의 1.5%까지 여유)만 남긴다. 모델이 없거나 고리의 10% 미만만 찾으면 고리 자체를 고른다(`lassoChoice`).
- **가장자리 맞추기**(`MaskEdges.refine`): 모델 마스크는 1024의 4분의 1 해상도라, 캔버스 크기로 늘린 뒤 마스크 한 칸만큼 부드럽게 하고 사진 밝기를 기준으로 한 guided filter(He 등, 적분 영상으로 CPU에서)로 가장자리를 사진의 경계에 옮긴 다음 다시 단단하게 만든다. Core Image의 `CIGuidedFilter`·`CIEdgePreserveUpsampleFilter`는 시험에서 가장자리를 옮기지 못해 쓰지 않는다. 탭·올가미 결과 모두 거친다.
- **되돌리기·확대**: 바뀌기 전 마스크를 통째로 쌓는다(`MaskHistory`, 30단계, 붓질 한 번·탭 한 번·올가미 한 번·Clear가 한 단계). 터치는 UIKit(`CutoutTouchSurface`): 한 손가락은 탭·그리기, 두 손가락은 확대(1~8배)·이동(`CanvasZoom`, 그림이 화면 가장자리에 빈틈을 남기지 않게 묶음). 그리던 중 두 번째 손가락이 닿으면 그 붓질은 취소되고 단계도 남지 않는다. 붓 크기는 화면 기준이라 확대하면 더 가늘게 칠한다. 칠하는 동안 손가락 아래, Brush 슬라이더를 잡는 동안 사진 가운데에 그 크기의 원을 그린다(`CutoutSheet.brushDiameter`: 붓 몫 × 화면에 맞춘 사진의 짧은 변 × 2; 지우개는 점선).

## Filter Market (2026-11-20, 전체 설계: [community.md](community.md))

- **서버**(`server/`, Cloudflare Workers + D1 + R2): API `src/index.js`, 관리 페이지 `/admin`(토큰). `https://market.bokkiyaw.com`에 배포되어 있고, Release 빌드의 `BokkiMarketURL`(Info.plist, https만)이 이 주소다(1.0(10)부터). 주소가 비어 있으면 마켓은 "The Filter Market opens soon."을 보인다. 디버그는 `-BokkiMarketURL <주소>`.
- **같은 규칙을 앱과 서버가 함께 읽는다**(`Shared/`): `name-rules.json`(닉네임·욕설·예약어), `cities.json`(GeoNames 인구 10만 이상 6188곳), `recipe-ranges.json`(레시피 필드 범위, `CustomRecipe.sanitized`와 서버 `recipe.js`), `base-looks.json`(번들 룩 id·나라, BOKKI CAM에서 `Scripts/make_base_looks.py`로 읽기만 해서 만든다). `Shared/tests/name-cases.json`은 양쪽 테스트가 같이 쓴다.
- **이름**(`NameRules`, 서버 `names.js`): 닉네임 3~16자 영문·숫자·`_`·`.`, 대소문자 무시 유일. 검사는 소문자 → 접기 → 악센트 제거 → leet 치환 후 금칙어. 등록 이름은 언어 무관 1~20자, 화면을 깨는 글자(제어·서식·이모지·결합 문자 3개 이상)만 막고 나머지는 관리자가 본다.
- **커스텀 룩 이름은 도시**(`CityNames`, `CityPicker`): 기준 룩 나라(Original 기준이면 계정 나라)의 도시 중 번들 룩 이름이 아니고 내가 아직 안 쓴 것. 저장은 이름 줄의 저장 버튼(`bokki.filter.save-look`, 조절 버튼 왼쪽; 내 룩과 앱의 도시 룩에만)이 지금 레시피·마감을 도시 목록에서 고른 이름으로 남긴다(`startSaveAs`/`finishSaveAs`). 색 편집기에는 저장 버튼이 없다. 미리보기를 누르고 있는 동안(`comparing`) 이름 줄은 레이아웃을 그대로 두고 투명하게 숨긴 뒤 "As it came"만 겹쳐 그린다(사진 틀이 흔들리지 않게). 이름 줄은 두 줄: 첫 줄은 이름·국기·PRO·얼굴 표시, 그 아래 사진 정보(폭과 관계없이 항상 아랫줄, 2026-11-20), 둘째 줄은 도구(팔레트·올가미·불빛·하트·저장(디스켓, `FloppyIcon`)·삭제(휴지통, `canDelete` = `user-` 룩, 확인 대화상자 뒤 `remove`)·조절). `EditorMetrics`의 이름 줄 높이에 둘째 줄 32pt를 더한다.
- **개수**(`CustomAllowance`, 2026-11-22): 무료는 마켓에서 받은 것 1개(가장 먼저 것)만, 직접 만든 것은 0개(`freeMadeLimit`=0, 색 편집기·저장·Tune은 모두 PRO: `allows`는 `store.hasPro`). PRO는 무제한. 만들기는 `hasRoomToMake`(`hasMakeRoom`), 받기는 `hasRoomToGet`(`hasGetRoom`)가 따로 본다. 받은 칸이 비어 있으면 마켓에서 PRO 바탕 룩도 하나 받을 수 있다. 앱이 모르는 바탕(`marketBaseIsPro`)은 무료 사용자에게 막는다. 내려받은 룩을 지우면 칸이 빈다. 체험 중 커스텀 슬롯으로 만든 룩은 바탕 표시 `UserLooks.slotBase`를 가진다. 룩 이름은 도시 이름 전체(최대 40자).
- **내려받은 룩**(`UserLooks.createDownloaded`): 이름 "닉네임 · 도시"(워터마크도 이 이름), 그 자체는 고칠 수 없다. 편집(색 편집기·조절 버튼·저장 버튼)은 복사본으로 열려 첫 변경에서 내가 만든 새 룩으로 저장된다(`openTune` → `LookTuning.onFork` → `forkLook`, 바탕은 `baseLook(of:)`; PRO 전용, 무료는 `openTune`이 PRO 안내). 다시 공유 불가. 이미 받은 마켓 id면 새로 만들지 않고 그 룩을 고른다.
- **포인트로 연 룩**(`MarketUnlocks`): 서버의 `unlocks`를 UserDefaults에 받아 두고 `ProLooks.isPro`가 false를 낸다. 번들 룩 id만 받는다.
- **앱 통신**(`MarketClient` actor): 토큰은 키체인(아래 '계정과 차단')에만, 요청 헤더로만 보낸다(주소에 넣지 않음). 401이면 토큰을 버린다. 오류는 서버의 영어 문장을 그대로 보인다. 취소된 요청(`URLError.cancelled`·취소된 Task)은 `CancellationError`로 올려 화면에서 조용히 무시하고("can't be reached"를 남기지 않는다), 키체인에 토큰을 못 저장하면(`MarketKeychain.save`가 false) 계정 만들기가 "This account could not be saved on this device." 오류로 끝난다.
- **기기 증명**(`MarketAttest`, [community.md](community.md) "App Attest"): 계정 만들기에 키 증명을 담고, 좋아요·받기는 요청에 서명한다(없던 키는 첫 요청 때 `POST /v1/me/attest`, 실행마다 계정당 한 번). 서명하는 요청은 `inTurn`으로 하나씩 보낸다. 키 이름은 이 기기에만 두는 키체인 항목이다. 증명을 만들지 못해도(시뮬레이터, 오프라인, 오류) 요청은 그대로 가고 새 문구는 없다.
- **미리보기 사진**(`MarketPhoto`): 열린 사진으로 룩 적용·미적용 두 장, 긴 변 1080 이하, 600KB 이하. ImageIO가 속성 없이도 EXIF(APP1)·IPTC(APP13)를 쓰므로 바이트에서 APP0·APP2(ICC) 말고는 모두 빼고 보낸다(`stripped`). 서버(`photo.js`)도 같은 규칙으로 거절한다.
- **프로필**(설정 시트의 Profile, `ProfileView`): 나라(기기 지역 기본)와 닉네임. 첫 실행에서는 아무것도 묻지 않는다. 계정은 마켓을 처음 쓸 때 만든다(`connectMarket`; 프로필에서 미리 정한 나라·닉네임을 쓰고, 이미 쓰는 닉네임이면 기본 닉네임으로 만들고 알린다). 계정이 있으면 프로필 저장이 서버에도 간다(`saveProfile`). 올리기(Share) 시트가 열릴 때 계정을 만들고 닉네임을 한 번 확인하게 한다.
- **계정과 차단**: 토큰은 iCloud 키체인(동기화, `AfterFirstUnlock`; iCloud 키체인이 꺼져 있으면 이 기기에만)에 두어, 같은 Apple 계정의 새 기기가 닉네임·포인트·내 룩을 이어받는다(`MarketKeychain`: iCloud 항목을 먼저 읽고, 기기에만 있는 항목은 iCloud로 옮긴 뒤 지운다. 처음 계정 만들기는 actor 안의 Task 하나로 묶어 두 번 만들지 않는다). 제작자 페이지는 `market.creatorFilters`를 써서 좋아요·신고가 양쪽에 반영된다. 차단은 제작자 **계정 id** 기준이고(`blocks` 표, `PUT/DELETE /v1/blocks/<id>`, `GET /v1/me`의 `blocked`) 서버가 목록에서 뺀다. 기기 안(`bokki.filter.market.blocked`)에도 id를 두어 즉시 숨긴다. 제작자의 모든 룩: `GET /v1/creators/<id>`(카드 메뉴 "See all by", `CreatorView`).
- **프로필 버튼**: 툴바 맨 오른쪽 사람 아이콘(`bokki.filter.points.open`) → `PointsView`: 닉네임·나라, Points·On the way, Earned·Spent 목록(`PointsHistory`가 나누고 문구를 만든다). 열 때 계정을 다시 읽는다(`refreshMarketAccount`). 내역은 서버 `/v1/me`의 `history`(최근 100줄, 종류·점수·시각·도착 시각, 연 룩 id·등록 이름; 누가 눌렀는지는 보내지 않는다). 옛 서버는 `history`가 없어 빈 목록으로 보인다. 디버그 `-BokkiDemoPoints`.
- **프로필 사진(2026-11-21)**: 프로필 시트(`PointsView`, 툴바 맨 오른쪽 사람 버튼)의 동그라미(`bokki.filter.profile.avatar`)를 누르면 PhotosPicker(사진이 있으면 Choose Photo·Remove Photo). 약관에 아직 동의하지 않았으면 먼저 "Your photo is public" 규칙 창. `AvatarPhoto.jpeg`가 가운데 정사각형을 512px(작으면 그대로) sRGB JPEG로 새로 만들고 `MarketPhoto.stripped`로 메타데이터를 뺀다(300KB 이하). `EditorModel.setAvatar`→`PUT /v1/me/avatar`. 마켓 카드·제작자 페이지에 `MarketAvatar`(클라이언트 메모리 캐시, 600KB 넘으면 기호로). "…" 메뉴의 Report Profile Photo(`reportAvatar`, 신고한 사람 화면에서 바로 숨김). 서버는 `AVATAR_KEY`로 AES-GCM 암호화해 R2에 둔다([community.md](community.md) "프로필 사진").
- **무료의 PRO 도구 버튼(2026-11-21)**: 색 편집·누끼·불빛·새 룩 저장 버튼은 PRO가 없으면 흐리게(0.35) 보이고, 누르면 구매 화면 대신 한 줄 안내(`EditorModel.proTool`, `ProTool.notice`, 예: "Light effects are part of PRO."). 다른 경로(단축어·저장)는 그대로 `requirePro`.
- **마켓 Get 가격(2026-11-21)**: BOKKI 팀 계정(`accounts.staff`, 마이그레이션 0003이 닉네임 `bokki`에 켬)이 올린 룩은 0, 그 밖의 룩은 처음 받을 때 `RULES.getPrice`(200)를 내고 그중 `RULES.makerShare`(100)가 만든 사람에게 간다(`purchase`·`sale`, ref `필터id:산사람`; 차감·`uses` 기록·만든 사람 몫을 `DB.batch` 하나로, 잔액이 모자라면 아무것도 안 쓰고 402). 자기 룩·이미 받은 룩은 다시 받아도 무료. 목록·제작자 페이지 카드에 `price`와 `owned`가 붙고, `GET /v1/filters/:id`는 값이 있는 룩의 레시피를 주지 않는다. 앱은 `EditorModel.getCost`로 낼 값을 정하고, 값이 있으면 버튼이 "Get · 200 points"이고 확인 창(`MarketGet`)을 거친다. 유료 룩 받기에는 좋아요처럼 10점 적립(`use`)이 없고, 팀 룩 받기만 예전처럼 10점.
- **포인트·구매 규칙(서버)**: 적립은 (만든 사람, 누른 사람) 쌍마다 좋아요·내려받기 10점씩(ref `만든사람:누른사람`), 약관 동의한 비정지 계정만, 하루 1000점은 조건부 INSERT 한 문장. 차감과 기록은 `DB.batch`로 함께. 포인트로 여는 룩은 `Shared/base-looks.json`의 `pro: true`뿐(앱의 `ProLooks.isPro`와 `BaseLooksFileTests`가 맞춘다). 신고는 모두 남기되 숨김 계산에는 24시간 이상 된 약관 동의 계정의 신고만 센다. 구매 하나는 계정 3개까지(조건부 UPDATE 한 문장), 필터마다 열린 등록 요청은 하나(마이그레이션 0004의 부분 유일 인덱스, 겹치면 409와 차감 되돌림), 올리기 본문은 `RULES.maxUpload`(넘으면 413), `meta`는 객체만, 등록 요청마다 애플에 거래가 아직 유효한지 다시 묻는다(환불이면 `paid`를 끈다). 등록 요청은 승인할 때 본 레시피·기준 룩·도시·만든 사람 닉네임을 요청 행에 복사해(`registrations`, 마이그레이션 0002) 필터나 계정이 지워져도 승인·출시된 요청은 남는다. 인기순은 누적 + 최근 7일 3배.
- **알고리즘 룩의 마켓 표시**: 서버가 `advanced`(색 단계·접기·로컬 톤)를 내려 주고, 고성능이 꺼진 기기의 카드는 "This iPhone shows it without some effects."를 보인다. 불빛 효과(Light 시트의 12가지)는 룩에 들어가지 않는다(2026-11-20): 커스텀 룩 저장·선택·마켓 공유에 넣지 않고, 예전에 `light` 키와 함께 올라간 룩을 받아도 빛 효과는 버린다(서버 `cleanLight`는 예전 앱과의 호환으로 남아 있다).
- **화면**: 룩 그룹 줄의 "Market" 칩 → `MarketView`(Popular·New 알약 두 개, 맨 위 한 장은 넓은 "Most liked/Just shared" 카드, 아래는 2열 카드 — 사진 위에 좋아요, 아래에 이름·만든 사람·꽉 찬 Get 버튼·… 메뉴; 서버 없이 보려면 디버그 인자 `-BokkiDemoMarket`; 오른쪽 위 계정 버튼 → `MarketAccountView`: 포인트, PRO 룩 열기, 내 룩·등록 요청, 닉네임·나라, 계정 삭제). 등록 요청은 계정 화면의 내 룩과 마켓 카드(내 룩)의 … 메뉴 "Register under your name" 두 곳에서 같은 `RegistrationSheet`로 보낸다. 버튼은 아직 등록 안 된 내 룩이면 늘 보이고, 안 되는 이유(`Registering.block`: 이미 요청함, 구매 필요, 포인트 부족)를 함께 보인다. 올리기는 마켓 정렬 줄 오른쪽의 "Share" → `MarketSharePicker`(공유할 수 있는 내 룩 = `canShare`: 여기서 만들어 도시 이름으로 저장한 룩; 열린 사진이 없거나 샘플이면 안내) → 고르면 `MarketShareSheet`(`market.sharing`). 색 편집기에는 Share가 없다. 마켓이 비어 있거나 불러오는 중이면 카드 자리를 점선 프레임으로 그린다(`MarketPlaceholder`). 차단은 기기 안(`bokki.filter.market.blocked`)에만 둔다. 카드 사진은 `MarketClient`가 메모리에 최근 것부터 24MB까지 들고 있어(`PhotoMemo`) 다시 스크롤하거나 크게 볼 때 다시 받지 않는다(앱을 끄면 사라진다). 카드 사진을 누르면 `MarketDetailView`: 올린 사람의 Before·After 사진 위에 세로 비교선(끌기)과 Strength 슬라이더(0–10, After를 Before 위에 그만큼 겹침 — 룩 자체는 Get 전에는 받지 않으므로 근사)와 Get. 내 카드의 … 메뉴 "Delete from the market"은 확인 뒤 `deleteMarketFilter`(이미 받은 사람의 복사본은 남는다).
- **마감 효과**(`UserFinish`, `FinishControls`): 커스텀 슬롯과 이름 붙인 커스텀 룩은 엔진의 `CameraLUTFinish`(비네팅·블룸·할레이션·종이·로컬 톤 0~1, 스타일 하나)와 얼굴 부드러운 빛(`faceGlow`, 엔진의 `CameraLUTFaceGuard.softGlow`, 얼굴이 잡힌 사진·영상에만, Seoul에서 시작하면 0.4)을 자기 것으로 가진다. 그리는 순서는 엔진과 같이 얼굴 빛 → 마감. 엔진은 번들 룩의 마감을 큐브 id로 표에서 찾으므로 커스텀 룩(id `user-custom-*`)에는 그리지 않는다. 그래서 앱이 엔진이 그린 뒤에 같은 `apply`로 그린다(`FilterEngine.graded`, `VideoFilter.grader`; 영상은 사진 전용 스타일 Old print를 뺀다). 값은 UserDefaults `bokki.filter.customFinishes.v1`, 렌더 중에는 잠금 있는 `UserFinishes` 표에서 읽는다. 스타일은 엔진의 `CameraLUTStylize` 값 전체를 가진다(`UserFinish.style`). 이름 붙은 스타일(`CameraLUTStylize.named`)을 고르면 그 값으로 시작하고, "Style details"(`StyleDetails`)가 묶음(Smooth·Fill·Lines·Paper·Keep·Develop)별 슬라이더로 고친다. 범위는 엔진의 `CameraLUTStylize.ranges`, 값은 `UserFinish.clean`(엔진 `sanitized` + 단계·점 수 반올림)으로 자른다. 예전에 저장한 이름("comic" 등)은 그 스타일의 값으로 읽는다. 사진 전용 여부는 값으로 판단한다(`isPhotoOnly`).
- **편집 시작점**: 룩을 고른 채 열면 그 룩의 레시피(`startingRecipe`)와 마감(`UserFinish.starting`)에서 시작하고, 첫 변경(마감만 바꿔도)이 그 룩의 커스텀을 만든다. 아무 룩도 고르지 않고(Original) 열면 커스텀 슬롯을 비우고 아무것도 없는 상태에서 시작한다. 슬롯 자체를 고른 채 열면 그대로.
- **마켓의 레시피**: 레시피 JSON 안의 `finish` 키에 마감을 담는다(`EditorModel.marketRecipe`/`marketLook`, 서버 `cleanFinish`; 범위·스타일 이름은 `Shared/recipe-ranges.json`의 `finish`·`styles`, 스타일 값 범위는 `stylize`; 스타일은 이름 또는 값 객체로 오고 서버 `cleanStyle`이 같은 범위로 자른다). 마감만 바꾼 룩도 올릴 수 있다. 미리보기는 사용자 사진만: 앱 샘플("Try a sample", `sampleItemIDs`)이 열려 있으면 공유를 막는다.
- **아직 없는 것**: 승인된 룩을 앱에 넣는 `Scripts/community_pull.py`와 "User filters" 그룹.

## 첫 화면과 부분별 룩 (2026-11-20)

- **첫 화면**: 별도 시작 화면은 없다. 앱은 항상 `EditorView`로 열리고, 사진이 없으면 미리보기 자리에 가운데 +(`AddPictureButton`: Photos·Files·Album or day·Projects·Sample)가 있고, 왼쪽 위에 최근 프로젝트 3개가 카드처럼 쌓인다(`RecentProjects`, 누르면 열기, 길게 눌러 삭제; 나머지는 + 메뉴의 Projects).
- **사진이 없을 때의 썸네일**: 번들 샘플 사진으로 룩 썸네일 줄을 그린다(`showPlaceholderThumbnails`, `placeholderPhoto`). 샘플은 "열린" 사진이 아니라서 저장·공유·미리보기는 없다. 사진을 열면 그 사진으로, 닫으면 다시 샘플로 돌아온다.
- **슬라이더를 끄는 동안의 미리보기**: 슬라이더(누끼의 Blend width·Selected/Background filter, 불빛, 필터 강도)를 잡고 있으면 `EditorModel.dragging`이 켜져 사진을 긴 변 1024로 작게 그리고(`FilterEngine.preview(side:)`, `Photo.reduced(to:)`: 미리보기·썸네일만 줄고 얼굴 상자는 정규화 좌표(0…1)라 그대로 둔다). 색 편집기의 슬라이더·곡선은 손 뗌을 알 수 없어 `recipeEdited()`가 편집이 이어지는 동안 같은 작은 그림을 쓰고 0.35초 멈추면 원래 크기로 다시 그린다(다른 일이 이미 `dragging`을 켠 중이면 건드리지 않는다), 손을 떼면 `renderKey`가 바뀌어 원래 크기로 다시 그린다. 그리는 일은 중간에 멈출 수 없어서, 취소된 호출은 엔진에 들어서자마자 그리지 않고 돌려보낸다(`preview` 첫 줄의 `Task.isCancelled`) — 빠르게 끌 때 쌓이는 낡은 그림을 안 그린다. 시뮬레이터 측정(1800px, 슬라이더 한 칸): 룩만 ~10ms, 누끼 ~15ms, 누끼+보케·플레어·프리즘 ~140ms(보케·플레어가 각 ~30ms: 엔진 쪽 비용이라 BOKKI CAM에서 줄일 수 있다 — todo).
- **누끼 Pick(MobileSAM)**: CPU로만 돌린다(`MobileSAM.computeUnits` = `.cpuOnly`). 아이폰 11 Pro(A13)에서 GPU·뉴럴 엔진은 모든 탭에 빈 마스크를 냈고 첫 사진 4–9초·약 790MB, CPU는 0.8초·약 150MB로 사람을 골랐다(2026-11-20, 디버그 `-BokkiBench sam`, `-BokkiSAMUnits`로 비교). 모델이 빈 마스크(절반 이상 켜진 픽셀이 0.05% 이하)나 거의 꽉 찬 마스크(99.5% 초과)를 내면 Apple 피사체 찾기로 넘어간다(`isEmptyMask`, `isUnusableShare`).
- **누끼의 두 룩**: Selected 부분의 룩이 사진의 메인 룩이다(`setCutoutLook(.inside)`가 `selected`를 바꾸고, 배경은 바뀌기 전의 룩을 그대로 가진다). 두 룩이 다르면(`hasTwoCutoutLooks`) 메인 화면의 이름 줄이 왼쪽 Selected·오른쪽 Background 두 칸이 되고(파일 정보는 아랫줄로), 누른 칸(`cutoutEditing`, 두 룩일 때만 의미가 있어 `editingPart`로 읽는다)이 노랗게 켜진다. Background가 켜져 있으면 아래 룩 목록의 선택(`choose`)이 배경 룩을 바꾸고(`setCutoutLook(.outside)`), 목록의 강조(`listedLookID`)와 강도 슬라이더(`outsideStrength` = 누끼 `outside` × 10)도 배경을 따른다; 저장·삭제 버튼은 Selected일 때만. 이름 줄을 옆으로 쓸어도 두 칸이 바뀐다. 누끼를 지우면 Selected로 돌아간다.
- **프로젝트와 누끼**: 프로젝트(`ProjectFile.cutout`)에 마스크 그림(`cutout.png`), 이음 너비, 두 부분의 강도, 두 부분의 룩 이름을 담는다(사진 한 장일 때만). 열면 `restoreCutout`이 되살린다. 프로젝트의 룩 = Selected의 룩.

## 동작 최적화 메모 (2026-11-20)

- 사진첩에서 고른 사진은 메인 액터 밖에서 파일로 씁니다(`fetchPicked`). Files 복사에서 못 읽은 파일은 개수와 첫 이유로 알립니다(`copyIntoAppReporting`, `skippedText`). Files·샘플 복사(`copiedIntoApp`)는 취소되면 파일 사이에서 멈추고 만든 복사본을 지웁니다.
- 영상: 차트 찾기는 열린 영상의 첫 장면(이미 디코드된 `photo.preview`)을 씁니다(`ChartReference.fit(frame:ofVideoAt:)`). 첫 장면 만들기는 정적 `CIContext` 하나(`posterContext`). 미리보기 합성은 룩·강도마다 새로 만들지만, 크기·길이는 파일과 수정 날짜로 한 번만 읽습니다(`VideoFilter.previewInfo`). 사진첩 영상 진행률은 1% 단위로만 메인에 알립니다(`ProgressStep`).


## RAW(DNG) 현상

`FilterEngine.load`는 RAW를 `loadRaw`로 연다. 자체 Metal 엔진(`BayerDeveloper`, 원본은 BOKKI CAM `CameraBayerDebayer`) → 못 읽으면 Apple `CIRAWFilter`(`RawDeveloper`) → 그것도 못 읽으면 ImageIO 순서다. 자체 엔진은 디모자이크 뒤 파일 속 미리보기의 로그 평균 밝기에 노출을 맞추고(-1~+2.5 EV) 하이라이트 롤오프를 건다. 미리보기는 1800px로 줄여 half-float 픽셀로 한 번 구워 두고, 원본 크기 현상은 내보낼 때만 한다(`exportBase`). 값은 `RawDevelopParams`(Codable), 화면은 "RAW" 슬라이더 하나(`RawControl`, Boost 0~0.35 = 롤오프 0~1)이고 프로젝트 파일의 `rawBoost`에 저장된다.
