// Maske → {oran, uzama, doluluk}. Python referansı: engine.mask_features
import 'dart:math' as math;

class MaskFeatures {
  final double oran, uzama, doluluk;
  const MaskFeatures(this.oran, this.uzama, this.doluluk);
}

/// [mask]: satır satır olasılık değerleri (eklentiden gelen `List<List<double>>`).
/// [esik]: piksel "hasar" sayılma eşiği.
/// [gecerli]: maskenin fotoğrafa karşılık gelen bölgesi (letterbox dolgusu hariç),
///            maske koordinatlarında [x0, y0, x1, y1]. null → tüm maske.
MaskFeatures maskFeatures(List<List<double>> mask, {double esik = 0.5, List<int>? gecerli}) {
  final h = mask.length;
  if (h == 0) return const MaskFeatures(0, 1, 1);
  final w = mask[0].length;
  final x0 = gecerli?[0] ?? 0, y0 = gecerli?[1] ?? 0;
  final x1 = gecerli?[2] ?? w, y1 = gecerli?[3] ?? h;
  final xs = <int>[], ys = <int>[];
  for (var y = y0; y < y1; y++) {
    final row = mask[y];
    for (var x = x0; x < x1; x++) {
      if (row[x] > esik) {
        xs.add(x);
        ys.add(y);
      }
    }
  }
  final n = xs.length;
  final alan = ((x1 - x0) * (y1 - y0)).toDouble();
  if (n == 0) return const MaskFeatures(0, 1, 1);
  final oran = n / alan;
  if (n < 3) return MaskFeatures(oran, 1, 1);
  final mx = xs.reduce((a, b) => a + b) / n, my = ys.reduce((a, b) => a + b) / n;
  var sxx = 0.0, syy = 0.0, sxy = 0.0;
  for (var i = 0; i < n; i++) {
    final dx = xs[i] - mx, dy = ys[i] - my;
    sxx += dx * dx;
    syy += dy * dy;
    sxy += dx * dy;
  }
  sxx /= n;
  syy /= n;
  sxy /= n;
  final tr = sxx + syy, det = sxx * syy - sxy * sxy;
  final disc = math.sqrt(math.max(tr * tr / 4 - det, 0.0));
  final l1 = tr / 2 + disc, l2 = math.max(tr / 2 - disc, 1e-9);
  final uzama = math.sqrt(l1 / l2);
  final theta = 0.5 * math.atan2(2 * sxy, sxx - syy);
  final c = math.cos(theta), s = math.sin(theta);
  var umin = double.infinity, umax = -double.infinity, vmin = double.infinity, vmax = -double.infinity;
  for (var i = 0; i < n; i++) {
    final dx = xs[i] - mx, dy = ys[i] - my;
    final u = dx * c + dy * s, v = -dx * s + dy * c;
    umin = math.min(umin, u);
    umax = math.max(umax, u);
    vmin = math.min(vmin, v);
    vmax = math.max(vmax, v);
  }
  final rect = (umax - umin + 1) * (vmax - vmin + 1);
  return MaskFeatures(oran, uzama, math.min(1.0, n / rect));
}

/// Kutu (detection yedek modu) için yaklaşık özellik: oran = kutu alanı / görüntü alanı.
MaskFeatures boxFeatures(double nw, double nh) {
  final uz = nw > nh ? nw / math.max(nh, 1e-6) : nh / math.max(nw, 1e-6);
  return MaskFeatures(nw * nh, uz, 1.0);
}
