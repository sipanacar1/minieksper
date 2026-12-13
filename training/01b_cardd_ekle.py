# =====================================================================
# HÜCRE 01b — CarDD'yi veri setine ekle (HÜCRE 01'den SONRA, 02'den ÖNCE)
# ---------------------------------------------------------------------
# CarDD (USTC, 2023): yüksek çözünürlüklü, maske etiketli araç hasarı veri seti.
# Hugging Face aynası (mouen5/CarDD) CarDD'nin 2.816 görüntülük eğitim kısmını
# FiftyOne formatında içeriyor; maskeler zlib-sıkıştırılmış numpy dizisi.
#
# Sınıf eşleştirme (bizim 5 sınıfa):
#   dent, scratch, crack -> 2 surface_damage   (en zayıf sınıfımızı güçlendirir)
#   glass shatter        -> 4 broken_glass
#   lamp broken          -> 0 broken_light
#   tire flat            -> KARŞILIĞI YOK -> bu sınıfı içeren görüntüler atılır
#                           (etiketsiz bırakılırsa model lastik hasarını
#                            "arka plan" diye öğrenir)
#
# CarDD sadece train/val'e eklenir. Ana TEST seti VehiDE resmi 0Val olarak kalır
# (önceki sonuçlarla karşılaştırma için). CarDD'nin %10'u ayrıca "cardd_test"
# olarak ayrılır -> modelin farklı kaynaktan gelen görüntülerde nasıl çalıştığını
# raporlamak için (domain genellemesi).
# Süre: ~15-25 dk
# =====================================================================
!pip install -q huggingface_hub imagehash opencv-python-headless

import os, io, json, glob, zlib, base64, random, shutil, zipfile, time
from collections import Counter
import numpy as np, cv2
from PIL import Image
import imagehash
from huggingface_hub import snapshot_download
from google.colab import drive
drive.mount('/content/drive', force_remount=True)

PROJECT   = '/content/drive/MyDrive/bitirme_projesi'
DRIVE_ZIP = f'{PROJECT}/datasets/vehide_seg5.zip'
LOCAL_DS  = '/content/vehide_seg5'
NAMES = ['broken_light', 'lost_parts', 'surface_damage', 'punctured', 'broken_glass']
MAP = {'dent': 2, 'scratch': 2, 'crack': 2, 'glass shatter': 4, 'lamp broken': 0}
DROP = {'tire flat'}

# --- VehiDE veri seti yerelde yoksa zip'ten aç ---
if not os.path.exists(f'{LOCAL_DS}/data.yaml'):
    shutil.copy2(DRIVE_ZIP, '/content/tmp.zip')
    with zipfile.ZipFile('/content/tmp.zip') as z:
        z.extractall(LOCAL_DS)
    os.remove('/content/tmp.zip')
assert not glob.glob(f'{LOCAL_DS}/train/images/cardd_*'), 'CarDD zaten eklenmiş!'

# --- İndir ---
t0 = time.time()
root = snapshot_download('mouen5/CarDD', repo_type='dataset', local_dir='/content/cardd_raw')
with open(f'{root}/samples.json') as f:
    samples = json.load(f)['samples']
print(f'CarDD örnek: {len(samples)}  ({time.time() - t0:.0f} sn)')

def decode_mask(m):
    raw = base64.b64decode(m['$binary']['base64'])
    return np.load(io.BytesIO(zlib.decompress(raw)))

