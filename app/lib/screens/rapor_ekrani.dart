import 'package:material_ui/material_ui.dart';

import '../engine/cost_engine.dart';
import '../models.dart';
import '../state.dart';
import 'analiz_ekrani.dart';

/// AI ön değerlendirme raporu. Üç kullanım:
/// - Eksper (dosya açık): şiddeti düzeltir, AI hakkında değerlendirme yazar, dosyayı tamamlar.
/// - Eksper (dosya tamamlandı): sadece okur.
/// - Admin: ek olarak servis güven skorunu ve kalem bazlı sapma bayraklarını görür.
/// Güven skoru ekspere HİÇBİR modda gösterilmez.
class RaporEkrani extends StatefulWidget {
  final HasarDosyasi dosya;
  const RaporEkrani({super.key, required this.dosya});
  @override
  State<RaporEkrani> createState() => _RaporEkraniState();
}

class _RaporEkraniState extends State<RaporEkrani> {
  final st = AppState.i;
  late final _not = TextEditingController(text: widget.dosya.eksperNotu);
  String? degerlendirme;

  HasarDosyasi get d => widget.dosya;
  bool get duzenle => !st.admin && !d.tamamlandi;

  @override
  void initState() {
    super.initState();
    degerlendirme = d.degerlendirme;
  }

  String _tl(List r) => '${formatTl(r[0])} – ${formatTl(r[1])} TL';

  /// Eksperin şiddet düzeltmesi → rapor yeniden hesaplanır ('model' = düzeltmeyi kaldır).
  Future<void> _siddet(Map k, String s) async {
    final key = parcaAnahtari(k['parca'], k['taraf']);
    if (s == 'model') {
      d.siddetDuzeltme.remove(key);
    } else {
      d.siddetDuzeltme[key] = s;
    }
    st.raporOlustur(d);
    await st.kaydet();
    setState(() {});
  }

  Future<void> _tamamla() async {
    if (degerlendirme == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('AI sonucu hakkında bir değerlendirme seçin.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Dosya tamamlansın mı?'),
        content: const Text('Tamamlanan dosya bir daha düzenlenemez.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Tamamla')),
        ],
      ),
    );
    if (ok != true) return;
    d.degerlendirme = degerlendirme;
    d.eksperNotu = _not.text.trim();
    d.tamamlandi = true;
    st.servisSkoruHesapla(d); // sadece admin görür
    await st.kaydet();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Dosya tamamlandı.')));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final r = d.rapor!;
    final kalemler = (r['kalemler'] as List).cast<Map>();
    final cs = Theme.of(context).colorScheme;
    final ts = Theme.of(context).textTheme;
    // Admin: tamamlanmış dosyada servis skoru ve kalem bayrakları
    final skor = st.admin && d.tamamlandi ? st.servisSkoruHesapla(d) : null;
    final bayraklar = (skor?['kalem_bayraklari'] as List?) ?? List.filled(kalemler.length, null);
    final teklifToplam = d.teklif.values.fold<double>(0, (a, b) => a + b);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ön değerlendirme'),
        actions: [
          IconButton(
            tooltip: duzenle ? 'Tespitleri düzenle' : 'İşaretli görseller',
            icon: Icon(duzenle ? Icons.tune : Icons.image_search),
            onPressed: () => duzenle
                ? Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => AnalizEkrani(dosya: d)))
                : Navigator.push(context, MaterialPageRoute(builder: (_) => AnalizEkrani(dosya: d, salt: true))),
          ),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
        if (st.admin) _AdminBaslik(d: d, skor: skor),
        Card(
          color: cs.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.baslik, style: ts.titleLarge),
              Text(st.servisAdi(d.servisId)),
              const SizedBox(height: 8),
              Text('AI tahmini toplam (KDV dahil)', style: ts.labelLarge),
              Text(_tl(r['toplam_kdv_dahil']), style: ts.headlineSmall),
              Text('Model belirsizliği dahil: ${_tl(r['toplam_genis_kdv_dahil'])}'),
              if (d.teklif.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Servis teklifi toplamı: ${formatTl(teklifToplam)} TL', style: ts.titleSmall),
              ],
            ]),
          ),
        ),
        for (final b in (r['bayraklar'] as List))
          Card(color: cs.errorContainer, child: ListTile(leading: const Icon(Icons.flag), title: Text('$b'))),
        for (var i = 0; i < kalemler.length; i++)
          _Kalem(
            k: kalemler[i],
            tl: _tl,
            teklif: d.teklif[parcaAnahtari(kalemler[i]['parca'], kalemler[i]['taraf'])],
            bayrak: bayraklar[i] as Map?,
            onSiddet: duzenle ? (s) => _siddet(kalemler[i], s) : null,
          ),
        const SizedBox(height: 8),
        for (final u in (r['uyarilar'] as List))
          Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text('• $u', style: ts.bodySmall)),
        const SizedBox(height: 16),
        // Eksperin AI hakkındaki değerlendirmesi
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Eksper değerlendirmesi', style: ts.titleMedium),
              const SizedBox(height: 8),
              if (duzenle) ...[
                SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(value: 'dogru', label: Text('Doğru')),
                    ButtonSegment(value: 'kismen', label: Text('Kısmen')),
                    ButtonSegment(value: 'hatali', label: Text('Hatalı')),
                  ],
                  selected: {?degerlendirme},
                  emptySelectionAllowed: true,
                  onSelectionChanged: (s) => setState(() => degerlendirme = s.isEmpty ? null : s.first),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _not,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Not (AI neyi doğru / yanlış hesapladı?)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: _tamamla, icon: const Icon(Icons.task_alt), label: const Text('Dosyayı tamamla')),
              ] else ...[
                Text(degerlendirmeTr[d.degerlendirme] ?? 'Henüz değerlendirilmedi'),
                if (d.eksperNotu.isNotEmpty) Text('Not: ${d.eksperNotu}', style: ts.bodyMedium),
              ],
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Admin: eksper, servis ve dosya servis güven skoru.
class _AdminBaslik extends StatelessWidget {
  final HasarDosyasi d;
  final Map<String, dynamic>? skor;
  const _AdminBaslik({required this.d, required this.skor});

