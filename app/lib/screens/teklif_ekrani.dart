import 'package:material_ui/material_ui.dart';

import '../engine/cost_engine.dart';
import '../models.dart';
import '../state.dart';
import 'analiz_ekrani.dart';

/// Eksper, anlaşmalı servisin parça başı teklifini (KDV dahil TL) girer.
/// "Kaydet ve kilitle" sonrası teklif DEĞİŞTİRİLEMEZ; AI sonucu ancak bundan sonra görülür.
/// Böylece teklif AI'ya göre ayarlanamaz ve servis güven skoru yansız olur.
class TeklifEkrani extends StatefulWidget {
  final HasarDosyasi dosya;
  const TeklifEkrani({super.key, required this.dosya});
  @override
  State<TeklifEkrani> createState() => _TeklifEkraniState();
}

class _TeklifEkraniState extends State<TeklifEkrani> {
  final ctl = <String, TextEditingController>{}; // parça anahtarı → giriş alanı
  final adlar = <String, String>{}; // parça anahtarı → "Ön far (Sol)"

  @override
  void initState() {
    super.initState();
    final parcalar = AppState.i.db['parcalar'] as Map;
    for (final f in widget.dosya.fotolar) {
      final k = parcaAnahtari(f.parca, f.taraf);
      adlar[k] = parcalar[f.parca]['ad'] + (f.taraf != null ? ' (${tarafTr[f.taraf]})' : '');
      final v = widget.dosya.teklif[k];
      ctl[k] ??= TextEditingController(text: v == null ? '' : v.round().toString());
    }
  }

  double? _sayi(String s) => double.tryParse(s.replaceAll('.', '').replaceAll(',', '.').trim());

  Future<void> _kilitle() async {
    final d = widget.dosya;
    if (ctl.values.any((c) => _sayi(c.text) == null)) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Her parça için servisin tutarını girin.')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.lock_outline),
        title: const Text('Teklif kilitlensin mi?'),
        content: const Text('Kaydettikten sonra servis tutarları değiştirilemez. Ardından fotoğraflar telefonda analiz edilecek.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kaydet ve kilitle')),
        ],
      ),
    );
    if (ok != true) return;
    d.teklif = {for (final e in ctl.entries) e.key: _sayi(e.value.text)!};
    d.teklifKilitli = true;
    await AppState.i.kaydet();
    if (!mounted) return;
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => AnalizEkrani(dosya: d)));
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dosya;
    final kilitli = d.teklifKilitli;
    final toplam = ctl.values.map((c) => _sayi(c.text) ?? 0).fold<double>(0, (a, b) => a + b);
    return Scaffold(
      appBar: AppBar(title: const Text('Servis teklifi')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(AppState.i.servisAdi(d.servisId), style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          kilitli
              ? 'Teklif kilitli — değiştirilemez.'
              : 'Servisin her parça için verdiği toplam tutarı (parça + işçilik + boya, KDV dahil) girin.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        for (final e in ctl.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: e.value,
              enabled: !kilitli,
              keyboardType: TextInputType.number,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: adlar[e.key], suffixText: 'TL', border: const OutlineInputBorder()),
            ),
          ),
        Text('Teklif toplamı: ${formatTl(toplam)} TL', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 16),
        if (!kilitli)
          FilledButton.icon(onPressed: _kilitle, icon: const Icon(Icons.lock_outline), label: const Text('Kaydet ve kilitle')),
      ]),
    );
  }
}
