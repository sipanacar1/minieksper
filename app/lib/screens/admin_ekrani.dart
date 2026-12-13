import 'package:material_ui/material_ui.dart';

import '../engine/trust.dart';
import '../state.dart';
import 'analiz_ekrani.dart';
import 'benchmark_ekrani.dart';
import 'rapor_ekrani.dart';

/// Admin (sigorta şirketi): tüm dosyalar + servis güven paneli.
class AdminEkrani extends StatelessWidget {
  const AdminEkrani({super.key});

  @override
  Widget build(BuildContext context) {
    final st = AppState.i;
    return DefaultTabController(
      length: 2,
      child: ListenableBuilder(
        listenable: st,
        builder: (context, _) => Scaffold(
          appBar: AppBar(
            title: const Text('MiniEksper · Admin'),
            bottom: const TabBar(tabs: [Tab(text: 'Dosyalar'), Tab(text: 'Servisler')]),
            actions: [
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'sim') await st.simulasyonYukle();
                  if (v == 'simsil') await st.simulasyonuSil();
                  if (v == 'bench' && context.mounted) {
                    Navigator.push(context, MaterialPageRoute(builder: (_) => const BenchmarkEkrani()));
                  }
                  if (v == 'cikis' && context.mounted) {
                    st.cikisYap();
                    Navigator.pop(context);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'sim', child: Text('Simülasyon verisi yükle')),
                  if (st.dosyalar.any((d) => d.simulasyon)) const PopupMenuItem(value: 'simsil', child: Text('Simülasyon verisini sil')),
                  const PopupMenuItem(value: 'bench', child: Text('Cihaz performans testi')),
                  const PopupMenuItem(value: 'cikis', child: Text('Çıkış')),
                ],
              ),
            ],
          ),
          body: const TabBarView(children: [_Dosyalar(), _Servisler()]),
        ),
      ),
    );
  }
}

/// Tüm dosyalar: eksper, servis, durum, servis skoru.
class _Dosyalar extends StatelessWidget {
  const _Dosyalar();

  @override
  Widget build(BuildContext context) {
    final st = AppState.i;
    final liste = st.gorunenDosyalar();
    if (liste.isEmpty) return const Center(child: Text('Henüz dosya yok. Menüden simülasyon verisi yüklenebilir.'));
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: liste.length,
      itemBuilder: (context, i) {
        final d = liste[i];
        return Card(
          child: ListTile(
            leading: CircleAvatar(child: Text(d.servisSkoru == null ? '—' : d.servisSkoru!.toStringAsFixed(0))),
            title: Text('${d.baslik}${d.simulasyon ? ' · SİM' : ''}'),
            subtitle: Text('${d.tarih.day}.${d.tarih.month}.${d.tarih.year} · ${d.eksper}\n${st.servisAdi(d.servisId)} · ${d.durum}'),
            isThreeLine: true,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => d.rapor != null ? RaporEkrani(dosya: d) : AnalizEkrani(dosya: d, salt: true)),
            ),
          ),
        );
      },
    );
  }
}

/// Servis güven paneli: servis başına dosya skorları, genel skor (EMA), servisler arası z-skoru.
class _Servisler extends StatelessWidget {
  const _Servisler();

  @override
  Widget build(BuildContext context) {
    final st = AppState.i;
    final grup = st.servisDosyalari();
    if (grup.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Henüz tamamlanmış dosya yok.\nSağ üst menüden simülasyon verisi yükleyerek paneli görebilirsiniz.',
              textAlign: TextAlign.center),
        ),
      );
    }
    final ortalama = {
      for (final e in grup.entries) e.key: e.value.map((d) => d.servisSkoru!).reduce((a, b) => a + b) / e.value.length,
    };
    final z = havuzZ(ortalama);
    return ListView(padding: const EdgeInsets.all(12), children: [
      if (st.dosyalar.any((d) => d.simulasyon))
        Card(
          color: Theme.of(context).colorScheme.tertiaryContainer,
          child: const ListTile(
            leading: Icon(Icons.science_outlined),
            title: Text('SİMÜLASYON verisi içerir'),
            subtitle: Text('Sanal servisler: dürüst, şişirici, küçümseyici, tutarsız. Gerçek veriyle kalibre edilmemiştir.'),
          ),
        ),
      for (final e in grup.entries)
        Builder(builder: (c) {
          final skorlar = e.value.map((d) => d.servisSkoru!).toList();
          final g = genelSkor(skorlar);
          final zz = z[e.key];
          final s = st.servis(e.key);
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${s?['ad']} · ${s?['ilce']}', style: Theme.of(c).textTheme.titleMedium)),
                  Text(g['yeterli'] == true ? (g['skor'] as num).toStringAsFixed(0) : '—', style: Theme.of(c).textTheme.headlineSmall),
                ]),
                Text('${skorlar.length} dosya · '
                    '${g['yeterli'] == true ? 'genel skor (EMA)' : 'yetersiz veri (en az $minDosya dosya)'}'
                    '${zz != null ? ' · servisler arası z = ${zz.toStringAsFixed(2)}' : ''}'),
                const SizedBox(height: 8),
                SizedBox(height: 60, child: CustomPaint(painter: _Cizgi(skorlar), size: Size.infinite)),
              ]),
            ),
          );
        }),
    ]);
  }
}

/// Dosya skorlarının zaman içindeki çizgisi (0–100).
class _Cizgi extends CustomPainter {
  final List<double> s;
  _Cizgi(this.s);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()..color = Colors.grey.withValues(alpha: 0.3);
    canvas.drawLine(Offset(0, size.height / 2), Offset(size.width, size.height / 2), grid);
    if (s.length < 2) return;
    final p = Path();
    for (var i = 0; i < s.length; i++) {
      final x = i / (s.length - 1) * size.width;
      final y = size.height - s[i] / 100 * size.height;
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    canvas.drawPath(p, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..color = Colors.indigo);
  }

  @override
  bool shouldRepaint(covariant _Cizgi old) => old.s != s;
}
