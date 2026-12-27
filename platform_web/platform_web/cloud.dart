// Firebase eşitlemesi (yalnızca web). Firestore REST API kullanır. Giriş yok; linkteki gizli kod (?k=...) yeterlidir.
import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:web/web.dart' as web;
import 'web_store.dart';

// >>> Yalnızca Proje Kimliğini doldurun <<<
const _projectId = 'talya-hafriyat-9edba';

const _root = 'projects/$_projectId/databases/(default)/documents';
const _api = 'https://firestore.googleapis.com/v1';
const _chunk = 700000; // Firestore belge sınırı 1 MiB

// Ekrandaki eşitleme göstergesi
final ValueNotifier<String> bulutDurum = ValueNotifier<String>('yerel');

String? _key, _rev, _pending;
String get _path => '$_root/paylas/$_key/veri';
bool _sync = false, _busy = false;
Timer? _timer;

class _Conflict implements Exception {}

class _Denied implements Exception {}

// ---- Firestore ----
Future<Map<String, dynamic>?> _get(String name) async {
  final r = await http.get(Uri.parse('$_api/$_path/$name'));
  if (r.statusCode == 404) return null;
  if (r.statusCode == 403) throw _Denied();
  if (r.statusCode != 200) throw StateError('Bulut okunamadı (${r.statusCode})');
  return jsonDecode(r.body) as Map<String, dynamic>;
}

// Buluttaki veri ve sürümü; bulut boşsa null.
Future<(String, String)?> _download() async {
  for (var deneme = 0; deneme < 3; deneme++) {
    final meta = await _get('meta');
    if (meta == null) return null;
    final n = int.parse(meta['fields']['n']['integerValue']);
    final tag = meta['fields']['tag']['stringValue'];
    final buf = StringBuffer();
    var ok = true;
    for (var i = 0; i < n && ok; i++) {
      final p = await _get('p$i');
      ok = p != null && p['fields']['tag']['stringValue'] == tag;
      if (ok) buf.write(p['fields']['d']['stringValue']);
    }
    if (ok) return (utf8.decode(base64Decode(buf.toString())), meta['updateTime'] as String);
  }
  throw StateError('Bulut verisi okunurken değişti');
}

// Tüm parçalar tek işlemde yazılır. Bulut, bildiğimiz sürümden farklıysa hiçbir şey yazılmaz.
Future<void> _upload(String raw) async {
  final data = base64Encode(utf8.encode(raw));
  final tag = '${DateTime.now().microsecondsSinceEpoch}';
  final n = (data.length / _chunk).ceil();
  final writes = <Map<String, dynamic>>[
    for (var i = 0; i < n; i++)
      {
        'update': {
          'name': '$_path/p$i',
          'fields': {
            'tag': {'stringValue': tag},
            'd': {'stringValue': data.substring(i * _chunk, (i + 1) * _chunk > data.length ? data.length : (i + 1) * _chunk)}
          }
        }
      },
    {
      'update': {
        'name': '$_path/meta',
        'fields': {
          'n': {'integerValue': '$n'},
          'tag': {'stringValue': tag}
        }
      },
      'currentDocument': _rev == null ? {'exists': false} : {'updateTime': _rev}
    }
  ];
  final r = await http.post(Uri.parse('$_api/$_root:commit'),
      headers: {'Content-Type': 'application/json'}, body: jsonEncode({'writes': writes}));
  if (r.statusCode == 403) throw _Denied();
  if (r.statusCode == 409 || r.body.contains('FAILED_PRECONDITION')) throw _Conflict();
  if (r.statusCode != 200) throw StateError('Buluta yazılamadı (${r.statusCode})');
  _rev = (jsonDecode(r.body)['writeResults'] as List).last['updateTime'] as String;
  await wsPutString('rev', _rev!);
}

// ---- Kaydetme ----
void cloudSave(String raw) {
  // Sıra önemli: önce yerel kayıt ve "gönderilmedi" işareti
  wsPutString('state', raw).then((_) => wsPutString('dirty', '1')).catchError((_) {
    bulutDurum.value = 'hata';
  });
  if (!_sync) {
    if (bulutDurum.value != 'gitmedi') bulutDurum.value = 'yerel';
    return;
  }
  bulutDurum.value = 'gonderiliyor';
  _pending = raw;
  _timer?.cancel();
  _timer = Timer(const Duration(seconds: 2), _flush);
}

Future<void> _flush() async {
  if (_busy || !_sync) return;
  _busy = true;
  try {
    while (_pending != null) {
      final raw = _pending!;
      _pending = null;
      try {
        await _upload(raw);
      } catch (_) {
        _pending ??= raw;
        rethrow;
      }
    }
    await wsPutString('dirty', '0');
    if (_pending == null) bulutDurum.value = 'kaydedildi';
  } on _Conflict {
    _sync = false;
    bulutDurum.value = 'gitmedi';
    web.window.alert('Başka bir cihaz veriyi değiştirmiş. Sayfayı yenileyip hangi verinin kalacağını seçin. Bu değişiklik henüz buluta gitmedi.');
  } on _Denied {
    _sync = false;
    bulutDurum.value = 'gitmedi';
    web.window.alert('Buluta yazma izni yok. Değişiklikler yalnızca bu tarayıcıda duruyor.');
  } catch (_) {
    bulutDurum.value = 'bekliyor';
    _timer = Timer(const Duration(seconds: 30), _flush); // bağlantı yoksa tekrar dene
  } finally {
    _busy = false;
  }
}