def mask_to_polys(mask, bbox):
    """FiftyOne: bbox=[x,y,w,h] (göreli, sol-üst), mask bbox içinde. -> normalize polygonlar"""
    bx, by, bw, bh = bbox
    mh, mw = mask.shape[:2]
    m = (mask > 0).astype(np.uint8)
    cnts, _ = cv2.findContours(m, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
    polys = []
    for c in cnts:
        if cv2.contourArea(c) < 9:
            continue
        c = cv2.approxPolyDP(c, 1.0, True).reshape(-1, 2)
        if len(c) < 3:
            continue
        xs = np.clip(bx + (c[:, 0] + 0.5) / mw * bw, 0, 1)
        ys = np.clip(by + (c[:, 1] + 0.5) / mh * bh, 0, 1)
        polys.append(list(zip(xs, ys)))
    return polys

# --- Test kopyası kontrolü için VehiDE test pHash'leri ---
test_hashes = []
for p in glob.glob(f'{LOCAL_DS}/test/images/*'):
    with Image.open(p) as im:
        test_hashes.append(imagehash.phash(im.convert('RGB')))

stats, inst = Counter(), Counter()
recs = []
for s in samples:
    labels = {d['label'] for d in (s.get('segmentations') or {}).get('detections', [])}
    if labels & DROP:
        stats['tire_flat_iceren_atildi'] += 1
        continue
    src = os.path.join(root, s['filepath'])
    try:
        with Image.open(src) as im:
            im.verify()
        with Image.open(src) as im:
            h = imagehash.phash(im.convert('RGB'))
    except Exception:
        stats['bozuk'] += 1
        continue
    if any(h - th <= 4 for th in test_hashes):
        stats['vehide_test_kopyasi_atildi'] += 1
        continue
    lines = []
    for d in s['segmentations']['detections']:
        if d['label'] not in MAP or 'mask' not in d:
            stats[f'atlanan:{d["label"]}'] += 1
            continue
        for poly in mask_to_polys(decode_mask(d['mask']), d['bounding_box']):
            lines.append(f'{MAP[d["label"]]} ' + ' '.join(f'{x:.6f} {y:.6f}' for x, y in poly))
            inst[NAMES[MAP[d['label']]]] += 1
    if lines:
        recs.append({'src': src, 'name': 'cardd_' + os.path.basename(src), 'lines': lines})
    else:
        stats['etiketsiz'] += 1

random.seed(42)
random.shuffle(recs)
n = len(recs)
n_test, n_val = int(0.10 * n), int(0.10 * n)
splits = {'cardd_test': recs[:n_test], 'val': recs[n_test:n_test + n_val], 'train': recs[n_test + n_val:]}
for sp, rs in splits.items():
    os.makedirs(f'{LOCAL_DS}/{sp}/images', exist_ok=True)
    os.makedirs(f'{LOCAL_DS}/{sp}/labels', exist_ok=True)
    for r in rs:
        shutil.copy2(r['src'], f'{LOCAL_DS}/{sp}/images/{r["name"]}')
        with open(f'{LOCAL_DS}/{sp}/labels/{os.path.splitext(r["name"])[0]}.txt', 'w') as f:
            f.write('\n'.join(r['lines']))

with open(f'{LOCAL_DS}/data.yaml', 'w') as f:
    f.write(f"path: {LOCAL_DS}\ntrain: train/images\nval: val/images\ntest: test/images\n"
            f"nc: {len(NAMES)}\nnames: {NAMES}\n")
with open(f'{LOCAL_DS}/data_cardd_test.yaml', 'w') as f:
    f.write(f"path: {LOCAL_DS}\ntrain: train/images\nval: cardd_test/images\n"
            f"nc: {len(NAMES)}\nnames: {NAMES}\n")

summary = {'cardd_eklenen': {sp: len(rs) for sp, rs in splits.items()},
           'cardd_instance': dict(inst), 'atlananlar': dict(stats)}
print(json.dumps(summary, indent=2, ensure_ascii=False))
with open(f'{PROJECT}/results/cardd_ekleme_ozeti.json', 'w') as f:
    json.dump(summary, f, indent=2, ensure_ascii=False)

# --- Zip'i güncelle (Hücre 02 bunu kullanır) ---
t0 = time.time()
shutil.make_archive('/content/vehide_seg5', 'zip', LOCAL_DS)
shutil.copy2('/content/vehide_seg5.zip', DRIVE_ZIP)
os.remove('/content/vehide_seg5.zip')
print(f'✅ VehiDE + CarDD zip Drive\'a yazıldı ({time.time() - t0:.0f} sn). Şimdi HÜCRE 02.')
