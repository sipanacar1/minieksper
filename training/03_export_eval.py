# =====================================================================
# HÜCRE 03 — Test değerlendirmesi + LiteRT (.tflite) export (FP32 / INT8)
# ---------------------------------------------------------------------
# Eğitim bittikten (veya durdurulduktan) sonra çalıştır. Runtime: GPU.
# 1) best.pt → VehiDE resmi TEST seti: kutu + maske mAP, sınıf bazında P/R/AP50
# 2) best.pt → CarDD ayrı test (farklı kaynaktan genelleme)
# 3) LiteRT FP32 ve INT8 export (INT8 kalibrasyonu val setinden).
#    Ultralytics 8.4.83+ 'tflite' yerine 'litert' kullanıyor; LiteRT'de FP16 export YOK
#    (GPU delegate FP32 modeli zaten yarı hassasiyette çalıştırır).
# 4) Aynı 400 görüntülük test alt kümesinde .pt / FP32 / INT8 karşılaştırması
#    (TFLite değerlendirmesi CPU'da yavaş olduğu için alt küme)
# 5) Model dosyalarını Drive/models'a kopyalar, tüm sonuçları JSON'a yazar
# Süre: ~45-90 dk
# NOT: Eski detection modelleri rastgele bölünmüş veriyle eğitildi; o modellerin
# eğitim seti bu yeni test setindeki görüntülerin çoğunu içeriyor. Bu yüzden eski
# modelleri bu test setinde değerlendirmek ADİL DEĞİL, yapılmıyor.
# =====================================================================
!pip install -q -U "ultralytics[export-litert]"

import os, glob, json, shutil, zipfile, random, time
from google.colab import drive
drive.mount('/content/drive', force_remount=True)

PROJECT   = '/content/drive/MyDrive/bitirme_projesi'
DRIVE_ZIP = f'{PROJECT}/datasets/vehide_seg5.zip'
LOCAL_DS  = '/content/vehide_seg5'
RUN_DIR   = f'{PROJECT}/results/x_seg_5cls'
BEST      = f'{RUN_DIR}/weights/best.pt'
OUT       = f'{PROJECT}/results/x_seg_5cls_degerlendirme'
MODELS    = f'{PROJECT}/models'
os.makedirs(OUT, exist_ok=True); os.makedirs(MODELS, exist_ok=True)
NAMES = ['broken_light', 'lost_parts', 'surface_damage', 'punctured', 'broken_glass']

if not os.path.exists(f'{LOCAL_DS}/data.yaml'):
    shutil.copy2(DRIVE_ZIP, '/content/tmp.zip')
    with zipfile.ZipFile('/content/tmp.zip') as z:
        z.extractall(LOCAL_DS)
    os.remove('/content/tmp.zip')

from ultralytics import YOLO
assert os.path.exists(BEST), f'best.pt yok: {BEST}'
model = YOLO(BEST)

def ozet(m):
    def per_class(x):
        # ap50[i] sırası ap_class_index'e göre (sette olmayan sınıflar atlanır)
        return {NAMES[int(c)]: {'P': round(float(x.p[i]), 4), 'R': round(float(x.r[i]), 4),
                                'AP50': round(float(x.ap50[i]), 4), 'AP50-95': round(float(x.ap[i]), 4)}
                for i, c in enumerate(m.box.ap_class_index)}
    return {
        'kutu':  {'mAP50': round(float(m.box.map50), 4), 'mAP50-95': round(float(m.box.map), 4),
                  'P': round(float(m.box.mp), 4), 'R': round(float(m.box.mr), 4), 'sinif': per_class(m.box)},
        'maske': {'mAP50': round(float(m.seg.map50), 4), 'mAP50-95': round(float(m.seg.map), 4),
                  'P': round(float(m.seg.mp), 4), 'R': round(float(m.seg.mr), 4), 'sinif': per_class(m.seg)},
        'hiz_ms': {k: round(v, 2) for k, v in m.speed.items()},
    }

sonuc = {}

# --- 1) VehiDE resmi test ---
t0 = time.time()
m = model.val(data=f'{LOCAL_DS}/data.yaml', split='test', imgsz=640, batch=16, plots=True,
              project=OUT, name='test_vehide', exist_ok=True)
