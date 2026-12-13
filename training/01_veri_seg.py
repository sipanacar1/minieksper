# =====================================================================
# HÜCRE 01 — VehiDE → YOLO-seg (5 sınıf) veri hazırlığı
# ---------------------------------------------------------------------
# Ne yapar:
#   1) VehiDE'yi Kaggle'dan indirir
#   2) VIA polygon etiketlerini (all_x / all_y) YOLO-seg formatına çevirir
#      (önceki çalışmada polygonlar bbox'a indirilmişti; şimdi maske korunuyor)
#   3) Resmi ayrımı kullanır: 0Val -> TEST (dokunulmaz), 0Train -> train/val (%90/%10)
#   4) pHash ile kopya/çok benzer görüntüleri bulur, aynı kümeyi tek split'e koyar
#      (test ile kopyası olan train görüntülerini atar -> sızıntı yok)
#   5) Bozuk görüntüleri eler
#   6) Hazır veri setini Drive'a TEK ZIP olarak kaydeder (binlerce küçük dosya
#      yerine tek dosya: hızlı ve bağlantı kopsa bile kalıcı)
# Süre: ~20-30 dk (indirme + dönüştürme + pHash + zip)
# Bu hücre BİR KEZ çalıştırılır. Hücre 02 zip'i Drive'dan açıp eğitir.
# =====================================================================
!pip install -q ultralytics kaggle imagehash

import os, json, glob, random, shutil, zipfile, time
from collections import Counter, defaultdict
import numpy as np
from PIL import Image
import imagehash
from google.colab import drive

drive.mount('/content/drive', force_remount=True)

PROJECT  = '/content/drive/MyDrive/bitirme_projesi'
RAW      = '/content/vehide_raw'
LOCAL_DS = '/content/vehide_seg5'                 # eğitim bu yerel klasörden yapılacak
DRIVE_ZIP = f'{PROJECT}/datasets/vehide_seg5.zip'  # kalıcı kopya
os.makedirs(f'{PROJECT}/datasets', exist_ok=True)
os.makedirs(f'{PROJECT}/results', exist_ok=True)

# ---------------------------------------------------------------------
# 1) Kaggle indirme
#    Token: Kaggle > Settings > API > Create New Token. Koda yazılmaz;
#    Colab'da ortam değişkeni (veya Colab Secrets) olarak verilir.
# ---------------------------------------------------------------------
KAGGLE_TOKEN = os.environ.get('KAGGLE_API_TOKEN', '')
assert KAGGLE_TOKEN, 'KAGGLE_API_TOKEN ortam değişkenini ayarlayın'
os.makedirs(os.path.expanduser('~/.kaggle'), exist_ok=True)
with open(os.path.expanduser('~/.kaggle/access_token'), 'w') as f:
    f.write(KAGGLE_TOKEN)
os.chmod(os.path.expanduser('~/.kaggle/access_token'), 0o600)
os.environ['KAGGLE_API_TOKEN'] = KAGGLE_TOKEN

if not glob.glob(f'{RAW}/**/0Train_via_annos.json', recursive=True):
    import subprocess
    subprocess.run(['kaggle', 'datasets', 'download', '-d',
                    'hendrichscullen/vehide-dataset-automatic-vehicle-damage-detection',
                    '-p', RAW, '--unzip'], check=True)

def find_file(name):
    hits = glob.glob(f'{RAW}/**/{name}', recursive=True)
    assert hits, f'{name} bulunamadı'
    return hits[0]

TRAIN_JSON = find_file('0Train_via_annos.json')
VAL_JSON   = find_file('0Val_via_annos.json')

# Görüntü klasörlerini dosya adından bul (iç içe image/image, validation/validation olabilir)
name_to_path = {}
for p in glob.glob(f'{RAW}/**/*', recursive=True):
    if p.lower().endswith(('.jpg', '.jpeg', '.png')):
        name_to_path.setdefault(os.path.basename(p), p)
print(f'Bulunan görüntü dosyası: {len(name_to_path)}')

