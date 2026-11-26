# App Store 문구 (en-US) — 2026-11-22 이야기형 소개, 2026-11-26 1.0.1에서 기능 설명을 자세히 고쳐 App Store Connect에 올림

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

The color was never quite what I saw, and the filters I tried looked the same on every picture. So I stopped looking for the perfect filter and built my own. A year of development and a lot of real shooting went into BOKKI Filter.

PICK A LOOK AND SEE IT AT ONCE
• Swipe through 53 looks and watch your own photo or video change live.
• Drag the before/after line anywhere across the picture, or touch and hold to see the original.
• Set how strong each look is. Skin tones are protected, so faces stay natural.
• Heart the looks you love and find them again in Favorites.
• Graphs show what a look does to your picture. Tap the arrow by the tools to fold them away for a bigger view.

A LOOK FOR EVERY CITY
• Looks named after cities and countries, from Seoul and Jeju to Paris, Tokyo and New York.
• Back from a trip? Pick the look made for that place and bring the feeling home.
• Many looks are calculated for each picture, not stored as a fixed table.

A WHOLE DAY IN ONE GO
• Choose an album, or one day like last Saturday's trip, and filter every photo and video from it together.
• Swipe between them while you work; the tool row shows where you are, like 1 / 12.
• Match colors so shots taken in different light end up with one feel.
• Results go into a new album next to your originals. If something can't be saved, you are told how many and why.

PHOTOS, RAW AND VIDEO
• Photos keep their format, bit depth, HDR and metadata. Size always starts at "Same as source".
• RAW (DNG) photos are developed on your device, with a RAW slider to bring flat light back to life.
• Video gets the same looks with fast hardware encoding, including 4K, and keeps its sound, timing and HDR.

MAKE IT YOURS (PRO)
• Color editor: contrast, warmth, tint, shadows, highlights and more, plus finishing touches like vignette and bloom. Keep the result as your own look.
• Light effects: light trails, sun rays, lens flare, glitter, bokeh, prism, glow, haze, light leaks, dust and scratches, and a date stamp.
• Blur: nine kinds for photos, from soft bokeh to motion and zoom. On video, blur the background while people stay sharp.
• Cut-out: tap a subject, draw a loop or paint to select part of a picture, then give that part and the background their own looks or blur.
• Projects: save your work and pick it up again later.

THE FILTER MARKET
• Share a look you made, shown with a before/after photo, and get looks other people made.
• Earn points when people like or get your looks, and spend them on more looks. Ask to have a favorite look registered under your name.
• No sign-in: an anonymous account is made only when you first use the market. Report and block are on every look and profile.

PRIVATE BY DESIGN
Photos and videos are filtered on your device. Only what you share to the Filter Market leaves it.

TRY IT FREE
Try every feature free for 7 days. After that, previews stay free, a single photo saves with a small watermark, and a one-time unlock keeps everything else. No subscription. Have a code? Tap Redeem Code on the purchase screen.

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