sonuc['test_vehide_pt'] = ozet(m)
print(f'VehiDE test: {time.time() - t0:.0f} sn')

# --- 2) CarDD ayrı test ---
if os.path.exists(f'{LOCAL_DS}/data_cardd_test.yaml'):
    m = model.val(data=f'{LOCAL_DS}/data_cardd_test.yaml', split='val', imgsz=640, batch=16, plots=True,
                  project=OUT, name='test_cardd', exist_ok=True)
    sonuc['test_cardd_pt'] = ozet(m)

# --- 3) Export ---
t0 = time.time()
fp32 = model.export(format='litert', imgsz=640)
print(f'FP32 export: {time.time() - t0:.0f} sn ->', fp32)
t0 = time.time()
int8 = model.export(format='litert', imgsz=640, quantize=8, data=f'{LOCAL_DS}/data.yaml', fraction=0.1)
print(f'INT8 export: {time.time() - t0:.0f} sn ->', int8)
# Hemen Drive/models'a kopyala (sonraki adımlar hata verse bile modeller kaybolmasın)
shutil.copy2(fp32, f'{MODELS}/hasar_seg_fp32.tflite')
shutil.copy2(int8, f'{MODELS}/hasar_seg_int8.tflite')
print('Kopyalandı:', MODELS)

# --- 4) 400 görüntülük alt küme karşılaştırması ---
SUB = '/content/test_subset'
if not os.path.exists(f'{SUB}/data.yaml'):
    imgs = sorted(glob.glob(f'{LOCAL_DS}/test/images/*'))
    random.seed(0)
    imgs = random.sample(imgs, min(400, len(imgs)))
    for d in ['images', 'labels']:
        os.makedirs(f'{SUB}/test/{d}', exist_ok=True)
    for p in imgs:
        stem = os.path.splitext(os.path.basename(p))[0]
        shutil.copy2(p, f'{SUB}/test/images/')
        shutil.copy2(f'{LOCAL_DS}/test/labels/{stem}.txt', f'{SUB}/test/labels/')
    with open(f'{SUB}/data.yaml', 'w') as f:
        f.write(f"path: {SUB}\ntrain: test/images\nval: test/images\ntest: test/images\nnc: 5\nnames: {NAMES}\n")

for ad, yol in [('pt', BEST), ('litert_fp32', fp32), ('litert_int8', int8)]:
    t0 = time.time()
    mm = YOLO(yol, task='segment')
    m = mm.val(data=f'{SUB}/data.yaml', split='test', imgsz=640, batch=1, plots=False,
               project=OUT, name=f'alt_{ad}', exist_ok=True)
    sonuc[f'altkume400_{ad}'] = ozet(m)
    print(f'{ad}: maske mAP50={m.seg.map50:.4f} kutu mAP50={m.box.map50:.4f} ({time.time() - t0:.0f} sn)')

# --- 5) Boyutlar + kopyalama ---
def mb(p): return round(os.path.getsize(p) / 1e6, 1)
sonuc['boyut_mb'] = {'pt': mb(BEST), 'litert_fp32': mb(fp32), 'litert_int8': mb(int8)}

# Uygulamadaki maliyet motoru için sınıf güvenilirliği (maske AP50, VehiDE test)
sonuc['model_guvenilirligi_onerisi'] = {k: v['AP50'] for k, v in sonuc['test_vehide_pt']['maske']['sinif'].items()}

with open(f'{OUT}/sonuclar.json', 'w') as f:
    json.dump(sonuc, f, indent=2, ensure_ascii=False)
print(json.dumps({k: v for k, v in sonuc.items() if not k.startswith('altkume')}, indent=2, ensure_ascii=False))
print('Alt küme:', {k: (v['maske']['mAP50'], v['kutu']['mAP50']) for k, v in sonuc.items() if k.startswith('altkume')})
print(f'\n✅ Modeller: {MODELS}/hasar_seg_fp32.tflite ve hasar_seg_int8.tflite')
print(f'✅ Sonuçlar: {OUT}/sonuclar.json  → bu dosyayı ve yukarıdaki çıktıyı Claude\'a gönder.')
