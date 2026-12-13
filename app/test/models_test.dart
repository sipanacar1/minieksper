// v1 dosyaları (eksper adı + eksperTutarlari, servis yok) v2'de okunabilmeli.
import 'package:flutter_test/flutter_test.dart';
import 'package:hasar_asistani/models.dart';

void main() {
  test('v1 dosyası v2 modeline okunur', () {
    final v1 = {
      'id': '1', 'tarih': '2026-12-08T21:10:00.000', 'eksper': 'Eksper A',
      'arac': {'model': 'Hyundai i20', 'yil': 2014},
      'fotolar': [
        {'yol': 'a.jpg', 'parca': 'on_far', 'taraf': 'sol', 'analizEdildi': true,
         'tespitler': [{'sinif': 'broken_light', 'guven': 0.89, 'oran': 0.31, 'kutu': [0, 0, 1, 1]}]},
      ],
      'rapor': null, 'eksperTutarlari': [50000.0], 'dosyaSkoru': 95.0, 'simulasyon': false,
    };
    final d = HasarDosyasi.fromJson(v1);
    expect(d.eksper, 'Eksper A');
    expect(d.eksperId, isNull);
    expect(d.servisId, isNull);
    expect(d.teklif, isEmpty);
    expect(d.teklifKilitli, isFalse);
    expect(d.tamamlandi, isFalse);
    expect(d.fotolar.single.tespitler.single.kapsam, isNull);
  });

  test('v2 dosyası JSON gidiş-dönüş', () {
    final d = HasarDosyasi(
      id: '2', tarih: DateTime(2026, 12, 13), eksper: 'Ahmet Yılmaz', eksperId: 'eksper1', servisId: 's1',
      arac: {'model': 'Fiat Egea'},
      teklif: {parcaAnahtari('on_far', 'sol'): 32000}, teklifKilitli: true,
      siddetDuzeltme: {parcaAnahtari('on_tampon', null): 'agir'}, degerlendirme: 'kismen', eksperNotu: 'not',
      tamamlandi: true, servisSkoru: 88,
    );
    final e = HasarDosyasi.fromJson(d.toJson());
    expect(e.teklif['on_far|sol'], 32000);
    expect(e.siddetDuzeltme['on_tampon|'], 'agir');
    expect(e.degerlendirme, 'kismen');
    expect(e.servisSkoru, 88);
    expect(e.durum, 'Tamamlandı');
  });
}
