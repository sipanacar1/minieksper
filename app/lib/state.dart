import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'engine/cost_engine.dart';
import 'engine/trust.dart';
import 'models.dart';
import 'services/detector.dart';
import 'services/storage.dart';

/// Uygulama durumu (tek örnek).
class AppState extends ChangeNotifier {
  static final AppState i = AppState._();
  AppState._();

  late CostEngine motor;
  Map<String, dynamic> get db => motor.db;
  final dedektor = HasarDedektoru();
  List<HasarDosyasi> dosyalar = [];
  bool hazir = false;

  // Demo hesapları ve örnek servisler (assets/demo_veri.json)
  List<Map<String, dynamic>> kullanicilar = [];
  List<Map<String, dynamic>> servisler = [];
  Map<String, dynamic>? kullanici; // giriş yapan kullanıcı (sadece bellekte)
  bool get admin => kullanici?['rol'] == 'admin';

  Future<void> baslat() async {
    final db = jsonDecode(await rootBundle.loadString('assets/cost_db_v3.json')) as Map<String, dynamic>;
    motor = CostEngine(db);
    final demo = jsonDecode(await rootBundle.loadString('assets/demo_veri.json')) as Map<String, dynamic>;
    kullanicilar = (demo['kullanicilar'] as List).cast<Map<String, dynamic>>();
    servisler = (demo['servisler'] as List).cast<Map<String, dynamic>>();
    dosyalar = await Depo.yukle();
    hazir = true;
    notifyListeners();
  }

  Future<void> kaydet() async {
    await Depo.kaydet(dosyalar);
    notifyListeners();
  }

  // ---------- giriş ----------
  /// Doğruysa kullanıcıyı açar. Offline demo: şifreler demo_veri.json'da düz metin.
  bool girisYap(String ad, String sifre) {
    for (final k in kullanicilar) {
      if (k['kullaniciAdi'] == ad.trim() && k['sifre'] == sifre) {
        kullanici = k;
        dedektor.yukle(); // modeli arka planda yükle ve ısıt
        notifyListeners();
        return true;
      }
    }
    return false;
  }

  void cikisYap() {
    kullanici = null;
    notifyListeners();
  }

  Map<String, dynamic>? servis(String? id) => servisler.where((s) => s['id'] == id).firstOrNull;
  String servisAdi(String? id) => servis(id)?['ad'] ?? 'Servis yok (v1 dosyası)';

  /// Eksper kendi dosyalarını, admin hepsini görür.
  List<HasarDosyasi> gorunenDosyalar() {
    final l = admin ? dosyalar.toList() : dosyalar.where((d) => d.eksperId == kullanici?['id']).toList();
    l.sort((a, b) => b.tarih.compareTo(a.tarih));
    return l;
  }

  /// Henüz analiz edilmemiş fotoğrafları telefondaki modelle analiz eder.
  Future<void> fotolariAnalizEt(HasarDosyasi d, void Function(String) durum) async {
    final bekleyen = d.fotolar.where((f) => !f.analizEdildi).toList();
    for (var i = 0; i < bekleyen.length; i++) {
      durum('Analiz ediliyor ${i + 1}/${bekleyen.length}…');
      final r = await dedektor.analiz(File(bekleyen[i].yol));
      bekleyen[i]
        ..tespitler = r.tespitler
        ..sureMs = r.sureMs
        ..maskeYol = r.maskeYol
        ..analizEdildi = true;
    }
    await kaydet();
  }

  // ---------- maliyet ----------
  /// Aynı parçaya (parça + taraf) ait fotoğraflar tek kalemde birleştirilir.
  List<Map<String, dynamic>> kalemler(HasarDosyasi d) {
    final m = <String, Map<String, dynamic>>{};
    for (final f in d.fotolar) {
      final k = parcaAnahtari(f.parca, f.taraf);
      final kalem = m.putIfAbsent(k, () => {
            'parca': f.parca,
            'taraf': f.taraf,
            'tespitler': <Map<String, dynamic>>[],
            if (d.siddetDuzeltme[k] != null) 'siddet_override': d.siddetDuzeltme[k],
          });
      (kalem['tespitler'] as List).addAll(f.toEngine()['tespitler'] as List);
    }
    return m.values.toList();
  }

  Map<String, dynamic> raporOlustur(HasarDosyasi d) {
    d.rapor = motor.assess(d.arac, kalemler(d));
    d.servisSkoru = null; // rapor değişti → skor dosya tamamlanınca yeniden hesaplanır
    return d.rapor!;
  }

