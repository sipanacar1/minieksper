import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../state.dart';
import 'analiz_ekrani.dart';
import 'arac_ekrani.dart';
import 'foto_ekrani.dart';
import 'rapor_ekrani.dart';

/// Eksperin kendi dosyaları. Güven skoru burada GÖSTERİLMEZ (sadece admin görür).
class DosyalarEkrani extends StatelessWidget {
  const DosyalarEkrani({super.key});

  /// Dosya hangi aşamadaysa o ekranı aç.
  static Widget acilacakEkran(HasarDosyasi d) {
    if (d.rapor != null) return RaporEkrani(dosya: d);
    if (d.teklifKilitli) return AnalizEkrani(dosya: d); // teklif girildi → analiz / tespitler
    return FotoEkrani(dosya: d); // fotoğraf ekleme, oradan teklif ekranına geçilir
  }

  @override
  Widget build(BuildContext context) {
    final st = AppState.i;
    return ListenableBuilder(
      listenable: st,
      builder: (context, _) {
        final liste = st.gorunenDosyalar();
        return Scaffold(
          appBar: AppBar(
            title: Text('Dosyalarım · ${st.kullanici?['ad'] ?? ''}'),
            actions: [
              IconButton(
                tooltip: 'Çıkış',
                icon: const Icon(Icons.logout),
                onPressed: () {
                  st.cikisYap();
                  Navigator.pop(context);
                },
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            icon: const Icon(Icons.add_a_photo_outlined),
            label: const Text('Yeni dosya'),
            onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AracEkrani())),
          ),
          body: liste.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(32),
                    child: Text(
                      'Henüz hasar dosyası yok.\n\nYeni dosya: araç ve anlaşmalı servis bilgisini girin, '
                      'her hasarlı parçanın fotoğrafını çekin, servisin teklifini girin. '
                      'Analiz tamamen telefonda yapılır, internet gerekmez.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: liste.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, i) {
                    final d = liste[i];
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(child: Icon(d.tamamlandi ? Icons.check : Icons.edit_note)),
                        title: Text(d.baslik),
                        subtitle: Text('${d.tarih.day}.${d.tarih.month}.${d.tarih.year} · ${st.servisAdi(d.servisId)}\n${d.durum}'),
                        isThreeLine: true,
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => acilacakEkran(d))),
                        onLongPress: d.tamamlandi ? null : () => _sil(context, d),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }

  /// Sadece tamamlanmamış dosyalar silinebilir.
  Future<void> _sil(BuildContext context, HasarDosyasi d) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Taslak dosya silinsin mi?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Sil')),
        ],
      ),
    );
    if (ok == true) {
      AppState.i.dosyalar.remove(d);
      await AppState.i.kaydet();
    }
  }
}
