// TELEFON / MASAÜSTÜ (Android, Windows) için dosya tabanlı depolama.
// Web (PWA) sürümünde bu dosyanın yerine platform_web/platform.dart kullanılır.
import 'dart:io' show Directory, File, Platform, ZLibCodec;
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

const bool kWebPlatform = false;
// Telefon / masaüstünde bulut eşitlemesi yok; gösterge gizlenir
final ValueNotifier<String> bulutDurum = ValueNotifier<String>('');
bool get isDesktop => Platform.isMacOS || Platform.isWindows || Platform.isLinux;

String docsDir = '';
late File _f;

// Kayıtlı foto yolunu (eski mutlak yol olsa bile) bugünkü uygulama klasörüne çevirir
String fp(String? p) => (p == null || p.isEmpty) ? '' : '$docsDir/fotolar/${p.split(RegExp(r'[\\/]')).last}';

// ---- Ana veri dosyası ----
// Kayıtlı veri varsa metnini, yoksa null döner.
Future<String?> loadStateRaw() async {
  final dir = isDesktop ? await getApplicationSupportDirectory() : await getApplicationDocumentsDirectory();
  docsDir = dir.path;
  _f = File('${dir.path}/veri_v2.json');
  if (await _f.exists()) return await _f.readAsString();
  return null;
}

void saveStateRaw(String raw) {
  _f.writeAsString(raw);
}

// ---- Fotoğraflar ----
bool photoExists(String? p) => p != null && p.isNotEmpty && File(fp(p)).existsSync();

Future<Uint8List?> photoBytes(String? p) async {
  try {
    if (p == null || p.isEmpty) return null;
    final f = File(fp(p));
    if (!await f.exists()) return null;
    return await f.readAsBytes();
  } catch (_) {
    return null;
  }
}

ImageProvider? photoProvider(String? p) => photoExists(p) ? FileImage(File(fp(p))) : null;

Widget photoImage(String? p, {BoxFit? fit, ImageErrorWidgetBuilder? errorBuilder}) => Image.file(File(fp(p)), fit: fit, errorBuilder: errorBuilder);

void deletePhoto(String? p) {
  try {
    File(fp(p)).deleteSync();
  } catch (_) {}
}

// Seçilen fotoğrafı uygulama klasörüne kopyalar, kayıtlı yolunu döner.
Future<String?> storePickedPhoto(XFile img, String key) async {
  final d = Directory('$docsDir/fotolar');
  if (!await d.exists()) await d.create(recursive: true);
  final dest = '${d.path}/${key.replaceAll(RegExp(r'[^a-z0-9]'), '')}_${DateTime.now().millisecondsSinceEpoch}.jpg';
  await File(img.path).copy(dest);
  return dest;
}

// keepName dışındaki tüm fotoğrafları siler
Future<void> clearPhotos(String keepName) async {
  try {
    final d = Directory('$docsDir/fotolar');
    if (d.existsSync()) {
      for (final f in d.listSync()) {
        if (f is File && f.path.split(RegExp(r'[\\/]')).last != keepName) f.deleteSync();
      }
    }
  } catch (_) {}
}

// ---- Dışa aktarma (PDF / Excel / yedek) ----
// Bilgisayarda İndirilenler klasörüne kaydedip yolu döner; telefonda paylaşım menüsünü açar (null döner).
Future<String?> saveExport(List<int> bytes, String name) async {
  if (isDesktop) {
    final dir = await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes);
    try {
      await launchUrl(Uri.file(f.path));
    } catch (_) {}
    return f.path;
  }
  final dir = await getTemporaryDirectory();
  final f = File('${dir.path}/$name');
  await f.writeAsBytes(bytes);
  await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], subject: name));
  return null;
}

// ---- Excel (.xlsx) içindeki sıkıştırılmış verileri açma ----
Uint8List inflateRaw(List<int> data) => Uint8List.fromList(ZLibCodec(raw: true).decode(data));
