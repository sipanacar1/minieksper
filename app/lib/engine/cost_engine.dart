// Maliyet Motoru v3 — Dart uygulaması.
// Python referansı: cost_engine/engine.py (kurallar birebir aynı).
// Eşitlik: test/engine_parity_test.dart, Python'un ürettiği test_vectors.json ile.
import 'dart:math' as math;

typedef Range = List<double>; // [min, max]

const Map<String, String> islemTr = {
  'degisim': 'Parça değişimi',
  'panel_boya': 'Panel boyama',
  'lokal_boya': 'Lokal boya',
  'rotus': 'Rötuş / pasta',
  'pdr_kucuk': 'Boyasız göçük düzeltme (≤3 cm)',
  'pdr_orta': 'Boyasız göçük düzeltme (3–8 cm)',
  'pdr_buyuk': 'Boyasız göçük düzeltme (8+ cm)',
  'kaporta_kucuk': 'Kaporta düzeltme + boya (küçük)',
  'kaporta_standart': 'Kaporta düzeltme + macun + boya (standart)',
  'kaporta_agir': 'Kaporta düzeltme + boya (ağır)',
  'plastik_tamir': 'Plastik kaynak/onarım + boya',
  'isitma_form': 'Isıtarak form düzeltme (plastik)',
  'cam_recine': 'Cam reçine onarımı',
  'alt_parca_degisim': 'Alt parça / aksesuar değişimi',
};

const Map<String, int> islemKapsam = {
  'degisim': 100, 'kaporta_agir': 80, 'plastik_tamir': 70, 'kaporta_standart': 60,
  'panel_boya': 55, 'pdr_buyuk': 50, 'kaporta_kucuk': 40, 'lokal_boya': 35,
  'pdr_orta': 30, 'isitma_form': 20, 'pdr_kucuk': 20, 'cam_recine': 15, 'rotus': 10,
  'alt_parca_degisim': 5, // diğer işlemlere EKLENİR (bkz. assessPart)
};

int r10(double x) {
  final v = x / 10.0;
  final r = v >= 0 ? (v + 0.5).floor() : -((-v + 0.5).floor());
  return r * 10;
}

Range _add(Range? a, Range? b) {
  final aa = a ?? [0.0, 0.0];
  final bb = b ?? [0.0, 0.0];
  return [aa[0] + bb[0], aa[1] + bb[1]];
}

double _mid(Range r) => (r[0] + r[1]) / 2.0;
double _d(dynamic x) => (x as num).toDouble();

class Decision {
  final String? islem;
  final List<String> alternatifler;
  final List<String> notlar;
  Decision(this.islem, this.alternatifler, this.notlar);
}

class CostEngine {
  final Map<String, dynamic> db;
  late final double kdv;
  CostEngine(this.db) {
    kdv = 1.0 + _d(db['meta']['kdv_orani']);
  }

  Map<String, dynamic> get _parcalar => db['parcalar'] as Map<String, dynamic>;

  // ---------- araç ----------
  Map<String, dynamic> resolveVehicle(Map<String, dynamic> arac) {
    final v = <String, dynamic>{
      'model': null, 'fiyat_grubu': null, 'yil': null, 'far_tipi': 'bilinmiyor',
      'boya': 'metalik', 'parca_tercihi': 'yan_sanayi', 'servis': 'esnaf', 'rayic': null,
    };
    arac.forEach((k, val) {
      if (val != null) v[k] = val;
    });
    final araclar = db['araclar'] as Map<String, dynamic>;
    String? model = v['model'] as String?;
    if (model != null && !araclar.containsKey(model)) {
      final low = model.trim().toLowerCase();
      String? found;
      for (final e in araclar.entries) {
        final adlar = (e.value['takma_adlar'] as List).cast<String>();
        if (low == e.key.toLowerCase() || adlar.contains(low)) {
          found = e.key;
          break;
        }
      }
      model = found;
    }
    v['model'] = model;
    if (model != null) v['fiyat_grubu'] = araclar[model]['fiyat_grubu'];
    v['fiyat_grubu'] ??= 'yerli';
    return v;
  }

  double _yasCarpani(dynamic yil) {
    final yc = db['yedek_tablo']['yas_carpani'];
    if (yil == null) return 1.0;
    final yas = 2026 - (yil as num).toInt();
    if (yas <= 3) return _d(yc['0-3']);
    if (yas <= 6) return _d(yc['4-6']);
    if (yas <= 10) return _d(yc['7-10']);
    return _d(yc['10+']);
  }

