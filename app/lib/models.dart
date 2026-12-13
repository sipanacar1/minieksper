// Veri modelleri: hasar dosyası, fotoğraf kalemi, tespit.

class Tespit {
  String sinif; // broken_light | lost_parts | surface_damage | punctured | broken_glass
  double guven;
  double oran; // maske (veya kutu) alanı / fotoğraf alanı
  double? uzama, doluluk;
  String? altTip; // eksper düzeltmesi: cizik | gocuk
  String? kapsam; // sadece eksik parça: alt_parca | panel (eksper seçer)
  List<double> kutu; // normalize [x1, y1, x2, y2]
  bool silindi; // eksper "yanlış tespit" dedi

  Tespit({
    required this.sinif,
    required this.guven,
    required this.oran,
    this.uzama,
    this.doluluk,
    this.altTip,
    this.kapsam,
    required this.kutu,
    this.silindi = false,
  });

  Map<String, dynamic> toEngine() => {
        'sinif': sinif,
        'guven': guven,
        'oran': oran,
        if (uzama != null) 'uzama': uzama,
        if (doluluk != null) 'doluluk': doluluk,
        if (altTip != null) 'alt_tip': altTip,
        if (kapsam != null) 'kapsam': kapsam,
      };

  Map<String, dynamic> toJson() => {
        'sinif': sinif, 'guven': guven, 'oran': oran, 'uzama': uzama, 'doluluk': doluluk,
        'altTip': altTip, 'kapsam': kapsam, 'kutu': kutu, 'silindi': silindi,
      };

  factory Tespit.fromJson(Map<String, dynamic> j) => Tespit(
        sinif: j['sinif'],
        guven: (j['guven'] as num).toDouble(),
        oran: (j['oran'] as num).toDouble(),
        uzama: (j['uzama'] as num?)?.toDouble(),
        doluluk: (j['doluluk'] as num?)?.toDouble(),
        altTip: j['altTip'],
        kapsam: j['kapsam'],
        kutu: (j['kutu'] as List).map((e) => (e as num).toDouble()).toList(),
        silindi: j['silindi'] ?? false,
      );
}

class FotoKalem {
  String yol; // fotoğraf dosyası
  String? maskeYol; // birleşik maske PNG (görselleştirme)
  String parca;
  String? taraf; // sol | sag | null
  List<Tespit> tespitler;
  int? sureMs; // cihaz üstü çıkarım süresi
  bool analizEdildi;

  FotoKalem({
    required this.yol,
    this.maskeYol,
    required this.parca,
    this.taraf,
    List<Tespit>? tespitler,
    this.sureMs,
    this.analizEdildi = false,
  }) : tespitler = tespitler ?? [];

  Map<String, dynamic> toEngine() => {
        'parca': parca,
        'taraf': taraf,
        'tespitler': tespitler.where((t) => !t.silindi).map((t) => t.toEngine()).toList(),
      };

  Map<String, dynamic> toJson() => {
        'yol': yol, 'maskeYol': maskeYol, 'parca': parca, 'taraf': taraf, 'sureMs': sureMs,
        'analizEdildi': analizEdildi, 'tespitler': tespitler.map((t) => t.toJson()).toList(),
      };

  factory FotoKalem.fromJson(Map<String, dynamic> j) => FotoKalem(
        yol: j['yol'],
        maskeYol: j['maskeYol'],
        parca: j['parca'],
        taraf: j['taraf'],
        sureMs: j['sureMs'],
        analizEdildi: j['analizEdildi'] ?? false,
        tespitler: (j['tespitler'] as List? ?? []).map((e) => Tespit.fromJson(Map<String, dynamic>.from(e))).toList(),
      );
}

class HasarDosyasi {
  String id;
  DateTime tarih;
  String eksper; // eksperin görünen adı
  String? eksperId; // v2: giriş yapan eksper (v1 dosyalarında null)
  String? servisId; // v2: anlaşmalı servis
  Map<String, dynamic> arac;
  List<FotoKalem> fotolar;
  Map<String, dynamic>? rapor; // maliyet motoru çıktısı (AI ön değerlendirme)
  Map<String, double> teklif; // servisin tutarları: 'parca|taraf' → TL (KDV dahil)
  bool teklifKilitli; // kaydedildikten sonra değiştirilemez
  Map<String, String> siddetDuzeltme; // eksperin şiddet düzeltmesi: 'parca|taraf' → hafif|orta|agir
  String? degerlendirme; // eksperin AI hakkındaki görüşü: dogru | kismen | hatali
  String eksperNotu;
  bool tamamlandi;
  double? servisSkoru; // servis güven skoru (sadece admin görür)
  bool simulasyon;

