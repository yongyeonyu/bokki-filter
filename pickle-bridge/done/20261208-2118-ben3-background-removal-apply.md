---
id: 20261208-2118-ben3-background-removal-apply
created_at: 2026-12-08T21:18+09:00
status: done
title: BEN3 배경 제거 — BOKKI Filter 적용 검토·CoreML 포팅 준비 지시서
from: 비야
basis: 대표 직접 지시 (2026-12-08 저녁) — Threads @jjin_ai_hj 글 https://www.threads.com/@jjin_ai_hj/post/DgrLLOPApgx (무료 배경 제거 AI BEN3, MIT, 사진·영상 머리카락/털 정밀 누끼) 를 보내며 「이거 bokki filter에 적용. 브릿지 추가」
finished_at: 2026-12-10
commit: f9a4b69
---

## 0. 한 줄 요약

BEN3는 **DINOv3 ViT-B/16 + DPT 헤드**가 후보 마스크 3개를 내고 점수 헤드가 하나를 고르는 1024×1024 배경 제거 모델이다. 모델 카드상 **코드·가중치 MIT**이고, 올려 주신 「MIT」는 이 뜻이다. 다만 인코더가 Meta **DINOv3**라 배포할 때는 **DINOv3 License 사본이 따라붙어야 한다**(1절). 크기는 fp32 **464,534,494 bytes**(약 1억 1,600만 파라미터)로 지금 앱에 든 MobileSAM(약 24MB)의 **약 20배**다. 그래서 이 지시서는 코드를 바로 바꾸지 않고 **① 오프라인 품질 비교 → ② CoreML 변환·실기기 측정 → ③ 대표 결정** 순서로 준비만 한다. 6절 0~2까지만 실행하고 3~4는 회신 뒤 대표 결정이다.

## 1. 확인한 사실 (2026-12-08 확인)

| 항목 | 값 | 출처 |
| --- | --- | --- |
| 모델·저장소 | `PramaLLC/BEN3` (Hugging Face·GitHub 둘 다), 최종 갱신 2026-12-01 | HF 모델 카드, GitHub |
| 라이선스(카드) | `license: mit`. 카드 문구 「BEN3 implementation and publicly released hypothesis generator are released under the MIT License, **subject to applicable third-party licensing terms**」 | HF 모델 카드 |
| 인코더 라이선스 | `facebook/dinov3-vitb16-pretrain-lvd1689m` → Meta **DINOv3 License**(2025-08-19 판). 상업 이용은 로열티 없이 허용되지만 ① 파생물 배포 시 같은 약관과 **사본 동봉**(1.b.i) ② **역설계 금지**(1.b.iv) ③ 무역통제 준수·ITAR 금지 용도 제한(1.b.v) | facebookresearch/dinov3 `LICENSE.md` |
| 그 밖 고지 | S3OD(멀티가설 구조 출처), Intel ISL DPT — safetensors 변환본의 LICENSE 에 함께 실려 있음 | `StudioYebisu-ship-it/BEN3-safetensors-ComfyUI` |
| 가중치 크기 | `ben3.pth` 464,534,494 bytes (fp32) → 약 1억 1,600만 파라미터(역산) | HF 파일 목록 |
| 구조 | 입력 1024×1024 RGB → DINOv3 ViT-B/16(패치 16) + DPT → **후보 3개**(mpred) + 점수 헤드(argmax) → sigmoid alpha 8비트 | `config.json`, `ben3.py` |
| 전처리·후처리 | **정사각 1024로 종횡비 무시하고 찌그러뜨려** 리사이즈(cv2 `INTER_LANCZOS4`), ImageNet mean/std → sigmoid → 점수 최고 마스크 → **bilinear로 원본 크기** 복원. 고정 임계값 없음(연속 alpha) | `ben3.py` `_rgb_arrays_to_tensor`, `_postprocess_batch_same_size`, `forward` |
| 공개본 범위 | 공개본은 **1단계 생성기만**. 경계·머리카락을 살리는 2단계 **fusion network 는 비공개**(유료 API·온디바이스 별도 계약 판매). 카드도 MHFNet 벤치표가 「이 저장소의 standalone generator 가 아니다」라고 못박음 | HF 모델 카드 |
| 공개본 외부 측정 | RTX 4090 fp16 **48.5 ms**·VRAM 2.2 GiB / 같은 코드 CPU(i7-10700K 8스레드 fp32) **5,095 ms**·RAM 3.0 GiB / M1 Max MLX fp16 **287 ms**·allocator peak 1.59 GB | modelsthatrun.dev(2026-12-03), `kikutadev/ben3-mlx` |
| DINOv3 CoreML 선례 | ViT-B/16 단독 인코더가 CoreML 변환돼 있음 — 448² FP16 164MB·**50 ms**, INT8 82MB·**91 ms**(기기명 미표기, M 계열 맥으로 보임) | `SharpAI/dinov3-vitb16-…-coreml-FP16/INT8-448x448` |
| 파생 배포물 | ONNX FP32 434MB(single-file, opset 18, 입출력 1024 고정), ONNX FP16 217MB, safetensors FP32/FP16 | `Crealika/BEN3-ONNX`, `geek-at/BEN3-ONNX`, `1038lab/BEN3` |
| 영상 | 공개 코드의 `segment_video`는 GPU 배치로 프레임마다 1024² 추론 후 ffmpeg로 webm/mp4 합성. **온디바이스 실시간 아님** | `ben3.py`, 카드 |
| **아직 모르는 것** | 아이폰에서 CoreML 변환 성공 여부, 지연, 피크 메모리, A13(아이폰 11 Pro)에서의 동작 | 우리가 재기 전엔 숫자를 쓰지 않는다 |

