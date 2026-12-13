import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../models.dart';

/// Basit JSON dosya deposu (cihazda, çevrimdışı).
class Depo {
  static Future<File> _dosya() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/hasar_dosyalari.json');
  }

  static Future<Directory> medyaKlasoru() async {
    final dir = await getApplicationDocumentsDirectory();
    final d = Directory('${dir.path}/medya');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<List<HasarDosyasi>> yukle() async {
    final f = await _dosya();
    if (!await f.exists()) return [];
    try {
      final list = jsonDecode(await f.readAsString()) as List;
      return list.map((e) => HasarDosyasi.fromJson(Map<String, dynamic>.from(e))).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> kaydet(List<HasarDosyasi> dosyalar) async {
    final f = await _dosya();
    f.writeAsStringSync(jsonEncode(dosyalar.map((d) => d.toJson()).toList())); // küçük dosya, senkron yazım
  }
}
