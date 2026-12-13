import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../state.dart';
import 'rapor_ekrani.dart';

/// Tespitleri (modelin işaretlediği görseller) gösterir. Eksper yanlış tespiti silebilir,
/// yüzey hasarında çizik/göçük, eksik parçada alt parça/panel seçebilir.
/// [salt] = true: sadece görüntüleme (admin veya tamamlanmış dosya).
class AnalizEkrani extends StatefulWidget {
  final HasarDosyasi dosya;
  final bool salt;
  const AnalizEkrani({super.key, required this.dosya, this.salt = false});
  @override
  State<AnalizEkrani> createState() => _AnalizEkraniState();
}

class _AnalizEkraniState extends State<AnalizEkrani> {
  String? durum; // analiz sürerken ilerleme metni

  @override
  void initState() {
    super.initState();
    // Teklif kilitlendikten sonra ilk açılışta fotoğrafları telefondaki modelle analiz et
    if (!widget.salt && widget.dosya.fotolar.any((f) => !f.analizEdildi)) _analiz();
  }

  Future<void> _analiz() async {
    setState(() => durum = 'Model hazırlanıyor…');
    try {
      await AppState.i.fotolariAnalizEt(widget.dosya, (m) => setState(() => durum = m));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Analiz hatası: $e')));
    }
    if (mounted) setState(() => durum = null);
  }

  static const renkler = {
    'broken_light': Colors.orange,
    'lost_parts': Colors.purple,
    'surface_damage': Colors.red,
    'punctured': Colors.blue,
    'broken_glass': Colors.teal,
  };

  @override
  Widget build(BuildContext context) {
    final d = widget.dosya;
    final st = AppState.i;
    final parcalar = st.db['parcalar'] as Map;
    final duzenle = !widget.salt && !d.tamamlandi;
    if (durum != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Analiz')),
        body: Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(durum!),
        ])),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Tespitler')),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              'Model: ${st.dedektor.segmentasyon ? 'YOLOv8x-seg (maske)' : 'YOLOv8x detection (kutu, yedek mod)'} · '
              'cihaz üstü TFLite'
              '${st.dedektor.yuklemeMs != null ? ' · yükleme ${st.dedektor.yuklemeMs} ms' : ''}',
            ),
          ),
        ),
        for (final f in d.fotolar) ...[
          const SizedBox(height: 8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                title: Text(parcalar[f.parca]['ad'] + (f.taraf != null ? ' (${tarafTr[f.taraf]})' : '')),
                subtitle: Text('${f.tespitler.where((t) => !t.silindi).length} tespit'
                    '${f.sureMs != null ? ' · çıkarım ${f.sureMs} ms' : ''}'),
              ),
              if (f.yol.isNotEmpty)
                AspectRatio(
                  aspectRatio: 4 / 3,
                  child: Stack(fit: StackFit.expand, children: [
                    Image.file(File(f.yol), fit: BoxFit.contain),
                    if (f.maskeYol != null) Opacity(opacity: 0.55, child: Image.file(File(f.maskeYol!), fit: BoxFit.contain)),
                    LayoutBuilder(builder: (c, box) => FutureBuilder<Size>(
                          future: _resimBoyutu(f.yol),
                          builder: (c, s) => s.hasData
                              ? CustomPaint(painter: _KutuCizer(f.tespitler, s.data!, renkler))
                              : const SizedBox(),
                        )),
                  ]),
                ),
              for (final t in f.tespitler) ...[
                ListTile(
                  dense: true,
                  leading: Icon(Icons.square, color: renkler[t.sinif]),
                  title: Text('${sinifTr[t.sinif]} · %${(t.guven * 100).round()}',
                      style: TextStyle(decoration: t.silindi ? TextDecoration.lineThrough : null)),
                  subtitle: t.silindi
                      ? const Text('Eksper tarafından silindi')
                      : Text('Alan oranı %${(t.oran * 100).toStringAsFixed(1)}'
                          '${t.uzama != null ? ' · uzama ${t.uzama!.toStringAsFixed(1)}' : ''}'
                          '${t.altTip != null ? ' · eksper: ${t.altTip == 'cizik' ? 'çizik' : 'göçük'}' : ''}'
                          '${t.sinif == 'lost_parts' ? (t.kapsam == 'panel' ? ' · parçanın tamamı' : ' · alt parça') : ''}'),
                  trailing: !duzenle
                      ? null
                      : IconButton(
                          tooltip: t.silindi ? 'Geri al' : 'Yanlış tespit — sil',
                          icon: Icon(t.silindi ? Icons.undo : Icons.delete_outline),
                          onPressed: () => setState(() => t.silindi = !t.silindi),
                        ),
                ),
                // Eksper düzeltmeleri: yüzey hasarında çizik/göçük, eksik parçada alt parça/tamamı
                if (duzenle && !t.silindi && (t.sinif == 'surface_damage' || t.sinif == 'lost_parts'))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                    child: t.sinif == 'surface_damage'
                        ? SegmentedButton<String>(
                            segments: const [ButtonSegment(value: 'cizik', label: Text('Çizik')), ButtonSegment(value: 'gocuk', label: Text('Göçük'))],
                            selected: {?t.altTip},
                            emptySelectionAllowed: true,
                            showSelectedIcon: false,
                            onSelectionChanged: (s) => setState(() => t.altTip = s.isEmpty ? null : s.first),
                          )
                        : SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'alt_parca', label: Text('Alt parça')),
                              ButtonSegment(value: 'panel', label: Text('Parçanın tamamı')),
                            ],
                            selected: {t.kapsam ?? 'alt_parca'},
                            showSelectedIcon: false,
                            onSelectionChanged: (s) => setState(() => t.kapsam = s.first),
                          ),
                  ),
              ],
            ]),
          ),
        ],
      ]),
      floatingActionButton: !duzenle ? null : FloatingActionButton.extended(
        icon: const Icon(Icons.receipt_long),
        label: const Text('Ön değerlendirme raporu'),
        onPressed: () async {
          st.raporOlustur(d);
          await st.kaydet();
          if (!context.mounted) return;
          Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => RaporEkrani(dosya: d)));
        },
      ),
    );
  }

  static final Map<String, Size> _boyutOnbellek = {};
  Future<Size> _resimBoyutu(String yol) async {
    if (_boyutOnbellek.containsKey(yol)) return _boyutOnbellek[yol]!;
    final img = await decodeImageFromList(await File(yol).readAsBytes());
    return _boyutOnbellek[yol] = Size(img.width.toDouble(), img.height.toDouble());
  }
}

class _KutuCizer extends CustomPainter {
  final List<Tespit> tespitler;
  final Size resim;
  final Map<String, Color> renkler;
  _KutuCizer(this.tespitler, this.resim, this.renkler);

  @override
  void paint(Canvas canvas, Size size) {
    // BoxFit.contain yerleşimi
    final s = (size.width / resim.width).clamp(0.0, size.height / resim.height);
    final w = resim.width * s, h = resim.height * s;
    final ox = (size.width - w) / 2, oy = (size.height - h) / 2;
    for (final t in tespitler.where((t) => !t.silindi)) {
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = renkler[t.sinif] ?? Colors.red;
      canvas.drawRect(Rect.fromLTRB(ox + t.kutu[0] * w, oy + t.kutu[1] * h, ox + t.kutu[2] * w, oy + t.kutu[3] * h), p);
    }
  }

  @override
  bool shouldRepaint(covariant _KutuCizer old) => true;
}
