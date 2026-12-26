// WEB (PWA) sürümü: veriler tarayıcıda (IndexedDB) ve Firestore'da, fotoğraflar yalnızca tarayıcıda saklanır.
// Android / Windows sürümünde bu dosyanın yerine lib/platform.dart kullanılır.
import 'dart:typed_data';
import 'package:flutter/widgets.dart';
import 'package:image_picker/image_picker.dart' show XFile;
import 'cloud.dart';
import 'inflate.dart';
import 'web_store.dart';

export 'cloud.dart' show bulutDurum;

const bool kWebPlatform = true;
bool get isDesktop => false;

String docsDir = '';
String fp(String? p) => (p == null || p.isEmpty) ? '' : p.split(RegExp(r'[\\/]')).last;

const _photoPrefix = 'foto:';
final Map<String, Uint8List> _photos = <String, Uint8List>{};

// ---- Ana veri ----
Future<String?> loadStateRaw() async {
  // Okuma hatası burada yutulmaz: null dönerse uygulama "veri yok" sanır
  await wsOpen();
  try {
    final all = await wsAllBytes(_photoPrefix);
    _photos
      ..clear()
      ..addAll(all);
  } catch (_) {} // fotoğraflar okunamazsa kayıtlar yine açılır
  return await cloudLoad();
}

void saveStateRaw(String raw) => cloudSave(raw);

// ---- Fotoğraflar ----
bool photoExists(String? p) => _photos.containsKey(fp(p));

Future<Uint8List?> photoBytes(String? p) async => _photos[fp(p)];

ImageProvider? photoProvider(String? p) {
  final b = _photos[fp(p)];
  return b == null ? null : MemoryImage(b);
}

Widget photoImage(String? p, {BoxFit? fit, ImageErrorWidgetBuilder? errorBuilder}) {
  final b = _photos[fp(p)];
  if (b == null) {
    if (errorBuilder == null) return const SizedBox();
    return Builder(builder: (c) => errorBuilder(c, 'Fotoğraf bulunamadı', StackTrace.current));
  }
  return Image.memory(b, fit: fit, errorBuilder: errorBuilder);
}

void deletePhoto(String? p) {
  final n = fp(p);
  if (n.isEmpty) return;
  _photos.remove(n);
  wsDelete('$_photoPrefix$n').catchError((_) {});
}

Future<String?> storePickedPhoto(XFile img, String key) async {
  final bytes = await img.readAsBytes();
  final name = '${key.replaceAll(RegExp(r'[^a-z0-9]'), '')}_${DateTime.now().millisecondsSinceEpoch}.jpg';
  _photos[name] = bytes;
  await wsPutBytes('$_photoPrefix$name', bytes);
  return name;
}

Future<void> clearPhotos(String keepName) async {
  for (final n in _photos.keys.toList()) {
    if (n == keepName) continue;
    _photos.remove(n);
    try {
      await wsDelete('$_photoPrefix$n');
    } catch (_) {}
  }
}

// ---- Dışa aktarma: tarayıcının indirme özelliği ----
String _mime(String name) {
  final n = name.toLowerCase();
  if (n.endsWith('.pdf')) return 'application/pdf';
  if (n.endsWith('.xlsx')) return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  if (n.endsWith('.json')) return 'application/json';
  return 'application/octet-stream';
}

Future<String?> saveExport(List<int> bytes, String name) async {
  wsDownload(Uint8List.fromList(bytes), name, _mime(name));
  return name;
}

Uint8List inflateRaw(List<int> data) => inflateRawBytes(data);