  // ---------- parça fiyatı ----------
  Map<String, dynamic>? _findEntry(String? model, String parca, String tip, String? varyant) {
    var cands = (db['parca_fiyatlari'] as List)
        .cast<Map<String, dynamic>>()
        .where((e) => e['model'] == model && e['parca'] == parca && e['tip'] == tip)
        .toList();
    if (parca == 'on_far' && varyant != null && varyant != 'bilinmiyor') {
      final exact = cands.where((e) => e['varyant'] == varyant).toList();
      if (exact.isNotEmpty) return exact.first;
      cands = cands.where((e) => e['varyant'] == null).toList();
    }
    if (parca == 'on_far' && cands.length > 1) {
      return {
        ...cands.first,
        'varyant': null,
        'min': cands.map((e) => e['min'] as num).reduce(math.min),
        'max': cands.map((e) => e['max'] as num).reduce(math.max),
        'guven': 'aralik',
        'kaynak': 'Far tipi bilinmiyor; varyantların birleşik aralığı: ${cands.map((e) => e['kaynak']).join(' | ')}',
      };
    }
    return cands.isEmpty ? null : cands.first;
  }

  Range _entryRange(Map<String, dynamic> e) {
    final k = (e['kdv_dahil'] ?? true) == true ? 1.0 : kdv;
    return [_d(e['min']) * k, _d(e['max']) * k];
  }

  Map<String, dynamic> partPrice(Map<String, dynamic> v, String parca) {
    final orijinal = v['parca_tercihi'] == 'orijinal';
    final model = v['model'] as String?;
    final far = v['far_tipi'] as String;
    final malz = _parcalar[parca]['malzeme'];
    final yt = db['yedek_tablo'];

    if (model != null) {
      final e = _findEntry(model, parca, orijinal ? 'orijinal' : 'yan_sanayi', far);
      if (e != null) {
        return {'aralik': _entryRange(e), 'guven': e['guven'], 'kaynak': e['kaynak'],
          'url': e['url'], 'montaj_dahil': e['montaj_dahil'] ?? false};
      }
      if (orijinal && parca != 'on_far') {
        final e2 = _findEntry(model, parca, 'yan_sanayi', far);
        if (e2 != null) {
          final oc = yt['orijinal_carpani'][v['fiyat_grubu']];
          final r = _entryRange(e2);
          return {'aralik': [r[0] * _d(oc['min']), r[1] * _d(oc['max'])], 'guven': 'tahmin',
            'kaynak': 'Yan sanayi fiyatı × orijinal çarpanı (${oc['min']}–${oc['max']}); ${e2['kaynak']}',
            'url': e2['url'], 'montaj_dahil': e2['montaj_dahil'] ?? false};
        }
      }
    }
    if (malz == 'cam') {
      final key = {'on_cam': orijinal ? 'on_cam_orijinal' : 'on_cam_esdeger', 'arka_cam': 'arka_cam', 'yan_cam': 'yan_cam'}[parca]!;
      final c = yt['cam'][key];
      return {'aralik': [_d(c['min']), _d(c['max'])], 'guven': 'aralik',
        'kaynak': 'Genel oto cam piyasası (${yt['cam']['_dayanak']})', 'url': null, 'montaj_dahil': true};
    }
    final grup = v['fiyat_grubu'] as String;
    final yas = _yasCarpani(v['yil']);
    if (parca == 'on_far') {
      final ft = yt['far'][grup];
      final key = orijinal ? 'orijinal' : far;
      return {'aralik': [_d(ft[key][0]) * yas, _d(ft[key][1]) * yas], 'guven': 'tahmin',
        'kaynak': 'TAHMİN: $grup grubu far tablosu [$key] (${ft['dayanak']})${yas != 1.0 ? ' × yaş çarpanı $yas' : ''}',
        'url': null, 'montaj_dahil': false};
    }
    final band = yt['tampon_bandi_yan_sanayi'][grup];
    final oran = _d(yt['parca_orani'][parca]);
    var lo = _d(band['min']) * oran * yas, hi = _d(band['max']) * oran * yas;
    var kaynak = 'TAHMİN: $grup grubu tampon bandı (${band['dayanak']}) × parça oranı $oran${yas != 1.0 ? ' × yaş çarpanı $yas' : ''}';
    if (orijinal) {
      final oc = yt['orijinal_carpani'][grup];
      lo *= _d(oc['min']);
      hi *= _d(oc['max']);
      kaynak += ' × orijinal çarpanı ${oc['min']}–${oc['max']}';
    }
    return {'aralik': [lo, hi], 'guven': 'tahmin', 'kaynak': kaynak, 'url': null, 'montaj_dahil': false};
  }