// Sekmeye geri dönüldüğünde başka cihazda değişiklik var mı bak
Future<void> _check() async {
  if (!_sync || _busy || _pending != null) return;
  try {
    final meta = await _get('meta');
    if (meta != null && meta['updateTime'] != _rev && web.window.confirm('Başka cihazda değişiklik var. Sayfa yenilensin mi?')) {
      web.window.location.reload();
    }
  } catch (_) {}
}

// ---- Açılış ekranları ----
Future<String> _ask(String text, List<String> options) {
  final c = Completer<String>();
  runApp(MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(text, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              for (final o in options)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: FilledButton(
                      onPressed: () {
                        if (!c.isCompleted) c.complete(o);
                      },
                      child: Text(o)),
                ),
            ]),
          ),
        ),
      ),
    ),
  ));
  return c.future;
}

String _summary(String raw) {
  final j = jsonDecode(raw) as Map<String, dynamic>;
  final isler = (j['isler'] ?? []) as List;
  var son = '';
  for (final r in isler) {
    final t = '${r['tarih'] ?? ''}';
    if (t.compareTo(son) > 0) son = t;
  }
  return '${isler.length} iş, ${((j['giderler'] ?? []) as List).length} gider, son iş tarihi: ${son.isEmpty ? '-' : son}';
}

void _backup(String raw) => wsDownload(utf8.encode(raw), 'yedek_bu_tarayici.json', 'application/json');

// ---- Açılış ----
Future<String?> cloudLoad() async {
  var local = await wsGetString('state');
  if (local != null) {
    try {
      jsonDecode(local) as Map<String, dynamic>;
    } catch (_) {
      _backup(local); // bozuk yerel veri dosya olarak indirilir, buluta gönderilmez
      local = null;
    }
  }
  final link = Uri.base.queryParameters['k'];
  if (link != null && link.isNotEmpty) await wsPutString('key', link);
  _key = await wsGetString('key');
  if (_key == null) {
    await _ask('Eşitleme için uygulamayı size verilen tam linkle (sonunda ?k=... olan) açın.', ['Eşitlemeden devam et']);
    return local;
  }
  _rev = await wsGetString('rev');
  final dirty = await wsGetString('dirty') == '1';

  while (true) {
    try {
      final cloud = await _download();
      if (cloud == null) {
        _rev = null;
        if (local == null) {
          await _ask('Bulut henüz boş. Önce güncel verinin olduğu tarayıcıda tam linki açıp veriyi yükleyin.', ['Eşitlemeden devam et']);
          return null;
        }
        final a = await _ask('Bulut boş. Bu tarayıcıdaki veri yüklensin mi?\n\n${_summary(local)}\n\nYalnızca güncel veri buysa yükleyin.',
            ['Yükle', 'Yükleme']);
        if (a != 'Yükle') return local;
        await _upload(local);
        await wsPutString('dirty', '0');
        _start();
        return local;
      }
      final (raw, rev) = cloud;
      if (local != null && local != raw) {
        if (dirty && _rev == rev) {
          // Bu tarayıcıda gönderilmemiş değişiklik var, bulut değişmemiş
          await _upload(local);
          await wsPutString('dirty', '0');
          _start();
          return local;
        }
        if (dirty && _rev != null) {
          final a = await _ask('Hem bu tarayıcıda hem bulutta değişiklik var.\n\nBu tarayıcı: ${_summary(local)}\nBulut: ${_summary(raw)}\n\nSeçilmeyen silinir; bu tarayıcıdaki veri ayrıca dosya olarak indirilir.',
              ['Buluttakini al', 'Bu tarayıcıdakini gönder']);
          _backup(local);
          if (a == 'Bu tarayıcıdakini gönder') {
            _rev = rev;
            await _upload(local);
            await wsPutString('dirty', '0');
            _start();
            return local;
          }
        } else if (_rev == null) {
          _backup(local); // ilk eşitleme: eski yerel veri kaybolmasın
        }
      }
      _rev = rev;
      await wsPutString('state', raw);
      await wsPutString('rev', rev);
      await wsPutString('dirty', '0');
      _start();
      return raw;
    } on _Denied {
      final a = await _ask('Erişim reddedildi.\nLinkteki kodu ve yayınlanan Firestore kurallarını kontrol edin.', ['Tekrar dene', 'Eşitlemeden devam et']);
      if (a != 'Tekrar dene') return local;
    } catch (e) {
      final a = await _ask('Buluta ulaşılamadı.\n$e', ['Tekrar dene', 'Çevrimdışı devam et']);
      if (a != 'Tekrar dene') {
        if (local == null) throw StateError('Bu cihazda kayıtlı veri yok. İnternete bağlanıp tekrar deneyin.');
        if (_rev != null) _sync = true; // bağlantı gelince gönderilir
        bulutDurum.value = 'cevrimdisi';
        _listen();
        return local;
      }
    }
  }
}

void _start() {
  _sync = true;
  bulutDurum.value = 'kaydedildi';
  _listen();
}

void _listen() {
  web.document.addEventListener(
      'visibilitychange',
      ((web.Event e) {
        if (web.document.visibilityState == 'visible') _check();
      }).toJS);
}