**주의 한 가지:** 올려 주신 글의 「MIT」는 코드·가중치 얘기이고, 배포 요건은 DINOv3 약관이 하나 더 붙는다. 상업 앱에 넣는 것 자체는 막혀 있지 않다(로열티 없음). 빠지면 안 되는 것은 **약관 사본 동봉과 고지**다.

## 2. 우리 앱에서 어디에 들어가는가 (지금 구조)

지금 누끼 마스크를 만드는 곳은 셋이다.

| 자리 | 파일 | 하는 일 |
| --- | --- | --- |
| `VisionCutout.subject` | `BOKKIFilter/Cutout.swift` | Apple `VNGenerateForegroundInstanceMaskRequest`. **Subject 버튼의 주 경로**(`EditorModel+Cutout.selectSubject(tap: nil)`), 탭이 있으면 `onlyTapped` 로 인스턴스 하나 |
| `MobileSAM` | `BOKKIFilter/MobileSAM.swift` | 탭·올가미의 점/상자 프롬프트. CPU 고정(`computeUnits`), 인코더 1024² 사진당 1회 |
| `MaskEdges.refine` | `BOKKIFilter/Cutout.swift` | guided filter 로 모델 마스크의 흐린 경계를 사진의 진짜 가장자리에 붙임. **지금은 MobileSAM 결과에만** 걸려 있음 |

BEN3가 **대신할 수 있는 것**: 프롬프트 없는 「전체 피사체」 마스크 — `VisionCutout.subject` 자리.
BEN3가 **못 하는 것**: 탭으로 한 물건만 고르기(인스턴스 구분 없음), 상자·점 프롬프트. 그래서 MobileSAM을 대체하는 게 아니라 **역할이 다르다**.

## 3. 적용 포인트 — 이 기능들이 BEN3로 좋아진다

| 우리 기능 | 지금 | BEN3 넣으면 | 손대는 곳 |
| --- | --- | --- | --- |
| Subject 버튼 | Vision 한 번, 경계 단단하고 머리카락 사이는 뭉갬 | 연속 alpha 마스크로 머리카락 사이가 반투명으로 남음 | `selectSubject(tap: nil)` 첫 시도, 실패 시 지금 체인 그대로 |
| 배경만 흑백·색감(두 표 룩) | `SplitLook.mask` 의 subject 클로저 = Vision. 경계 거칠면 머리카락에 원본 색 테 | 경계·머리카락이 정확해 색 테가 줄어듦 | `SplitLook.mask(for:context:subject:)` 의 `subject` 기본값 |
| 배경만 블러·보케 | `Cutout.keep(extent:)` 가 마스크를 가우시안으로 부드럽게 | 마스크 자체가 부드러워 머리카락 사이 배경만 자연스럽게 흐려짐 | `Cutout.feather` 와의 관계 재확인(겹쳐 흐려지지 않게) |
| 피사체만 별도 필터 | `insideLook`/`outsideLook` + `Cutout.blend` | 같은 경로, 경계만 좋아짐 | 없음(공짜) |
| 투명 PNG 내보내기 | 이미 있음(`encodePNG`, EXIF 유지) | 지금은 8비트 회색 마스크를 블러로 흉내 → 진짜 반투명 머리카락 | 없음 |
| 크로마키(초록 단색 배경) — **신규** | 없음 | `Backdrop` 에 색 하나로 가능하지만 **컨트롤 추가** | `approvals.md` 확인 대상, 이 지시서에서 만들지 않음 |
| 영상 배경 제거 | 없음(영상은 블러만) | 프레임마다 1024² → 30fps 10초면 300프레임. 온디바이스 즉시 처리 불가 | 별도 판단(미리보기 긴 변 512 + 순차 저장, 또는 GPU 서버) — 이 지시서 범위 밖 |