  // ---------- işçilik ----------
  Range? _paint(Map<String, dynamic> v, String parca) {
    final bs = _parcalar[parca]['boya_sinifi'];
    if (bs == null) return null;
    final p = _d(db['iscilik']['panel_boya'][bs][v['boya']]);
    return [p, p * 1.2];
  }

  Range _replaceLabor(Map<String, dynamic> v, String parca) {
    final info = _parcalar[parca];
    if (info['degisim_sabit'] != null) return [_d(info['degisim_sabit'][0]), _d(info['degisim_sabit'][1])];
    if (info['degisim_saat'] != null) {
      final ucret = _d(db['iscilik']['saatlik_ucret'][v['servis']]['tl']);
      return [_d(info['degisim_saat'][0]) * ucret, _d(info['degisim_saat'][1]) * ucret];
    }
    return [0.0, 0.0];
  }

  Map<String, dynamic> opCost(Map<String, dynamic> v, String parca, String islem) {
    final isc = db['iscilik'];
    Range? iscilik, parcaR, boya;
    final kaynak = <String>[];
    String guven = 'aralik';
    Range rng(List l) => [_d(l[0]), _d(l[1])];
    if (islem == 'degisim') {
      final pp = partPrice(v, parca);
      parcaR = (pp['aralik'] as List).cast<double>();
      kaynak.add(pp['kaynak'] as String);
      guven = pp['guven'] as String;
      if (pp['montaj_dahil'] != true) {
        iscilik = _replaceLabor(v, parca);
        boya = _paint(v, parca);
      }
    } else if (islem == 'panel_boya') {
      boya = _paint(v, parca);
    } else if (islem == 'lokal_boya') {
      var r = rng(isc['lokal_boya'][v['boya']]);
      final panel = _paint(v, parca);
      if (panel != null) r = [math.min(r[0], panel[0]), math.min(r[1], panel[1])];
      boya = r;
    } else if (islem == 'rotus') {
      boya = [_d(isc['rotus']['min']), _d(isc['rotus']['max'])];
    } else if (islem.startsWith('pdr_')) {
      iscilik = rng(isc['pdr'][islem.substring(4)]);
    } else if (islem == 'isitma_form') {
      iscilik = rng(isc['pdr']['kucuk']);
      guven = 'tahmin';
    } else if (islem.startsWith('kaporta_')) {
      iscilik = rng(isc['kaporta_boya'][islem.substring(8)]);
    } else if (islem == 'plastik_tamir') {
      iscilik = [_d(isc['plastik_tamir']['min']), _d(isc['plastik_tamir']['max'])];
      boya = _paint(v, parca);
      guven = 'tahmin';
    } else if (islem == 'alt_parca_degisim') {
      // Küçük aksam (dodik, ızgara, sis farı, davlumbaz...): parça bandı + kısa montaj işçiliği
      final ap = db['yedek_tablo']['alt_parca'];
      final b = ap[v['parca_tercihi'] == 'orijinal' ? 'orijinal' : 'yan_sanayi'];
      parcaR = [_d(b['min']), _d(b['max'])];
      final ucret = _d(isc['saatlik_ucret'][v['servis']]['tl']);
      iscilik = [_d(ap['montaj_saat'][0]) * ucret, _d(ap['montaj_saat'][1]) * ucret];
      kaynak.add(ap['_dayanak'] as String);
    } else if (islem == 'cam_recine') {
      iscilik = [_d(isc['cam_recine']['min']), _d(isc['cam_recine']['max'])];
    } else {
      throw ArgumentError(islem);
    }
    return {'iscilik': iscilik, 'parca': parcaR, 'boya': boya, 'kaynak': kaynak, 'guven': guven,
      'toplam': _add(_add(iscilik, parcaR), boya)};
  }

  // ---------- şiddet / karar ----------
  String severity(double oran) {
    final s = db['siddet'];
    if (oran < _d(s['hafif_max'])) return 'hafif';
    if (oran < _d(s['orta_max'])) return 'orta';
    return 'agir';
  }

  String surfaceSubtype(double? uzama, double? doluluk) {
    final s = db['siddet'];
    if (uzama == null && doluluk == null) return 'belirsiz';
    if ((uzama ?? 1.0) >= _d(s['cizik_uzama_min']) || (doluluk ?? 1.0) <= _d(s['cizik_doluluk_max'])) return 'cizik';
    return 'gocuk';
  }

