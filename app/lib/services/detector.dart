import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show AssetManifest, rootBundle;

import 'package:ultralytics_yolo/ultralytics_yolo.dart';

import '../engine/mask_features.dart';
import '../models.dart';
import 'storage.dart';

/// Cihaz üstü hasar tespiti (TFLite). Segmentasyon modeli varsa maske alanı,
/// yoksa (yedek detection modeli) kutu alanı kullanılır.
class HasarDedektoru {
  // Model dosyaları assets/models/ altında. Seg modeli hazır olunca SEG_MODEL dolu olur.
  static const String segModel = 'assets/models/hasar_seg.tflite';
  static const String detModel = 'assets/models/hasar_det.tflite';
  static const List<String> siniflar = ['broken_light', 'lost_parts', 'surface_damage', 'punctured', 'broken_glass'];

  YOLO? _yolo;
  bool segmentasyon = true;
  int? yuklemeMs;
  int? isitmaMs; // ilk (ısıtma) çıkarımının süresi
  String? hata;
  Future<bool>? _yukleme;

  /// Modeli bir kez yükler; aynı anda gelen çağrılar aynı yüklemeyi bekler.
  Future<bool> yukle() {
    _yukleme ??= _yukle().then((ok) {
      if (!ok) _yukleme = null; // başarısızsa sonra tekrar denensin
      return ok;
    });
    return _yukleme!;
  }

  Future<bool> _yukle() async {
    final sw = Stopwatch()..start();
    for (final aday in [(segModel, YOLOTask.segment, true), (detModel, YOLOTask.detect, false)]) {
      try {
        // Not: YOLO.checkModelExists Android'de flutter_assets/ önekine bakmadığı için
        // Flutter asset'lerini "yok" sanıyor; varlığı Flutter'ın asset listesinden kontrol ediyoruz.
        if (!await _assetVar(aday.$1)) continue;
        final y = YOLO(modelPath: aday.$1, task: aday.$2);
        if (await y.loadModel()) {
          segmentasyon = aday.$3;
          yuklemeMs = sw.elapsedMilliseconds;
          // Isıtma: telefonda ilk çıkarım 4–8 s sürüyordu. Gri bir görüntüyle bir kez çalıştırıyoruz,
          // böylece eksperin ilk fotoğrafı da ~1 s'de analiz ediliyor.
          final s2 = Stopwatch()..start();
          try {
            await y.predict(await _griResim(), confidenceThreshold: 0.9);
          } catch (_) {}
          isitmaMs = s2.elapsedMilliseconds;
          _yolo = y;
          return true;
        }
      } catch (e) {
        hata = '$e';
      }
    }
    hata ??= 'Model dosyası bulunamadı (assets/models/).';
    return false;
  }

  static Future<Uint8List> _griResim() async {
    final r = ui.PictureRecorder();
    ui.Canvas(r).drawColor(const ui.Color(0xFF808080), ui.BlendMode.src);
    final img = await r.endRecording().toImage(320, 320);
    final b = await img.toByteData(format: ui.ImageByteFormat.png);
    return b!.buffer.asUint8List();
  }

  static Future<bool> _assetVar(String yol) async {
    try {
      final m = await AssetManifest.loadFromAssetBundle(rootBundle);
      return m.listAssets().contains(yol);
    } catch (_) {
      return false;
    }
  }

  String _sinifAdi(dynamic raw) {
    final s = '$raw';
    if (siniflar.contains(s)) return s;
    final i = int.tryParse(s);
    if (i != null && i >= 0 && i < siniflar.length) return siniflar[i];
    return 'surface_damage';
  }

  /// Fotoğrafı analiz et → tespitler, süre, maske görseli yolu.
  Future<({List<Tespit> tespitler, int sureMs, String? maskeYol})> analiz(File foto, {double esik = 0.25}) async {
    if (!await yukle()) throw Exception(hata);
    final Uint8List bytes = await foto.readAsBytes();
    final sw = Stopwatch()..start();
    final res = await _yolo!.predict(bytes, confidenceThreshold: esik, iouThreshold: 0.5);
    final sure = sw.elapsedMilliseconds;

    final boxes = (res['boxes'] as List? ?? []).map((b) => Map<String, dynamic>.from(b as Map)).toList();
    final masks = (res['masks'] as List?) ?? [];
    final tespitler = <Tespit>[];
    for (var i = 0; i < boxes.length; i++) {
      final b = boxes[i];
      double d(String k) => ((b[k] ?? 0) as num).toDouble();
      final kutu = [d('x1_norm'), d('y1_norm'), d('x2_norm'), d('y2_norm')];
      MaskFeatures f;
      if (segmentasyon && i < masks.length && masks[i] is List && (masks[i] as List).isNotEmpty) {
        final m = (masks[i] as List).map((r) => (r as List).map((v) => (v as num).toDouble()).toList()).toList();
        f = maskFeatures(m);
      } else {
        f = boxFeatures((kutu[2] - kutu[0]).abs(), (kutu[3] - kutu[1]).abs());
      }
      tespitler.add(Tespit(
        sinif: _sinifAdi(b['className'] ?? b['class']),
        guven: d('confidence'),
        oran: f.oran,
        uzama: f.uzama,
        doluluk: segmentasyon ? f.doluluk : null,
        kutu: kutu,
      ));
    }
    String? maskeYol;
    final png = res['maskPng'];
    if (png is Uint8List && png.isNotEmpty) {
      final dir = await Depo.medyaKlasoru();
      final f = File('${dir.path}/maske_${DateTime.now().microsecondsSinceEpoch}.png');
      await f.writeAsBytes(png);
      maskeYol = f.path;
    }
    return (tespitler: tespitler, sureMs: sure, maskeYol: maskeYol);
  }
}
