#!/usr/bin/env python3
"""Adds the in-app purchase names and descriptions in every App Store language (name <= 30, description <= 45 characters)."""
import os, sys
sys.path.insert(0, os.path.dirname(__file__))
import asc
for l in open(os.path.join(os.path.dirname(__file__), '..', 'testflight.env')):
    l = l.strip()
    if '=' in l and not l.startswith('#'):
        k, v = l.split('=', 1); os.environ.setdefault(k, v.strip('"'))
T = {  # locale: (trial name, trial text, unlock name, unlock text)
 "ko": ("7일 체험", "BOKKI Filter를 7일 동안 무료로 써 보세요.", "BOKKI Filter 잠금 해제", "필터를 적용한 사진·영상을 계속 저장하고 공유하세요."),
 "ja": ("7日間トライアル", "BOKKI Filterを7日間無料でお試しください。", "BOKKI Filter アンロック", "フィルターをかけた写真や動画をずっと保存・共有できます。"),
 "zh-Hans": ("7天试用", "免费试用 BOKKI Filter 7天。", "BOKKI Filter 解锁", "永久保存并分享加了滤镜的照片和视频。"),
 "zh-Hant": ("7天試用", "免費試用 BOKKI Filter 7天。", "BOKKI Filter 解鎖", "永久儲存並分享加了濾鏡的照片和影片。"),
 "fr-FR": ("Essai de 7 jours", "Essayez BOKKI Filter gratuitement 7 jours.", "BOKKI Filter Débloqué", "Enregistrez et partagez vos photos et vidéos."),
 "de-DE": ("7 Tage testen", "BOKKI Filter 7 Tage kostenlos testen.", "BOKKI Filter freischalten", "Gefilterte Fotos und Videos dauerhaft nutzen."),
 "es-ES": ("Prueba de 7 días", "Prueba BOKKI Filter gratis durante 7 días.", "Desbloquear BOKKI Filter", "Guarda y comparte tus fotos y vídeos siempre."),
 "it": ("Prova di 7 giorni", "Prova BOKKI Filter gratis per 7 giorni.", "Sblocca BOKKI Filter", "Salva e condividi foto e video per sempre."),
 "pt-BR": ("Teste de 7 dias", "Experimente o BOKKI Filter por 7 dias.", "Desbloquear BOKKI Filter", "Salve e compartilhe fotos e vídeos sempre."),
 "ru": ("Пробный период 7 дней", "Пробуйте BOKKI Filter бесплатно 7 дней.", "Разблокировка BOKKI Filter", "Сохраняйте и делитесь фото и видео навсегда."),
 "ar-SA": ("تجربة لمدة 7 أيام", "جرّب BOKKI Filter مجانًا لمدة 7 أيام.", "فتح BOKKI Filter", "احفظ وشارك صورك وفيديوهاتك للأبد."),
 "hi": ("7 दिन का ट्रायल", "BOKKI Filter को 7 दिन मुफ़्त आज़माएँ।", "BOKKI Filter अनलॉक", "फ़ोटो और वीडियो हमेशा सेव और शेयर करें।"),
 "id": ("Uji coba 7 hari", "Coba BOKKI Filter gratis selama 7 hari.", "Buka BOKKI Filter", "Simpan dan bagikan foto dan video selamanya."),
 "ms": ("Percubaan 7 hari", "Cuba BOKKI Filter percuma selama 7 hari.", "Buka kunci BOKKI Filter", "Simpan dan kongsi foto dan video selamanya."),
 "th": ("ทดลองใช้ 7 วัน", "ลองใช้ BOKKI Filter ฟรี 7 วัน", "ปลดล็อก BOKKI Filter", "บันทึกและแชร์ภาพและวิดีโอได้ตลอดไป"),
 "tr": ("7 günlük deneme", "BOKKI Filter'ı 7 gün ücretsiz deneyin.", "BOKKI Filter Kilidi", "Fotoğraf ve videoları süresiz kaydedin."),
 "vi": ("Dùng thử 7 ngày", "Dùng thử BOKKI Filter miễn phí 7 ngày.", "Mở khóa BOKKI Filter", "Lưu và chia sẻ ảnh, video mãi mãi."),
}
dry = "--dry-run" in sys.argv
c, iaps = asc.api("GET", "/v1/apps/6835251448/inAppPurchasesV2?limit=10")
for iap in iaps["data"]:
    trial = iap["attributes"]["productId"].endswith("trial7")
    c, ex = asc.api("GET", f"/v2/inAppPurchases/{iap['id']}/inAppPurchaseLocalizations?limit=50")
    have = {x["attributes"]["locale"] for x in ex["data"]}
    for loc, t in T.items():
        name, desc = (t[0], t[1]) if trial else (t[2], t[3])
        assert len(name) <= 30 and len(desc) <= 45, (loc, name, desc)
        if loc in have:
            continue
        print(("would add " if dry else "add "), iap["attributes"]["productId"], loc)
        if dry:
            continue
        c, d = asc.api("POST", "/v1/inAppPurchaseLocalizations", {"data": {"type": "inAppPurchaseLocalizations",
            "attributes": {"locale": loc, "name": name, "description": desc},
            "relationships": {"inAppPurchaseV2": {"data": {"type": "inAppPurchases", "id": iap["id"]}}}}})
        if c >= 300:
            asc.fail(f"{loc}: {c} {asc.describe_error(d)}")