# ---------------------------------------------------------------------
# 2) Sınıf haritası (5 sınıf) — maliyet motorundaki sırayla aynı
# ---------------------------------------------------------------------
CLASS_MAP = {
    'be_den': 0,        # broken_light  (kırık far/stop)
    'mat_bo_phan': 1,   # lost_parts    (kopmuş/kayıp parça)
    'mop_lom': 2,       # dent    -> surface_damage
    'rach': 2,          # torn    -> surface_damage
    'tray_son': 2,      # scratch -> surface_damage
    'thung': 3,         # punctured     (delinme)
    'vo_kinh': 4,       # broken_glass  (kırık cam)
}
NAMES = ['broken_light', 'lost_parts', 'surface_damage', 'punctured', 'broken_glass']
ORIG_NAMES = Counter()   # tez için orijinal (birleştirme öncesi) sınıf sayıları

def poly_area(xs, ys):
    xs, ys = np.asarray(xs, float), np.asarray(ys, float)
    return 0.5 * abs(np.dot(xs, np.roll(ys, 1)) - np.dot(ys, np.roll(xs, 1)))

stats = Counter()

def convert(json_path, origin):
    """origin: 'train' (0Train) veya 'test' (0Val). Dönüş: kayıt listesi."""
    with open(json_path) as f:
        data = json.load(f)
    records = []
    for key, entry in data.items():
        fname = entry.get('name', key)
        src = name_to_path.get(fname)
        if src is None:
            stats['eksik_goruntu'] += 1
            continue
        try:
            with Image.open(src) as im:
                im.verify()
            with Image.open(src) as im:
                im.load()
                W, H = im.size
        except Exception:
            stats['bozuk_goruntu'] += 1
            continue
        lines = []
        for r in entry.get('regions', []):
            cls_name = r.get('class', '')
            xs, ys = r.get('all_x', []), r.get('all_y', [])
            if cls_name not in CLASS_MAP:
                stats[f'bilinmeyen_sinif:{cls_name}'] += 1
                continue
            if len(xs) < 3 or len(xs) != len(ys):
                stats['az_noktali_polygon'] += 1
                continue
            xs = np.clip(np.asarray(xs, float), 0, W - 1)
            ys = np.clip(np.asarray(ys, float), 0, H - 1)
            if poly_area(xs, ys) < 16:          # 4x4 pikselden küçük -> gürültü
                stats['cok_kucuk_polygon'] += 1
                continue
            ORIG_NAMES[cls_name] += 1
            coords = ' '.join(f'{x / W:.6f} {y / H:.6f}' for x, y in zip(xs, ys))
            lines.append(f'{CLASS_MAP[cls_name]} {coords}')
        if not lines:
            stats['etiketsiz_goruntu'] += 1
            continue
        records.append({'name': fname, 'src': src, 'lines': lines, 'origin': origin})
    return records

t0 = time.time()
recs = convert(TRAIN_JSON, 'train') + convert(VAL_JSON, 'test')
print(f'Dönüştürülen görüntü: {len(recs)}  ({time.time() - t0:.0f} sn)')
print('Atlananlar:', dict(stats))

# ---------------------------------------------------------------------
# 3) pHash ile kopya kümeleri (Hamming <= 4)
# ---------------------------------------------------------------------
t0 = time.time()
hashes = np.zeros(len(recs), dtype=np.uint64)
for i, r in enumerate(recs):
    with Image.open(r['src']) as im:
        h = imagehash.phash(im.convert('RGB'))
    hashes[i] = np.uint64(int(str(h), 16))
print(f'pHash: {time.time() - t0:.0f} sn')

parent = list(range(len(recs)))
def find(a):
    while parent[a] != a:
        parent[a] = parent[parent[a]]
        a = parent[a]
    return a
def union(a, b):
    ra, rb = find(a), find(b)
    if ra != rb:
        parent[rb] = ra

# Bit sayımı tablosu ile vektörel Hamming mesafesi
POP8 = np.array([bin(i).count('1') for i in range(256)], dtype=np.uint8)
def popcount64(x):
    b = x.view(np.uint8).reshape(-1, 8)
    return POP8[b].sum(axis=1)

CH = 512
n = len(recs)
for s in range(0, n, CH):
    block = hashes[s:s + CH]
    for j, h in enumerate(block):
        i = s + j
        if i + 1 >= n:
            continue
        d = popcount64(np.bitwise_xor(hashes[i + 1:], h))
        for k in np.nonzero(d <= 4)[0]:
            union(i, i + 1 + int(k))

