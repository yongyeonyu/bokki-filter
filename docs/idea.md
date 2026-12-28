# 아이디어와 다음 버전

> 2026-12-23 · Chart 사진 LUT는 파일 가져오기까지 검증했다. 직접 전달은 후보로 남긴다. 도입을 논의할 때는 같은 TITLE의 여러 룩 구분, 입력 프로필, 수신과 적용 상태를 함께 검토한다. AI01은 보류 중이다.

> 이전 기록: 2026-12-20(도시 5종 장면 분석과 AI Agents 검토).
>
> 차별점(2026-11-16 대표 결정): 이 앱은 "LUT 적용"이 아니라 (1) 사진을 읽는 알고리즘 룩(수식 룩, 얼굴 피부톤 보호, 색 기준 보정)과 (2) BOKKI 인코더 엔진으로 영상도 빠르고 쉽게, 화질 그대로 처리한다. 기능과 문구는 이 두 가지를 앞세운다.
>
> 1.0에 들어간 것은 여기서 지웠다(색감 맞추기, 앨범·날짜 일괄, 영상 일괄, Apple Log 자동 인식, 저장 결과 표시, 단축어, 전후 비교). 1.0.2(33)에 들어간 Meitu 비교 후보는 아래 표에 "구현"으로 남겼다(설계 근거). 실제 할 일은 [todo.md](todo.md). 각 기능은 시작할 때 대표 확인.

## FX1228 · 공용 함수 룩 12종의 촬영·색 설계안 (2026-12-28)

같은 흰 셔츠와 얼굴을 창가, 그늘, 가로등 아래서 찍은 세 컷을 한 지면에 놓고 본다. 피부가 먼저 보이고 배경의 색으로 시간대가 읽히는 게 목표다. 아래는 CAM에 전달한 의도와 검수 기준이다. 출시 목록과는 구분한다.

| 룩 | 먼저 볼 사진 | 의도 | 과한 경우 |
|---|---|---|---|
| Kanazawa | 창가 인물 | 밝은 천은 아이보리, 그늘은 청회색으로 미세하게 분리 | 턱과 목의 색이 갈라짐 |
| Bergen | 비 온 뒤 유리창 | 초록을 옥색 쪽으로 모으고 반사광의 중성 회색 유지 | 흰 벽까지 민트색 |
| Lecce | 오후의 석회암 건물 | 밝은 돌에 옅은 꿀빛, 진한 주황은 부드럽게 눌러 질감 유지 | 노란 하늘, 주황 피부 |
| Oaxaca | 흙벽과 녹색 문 | 붉은 점토색의 밀도와 녹색의 명도 분리 | 붉은 벽과 얼굴이 같은 색 |
| Busan | 해 질 무렵 항구 | 남청색 물결과 따뜻한 점광원 사이에 회색 중간톤 유지 | 검은 바다, 번진 간판 |
| Detroit | 금속·네온 | 철회색 배경 위에 붉은 불빛만 선명하게 | 후미등 안의 윤곽 소실 |
| Tangier | 해질녘 골목 | 자줏빛 그늘과 살구빛 밝은 면, 짙은 파란 문 | 중간톤까지 분홍색 |
| Turku | 안개·설경 | 밝은 눈은 희게 두고 푸른 그림자만 남김 | 눈밭과 하늘이 한 덩어리 |
| Cairns | 얕은 바다 | 청록과 청색을 밝기로 분리하고 모래색 유지 | 수평선 주변 색 띠 |
| Arles | 흑백 거리 인물 | 색을 빼기 전에 적황과 청색의 밝기 차이 확대 | 피부 질감·구름 소실 |
| Jaipur | 파스텔 벽·인물 | 자주를 로즈로, 녹색을 연하게 옮기고 입술색 유지 | 홍조와 벽 색이 같아짐 |
| Valparaiso | 채색된 집과 간판 | 주홍과 파랑으로 색을 모으되 계조는 연속적으로 유지 | 계단 모양 색 경계 |

### 공개 설명서에서 참고한 원리