**주의:** BEN3 alpha는 이미 연속값이다. `MaskEdges.refine`(흐린 경계를 다시 단단하게 만드는 후처리)을 그대로 걸면 **애써 얻은 머리카락이 다시 뭉개진다**. BEN3 경로는 refine 없이·있이 둘 다 재서 비교한다.

## 4. iOS 온디바이스 포팅 검토

### 4.1 크기·메모리
- 1억 1,600만 파라미터 → **FP16 약 232MB**, INT8/W8 로 줄여도 120~150MB대(전부 양자화되지 않으므로 1/4 보다 큼).
- 지금 MobileSAM 이 약 24MB다. **앱 번들에 넣지 않는다.** 첫 사용 때 받기(R2 등) + `BGContinuedProcessingTask`/온디맨드 리소스. 라이선스 1.b.iv(역설계 금지) 때문에도 번들보다 다운로드가 안전하다.
- 활성값: 1024² = 4096 토큰 × 12층 self-attention. M1 Max MLX fp16 allocator peak 1.59GB → **아이폰 1GB 안팎 예상(잠정)**. A13에서 위험.

### 4.2 변환 경로
1. `torch.export` → `coremltools` ML Program, 고정 shape `[1,3,1024,1024]`, 출력 `alpha [1,1,1024,1024]`.
2. 알려진 걸림돌: DINOv3 의 RoPE 가 `tensor_split` 을 써서 CoreML 변환이 실패한다(timm #2594). `chunk(2, -1)` 로 바꿔 export. attention 은 배포 타깃을 iOS 18 ML Program 으로 두면 fused SDPA 로 내려갈 수 있다(시험 필요).
3. 선례: `rinpatch/dinov3-coreml` 의 `convert.py`(torch.export → coremltools, cosine 0.999 미만이면 실패 처리)를 그대로 참고. 필요하면 `.mlpackage` 를 `mlpackage` 로 새로 굽는다(남의 변환본을 쓰지 않는다 — 검증 책임이 우리에게 남는다).
4. 입력 크기 실험: **1024 / 768 / 512**. 512면 토큰 1/4, attention 비용 1/16. 품질 손실은 우리 사진으로 판정.
5. **종횡비**: 원본 코드는 정사각으로 찌그러뜨린다. 세로 3:4 사진에서 왜곡이 마스크 품질에 주는 영향이 크면, 우리 쪽은 **letterbox 패딩 후 마스크를 잘라 쓰는 방식**도 같이 재서 좋은 쪽을 고른다(모델 수정 없이 전후처리로 가능).

### 4.3 실행 설정
- `MLComputeUnits`: ANE 우선 → 실패하거나 빈 마스크면 GPU → CPU. **A13에서 GPU·ANE가 빈 마스크를 낸 전례**가 MobileSAM 에 있다(`MobileSAM.computeUnits` 주석). 기기별로 재서 정한다.
- 벤치: `FilterBench` 에 측정 종류 `ben3` 를 추가해 `-BokkiBench ben3` 로 돌린다(지금 `sam` 과 같은 틀, `#if DEBUG` 안). 결과는 `Documents/bench-result.json` 으로 회수.
- 실패·메모리 경고·백그라운드 전환: **Vision 으로 폴백**. `selectSubject` 가 이미 실패 시 Vision 으로 넘어가는 구조라 그 자리에만 끼우면 된다.

### 4.4 성능 목표 (제안 — 대표 승인 대상)
- 아이폰 18 Pro: 첫 사진 **1.5초 이내**. 1024에서 2초를 넘으면 자동으로 768 → 512로 내린다.
- 아이폰 11 Pro(A13): **3초를 넘으면 BEN3 를 끄고 Vision 유지**. 판정은 기기 이름이 아니라 실측값 표(기기별 1회 측정)로.
- 탭 선택은 계속 MobileSAM 이 답한다(빠르고 인스턴스 단위). BEN3는 사진당 1회.

### 4.5 측정해서 숫자로 보고할 것
변환 성공/실패 · 모델 크기 · 콜드 로드 · 사진당 시간(1024/768/512) · 피크 메모리 · A13·18 Pro 각각 · Vision 대비 머리카락 사이 배경 잔여 비율(우리 사진 10장: 곱슬머리·고양이 털·민들레 홀씨·해파리 촉수·자전거 바퀴살·역광 인물 등).

## 5. 라이선스 체크리스트 (배포 전)

- [ ] `BOKKIFilter/Models/BEN3/NOTICE.md` — MobileSAM 과 같은 형식으로: upstream `PramaLLC/BEN3`(MIT), **DINOv3 License 전문**, S3OD·Intel ISL DPT 고지, 변환 스크립트 출처·날짜, 가중치 SHA-256
- [ ] 앱 내 제3자 라이선스 표시(있으면)에 DINOv3 License 추가
- [ ] 가중치를 R2 에서 받더라도 그것은 「배포」다 → 약관 사본 동봉은 그대로 필요
- [ ] 상용 fusion 모델은 쓰지 않는다. 필요해지면 sales@backgrounderase.com 과 별도 계약(대표 승인 없이 진행 금지)
- [ ] 개인정보: 온디바이스 추론이라 수집 없음 → `PrivacyInfo.xcprivacy` 변화 없음. 다만 **가중치 다운로드**가 생기면 네트워크 사용 문구·release.md 를 손본다

## 6. 할 일 (이 지시서에서 실제로 하는 것)

0. **코드는 아직 바꾸지 않는다.** 이 문서는 검토·측정 준비까지다.
1. `docs/idea.md` 에 「BEN3(공개본) 배경 제거 — 크기 464MB, MIT+ DINOv3 약관, 1단계만 공개」 한 항목 추가.
2. 오프라인 비교 도구를 **저장소 밖**(`/Volumes/BOKKIFilterWork/tmp/ben3-compare/`)에 만든다. Python: 우리 사진 10장에 대해 ① BEN3 공개본 ② `VisionCutout`(스위프트로 PNG 덤프하거나, 같은 사진을 macOS Vision 으로) ③ MobileSAM 마스크를 나란히 PNG 로 떨어뜨린다. 산출물은 가중치·사진을 포함하므로 **저장소에 커밋하지 않는다**.
3. 측정이 끝나면 숫자만 비야에게 회신(모델 크기·시간·메모리·품질 비교). 그 숫자를 보고 대표가 정한다: ① Subject 만 교체 ② `SplitLook`(배경 두 표)까지 ③ 보류.
4. CoreML 변환은 3의 결정 뒤 **별도 지시서**로. 이 문서에서 `.mlpackage` 를 만들지 않는다.

## 7. 하지 말 것

- 가중치(464MB)·변환 산출물·샘플 사진을 이 공개 저장소에 커밋하지 않는다.
- 「MIT」만 근거로 배포하지 않는다(DINOv3 약관 사본 없이).
- 데모·스레드 글의 품질을 앱 문구·스토어 설명에 쓰지 않는다 — 공개본에는 fusion 이 없다. 우리 사진으로 잰 뒤에만 쓴다.
- 새 컨트롤(크로마키 등)을 `approvals.md` 확인 없이 만들지 않는다.
- 실기기 측정 없이 「아이폰에서 1초」 같은 숫자를 문서·문구에 쓰지 않는다.
- 엔진(`CameraLUTKit`)·BOKKI CAM 쪽은 건드리지 않는다.
- `MaskEdges.refine` 을 BEN3 결과에 습관적으로 걸지 않는다(머리카락이 다시 뭉개진다). 비교 측정으로 정한다.

## 8. 참고

- 모델 카드 <https://huggingface.co/PramaLLC/BEN3> (license: mit, 최종 갱신 2026-12-01)
- 코드 <https://github.com/PramaLLC/BEN3>
- DINOv3 License <https://github.com/facebookresearch/dinov3/blob/main/LICENSE.md> (2025-08-19 판)
- 공개본 측정·라이선스 해설 <https://modelsthatrun.dev/models/ben3/> (2026-12-03)
- MLX 포팅·측정 <https://github.com/kikutadev/ben3-mlx>
- ONNX 변환 <https://huggingface.co/Crealika/BEN3-ONNX>, <https://huggingface.co/geek-at/BEN3-ONNX>
- DINOv3 CoreML 선례 <https://huggingface.co/SharpAI/dinov3-vitb16-pretrain-lvd1689m-coreml-FP16-448x448>, <https://huggingface.co/rinpatch/dinov3-coreml>
- RoPE `tensor_split` 변환 실패 <https://github.com/huggingface/pytorch-image-models/issues/2594>
- 우리 코드: `BOKKIFilter/Cutout.swift`(`VisionCutout`·`MaskEdges`), `MobileSAM.swift`, `EditorModel+Cutout.swift`(`selectSubject`·`usableModelMask`), `SplitLook.swift`(`mask(for:context:subject:)`), `CutoutStyle.swift`(배경·테두리), `BackgroundExport.swift`, `docs/architecture.md` 157~160절, `docs/todo.md` 「누끼 Pick(MobileSAM)」 항목

## 처리

- 이 문서는 **검토 + 측정 준비 지시서**다. 6절 0~2까지만 실행하고, 3~4는 회신 뒤 대표 결정.
- 완료하면 `finished_at`·`commit` 을 채우고 `done/` 으로 옮긴다.
- 출처·수치는 2026-12-08 확인 기준이다. 모델 카드의 라이선스 표기와 파일 크기는 바뀔 수 있으니 변환 시점에 다시 확인한다.

## 클로드 코드 회신

- 처리: 완료(6절 0~2, 3의 숫자). 3의 결정과 4(CoreML 변환)는 대표 결정 뒤 별도 지시서
- 시작·끝: 2026-12-09 ~ 2026-12-10 (KST)
- 커밋: `f9a4b69` 작업(`docs/idea.md` 한 항목), 이 문서 이동 커밋
- 바꾼 파일: `docs/idea.md`. 비교 도구·가중치·결과는 저장소 밖 `/Volumes/BOKKIFilterWork/tmp/ben3-compare/`(커밋하지 않음). `.mlpackage`는 만들지 않았다
- 검증: 맥(M5, 메모리 16GB)에서 측정했고 맥 부하가 100~510으로 매우 높았다. 실기기 측정은 하지 않았다
- 사진: 저장소 `store/source` 10장(사람 6, 탁상 2, 풍경 2). 반려동물 없음, 사진 앱 사진 안 씀
- 모델: 464,534,494바이트(fp32, 파라미터 116,097,990, SHA-256이 HF와 같음)
- 시간(MPS, fp32, 첫 장 뒤 중앙값): 1024는 1.88초, 768은 0.78초, 512는 0.28초. CPU 1024는 부하 때문에 실측이 부풀었다(이미지당 CPU 시간 약 24초)
- 메모리: 1024 MPS에서 프로세스 최대 927MB, MPS 드라이버 2.5GB
- 비교 시간: Vision 0.01~0.05초/장, MobileSAM 0.3~0.7초/장
- 품질(IoU 0.5 기준):
  - 사람 6장: 셋이 0.93~0.99로 거의 같고 차이는 가장자리뿐이다
  - 머리카락 역광(src-02): BEN3는 깔끔하고 날카로운 경계에 가는 가닥 일부를 남긴다. Vision은 배경 섞인 흐린 띠가 생기고, MobileSAM은 계단 모양이다
  - 반투명 머리카락: BEN3 마스크는 거의 이진이라 반투명 픽셀 비율이 Vision보다 낮다(0.2~0.7% 대 0.7~1.4%)
  - 탁상 2장: BEN3만 물건을 모두 잡았다. Vision은 노트·꽃병을 놓쳤다
  - 풍경 2장: Vision은 아무것도 찾지 못했고, BEN3는 흩어진 부분 마스크라 셋 모두 쓸 수 없다
  - 입력 크기: 768은 사람에서 1024 대비 IoU 0.987 이상이다
- 라이선스:
  - MIT는 README·모델 카드 메타데이터에만 있고, 두 저장소 모두 LICENSE 파일이 없다
  - DINOv3 인코더 가중치가 `ben3.pth` 안에 들어 있어 DINOv3 License(2025-08-19)가 붙는다: 사본 동봉, 역설계 금지, 무역 통제
- 남은 것·확인 필요:
  - 대표 결정(① Subject만 교체 ② SplitLook까지 ③ 보류)
  - 변환 때 transformers는 5 미만으로 고정한다(5.27은 체크포인트를 못 읽는다)
  - 맥 Vision 마스크가 Float32라 앱의 `.L8` 변환이 nil을 냈다. 맥 Catalyst에서만 문제일 수 있다
  - 아직 보지 않은 것: 레터박스 패딩, `MaskEdges.refine` 적용
