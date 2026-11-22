#!/usr/bin/env python3
"""Store screenshots: a caption (headline + subtitle in the locale's language) over a simulator capture, on the app's soft
gradient. The output folder is an argument: keep it on the external drive.

  python3 Scripts/store_shots.py <sources.json> <out dir> [locale ...]

sources.json: {"story": "path.png" or ["path.png", [x0, y0, x1, y1]] (a crop), ...} in the order the shots should appear (keys as in
store/l10n/captions-<locale>.json). Canvas 1290x2796 (App Store iPhone 6.9").
"""
import json, os, sys
from PIL import Image, ImageDraw, ImageFont, ImageFilter

# STORE_CANVAS=2064x2752 makes iPad 13" shots (everything scales with the width); the default is iPhone 6.9".
W, H = (int(v) for v in os.environ.get("STORE_CANVAS", "1290x2796").split("x"))
K = W / 1290
HERE = os.path.dirname(os.path.abspath(__file__))
L10N = os.path.join(HERE, "..", "store", "l10n")
INK, FADED = (40, 52, 92), (110, 118, 140)
SF = "/System/Library/Fonts/SFNS.ttf"
FONTS = {  # script -> (path, bold index or variation)
    "latin": (SF, "Heavy"),
    "ko": ("/System/Library/Fonts/AppleSDGothicNeo.ttc", 6),
    "cjk": ("/Library/Fonts/Arial Unicode.ttf", None),
    "th": ("/Library/Fonts/Arial Unicode.ttf", None),
    "ar": ("/Library/Fonts/Arial Unicode.ttf", None),
    "hi": ("/System/Library/Fonts/Supplemental/Devanagari Sangam MN.ttc", 1),
}
SCRIPT = {"ko": "ko", "ja": "cjk", "zh-Hans": "cjk", "zh-Hant": "cjk", "th": "th", "ar-SA": "ar", "hi": "hi"}
CJK = {"ja", "zh-Hans", "zh-Hant", "ko"}


def font(locale, size, bold):
    path, extra = FONTS[SCRIPT.get(locale, "latin")]
    f = ImageFont.truetype(path, size, layout_engine=ImageFont.Layout.RAQM)
    try:
        if path == SF:
            f.set_variation_by_name("Heavy" if bold else "Regular")
        elif bold and isinstance(extra, int):
            f = ImageFont.truetype(path, size, index=extra, layout_engine=ImageFont.Layout.RAQM)
    except Exception:
        pass
    return f


def wrap(draw, text, fnt, width, locale):
    """Lines no wider than `width`; CJK and Thai break anywhere, the others at spaces."""
    tokens = list(text) if (locale in CJK or locale == "th") else text.split(" ")
    glue = "" if (locale in CJK or locale == "th") else " "
    lines, line = [], ""
    for t in tokens:
        trial = (line + glue + t) if line else t
        if draw.textlength(trial, font=fnt, direction="rtl" if locale == "ar-SA" else None) <= width or not line:
            line = trial
        else:
            lines.append(line)
            line = t
    if line:
        lines.append(line)
    return lines


def background():
    img = Image.new("RGB", (W, H))
    px = img.load()
    top, mid, bot = (234, 244, 255), (255, 240, 246), (255, 248, 226)
    for y in range(H):
        t = y / (H - 1)
        a, b, u = (top, mid, t * 2) if t < 0.5 else (mid, bot, (t - 0.5) * 2)
        c = tuple(int(a[i] + (b[i] - a[i]) * u) for i in range(3))
        for x in range(W):
            px[x, y] = c
    return img


def compose(locale, source, caption, out):
    img = background()
    d = ImageDraw.Draw(img)
    rtl = locale == "ar-SA"
    head, sub = caption
    hf, sf = font(locale, int((96 if locale not in CJK else 104) * K), True), font(locale, int((54 if locale not in CJK else 58) * K), False)
    y = int(150 * K)
    for text, fnt, colour, gap in ((head, hf, INK, 24), (sub, sf, FADED, 0)):
        for line in wrap(d, text, fnt, W - int(160 * K), locale):
            kw = {"direction": "rtl"} if rtl else {}
            wdt = d.textlength(line, font=fnt, **kw)
            d.text(((W - wdt) / 2, y), line, font=fnt, fill=colour, **kw)
            y += int(fnt.size * 1.22)
        y += gap + 20
    crop = None
    if isinstance(source, list):
        source, crop = source
    shot = Image.open(source).convert("RGB")
    if crop:
        shot = shot.crop(tuple(crop))
    top = max(y + int(40 * K), int(600 * K)) if K == 1 else y + int(40 * K)
    width = min(int(1000 * K), int((H - top - 90 * K) * shot.width / shot.height))
    shot = shot.resize((width, int(shot.height * width / shot.width)), Image.LANCZOS)
    mask = Image.new("L", shot.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, shot.width, shot.height), radius=int(96 * K), fill=255)
    shadow = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle(((W - width) // 2, top + int(24 * K), (W + width) // 2, top + int(24 * K) + shot.height), radius=int(96 * K), fill=(40, 52, 92, 70))
    img = Image.alpha_composite(img.convert("RGBA"), shadow.filter(ImageFilter.GaussianBlur(int(36 * K)))).convert("RGB")
    img.paste(shot, ((W - width) // 2, top), mask)
    img.save(out, "PNG", optimize=True)


def main():
    sources = json.load(open(sys.argv[1]))
    out = sys.argv[2]
    locales = sys.argv[3:] or sorted(f[9:-5] for f in os.listdir(L10N) if f.startswith("captions-"))
    for locale in locales:
        captions = json.load(open(os.path.join(L10N, f"captions-{locale}.json"), encoding="utf-8"))
        folder = os.path.join(out, locale)
        os.makedirs(folder, exist_ok=True)
        for n, (key, path) in enumerate(sources.items(), 1):
            compose(locale, path, captions[key], os.path.join(folder, f"{n:02d}-{key}.png"))
        print("done", locale)


if __name__ == "__main__":
    main()
