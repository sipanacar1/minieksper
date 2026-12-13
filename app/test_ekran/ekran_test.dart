// Belgeler için ekran görüntüleri (telefon olmadan). Normal testlere dahil değil.
// Çalıştır: flutter test test_ekran/ekran_test.dart --update-goldens  → test_ekran/goruntu/*.png
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hasar_asistani/main.dart';
import 'package:hasar_asistani/models.dart';
import 'package:hasar_asistani/screens/teklif_ekrani.dart';
import 'package:hasar_asistani/state.dart';
import 'package:material_ui/material_ui.dart';

const _fontKlasoru = r'C:\src\flutter\bin\cache\artifacts\material_fonts';

Future<void> _font(String aile, List<String> dosyalar) async {
  final l = FontLoader(aile);
  for (final f in dosyalar) {
    l.addFont(Future.value(ByteData.sublistView(File('$_fontKlasoru\\$f').readAsBytesSync())));
  }
  await l.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('minieksper_ekran');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);

  testWidgets('ekran görüntüleri', (t) async {
    await t.runAsync(() async {
      await _font('Roboto', ['roboto-regular.ttf', 'roboto-medium.ttf', 'roboto-bold.ttf']);
      await _font('MaterialIcons', ['materialicons-regular.otf']);
      await AppState.i.baslat();
    });
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    final st = AppState.i;
    Future<void> foto(String ad) => expectLater(find.byType(MaterialApp), matchesGoldenFile('goruntu/$ad.png'));
    Future<void> giris(String ad, String sifre) async {
      await t.enterText(find.byType(TextField).at(0), ad);
      await t.enterText(find.byType(TextField).at(1), sifre);
      await t.tap(find.text('Giriş yap'));
      await t.pumpAndSettle();
    }

    await t.pumpWidget(const HasarAsistaniApp());
    await t.pumpAndSettle();
    await foto('01_giris');

    // Örnek eksper dosyası (Egea testi: far + tampon, servis teklifi girilmiş)
    final d = HasarDosyasi(
      id: 'ornek', tarih: DateTime(2026, 12, 13), eksper: 'Ahmet Yılmaz', eksperId: 'eksper1', servisId: 's1',
      arac: {'model': 'Fiat Egea', 'yil': 2020, 'far_tipi': 'bilinmiyor', 'boya': 'metalik', 'parca_tercihi': 'orijinal', 'servis': 'yetkili'},
      fotolar: [
        FotoKalem(yol: '', parca: 'on_far', taraf: 'sol', analizEdildi: true, sureMs: 1190, tespitler: [
          Tespit(sinif: 'broken_light', guven: 0.54, oran: 0.026, uzama: 8.2, doluluk: 0.5, kutu: [0, 0, 1, 1]),
        ]),
        FotoKalem(yol: '', parca: 'on_tampon', analizEdildi: true, sureMs: 1188, tespitler: [
          Tespit(sinif: 'surface_damage', guven: 0.30, oran: 0.156, uzama: 1.4, doluluk: 0.7, kutu: [0, 0, 1, 1]),
          Tespit(sinif: 'lost_parts', guven: 0.71, oran: 0.03, kutu: [0, 0, 1, 1]),
        ]),
      ],
      teklif: {'on_far|sol': 41000, 'on_tampon|': 21500}, teklifKilitli: true,
    );
    st.raporOlustur(d);
    st.dosyalar.add(d);

    await giris('eksper1', 'eksper2026');
    await foto('02_eksper_dosyalarim');

    await t.tap(find.text('Yeni dosya'));
    await t.pumpAndSettle();
    await t.tap(find.text('Anlaşmalı servis'));
    await t.pumpAndSettle();
    await foto('03_arac_servis_secimi');
    await t.tap(find.textContaining('Servis C').last);
    await t.pumpAndSettle();
    await t.pageBack();
    await t.pumpAndSettle();

    // Teklif ekranı (kilitli hali) ve tespitler
    final nav = t.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute(builder: (_) => TeklifEkrani(dosya: d)));
    await t.pumpAndSettle();
    await foto('04_servis_teklifi_kilitli');
    nav.pop();
    await t.pumpAndSettle();

    await t.tap(find.text('Fiat Egea 2020'));
    await t.pumpAndSettle();
    await foto('05_eksper_rapor');
    await t.tap(find.byIcon(Icons.tune));
    await t.pumpAndSettle();
    await foto('06_tespitler_alt_parca');
    await t.tap(find.text('Ön değerlendirme raporu'));
    await t.pumpAndSettle();
    await t.tap(find.text('Orta').first);
    await t.pumpAndSettle();
    await foto('07_siddet_duzeltme_menusu');
    await t.tap(find.text('Ağır').last);
    await t.pumpAndSettle();
    await t.scrollUntilVisible(find.text('Dosyayı tamamla'), 300);
    await t.ensureVisible(find.text('Kısmen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kısmen'));
    await t.enterText(find.widgetWithText(TextField, 'Not (AI neyi doğru / yanlış hesapladı?)'),
        'Far değişimi doğru. Tampondaki eksik dodik doğru bulundu, göçük derin olduğu için ağır seçtim.');
    await t.pumpAndSettle();
    await foto('08_eksper_degerlendirme');
    await t.ensureVisible(find.text('Dosyayı tamamla'));
    await t.pumpAndSettle();
    await t.tap(find.text('Dosyayı tamamla'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tamamla'));
    await t.pumpAndSettle();

    // Admin
    await t.tap(find.byIcon(Icons.logout));
    await t.pumpAndSettle();
    await giris('admin', 'admin2026');
    await st.simulasyonYukle();
    await t.pumpAndSettle();
    await foto('09_admin_dosyalar');
    await t.tap(find.text('Servisler'));
    await t.pumpAndSettle();
    await foto('10_admin_servis_paneli');
    await t.tap(find.text('Dosyalar'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fiat Egea 2020'));
    await t.pumpAndSettle();
    await foto('11_admin_dosya_skoru');
    await t.scrollUntilVisible(find.text('Eksper değerlendirmesi'), 300);
    await t.pumpAndSettle();
    await foto('12_admin_kalem_bayraklari');
  });
}

