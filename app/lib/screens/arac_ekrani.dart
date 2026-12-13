import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../state.dart';
import 'foto_ekrani.dart';

class AracEkrani extends StatefulWidget {
  const AracEkrani({super.key});
  @override
  State<AracEkrani> createState() => _AracEkraniState();
}

class _AracEkraniState extends State<AracEkrani> {
  final _form = GlobalKey<FormState>();
  final _yil = TextEditingController();
  final _rayic = TextEditingController();
  String? model;
  String fiyatGrubu = 'yerli';
  String farTipi = 'bilinmiyor', boya = 'metalik', parcaTercihi = 'yan_sanayi';
  String? servisId; // anlaşmalı servis (zorunlu)

  static const listedeYok = '__yok__';

  @override
  Widget build(BuildContext context) {
    final st = AppState.i;
    final araclar = (st.db['araclar'] as Map).keys.cast<String>().toList()..sort();
    Widget secim<T>(String etiket, T deger, Map<T, String> ops, ValueChanged<T> f) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: DropdownButtonFormField<T>(
            initialValue: deger,
            decoration: InputDecoration(labelText: etiket, border: const OutlineInputBorder()),
            items: ops.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
            onChanged: (v) => setState(() => f(v as T)),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Araç bilgisi')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Eksper: ${st.kullanici?['ad']}', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 12),
          // Anlaşmalı servis: maliyeti servis çıkarır; onarım yeri türü (yetkili/özel/esnaf) servisten gelir.
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
              initialValue: servisId,
              isExpanded: true, // uzun servis adları kutuya sığsın
              decoration: const InputDecoration(labelText: 'Anlaşmalı servis', border: OutlineInputBorder()),
              items: [
                for (final s in st.servisler)
                  DropdownMenuItem(
                    value: s['id'] as String,
                    child: Text('${s['ad']} · ${servisTurTr[s['tur']]} · ${s['ilce']}', overflow: TextOverflow.ellipsis),
                  ),
              ],
              validator: (v) => v == null ? 'Servis seçin' : null,
              onChanged: (v) => setState(() => servisId = v),
            ),
          ),
          secim<String>('Marka / model', model ?? listedeYok,
              {listedeYok: 'Listede yok', for (final a in araclar) a: a}, (v) => model = v == listedeYok ? null : v),
          if (model == null)
            secim<String>('Fiyat grubu (model listede yoksa)', fiyatGrubu, const {
              'yerli': 'Yerli üretim / yaygın (Egea, Clio, i20 gibi)',
              'ithal_ekonomik': 'İthal ekonomik (Yaris, 208 gibi)',
              'ithal_premium': 'İthal premium (Golf, Passat, BMW gibi)',
            }, (v) => fiyatGrubu = v),
          TextFormField(
            controller: _yil,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Model yılı', border: OutlineInputBorder()),
            validator: (v) {
              if (v == null || v.isEmpty) return null;
              final y = int.tryParse(v);
              return (y == null || y < 1980 || y > 2027) ? 'Geçerli bir yıl girin' : null;
            },
          ),
          const SizedBox(height: 12),
          secim<String>('Far tipi', farTipi, const {'bilinmiyor': 'Bilinmiyor', 'halojen': 'Halojen', 'led': 'LED'}, (v) => farTipi = v),
          secim<String>('Boya', boya, const {'duz': 'Düz', 'metalik': 'Metalik', 'sedefli': 'Sedefli'}, (v) => boya = v),
          secim<String>('Parça tercihi', parcaTercihi, const {'yan_sanayi': 'Eşdeğer / yan sanayi', 'orijinal': 'Orijinal'}, (v) => parcaTercihi = v),
          TextFormField(
            controller: _rayic,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Rayiç değer (TL, isteğe bağlı)',
              helperText: 'Girilirse %60 ağır hasar eşiği kontrol edilir',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            icon: const Icon(Icons.arrow_forward),
            label: const Text('Fotoğraflara geç'),
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              final d = HasarDosyasi(
                id: DateTime.now().microsecondsSinceEpoch.toString(),
                tarih: DateTime.now(),
                eksper: st.kullanici!['ad'],
                eksperId: st.kullanici!['id'],
                servisId: servisId,
                arac: {
                  'model': model,
                  if (model == null) 'fiyat_grubu': fiyatGrubu,
                  'yil': int.tryParse(_yil.text),
                  'far_tipi': farTipi,
                  'boya': boya,
                  'parca_tercihi': parcaTercihi,
                  'servis': st.servis(servisId)!['tur'], // motor: işçilik saat ücreti
                  'rayic': double.tryParse(_rayic.text.replaceAll('.', '')),
                },
              );
              st.dosyalar.add(d);
              st.kaydet();
              Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => FotoEkrani(dosya: d)));
            },
          ),
        ]),
      ),
    );
  }
}
