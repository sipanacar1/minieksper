// Dart motoru = Python referans motoru mu? (test_vectors.json Python'dan üretilir)
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hasar_asistani/engine/cost_engine.dart';
import 'package:hasar_asistani/engine/trust.dart';

void main() {
  final db = jsonDecode(File('assets/cost_db_v3.json').readAsStringSync()) as Map<String, dynamic>;
  final vec = jsonDecode(File('test/test_vectors.json').readAsStringSync()) as Map<String, dynamic>;
  final eng = CostEngine(db);

  for (final s in (vec['maliyet'] as List).cast<Map<String, dynamic>>()) {
    test('maliyet: ${s['ad']}', () {
      final got = eng.assess(
          Map<String, dynamic>.from(s['arac']), (s['kalemler'] as List).map((e) => Map<String, dynamic>.from(e)).toList());
      final exp = s['beklenen'] as Map<String, dynamic>;
      expect(got['toplam_kdv_dahil'], exp['toplam_kdv_dahil']);
      expect(got['toplam_genis_kdv_dahil'], exp['toplam_genis_kdv_dahil']);
      expect(got['bayraklar'], exp['bayraklar']);
      expect(got['uyarilar'], exp['uyarilar']);
      final gk = got['kalemler'] as List, ek = exp['kalemler'] as List;
      expect(gk.length, ek.length);
      for (var i = 0; i < gk.length; i++) {
        final g = gk[i] as Map, e = ek[i] as Map;
        for (final key in [
          'parca', 'islem', 'islem_ad', 'siddet', 'siddet_kaynagi', 'alt_tip', 'belirleyici_sinif', 'siniflar', 'alternatifler',
          'iscilik', 'parca_bedeli', 'boya', 'toplam', 'toplam_genis', 'fiyat_guveni', 'fiyat_kaynagi', 'notlar'
        ]) {
          expect(g[key], e[key], reason: '${s['ad']} kalem $i alan $key');
        }
        if (e['oran'] != null) expect((g['oran'] as num).toDouble(), closeTo((e['oran'] as num).toDouble(), 1e-4));
        if (e['model_guvenilirligi'] != null) {
          expect((g['model_guvenilirligi'] as num).toDouble(), closeTo((e['model_guvenilirligi'] as num).toDouble(), 1e-3));
        }
      }
    });
  }

  test('güven: kalem sapması', () {
    for (final c in (vec['kalem_sapmasi'] as List).cast<Map<String, dynamic>>()) {
      final got = kalemSapmasi((c['eksper_tl'] as num).toDouble(), (c['alt'] as num).toDouble(), (c['ust'] as num).toDouble());
      expect(got['d']!.toDouble(), closeTo((c['beklenen']['d'] as num).toDouble(), 1e-9));
      expect(got['yon'], c['beklenen']['yon']);
    }
  });

  test('güven: dosya ve genel skor', () {
    final ds = vec['dosya_skoru'];
    final got = dosyaSkoru((ds['girdi'] as List).map((e) => Map<String, dynamic>.from(e)).toList());
    expect(got['skor'], closeTo((ds['beklenen']['skor'] as num).toDouble(), 1e-9));
    final gs = vec['genel_skor'];
    final g2 = genelSkor((gs['girdi'] as List).map((e) => (e as num).toDouble()).toList());
    expect(g2['skor'], closeTo((gs['beklenen']['skor'] as num).toDouble(), 1e-9));
    expect(g2['yeterli'], gs['beklenen']['yeterli']);
  });
}
