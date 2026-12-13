import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../state.dart';

/// Cihaz üstü performans testi: seçilen fotoğraflarda çıkarım süreleri.
/// Tezdeki "edge cihaz" ölçüm tablosu bu ekrandan alınır.
class BenchmarkEkrani extends StatefulWidget {
  const BenchmarkEkrani({super.key});
  @override
  State<BenchmarkEkrani> createState() => _BenchmarkEkraniState();
}

class _BenchmarkEkraniState extends State<BenchmarkEkrani> {
  final sureler = <int>[];
  bool calisiyor = false;
  String? hata;

  Future<void> _calistir() async {
    final secilen = await ImagePicker().pickMultiImage(limit: 30);
    if (secilen.isEmpty) return;
    setState(() {
      calisiyor = true;
      sureler.clear();
      hata = null;
    });
    try {
      final det = AppState.i.dedektor;
      await det.yukle();
      // ısınma
      await det.analiz(File(secilen.first.path));
      for (final x in secilen) {
        final r = await det.analiz(File(x.path));
        setState(() => sureler.add(r.sureMs));
      }
    } catch (e) {
      setState(() => hata = '$e');
    } finally {
      setState(() => calisiyor = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final det = AppState.i.dedektor;
    final s = [...sureler]..sort();
    final ort = s.isEmpty ? 0 : s.reduce((a, b) => a + b) / s.length;
    final med = s.isEmpty ? 0 : s[s.length ~/ 2];
    return Scaffold(
      appBar: AppBar(title: const Text('Cihaz performans testi')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Galeriden 10–30 fotoğraf seçin. İlk fotoğraf ısınma için bir kez ayrıca çalıştırılır (ölçüme dahil edilmez).'),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: calisiyor ? null : _calistir,
          icon: const Icon(Icons.speed),
          label: Text(calisiyor ? 'Ölçülüyor… (${sureler.length})' : 'Fotoğraf seç ve ölç'),
        ),
        if (hata != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(hata!, style: const TextStyle(color: Colors.red))),
        if (s.isNotEmpty)
          Card(
            margin: const EdgeInsets.only(top: 16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Model: ${det.segmentasyon ? 'YOLOv8x-seg' : 'YOLOv8x detection'} (TFLite)'),
                if (det.yuklemeMs != null) Text('Model yükleme: ${det.yuklemeMs} ms'),
                if (det.isitmaMs != null) Text('İlk (ısıtma) çıkarımı: ${det.isitmaMs} ms'),
                Text('Görüntü sayısı: ${s.length}'),
                Text('Ortalama: ${ort.toStringAsFixed(0)} ms · medyan: $med ms'),
                Text('En hızlı: ${s.first} ms · en yavaş: ${s.last} ms'),
                const SizedBox(height: 8),
                const Text('Not: süre, görüntü ön işleme + çıkarım + maske son işlemini içerir (eklentinin predict çağrısı).'),
              ]),
            ),
          ),
      ]),
    );
  }
}