  Decision decide(String sinif, String malz, String siddet, String altTip, [String kapsam = 'alt_parca']) {
    final notlar = <String>[];
    if (sinif == 'broken_glass') {
      if (malz == 'cam') {
        return siddet == 'hafif'
            ? Decision('cam_recine', ['degisim'], ['Reçine onarımı yalnızca ≤1 cm iz / ≤10 cm çatlakta mümkündür (eksper teyidi).'])
            : Decision('degisim', [], []);
      }
      if (malz == 'aydinlatma') {
        sinif = 'broken_light';
      } else {
        return Decision(null, [], ['Kırık cam tespiti seçilen parçayla uyumsuz; maliyete katılmadı, eksper kontrol etmeli.']);
      }
    }
    if (sinif == 'broken_light') {
      if (malz == 'aydinlatma') {
        return Decision('degisim', [], ['Far/stop camının tek başına değişimi kaynaklarda doğrulanmadı; komple ünite değişimi varsayıldı.']);
      }
      return Decision(null, [], ['Kırık far tespiti seçilen parçayla uyumsuz; maliyete katılmadı, eksper kontrol etmeli.']);
    }
    if (sinif == 'lost_parts') {
      // Eksper seçer: küçük aksam mı (varsayılan), parçanın tamamı mı?
      if (kapsam == 'panel') {
        return Decision('degisim', [], ['Eksik parça: eksper parçanın tamamının değişeceğini belirtti.']);
      }
      return Decision('alt_parca_degisim', ['degisim'],
          ["Eksik parça küçük bir aksam (dodik, ızgara, kapak, braket) kabul edildi; parçanın tamamıysa eksper 'Panelin tamamı' seçmeli."]);
    }
    if (sinif == 'punctured') {
      if (['aydinlatma', 'cam', 'ayna'].contains(malz)) return Decision('degisim', [], notlar);
      if (malz == 'plastik') {
        return siddet != 'agir' ? Decision('plastik_tamir', ['degisim'], notlar) : Decision('degisim', [], notlar);
      }
      return siddet == 'hafif' ? Decision('kaporta_standart', ['degisim'], notlar) : Decision('degisim', ['kaporta_agir'], notlar);
    }
    if (sinif == 'surface_damage') {
      if (malz == 'aydinlatma') return Decision('degisim', [], notlar);
      if (malz == 'cam') {
        return siddet == 'hafif' ? Decision('cam_recine', ['degisim'], notlar) : Decision('degisim', [], notlar);
      }
      if (malz == 'ayna') {
        return siddet == 'hafif'
            ? Decision('lokal_boya', ['degisim'], ['Sadece ayna kapağı boyası varsayıldı.'])
            : Decision('degisim', [], notlar);
      }
      if (altTip == 'belirsiz') {
        altTip = 'gocuk';
        notlar.add('Hasar tipi (çizik/göçük) belirlenemedi; göçük kabul edildi.');
      }
      if (altTip == 'cizik') {
        const m = {'hafif': ['rotus', 'lokal_boya'], 'orta': ['lokal_boya', 'panel_boya'], 'agir': ['panel_boya', 'degisim']};
        return Decision(m[siddet]![0], [m[siddet]![1]], notlar);
      }
      if (malz == 'plastik') {
        const m = {'hafif': ['isitma_form', 'plastik_tamir'], 'orta': ['plastik_tamir', 'degisim'], 'agir': ['degisim', 'plastik_tamir']};
        return Decision(m[siddet]![0], [m[siddet]![1]], notlar);
      }
      notlar.add('Boyasız göçük düzeltme sadece boya çatlamamış ve panel arkasına erişim varsa uygulanabilir.');
      const m = {'hafif': ['pdr_kucuk', 'kaporta_kucuk'], 'orta': ['pdr_orta', 'kaporta_standart'], 'agir': ['kaporta_agir', 'degisim']};
      return Decision(m[siddet]![0], [m[siddet]![1]], notlar);
    }
    throw ArgumentError(sinif);
  }

