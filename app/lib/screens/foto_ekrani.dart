import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';

import '../models.dart';
import '../services/storage.dart';
import '../state.dart';
import 'teklif_ekrani.dart';

class FotoEkrani extends StatefulWidget {
  final HasarDosyasi dosya;
  const FotoEkrani({super.key, required this.dosya});
  @override
  State<FotoEkrani> createState() => _FotoEkraniState();
}

class _FotoEkraniState extends State<FotoEkrani> {

  Map<String, dynamic> get parcalar => AppState.i.db['parcalar'] as Map<String, dynamic>;

  Future<({String parca, String? taraf})?> _parcaSec({String? mevcutParca, String? mevcutTaraf}) {
    String? parca = mevcutParca;
    String? taraf = mevcutTaraf;
    return showModalBottomSheet<({String parca, String? taraf})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final tarafli = parca != null && parcalar[parca]['taraf'] == true;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Bu fotoğraf hangi parçaya ait?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final e in parcalar.entries)
                  ChoiceChip(
                    label: Text(e.value['ad']),
                    selected: parca == e.key,
                    onSelected: (_) => set(() {
                      parca = e.key;
                      if (e.value['taraf'] != true) taraf = null;
                    }),
                  ),
              ]),
              if (tarafli) ...[
                const SizedBox(height: 16),
                const Text('Taraf'),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  segments: const [ButtonSegment(value: 'sol', label: Text('Sol')), ButtonSegment(value: 'sag', label: Text('Sağ'))],
                  selected: {if (taraf != null) taraf!},
                  emptySelectionAllowed: true,
                  onSelectionChanged: (s) => set(() => taraf = s.isEmpty ? null : s.first),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: parca == null || (tarafli && taraf == null) ? null : () => Navigator.pop(c, (parca: parca!, taraf: taraf)),
                  child: const Text('Tamam'),
                ),
              ),
            ]),
          ),
        );
      }),
    );
  }

  Future<void> _ekle(ImageSource kaynak) async {
    if (kaynak == ImageSource.camera) {
      final devam = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.crop_free),
          title: const Text('Çekim rehberi'),
          content: const Text(
              'Hasarlı parçayı kadraja doldurun: parçanın tamamı görünsün, kenarlar kadrajın kenarlarına yakın olsun. '
              'Gün ışığında, flaşsız ve dik açıdan çekin.\n\n'
              'Hasar büyüklüğü fotoğraftaki alan oranından hesaplandığı için bu önemlidir.'),
          actions: [FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Kamerayı aç'))],
        ),
      );
      if (devam != true) return;
    }
    final x = await ImagePicker().pickImage(source: kaynak, maxWidth: 2048, imageQuality: 92);
    if (x == null || !mounted) return;
    final sec = await _parcaSec();
    if (sec == null) return;
    final dir = await Depo.medyaKlasoru();
    final hedef = '${dir.path}/foto_${DateTime.now().microsecondsSinceEpoch}.jpg';
    await File(x.path).copy(hedef);
    setState(() => widget.dosya.fotolar.add(FotoKalem(yol: hedef, parca: sec.parca, taraf: sec.taraf)));
    await AppState.i.kaydet();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dosya;
    return Scaffold(
      appBar: AppBar(title: Text('${d.baslik} · fotoğraflar')),
      body: Column(children: [
        Expanded(
          child: d.fotolar.isEmpty
              ? const Center(
                  child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('Her hasarlı parça için en az bir fotoğraf ekleyin.\nFotoğraftan sonra parçayı ve tarafı seçeceksiniz.',
                      textAlign: TextAlign.center),
                ))
              : GridView.builder(
                  padding: const EdgeInsets.all(12),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 8, crossAxisSpacing: 8),
                  itemCount: d.fotolar.length,
                  itemBuilder: (c, i) {
                    final f = d.fotolar[i];
                    final ad = parcalar[f.parca]['ad'] + (f.taraf != null ? ' (${tarafTr[f.taraf]})' : '');
                    return Card(
                      clipBehavior: Clip.antiAlias,
                      child: Stack(fit: StackFit.expand, children: [
                        Image.file(File(f.yol), fit: BoxFit.cover),
                        Positioned(
                          left: 0, right: 0, bottom: 0,
                          child: Container(
                            color: Colors.black54,
                            padding: const EdgeInsets.all(6),
                            child: Text(ad, style: const TextStyle(color: Colors.white)),
                          ),
                        ),
                        if (f.analizEdildi)
                          const Positioned(top: 6, right: 6, child: Icon(Icons.check_circle, color: Colors.lightGreenAccent)),
                        Positioned(
                          top: 0, left: 0,
                          child: IconButton(
                            icon: const Icon(Icons.edit, color: Colors.white),
                            onPressed: () async {
                              final s = await _parcaSec(mevcutParca: f.parca, mevcutTaraf: f.taraf);
                              if (s == null) return;
                              setState(() {
                                f.parca = s.parca;
                                f.taraf = s.taraf;
                              });
                              d.rapor = null;
                              await AppState.i.kaydet();
                            },
                          ),
                        ),
                      ]),
                    );
                  },
                ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: () => _ekle(ImageSource.camera), icon: const Icon(Icons.photo_camera), label: const Text('Kamera'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => _ekle(ImageSource.gallery), icon: const Icon(Icons.photo_library), label: const Text('Galeri'))),
              const SizedBox(width: 8),
              Expanded(
                // Sonraki adım: servisin teklifini gir (AI sonucu görülmeden)
                child: FilledButton.icon(
                  onPressed: d.fotolar.isEmpty
                      ? null
                      : () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => TeklifEkrani(dosya: d))),
                  icon: const Icon(Icons.request_quote_outlined),
                  label: const Text('Teklif'),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
