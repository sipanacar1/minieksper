import 'package:material_ui/material_ui.dart';

import '../state.dart';
import 'admin_ekrani.dart';
import 'dosyalar_ekrani.dart';

/// Giriş: eksper → kendi dosyaları, admin → yönetim paneli.
class GirisEkrani extends StatefulWidget {
  const GirisEkrani({super.key});
  @override
  State<GirisEkrani> createState() => _GirisEkraniState();
}

class _GirisEkraniState extends State<GirisEkrani> {
  final _ad = TextEditingController();
  final _sifre = TextEditingController();
  String? hata;

  void _giris() {
    final st = AppState.i;
    if (!st.girisYap(_ad.text, _sifre.text)) {
      setState(() => hata = 'Kullanıcı adı veya şifre hatalı');
      return;
    }
    _sifre.clear();
    setState(() => hata = null);
    Navigator.push(context, MaterialPageRoute(builder: (_) => st.admin ? const AdminEkrani() : const DosyalarEkrani()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.all(24), children: [
          const SizedBox(height: 32),
          Icon(Icons.car_crash_outlined, size: 72, color: cs.primary),
          const SizedBox(height: 8),
          Text('MiniEksper', textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
          const Text('Cihaz üstü araç hasar ön değerlendirme', textAlign: TextAlign.center),
          const SizedBox(height: 32),
          TextField(
            controller: _ad,
            decoration: const InputDecoration(labelText: 'Kullanıcı adı', border: OutlineInputBorder()),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _sifre,
            obscureText: true,
            decoration: InputDecoration(labelText: 'Şifre', border: const OutlineInputBorder(), errorText: hata),
            onSubmitted: (_) => _giris(),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: _giris, child: const Text('Giriş yap')),
          const SizedBox(height: 32),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Demo hesapları\n'
                'Eksper: eksper1 / eksper2026  ·  eksper2 / eksper2026\n'
                'Admin (sigorta şirketi): admin / admin2026',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}