  // ---------- parça kalemi ----------
  Map<String, dynamic> assessPart(Map<String, dynamic> v, Map<String, dynamic> kalem) {
    final parca = kalem['parca'] as String;
    final pinfo = _parcalar[parca];
    final malz = pinfo['malzeme'] as String;
    final guv = db['model_guvenilirligi'];
    final tespitler = ((kalem['tespitler'] ?? []) as List).cast<Map<String, dynamic>>();

    final gruplar = <String, List<Map<String, dynamic>>>{};
    for (final t in tespitler) {
      gruplar.putIfAbsent(t['sinif'] as String, () => []).add(t);
    }
    double oranOf(Map<String, dynamic> t) => t['oran'] == null ? 0.0 : _d(t['oran']);

    final adaylar = <Map<String, dynamic>>[];
    final notlar = <String>[];
    final override = kalem['siddet_override'] as String?; // eksperin şiddet düzeltmesi (varsa)
    for (final g in gruplar.entries) {
      final sinif = g.key, ts = g.value;
      final oran = math.min(1.0, ts.fold<double>(0.0, (s, t) => s + oranOf(t)));
      final siddet = override ?? severity(oran);
      var altTip = 'yok';
      if (sinif == 'surface_damage') {
        final ovr = ts.map((t) => t['alt_tip']).firstWhere((x) => x != null && x != '', orElse: () => null);
        if (ovr != null) {
          altTip = ovr as String;
        } else {
          var agirlik = ts.fold<double>(0.0, (s, t) => s + oranOf(t));
          if (agirlik == 0) agirlik = 1.0;
          double? uzama, doluluk;
          if (ts.any((t) => t['uzama'] != null)) {
            uzama = ts.fold<double>(0.0, (s, t) {
              final u = (t['uzama'] == null || _d(t['uzama']) == 0) ? 1.0 : _d(t['uzama']);
              return s + u * oranOf(t);
            }) / agirlik;
          }
          if (ts.any((t) => t['doluluk'] != null)) {
            doluluk = ts.fold<double>(0.0, (s, t) => s + (t['doluluk'] == null ? 1.0 : _d(t['doluluk'])) * oranOf(t)) / agirlik;
          }
          altTip = surfaceSubtype(uzama, doluluk);
        }
      }
      final kapsam = ts.any((t) => t['kapsam'] == 'panel') ? 'panel' : 'alt_parca';
      final dec = decide(sinif, malz, siddet, altTip, kapsam);
      notlar.addAll(dec.notlar);
      if (dec.islem == null) continue;
      var islem = dec.islem!;
      var alternatifler = List<String>.from(dec.alternatifler);
      var maliyet = opCost(v, parca, islem);
      if (islem != 'degisim' && islem != 'alt_parca_degisim' && (malz == 'metal' || malz == 'plastik')) {
        final deg = opCost(v, parca, 'degisim');
        if (_mid(maliyet['toplam'] as Range) >= _mid(deg['toplam'] as Range)) {
          notlar.add('${islemTr[islem]} maliyeti değişimden düşük değil → değişim önerildi.');
          alternatifler = [islem, ...alternatifler.where((a) => a != 'degisim')];
          islem = 'degisim';
          maliyet = deg;
        }
      }
      final maxGuven = ts.map((t) => t['guven'] == null ? 1.0 : _d(t['guven'])).reduce(math.max);
      final r = _d(guv[sinif]) * maxGuven;
      adaylar.add({'sinif': sinif, 'oran': oran, 'siddet': siddet, 'alt_tip': altTip,
        'islem': islem, 'alternatifler': alternatifler, 'maliyet': maliyet, 'r': r});
    }

    final base = <String, dynamic>{'parca': parca, 'parca_ad': pinfo['ad'], 'taraf': kalem['taraf'],
      'tespit_sayisi': tespitler.length};
    if (adaylar.isEmpty) {
      return {...base, 'islem': null, 'toplam': [0, 0], 'toplam_genis': [0, 0],
        'notlar': notlar.isEmpty ? ['Bu fotoğrafta hasar tespit edilmedi.'] : notlar};
    }
    var sec = adaylar.first;
    for (final a in adaylar.skip(1)) {
      final ka = islemKapsam[a['islem']]!, ks = islemKapsam[sec['islem']]!;
      if (ka > ks || (ka == ks && _mid(a['maliyet']['toplam']) > _mid(sec['maliyet']['toplam']))) sec = a;
    }
    var m = sec['maliyet'] as Map<String, dynamic>;
    // Alt parça değişimi panelin onarım/boyasından ayrı bir iştir: değişim yoksa üstüne eklenir
    final alt = adaylar.where((a) => a['islem'] == 'alt_parca_degisim').firstOrNull;
    var ekAd = '';
    if (alt != null && alt != sec && sec['islem'] != 'degisim') {
      final am = alt['maliyet'] as Map<String, dynamic>;
      m = {...m, 'parca': _add(m['parca'], am['parca']), 'iscilik': _add(m['iscilik'], am['iscilik']),
        'toplam': _add(m['toplam'], am['toplam']), 'kaynak': [...m['kaynak'], ...am['kaynak']]};
      notlar.add('Eksik alt parçanın değişimi bu kaleme eklendi.');
      ekAd = ' + alt parça değişimi';
    }
    final g = _d(db['belirsizlik']['genisletme']) * (1.0 - (sec['r'] as double));
    final t = m['toplam'] as Range;
    final genis = [t[0] * (1 - g), t[1] * (1 + g)];
    List<int>? rr(Range? x) => x == null ? null : [r10(x[0]), r10(x[1])];
    final siniflar = gruplar.keys.toList()..sort();
    return {
      ...base,
      'siniflar': siniflar,
      'belirleyici_sinif': sec['sinif'],
      'oran': sec['oran'],
      'siddet': sec['siddet'],
      'siddet_kaynagi': override != null ? 'eksper' : 'model',
      'alt_tip': sec['alt_tip'],
      'islem': sec['islem'],
      'islem_ad': '${islemTr[sec['islem']]}$ekAd',
      'alternatifler': (sec['alternatifler'] as List<String>).map((a) => islemTr[a]!).toList(),
      'iscilik': rr(m['iscilik'] as Range?),
      'parca_bedeli': rr(m['parca'] as Range?),
      'boya': rr(m['boya'] as Range?),
      'toplam': rr(t),
      'toplam_genis': rr(genis),
      'model_guvenilirligi': sec['r'],
      'fiyat_guveni': m['guven'],
      'fiyat_kaynagi': m['kaynak'],
      'notlar': notlar,
    };
  }

