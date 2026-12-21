// lib/sync.dart  -  Web sürümü için Firestore eşitlemesi
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';

// Kayıt kayıt eşitlenen listeler (her kaydın 'id' alanı var)
const _listeler = ['isler', 'giderler', 'mazot', 'bakim', 'isfoto', 'personel', 'puantaj', 'puantur', 'cek', 'belge', 'avans'];

class Sync {
  static final Map<String, String> _son = {}; // belge kimliği -> JSON
  static bool _hazir = false;
  static bool _dinliyor = false;

  static Future<void> init() => Firebase.initializeApp(
          options: const FirebaseOptions(
        apiKey: 'AIzaSyD4JVW6rvPiJP-Z-XXsW6_hBBtJuM0FdWg',
        authDomain: 'talya-hafriyat-9edba.firebaseapp.com',
        projectId: 'talya-hafriyat-9edba',
        messagingSenderId: '198035853354',
        appId: '1:198035853354:web:c671a0e525d5b7e4a83353',
      ));

  static CollectionReference<Map<String, dynamic>> get _col => FirebaseFirestore.instance.collection('veri');

  static Map<String, String> _parcala(String raw) {
    final out = <String, String>{};
    (jsonDecode(raw) as Map<String, dynamic>).forEach((alan, deger) {
      if (alan == 'ayar') return; // PIN ve ayarlar cihazda kalır
      if (_listeler.contains(alan)) {
        for (final r in deger as List) {
          out['${alan}__${Uri.encodeComponent('${r['id']}')}'] = jsonEncode(r);
        }
      } else {
        out[alan] = jsonEncode(deger);
      }
    });
    return out;
  }

  // Yalnızca değişen kayıtları buluta yazar
  static Future<void> kaydet(String raw) async {
    if (!_hazir) return;
    final yeni = _parcala(raw);
    final degisen = yeni.keys.where((k) => _son[k] != yeni[k]).toList();
    final silinen = _son.keys.where((k) => !yeni.containsKey(k)).toList();
    _son
      ..clear()
      ..addAll(yeni);
    final isler = [...degisen, ...silinen];
    for (var i = 0; i < isler.length; i += 400) {
      final b = FirebaseFirestore.instance.batch();
      for (final k in isler.skip(i).take(400)) {
        if (yeni.containsKey(k)) {
          b.set(_col.doc(k), {'alan': k.split('__').first, 'v': yeni[k]});
        } else {
          b.delete(_col.doc(k));
        }
      }
      b.commit().catchError((e) => debugPrint('Eşitleme hatası: $e'));
    }
  }

  // Buluttaki değişiklikleri dinler
  static void dinle(String Function() yerel, void Function(String) uygula) {
    if (_dinliyor) return;
    _dinliyor = true;
    _col.snapshots().listen((s) {
      if (!_hazir) {
        if (s.metadata.isFromCache) return; // sunucu cevabını bekle
        _hazir = true;
        if (s.docs.isEmpty) {
          kaydet(yerel()); // ilk kurulum: bu cihazdaki veriyi yükle
          return;
        }
      }
      final j = jsonDecode(yerel()) as Map<String, dynamic>;
      for (final a in _listeler) {
        j[a] = [];
      }
      _son.clear();
      for (final d in s.docs) {
        final alan = d['alan'] as String, v = d['v'] as String;
        _son[d.id] = v;
        if (_listeler.contains(alan)) {
          (j[alan] as List).add(jsonDecode(v));
        } else {
          j[alan] = jsonDecode(v);
        }
      }
      uygula(jsonEncode(j));
    }, onError: (e) => debugPrint('Okuma hatası: $e'));
  }
}

class GirisKapisi extends StatelessWidget {
  final Widget child;
  final VoidCallback girildi;
  const GirisKapisi({super.key, required this.child, required this.girildi});

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (c, s) {
          if (s.data != null) {
            girildi();
            return child;
          }
          return MaterialApp(
            home: Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider()),
                  child: const Text('Google ile giriş'),
                ),
              ),
            ),
          );
        },
      );
}
