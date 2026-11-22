# App Store 문구 (en-US) — 2026-11-22 이야기형 소개로 고쳐 App Store Connect에 올림

18개 언어 번역은 `store/l10n/<로케일>.json`(subtitle·promotionalText·description·keywords)이다. `python3 Scripts/testflight/listing_upload.py`가 심사 준비 중인 버전의 모든 로케일에 올린다(`--dry-run`으로 먼저 본다). 가격은 건드리지 않는다. 스크린샷은 `Scripts/store_shots.py`(캡처 → `store/shots-v2/<로케일>/`)와 `Scripts/testflight/screenshots_upload.py <로케일>`로, 미리보기 영상은 `preview_upload.py`로 18개 언어에 올렸다(2026-11-23). iPad 스크린샷(`STORE_CANVAS=2064x2752`, `--type APP_IPAD_PRO_3GEN_129`)과 iPhone Duo 스크린샷(`--type APP_IPHONE_DUO`)도 18개 언어에 있다.

규칙: 영어만, 가격 숫자 금지, "accurate/official/lab-grade" 금지. 글자 수 한도는 괄호 안.

## Name (30)
BOKKI Filter

## Subtitle (30)
City looks for photos & video

## Promotional Text (170)
I kept shooting photos that felt like something was missing, so I built the filters myself. A year of hands-on know-how, in 53 city looks for photos and video.

## Description (4000)
I love taking photos. And every time, something felt missing.

The color was never quite what I saw. The filters I tried looked the same on every picture. So I stopped looking for the perfect filter and built my own.

A year of development and a lot of know-how from real shooting went into BOKKI Filter. Drag the line across the sample photo and see the before and after: it is the look I always wanted, ready for the photos you already have.

PICK A LOOK AND SEE IT AT ONCE
• Swipe through the looks and watch your own photo change live, with a before/after line you can drag.
• Set how strong each look is, and keep faces natural: skin tones are protected.

A WHOLE DAY IN ONE GO
• Choose an album, or one day, like last Saturday's trip, and filter every photo and video taken that day together.
• Match colors so shots taken in different light end up with one feel. Results go into a new album next to the originals.

A LOOK FOR EVERY CITY
• 53 looks named after cities and countries, from Seoul and Jeju to Paris, Tokyo and New York.
• Travelled somewhere? Pick the look made for that place and bring home the feeling of it.
• Many looks are calculated for each picture, not stored as a fixed table.

PHOTOS AND VIDEO
• Video gets the same looks, with hardware encoding for fast exports, even in 4K.
• Photos keep their format, bit depth, HDR and metadata. Sizes start at "Same as source".

MAKE IT YOURS
• Tune contrast, warmth, tint, shadows and highlights, and keep the result as your own look.
• Add light and film effects: light trails, sun rays, lens flare, glitter, bokeh, prism, glow, haze, light leaks, dust and scratches, even a date stamp.

THE FILTER MARKET
• Share a look you made and use looks other people made.
• Earn points when people like or get your looks, and spend them on more looks. No sign-in: an anonymous account is made only when you first use the market. Report and block are on every look.

Photos and videos are filtered on your device. Only what you share to the Filter Market leaves it.

Try every feature free for 7 days. After that, previews stay free, a single photo saves with a small watermark, and a one-time unlock keeps everything else. No subscription.

## Keywords (100)
filter,photo,video,LUT,film,look,color,grade,batch,HDR,camera,preset,edit,travel,city,cinematic

## Support URL
https://bokkiyaw.com/support/filter/

## Marketing URL
https://bokkiyaw.com/products/filter/

## Privacy Policy URL
https://bokkiyaw.com/privacy/filter/

## 스크린샷 (순서, 제목 / 부제)
가격이 보이는 구매 화면은 넣지 않는다(나라마다 가격이 다름). 영상에 룩이 걸린 장면은 시뮬레이터에서 찍을 수 없어(재생기가 합성을 그리지 않음) 실기기 캡처로 바꿀 때까지 사진 장면을 쓴다.
1. 53 city looks / for the photos and videos you have — Paris
2. Before and after, side by side / drag the line — 전후 비교
3. A whole album in one go / results in a new album — 앨범 선택
4. One feel across the set / exposure and white balance matched — Match colors
5. Every city has its own light / Seoul, Jeju, Tokyo, Paris and more — Jeju
6. Make any look your own / contrast, warmth, tint, shadows, highlights — Tokyo 조정
7. Same as source, by default / or smaller, when you want it — 내보내기 옵션
추가할 장면(실기기 캡처 뒤)은 docs/todo.md 5.4.

## 미리보기 영상 (iPhone 6.9", 886×1920, 30초 이내)
사진 구간(룩 넘기기) + 전후 비교 세로선 + 앨범 선택.