  /// Servis teklifi ↔ AI fiyat aralığı → dosya güven skoru (trust.dart).
  /// Döner: skor + kalem bayrakları (rapor kalemleriyle aynı sırada, teklif yoksa null).
  Map<String, dynamic>? servisSkoruHesapla(HasarDosyasi d) {
    final rk = (d.rapor?['kalemler'] as List?) ?? [];
    final girdi = <Map<String, dynamic>>[];
    final sira = <int>[];
    for (var i = 0; i < rk.length; i++) {
      final k = rk[i] as Map;
      final tutar = d.teklif[parcaAnahtari(k['parca'], k['taraf'])];
      if (k['islem'] == null || tutar == null) continue;
      final g = k['toplam'] as List; // AI'ın fiyat aralığı (belirsizlik ağırlıkta)
      girdi.add({'eksper_tl': tutar, 'alt': g[0], 'ust': g[1], 'agirlik': k['model_guvenilirligi'] ?? 1.0});
      sira.add(i);
    }
    if (girdi.isEmpty) return null;
    final s = dosyaSkoru(girdi);
    d.servisSkoru = (s['skor'] as num).toDouble();
    final bayraklar = List<Map?>.filled(rk.length, null);
    for (var j = 0; j < sira.length; j++) {
      bayraklar[sira[j]] = (s['kalemler'] as List)[j] as Map;
    }
    return {...s, 'kalem_bayraklari': bayraklar};
  }

  /// Servis → tamamlanmış dosyaları (kronolojik)
  Map<String, List<HasarDosyasi>> servisDosyalari() {
    final m = <String, List<HasarDosyasi>>{};
    for (final d in dosyalar.where((d) => d.servisSkoru != null && d.servisId != null)) {
      m.putIfAbsent(d.servisId!, () => []).add(d);
    }
    for (final l in m.values) {
      l.sort((a, b) => a.tarih.compareTo(b.tarih));
    }
    return m;
  }

  /// SİMÜLASYON: servis güven panelini göstermek için sanal dosyalar.
  /// Gerçek maliyet = AI aralığı ortası × log-normal hata (AI kusursuz değil),
  /// servis teklifi = gerçek maliyet × servis profili.
  Future<void> simulasyonYukle() async {
    dosyalar.removeWhere((d) => d.simulasyon);
    final rnd = math.Random(42);
    double normal() {
      final u1 = rnd.nextDouble().clamp(1e-9, 1.0), u2 = rnd.nextDouble();
      return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
    }

    // İlk 4 örnek servise birer davranış profili
    final profiller = <double Function()>[
      () => 1 + 0.10 * (rnd.nextDouble() * 2 - 1), // dürüst
      () => 1.25 + 0.15 * rnd.nextDouble(), // şişirici
      () => 0.70 + 0.15 * rnd.nextDouble(), // küçümseyici
      () => math.exp(0.45 * normal()), // tutarsız
    ];
    final eksperler = kullanicilar.where((k) => k['rol'] == 'eksper').toList();
    final modeller = (db['araclar'] as Map).keys.cast<String>().toList();
    const parcalar = ['on_tampon', 'arka_tampon', 'kaput', 'on_camurluk', 'on_kapi', 'on_far', 'on_cam', 'dis_ayna'];
    const siniflar = ['surface_damage', 'surface_damage', 'lost_parts', 'punctured', 'broken_light', 'broken_glass'];
    var gun = 0;
    for (var p = 0; p < profiller.length; p++) {
      final servis = servisler[p];
      for (var n = 0; n < 15; n++) {
        final fotolar = <FotoKalem>[];
        final adet = 1 + rnd.nextInt(3);
        for (var j = 0; j < adet; j++) {
          var parca = parcalar[rnd.nextInt(parcalar.length)];
          var sinif = siniflar[rnd.nextInt(siniflar.length)];
          if (parca == 'on_far') sinif = 'broken_light';
          if (parca == 'on_cam') sinif = 'broken_glass';
          if (sinif == 'broken_light') parca = 'on_far';
          if (sinif == 'broken_glass') parca = 'on_cam';
          fotolar.add(FotoKalem(yol: '', parca: parca, taraf: parca == 'on_far' ? 'sol' : null, analizEdildi: true, tespitler: [
            Tespit(sinif: sinif, guven: 0.4 + 0.55 * rnd.nextDouble(), oran: 0.01 + 0.4 * rnd.nextDouble(),
                uzama: 1 + 7 * rnd.nextDouble(), doluluk: 0.2 + 0.7 * rnd.nextDouble(), kutu: [0, 0, 1, 1]),
          ]));
        }
        final eksper = eksperler[n % eksperler.length];
        final d = HasarDosyasi(
          id: 'sim_${servis['id']}_$n',
          tarih: DateTime(2026, 9, 1).add(Duration(days: gun++)),
          eksper: eksper['ad'],
          eksperId: eksper['id'],
          servisId: servis['id'],
          arac: {'model': modeller[rnd.nextInt(modeller.length)], 'yil': 2016 + rnd.nextInt(10), 'servis': servis['tur']},
          fotolar: fotolar,
          teklifKilitli: true,
          degerlendirme: 'dogru',
          tamamlandi: true,
          simulasyon: true,
        );
        final r = raporOlustur(d);
        for (final k in (r['kalemler'] as List).cast<Map>()) {
          if (k['islem'] == null) continue;
          final t = k['toplam'] as List;
          final gercek = (t[0] + t[1]) / 2 * math.exp(0.25 * normal());
          d.teklif[parcaAnahtari(k['parca'], k['taraf'])] = (gercek * profiller[p]()).roundToDouble();
        }
        servisSkoruHesapla(d);
        dosyalar.add(d);
      }
    }
    await kaydet();
  }

  Future<void> simulasyonuSil() async {
    dosyalar.removeWhere((d) => d.simulasyon);
    await kaydet();
  }
}
