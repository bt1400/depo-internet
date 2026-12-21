// Tarayıcı depolaması (IndexedDB) ve dosya indirme. Yalnızca web (PWA) sürümünde kullanılır.
import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';
import 'package:web/web.dart' as web;

const _dbName = 'istakip_pwa';
const _store = 'kv';
web.IDBDatabase? _db;

Future<JSAny?> _await(web.IDBRequest r) {
  final c = Completer<JSAny?>();
  r.onsuccess = ((web.Event e) {
    c.complete(r.result);
  }).toJS;
  r.onerror = ((web.Event e) {
    c.completeError(StateError('Tarayıcı depolama hatası'));
  }).toJS;
  return c.future;
}

Future<web.IDBDatabase> _open() {
  final cur = _db;
  if (cur != null) return Future.value(cur);
  final done = Completer<web.IDBDatabase>();
  final req = web.window.indexedDB.open(_dbName, 1);
  req.onupgradeneeded = ((web.Event e) {
    final db = req.result as web.IDBDatabase;
    if (!db.objectStoreNames.contains(_store)) db.createObjectStore(_store);
  }).toJS;
  req.onsuccess = ((web.Event e) {
    final db = req.result as web.IDBDatabase;
    _db = db;
    done.complete(db);
  }).toJS;
  req.onerror = ((web.Event e) {
    done.completeError(StateError('Tarayıcı depolaması açılamadı'));
  }).toJS;
  return done.future;
}

Future<void> _write(void Function(web.IDBObjectStore s) f) async {
  final db = await _open();
  final tx = db.transaction(_store.toJS, 'readwrite');
  final c = Completer<void>();
  tx.oncomplete = ((web.Event e) {
    if (!c.isCompleted) c.complete();
  }).toJS;
  tx.onerror = ((web.Event e) {
    if (!c.isCompleted) c.completeError(StateError('Kayıt yazılamadı'));
  }).toJS;
  tx.onabort = ((web.Event e) {
    if (!c.isCompleted) c.completeError(StateError('Kayıt yazılamadı'));
  }).toJS;
  f(tx.objectStore(_store));
  return c.future;
}

/// Tarayıcıdan, verilerin otomatik silinmemesi için kalıcı depolama ister.
Future<void> wsRequestPersist() async {
  try {
    await web.window.navigator.storage.persist().toDart;
  } catch (_) {}
}

Future<void> wsOpen() async {
  await _open();
  await wsRequestPersist();
}

Future<String?> wsGetString(String key) async {
  final db = await _open();
  final r = db.transaction(_store.toJS, 'readonly').objectStore(_store).get(key.toJS);
  final v = await _await(r);
  if (v.isUndefinedOrNull) return null;
  return (v as JSString).toDart;
}

Future<void> wsPutString(String key, String value) => _write((s) {
      s.put(value.toJS, key.toJS);
    });

Future<void> wsPutBytes(String key, Uint8List value) => _write((s) {
      s.put(value.toJS, key.toJS);
    });

Future<void> wsDelete(String key) => _write((s) {
      s.delete(key.toJS);
    });

/// Anahtarı [prefix] ile başlayan tüm ikili kayıtları (ön ek olmadan anahtar adıyla) getirir.
Future<Map<String, Uint8List>> wsAllBytes(String prefix) async {
  final db = await _open();
  final store = db.transaction(_store.toJS, 'readonly').objectStore(_store);
  final fk = _await(store.getAllKeys());
  final fv = _await(store.getAll());
  final keys = (await fk as JSArray).toDart;
  final vals = (await fv as JSArray).toDart;
  final out = <String, Uint8List>{};
  for (var i = 0; i < keys.length && i < vals.length; i++) {
    try {
      final k = (keys[i] as JSString).toDart;
      final v = vals[i];
      if (k.startsWith(prefix) && !v.isUndefinedOrNull) {
        out[k.substring(prefix.length)] = Uint8List.fromList((v as JSUint8Array).toDart);
      }
    } catch (_) {}
  }
  return out;
}

/// Dosyayı tarayıcının indirme özelliğiyle kaydeder.
void wsDownload(Uint8List bytes, String name, String mime) {
  final blob = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: mime));
  final url = web.URL.createObjectURL(blob);
  final a = web.document.createElement('a') as web.HTMLAnchorElement;
  a.href = url;
  a.download = name;
  a.style.display = 'none';
  web.document.body!.append(a);
  a.click();
  a.remove();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}