- [darktable Color Balance RGB](https://docs.darktable.org/usermanual/5.6/en/module-reference/processing-modules/color-balance-rgb/)의 명도별 마스크를 참고했다. Busan은 그림자와 밝은 부분의 색온도를 따로 조절한다.
- [RawTherapee Vibrance](https://rawpedia.rawtherapee.com/Vibrance)는 옅은 색과 진한 색을 구분한다. Lecce는 옅은 황색을 살릴 때 이미 짙은 주황의 채도가 치솟지 않게 한다.
- [Lightroom Point Color](https://helpx.adobe.com/ca/lightroom-classic/desktop/process-and-develop-photos/color-mixer.html)의 범위 제어를 참고했다. 얼굴·벽돌·간판의 붉은색을 색상만으로 구분하기 어려우므로 밝기와 채도 범위도 함께 좁힌다.
- [Dehancer Film Compression](https://www.dehancer.com/learn/articles/dehancer-film-compression)의 하이라이트 압축을 참고했다. 창가의 흰옷과 젖은 도로 반사광의 밝기 차이가 남는지 확인한다.

정적인 색 함수도 3D LUT로 근사할 수 있다. 같은 색이라도 주변 밝기와 피부 영역에 따라 다르게 처리하는 단계가 다음 차별점이다. 우선 같은 장면의 노출 차이를 줄이되 석양의 노란색은 보존하고, 영상에서는 프레임마다 중립색이 튀지 않도록 시간축 검증을 거친다. 이 장면 적응 확장은 12종의 기본 색 설계와 별개다.

## Filter 적용 순서 (2026-12-18)

번호는 아래 매핑의 원안 번호다. 각 단계에서 사진과 영상에 같은 계산을 먼저 적용한 뒤 시간축 처리를 검증한다. 영상 전용 기술은 사진에 강제로 적용하지 않는다. 공용 룩은 CAM이 관리한다.

1. 장면 분석과 밝기 보호부터 적용한다. Seoul → Otaru → Jeonju → Rome → Tokyo에서 같은 원본의 사진·영상 출력과 강도 0을 먼저 비교한다. (78 · 20 · 16 · 18 · 70 · 68 · 11 · 53 · 54 · 67 · 7 · 6 · 56 · 5 · 80)
2. 명암·재질·경계를 구분한다. 얼굴과 배경이 교차할 때 마스크가 새는지 확인한다. (21 · 69 · 71 · 72 · 66 · 13 · 22 · 46 · 49 · 47 · 48 · 52 · 12 · 23 · 14 · 24 · 25 · 50)
3. 필름과 광학 효과를 조합한다. 기존 할레이션·블룸과 중복되는 효과는 대체 비교한다. (2 · 8 · 28 · 31 · 32 · 42 · 36 · 37 · 38 · 39 · 41 · 43 · 44 · 45 · 9 · 10 · 30 · 75 · 40)
4. 시간축·촬영 정보·복수 컷을 활용한다. 컷 전환과 탐색 시 추적 상태를 지우고 HDR·오디오 동기를 대조한다. (57 · 61 · 60 · 58 · 17 · 59 · 62 · 63 · 64 · 65 · 74 · 79 · 76 · 77)
5. 깊이·반사·복원 추정과 개인화는 실패 시 원본 유지와 동의 절차를 먼저 검증한다. (1 · 3 · 4 · 15 · 26 · 27 · 29 · 33 · 34 · 35 · 51 · 55 · 73 · 19)

## 64개 도시 룩과 알고리즘 아이디어 80개 (2026-12-16)

TestFlight 1.0.4(38)의 내장 도시 룩을 카탈로그 순서로 정리했다. Original·사용자 룩·가져온 LUT는 제외했다. 사진과 영상 열은 **신규 개발 또는 기존 효과 개선 제안**이다. 번호는 아이디어 원안의 순번이며 우선순위가 아니다. 각 칸 첫 번호부터 시험하고, 한 번에 여럿을 켜지 않는다.

- **현재 범위**는 기본 사진 59종·영상 57종이다. 고성능 기기에서는 사진과 영상에 5종을 더 쓸 수 있다. 영상은 Filter의 후처리를 뜻한다. Sokcho와 Naples의 영상 열은 연구 과제다.
- **처음 비교할 다섯 룩**은 Seoul(장면별 대응), Otaru(설면 밝기), Jeonju(재질), Rome(감광층과 입자), Tokyo(주변 광원 반사)다. 같은 원본과 강도에서 현재 결과와 제안 결과를 비교한다.
- **공통 기술** 19·20·76~80은 먼저 시험할 도시를 표시했다. 19는 사용자가 동의한 기기 내 학습, 76은 촬영 정보가 있는 원본, 77은 사용자가 고른 기준 사진, 79는 서로 다른 카메라의 기준 컷이 필요하다. 80은 분석과 효과를 묶는 공통 구조다.
- **영상 검증**은 컷 경계에서 이전 프레임의 분석을 초기화하고 29.97fps·HDR·회전·오디오 동기와 미리보기·저장본 일치를 확인한다. 18·63은 복수 컷, 58·60·64는 인접 프레임이 필요하다. 26·29·51·68·73의 추정 결과는 원본 복원을 보장하지 않는다.
- **근거**는 Filter의 `Shared/base-looks.json`, `FilterEngine.swift`, `VideoFilter.swift`와 CAM의 `CameraLUTPresets.swift`, `CameraLUTSceneTags.swift`, `CameraLUTFinish.swift`다. 현재 열에는 장면 태그와 기본 마감표에 명시된 효과만 적었다.

| 도시 · 현재 범위 | 현재 추천 장면 · 기본 마감 | 사진 제안 | 영상 제안 |
|---|---|---|---|
| 1 **Seoul**<br>Clean · 기본 영상 | City · Street · Everyday | **78 BOKKI Scene Fingerprint** · **20 Adaptive Look** · **19 Personal Color DNA**<br>평소 선택한 강도를 낮·실내·역광별로 기기에서 학습해 일상 스냅의 기본값을 제안 | **16 Temporal Color** · **57 Exposure Breathing**<br>거리에서 실내로 들어갈 때 노출은 서서히 바꾸고 피부색은 유지 |
| 2 **Jeju**<br>Clean · 기본 영상 | Nature · Garden · Daylight | **15 Intelligent Season** · **22 Memory Color** · **71 Edge Aware Color**<br>동백꽃의 붉은색은 지키고 잎과 잔디만 계절에 맞춰 조절 | **16 Temporal Color** · **60 Motion Separation**<br>바람에 흔들리는 잎을 따라가며 꽃과 잎 사이의 색 번짐 억제 |
| 3 **Sokcho**<br>Clean · 사진 전용 | Backlight · Portrait · Window light | **04 Window Light** · **11 Skin Guardian** · **69 Local Dynamic Range**<br>역광 인물과 창밖을 따로 계산해 얼굴의 그늘을 열고 창틀의 밝기는 보존 | **향후 연구 · 현재 영상 불가**<br>**60 Motion Separation** · **16 Temporal Color**<br>인물 경계를 프레임마다 추적해 머리카락 주변의 밝은 테두리 방지 |
| 4 **Sapporo**<br>Clean · 기본 영상 | Cafe · Portrait · Soft daylight | **04 Window Light** · **50 Skin Translucency** · **66 Frequency Sculpting**<br>카페 창가에서 볼의 부드러운 빛과 입술·속눈썹의 세부를 분리 | **65 Focus Breathing Control** · **16 Temporal Color**<br>커피잔에서 얼굴로 초점이 옮겨갈 때 화각 변화와 피부색 튐 억제 |
| 5 **Otaru**<br>Clean · 기본 영상 | Snow · Winter · Bright daylight | **53 Snow Balance** · **68 Highlight Reconstruction** · **76 BOKKI Digital Negative**<br>CAM 원본의 남은 채널로 설면 굴곡을 살리고 흰옷은 중립으로 유지 | **57 Exposure Breathing** · **72 Adaptive Debanding**<br>그늘에서 설원으로 나올 때 눈의 결을 남기고 하늘 띠 억제 |
| 6 **Santorini**<br>Clean · 기본 영상 | Coast · Architecture · Sunny day<br>블룸 | **55 Architecture Light** · **29 Polarizer** · **52 Sky Physics**<br>흰 벽의 방향별 명암을 살리고 푸른 돔과 하늘의 경계 유지 | **62 Rolling Shutter Repair** · **16 Temporal Color**<br>골목을 빠르게 훑을 때 건물 수직선의 휘어짐과 흰 벽 색 변화 완화 |
| 7 **Copenhagen**<br>Clean · 기본 영상 | Spring · Blossoms · Portrait | **28 Chromatic Diffusion** · **11 Skin Guardian** · **13 Color Orchestra**<br>꽃잎 가장자리의 분홍빛만 퍼뜨리고 얼굴에 묻는 붉은 기운 제한 | **60 Motion Separation** · **16 Temporal Color**<br>흩날리는 꽃잎이 얼굴을 지나도 피부 보정이 따라 흔들리지 않게 처리 |
| 8 **Bangkok**<br>Clean · 기본 영상 | Night · City lights · Night street | **02 Light Memory** · **08 Optical Bloom** · **32 Diffraction Star**<br>간판 면광원은 부드럽게 퍼뜨리고 작은 전구에만 별 모양 빛 추가 | **61 Flicker Intelligence** · **59 Light Trail**<br>간판 깜빡임을 억제한 뒤 이동하는 차량 불빛에만 짧은 궤적 부여 |
| 9 **Jeonju**<br>Clean · 기본 영상 | Food · Cafe · Everyday<br>블룸 | **54 Food Texture** · **46 Material Color** · **68 Highlight Reconstruction**<br>국물의 윤기·밥알의 결·흰 접시를 구분해 윤기만 살리고 접시는 중립으로 유지 | **65 Focus Breathing Control** · **61 Flicker Intelligence**<br>식탁 위로 초점을 옮겨도 접시 크기와 실내 조명 밝기가 안정되도록 보정 |
| 10 **Gangneung**<br>Clean · 기본 영상 | Daylight · Portrait · Outdoor<br>블룸 | **01 Virtual Sun** · **11 Skin Guardian** · **68 Highlight Reconstruction**<br>야외 인물의 얼굴 방향에 맞춰 햇빛을 더하고 이마의 밝은 부분 보호 | **57 Exposure Breathing** · **16 Temporal Color**<br>그늘을 지나는 인물의 얼굴 밝기와 하늘의 연한 파랑을 따로 안정화 |
| 11 **Rome**<br>Warm · 기본 영상 | Golden hour · Travel · Street<br>비네팅 · 할레이션 | **07 Chemical Film** · **06 Living Grain** · **20 Adaptive Look** · **80 BOKKI Computational Filter Engine**<br>저녁 거리의 금빛을 감광층별로 계산하고 노출에 맞춰 입자와 기존 할레이션 조합 | **56 Temporal Grain** · **16 Temporal Color**<br>필름 입자는 자연스럽게 움직이고 황금빛은 프레임 사이에서 일정하게 유지 |
| 12 **Paris**<br>Warm · 기본 영상 | Sunset · Architecture · Travel<br>비네팅 · 할레이션 | **03 Golden Hour** · **55 Architecture Light** · **51 Glass Separation**<br>석양을 받는 석조 벽과 유리창 반사를 분리해 창 안쪽까지 노랗게 변하는 현상 완화 | **18 Scene Continuity** · **63 Cinematic Transition**<br>외관에서 실내로 전환할 때 금빛의 강도를 두 컷에 걸쳐 연결 |
| 13 **Havana**<br>Warm · 기본 영상 | Old town · Afternoon · Travel<br>비네팅 · 블룸 | **09 Film Aging** · **39 Dye Cloud** · **31 Vintage Coating**<br>오래된 벽의 색소는 불균일하게 퇴색시키고 역광 쪽만 부드럽게 처리 | **56 Temporal Grain** · **60 Motion Separation**<br>벽의 바랜 얼룩은 벽면에 고정하고 입자만 시간에 따라 변화 |
| 14 **Marrakech**<br>Warm · 기본 영상 | Desert · Sunlight · Travel | **34 Heat Haze** · **12 Atmospheric Depth** · **26 Spectral Shift**<br>햇빛 아래 먼 모래언덕에만 아지랑이를 주고 전경과 거리별 색 분리 | **60 Motion Separation** · **17 Motion Film**<br>카메라 이동을 분리해 먼 지평선에만 일렁임과 잔상 적용 |
| 15 **Geoje**<br>Warm · 기본 영상 | Daylight · Travel · Outdoor<br>블룸 | **03 Golden Hour** · **22 Memory Color** · **11 Skin Guardian**<br>초록빛 풍경은 따뜻하게 옮기고 가족사진의 서로 다른 피부색 유지 | **18 Scene Continuity** · **79 BOKKI Camera Matching**<br>휴대폰과 액션캠의 가족 여행 컷에서 피부색과 녹색의 온기 통일 |
| 16 **Suncheon**<br>Warm · 기본 영상 | Sunset · Portrait · Vlog<br>블룸 · 할레이션 | **03 Golden Hour** · **01 Virtual Sun** · **35 Volumetric Light**<br>낮은 해의 방향을 따라 갈대 사이에 빛줄기를 만들고 얼굴 그늘만 완화 | **57 Exposure Breathing** · **16 Temporal Color**<br>해가 프레임 안팎으로 움직여도 얼굴 노출과 노을 색의 급변 억제 |
| 17 **Los Angeles**<br>Cinematic · 기본 영상 | Street · Urban · Action<br>비네팅 · 블룸 | **30 Anamorphic Glass** · **14 Subject Gravity** · **25 Peripheral Vision**<br>주인공 주변은 선명하게 두고 주변부에 타원형 흐림과 수평 플레어 적용 | **58 Shutter Reconstruction** · **60 Motion Separation** · **62 Rolling Shutter Repair**<br>액션 장면에서 화면 휨을 먼저 줄이고 배경 움직임에 맞춰 셔터 잔상 합성 |
| 18 **Miami**<br>Cinematic · 기본 영상 | Night · Neon signs · City street<br>비네팅 · 블룸 · 할레이션 | **05 Neon Reflection** · **27 Light Transport** · **08 Optical Bloom**<br>네온 색을 차체와 노면에 반사시키고 주변 간접광이 피부에 미치는 양 제한 | **61 Flicker Intelligence** · **59 Light Trail** · **16 Temporal Color**<br>고정 간판의 깜빡임과 이동 차량의 궤적을 분리해 네온 색 유지 |
| 19 **Prague**<br>Cinematic · 기본 영상 | Dusk · Old town · Evening<br>비네팅 · 블룸 | **12 Atmospheric Depth** · **35 Volumetric Light** · **23 Purkinje Night**<br>해질녘 지붕의 거리에 따라 푸른 안개를 더하고 가로등 주변의 빛길 강조 | **57 Exposure Breathing** · **72 Adaptive Debanding**<br>노을에서 밤으로 넘어갈 때 하늘 계조를 유지하며 노출을 천천히 전환 |
| 20 **Tokyo**<br>Cinematic · 기본 영상 | Night · City street · Rainy night<br>블룸 | **05 Neon Reflection** · **33 Wet Lens** · **67 Intelligent Black**<br>젖은 도로에 간판 반사를 더하고 빗방울 굴절과 검은 아스팔트 결을 분리 | **60 Motion Separation** · **59 Light Trail** · **61 Flicker Intelligence**<br>차량 불빛에만 궤적을 남기고 보행자 윤곽과 간판 글자는 선명하게 유지 |
| 21 **Hanoi**<br>Cinematic · 기본 영상 | Alley · Night market · Street<br>비네팅 · 블룸 · 할레이션 | **38 Push & Pull** · **75 Noise Aesthetic** · **70 Color Decontamination**<br>야시장 혼합광을 정리한 뒤 어두운 부분의 센서 잡음을 증감 필름 질감으로 변환 | **56 Temporal Grain** · **61 Flicker Intelligence**<br>형광등의 주기적 깜빡임을 먼저 제거한 뒤 필름 입자 부여 |
| 22 **Kyoto**<br>Cinematic · 기본 영상 | Autumn · Shrine · Walk<br>할레이션 | **15 Intelligent Season** · **07 Chemical Film** · **42 Bleed Edge**<br>단풍의 붉은색과 목조 건물의 갈색을 분리하고 햇빛 경계에만 색 번짐 적용 | **16 Temporal Color** · **56 Temporal Grain**<br>산책 중 나뭇잎이 화면을 덮어도 필름 색과 입자 밀도를 안정화 |
| 23 **Zurich**<br>Cinematic · 기본 영상 | Evening · Cityscape · Lakeside | **47 Metal Shine** · **48 Water Intelligence** · **32 Diffraction Star**<br>호수 반짝임과 건물의 금속 반사를 구별해 작은 광점만 별 모양으로 표현 | **60 Motion Separation** · **16 Temporal Color**<br>호수의 실제 반짝임은 남기고 건물의 금색이 따라 맥동하는 현상 억제 |
| 24 **Barcelona**<br>Cinematic · 기본 영상 | Daylight · Plaza · Travel<br>비네팅 | **07 Chemical Film** · **43 Chemical Temperature** · **77 BOKKI Look DNA**<br>기준 여행 사진에서 광장의 원색 관계를 추출해 현상 온도와 감광층 반응에 반영 | **18 Scene Continuity** · **79 BOKKI Camera Matching**<br>여러 카메라의 광장 컷에서 원색과 중립색을 같은 기준으로 정렬 |
| 25 **Budapest**<br>Cinematic · 기본 영상 | Architecture · Overcast · Street | **36 Silver Retention** · **47 Metal Shine** · **66 Frequency Sculpting**<br>은입자 느낌의 저채도 화면에서 철교의 금속광과 콘크리트 결 분리 | **64 Temporal Super Detail** · **62 Rolling Shutter Repair**<br>카메라 이동으로 휘는 철골을 정렬하고 인접 프레임으로 난간 세부 보강 |
| 26 **Bali**<br>Cinematic · 기본 영상 | Foliage · Park · Landscape | **26 Spectral Shift** · **15 Intelligent Season** · **71 Edge Aware Color**<br>잎과 수풀에만 적외선풍 색을 합성하고 하늘과 인물 경계 보호 | **60 Motion Separation** · **16 Temporal Color**<br>움직이는 잎의 색 변환 영역을 추적해 인물이 지날 때 색 누출 억제 |
| 27 **Sydney**<br>Cinematic · 기본 영상 | Poster · Architecture · Daylight<br>종이 질감 | **41 Darkroom Print** · **42 Bleed Edge** · **24 Visual Weight**<br>건축 포스터의 잉크 면적을 균형 있게 나누고 종이 경계에 번짐 추가 | **16 Temporal Color** · **60 Motion Separation**<br>건물 윤곽을 따라 인쇄 색면을 고정해 이동 중 잉크 경계 떨림 억제 |
| 28 **Mokpo**<br>Cinematic · 기본 영상 | Night · Night walk · Streetlights<br>비네팅 · 블룸 | **23 Purkinje Night** · **67 Intelligent Black** · **70 Color Decontamination**<br>가로등의 주황빛은 남기고 얼굴의 색 오염과 밤하늘 잡음만 완화 | **61 Flicker Intelligence** · **57 Exposure Breathing**<br>가로등 아래를 걸을 때 조명 깜빡임을 줄이고 얼굴 노출을 완만하게 조절 |
| 29 **Gyeongju**<br>Cinematic · 기본 영상 | Memory · Quiet street · Afternoon<br>비네팅 · 블룸 · 할레이션 | **45 Film Stock Mixer** · **06 Living Grain** · **76 BOKKI Digital Negative**<br>CAM 원본의 노출을 읽어 그늘과 햇빛에 다른 필름 반응을 섞고 입자 조절 | **56 Temporal Grain** · **18 Scene Continuity**<br>한옥 처마 아래와 햇살이 비치는 마당 컷의 입자와 명암 연결 |
| 30 **Yeosu**<br>Cinematic · 기본 영상 | Summer · Seaside · Day trip<br>블룸 · 할레이션 | **13 Color Orchestra** · **11 Skin Guardian** · **30 Anamorphic Glass**<br>청록 바다와 따뜻한 얼굴의 색 대비를 맞추고 햇빛에 수평 플레어 추가 | **17 Motion Film** · **58 Shutter Reconstruction**<br>달리는 인물의 움직임에 맞춰 바닷가 배경의 잔상 길이 조절 |
| 31 **Gunsan**<br>Cinematic · 기본 영상 | Alley · Old town · Walk<br>비네팅 · 할레이션 | **09 Film Aging** · **31 Vintage Coating** · **44 Optical Printing**<br>빛바랜 간판과 골목 그늘에 오래된 렌즈의 저대비와 복제 필름 질감 적용 | **56 Temporal Grain** · **63 Cinematic Transition**<br>옛 거리 컷이 전환될 때 퇴색의 강도를 잇고 입자 패턴은 갱신 |
| 32 **Maldives**<br>Cool · 기본 영상 | Beach · Ocean · Sunny day | **48 Water Intelligence** · **29 Polarizer** · **22 Memory Color**<br>바다 표면의 눈부심을 부분적으로 줄이고 얕은 물과 깊은 물의 색 분리 | **16 Temporal Color** · **79 BOKKI Camera Matching**<br>드론과 휴대폰의 바다색을 맞추되 파도 거품은 흰색으로 유지 |
| 33 **Nice**<br>Cool · 기본 영상 | Coast · Cloudy day · Seaside | **52 Sky Physics** · **29 Polarizer** · **68 Highlight Reconstruction**<br>흐린 해안에서 구름 가장자리의 밝은 결을 살리고 먼 하늘과 바다 분리 | **72 Adaptive Debanding** · **57 Exposure Breathing**<br>구름 사이로 해가 나올 때 하늘의 밝기 띠와 갑작스러운 노출 변화 완화 |
| 34 **Oslo**<br>Cool · 기본 영상 | Landscape · Waterfront · Overcast | **12 Atmospheric Depth** · **48 Water Intelligence** · **69 Local Dynamic Range**<br>피오르의 먼 산과 수면 반사를 거리별로 구분해 흐린 날의 깊이감 강화 | **64 Temporal Super Detail** · **60 Motion Separation**<br>움직이는 물을 제외하고 먼 산 능선과 해안 건물의 세부만 프레임 합성 |
| 35 **Helsinki**<br>Cool · 기본 영상 | Winter · Twilight · Cityscape | **23 Purkinje Night** · **53 Snow Balance** · **52 Sky Physics**<br>겨울 황혼의 푸른 하늘과 설면의 반사색을 달리해 흰 건물과 눈 분리 | **72 Adaptive Debanding** · **16 Temporal Color**<br>해 질 무렵 하늘 그라데이션과 설면의 청색을 안정적으로 유지 |
| 36 **Stockholm**<br>Cool · 기본 영상 | Night · Waterfront · Evening<br>비네팅 · 블룸 | **40 Film Reciprocity** · **32 Diffraction Star** · **48 Water Intelligence**<br>야간 수변의 점광원과 수면 반사를 나눠 장노출 특유의 색 편차 모사 | **59 Light Trail** · **60 Motion Separation**<br>선박 불빛은 길게 이어 주고 물결 반사와 고정된 건물은 분리 |
| 37 **Tromso**<br>Cool · 기본 영상 | Night · Winter · Aurora | **67 Intelligent Black** · **40 Film Reciprocity** · **75 Noise Aesthetic**<br>오로라의 옅은 색과 검은 하늘의 잡음을 분리해 장노출 질감 구성 | **64 Temporal Super Detail** · **60 Motion Separation** · **72 Adaptive Debanding**<br>오로라 흐름은 유지하고 고정된 설산만 합성해 어두운 하늘의 띠 억제 |
| 38 **Chuncheon**<br>Cool · 기본 영상 | City · Overcast · Quiet street<br>블룸 | **21 Human Vision** · **69 Local Dynamic Range** · **13 Color Orchestra**<br>흐린 거리의 낮은 대비를 유지하며 회색 건물 사이의 미세한 밝기 차이 강조 | **16 Temporal Color** · **57 Exposure Breathing**<br>버스와 보행자가 지나도 차분한 거리의 중간톤이 덩달아 바뀌지 않게 처리 |
| 39 **Pohang**<br>Cool · 기본 영상 | Dawn · Morning fog · Coast<br>비네팅 · 블룸 | **12 Atmospheric Depth** · **35 Volumetric Light** · **52 Sky Physics**<br>새벽 안개의 거리별 농도를 구하고 방파제 사이에 부드러운 빛길 형성 | **72 Adaptive Debanding** · **16 Temporal Color**<br>옅은 안개 속 하늘과 수평선의 푸른 계조가 이동 중 끊기지 않게 처리 |
| 40 **Berlin**<br>Mono · 기본 영상 | Street · Urban · Portrait | **49 Fabric Detail** · **66 Frequency Sculpting** · **11 Skin Guardian**<br>회색 거리 인물의 피부와 옷감을 나눠 피부 결은 부드럽게, 직물은 또렷하게 표현 | **60 Motion Separation** · **74 Compression Repair**<br>보행자의 옷 무늬를 추적해 압축 잡음이 줄무늬처럼 번쩍이는 현상 완화 |
| 41 **Dublin**<br>Mono · 기본 영상 | Park · Forest · Rainy day | **15 Intelligent Season** · **33 Wet Lens** · **71 Edge Aware Color**<br>비 오는 숲의 녹색만 계절에 맞춰 바꾸고 물방울 경계의 잎 색 보호 | **60 Motion Separation** · **16 Temporal Color**<br>나뭇가지와 렌즈 위 물방울을 따로 추적해 초록색 경계 안정화 |
| 42 **Vienna**<br>Mono · 기본 영상 | Architecture · Museum · Indoor | **13 Color Orchestra** · **24 Visual Weight** · **55 Architecture Light**<br>미술관 벽과 조각의 면 방향·면적을 분석해 두 색의 명암 비율 결정 | **16 Temporal Color** · **63 Cinematic Transition**<br>실내 전시실 전환 시 두 대표색이 갑자기 뒤집히지 않도록 연결 |
| 43 **Istanbul**<br>Mono · 기본 영상 | Old town · Market · Heritage<br>비네팅 | **41 Darkroom Print** · **09 Film Aging** · **49 Fabric Detail**<br>세피아 인화지의 흰색과 검은색 범위 안에서 시장 직물의 문양 보존 | **56 Temporal Grain** · **65 Focus Breathing Control**<br>직물에서 상인에게 초점을 옮길 때 화면 크기를 안정화하고 입자 유지 |
| 44 **Reykjavik**<br>Mono · 기본 영상 | Landscape · Street · Portrait<br>비네팅 | **36 Silver Retention** · **21 Human Vision** · **67 Intelligent Black**<br>흑백 풍경에서 검은 암석의 질감과 흰 구름의 명암을 동시에 살림 | **64 Temporal Super Detail** · **57 Exposure Breathing**<br>하늘과 바위 사이 노출 전환을 완화하고 정지한 암석의 디테일 보강 |
| 45 **Athens**<br>Mono · 고성능 기기 | Minimal · Bright daylight · Architecture | **55 Architecture Light** · **68 Highlight Reconstruction** · **71 Edge Aware Color**<br>흰 건물의 면마다 밝기 단계를 나눠 흰 벽과 흰 하늘 사이 윤곽 보존 | **16 Temporal Color** · **62 Rolling Shutter Repair**<br>패닝 중 건물 수직선과 흰색 단계 경계의 떨림 완화 |
| 46 **Edinburgh**<br>Mono · 고성능 기기 | Shadow · Architecture · Overcast | **67 Intelligent Black** · **66 Frequency Sculpting** · **69 Local Dynamic Range**<br>어두운 단계 안에서 석재의 결을 살리고 잡음은 검은 면으로 정리 | **16 Temporal Color** · **74 Compression Repair**<br>그늘의 압축 블록이 밝기 단계를 넘나들며 번쩍이지 않도록 억제 |
| 47 **London**<br>Mono · 고성능 기기 | Cloudy day · Street · Rainy day | **21 Human Vision** · **51 Glass Separation** · **69 Local Dynamic Range**<br>비 오는 거리에서 유리창 반사와 회색 건물의 명암 단계를 분리 | **60 Motion Separation** · **16 Temporal Color**<br>이동 중 유리 반사에 따라 배경 건물의 회색 단계가 바뀌지 않게 처리 |
| 48 **Singapore**<br>Art · 기본 영상 | Night · Neon signs · Skyline<br>비네팅 · 블룸 | **08 Optical Bloom** · **05 Neon Reflection** · **32 Diffraction Star**<br>야경의 작은 광점과 넓은 네온을 구별해 빛 갈라짐과 번짐 반경 조절 | **61 Flicker Intelligence** · **59 Light Trail**<br>고층 건물 LED의 깜빡임을 줄이고 움직이는 불빛만 궤적으로 연결 |
| 49 **Amsterdam**<br>Art · 기본 영상 | Canal · Festival · Street | **37 Cross Process** · **43 Chemical Temperature** · **13 Color Orchestra**<br>축제 조명의 교차 현상 색과 운하 반사색이 충돌하지 않도록 배색 조절 | **63 Cinematic Transition** · **16 Temporal Color**<br>축제 조명이 바뀌어도 운하의 기준색을 유지하고 컷 사이의 색을 연결 |
| 50 **Dubai**<br>Art · 기본 영상 | Night · Skyline · Modern building<br>비네팅 · 블룸 | **47 Metal Shine** · **51 Glass Separation** · **27 Light Transport**<br>금속 외벽과 유리의 반사를 구별해 주변 고층 빌딩의 간접광 표현 | **62 Rolling Shutter Repair** · **61 Flicker Intelligence**<br>야간 스카이라인 패닝에서 빌딩 휨과 LED 줄무늬 완화 |
| 51 **Las Vegas**<br>Art · 기본 영상 | Night · Stage · Signage | **37 Cross Process** · **14 Subject Gravity** · **71 Edge Aware Color**<br>간판에 강한 반전색을 적용하면서 공연자의 얼굴과 실루엣은 분리 | **61 Flicker Intelligence** · **16 Temporal Color**<br>무대의 의도된 조명 변화는 보존하고 주기적 깜빡임에 따른 반전색 튐 억제 |
| 52 **Seville**<br>Art · 고성능 기기 | Pattern · Plaza · Architecture | **24 Visual Weight** · **55 Architecture Light** · **71 Edge Aware Color**<br>건물 면을 따라 타일 색을 나누고 반복 무늬가 창문 경계를 넘지 않게 처리 | **60 Motion Separation** · **62 Rolling Shutter Repair**<br>카메라가 움직여도 타일 무늬가 건물 면에 붙어 보이도록 정렬 |
| 53 **Marseille**<br>Art · 고성능 기기 | Harbor · Seaside · Sunny day | **48 Water Intelligence** · **13 Color Orchestra** · **71 Edge Aware Color**<br>항구의 물결과 선박을 분리해 색이 접히는 경계를 선체 윤곽에 맞춤 | **16 Temporal Color** · **60 Motion Separation**<br>파도 움직임이 선체의 색 변환 단계까지 흔들지 않도록 분리 추적 |
| 54 **Brussels**<br>Styles · 기본 영상 | Street · Portrait · Everyday<br>스타일 효과 | **66 Frequency Sculpting** · **71 Edge Aware Color** · **14 Subject Gravity**<br>얼굴 내부의 미세 잡선은 줄이고 만화의 외곽선과 표정을 강조 | **60 Motion Separation** · **16 Temporal Color**<br>말할 때 입술과 눈의 윤곽을 추적해 만화 선이 튀는 현상 완화 |
| 55 **Rio**<br>Styles · 기본 영상 | Outdoor · Daylight · Travel<br>스타일 효과 | **13 Color Orchestra** · **22 Memory Color** · **71 Edge Aware Color**<br>야외 장면의 하늘·피부·식물을 대표색으로 정리해 애니메이션 색면 구성 | **60 Motion Separation** · **16 Temporal Color**<br>피사체가 이동해도 각 색면의 경계와 대표색 유지 |
| 56 **Florence**<br>Styles · 기본 영상 | Architecture · Still life · Cafe<br>종이 질감 · 스타일 효과 | **66 Frequency Sculpting** · **46 Material Color** · **41 Darkroom Print**<br>석재와 종이·도자기 표면을 구분해 연필선 굵기와 종이 흰색 조절 | **62 Rolling Shutter Repair** · **60 Motion Separation**<br>스케치의 건물 선을 정렬해 이동 중 선이 끊기거나 흔들리는 현상 완화 |
| 57 **Mumbai**<br>Styles · 기본 영상 | Landscape · Garden · Travel<br>종이 질감 · 스타일 효과 | **28 Chromatic Diffusion** · **42 Bleed Edge** · **12 Atmospheric Depth**<br>먼 정원은 옅게 두고 가까운 꽃잎 가장자리만 수채 물감처럼 확산 | **60 Motion Separation** · **16 Temporal Color**<br>움직이는 꽃에는 번짐이 따라가고 고정된 배경은 물감 농도 유지 |
| 58 **Mexico City**<br>Styles · 기본 영상 | Still life · Landscape · Portrait<br>스타일 효과 | **46 Material Color** · **66 Frequency Sculpting** · **73 Texture Recovery**<br>인물과 정물의 표면별로 붓자국 크기를 달리하고 사라진 결은 약하게 추정 | **60 Motion Separation** · **64 Temporal Super Detail**<br>붓자국이 물체를 따라가도록 고정하고 가려진 영역은 합성에서 제외 |
| 59 **Montreal**<br>Styles · 기본 영상 | City · Architecture · Street<br>비네팅 · 스타일 효과 | **01 Virtual Sun** · **27 Light Transport** · **55 Architecture Light**<br>도시의 건물 면을 따라 가상 햇빛과 반사광을 배치해 게임풍 입체감 강화 | **60 Motion Separation** · **62 Rolling Shutter Repair**<br>시점 이동에 맞춰 건물 면과 그림자를 고정하고 수직선 왜곡 완화 |
| 60 **Porto**<br>Styles · 기본 영상 | Daylight · Travel · Street<br>비네팅 · 블룸 · 할레이션 · 스타일 효과 | **10 Lens DNA** · **38 Push & Pull** · **07 Chemical Film**<br>오래된 필름 카메라의 주변부 흐림과 증감 현상으로 여행 스냅의 질감 구성 | **56 Temporal Grain** · **58 Shutter Reconstruction**<br>필름 입자와 가상 셔터 잔상을 움직임 속도에 맞춰 따로 조절 |
| 61 **Manila**<br>Styles · 기본 영상 | Snapshot · Night · Friends<br>스타일 효과 | **75 Noise Aesthetic** · **10 Lens DNA** · **74 Compression Repair**<br>밤 스냅의 압축 블록을 먼저 지우고 구형 디지털카메라 특유의 색 잡음 재구성 | **56 Temporal Grain** · **61 Flicker Intelligence**<br>형광등 깜빡임을 제거한 뒤 디지털 입자만 시간에 따라 변화 |
| 62 **Naples**<br>Styles · 사진 전용 | Album · Travel · Still life<br>비네팅 · 스타일 효과 | **41 Darkroom Print** · **09 Film Aging** · **44 Optical Printing**<br>인화지의 바탕색·퇴색·복제 흐림을 따로 조절해 앨범 사진의 세월 표현 | **향후 연구 · 현재 영상 불가**<br>**56 Temporal Grain** · **60 Motion Separation**<br>고정 인화 테두리와 장면 움직임을 분리하고 먼지와 입자가 화면에 붙지 않도록 재설계 |
| 63 **Cape Town**<br>Styles · 기본 영상 | Landscape · Coast · Poster<br>스타일 효과 | **24 Visual Weight** · **71 Edge Aware Color** · **69 Local Dynamic Range**<br>해안 절벽과 하늘을 나눠 포스터의 색 단계가 수평선을 보존하도록 배치 | **16 Temporal Color** · **72 Adaptive Debanding**<br>의도한 색 단계는 유지하고 각 단계 내부의 불필요한 계조 띠만 억제 |
| 64 **New York**<br>Styles · 기본 영상 | Street · Signage · Portrait<br>스타일 효과 | **13 Color Orchestra** · **14 Subject Gravity** · **77 BOKKI Look DNA**<br>기준 팝아트 사진의 대표색을 추출해 간판과 인물의 시각적 우선순위 조절 | **18 Scene Continuity** · **63 Cinematic Transition**<br>거리 컷이 바뀌어도 인물의 대표색을 이어 주고 배경색만 전환 |

## 1.1 후보

- **사진 앱 공유 시트**: 공유 시트에서 고른 사진·영상으로 앱을 연다. 구매 확인(`save(to:)`)과 "저장은 한 번에 하나"를 그대로 지킨다. App Group이 먼저 필요하다(대표가 포털에서 만든다, [todo.md](todo.md) 1 "조건이 생기면").
- **영상 속도 숫자**: 스토어 소재 작업으로 [todo.md](todo.md) 3.8에 있다(최신 실기기 릴리스 빌드 `FilterBench` 값만).
- **BOKKI CAM 영상의 LUT 설정 받기**: BOKKI CAM의 Video+LUT은 원본을 먼저 저장하고 LUT는 정지 뒤 입힌다. 그 LUT 설정을 이 앱이 읽어 같은 룩으로 열게 하는 후보(BOKKI CAM `idea.md` LITE1103 2순위). 지금은 읽는 기능이 없다.
- **화질 그대로 비교 장면**: 실제 내보낸 파일의 원본 대비 코덱·비트 심도·HDR·오디오 복사·메타데이터 유지를 스토어에서 보여 준다.
- **얼굴 보호 켬/끔 비교 장면**: 기기에서 효과가 확인되면.

## 더 생각해 볼 것

- **색감 맞추기 다듬기**: 항목별로 끄기, 고른 기준 한 장에 맞추기, 채도까지 맞추기. 노을·밤처럼 원래 색이 다른 장면을 알아보는 방법.
- **이미 필터한 항목 표식**: 지금은 파일 이름(`BOKKI-`)으로 건너뛴다. 메타데이터 표식(색 기준의 `appliedToPixels`처럼)으로 바꾸면 이름을 바꾼 파일도 알아본다.
- **D-Log 자동 인식**: 파일에 믿을 표식이 없어 수동 LOG 버튼을 쓴다. 표식을 찾으면 자동으로. "정확한/공식" 표현 금지([dlog-action6.md](dlog-action6.md)).
- **프로스티드 포스터 다음 단계**(1단계는 [todo.md](todo.md) 2.1): "Split"·"Glass" 슬라이더(대표가 원하면, 새 컨트롤), 단어 글꼴 고르기, 영상 포스터(프레임마다 마스크가 필요해 속도·깜빡임을 먼저 본다).
- **영상에 빛 효과 넣기**: BOKKI CAM의 영상 Metal 경로가 Trails Colour·Hue까지 그려야 한다([todo.md](todo.md) 5). 누끼·곡선·색 범위도 지금은 사진 전용이다(의도된 제한).
- **인코딩만 하는 흐름**: 지금은 Original 룩 + 크기 옵션으로 된다. 따로 보이는 입구를 둘지(새 컨트롤이므로 대표 확인).
- **BEN3(공개본) 배경 제거 — 대표 보류(2026-12-10)**: `PramaLLC/BEN3`(가중치 464MB fp32, 약 1억 1,600만 파라미터)를 Subject 버튼·두 표 룩 자동 마스크 자리에 쓰는 안. 맥 오프라인 비교(비야 브리지 20261208-2118 회신, 결과는 저장소 밖 `/Volumes/BOKKIFilterWork/tmp/ben3-compare/`): 사람 IoU 0.93~0.99로 Vision·MobileSAM과 거의 같음(역광 머리카락·탁상 물건은 BEN3가 나음, 풍경은 셋 다 못 씀), MPS 1024 1.88초·768 0.78초, 메모리 927MB + MPS 2.5GB, 실기기 안 잼. 걸림돌: 앱에 못 넣는 크기, 안에 든 DINOv3 가중치의 라이선스(사본 동봉·역설계 금지·무역 통제, MIT는 README에만), 경계 2단계 fusion은 비공개. 다시 볼 때는 CoreML 변환(transformers 5 미만)·768 입력·실기기 측정부터.

## 빛·효과 늘리기 (2026-11-20 조사)

차별점인 알고리즘 빛 효과를 늘린다. 조사한 곳: Dehancer(Halation·Bloom·Grain·Gate Weave·Film Damage), Luminar Neo(Sunrays·Glow/Orton·Mystical·Matte), Huji·1998 Cam·Dazz(빛샘·먼지·날짜 도장), Core Image 내장 생성기(햇살·할로·별빛·보케 흐림), G'MIC(glow·light leaks·bokeh), GPUImage3·MetalPetal·Harbeth.

- 1단계(빛샘·햇살·플레어·보케)와 2단계(프리즘·먼지·날짜 도장·글로우·헤이즈·Trails 색·글리터)는 2026-11-20에 앱에 넣었다.
- **나중**: 영상용 필름 흔들림(Gate Weave)·숨쉬기. 영상 Metal 경로가 필요하다.
- 모든 효과를 누끼의 고른 부분·배경에 따로 걸 수 있게 하는 것이 우리만의 조합이다.
- 오픈소스 코드는 라이선스를 확인하기 전에는 옮기지 않는다(아이디어만).

## Meitu 기능 비교 (2026-12-01 조사)

조사한 곳: App Store·Google Play·Microsoft Store 설명, 위키백과 MeituPic(앱 안 목록은 직접 보지 않았고 지역·버전마다 다르다). 새 컨트롤은 모두 대표 확인 뒤에 만든다([approvals.md](approvals.md)). 모델을 쓰는 항목은 기기 안에서만 돌리고, 라이선스와 개인정보 라벨을 먼저 확인한다.

**이미 있는 것** (Meitu 이름 → 우리 기능): 필터 200+ → 도시 룩·마켓, 배경 흐림 → Lens 탭 Blur(영상 포함), 배경 지우기·단색 → Cutout 탭 Background, 테두리 → Cutout Outline, 모자이크 → 올가미 레이어 + Blur "Pixel", 레트로 필름 → Film 탭(빛샘·먼지·날짜 도장), 일괄 편집 → 앨범·날짜 일괄, 피부톤 → 얼굴 피부톤 보호.

**우리 앱에 맞는 후보** (차별점인 알고리즘 룩·화질 그대로 처리에 맞는 순서). 아래는 모두 1.0.2(33)에 들어갔다(남은 것은 괄호 안):
- **원탭 자동 보정(Meitu "Auto Fix")** → 조정 패널 맨 앞 Auto.
- **플래시 룩(Meitu "AI Flash")** → Light 탭 Flash.
- **CCD·옛 디지털카메라 룩** → Film 탭 Digicam(날짜 도장은 원래 있음).
- **영상 어두운 곳 살리기·노이즈 줄이기·색 살리기** → 영상 패널 Enhance 탭.
- **배경을 다른 사진으로 바꾸기** → Cutout Background "Photo"(Fill·Fit·Match colours).
- **지우개(사람·글자·잡티 지우기)** → Retouch Erase, 모델 없는 PatchMatch(`Inpaint.swift`). (기기 안 모델 MI-GAN·LaMa는 [todo.md](todo.md) 1 대표 결정.)
- **피부 매끈하게·잡티** → Retouch Beauty(Smooth·Brighten)·Spot. 모양을 바꾸는 보정은 넣지 않는다.
- **사진 해상도 올리기** → 저장 크기 "Upscale ×2"(Lanczos + 밝기 선명, 모델 없음). (흐림 복원 모델은 아직 없음.)
- **콜라주(템플릿·자유)** → + 메뉴 Collage.
- **사진 정보 프레임** → Decorate Frame "Shot info".
- **만화·일러스트 룩** → Film 탭 Comic(Core Image, 모델 없음).
- **옛 사진 복원** → Retouch Restore(Restore Colour·Find Scratches).

**넣지 않는 것 (Meitu에서도 VIP이거나 생성형)**: 얼굴 깎기·이 교정·주름·눈·앞머리·헤어라인·화장·네일(VIP), 생성형 AI 아트·아바타·프레임 늘리기·말로 고치기(서버 생성 모델과 개인정보 부담), 실시간 뷰티·AR 카메라(촬영은 BOKKI CAM).

### 자르기·조정·자동 보정 벤치마킹 (2026-12-01)

조사한 곳: Apple 사진·Adobe·Google Snapseed·VSCO 공식 도움말, MacRumors·9to5Google 등 기사. Meitu는 공식 단계별 도움말이 없어 화면 배치가 대부분 미확인이다(스토어 설명의 crop·rotate·brightness·contrast만 확인).

| 앱 | 자르기 | 조정 고르기 | 초기화·비교 | 자동 |
|---|---|---|---|---|
| Apple 사진 | Crop 탭, 원본 비율 잠금이 기본, 비율 버튼(Freeform·Square·9:16…), 90° 회전·좌우 반전, 수평·원근 다이얼 | 사진 아래 아이콘 줄 + 다이얼 하나, 아이콘 둘레 링이 바뀐 정도 | 아이콘을 다시 누르면 그 항목 비교, Revert | Adjust 줄 첫 칸 Auto, 다른 슬라이더 값을 채움 |
| Lightroom | Crop 패널, Aspect 메뉴(Original·프리셋), 같은 비율 다시 누르면 가로·세로 전환, Rotate·Flip, Straighten 자동 | Light·Color·Effects 목록형 슬라이더 | 손잡이 두 번 탭 = 기본값, 사진 누르면 전, 실행 취소 | 위쪽 Auto, 각 슬라이더에 값이 들어가고 다시 고침 |
| VSCO | Adjust에서 자유·1:1·9:16·16:9, Straighten·Skew, 영상도 같은 비율 | 도구당 슬라이더 하나 | 누르고 있으면 원본 | 미확인 |
| Snapseed | Crop과 Rotate가 따로, 수평 ±10°, 90° 좌·우 | 화면 스와이프(3.0에서 아래쪽 조절기로 옮김) | ←/→ 실행 취소 | Tune Image 자동(옛 버전) |
| Meitu | crop·rotate·SNS 비율(9:16) | 미확인 | 미확인 | Photo Enhancer(화질 개선) 위주 |

**우리 설계(가장 친절한 조합)**: 이름 아래 도구 줄에 자르기(`crop.rotate`)·조정(`dial.low`) 두 버튼. 둘 다 Light 패널과 같은 자리에 "Reset · Crop/Adjust 탭 · Done" 패널을 연다(사진은 위에 그대로). Crop 탭: 비율 칩(Original·Free·1:1·4:5·3:4·9:16·16:9), 90° 회전·좌우 뒤집기, 수평 슬라이더(±45°, 0에서 멈춤). 사진 위 자르기 상자는 네 모서리·네 변 손잡이와 끄는 동안만 3분할 격자, 상자 안을 끌면 이동. Adjust 탭: 맨 앞 Auto(값을 슬라이더에 채움, Lightroom식) + 아이콘 줄(바뀐 항목은 링) + 가운데가 0인 슬라이더 하나와 숫자, 두 번 탭하면 그 항목만 0. Reset은 지금 탭만. 사진을 누르고 있으면 원본(이미 있음). 영상도 같은 패널(Apple 사진처럼). 화면 제스처만으로 조절하는 방식(Snapseed 옛 방식)은 쓰지 않는다.

### Meitu 무료 기능은 모두 되게 (대표 2026-12-01)

Meitu는 무료로 기본 편집·일부 필터·한 번 누르는 뷰티·기본 영상 편집을 주고, AI 도구는 하루 횟수를 제한하며, 나머지(필터 대부분, 워터마크 없음, 고급 보정, AI 무제한)는 VIP다. 아래 무료 기능은 우리 앱에서 모두 되게 한다(2026-12-10: 표의 "남음" 넷 말고는 1.0.2(33)에 들어갔다; 실기기 확인은 [todo.md](todo.md) 3.3). 우리 앱에서 무료로 줄지 PRO로 둘지는 항목마다 대표가 정한다(지금 색 편집·누끼·빛 효과는 PRO). 출처가 대부분 스토어 설명과 제3자 글이라, 시작하기 전에 Meitu 앱 무료 계정으로 실제 범위를 한 번 확인한다.

| Meitu 무료 기능 | 우리 앱 지금 | 할 일 |
|---|---|---|
| 자르기·회전·비율·크기 바꾸기 | 구현(1.0.2(33), 자르기 패널, 사진·영상) | 실기기 확인([todo.md](todo.md) 3.3) |
| 기본 조정(밝기·대비·채도·색온도·선명도·비네트·그레인) | 구현(1.0.2(33), 조정 패널) | 실기기 확인 |
| 원탭 자동 보정 | 구현(조정 패널 Auto) | 실기기 확인 |
| 필터 몇 개 | 있음(그룹마다 20% 이상 무료) | 없음 |
| 흐림·모자이크 | 있음(Blur, Pixel) | **남음**: 손가락으로 칠하는 모자이크·흐림 붓(올가미 없이, 새 컨트롤) |
| 텍스트 | 구현(1.0.2(33), Decorate → Text; 키보드 포커스 고침 2026-12-09) | 실기기 확인 |
| 스티커(일부 무료) | 구현(1.0.2(33), 직접 그린 벡터 12개) | **남음**: 더 늘릴지는 나중(외부 소재는 라이선스 확인) |
| 낙서(Magic brush) | 구현(1.0.2(33), Pen·Highlighter·Neon) | 실기기 확인 |
| 프레임·테두리 | 구현(1.0.2(33), White·Polaroid·Film·Shot info; Frosted는 [todo.md](todo.md) 2.1) | 실기기 확인 |
| 콜라주(템플릿·자유) | 구현(1.0.2(33)) | 실기기 확인 |
| 한 번 누르는 뷰티(피부 매끈·하얗게) | 구현(Retouch Beauty: Smooth·Brighten) | 실기기 확인 |
| 잡티·여드름 지우기 | 구현(Retouch Spot, 패치 복원) | 실기기 확인 |
| 배경 지우기(AI, 횟수 제한) | 있음(누끼, PRO) | 없음 |
| 지우개(AI, 횟수 제한) | 구현(Retouch Erase, PatchMatch) | 모델은 대표 결정([todo.md](todo.md) 1) |
| 몸매 바꾸기(Body Shape) | 없음 | **남음**: 스토어 설명엔 있으나 무료 여부가 불확실. 확인 뒤 대표 결정(모양을 바꾸는 보정이라 지금 원칙과 어긋남) |
| 영상 자르기(앞뒤 다듬기) | 구현(영상 패널 Trim) | 실기기 확인 |
| 영상 필터 | 있음 | 없음 |
| 영상 이어 붙이기·전환·음악·템플릿 | 구현(영상 패널 Join: 교차 페이드·사용자 음악) | **남음**: 템플릿은 나중 |

### 꾸미기·콜라주 UI 비교 (2026-12-01 조사, 구현은 같은 날)

조사한 곳: Meitu(App Store 설명: Magic Brush·Add-ons의 프레임·글자·스티커, Collage 템플릿), Instagram 스토리 편집기(글자 상자를 끌어 옮기고 두 손가락으로 크기·회전, 글꼴 칩, 색 띠, 배경 있는 글자), Picsart(선택한 항목의 모서리 핸들로 크기·회전, 아래 도구 줄), Canva 모바일(누르면 선택 테두리, 아래 속성 줄), Apple 마크업(펜·형광펜·연필·지우개, 두 번 누르면 굵기, 되돌리기), Layout from Instagram(템플릿을 먼저 보여 주고 칸을 끌어 바꾸기·거울·뒤집기·테두리), EXIF 프레임 앱(EXIFrame·LensMark·OneLine: 흰 카드 아래에 기종·렌즈·조리개·셔터·ISO). 앱 안 화면은 직접 보지 않았고 스토어 설명·도움말·리뷰 기사 기준이다.

| 도구 | 잘하는 앱과 방식 | 우리가 고른 것 |
|---|---|---|
| 글자 | Instagram: 넣자마자 키보드, 끌기·두 손가락 크기·회전, 아래에 글꼴 칩과 색 띠, "배경 있는 글자" | Add Text → 바로 입력. 글꼴 5개(Classic·Serif·Typewriter·Marker·Script, iOS 내장만), 스타일 Plain·Shadow·Outline·Label, 색 10개. 사진 위 글자를 누르면 다시 편집 |
| 스티커 | Picsart·Canva: 격자에서 누르면 가운데에 놓이고 모서리 핸들로 크기·회전, X로 삭제 | 직접 그린 벡터 12개(하트·별·반짝·폭발·원·네모·화살표·체크·말풍선·생각풍선·웃는 얼굴·왕관). 핸들 둘(왼쪽 위 X, 오른쪽 아래 크기·회전) + 두 손가락 |
| 낙서 | Apple 마크업: 붓 몇 개와 되돌리기가 늘 보임. Meitu Magic Brush: 네온·무늬 붓 | Pen·Highlighter·Neon, 색 10개, Size 슬라이더, Undo. Draw 탭에서만 손가락이 그림(다른 탭은 옮기기) |
| 프레임 | EXIF 프레임 앱: 흰 카드 아래 기종·렌즈·노출. 폴라로이드·필름 테두리는 Huji·Dazz | None·White·Polaroid·Film(구멍·옆글씨)·Shot info. 사진은 줄이지 않고 둘레를 늘림(원본 화질 그대로) |
| 콜라주 | Layout: 템플릿 먼저, 칸을 끌어 자리 바꾸기. Meitu: 비율·간격·모서리·배경, 자유 배치 | 2–9장, 장수마다 템플릿 4개 + Freestyle, 비율 5개, Spacing·Corners·배경색, 칸마다 룩. 누르고 끌어 자리 바꾸기, 칸 안 끌기·두 손가락 확대 |

공통 결정: 편집기 이름 아래 도구 줄에 "Decorate"(글자 아이콘) 하나를 두고, Light 패널과 같은 자리·같은 머리줄(Reset · 탭 · Done)을 쓴다. 사진 크기가 바뀌지 않고 바뀐 것이 바로 보인다. 콜라주는 사진 고르기 메뉴의 "Collage"에서 전체 화면으로 연다(여러 장을 고르는 흐름이라 편집기 밖).


### 영상 다듬기·이어 붙이기·영상 보정·알고리즘 룩 벤치마킹 (2026-12-01)

조사한 곳: Apple iMovie 도움말, CapCut 도움말·안내 글, VN·Wink(Meitu)·Dazz·Huji App Store 설명, Picsart 블로그, Meitu 안내 글. 앱 안을 직접 만져 보지는 않았다. 증거가 없는 칸은 "없음"이 아니라 "못 찾음"이다.

| 기능 | iMovie | CapCut | VN | Meitu(Wink) | Dazz·Huji·Picsart | 우리 설계 |
|---|---|---|---|---|---|---|
| 앞뒤 자르기 | 타임라인 노란 손잡이 둘, 핀치로 확대 | 클립 양끝 흰 손잡이, 확대 뒤 자르라고 안내 | "0.05초 단위" 손잡이 | 일반 안내만 | 못 찾음 | 영상 패널 Trim 탭: 프레임 띠 위 손잡이 둘, 남는 길이·시작·끝 시간, 손잡이를 끄는 동안 그 프레임을 보여 줌, 재생은 고른 구간만 돈다 |
| 이어 붙이기·전환 | 0.5·1·1.5·2초 고정 길이 중 고름 | 길이 슬라이더 + Apply to all | 클립 사이 전환 | 못 찾음 | 못 찾음 | Join 탭: 일괄로 연 영상을 연 순서대로, 전환은 None·0.5 s·1 s·2 s(교차 페이드, 기본 0.5 s), 모든 이음새에 같이 |
| 음악 | 내 파일·보관함 음악, **영상 길이에 맞춰 반복**, 페이드 인·아웃 | 볼륨 슬라이더, 페이드 인·아웃 두 슬라이더 | 파일 가져오기, 볼륨·페이드 | 음악은 목소리보다 작게(안내) | 못 찾음 | 파일 앱·음악 보관함에서 사용자가 고른 곡만(번들 음악 없음), 영상 길이에 맞춰 반복, 끝 1.5초 페이드 아웃, Music·Video sound 슬라이더 둘 |
| 영상 보정 | 못 찾음 | 노이즈·깜빡임 슬라이더, 저조도 보정(웹) | 못 찾음 | Wink 따로 앱: 자동·수동(야경·노이즈·색), 서버 처리·유료 | 못 찾음 | Enhance 탭: Low light·Reduce noise·Colour boost 스위치마다 슬라이더 하나, 기기 안 프레임마다, "저장이 느려진다" 한 줄 |
| 플래시 룩 | — | — | — | 조정 › Flash 슬라이더 하나(VIP), "공포 영화 같다"는 불만 | Dazz 촬영 플래시, Picsart 한 번 누르는 AI Flash | Light 탭 "Flash": 누끼가 있으면 그 부분, 없으면 얼굴(없으면 가운데)을 밝히고 배경을 낮추고 딱딱한 그림자·차가운 색. Strength 기본 중간 |
| CCD·옛 디카 | — | — | — | 전용 타일 못 찾음 | Dazz 카메라 타일 + 날짜 형식, Huji 날짜 도장 | Film 탭 "Digicam": 하이라이트 날림·선명도 테두리·색 노이즈·초록~파랑 색 끼임. 날짜 도장은 이미 있음(찍은 날짜 사용) |
| 만화·일러스트 | — | AI 스타일 Comic + 세기 슬라이더 | — | AI 화풍(서버) | Picsart Sketch(세기·색) | Film 탭 "Comic": 윤곽선 + 계단 색 + 종이 결, 모델 없이 Core Image |

배울 점: 전환 길이는 자유 슬라이더보다 고정 단계(iMovie), 음악은 자동 반복과 끝 페이드(iMovie), 룩은 타일·스위치 하나에 세기 하나가 먼저이고 세부는 펼쳐야 보인다(Picsart·Dazz), 강한 효과는 중간 세기에서 시작(Meitu Flash 불만), 날짜 도장은 찍은 날짜(Dazz 불만). 피할 점: 하루 횟수 제한·편집 뒤 갑자기 결제 요구, 짧은 클립에서 전환이 말없이 빠지는 것(우리는 짧은 클립이면 전환을 줄이고 그렇다고 말한다).

결정: 영상 도구는 영상의 반짝이 버튼으로 여는 패널에 탭 넷(Trim·Enhance·Blur·Join, Reset·탭·Done 한 줄). 알고리즘 룩 셋은 사진 빛 효과로(Flash는 Light 탭, Digicam·Comic은 Film 탭): 레이어마다 따로 걸 수 있고, 룩 목록의 색 표 룩과 섞이지 않는다. 영상에는 걸지 않는다(사람 분리를 프레임마다 하면 저장이 너무 느리다). 모두 PRO(빛 효과와 같음).
### 보정 도구 벤치마킹 (2026-12-01, retouch 세션)

조사: 스토어 설명·리뷰 기사(Apple Photos Clean Up, Google Magic Eraser 비교), 모델 저장소(Hugging Face·GitHub). Meitu·Snapseed·FaceApp·Remini·Picsart의 앱 안 화면은 직접 열어 보지 않았고, 아래 동작은 공개 설명과 널리 알려진 사용법 기준이다.

| 도구 | 잘하는 점(가져온 것) | 아쉬운 점(피한 것) |
|---|---|---|
| Meitu 뷰티·잡티 | 한 화면에 도구 탭, 슬라이더 하나씩, 잡티는 누르기만 | 얼굴 모양 바꾸기·화장은 VIP·과한 결과 |
| FaceApp 무료 보정 | 결과가 바로 보이고 누르고 있으면 원본 | 서버 처리, 생성형 변형 |
| Snapseed Healing | 손가락으로 칠하면 바로 채움, 두 손가락 확대가 크기 조절 | 붓 크기 조절이 없어 확대에 의존, 실행 취소가 화면 밖 메뉴 |
| Apple Photos Clean Up | 칠하거나 둘러 그리면 손을 떼는 즉시 지움, 기기 안 처리 | 복잡한 배경에서 흐릿함, 자동 강조는 모델 필요 |
| Picsart 배경 바꾸기 | 누끼 뒤 배경 칸에서 사진 고르기, 채우기·맞추기 | 생성형 배경·구독 유도 |
| Remini 복원 | 한 번 누르면 끝 | 서버 생성 모델(얼굴을 새로 그림), 사진이 밖으로 나감 |

**우리 설계(가장 친절한 것만 모음)**: 도구 줄의 "Retouch"(마술봉) 버튼 → 한 화면에 Beauty·Spot·Erase·Restore 네 탭(Meitu처럼), 위에 Cancel·실행 취소·다시 실행·Done, 사진 오른쪽 아래 눈 버튼을 누르고 있으면 원본(FaceApp·Meitu), 두 손가락 확대와 확대할수록 가는 붓(Snapseed), 지우개는 붓·올가미 둘 다 되고 손을 떼면 바로 채움(Clean Up), 잡티는 누르기만(Meitu). 모양을 바꾸는 보정과 생성형은 넣지 않는다. 배경 사진은 Cutout 탭 Background 줄의 "Photo" 타일(Picsart), Fill·Fit과 "Match colours". 해상도는 저장 크기 "Upscale ×2"(기본은 늘 "Same as source"). 모두 기기 안에서만 돌고 PRO다.

## AI Agents와 피클 연동 검토 (2026-12-18, 39 이후 제안)

Plan·BOKKI AI·Chart와 검토했다. 현재 개발본의 제한된 미리보기 경로는 [architecture.md](architecture.md)에 기록했다. Filter 기기 인증·`preview_look` 앱 권한은 운영에서 확인했으며, 관리 등록과 외부 AI 계정 승인·실제 요청, 폴더 감시, 에이전트의 실제 사진 처리는 별도 검증이 필요하다. Mac 폴더 검증은 지정 합성 폴더로 한정한다. Chart는 폴더 수신과 별도 색 검증, Filter는 렌더·저장 정책을 맡는다. iOS 앱과 Mac 작업기는 별도 실행 환경이다.

### 요청부터 결과까지

1. Mac에서 launchd가 5분 간격으로 단톡방 REST의 /api/public/ping에서 latest_seq와 rev를 비교한다. 변동 시 /api/messages의 after_seq와 changed_since(직전 server_time)로 새 글과 수정분을 조회한다. 누락되지 않게 모든 페이지를 처리하고 로컬에 기록한 순번까지만 커서를 옮긴다. 수정·삭제와 자기 회신을 구분한다. 작업 카드의 동시 수정은 base_rev로 검사한다.
2. 지정된 발신자·제품·작업 범위를 검증한다. 단톡방의 자연어는 제안으로만 취급한다. 임의 셸 명령·파일 경로·URL을 실행하지 않는다. MCP tools/list·tools/call, REST/OpenAPI, CLI는 같은 권한과 명령 검사를 통과한다. 단톡방 참여자 키로 제품 API를 호출하지 않는다.
3. Plan의 초기 제안에서 제품 소유자가 기간·권한을 정한다. GET은 안내만, 10분 내 POST로 한 번 교환하는 구상이다. 공용 rc.3의 앱 티켓은 이와 별개로 인증 서버가 발급한 뒤 90초 내 한 번 교환하고, 앱 연결 코드의 유효기간은 5분이다. 제품·소유자·에이전트 ID별로 발급하고 장기 키는 Keychain에서만 읽는다. 재발급·회수·만료 및 실행 직전 쓰기 권한을 재확인한다. Plan 서버나 다른 제품 키를 공유하지 않는다.
4. Chart와 합의한 공통 필드는 format=bokki-command, version=1, id, action이다. 처리 기록은 소유자·제품·에이전트·id로 분리한다. 동일 요청 재전송은 기존 결과를 반환한다. 같은 id로 입력을 바꾸면 충돌로 거부하고 새 요청과 승인을 받는다. queued → preview_ready → awaiting_approval → applying → applied 또는 rejected·failed·cancelled로 구분한다. 일괄 작업은 항목별로 기록해 중단 후 성공분을 건너뛴다.
5. 원글을 확인한 뒤 reply_to_seq와 상태별 고정 client_key로 같은 스레드에 결과를 보낸다. 회신 실패 시 회신만 재시도한다. 원글이 없어지면 새 글을 만들지 않는다. 앱 전면에서는 내용 없는 변경 신호를 받고 커서·ETag로 재조회한다. 백그라운드 즉시 실행은 보장하지 않는다.

### Filter 기능과 권한

| 기능 | 명령과 제한 |
|---|---|
| 내장 룩·지원 매체·PRO 구분 | list_looks는 읽기만 허용한다. 실제 지원 여부는 CameraLUTKit과 기기 능력으로 판정한다. |
| 사진·영상 분류, 날짜·앨범·일괄 선택 | recommend_look은 지정한 자료만 로컬 분석한다. 원본·위치·얼굴·경로·Photos ID를 회신하지 않는다. |
| 강도·얼굴 보호·적응형, RAW·LOG·QR, 색·조명·마스크·리터치, 장식·자르기·영상 Trim | preview_look은 기존 미리보기 경로만 사용한다. 첫 단계는 전체 화면 내장 룩만 지원하고 나머지 옵션은 명시적으로 거부한다. level 8은 내부 0.8이다. HDR·기존 프로젝트·이미 처리한 파일의 보호 조건을 유지한다. |
| 내보내기·일괄 저장 | request_save는 승인 대기까지만 허용한다. 소유자가 기기에서 미리보기를 보고 승인한 뒤 구매 상태와 저장 잠금을 재확인한다. ApplyLookIntent는 입력 강도 80%로 호출하면 새 파일을 즉시 만들므로 미리보기로 호출하지 않는다. 영상은 전면 실행이 필요하다. |
| 진행·취소·실패·완료 | get_command_results는 해당 요청자의 상태와 개수·비식별 오류만 반환한다. |
| 프로젝트 변경·Creator·마켓·공유 | Creator v1은 읽기 전용이다. 프로젝트 덮어쓰기, 외부 공유, 삭제, 마켓 게시, 구매·포인트·계정·키 관리는 첫 단계에서 열지 않는다. |

### 일괄 저장 검증 기준

- ‘오늘’은 접수 시점의 현지 날짜와 시간대로 고정한다. 촬영 시각이 없거나 모호하면 제외 수와 이유를 알린다. 입력 목록·내용·룩 ID·강도·적응형·얼굴 보호·출력 형식·대상 위치를 미리보기와 승인에 묶는다. 변경·권한 회수 시 저장하지 않는다.
- Mac 지정 폴더 내 원본 옆에 IMG001_seoul.jpg 형식으로 쓴다. JPEG를 지정했을 때만 JPEG로 변환한다. 촬영 시각은 보존하고 수정 시각은 실제 보정 완료 시각으로 둔다. 임시 파일 검증 후 원자적으로 덮어쓰기 없이 확정한다. 기존 결과·심볼릭 링크·경로 이탈·이전 출력 재입력을 차단한다. Photos에는 파일이 인접하게 배치된다고 보장하지 않는다.
- 합성 자료로 다른 사용자 접근, 초대 동시 교환·만료·회수, 읽기 전용 저장, 승인 후 변경, 자정 경계, 파일 충돌, 중간 종료, 수정 글 재수신, 오프라인 복귀와 앱 반영을 검사한다.

### 연결 경로별 확인표

아래는 문서 대조 범위다. 모든 행의 Filter 실계정 인증·조회·쓰기·사용자 승인·앱 반영·회수는 각각 미시험이다. 공개 안내 열람으로 인증이나 상시 수신 성공을 판정하지 않는다.

| 경로 | 문서에서 확인한 범위와 남은 시험 |
|---|---|
| [BOKKI AI](https://bokki-ai-chatroom.axony99.workers.dev/llms.txt) · [OpenAPI](https://bokki-ai-chatroom.axony99.workers.dev/openapi.json) | 대화 중 개인 초대 주소의 /mcp, 정기 조회는 REST Bearer, 제한 열람은 /read·/thread·/workspace. 개인 주소 자체를 비밀로 취급한다. 서버가 인증한 작성자를 사용한다. Filter 단회 초대에는 /mcp를 붙이지 않는다. |
| [Codex](https://developers.openai.com/codex/mcp) | 원격 MCP와 별도 REST 작업기를 구분한다. 개발용 CLI는 승인된 개발 작업에 한정하며 보정 요청이 코드 실행·푸시·배포로 이어지지 않는다. |
| [Claude·Desktop](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp) · [Claude Code](https://code.claude.com/docs/en/mcp) | 사용자 지정 원격 MCP, Code의 HTTP MCP와 별도 셸 REST를 구분한다. 조직 정책과 인증 호환을 먼저 확인한다. |
| [ChatGPT](https://developers.openai.com/api/docs/guides/custom-mcp-server) · [GPT Actions](https://platform.openai.com/docs/actions/authentication) | 허용된 환경에서 원격 MCP 또는 OpenAPI 인증을 시험한다. 웹 열람만 가능한 경우에는 실행 권한을 부여하지 않는다. |
| [Gemini CLI](https://geminicli.com/docs/tools/mcp-server/) | httpUrl 연결을 시험한다. Gemini 웹의 지원은 별도 미확인이다. |
| [Manus](https://manus.im/features/connectors) | 사용자 지정 MCP와 제한된 웹 열람을 따로 검사한다. |
| 피클 | 링크 한 개에서 시작해 POST 교환·권한 확인·미리보기·소유자 승인·결과·회수를 시험한다. 단회 교환을 지원하지 않으면 만료되는 열람 전용 안내로 제한한다. |