  HasarDosyasi({
    required this.id,
    required this.tarih,
    required this.eksper,
    this.eksperId,
    this.servisId,
    required this.arac,
    List<FotoKalem>? fotolar,
    this.rapor,
    Map<String, double>? teklif,
    this.teklifKilitli = false,
    Map<String, String>? siddetDuzeltme,
    this.degerlendirme,
    this.eksperNotu = '',
    this.tamamlandi = false,
    this.servisSkoru,
    this.simulasyon = false,
  })  : fotolar = fotolar ?? [],
        teklif = teklif ?? {},
        siddetDuzeltme = siddetDuzeltme ?? {};

  String get baslik {
    final m = arac['model'] ?? 'Araç';
    final y = arac['yil'] != null ? ' ${arac['yil']}' : '';
    return '$m$y';
  }

  /// Dosyanın durumu (listelerde gösterilir)
  String get durum {
    if (tamamlandi) return 'Tamamlandı';
    if (rapor != null) return 'AI raporu hazır';
    if (teklifKilitli) return 'Teklif girildi';
    return 'Fotoğraflar';
  }

  Map<String, dynamic> toJson() => {
        'id': id, 'tarih': tarih.toIso8601String(), 'eksper': eksper, 'eksperId': eksperId, 'servisId': servisId,
        'arac': arac, 'fotolar': fotolar.map((f) => f.toJson()).toList(), 'rapor': rapor,
        'teklif': teklif, 'teklifKilitli': teklifKilitli, 'siddetDuzeltme': siddetDuzeltme,
        'degerlendirme': degerlendirme, 'eksperNotu': eksperNotu, 'tamamlandi': tamamlandi,
        'servisSkoru': servisSkoru, 'simulasyon': simulasyon,
      };

  // v1 dosyaları da okunur: yeni alanlar yoksa varsayılan değer alır.
  factory HasarDosyasi.fromJson(Map<String, dynamic> j) => HasarDosyasi(
        id: j['id'],
        tarih: DateTime.parse(j['tarih']),
        eksper: j['eksper'] ?? '',
        eksperId: j['eksperId'],
        servisId: j['servisId'],
        arac: Map<String, dynamic>.from(j['arac']),
        fotolar: (j['fotolar'] as List).map((e) => FotoKalem.fromJson(Map<String, dynamic>.from(e))).toList(),
        rapor: j['rapor'] == null ? null : Map<String, dynamic>.from(j['rapor']),
        teklif: (j['teklif'] as Map? ?? {}).map((k, v) => MapEntry(k as String, (v as num).toDouble())),
        teklifKilitli: j['teklifKilitli'] ?? false,
        siddetDuzeltme: (j['siddetDuzeltme'] as Map? ?? {}).map((k, v) => MapEntry(k as String, v as String)),
        degerlendirme: j['degerlendirme'],
        eksperNotu: j['eksperNotu'] ?? '',
        tamamlandi: j['tamamlandi'] ?? false,
        servisSkoru: (j['servisSkoru'] as num?)?.toDouble(),
        simulasyon: j['simulasyon'] ?? false,
      );
}

/// Teklif ve şiddet düzeltmesi için parça anahtarı: 'on_far|sol', 'on_tampon|'
String parcaAnahtari(String parca, String? taraf) => '$parca|${taraf ?? ''}';

const Map<String, String> sinifTr = {
  'broken_light': 'Kırık far/stop',
  'lost_parts': 'Kayıp parça',
  'surface_damage': 'Yüzey hasarı',
  'punctured': 'Delinme',
  'broken_glass': 'Kırık cam',
};

const Map<String, String> siddetTr = {'hafif': 'Hafif', 'orta': 'Orta', 'agir': 'Ağır'};
const Map<String, String> tarafTr = {'sol': 'Sol', 'sag': 'Sağ'};
const Map<String, String> degerlendirmeTr = {'dogru': 'AI doğru hesapladı', 'kismen': 'AI kısmen doğru', 'hatali': 'AI hatalı hesapladı'};
const Map<String, String> servisTurTr = {'yetkili': 'Yetkili servis', 'ozel': 'Özel servis', 'esnaf': 'Esnaf / sanayi'};
