# =====================================================================
# HÜCRE 05 — Telefon testi için modelin HİÇ GÖRMEDİĞİ fotoğraflar
# ---------------------------------------------------------------------
# VehiDE resmi TEST setinden (eğitimde/val'de yok) sınıf başına 4 fotoğraf +
# CarDD test'ten 4 fotoğraf seçer. Tüm zip'i açmaz, sadece seçilenleri okur.
# Çıktı: Drive/bitirme_projesi/telefon_test.zip (~10 MB) + etiket özeti.
# GPU gerekmez. Süre: ~1-2 dk.
# =====================================================================
import os, zipfile, random, json
from google.colab import drive
drive.mount('/content/drive')

PROJECT = '/content/drive/MyDrive/bitirme_projesi'
NAMES = ['broken_light', 'lost_parts', 'surface_damage', 'punctured', 'broken_glass']
TR = {'broken_light': 'kirik_far', 'lost_parts': 'eksik_parca', 'surface_damage': 'yuzey_hasari',
      'punctured': 'delinme', 'broken_glass': 'kirik_cam'}
random.seed(7)

z = zipfile.ZipFile(f'{PROJECT}/datasets/vehide_seg5.zip')
names = set(z.namelist())

def poly_area(pts):
    xs, ys = pts[0::2], pts[1::2]
    return abs(sum(xs[i] * ys[i - 1] - xs[i - 1] * ys[i] for i in range(len(xs)))) / 2

def adaylar(split):
    out = []
    for n in names:
        if n.startswith(f'{split}/labels/') and n.endswith('.txt'):
            satirlar = [l.split() for l in z.read(n).decode().splitlines() if l.strip()]
            if not satirlar:
                continue
            ins = [(int(s[0]), poly_area([float(v) for v in s[1:]])) for s in satirlar]
            stem = os.path.splitext(os.path.basename(n))[0]
            img = next((f'{split}/images/{stem}{e}' for e in ('.jpg', '.jpeg', '.png', '.JPG')
                        if f'{split}/images/{stem}{e}' in names), None)
            if img:
                out.append((img, ins))
    return out

secim, ozet = [], {}
test = adaylar('test')
for c, ad in enumerate(NAMES):
    # Bu sınıftan belirgin (alanı >= %2) bir hasar içeren, en fazla 4 tespitli fotoğraflar
    havuz = [(img, ins) for img, ins in test
             if len(ins) <= 4 and any(k == c and a >= 0.02 for k, a in ins) and img not in [s[0] for s in secim]]
    for img, ins in random.sample(havuz, min(4, len(havuz))):
        secim.append((img, ins, f'vehide_{TR[ad]}'))

cardd = adaylar('cardd_test')
for img, ins in random.sample(cardd, min(4, len(cardd))):
    secim.append((img, ins, 'cardd'))

OUT = f'{PROJECT}/telefon_test.zip'
with zipfile.ZipFile(OUT, 'w') as oz:
    for i, (img, ins, etiket) in enumerate(secim, 1):
        ad = f'test_{i:02d}_{etiket}{os.path.splitext(img)[1].lower()}'
        oz.writestr(ad, z.read(img))
        ozet[ad] = {'kaynak': img, 'gercek_etiketler': [NAMES[k] for k, _ in ins],
                    'alan_orani': [round(a, 3) for _, a in ins]}
    oz.writestr('gercek_etiketler.json', json.dumps(ozet, indent=2, ensure_ascii=False))

print(json.dumps(ozet, indent=2, ensure_ascii=False))
print(f'\n✅ {len(secim)} fotoğraf → {OUT} ({os.path.getsize(OUT) / 1e6:.1f} MB)')
print('➡️  Bu zip\'i Drive\'dan indirip Downloads klasörüne koy.')
