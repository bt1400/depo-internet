// WEB (PWA) SÜRÜMÜ: dosyadan yedek yükleme var; bildirim, parmak izi, konum ve yazıcı yok.
import 'dart:convert';
import 'package:file_selector/file_selector.dart' as fs;

class NotifItem {
  final int id;
  final DateTime at;
  final String title, body;
  NotifItem(this.id, this.at, this.title, this.body);
}

class Nat {
  static const bool full = false;
  static const bool files = true;
  static const String ad = 'Web';
  static const bool print = false;
  static Future<bool> printPdf(List<int> bytes, String name) async => false;
  static Future<bool> printDirect(List<int> bytes, String name) async => false;
  static Future<void> init() async {}
  static Future<void> reschedule(List<NotifItem> items) async {}
  static Future<bool> bioAvailable() async => false;
  static Future<bool> bioAuth(String reason) async => false;
  static Future<List<double>?> location() async => null;
  static Future<String?> pickJson() async {
    try {
      final f = await fs.openFile();
      if (f == null) return null;
      if (f.name.toLowerCase().endsWith('.xlsx')) return 'XLSX64:${base64Encode(await f.readAsBytes())}';
      return await f.readAsString();
    } catch (_) {
      return null;
    }
  }
}
