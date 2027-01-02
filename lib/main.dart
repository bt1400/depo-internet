// WEB (PWA) SÜRÜMÜ: dosyadan yedek yükleme ve tarayıcıdan konum var; bildirim, parmak izi ve yazıcı yok.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:file_selector/file_selector.dart' as fs;
import 'package:web/web.dart' as web;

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
  // Tarayıcı ilk seferde konum izni ister; izin yoksa veya alınamazsa null döner
  static Future<List<double>?> location() async {
    final c = Completer<List<double>?>();
    void bitir(List<double>? v) {
      if (!c.isCompleted) c.complete(v);
    }

    try {
      web.window.navigator.geolocation.getCurrentPosition(
        ((web.GeolocationPosition p) {
          bitir([p.coords.latitude.toDouble(), p.coords.longitude.toDouble()]);
        }).toJS,
        ((web.GeolocationPositionError e) {
          bitir(null);
        }).toJS,
        web.PositionOptions(enableHighAccuracy: true, timeout: 15000, maximumAge: 0),
      );
    } catch (_) {
      bitir(null);
    }
    // İzin penceresi yanıtsız kalırsa beklemede kalmasın
    return c.future.timeout(const Duration(seconds: 40), onTimeout: () => null);
  }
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
