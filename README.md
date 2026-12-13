# MiniEksper

**On-device vehicle damage assessment for insurance adjusters**  
Graduation project (CSE492, Yeditepe University): *Visual Anomaly Detection on Edge Devices: A Vehicle Damage Assessment System*

MiniEksper is an offline Android app. An insurance adjuster takes photos of a damaged car; the app finds the damage at the pixel (mask) level, classifies it, and produces a sourced repair-cost range in TRY. The adjuster's contracted repair shop enters its quote **before** seeing the AI estimate. The app then compares the two and builds a **service trust score**, so that inflated or inconsistent quotes can be prioritised for review.

Everything runs on the phone: no server and no internet connection.

| Login | Assessment report | Detections | Service trust panel |
|---|---|---|---|
| ![](docs/screenshots/01_giris.png) | ![](docs/screenshots/05_eksper_rapor.png) | ![](docs/screenshots/06_tespitler_alt_parca.png) | ![](docs/screenshots/10_admin_servis_paneli.png) |

## Highlights

- **Instance segmentation (YOLOv8x-seg)** with 5 damage classes: broken light, missing part, surface damage (scratch/dent), puncture and broken glass. The model was trained on VehiDE and CarDD. Near-duplicate images were found with perceptual hashing (pHash) and kept out of the test split, so there is no train/test leakage.
- **Edge deployment:** the model was exported to LiteRT/TFLite **INT8** (287 MB → 73 MB, 3.9× smaller). Inference takes about 1.2 s per photo on a mid-range Android phone, and a warm-up at start-up removes the slow first inference.
- **Cost engine:** the engine turns mask area and shape into a severity, picks a repair action (touch-up, paint, PDR, body work, plastic repair, part replacement and others), and prices parts, labour and paint from a database in which every row carries a source and confidence label. When repair would cost at least as much as replacement, replacement is suggested. Model uncertainty widens the reported range.
- **Same engine in two languages:** the Python reference implementation and the Dart implementation in the app are checked against shared test vectors.
- **Service trust score:** each line's deviation from the AI range is measured with a log ratio (±25 % tolerance) and weighted by model confidence. Each file gets a 0–100 score; per-service scores are aggregated with an EMA and compared across services with a z-score.
- **Adjuster in the loop:** the adjuster can delete false detections, choose scratch or dent, override severity, and mark a missing part as a sub-part or the whole panel.

## Repository layout

```
app/           Flutter (Dart) Android app: screens, on-device detector, cost engine, trust score
cost_engine/   Python reference implementation of the cost engine and trust score, with pytest tests
training/      Colab scripts: dataset preparation, YOLOv8x-seg training, evaluation and LiteRT export
docs/          Screenshots
```

## Results (VehiDE official test split, 2,322 images)

| Metric | Value |
|---|---|
| Mask mAP50 | 0.577 |
| Box mAP50 | 0.610 |
| CarDD held-out set, mAP50 | 0.848 |
| INT8 model size | 73 MB |
| On-device inference (POCO X4 Pro 5G) | ~1.2 s / image |

## Running

```bash
# Python reference engine and tests
cd cost_engine && pytest

# Flutter app (Android)
cd app && flutter pub get && flutter test && flutter run
```

The trained model weights are not included in the repository because of their size. Place the exported `.tflite` file under `app/assets/models/`.

## Limitations

- The price database was compiled by hand from public Turkish spare-part and labour price sources; it has not been calibrated against real repair invoices.
- The repair shops and demo accounts in the app are fictional sample data. The trust score is a decision-support and review-prioritisation tool, not a basis for penalties.

---

*Türkçe özet:* MiniEksper, sigorta eksperleri için internetsiz çalışan bir Android uygulamasıdır. Araç fotoğrafındaki hasarı telefonda maske düzeyinde tespit eder, kaynaklı fiyat verisiyle onarım maliyeti aralığı çıkarır ve anlaşmalı servisin teklifini bu tahminle karşılaştırarak bir servis güven skoru üretir.