groups = defaultdict(list)
for i in range(n):
    groups[find(i)].append(i)
dup_groups = [g for g in groups.values() if len(g) > 1]
print(f'Kopya/çok benzer küme sayısı: {len(dup_groups)}  '
      f'(kümelerdeki görüntü: {sum(len(g) for g in dup_groups)})')

# ---------------------------------------------------------------------
# 4) Split: test = resmi 0Val; test ile aynı kümedeki train görüntüleri atılır;
#    kalan train kümeleri bütün olarak %90 train / %10 val'e dağıtılır
# ---------------------------------------------------------------------
random.seed(42)
split_of = {}
dropped_leak = 0
train_groups = []
for g in groups.values():
    origins = {recs[i]['origin'] for i in g}
    if 'test' in origins:
        for i in g:
            if recs[i]['origin'] == 'test':
                split_of[i] = 'test'
            else:
                dropped_leak += 1          # test'in kopyası -> eğitimden çıkar
    else:
        train_groups.append(g)
random.shuffle(train_groups)
n_train_imgs = sum(len(g) for g in train_groups)
val_target, val_count = int(0.10 * n_train_imgs), 0
for g in train_groups:
    sp = 'val' if val_count < val_target else 'train'
    if sp == 'val':
        val_count += len(g)
    for i in g:
        split_of[i] = sp
print(f'Test kopyası olduğu için eğitimden çıkarılan: {dropped_leak}')

# ---------------------------------------------------------------------
# 5) Yerel veri seti yaz
# ---------------------------------------------------------------------
if os.path.exists(LOCAL_DS):
    shutil.rmtree(LOCAL_DS)
inst = {sp: Counter() for sp in ['train', 'val', 'test']}
img_cnt = Counter()
for i, sp in split_of.items():
    r = recs[i]
    os.makedirs(f'{LOCAL_DS}/{sp}/images', exist_ok=True)
    os.makedirs(f'{LOCAL_DS}/{sp}/labels', exist_ok=True)
    shutil.copy2(r['src'], f'{LOCAL_DS}/{sp}/images/{r["name"]}')
    stem = os.path.splitext(r['name'])[0]
    with open(f'{LOCAL_DS}/{sp}/labels/{stem}.txt', 'w') as f:
        f.write('\n'.join(r['lines']))
    img_cnt[sp] += 1
    for ln in r['lines']:
        inst[sp][NAMES[int(ln.split()[0])]] += 1

with open(f'{LOCAL_DS}/data.yaml', 'w') as f:
    f.write(f"path: {LOCAL_DS}\ntrain: train/images\nval: val/images\ntest: test/images\n"
            f"nc: {len(NAMES)}\nnames: {NAMES}\n")

summary = {
    'goruntu': dict(img_cnt),
    'instance': {sp: dict(c) for sp, c in inst.items()},
    'orijinal_sinif_instance': dict(ORIG_NAMES),
    'atlananlar': dict(stats),
    'kopya_kume_sayisi': len(dup_groups),
    'test_kopyasi_diye_cikarilan_train': dropped_leak,
    'not': 'Test = resmi 0Val ayrımı. Kopyalar pHash Hamming<=4 ile kümelendi.',
}
print(json.dumps(summary, indent=2, ensure_ascii=False))
with open(f'{PROJECT}/results/vehide_seg5_veri_ozeti.json', 'w') as f:
    json.dump(summary, f, indent=2, ensure_ascii=False)

# ---------------------------------------------------------------------
# 6) Drive'a tek zip
# ---------------------------------------------------------------------
t0 = time.time()
tmp_zip = '/content/vehide_seg5.zip'
shutil.make_archive('/content/vehide_seg5', 'zip', LOCAL_DS)
shutil.copy2(tmp_zip, DRIVE_ZIP)
print(f'✅ Zip Drive\'a kaydedildi: {DRIVE_ZIP}  '
      f'({os.path.getsize(DRIVE_ZIP) / 1e9:.2f} GB, {time.time() - t0:.0f} sn)')
print('➡️  Şimdi HÜCRE 02 (eğitim) çalıştırılabilir. Yukarıdaki özet JSON çıktısını Claude\'a gönder.')
