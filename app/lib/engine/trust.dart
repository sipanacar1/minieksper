// Servis Güven Skoru — Python referansı: cost_engine/trust.py
// Kalem sapması AI'ın fiyat aralığına göre; aralığın %25 dışı = tam sapma (d = 1).
// Model belirsizliği aralığı genişletmez, sadece kalemin ağırlığını düşürür.
import 'dart:math' as math;

final double tolerans = math.log(1.25);
const double emaAlpha = 0.1;
const int minDosya = 10;

double _round(double x, int n) {
  final p = math.pow(10, n);
  return (x * p).round() / p;
}

Map<String, num> kalemSapmasi(double eksperTl, double alt, double ust) {
  alt = math.max(alt, 1.0);
  ust = math.max(ust, 1.0);
  if (ust < alt) {
    final t = alt;
    alt = ust;
    ust = t;
  }
  final e = math.max(eksperTl, 1.0);
  final w = tolerans;
  if (e > ust) return {'d': math.log(e / ust) / w, 'yon': 1};
  if (e < alt) return {'d': math.log(alt / e) / w, 'yon': -1};
  return {'d': 0.0, 'yon': 0};
}

/// kalemler: [{eksper_tl, alt, ust, agirlik}]
Map<String, dynamic> dosyaSkoru(List<Map<String, dynamic>> kalemler) {
  var topW = 0.0, topWd = 0.0;
  final detay = <Map<String, dynamic>>[];
  for (final k in kalemler) {
    final s = kalemSapmasi((k['eksper_tl'] as num).toDouble(), (k['alt'] as num).toDouble(), (k['ust'] as num).toDouble());
    final w = math.max(((k['agirlik'] ?? 1.0) as num).toDouble(), 0.0);
    final d = s['d']!.toDouble();
    topW += w;
    topWd += w * math.min(d, 1.0);
    final bayrak = d == 0 ? 'yesil' : (d < 0.5 ? 'sari' : 'kirmizi');
    detay.add({...s, 'agirlik': w, 'bayrak': bayrak});
  }
  final skor = topW == 0 ? 100.0 : 100.0 * (1.0 - topWd / topW);
  final yonler = detay.map((d) => d['yon'] as int).where((y) => y != 0).toList();
  return {
    'skor': _round(skor, 2),
    'kalemler': detay,
    'egilim': yonler.isEmpty ? 0.0 : yonler.reduce((a, b) => a + b) / yonler.length,
  };
}

Map<String, dynamic> genelSkor(List<double> skorlar, {double alpha = emaAlpha}) {
  if (skorlar.isEmpty) return {'skor': null, 'dosya_sayisi': 0, 'yeterli': false};
  var ema = skorlar.first;
  for (final s in skorlar.skip(1)) {
    ema = alpha * s + (1 - alpha) * ema;
  }
  return {'skor': _round(ema, 2), 'dosya_sayisi': skorlar.length, 'yeterli': skorlar.length >= minDosya};
}

Map<String, double?> havuzZ(Map<String, double> ortalamalar) {
  final vals = ortalamalar.values.toList();
  if (vals.length < 2) return {for (final k in ortalamalar.keys) k: null};
  final mu = vals.reduce((a, b) => a + b) / vals.length;
  final sd = math.sqrt(vals.map((x) => (x - mu) * (x - mu)).reduce((a, b) => a + b) / (vals.length - 1));
  if (sd == 0) return {for (final k in ortalamalar.keys) k: 0.0};
  return {for (final e in ortalamalar.entries) e.key: _round((e.value - mu) / sd, 3)};
}