  @override
  Widget build(BuildContext context) {
    final ts = Theme.of(context).textTheme;
    final e = (skor?['egilim'] as num?)?.toDouble() ?? 0;
    return Card(
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Servis güven skoru', style: ts.labelLarge),
              Text('Eksper: ${d.eksper}${d.simulasyon ? ' · SİMÜLASYON' : ''}', style: ts.bodySmall),
              if (skor != null)
                Text(e > 0.3 ? 'Eğilim: AI aralığının üstünde (şişirme)' : e < -0.3 ? 'Eğilim: AI aralığının altında' : 'Belirgin yön yok',
                    style: ts.bodySmall),
              if (skor == null) Text('Dosya henüz tamamlanmadı', style: ts.bodySmall),
            ]),
          ),
          Text(skor == null ? '—' : (skor!['skor'] as num).toStringAsFixed(0), style: ts.displaySmall),
        ]),
      ),
    );
  }
}

class _Kalem extends StatelessWidget {
  final Map k;
  final String Function(List) tl;
  final double? teklif; // servisin bu parça için tutarı
  final Map? bayrak; // sadece admin: {d, yon, bayrak}
  final void Function(String)? onSiddet; // sadece eksper (dosya açıkken)
  const _Kalem({required this.k, required this.tl, this.teklif, this.bayrak, this.onSiddet});

  static const renk = {'yesil': Colors.green, 'sari': Colors.amber, 'kirmizi': Colors.red};

  @override
  Widget build(BuildContext context) {
    final taraf = k['taraf'] != null ? ' (${tarafTr[k['taraf']]})' : '';
    final ts = Theme.of(context).textTheme;
    if (k['islem'] == null) {
      return Card(child: ListTile(title: Text('${k['parca_ad']}$taraf'), subtitle: Text((k['notlar'] as List).join('\n'))));
    }
    Widget satir(String a, List? r) => r == null
        ? const SizedBox.shrink()
        : Padding(padding: const EdgeInsets.only(top: 2), child: Row(children: [SizedBox(width: 72, child: Text(a)), Flexible(child: Text(tl(r)))]));
    final siniflar = (k['siniflar'] as List).map((s) => sinifTr[s] ?? s).join(', ');
    final altTip = {'cizik': ' · çizik benzeri', 'gocuk': ' · göçük benzeri'}[k['alt_tip']] ?? '';
    final siddetYazi = '${siddetTr[k['siddet']] ?? k['siddet']}${k['siddet_kaynagi'] == 'eksper' ? ' (eksper)' : ''}';
    final siddetCip = Chip(label: Text(siddetYazi), visualDensity: VisualDensity.compact);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('${k['parca_ad']}$taraf', style: ts.titleMedium)),
            // Eksper şiddete dokunarak düzeltebilir (derinlik fotoğraftan ölçülemiyor)
            onSiddet == null
                ? siddetCip
                : PopupMenuButton<String>(
                    tooltip: 'Şiddeti düzelt',
                    onSelected: onSiddet,
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'hafif', child: Text('Hafif')),
                      PopupMenuItem(value: 'orta', child: Text('Orta')),
                      PopupMenuItem(value: 'agir', child: Text('Ağır')),
                      PopupMenuItem(value: 'model', child: Text('Modelin tahminine dön')),
                    ],
                    child: siddetCip,
                  ),
          ]),
          Text('$siniflar$altTip · alan %${((k['oran'] as num) * 100).toStringAsFixed(1)}', style: ts.bodySmall),
          const SizedBox(height: 6),
          Text(k['islem_ad'], style: ts.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
          if ((k['alternatifler'] as List).isNotEmpty) Text('Alternatif: ${(k['alternatifler'] as List).join(', ')}', style: ts.bodySmall),
          const SizedBox(height: 6),
          satir('Parça', k['parca_bedeli']),
          satir('İşçilik', k['iscilik']),
          satir('Boya', k['boya']),
          const Divider(),
          Row(children: [
            const SizedBox(width: 72, child: Text('AI', style: TextStyle(fontWeight: FontWeight.bold))),
            Flexible(child: Text(tl(k['toplam']), style: const TextStyle(fontWeight: FontWeight.bold))),
          ]),
          Text('Belirsizlikle: ${tl(k['toplam_genis'])} · fiyat güveni: ${k['fiyat_guveni']}', style: ts.bodySmall),
          if (teklif != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(children: [
                if (bayrak != null) Icon(Icons.circle, size: 12, color: renk[bayrak!['bayrak']]),
                if (bayrak != null) const SizedBox(width: 6),
                Text('Servis: ${formatTl(teklif!)} TL'),
                if (bayrak != null && bayrak!['yon'] != 0)
                  Flexible(child: Text(bayrak!['yon'] == 1 ? '  · aralığın üstünde' : '  · aralığın altında', style: ts.bodySmall)),
              ]),
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Kaynak ve notlar', style: ts.bodySmall),
            children: [
              for (final s in (k['fiyat_kaynagi'] as List)) Align(alignment: Alignment.centerLeft, child: Text('Kaynak: $s', style: ts.bodySmall)),
              for (final n in (k['notlar'] as List)) Align(alignment: Alignment.centerLeft, child: Text('⚠ $n', style: ts.bodySmall)),
            ],
          ),
        ]),
      ),
    );
  }
}