  // ---------- rapor ----------
  Map<String, dynamic> assess(Map<String, dynamic> arac, List<Map<String, dynamic>> kalemler) {
    final v = resolveVehicle(arac);
    final sonuc = kalemler.map((k) => assessPart(v, k)).toList();
    int sum(String key, int i) => sonuc.fold<int>(0, (s, k) => s + ((k[key] as List)[i] as num).toInt());
    final tmin = sum('toplam', 0), tmax = sum('toplam', 1);
    final gmin = sum('toplam_genis', 0), gmax = sum('toplam_genis', 1);
    final mv = db['mevzuat'];
    final bayraklar = <String>[];
    if (gmax > (mv['eksper_zorunlu_tl'] as num)) {
      bayraklar.add('Tahmini üst sınır ${_tl(mv['eksper_zorunlu_tl'])} TL\'yi aşıyor: trafik sigortasında EKSİST üzerinden eksper ataması zorunlu.');
    }
    final rayic = v['rayic'];
    if (rayic != null && (rayic as num) > 0) {
      final orta = (tmin + tmax) / 2;
      if (orta > rayic * _d(mv['tam_hasar_orani'])) {
        bayraklar.add('Tahmini onarım bedeli rayiç değeri aşıyor: tam hasar (pert) değerlendirmesi gerekebilir.');
      } else if (orta > rayic * _d(mv['agir_hasar_orani'])) {
        bayraklar.add("Tahmini onarım bedeli rayiç değerin %60'ını aşıyor: ağır hasar eşiği kontrolü gerekli.");
      }
    }
    final uyarilar = <String>[
      'Bu bir ön değerlendirmedir; kesin tespit ruhsatlı sigorta eksperi tarafından yapılır.',
      'Fotoğraftan görülemeyen hasarlar (tampon/panel arkası braketler, sensörler, şasi) söküm sonrası ortaya çıkabilir.',
      'Şiddet eşikleri ve tamir yöntemi kuralları sezgiseldir; gerçek eksper verisiyle kalibre edilmemiştir.',
    ];
    if (sonuc.any((k) => k['fiyat_guveni'] == 'tahmin')) {
      uyarilar.add("Bazı fiyatlar kaynakta bulunamadığı için oran/çarpanla tahmin edilmiştir ('tahmin' etiketli kalemler).");
    }
    return {
      'surum': db['meta']['surum'],
      'arac': v,
      'kalemler': sonuc,
      'toplam_kdv_dahil': [tmin, tmax],
      'toplam_genis_kdv_dahil': [gmin, gmax],
      'bayraklar': bayraklar,
      'uyarilar': uyarilar,
    };
  }
}

String _tl(dynamic n) {
  final s = (n as num).round().toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
    b.write(s[i]);
  }
  return b.toString();
}

String formatTl(num n) => _tl(n);
