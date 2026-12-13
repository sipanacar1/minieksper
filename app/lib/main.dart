import 'package:material_ui/material_ui.dart';

import 'screens/giris_ekrani.dart';
import 'state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const HasarAsistaniApp());
}

class HasarAsistaniApp extends StatelessWidget {
  const HasarAsistaniApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF1F4E79);
    return MaterialApp(
      title: 'MiniEksper',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.light),
      darkTheme: ThemeData(colorSchemeSeed: seed, useMaterial3: true, brightness: Brightness.dark),
      // Başlatma (veritabanı, demo hesaplar, kayıtlı dosyalar) sadece bir kez yapılır
      home: AppState.i.hazir ? const GirisEkrani() : FutureBuilder(
        future: AppState.i.baslat(),
        builder: (c, s) {
          if (s.hasError) return Scaffold(body: Center(child: Text('Başlatma hatası: ${s.error}')));
          if (s.connectionState != ConnectionState.done) {
            return const Scaffold(body: Center(child: CircularProgressIndicator()));
          }
          return const GirisEkrani();
        },
      ),
    );
  }
}
