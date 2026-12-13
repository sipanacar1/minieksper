// Uçtan uca ekran testi (telefon olmadan): giriş, admin paneli, eksper raporu ve tamamlama.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hasar_asistani/main.dart';
import 'package:hasar_asistani/models.dart';
import 'package:hasar_asistani/state.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final tmp = Directory.systemTemp.createTempSync('minieksper_test');
  // path_provider yerine geçici klasör
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);

  Future<void> uygulamayiAc(WidgetTester t) async {
    t.view.physicalSize = const Size(1080, 2340);
    t.view.devicePixelRatio = 2.75;
    if (!AppState.i.hazir) await t.runAsync(() => AppState.i.baslat()); // asset okuma gerçek I/O
    AppState.i.cikisYap();
    await t.pumpWidget(const HasarAsistaniApp());
    await t.pumpAndSettle();
  }

  Future<void> girisYap(WidgetTester t, String ad, String sifre) async {
    await t.enterText(find.byType(TextField).at(0), ad);
    await t.enterText(find.byType(TextField).at(1), sifre);
    await t.tap(find.text('Giriş yap'));
    await t.pumpAndSettle();
  }

  testWidgets('yanlış şifre reddedilir', (t) async {
    await uygulamayiAc(t);
    await girisYap(t, 'admin', 'yanlis');
    expect(find.text('Kullanıcı adı veya şifre hatalı'), findsOneWidget);
  });

  testWidgets('admin: simülasyon → servis paneli ve dosya skoru', (t) async {
    await uygulamayiAc(t);
    await girisYap(t, 'admin', 'admin2026');
    expect(find.text('MiniEksper · Admin'), findsOneWidget);
    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Simülasyon verisi yükle'));
    await t.pumpAndSettle();
    await t.tap(find.text('Servisler'));
    await t.pumpAndSettle();
    expect(find.textContaining('Servis A (örnek)'), findsOneWidget);
    expect(find.textContaining('genel skor (EMA)'), findsWidgets);
    await t.tap(find.text('Dosyalar'));
    await t.pumpAndSettle();
    await t.tap(find.byType(ListTile).first);
    await t.pumpAndSettle();
    expect(find.text('Servis güven skoru'), findsOneWidget);
    expect(find.textContaining('Servis: '), findsWidgets);
    await AppState.i.simulasyonuSil();
  });

  testWidgets('eksper: rapor skor göstermez, şiddet düzeltilir, dosya tamamlanır', (t) async {
    await uygulamayiAc(t);
    final st = AppState.i;
    final d = HasarDosyasi(
      id: 'test1', tarih: DateTime(2026, 12, 13), eksper: 'Ahmet Yılmaz', eksperId: 'eksper1', servisId: 's1',
      arac: {'model': 'Fiat Egea', 'yil': 2020, 'servis': 'yetkili'},
      fotolar: [
        FotoKalem(yol: '', parca: 'on_tampon', analizEdildi: true, tespitler: [
          Tespit(sinif: 'surface_damage', guven: 0.6, oran: 0.03, uzama: 1.2, doluluk: 0.8, kutu: [0, 0, 1, 1]),
        ]),
        // aynı parçanın ikinci fotoğrafı → tek kalem olmalı
        FotoKalem(yol: '', parca: 'on_tampon', analizEdildi: true, tespitler: [
          Tespit(sinif: 'lost_parts', guven: 0.7, oran: 0.02, kutu: [0, 0, 1, 1]),
        ]),
      ],
      teklif: {'on_tampon|': 9000}, teklifKilitli: true,
    );
    st.raporOlustur(d);
    expect((d.rapor!['kalemler'] as List).length, 1);
    st.dosyalar.add(d);

    await girisYap(t, 'eksper1', 'eksper2026');
    expect(find.textContaining('Dosyalarım'), findsOneWidget);
    await t.tap(find.text('Fiat Egea 2020'));
    await t.pumpAndSettle();
    expect(find.text('Ön değerlendirme'), findsOneWidget);
    expect(find.text('Servis güven skoru'), findsNothing); // eksper skoru görmez

    // şiddet düzeltme
    await t.tap(find.text('Hafif'));
    await t.pumpAndSettle();
    await t.tap(find.text('Ağır').last);
    await t.pumpAndSettle();
    expect(find.text('Ağır (eksper)'), findsOneWidget);
    expect(d.siddetDuzeltme['on_tampon|'], 'agir');

    // değerlendirme + tamamla
    await t.scrollUntilVisible(find.text('Dosyayı tamamla'), 300);
    await t.ensureVisible(find.text('Kısmen'));
    await t.pumpAndSettle();
    await t.tap(find.text('Kısmen'));
    await t.enterText(find.widgetWithText(TextField, 'Not (AI neyi doğru / yanlış hesapladı?)'), 'Alt parça doğru bulundu');
    await t.tap(find.text('Dosyayı tamamla'));
    await t.pumpAndSettle();
    await t.tap(find.text('Tamamla'));
    await t.pumpAndSettle();
    expect(d.tamamlandi, isTrue);
    expect(d.degerlendirme, 'kismen');
    expect(d.servisSkoru, isNotNull);
    expect(find.textContaining('Tamamlandı'), findsOneWidget); // listede durum
  });
}
