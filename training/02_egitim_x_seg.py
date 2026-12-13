# =====================================================================
# HÜCRE 02 — YOLOv8x-seg eğitimi (5 sınıf, polygon maskeli VehiDE)
# ---------------------------------------------------------------------
# - Runtime: GPU (L4 veya A100). T4'te çok yavaş olur.
# - Bağlantı koparsa: Runtime'a yeniden bağlan ve BU HÜCREYİ TEKRAR ÇALIŞTIR.
#   Drive'daki last.pt bulunursa eğitim kaldığı epoch'tan devam eder.
# - Veri seti Drive'daki zip'ten yerel diske (/content) açılır: Drive'dan
#   doğrudan okumak önceki eğitimlerde çok yavaştı (0.2 MB/s uyarısı).
# - Her epoch sonunda last.pt / best.pt Drive'a yazılır; eğitim bitmese bile
#   best.pt kullanılabilir.
# =====================================================================
!pip install -q ultralytics

import os, shutil, zipfile, time, torch
from google.colab import drive
drive.mount('/content/drive', force_remount=True)

PROJECT   = '/content/drive/MyDrive/bitirme_projesi'
DRIVE_ZIP = f'{PROJECT}/datasets/vehide_seg5.zip'
LOCAL_DS  = '/content/vehide_seg5'
RUN_DIR   = f'{PROJECT}/results/x_seg_5cls'
LAST      = f'{RUN_DIR}/weights/last.pt'

assert torch.cuda.is_available(), 'GPU yok! Runtime > Change runtime type > L4/A100 seç'
p = torch.cuda.get_device_properties(0)
print(f'GPU: {p.name}  VRAM: {p.total_memory / 1e9:.1f} GB')

# --- Veri setini yerel diske aç (yoksa) ---
if not os.path.exists(f'{LOCAL_DS}/data.yaml'):
    assert os.path.exists(DRIVE_ZIP), 'Önce HÜCRE 01 çalıştırılmalı (zip yok)'
    t0 = time.time()
    shutil.copy2(DRIVE_ZIP, '/content/vehide_seg5.zip')
    with zipfile.ZipFile('/content/vehide_seg5.zip') as z:
        z.extractall(LOCAL_DS)
    os.remove('/content/vehide_seg5.zip')
    print(f'Veri yerel diske açıldı ({time.time() - t0:.0f} sn)')
for sp in ['train', 'val', 'test']:
    print(f'  {sp}: {len(os.listdir(f"{LOCAL_DS}/{sp}/images"))} görüntü')

from ultralytics import YOLO

if os.path.exists(LAST):
    print(f'🔁 Kaldığı yerden devam: {LAST}')
    model = YOLO(LAST)
    model.train(resume=True)
else:
    print('🚀 Yeni eğitim: YOLOv8x-seg (COCO ön-eğitimli)')
    model = YOLO('yolov8x-seg.pt')
    model.train(
        data=f'{LOCAL_DS}/data.yaml',
        imgsz=640,
        epochs=80,
        patience=15,          # 15 epoch iyileşme yoksa durur
        batch=-1,             # GPU belleğine göre otomatik (~%60 kullanım)
        workers=8,
        optimizer='AdamW',
        lr0=0.001,
        cos_lr=True,
        warmup_epochs=3,
        # Augmentation: gerçek eksper fotoğrafına uygun olanlar
        mosaic=1.0,
        close_mosaic=10,
        copy_paste=0.2,       # hasarı başka araca yapıştır (maskeyle anlamlı)
        mixup=0.05,
        erasing=0.0,          # hasarı silebileceği için kapalı
        flipud=0.0,           # baş aşağı araç fotoğrafı gerçekçi değil
        fliplr=0.5,
        degrees=10,
        scale=0.5,
        translate=0.1,
        hsv_h=0.015, hsv_s=0.6, hsv_v=0.4,
        project=f'{PROJECT}/results',
        name='x_seg_5cls',
        exist_ok=True,
        save_period=5,
        plots=True,
        verbose=True,
        seed=42,
    )

print('✅ EĞİTİM BİTTİ')
print(f'En iyi model: {RUN_DIR}/weights/best.pt')
print('➡️  results.csv son satırları ve konsoldaki son değerlendirme tablosunu Claude\'a gönder.')
