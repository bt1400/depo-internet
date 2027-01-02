import 'dart:convert';
import 'dart:async' show Timer;
import 'dart:math' show Random;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';
import 'native.dart';
import 'platform.dart';

typedef R = Map<String, String>;

const aylar = ['Tümü', 'Ocak', 'Şubat', 'Mart', 'Nisan', 'Mayıs', 'Haziran', 'Temmuz', 'Ağustos', 'Eylül', 'Ekim', 'Kasım', 'Aralık'];
// Ana renk Ayarlar'dan seçilir; üst çubuk, seçilen rengin koyu tonudur (turuncuda eski siyah kalır)
const varsayilanRenk = 0xFFF08A1C;
int get anaRenkKodu => int.tryParse(S.ayar['ana_renk'] ?? '') ?? varsayilanRenk;
Color get navy => anaRenkKodu == varsayilanRenk ? const Color(0xFF17181A) : Color.lerp(Color(anaRenkKodu), Colors.black, 0.65)!;
Color get amber => Color(anaRenkKodu);
const bg = Color(0xFFF4F5F7);
const line = Color(0xFFE5E7EB);
const gold = Color(0xFFF59E0B);
const goldBg = Color(0xFFFFF8E6);
const green = Color(0xFF16A34A);
const red = Color(0xFFDC2626);
const orange = Color(0xFFEA580C);
const blue = Color(0xFF2563EB);
const grey = Color(0xFF6B7280);
const bgDark = Color(0xFF0C0C0E);
const cardDark = Color(0xFF1B1B1E);
const lineDark = Color(0xFF2E2E33);
bool darkMode = false;
double get yaziK => double.tryParse(S.ayar['yazi'] ?? '') ?? 1.0;
Color get inkNavy => darkMode ? amber : navy;
bool isDark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
Color cardC(BuildContext c) => isDark(c) ? cardDark : Colors.white;
Color lineC(BuildContext c) => isDark(c) ? lineDark : line;

// ============================ YARDIMCILAR ============================
double toD(String? s) => double.tryParse((s ?? '').replaceAll(',', '.')) ?? 0;
double qty(String s) {
  if (s.contains(':')) {
    final p = s.split(':');
    return toD(p[0]) + toD(p.length > 1 ? p[1] : '0') / 60;
  }
  return toD(s);
}

String f2(double x) => (x - x.roundToDouble()).abs() < 1e-6
    ? x.round().toString()
    : x.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
String tl(double v, [String s = '₺']) {
  final neg = v < 0;
  v = v.abs();
  final p = v.toStringAsFixed(v.roundToDouble() == v ? 0 : 2).split('.');
  p[0] = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.');
  return '${neg ? '-' : ''}${p.join(',')} $s';
}

String hm(double h) {
  final m = (h * 60).round();
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')} sa';
}

String norm(String s) {
  const a = 'İIıÇçĞğÖöŞşÜü';
  const b = 'iiiccggoossuu';
  final o = StringBuffer();
  for (final ch in s.split('')) {
    final i = a.indexOf(ch);
    o.write(i >= 0 ? b[i] : ch);
  }
  return o.toString().toLowerCase().trim();
}

String dshow(String? iso) => (iso != null && iso.length >= 10) ? '${iso.substring(8, 10)}.${iso.substring(5, 7)}.${iso.substring(0, 4)}' : (iso ?? '');
String dparse(String s) {
  final p = s.trim().split('.');
  if (p.length == 3 && p[2].length == 4) return '${p[2]}-${p[1].padLeft(2, '0')}-${p[0].padLeft(2, '0')}';
  return s.trim();
}

String nowHm() {
  final d = DateTime.now();
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

String todayIso() => DateTime.now().toIso8601String().substring(0, 10);
int yr(R r) => int.tryParse((r['tarih'] ?? '').length >= 4 ? r['tarih']!.substring(0, 4) : '') ?? 0;
int mon(R r) => int.tryParse((r['tarih'] ?? '').length >= 7 ? r['tarih']!.substring(5, 7) : '') ?? 0;
double borcNet(R r) => qty(r['miktar'] ?? '') * toD(r['ucret']); // KDV hariç
double kdvTutar(R r) => r['kdv'] == '1' ? borcNet(r) * toD(r['kdv_oran']) / 100 : toD(r['fatura_kdv']); // KDV tutarı (işte veya faturada eklenen)
double indirimTutar(R r) => toD(r['indirim']); // küsurat / hesap kapatma indirimi
double borc(R r) => borcNet(r) + kdvTutar(r) - indirimTutar(r); // müşterinin ödeyeceği (KDV varsa dahil, indirim düşülmüş)
double faturaKesilen(R r) {
  final b = borc(r);
  if (b <= 0) return 0;
  if (r['fatura'] == '1') return b;
  final t = toD(r['fatura_tutar']);
  return t > b ? b : t;
}
double sum(Iterable<R> l, double Function(R) f) => l.fold(0.0, (a, r) => a + f(r));
int cmpDate(R a, R b) => (a['tarih'] ?? '').compareTo(b['tarih'] ?? '');
int daysSince(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null ? 0 : DateTime.now().difference(d).inDays;
}

void msg(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));
void push(BuildContext c, Widget w) => Navigator.push(c, MaterialPageRoute(builder: (_) => w));
Color signC(double v) => v < 0 ? red : (v > 0 ? green : grey);

const durumAd = {'hic': 'Hiç ödemedi', 'kismen': 'Kısmen ödedi', 'tam': 'Tamamını ödedi', 'yok': 'İş kaydı yok'};
const durumRenk = {'hic': red, 'kismen': orange, 'tam': green, 'yok': grey};

// ============================ DEPO (JSON) ============================
class JobProfit {
  final double gelir, yakit, bakim, genel;
  JobProfit(this.gelir, this.yakit, this.bakim, this.genel);
  double get net => gelir - yakit - bakim - genel;
  double get marj => gelir > 0 ? net / gelir * 100 : 0;
}

bool mzOde(R r) => r['mz'] == '1' || norm(r['kalem'] ?? '').contains('mazot');
// Yakıt (petrol/mazot) ödemesi: ortalama litre fiyatının esası
bool petrolOde(R r) => norm(r['kalem'] ?? '').contains('petrol');
bool yakitOde(R r) => mzOde(r) || petrolOde(r);

List<R> defaultTurler() => <R>[
      {'id': 'c', 'ad': 'Çalıştı', 'kisa': 'Ç', 'renk': '2', 'deger': '1', 'ucretli': '1'},
      {'id': 'y', 'ad': 'Yarım gün', 'kisa': '½', 'renk': '3', 'deger': '0.5', 'ucretli': '1'},
      {'id': 'g', 'ad': 'Gelmedi', 'kisa': 'G', 'renk': '0', 'deger': '0', 'ucretli': '0'},
      {'id': 'i', 'ad': 'Yıllık izin', 'kisa': 'Yİ', 'renk': '1', 'deger': '0', 'ucretli': '1'},
      {'id': 'r', 'ad': 'Raporlu', 'kisa': 'R', 'renk': '4', 'deger': '0', 'ucretli': '0'},
      {'id': 'h', 'ad': 'Hastane', 'kisa': 'H', 'renk': '6', 'deger': '0', 'ucretli': '0'},
      {'id': 't', 'ad': 'Hafta tatili', 'kisa': 'T', 'renk': '13', 'deger': '0', 'ucretli': '1'},
      {'id': 'm', 'ad': 'Mazeret izni', 'kisa': 'Mİ', 'renk': '5', 'deger': '0', 'ucretli': '1'},
      {'id': 'u', 'ad': 'Ücretsiz izin', 'kisa': 'Üİ', 'renk': '7', 'deger': '0', 'ucretli': '0'},
      {'id': 'f', 'ad': 'Fazla mesai', 'kisa': 'FM', 'renk': '10', 'deger': '1.5', 'ucretli': '1'},
    ];

const gunAd = ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'];
const gunUzun = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];

String dstr(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class PriceInfo {
  final double price;
  final String aciklama;
  final bool veri; // false: seçili dönemde hesaplanacak kayıt yok
  const PriceInfo(this.price, this.aciklama, {this.veri = true});
}

class CStat {
  final String name;
  double borc = 0, alinan = 0, yil = 0;
  int n = 0;
  String? last, oldest;
  CStat(this.name);
  double get kalan => borc - alinan;
  String get durum => (n == 0 && borc <= 0 && alinan <= 0) ? 'yok' : (kalan <= 0.5 ? 'tam' : (alinan <= 0 ? 'hic' : 'kismen'));
}

class BStat {
  final R r;
  double worked = 0;
  int days = 0;
  double? kalanSaat;
  int? kalanGun;
  String durum = 'ok';
  BStat(this.r);
  String get makina => r['makina'] ?? '';
  String get tur => (r['tur'] ?? '').isEmpty ? 'Bakım' : r['tur']!;
  double get aralik => toD(r['aralik']);
  double get gun => toD(r['gun']);
  double get ratio {
    final a = aralik > 0 ? worked / aralik : 0.0, b = gun > 0 ? days / gun : 0.0;
    final m = a > b ? a : b;
    return m < 0 ? 0 : (m > 1 ? 1 : m);
  }
}

class MStat {
  final String name;
  double hrs = 0, trips = 0, litre = 0, gelir = 0, mazotTl = 0;
  MStat(this.name);
  double get kar => gelir - mazotTl;
  String get calisma => hrs > 0 ? hm(hrs) + (trips > 0 ? ' + ${f2(trips)} sefer' : '') : '${f2(trips)} sefer';
  double get lPerUnit => hrs > 0 ? litre / hrs : (trips > 0 ? litre / trips : 0);
  bool get active => hrs > 0 || trips > 0 || litre > 0 || gelir > 0;
}

class Store extends ChangeNotifier {
  List<R> isler = [], giderler = [], mazot = [];
  List<R> cop = [], gecmis = [], notlar = [];
  List<R> get notUyari => notlar.where((r) => r['bitti'] != '1' && gunKala(r['tarih']) <= 0).toList()..sort(cmpDate);
  Map<String, Map<String, R>> _onceki = {};
  List<String> musteriler = [], makinalar = [];
  List<R> bakim = [];
  Map<String, String> telefon = {}, foto = {}, ayar = {}, gKat = {}, mKat = {}, renk = {};
  List<String> gKatList = [], mKatList = [];
  Map<String, CStat>? _cs;
  List<CStat>? _top;
  int _topY = -1;
  Map<String, double> _topAmt = {};

  // ---- İş fotoğrafları / kârlılık / puantaj ----
  List<R> isFoto = [], personel = [], puantaj = [], puanTur = [];
  Map<String, JobProfit>? _pf;

  void dropFotos(String id) {
    if (id.isEmpty) return;
    for (final f in isFoto.where((x) => x['is'] == id).toList()) {
      try {
        deletePhoto(f['yol']);
      } catch (_) {}
    }
    isFoto.removeWhere((x) => x['is'] == id);
  }

  double mazotOde(int m) => sum(byMonth(giderler, m).where(mzOde), (r) => toD(r['tutar']));
  // Mazot borcu: alım/giriş tutarları (bilgi) - gidere "mazot ödemesi" olarak işlenenler
  double get mazotBorcu => sum(mazot.where((r) => r['tur'] != 'cikan'), (r) => toD(r['tutar'])) - sum(giderler.where(mzOde), (r) => toD(r['tutar']));

  R? turOf(String? id) {
    for (final t in puanTur) {
      if (t['id'] == id) return t;
    }
    return null;
  }

  R? markOf(String pid, String iso) {
    for (final r in puantaj) {
      if (r['pid'] == pid && r['tarih'] == iso) return r;
    }
    return null;
  }

  // Karlılığa dahil edilecek gider kalemleri (norm edilmiş adlar). null = hepsi dahil.
  Set<String>? get karDahil {
    try {
      final v = ayar['kar_dahil'];
      if (v == null || v.isEmpty) return null;
      return {for (final e in jsonDecode(v) as List) e.toString()};
    } catch (_) {
      return null;
    }
  }

  // İndirimler müşterinin işlerine dağıtılır (iş kimliği -> indirim payı):
  // indirim tarihindeki en yeni işten geriye doğru, artarsa sonraki işlere
  Map<String, double>? _ip;
  Map<String, double> get indirimPay {
    if (_ip != null) return _ip!;
    final isl = <String, List<R>>{}, ind = <String, List<R>>{};
    for (final r in isler) {
      final k = norm(r['musteri'] ?? '');
      if (borcNet(r) > 0) (isl[k] ??= []).add(r);
      if (indirimTutar(r) > 0) (ind[k] ??= []).add(r);
    }
    final out = <String, double>{};
    ind.forEach((k, l) {
      final jobs = (isl[k] ?? <R>[])..sort(cmpDate);
      for (final d in l..sort(cmpDate)) {
        var kalan = indirimTutar(d);
        final sira = [...jobs.where((j) => cmpDate(j, d) <= 0).toList().reversed, ...jobs.where((j) => cmpDate(j, d) > 0)];
        for (final j in sira) {
          if (kalan <= 0.004) break;
          final id = j['id'] ?? '';
          final bos = borcNet(j) - (out[id] ?? 0);
          if (bos <= 0) continue;
          final pay = kalan < bos ? kalan : bos;
          out[id] = (out[id] ?? 0) + pay;
          kalan -= pay;
        }
      }
    });
    return _ip = out;
  }

  // İşin geliri: KDV hariç, indirim payı düşülmüş
  double isGelir(R r) => borcNet(r) - (indirimPay[r['id'] ?? ''] ?? 0);

  // Makina geliri: eklenen KDV dahil, indirim payı düşülmüş
  double makinaGelir(R r) => isGelir(r) + kdvTutar(r);

  // Her işin gerçek kazancı: iş tutarı - yakıt payı - bakım payı - genel gider payı
  Map<String, JobProfit> get profit {
    if (_pf != null) return _pf!;
    final jobs = isler.where((r) => borcNet(r) > 0 && (r['tarih'] ?? '').length >= 7).toList();
    final mm = <String, double>{}, mo = <String, double>{};
    for (final r in jobs) {
      final ay = r['tarih']!.substring(0, 7);
      final k = '${norm(r['makina'] ?? '')}|$ay';
      mm[k] = (mm[k] ?? 0) + borcNet(r);
      mo[ay] = (mo[ay] ?? 0) + borcNet(r);
    }
    final fuel = <String, double>{}, bak = <String, double>{}, gen = <String, double>{};
    for (final r in mazot) {
      final t = r['tarih'] ?? '';
      if (r['tur'] == 'giren' || t.length < 7) continue;
      final k = '${norm(r['makina'] ?? '')}|${t.substring(0, 7)}';
      fuel[k] = (fuel[k] ?? 0) + fuelCost(r);
    }
    for (final r in bakim) {
      final t = r['tarih'] ?? '';
      if (t.length < 7) continue;
      final k = '${norm(r['makina'] ?? '')}|${t.substring(0, 7)}';
      bak[k] = (bak[k] ?? 0) + toD(r['tutar']);
    }
    for (final r in giderler) {
      final km = norm(r['kmak'] ?? '');
      final t = r['tarih'] ?? '';
      if (km.isEmpty || yakitOde(r) || t.length < 7 || isHarici(r)) continue;
      final k = '$km|${t.substring(0, 7)}';
      bak[k] = (bak[k] ?? 0) + toD(r['tutar']);
    }
    if (ayar['genel_gider'] != '0') {
      final dh = karDahil;
      for (final r in giderler) {
        final t = r['tarih'] ?? '';
        if (yakitOde(r) || t.length < 7) continue;
        if (norm(r['kmak'] ?? '').isNotEmpty) continue;
        if (isHarici(r)) continue;
        if (dh != null && !dh.contains(norm(r['kalem'] ?? ''))) continue;
        gen[t.substring(0, 7)] = (gen[t.substring(0, 7)] ?? 0) + toD(r['tutar']);
      }
    }
    final out = <String, JobProfit>{};
    for (final r in jobs) {
      final ay = r['tarih']!.substring(0, 7);
      final k = '${norm(r['makina'] ?? '')}|$ay';
      final b = borcNet(r);
      final sh = (mm[k] ?? 0) > 0 ? b / mm[k]! : 0.0;
      final gs = (mo[ay] ?? 0) > 0 ? b / mo[ay]! : 0.0;
      out[r['id'] ?? ''] = JobProfit(makinaGelir(r), (fuel[k] ?? 0) * sh, (bak[k] ?? 0) * sh, (gen[ay] ?? 0) * gs);
    }
    return _pf = out;
  }

  // ---- v10: belgeler, avans, ödeme sözü, PIN ----
  List<R> belge = [], avans = [];
  Map<String, String> soz = {};
  String get pin => ayar['pin'] ?? '';

  // Aynı müşteri+makina için son kullanılan birim ücret (yoksa makinanın son ücreti)
  String? lastUcret(String m, String k) {
    String? best, bestK;
    var bd = '', bdk = '';
    for (final r in isler) {
      if (toD(r['ucret']) <= 0 || norm(r['makina'] ?? '') != norm(k)) continue;
      final d = r['tarih'] ?? '';
      if (norm(r['musteri'] ?? '') == norm(m) && d.compareTo(bd) >= 0) {
        best = r['ucret'];
        bd = d;
      }
      if (d.compareTo(bdk) >= 0) {
        bestK = r['ucret'];
        bdk = d;
      }
    }
    return best ?? bestK;
  }

  List<R> get belgeUyari => belge.where((r) => gunKala(r['bitis']) <= 30).toList();
  List<CStat> get sozGelen => cust.values.where((s) {
        final v = soz[norm(s.name)];
        return v != null && v.length >= 10 && s.kalan > 0.5 && gunKala(v.substring(0, 10)) <= 0;
      }).toList();

  Future<void> load() async {
    var raw = await loadStateRaw() ?? '';
    if (raw.isEmpty) {
      // Başlangıç verisi kaydedilmez; ilk gerçek değişiklikte yazılır
      raw = await rootBundle.loadString('assets/data.json');
    }
    _parse(raw);
  }

  void _parse(String raw) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    List<R> lr(String k) => ((j[k] ?? []) as List).map((e) => R.from(e as Map)).toList();
    final a = lr('isler'), b = lr('giderler'), c = lr('mazot');
    final d = List<String>.from(j['musteriler'] ?? []), e = List<String>.from(j['makinalar'] ?? []);
    isler = a;
    giderler = b;
    mazot = c;
    musteriler = d;
    makinalar = e;
    Map<String, String> lm(String k) => Map<String, String>.from((j[k] ?? {}) as Map);
    bakim = lr('bakim');
    telefon = lm('telefon');
    foto = lm('foto');
    ayar = lm('ayar');
    gKat = lm('gkat');
    mKat = lm('mkat');
    renk = lm('renk');
    gKatList = List<String>.from(j['gkatl'] ?? []);
    mKatList = List<String>.from(j['mkatl'] ?? []);
    isFoto = lr('isfoto');
    personel = lr('personel');
    puantaj = lr('puantaj');
    puanTur = lr('puantur');
    if (puanTur.isEmpty) puanTur = defaultTurler();
    belge = lr('belge');
    avans = lr('avans');
    soz = lm('soz');
    cop = lr('cop');
    gecmis = lr('gecmis');
    notlar = lr('notlar');
    _ip = null;
    // kaldırılan çek/senet kayıtlarının çöp kutusu ve geçmiş izleri
    cop.removeWhere((c) => c['liste'] == 'cek');
    gecmis.removeWhere((g) => g['liste'] == 'cek');
    for (final l in izlenen.values) {
      for (final r in l) {
        r['id'] ??= id();
      }
    }
    _onceki = _kopya();
  }

  String export() => jsonEncode({'isler': isler, 'giderler': giderler, 'mazot': mazot, 'musteriler': musteriler, 'makinalar': makinalar, 'bakim': bakim, 'telefon': telefon, 'foto': foto, 'ayar': ayar, 'gkat': gKat, 'mkat': mKat, 'renk': renk, 'gkatl': gKatList, 'mkatl': mKatList, 'isfoto': isFoto, 'personel': personel, 'puantaj': puantaj, 'puantur': puanTur, 'belge': belge, 'avans': avans, 'soz': soz, 'cop': cop, 'gecmis': gecmis, 'notlar': notlar});

  // Çöp kutusu ve geçmişin takip ettiği listeler
  Map<String, List<R>> get izlenen => {'isler': isler, 'giderler': giderler, 'mazot': mazot, 'bakim': bakim, 'personel': personel, 'belge': belge, 'avans': avans, 'puantaj': puantaj, 'notlar': notlar};

  Map<String, Map<String, R>> _kopya() => {
        for (final e in izlenen.entries) e.key: {for (final r in e.value) r['id'] ?? '': R.from(r)}
      };

  // Son kayıttan bu yana eklenen, değişen ve silinen kayıtları işler
  void _izle() {
    for (final l in izlenen.values) {
      for (final r in l) {
        r['id'] ??= id();
      }
    }
    final simdi = _kopya();
    final zaman = DateTime.now().toIso8601String().substring(0, 16);
    final silinenKisi = <String>{
      for (final k in (_onceki['personel'] ?? <String, R>{}).keys)
        if (!(simdi['personel'] ?? <String, R>{}).containsKey(k)) k
    };
    for (final liste in simdi.keys) {
      final eski = _onceki[liste] ?? <String, R>{};
      final yeni = simdi[liste]!;
      final eklenen = [for (final k in yeni.keys) if (!eski.containsKey(k)) yeni[k]!];
      final silinen = [for (final k in eski.keys) if (!yeni.containsKey(k)) eski[k]!];
      // geri alınan kayıt çöpten çıkar
      final gelen = {for (final r in eklenen) r['id']};
      if (gelen.isNotEmpty) cop.removeWhere((c) => c['liste'] == liste && gelen.contains(c['kid']));
      if (liste == 'puantaj') continue; // puantaj yalnızca silinen personelle birlikte saklanır
      final cope = silinen.where((r) => !(liste == 'avans' && silinenKisi.contains(r['pid']))).toList();
      for (final r in cope) {
        final alt = <String, List<R>>{};
        if (liste == 'personel') {
          for (final a in ['puantaj', 'avans']) {
            alt[a] = (_onceki[a] ?? <String, R>{}).values.where((x) => x['pid'] == r['id']).toList();
          }
        }
        cop.add({'id': id(), 'liste': liste, 'kid': r['id'] ?? '', 'zaman': zaman, 'veri': jsonEncode(r), if (alt.isNotEmpty) 'alt': jsonEncode(alt)});
      }
      void yaz(String islem, String ozet, [String fark = '']) => gecmis.add({'zaman': zaman, 'liste': liste, 'islem': islem, 'ozet': ozet, 'fark': fark});
      void toplu(String islem, List<R> l) {
        if (l.length > 30) {
          yaz(islem, '${listeAd[liste]}: ${l.length} kayıt');
        } else {
          for (final r in l) {
            yaz(islem, kayitOzet(liste, r));
          }
        }
      }

      toplu('ekle', eklenen);
      toplu('sil', silinen);
      final degisen = <MapEntry<R, String>>[];
      for (final k in yeni.keys) {
        final a = eski[k], b = yeni[k]!;
        if (a == null) continue;
        final fark = [
          for (final f in {...a.keys, ...b.keys})
            if ((a[f] ?? '') != (b[f] ?? '')) '${alanAd[f] ?? f}: ${(a[f] ?? '').isEmpty ? '(boş)' : a[f]} → ${(b[f] ?? '').isEmpty ? '(boş)' : b[f]}'
        ].join('\n');
        if (fark.isNotEmpty) degisen.add(MapEntry(b, fark));
      }
      if (degisen.length > 30) {
        yaz('degis', '${listeAd[liste]}: ${degisen.length} kayıt');
      } else {
        for (final d in degisen) {
          yaz('degis', kayitOzet(liste, d.key), d.value);
        }
      }
    }
    _onceki = simdi;
    if (gecmis.length > 500) gecmis.removeRange(0, gecmis.length - 500);
    // 30 günü dolanlar kalıcı silinir
    for (final c in cop.where((c) => daysSince(c['zaman']) >= 30).toList()) {
      copKalici(c);
    }
  }

  void copKalici(R c) {
    if (c['liste'] == 'isler') dropFotos(c['kid'] ?? '');
    cop.remove(c);
  }

  void copGeriAl(R c) {
    final liste = izlenen[c['liste']];
    if (liste == null) return;
    final r = R.from(jsonDecode(c['veri']!) as Map);
    if (!liste.any((x) => x['id'] == r['id'])) liste.add(r);
    ensure(r);
    if ((c['alt'] ?? '').isNotEmpty) {
      (jsonDecode(c['alt']!) as Map).forEach((k, v) {
        final hedef = izlenen[k]!;
        for (final e in v as List) {
          final x = R.from(e as Map);
          if (!hedef.any((y) => y['id'] == x['id'])) hedef.add(x);
        }
      });
    }
    cop.remove(c);
    commit();
  }

  void commit() {
    _izle();
    _cs = null;
    _csYear = {};
    _hk = null;
    _ik = null;
    _hc = null;
    _top = null;
    _pf = null;
    _ip = null;
    _avgYc = null;
    notifyListeners();
    planlaBildirim();
    saveStateRaw(export());
  }

  Future<void> loadFrom(String asset) async {
    final a = Map<String, String>.from(ayar);
    _parse(await rootBundle.loadString(asset));
    if (a.isNotEmpty) ayar = a;
    commit();
  }

  Future<void> reset() => loadFrom('assets/excel_data.json');
  // Tüm verileri sil: kayıtlar, müşteriler, makinalar, bakım, personel ve fotoğraflar silinir; ayarlar (logo, PIN, firma adı) kalır
  Future<void> clearAll() async {
    final a = Map<String, String>.from(ayar);
    _parse('{"isler":[],"giderler":[],"mazot":[],"musteriler":[],"makinalar":[]}');
    if (a.isNotEmpty) ayar = a;
    await clearPhotos((a['logo'] ?? '').split(RegExp(r'[\\/]')).last);
    commit();
  }

  bool restore(String raw) {
    try {
      _parse(raw);
      commit();
      return true;
    } catch (_) {
      return false;
    }
  }

  // Tarayıcıda (web) zaman damgası milisaniye hassasiyetinde olduğu için aynı anda üretilen kimlikler çakışmasın diye artırılır
  int _lastIdT = 0;
  String id() {
    var t = DateTime.now().microsecondsSinceEpoch;
    if (t <= _lastIdT) t = _lastIdT + 1;
    _lastIdT = t;
    return 'u$t';
  }

  void ensure(R r) {
    final m = (r['musteri'] ?? '').trim(), k = (r['makina'] ?? '').trim();
    if (m.isNotEmpty && !musteriler.any((x) => norm(x) == norm(m))) musteriler.add(m);
    if (k.isNotEmpty && !makinalar.any((x) => norm(x) == norm(k))) makinalar.add(k);
  }

  // Seçili yıl (ayF.yil) ve ay ile süzer; ay 0 = tüm aylar, yıl 0 = tüm yıllar
  List<R> byMonth(List<R> l, int m) {
    final y = ayF.yil;
    if (m == 0 && y == 0) return l;
    return l.where((r) => (m == 0 || mon(r) == m) && (y == 0 || yr(r) == y)).toList();
  }

  // Eski yöntem: sadece tutarı girilmiş alım/girişlerin ortalaması (yakıt ödemesi yoksa yedek olarak)
  double get _avgOld {
    double t = 0, l = 0;
    for (final r in mazot) {
      if (r['tur'] != 'cikan' && toD(r['tutar']) > 0 && toD(r['litre']) > 0) {
        t += toD(r['tutar']);
        l += toD(r['litre']);
      }
    }
    return l == 0 ? 0 : t / l;
  }

  // Yıl bazında ortalama litre fiyatı = o yılın yakıt ödemeleri (giderde "petrol"/"mazot") / o yıl alınan litre
  Map<int, double>? _avgYc;
  double _avgAllC = 0;
  void _avgCalc() {
    final paid = <int, double>{}, lit = <int, double>{};
    var pa = 0.0, la = 0.0;
    for (final r in giderler) {
      if (!yakitOde(r)) continue;
      final t = toD(r['tutar']);
      paid[yr(r)] = (paid[yr(r)] ?? 0) + t;
      pa += t;
    }
    for (final r in mazot) {
      if (r['tur'] == 'giren') continue;
      final l = toD(r['litre']);
      lit[yr(r)] = (lit[yr(r)] ?? 0) + l;
      la += l;
    }
    _avgYc = {
      for (final y in paid.keys)
        if (paid[y]! > 0 && (lit[y] ?? 0) > 0) y: paid[y]! / lit[y]!
    };
    _avgAllC = (pa > 0 && la > 0) ? pa / la : 0;
  }

  double avgPriceYear(int y) {
    if (_avgYc == null) _avgCalc();
    return _avgYc![y] ?? (_avgAllC > 0 ? _avgAllC : _avgOld);
  }

  // Tüm zamanların ortalaması (yıl seçilmemişse)
  double get avgPrice {
    if (_avgYc == null) _avgCalc();
    return _avgAllC > 0 ? _avgAllC : _avgOld;
  }

  // Bir mazot kaydının maliyeti: litre x o yılın ortalama fiyatı
  double fuelCost(R r) {
    if (_avgYc == null) _avgCalc();
    final p = _avgYc![yr(r)] ?? (_avgAllC > 0 ? _avgAllC : 0);
    if (p > 0) return toD(r['litre']) * p;
    return (r['tur'] == 'alim' && toD(r['tutar']) > 0) ? toD(r['tutar']) : toD(r['litre']) * _avgOld;
  }

  double get depo => sum(mazot.where((r) => r['tur'] == 'giren'), (r) => toD(r['litre'])) - sum(mazot.where((r) => r['tur'] == 'cikan'), (r) => toD(r['litre']));
  double alimTl(int m) => sum(byMonth(mazot, m).where((r) => r['tur'] != 'cikan'), (r) => toD(r['tutar']));

  String get year {
    var y = '${DateTime.now().year}';
    if (isler.any((r) => (r['tarih'] ?? '').startsWith(y))) return y;
    var best = '';
    for (final r in isler) {
      final t = r['tarih'] ?? '';
      if (t.length >= 4 && t.substring(0, 4).compareTo(best) > 0) best = t.substring(0, 4);
    }
    return best.isEmpty ? y : best;
  }

  // Seçili yıl (0 = tüm yıllar) ve ay (0 = tüm aylar) için ortalama litre fiyatı:
  // dönemde hem yakıt ödemesi hem alınan litre varsa o dönemin fiyatı; yoksa yıl, o da yoksa genel ortalama.
  PriceInfo avgPricePeriod(int y, int m) {
    final ad = '${y == 0 ? 'Tüm yıllar' : y}${m == 0 ? '' : ' · ${aylar[m]}'}';
    // 1) Dönemin petrol/mazot ödemeleri ÷ alınan litre
    final pay = sum(donemListe(giderler, y, m).where(yakitOde), (r) => toD(r['tutar']));
    final lit = sum(donemListe(mazot, y, m).where((r) => r['tur'] != 'giren'), (r) => toD(r['litre']));
    if (pay > 0 && lit > 0) return PriceInfo(pay / lit, '$ad dönemindeki petrol/mazot ödemeleri ÷ alınan litre');
    // 2) Dönemde tutarı girilmiş mazot alımları (tutar ÷ litre)
    double tl2 = 0, li2 = 0;
    for (final r in donemListe(mazot, y, m)) {
      if (r['tur'] != 'cikan' && toD(r['tutar']) > 0 && toD(r['litre']) > 0) {
        tl2 += toD(r['tutar']);
        li2 += toD(r['litre']);
      }
    }
    if (tl2 > 0 && li2 > 0) return PriceInfo(tl2 / li2, '$ad dönemindeki tutarı girilmiş mazot alımları (tutar ÷ litre)');
    // 3) Ay boşsa ama o yılın verisi varsa, yılın kendi ortalaması (açıkça belirtilir)
    if (m != 0 && y != 0) {
      final yp = avgPricePeriod(y, 0);
      if (yp.veri) return PriceInfo(yp.price, '$ad ayında kayıt olmadığı için $y yılı ortalaması gösteriliyor');
    }
    // 4) Veri yok: başka dönemden değer uydurma
    return PriceInfo(0, '$ad döneminde petrol/mazot ödemesi veya alınan litre kaydı yok', veri: false);
  }

  // Müşteri istatistikleri, yalnızca seçili yıl ve ayın işleriyle (0 = hepsi)
  Map<int, Map<String, CStat>> _csYear = {};
  Map<String, CStat> custOf(int y) => custOfP(y, 0);
  Map<String, CStat> custOfP(int y, int mo) {
    if (y == 0 && mo == 0) return cust;
    final key = y * 100 + mo;
    final hit = _csYear[key];
    if (hit != null) return hit;
    final m = <String, CStat>{};
    for (final n in musteriler) {
      m[norm(n)] = CStat(n);
    }
    for (final r in isler) {
      m.putIfAbsent(norm(r['musteri'] ?? ''), () => CStat((r['musteri'] ?? '').trim().isEmpty ? 'Belirsiz' : r['musteri']!.trim()));
    }
    final byC = <String, List<R>>{};
    for (final r in donemListe(isler, y, mo)) {
      (byC[norm(r['musteri'] ?? '')] ??= []).add(r);
    }
    byC.forEach((k, l) {
      final st = m[k]!;
      l.sort(cmpDate);
      for (final r in l) {
        final b = borc(r);
        st.borc += b;
        st.alinan += toD(r['alinan']);
        if (b > 0) st.n++;
        final t = r['tarih'] ?? '';
        if (t.isNotEmpty && (st.last == null || t.compareTo(st.last!) > 0)) st.last = t;
        st.yil += b;
      }
      double cum = 0;
      for (final r in l) {
        final b = borc(r);
        if (b > 0) {
          cum += b;
          if (cum > st.alinan + sum(l, indirimTutar) + 0.5) {
            st.oldest = r['tarih'];
            break;
          }
        }
      }
    });
    return _csYear[key] = m;
  }

  // İş harici gider ayarları. Öncelik: kayıttaki 'tip' > kalem istisnası > kategori ayarı.
  Set<String>? _hk, _ik, _hc;
  Set<String> _setOf(String key) {
    try {
      final v = ayar[key];
      if (v == null || v.isEmpty) return <String>{};
      return {for (final e in jsonDecode(v) as List) e.toString()};
    } catch (_) {
      return <String>{};
    }
  }

  Set<String> get hariciKalem => _hk ??= _setOf('harici_kalem'); // kategorisi iş gideri olsa da iş harici sayılan kalemler
  Set<String> get isKalem => _ik ??= _setOf('is_kalem'); // kategorisi iş harici olsa da iş gideri sayılan kalemler
  Set<String> get hariciKat => _hc ??= _setOf('harici_kat'); // iş harici sayılan kategoriler ('' = kategorisiz kalemler)

  void _saveSet(String key, Set<String> v) {
    if (v.isEmpty) {
      ayar.remove(key);
    } else {
      ayar[key] = jsonEncode(v.toList());
    }
  }

  bool katHarici(String cat) => hariciKat.contains(norm(cat));
  bool kalemHarici(String kalem) {
    final n = norm(kalem);
    if (isKalem.contains(n)) return false;
    if (hariciKalem.contains(n)) return true;
    return katHarici(gCat(kalem));
  }

  bool isHarici(R r) {
    if (yakitOde(r)) return false; // yakıt ödemeleri her zaman iş gideri
    final t = r['tip'] ?? '';
    if (t == 'harici') return true;
    if (t == 'is') return false;
    return kalemHarici(r['kalem'] ?? '');
  }

  // Birden çok kalemi tek seferde ayarlar (kalem adı -> iş harici mi?)
  void setKalemlerHarici(Map<String, bool> want) {
    final h = {...hariciKalem}, i = {...isKalem};
    want.forEach((kalem, v) {
      final n = norm(kalem);
      h.remove(n);
      i.remove(n);
      final catH = katHarici(gCat(kalem));
      if (v && !catH) h.add(n);
      if (!v && catH) i.add(n);
    });
    _saveSet('harici_kalem', h);
    _saveSet('is_kalem', i);
    commit();
  }

  // Kategorinin tüm kalemlerini iş harici / iş gideri yapar ('' = kategorisiz kalemler)
  void setKatHarici(String cat, bool v) => setKatlarHarici({cat: v});
  void setKatlarHarici(Map<String, bool> want) {
    final hc = {...hariciKat}, h = {...hariciKalem}, i = {...isKalem};
    want.forEach((cat, v) {
      final n = norm(cat);
      if (v) {
        hc.add(n);
      } else {
        hc.remove(n);
      }
      // kategorideki kalemlerin tek tek ayarları sıfırlanır, kategoriye uyarlar
      for (final r in giderler) {
        if (norm(gCat(r['kalem'] ?? '')) == n) {
          final k = norm(r['kalem'] ?? '');
          h.remove(k);
          i.remove(k);
        }
      }
    });
    _saveSet('harici_kat', hc);
    _saveSet('harici_kalem', h);
    _saveSet('is_kalem', i);
    commit();
  }

  // Kategori yeniden adlandırılınca / silinince ayarı koru (commit çağıran taraf yapar)
  void katAdiDegisti(String eski, String yeni) {
    final hc = {...hariciKat};
    if (hc.remove(norm(eski))) {
      hc.add(norm(yeni));
      _saveSet('harici_kat', hc);
    }
  }

  void katSilindi(String cat) {
    final hc = {...hariciKat};
    if (hc.remove(norm(cat))) {
      // kalemler kategorisiz kalacağı için durumları tek tek korunur
      final h = {...hariciKalem};
      for (final e in gKat.entries) {
        if (norm(e.value) == norm(cat)) h.add(e.key);
      }
      _saveSet('harici_kat', hc);
      _saveSet('harici_kalem', h);
    }
  }

  // Müşteri istatistikleri: borç, alınan, durum, en eski ödenmemiş iş (FIFO)
  Map<String, CStat> get cust {
    if (_cs != null) return _cs!;
    final m = <String, CStat>{};
    for (final n in musteriler) {
      m[norm(n)] = CStat(n);
    }
    final byC = <String, List<R>>{};
    for (final r in isler) {
      final k = norm(r['musteri'] ?? '');
      (byC[k] ??= []).add(r);
      m.putIfAbsent(k, () => CStat((r['musteri'] ?? '').trim().isEmpty ? 'Belirsiz' : r['musteri']!.trim()));
    }
    final y = year;
    byC.forEach((k, l) {
      final s = m[k]!;
      l.sort(cmpDate);
      for (final r in l) {
        final b = borc(r);
        s.borc += b;
        s.alinan += toD(r['alinan']);
        if (b > 0) s.n++;
        final t = r['tarih'] ?? '';
        if (t.isNotEmpty && (s.last == null || t.compareTo(s.last!) > 0)) s.last = t;
        if (t.startsWith(y)) s.yil += b;
      }
      double cum = 0;
      for (final r in l) {
        final b = borc(r);
        if (b > 0) {
          cum += b;
          if (cum > s.alinan + sum(l, indirimTutar) + 0.5) {
            s.oldest = r['tarih'];
            break;
          }
        }
      }
    });
    return _cs = m;
  }

  // En büyük 5 müşteri: seçili yılın (ayF.yil; 0 = tüm yıllar) iş tutarına göre
  List<CStat> get top5 {
    final y = ayF.yil;
    if (_top != null && _topY == y) return _top!;
    _topY = y;
    _topAmt = {};
    for (final r in isler) {
      if (y != 0 && yr(r) != y) continue;
      final b = borc(r);
      if (b <= 0) continue;
      final k = norm(r['musteri'] ?? '');
      _topAmt[k] = (_topAmt[k] ?? 0) + b;
    }
    final l = cust.values.where((s) => (_topAmt[norm(s.name)] ?? 0) > 0).toList()..sort((a, b) => (_topAmt[norm(b.name)] ?? 0).compareTo(_topAmt[norm(a.name)] ?? 0));
    return _top = l.take(5).toList();
  }

  double topTutar(CStat s) {
    top5;
    return _topAmt[norm(s.name)] ?? 0;
  }

  int rank(String name) => top5.indexWhere((s) => norm(s.name) == norm(name));

  // Bakım hatırlatmaları: her (makina, bakım türü) için son kayıt, çalışma saati ve gün hesabı
  List<BStat> get bakimDurum {
    final latest = <String, R>{};
    for (final r in bakim) {
      final k = '${norm(r['makina'] ?? '')}|${norm(r['tur'] ?? '')}';
      final o = latest[k];
      if (o == null || cmpDate(r, o) >= 0) latest[k] = r;
    }
    final out = <BStat>[];
    for (final r in latest.values) {
      final b = BStat(r);
      final k = norm(b.makina);
      b.worked = sum(isler.where((x) => norm(x['makina'] ?? '') == k && (x['tarih'] ?? '').compareTo(r['tarih'] ?? '') > 0 && (x['miktar'] ?? '').contains(':')), (x) => qty(x['miktar'] ?? ''));
      b.days = daysSince(r['tarih']);
      if (b.aralik > 0) b.kalanSaat = b.aralik - b.worked;
      if (b.gun > 0) b.kalanGun = b.gun.round() - b.days;
      final ks = b.kalanSaat, kg = b.kalanGun;
      if (b.aralik <= 0 && b.gun <= 0) {
        b.durum = 'bilgi';
      } else if ((ks != null && ks <= 0) || (kg != null && kg <= 0)) {
        b.durum = 'gec';
      } else if ((ks != null && ks <= (b.aralik * 0.1 < 10 ? 10 : b.aralik * 0.1)) || (kg != null && kg <= 7)) {
        b.durum = 'yakin';
      }
      out.add(b);
    }
    int w(String d) => d == 'gec' ? 0 : (d == 'yakin' ? 1 : (d == 'ok' ? 2 : 3));
    out.sort((a, b) {
      final c = w(a.durum).compareTo(w(b.durum));
      return c != 0 ? c : b.ratio.compareTo(a.ratio);
    });
    return out;
  }

  int get alacakGun => int.tryParse(ayar['gec_gun'] ?? '') ?? 180;
  List<CStat> get gecAlacak => cust.values.where((s) => s.kalan > 0.5 && s.oldest != null && daysSince(s.oldest) >= alacakGun).toList()..sort((a, b) => a.oldest!.compareTo(b.oldest!));
  String gCat(String kalem) => gKat[norm(kalem)] ?? '';
  String mCat(String name) => mKat[norm(name)] ?? '';

  // Alacak yaşlandırma (en eski işten başlayarak ödeme düşülür): 0-30, 31-90, 91-180, 180+ gün
  List<double> get aging => agingOf(isler);
  List<double> agingOf(List<R> src) {
    final b = [0.0, 0.0, 0.0, 0.0];
    final byC = <String, List<R>>{};
    for (final r in src) {
      (byC[norm(r['musteri'] ?? '')] ??= []).add(r);
    }
    byC.forEach((k, l) {
      l.sort(cmpDate);
      var paid = sum(l, (r) => toD(r['alinan']) + indirimTutar(r));
      for (final r in l) {
        final x = borc(r);
        if (x <= 0) continue;
        final un = paid >= x ? 0.0 : x - paid;
        paid = paid >= x ? paid - x : 0.0;
        if (un > 0.5) {
          final d = daysSince(r['tarih']);
          b[d <= 30 ? 0 : (d <= 90 ? 1 : (d <= 180 ? 2 : 3))] += un;
        }
      }
    });
    return b;
  }

  int get dueCount => bakimDurum.where((b) => b.durum == 'gec' || b.durum == 'yakin').length;

  List<MStat> makinaStat(int m) {
    final out = <MStat>[];
    final js = byMonth(isler, m), ms = byMonth(mazot, m);
    for (final name in makinalar) {
      final k = norm(name);
      final s = MStat(name);
      for (final r in js.where((r) => norm(r['makina'] ?? '') == k)) {
        final q = r['miktar'] ?? '';
        if (q.contains(':')) {
          s.hrs += qty(q);
        } else {
          s.trips += qty(q);
        }
        s.gelir += makinaGelir(r);
      }
      final mine = ms.where((r) => r['tur'] != 'giren' && norm(r['makina'] ?? '') == k);
      s.litre = sum(mine, (r) => toD(r['litre']));
      s.mazotTl = sum(mine, fuelCost);
      out.add(s);
    }
    return out;
  }
}

final S = Store();
class AyNotifier extends ValueNotifier<int> {
  AyNotifier(super.value);
  int? _yil; // null: içinde bulunulan yıl, 0: tüm yıllar
  int get yil => _yil ?? DateTime.now().year;
  set yil(int v) {
    _yil = v;
    notifyListeners();
  }
}

final ayF = AyNotifier(0);

// ============================ GÖRSEL / ANİMASYON YARDIMCILARI ============================
class SoftTransitions extends PageTransitionsBuilder {
  const SoftTransitions();
  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation, Animation<double> secondaryAnimation, Widget child) {
    final curved = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(position: Tween<Offset>(begin: const Offset(0.05, 0), end: Offset.zero).animate(curved), child: child),
    );
  }
}

const softPages = PageTransitionsTheme(builders: <TargetPlatform, PageTransitionsBuilder>{
  TargetPlatform.android: SoftTransitions(),
  TargetPlatform.windows: SoftTransitions(),
  TargetPlatform.linux: SoftTransitions(),
  TargetPlatform.macOS: SoftTransitions(),
});

Widget fadeIn({required Widget child, int ms = 320, double dy = 14}) => TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: Duration(milliseconds: ms),
      curve: Curves.easeOutCubic,
      builder: (c, t, w) => Opacity(opacity: t, child: Transform.translate(offset: Offset(0, dy * (1 - t)), child: w)),
      child: child,
    );

// Metindeki ilk sayıyı 0'dan gerçek değere sayarak gösterir (Türkçe biçim: 1.234,50 ₺).
class AnimVal extends StatelessWidget {
  final String text;
  final TextStyle? style;
  const AnimVal(this.text, {super.key, this.style});
  static final _num = RegExp(r'-?\d[\d.]*(?:,\d+)?');
  static final _ok = RegExp(r'^-?\d{1,3}(\.\d{3})*(,\d+)?$');
  @override
  Widget build(BuildContext context) {
    final m = _num.firstMatch(text);
    if (m == null || text.contains(':')) return Text(text, style: style);
    final tok = m.group(0)!;
    if (!_ok.hasMatch(tok)) return Text(text, style: style);
    final dec = tok.contains(',') ? tok.split(',')[1].length : 0;
    final v = double.tryParse(tok.replaceAll('.', '').replaceAll(',', '.'));
    if (v == null) return Text(text, style: style);
    final pre = text.substring(0, m.start), post = text.substring(m.end);
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: v),
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeOutCubic,
      builder: (c, x, _) {
        final p = x.abs().toStringAsFixed(dec).split('.');
        p[0] = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (mm) => '.');
        return Text('$pre${x < 0 ? '-' : ''}${p.join(',')}$post', style: style);
      },
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String text;
  const EmptyState(this.text, {super.key, this.icon = Icons.inbox_outlined});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(40),
        child: Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween<double>(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.elasticOut,
            builder: (c, t, _) => Column(mainAxisSize: MainAxisSize.min, children: [
              Transform.scale(
                  scale: t.clamp(0.0, 1.3).toDouble(),
                  child: Container(padding: const EdgeInsets.all(18), decoration: BoxDecoration(color: amber.withAlpha(30), shape: BoxShape.circle), child: Icon(icon, size: 40, color: amber))),
              const SizedBox(height: 12),
              Opacity(opacity: t.clamp(0.0, 1.0).toDouble(), child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: grey))),
            ]),
          ),
        ),
      );
}

IconData machineIcon(String name) {
  final n = norm(name);
  if (n.contains('kamyon') || n.contains('romork') || n == 'tir' || n.startsWith('tir ') || n.endsWith(' tir')) return Icons.local_shipping;
  if (n.contains('mazda')) return Icons.directions_car;
  if (n.contains('adblue')) return Icons.opacity;
  return Icons.precision_manufacturing;
}

const donutPal = <Color>[Color(0xFFF08A1C), blue, green, Color(0xFF7C3AED), Color(0xFF0891B2), Color(0xFF9CA3AF)];

class _DonutPainter extends CustomPainter {
  final List<double> v;
  final List<Color> c;
  final double t;
  final Color track;
  _DonutPainter(this.v, this.c, this.t, this.track);
  @override
  void paint(Canvas canvas, Size s) {
    const full = 6.283185307179586;
    final tot = v.fold(0.0, (a, b) => a + b);
    final w = s.shortestSide * 0.18;
    final rect = Rect.fromLTWH(w / 2, w / 2, s.width - w, s.height - w);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    p.color = track;
    canvas.drawArc(rect, 0, full, false, p);
    if (tot <= 0) return;
    var a = -full / 4;
    for (var i = 0; i < v.length; i++) {
      final sw = v[i] / tot * full * t;
      if (sw <= 0) continue;
      p.color = c[i % c.length];
      canvas.drawArc(rect, a, sw > 0.04 ? sw - 0.02 : sw, false, p);
      a += sw;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter o) => true;
}

class DonutBox extends StatelessWidget {
  final String title, center, sub;
  final String? subtitle;
  final List<String> labels;
  final List<double> values;
  final List<Color> colors;
  final bool compact;
  final VoidCallback? onTap;
  final Map<String, String>? extra; // halkayla ilgili ek bilgi satırları
  const DonutBox({super.key, this.extra, required this.title, this.subtitle, required this.center, required this.sub, required this.labels, required this.values, required this.colors, this.compact = false, this.onTap});

  Widget _ring(double t, BuildContext c) => Stack(alignment: Alignment.center, children: [
        Positioned.fill(child: CustomPaint(painter: _DonutPainter(values, colors, t, lineC(c)))),
        FractionallySizedBox(
          widthFactor: .6,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            FittedBox(fit: BoxFit.scaleDown, child: Text(center, style: TextStyle(fontWeight: FontWeight.w800, fontSize: compact ? 20 : 19))),
            FittedBox(fit: BoxFit.scaleDown, child: Text(sub, style: const TextStyle(fontSize: 10.5, color: grey))),
          ]),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final ring = TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutCubic,
      builder: (c, t, _) => compact
          ? Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 200), child: AspectRatio(aspectRatio: 1, child: _ring(t, c))))
          : SizedBox(width: 120, height: 120, child: _ring(t, c)),
    );
    final legend = Column(children: [
      for (var i = 0; i < labels.length; i++)
        Padding(
          padding: EdgeInsets.symmetric(vertical: compact ? 2.5 : 3.5),
          child: Row(children: [
            Container(width: compact ? 9 : 10, height: compact ? 9 : 10, decoration: BoxDecoration(color: colors[i % colors.length], shape: BoxShape.circle)),
            SizedBox(width: compact ? 6 : 8),
            Expanded(child: Text(labels[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 12 : 13))),
            Text(tl(values[i]), style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 11.5 : 13)),
          ]),
        ),
    ]);
    final ex = extra;
    final extraW = (ex == null || ex.isEmpty)
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Column(children: [
              Divider(height: 10, color: lineC(context)),
              for (final e in ex.entries)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2.5),
                  child: Row(children: [
                    Expanded(child: Text(e.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: compact ? 12 : 13, color: grey))),
                    Text(e.value, style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 11.5 : 13)),
                  ]),
                ),
            ]),
          );
    return Box(
      onTap: onTap,
      pad: const EdgeInsets.all(12),
      bottom: compact ? 0 : 10,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w700, fontSize: compact ? 13.5 : 14.5)),
        if (subtitle != null) Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: grey)),
        const SizedBox(height: 10),
        if (compact) ...[ring, const SizedBox(height: 10), legend, if (extraW != null) extraW] else Row(children: [ring, const SizedBox(width: 12), Expanded(child: Column(children: [legend, if (extraW != null) extraW]))]),
      ]),
    );
  }
}

// Seçili yıl + ay'ın okunaklı adı: "2026 · Eylül", "2026", "Tüm yıllar · Eylül"
String donemAdi(int m) => '${ayF.yil == 0 ? 'Tüm yıllar' : ayF.yil}${m == 0 ? '' : ' · ${aylar[m]}'}';

// Belirli yıl (0 = hepsi) ve ay (0 = hepsi) kayıtları
List<R> donemListe(List<R> l, int y, int m) => l.where((r) {
      final t = r['tarih'] ?? '';
      if (t.length < 7) return false;
      if (y != 0 && !t.startsWith('$y')) return false;
      if (m != 0 && mon(r) != m) return false;
      return true;
    }).toList();

// ============================ IŞIK EFEKTLERİ ============================
// Işıklı, dönen çerçeve (Özet ekranındaki marka bandında kullanılır)
class GlowFrame extends StatefulWidget {
  final Widget child;
  final double radius;
  const GlowFrame({super.key, required this.child, this.radius = 16});
  @override
  State<GlowFrame> createState() => _GlowFrameState();
}

class _GlowFrameState extends State<GlowFrame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (S.ayar['isik'] == '0' || MediaQuery.disableAnimationsOf(context)) return widget.child;
    return CustomPaint(foregroundPainter: _GlowPainter(_c, widget.radius), child: widget.child);
  }
}

class _GlowPainter extends CustomPainter {
  final Animation<double> a;
  final double r;
  _GlowPainter(this.a, this.r) : super(repaint: a);
  @override
  void paint(Canvas canvas, Size s) {
    final rect = Offset.zero & s;
    final rr = RRect.fromRectAndRadius(rect.deflate(1), Radius.circular(r));
    final sh = SweepGradient(
      colors: const [Color(0x00F08A1C), Color(0xFFFFD08A), Color(0xFFF08A1C), Color(0x00F08A1C), Color(0x00F08A1C), Color(0xFFFFD08A), Color(0xFFF08A1C), Color(0x00F08A1C), Color(0x00F08A1C)],
      stops: const [0.0, 0.08, 0.2, 0.32, 0.5, 0.58, 0.7, 0.82, 1.0],
      transform: GradientRotation(a.value * 6.283185307179586),
    ).createShader(rect);
    canvas.drawRRect(
        rr,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0x22FFFFFF));
    canvas.drawRRect(
        rr,
        Paint()
          ..shader = sh
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9));
    canvas.drawRRect(
        rr,
        Paint()
          ..shader = sh
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2);
  }

  @override
  bool shouldRepaint(covariant _GlowPainter o) => o.r != r;
}

// Ekranın sol ve sağ kenarında yukarı-aşağı kayan parlak ışık (tüm uygulamanın üstünde, dokunmayı engellemez)
class EdgeGlow extends StatefulWidget {
  const EdgeGlow({super.key});
  @override
  State<EdgeGlow> createState() => _EdgeGlowState();
}

class _EdgeGlowState extends State<EdgeGlow> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 7))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(child: CustomPaint(painter: _EdgePainter(_c), size: Size.infinite));
}

class _EdgePainter extends CustomPainter {
  final Animation<double> a;
  _EdgePainter(this.a) : super(repaint: a);
  static Color get _orange => amber;
  static const _hot = Color(0xFFFFD08A);

  Shader _v(Rect r) => LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [_orange.withAlpha(0), _hot, _orange.withAlpha(0)]).createShader(r);

  @override
  void paint(Canvas canvas, Size s) {
    final t = a.value;
    final tri = 1 - (2 * ((t * 2) % 1) - 1).abs(); // 0..1..0 nefes alma
    final seg = s.height * .35;
    for (final left in [true, false]) {
      // yumuşak kenar ışığı
      final soft = Rect.fromLTWH(left ? 0 : s.width - 16, 0, 16, s.height);
      canvas.drawRect(
          soft,
          Paint()
            ..shader = LinearGradient(
              begin: left ? Alignment.centerLeft : Alignment.centerRight,
              end: left ? Alignment.centerRight : Alignment.centerLeft,
              colors: [_orange.withAlpha((26 + 26 * tri).round()), _orange.withAlpha(0)],
            ).createShader(soft));
      // kayan parlak parça (sol: yukarıdan aşağı, sağ: aşağıdan yukarı)
      final ph = left ? t : 1 - ((t + .5) % 1);
      final y = -seg + ph * (s.height + seg);
      final glow = Rect.fromLTWH(left ? 0 : s.width - 10, y, 10, seg);
      final line = Rect.fromLTWH(left ? 0 : s.width - 3, y, 3, seg);
      canvas.drawRect(
          glow,
          Paint()
            ..shader = _v(glow)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
      canvas.drawRect(line, Paint()..shader = _v(line));
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter o) => false;
}

// Özet ekranının üstündeki marka bandı (logo + firma + tarih)
Widget brandBand(BuildContext c, double kalan, String donem) {
  final d = DateTime.now();
  const gunler = ['Pazartesi', 'Salı', 'Çarşamba', 'Perşembe', 'Cuma', 'Cumartesi', 'Pazar'];
  final f = (S.ayar['firma'] ?? '').toString().trim();
  final firma = f.isEmpty ? 'TALYA HAFRİYAT' : f;
  final bugun = S.isler.where((r) => r['tarih'] == todayIso()).length;
  Widget chip(IconData ic, String t) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(color: Colors.white.withAlpha(28), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ic, size: 13, color: amber),
          const SizedBox(width: 4),
          Text(t, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w600)),
        ]),
      );
  return fadeIn(
    ms: 500,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: GlowFrame(
        radius: 20,
        child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [const Color(0xFF0C0C0E), Color.lerp(Colors.black, amber, 0.15)!, Color.lerp(Colors.black, amber, 0.62)!]),
        borderRadius: BorderRadius.circular(20),
        boxShadow: neonAcik ? neonGlow(c, amber) : [BoxShadow(color: amber.withAlpha(60), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: LayoutBuilder(builder: (lc, cons) {
        final genis = cons.maxWidth >= 560;
        final soz = Text('“${gununSozu()}”',
            textAlign: TextAlign.right, style: TextStyle(color: Colors.white.withAlpha(230), fontSize: genis ? 15 : 12.5, fontStyle: FontStyle.italic, fontWeight: FontWeight.w600, height: 1.35));
        final ust = Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.asset('assets/logo.png', width: 92, height: 92, fit: BoxFit.cover, errorBuilder: (a, b, e) => const SizedBox(width: 92, height: 92)),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(d.hour < 6 ? 'İyi geceler' : (d.hour < 12 ? 'Günaydın' : (d.hour < 18 ? 'İyi günler' : 'İyi akşamlar')), style: TextStyle(color: amber.withAlpha(230), fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: .4)),
            Text(firma, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 19, letterSpacing: .8)),
            const SizedBox(height: 2),
            Text('${d.day} ${aylar[d.month]} ${d.year} · ${gunler[d.weekday - 1]}', style: const TextStyle(color: Colors.white70, fontSize: 12)),
            const SizedBox(height: 10),
            Wrap(spacing: 6, runSpacing: 6, children: [
              chip(Icons.calendar_month, donem),
              if (bugun > 0) chip(Icons.agriculture, 'Bugün $bugun iş'),
              if (kalan > 0.5) chip(Icons.hourglass_bottom, 'Alacak ${tl(kalan)}') else chip(Icons.check_circle_outline, 'Alacak yok'),
            ]),
          ]),
        ),
        if (genis) ...[const SizedBox(width: 16), SizedBox(width: cons.maxWidth * 0.3, child: soz)],
      ]);
        // Dar ekranda sağda yer kalmadığı için söz altta, sağa yaslı durur
        return genis ? ust : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [ust, const SizedBox(height: 10), soz]);
      }),
    ),
      ),
    ),
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await S.load();
  } catch (e) {
    runApp(AcilisHatasi('$e'));
    return;
  }
  await Nat.init();
  planlaBildirim();
  runApp(const App());
}

// Veri okunamazsa uygulama açılmaz ve hiçbir şey kaydedilmez
class AcilisHatasi extends StatelessWidget {
  final String hata;
  const AcilisHatasi(this.hata, {super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.error_outline, size: 48, color: red),
                const SizedBox(height: 12),
                const Text('Veriler okunamadı. Hiçbir şey silinmedi ve kaydedilmedi.', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(hata, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: grey)),
                const SizedBox(height: 16),
                const FilledButton(onPressed: main, child: Text('Tekrar dene')),
              ]),
            ),
          ),
        ),
      );
}

class App extends StatelessWidget {
  const App({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: S,
        builder: (context, _) => MaterialApp(
          title: 'İş Takip',
          debugShowCheckedModeBanner: false,
          locale: const Locale('tr', 'TR'),
          supportedLocales: const [Locale('tr', 'TR')],
          localizationsDelegates: const [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate, GlobalCupertinoLocalizations.delegate],
          scrollBehavior: const MaterialScrollBehavior().copyWith(dragDevices: {ui.PointerDeviceKind.touch, ui.PointerDeviceKind.mouse, ui.PointerDeviceKind.stylus, ui.PointerDeviceKind.trackpad}),
          themeMode: S.ayar['tema'] == 'koyu' ? ThemeMode.dark : (S.ayar['tema'] == 'acik' ? ThemeMode.light : ThemeMode.system),
          theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: amber, brightness: Brightness.light),
            scaffoldBackgroundColor: bg,
            pageTransitionsTheme: softPages,
            appBarTheme: AppBarTheme(
                backgroundColor: navy, foregroundColor: Colors.white, elevation: 0, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white)),
            navigationBarTheme: NavigationBarThemeData(
                backgroundColor: Colors.white, indicatorColor: amber.withAlpha(70), labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
          ),
          darkTheme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: amber, brightness: Brightness.dark),
            scaffoldBackgroundColor: bgDark,
            pageTransitionsTheme: softPages,
            appBarTheme: AppBarTheme(
                backgroundColor: navy, foregroundColor: Colors.white, elevation: 0, titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: Colors.white)),
          ),
          builder: (context, child) {
            darkMode = Theme.of(context).brightness == Brightness.dark;
            final inner = LockGate(
                child: LayoutBuilder(builder: (c, cons) {
              final w = S.ayar['pencere'] == 'dar' ? 560.0 : (S.ayar['pencere'] == 'orta' ? 1000.0 : 0.0);
              if (cons.maxWidth <= 760 || w == 0 || cons.maxWidth <= w) return child ?? const SizedBox();
              return Container(color: const Color(0xFFD1D5DB), child: Align(alignment: Alignment.topCenter, child: SizedBox(width: w, height: double.infinity, child: child ?? const SizedBox())));
            }));
            final isik = S.ayar['isik'] != '0' && !MediaQuery.disableAnimationsOf(context);
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(mq.textScaler.scale(1) * yaziK)),
              child: Stack(alignment: Alignment.topLeft, children: [
                Positioned.fill(child: inner),
                if (isik) const Positioned.fill(child: IgnorePointer(child: EdgeGlow())),
                const Positioned.fill(key: ValueKey('acilis'), child: AcilisEkrani()),
              ]),
            );
          },
          home: const Home(),
        ),
      );
}

void Function(int)? goTab;

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int i = 0;
  @override
  void initState() {
    super.initState();
    goTab = (v) => setState(() => i = v);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      pazarTatiliIsle();
      // Günde bir kez seçiliyse, bugün gösterildiyse tekrar açılmaz
      final gundeBir = S.ayar['acilis_gunde_bir'] != '0';
      if (gundeBir && S.ayar['acilis_son'] == todayIso()) return;
      final due = acilisAcik('bakim') ? S.bakimDurum.where((b) => b.durum == 'gec').toList() : <BStat>[];
      final gec = acilisAcik('alacak') ? S.gecAlacak : <CStat>[], bl = acilisAcik('belge') ? S.belgeUyari : <R>[], sg = acilisAcik('soz') ? S.sozGelen : <CStat>[];
      final puanYok = acilisAcik('puantaj') && dunPuantajEksik(), girisYok = acilisAcik('giris') && dunGirisEksik();
      if ((due.isNotEmpty || gec.isNotEmpty || bl.isNotEmpty || sg.isNotEmpty || puanYok || girisYok) && mounted) {
        if (gundeBir) {
          S.ayar['acilis_son'] = todayIso();
          S.commit();
        }
        Widget h(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 2), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
        showDialog(
            context: context,
            builder: (x) => AlertDialog(
                  title: const Text('🔔 Hatırlatmalar'),
                  content: SingleChildScrollView(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (puanYok) h('Dünün (${dshow(dunIso())}) puantajı girilmedi'),
                      if (girisYok) h('Dün (${dshow(dunIso())}) hiç iş veya gider girilmedi'),
                      if (gec.isNotEmpty) h('${S.alacakGun} günü geçen alacaklar (${gec.length} müşteri, ${tl(gec.fold<double>(0.0, (a, s) => a + s.kalan))})'),
                      for (final s in gec.take(5)) Text('• ${s.name} – ${tl(s.kalan)} (${daysSince(s.oldest)} gün)'),
                      if (sg.isNotEmpty) h('Ödeme sözü günü gelenler'),
                      for (final s in sg.take(5)) Text('• ${s.name} – ${tl(s.kalan)}'),
                      if (bl.isNotEmpty) h('Süresi dolan / dolmak üzere olan belgeler'),
                      for (final r in bl.take(5)) Text('• ${r['makina'] ?? ''} ${r['tur'] ?? ''} – ${gunKala(r['bitis']) < 0 ? 'süresi doldu' : '${gunKala(r['bitis'])} gün kaldı'}'),
                      if (due.isNotEmpty) h('Bakımı gelen araçlar'),
                      for (final b in due.take(5)) Text('• ${b.makina} – ${b.tur}'),
                    ]),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(x), child: const Text('Sonra')),
                    if (puanYok)
                      TextButton(
                          onPressed: () {
                            Navigator.pop(x);
                            setState(() => i = 7);
                          },
                          child: const Text('Puantaj')),
                    if (girisYok)
                      TextButton(
                          onPressed: () {
                            Navigator.pop(x);
                            setState(() => i = 1);
                          },
                          child: const Text('İşler')),
                    if (gec.isNotEmpty || sg.isNotEmpty)
                      TextButton(
                          onPressed: () {
                            Navigator.pop(x);
                            push(context, const TahsilatPage());
                          },
                          child: const Text('Tahsilat')),
                    if (bl.isNotEmpty)
                      TextButton(
                          onPressed: () {
                            Navigator.pop(x);
                            push(context, const BelgePage());
                          },
                          child: const Text('Belgeler')),
                    if (due.isNotEmpty)
                      FilledButton(
                          onPressed: () {
                            Navigator.pop(x);
                            setState(() => i = 5);
                          },
                          child: const Text('Bakım')),
                  ],
                ));
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: i, children: [const OzetTab(), IslerTab(), MazotTab(), const MusteriTab(), const MakinaTab(), BakimTab(), GiderTab(), const PuantajTab()]),
        bottomNavigationBar: ListenableBuilder(
          listenable: S,
          builder: (c, _) {
            // [sıra, ikon, seçili ikon, ad, uyarı sayısı]; sıra -1 = Diğer
            final secili = altMenu();
            final ana = <List<Object>>[
              [0, Icons.dashboard_outlined, Icons.dashboard, 'Özet', 0],
              for (final n in secili) [n, sekmeler[n]!.$1, sekmeler[n]!.$2, sekmeler[n]!.$3, sekmeUyari(n)],
              [-1, Icons.menu, Icons.menu_open, 'Diğer', (digerGizli('notlar') ? 0 : S.notUyari.length) + [for (final n in sekmeler.keys) if (!secili.contains(n) && !digerGizli('e$n')) sekmeUyari(n)].fold<int>(0, (a, v) => a + v)],
            ];
            final digerSecili = i != 0 && !secili.contains(i);
            return Material(
              color: cardC(context),
              elevation: 8,
              child: SafeArea(
                top: false,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const BulutSeridi(),
                  SizedBox(
                    height: 62 * yaziK,
                    child: Row(children: [
                      for (final it in ana)
                        Expanded(child: _navItem(c, it, it[0] == -1 ? digerSecili : it[0] == i)),
                    ]),
                  ),
                ]),
              ),
            );
          },
        ),
      );

  Widget _navItem(BuildContext c, List<Object> it, bool on) {
    final sira = it[0] as int, cnt = it[4] as int;
    return InkWell(
      onTap: () => sira == -1 ? _diger(c) : setState(() => i = sira),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Badge(isLabelVisible: cnt > 0, label: Text('$cnt'), child: Icon(on ? it[2] as IconData : it[1] as IconData, color: on ? inkNavy : grey, shadows: on && neonAcik ? [Shadow(color: neonRenk(amber), blurRadius: 7.0 * neonGuc)] : null)),
        const SizedBox(height: 3),
        Text(it[3] as String, maxLines: 1, style: TextStyle(fontSize: 11, fontWeight: on ? FontWeight.w700 : FontWeight.w500, color: on ? inkNavy : grey)),
        Container(margin: const EdgeInsets.only(top: 3), height: 3, width: on ? 22 : 0, decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(2), boxShadow: on ? neonGlow(c, amber) : null)),
      ]),
    );
  }

  void _diger(BuildContext c) => showModalBottomSheet(
        context: c,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (x) {
          Widget sec(IconData ic, String ad, VoidCallback f, [int cnt = 0]) => ListTile(
                leading: Icon(ic),
                title: Text(ad),
                trailing: cnt > 0 ? Badge(label: Text('$cnt')) : null,
                onTap: () {
                  Navigator.pop(x);
                  f();
                },
              );
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                for (final n in sekmeler.keys)
                  if (!altMenu().contains(n) && !digerGizli('e$n')) sec(sekmeler[n]!.$2, sekmeler[n]!.$3, () => setState(() => i = n), sekmeUyari(n)),
                const Divider(height: 1),
                if (!digerGizli('fatura')) sec(Icons.description_outlined, 'Fatura takibi', () => push(c, const FaturaPage())),
                if (!digerGizli('bosgun')) sec(Icons.event_busy, 'Boş gün raporu', () => push(c, const BosGunPage())),
                if (!digerGizli('harita')) sec(Icons.map, 'İşlerim haritada', () => push(c, const HaritaPage())),
                if (!digerGizli('gunsonu')) sec(Icons.today, 'Gün sonu özeti', () => push(c, const GunSonuPage())),
                if (!digerGizli('sunum')) sec(Icons.slideshow, 'Aylık / yıllık sunum', () => sunumSec(c)),
                if (!digerGizli('notlar')) sec(Icons.checklist, 'Notlar ve yapılacaklar', () => push(c, const NotlarPage()), S.notUyari.length),
                if (!digerGizli('gecmis')) sec(Icons.history, 'Kayıt geçmişi', () => push(c, const GecmisPage())),
                if (!digerGizli('cop')) sec(Icons.delete_outline, 'Çöp kutusu', () => push(c, const CopPage()), S.cop.length),
              ]),
            ),
          );
        },
      );
}

// ============================ ORTAK BİLEŞENLER ============================
class Box extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap, onLongPress;
  final Color? color, border;
  final EdgeInsets pad;
  final double bottom;
  final Color? neon;
  const Box({super.key, required this.child, this.neon, this.onTap, this.onLongPress, this.color, this.border, this.pad = const EdgeInsets.all(14), this.bottom = 10});
  @override
  Widget build(BuildContext context) {
    final d = isDark(context);
    final fill = color == null ? (d ? cardDark : Colors.white) : (d ? Color.alphaBlend(color!.withAlpha(40), cardDark) : color!);
    return fadeIn(
      ms: 300,
      dy: 12,
      child: Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: DecoratedBox(
         decoration: BoxDecoration(borderRadius: BorderRadius.circular(16), boxShadow: neon == null ? null : neonGlow(context, neon!)),
         child: Material(
          // saydam dolgu ışığı kutunun içine geçirmesin
          color: neon == null || !neonAcik ? fill : Color.alphaBlend(fill, d ? cardDark : Colors.white),
          elevation: d ? 0 : 1.5,
          shadowColor: Colors.black45,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: border ?? (d ? lineDark : line), width: border == null ? 1 : 1.6)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            onLongPress: onLongPress,
            onSecondaryTap: onLongPress, // bilgisayarda sağ tık
            child: Stack(fit: StackFit.passthrough, children: [
              Padding(padding: pad, child: child),
              if (border != null)
                Positioned(
                  left: 0,
                  top: 10,
                  bottom: 10,
                  child: Container(width: 4, decoration: BoxDecoration(color: border, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4)))),
                ),
            ]),
          ),
        ),
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String t;
  final Color c;
  const Pill(this.t, this.c, {super.key});
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(color: c.withAlpha(30), borderRadius: BorderRadius.circular(20)),
        child: Text(t, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: c)),
      );
}

class Avatar extends StatelessWidget {
  final String name;
  final IconData? icon;
  const Avatar(this.name, {super.key, this.icon});
  @override
  Widget build(BuildContext context) {
    const pal = [blue, green, orange, Color(0xFF7C3AED), Color(0xFF0891B2), Color(0xFFDB2777)];
    final col = pal[name.runes.fold(0, (a, b) => a + b) % pal.length];
    final t = name.trim();
    return CircleAvatar(
      radius: 20,
      backgroundColor: col.withAlpha(35),
      child: icon != null ? Icon(icon, color: col, size: 20) : Text(t.isEmpty ? '?' : String.fromCharCode(t.runes.first).toUpperCase(), style: TextStyle(color: col, fontWeight: FontWeight.w700)),
    );
  }
}

class StatCard extends StatelessWidget {
  final String label, value;
  final Color? color;
  final IconData? icon;
  final double? trend; // önceki döneme göre % değişim (null: gösterme)
  final bool upGood; // artış iyi mi? (gider için false)
  final String trendLabel;
  const StatCard(this.label, this.value, {super.key, this.color, this.icon, this.trend, this.upGood = true, this.trendLabel = ''});

  Widget _trend() {
    final t = trend!;
    if (t.abs() < 0.5) return Text('≈ aynı · $trendLabel', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 10.5, color: grey));
    final c = ((t >= 0) == upGood) ? green : red;
    final pct = t.abs() >= 1000 ? '999+' : t.abs().round().toString();
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(t >= 0 ? Icons.arrow_upward : Icons.arrow_downward, size: 12, color: c),
      const SizedBox(width: 2),
      Flexible(child: Text('%$pct $trendLabel', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: c, fontWeight: FontWeight.w600))),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final ozel = KartRengi.of(context); // kullanıcının bu kutu için seçtiği renk
    final color = ozel ?? this.color;
    final isik = ozel ?? (this.color == null || this.color == grey ? amber : this.color!);
    return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            boxShadow: neonGlow(context, isik),
            color: ozel == null ? cardC(context) : Color.alphaBlend(ozel.withValues(alpha: 0.14), cardC(context)),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: neonAcik ? neonRenk(isik) : ozel ?? lineC(context), width: neonAcik ? 1.4 : 1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          Row(children: [
            if (icon != null) Icon(icon, size: 15, color: color ?? grey),
            if (icon != null) const SizedBox(width: 4),
            Expanded(child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: grey, fontSize: 12))),
          ]),
          const SizedBox(height: 6),
          FittedBox(fit: BoxFit.scaleDown, child: AnimVal(value, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: color))),
          if (trend != null) Padding(padding: const EdgeInsets.only(top: 3), child: _trend()),
        ]),
      );
  }
}

// ---- Neon ışık (Ayarlar'dan kapatılabilir) ----
// Şiddet: 0 kapalı, 1 az, 2 orta, 3 güçlü (eski aç/kapat ayarı da geçerli)
int get neonGuc => int.tryParse(S.ayar['neon_guc'] ?? '') ?? (S.ayar['neon'] == '0' ? 0 : 2);
bool get neonAcik => neonGuc > 0;

// Tek neon rengi seçilmişse o, yoksa öğenin kendi rengi
Color neonRenk(Color renk) {
  final k = int.tryParse(S.ayar['neon_renk'] ?? '');
  return k == null ? renk : Color(k);
}

// Koyu temada daha belirgin, açık temada hafif
List<BoxShadow> neonGlow(BuildContext c, Color renk) {
  if (!neonAcik) return const [];
  final d = isDark(c);
  final r = neonRenk(renk);
  final g = const [0.0, 0.55, 1.0, 1.7][neonGuc.clamp(0, 3)];
  return [
    BoxShadow(color: r.withValues(alpha: ((d ? 0.55 : 0.38) * g).clamp(0.0, 1.0)), blurRadius: 9 * g, spreadRadius: 0.5),
    BoxShadow(color: r.withValues(alpha: ((d ? 0.25 : 0.16) * g).clamp(0.0, 1.0)), blurRadius: 22 * g, spreadRadius: 1),
  ];
}

Widget two(String a, String b, {Color? ac, Color? bc}) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text(a, style: TextStyle(fontWeight: FontWeight.w700, color: ac)),
      Text(b, style: TextStyle(fontSize: 11.5, color: bc ?? grey)),
    ]);

Widget secTitle(String t, {Widget? trailing}) => Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Row(children: [
        Container(width: 3, height: 13, margin: const EdgeInsets.only(right: 8), decoration: BoxDecoration(color: amber, borderRadius: BorderRadius.circular(2))),
        Expanded(child: Text(t.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .6, color: grey))),
        if (trailing != null) trailing,
      ]),
    );

Widget searchBox(ValueChanged<String> f, String hint) => Builder(
    builder: (c) => TextField(
          onChanged: f,
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: hint,
              filled: true,
              fillColor: cardC(c),
              isDense: true,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: lineC(c))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: lineC(c)))),
        ));

Widget agePill(CStat s) {
  if (s.oldest == null || s.kalan <= 0.5) return const SizedBox();
  final d = daysSince(s.oldest);
  final col = d >= S.alacakGun ? red : (d > 60 ? orange : grey);
  return Pill('En eski ödenmemiş iş: ${dshow(s.oldest)} · $d gün', col);
}

class YilDrop extends StatelessWidget {
  const YilDrop({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: ayF,
      builder: (_, v, __) => Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<int>(
                dropdownColor: Colors.white,
                value: ayF.yil,
                style: const TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.w600),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('Tüm yıllar')),
                  for (final y in AyDrop.yillar()) DropdownMenuItem(value: y, child: Text('$y')),
                ],
                onChanged: (x) => ayF.yil = x ?? 0,
              ),
            ),
          ));
}

class AyDrop extends StatelessWidget {
  const AyDrop({super.key});

  static List<int> yillar() {
    final y = <int>{DateTime.now().year, ayF.yil, for (var i = 2026; i <= 2035; i++) i};
    for (final l in [S.isler, S.giderler, S.mazot]) {
      for (final r in l) {
        final v = yr(r);
        if (v > 2000) y.add(v);
      }
    }
    y.remove(0);
    return y.toList()..sort((a, b) => a.compareTo(b));
  }

  Widget _box(Widget child) => Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: DropdownButtonHideUnderline(child: child),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
      valueListenable: ayF,
      builder: (_, v, __) => Row(mainAxisSize: MainAxisSize.min, children: [
            _box(DropdownButton<int>(
              dropdownColor: Colors.white,
              value: ayF.yil,
              style: const TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.w600),
              items: [
                const DropdownMenuItem(value: 0, child: Text('Tüm yıllar')),
                for (final y in yillar()) DropdownMenuItem(value: y, child: Text('$y')),
              ],
              onChanged: (x) => ayF.yil = x ?? 0,
            )),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: _box(DropdownButton<int>(
                dropdownColor: Colors.white,
                value: v,
                style: const TextStyle(color: Colors.black87, fontSize: 14, fontWeight: FontWeight.w600),
                items: [for (var i = 0; i < aylar.length; i++) DropdownMenuItem(value: i, child: Text(aylar[i]))],
                onChanged: (x) => ayF.value = x ?? 0,
              )),
            ),
          ]));
}

Future<List<String>?> pickMulti(BuildContext c, String title, List<String> opts, List<String> cur) {
  final sel = <String>{...cur};
  return showDialog<List<String>>(
      context: c,
      builder: (_) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
                title: Text(title),
                content: SizedBox(
                  width: double.maxFinite,
                  child: ListView(shrinkWrap: true, children: [
                    for (final o in opts)
                      CheckboxListTile(
                        dense: true,
                        value: sel.contains(o),
                        title: Text(o),
                        onChanged: (v) => set(() {
                          if (v == true) {
                            sel.add(o);
                          } else {
                            sel.remove(o);
                          }
                        }),
                      ),
                  ]),
                ),
                actions: [
                  TextButton(
                      onPressed: () => set(() {
                            if (sel.length == opts.length) {
                              sel.clear();
                            } else {
                              sel.addAll(opts);
                            }
                          }),
                      child: Text(sel.length == opts.length ? 'Hiçbiri' : 'Tümünü seç')),
                  TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Vazgeç')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, [for (final o in opts) if (sel.contains(o)) o]), child: const Text('Tamam')),
                ],
              )));
}

Future<String?> pickKey(BuildContext c, String title, List<String> opts, String? cur) {
  var q = '';
  return showDialog<String>(
      context: c,
      builder: (_) => StatefulBuilder(builder: (ctx, set) {
            final k = norm(q);
            final l = opts.where((o) => k.isEmpty || norm(o).contains(k)).toList();
            return AlertDialog(
              title: Text(title),
              content: SizedBox(
                width: double.maxFinite,
                height: 420,
                child: Column(children: [
                  TextField(autofocus: true, decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Ara…'), onChanged: (v) => set(() => q = v)),
                  Expanded(
                    child: ListView(children: [
                      if (k.isEmpty) ListTile(leading: const Icon(Icons.clear_all), title: const Text('Tümü'), onTap: () => Navigator.pop(ctx, '')),
                      for (final o in l) ListTile(title: Text(o), selected: o == cur, onTap: () => Navigator.pop(ctx, o)),
                    ]),
                  ),
                ]),
              ),
            );
          }));
}

Future<String?> askName(BuildContext c, String title, [String init = '']) {
  final t = TextEditingController(text: init);
  return showDialog<String>(
      context: c,
      builder: (x) => AlertDialog(
            title: Text(title),
            content: TextField(controller: t, autofocus: true, decoration: const InputDecoration(border: OutlineInputBorder())),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Vazgeç')),
              FilledButton(onPressed: () => Navigator.pop(x, t.text.trim()), child: const Text('Kaydet')),
            ],
          ));
}

// ============================ FORM ============================
class Fld {
  final String k, l, t; // t=metin, n=sayı, d=tarih, p=seçmeli yazı, s=açılır liste, m=çok satır
  final List<String> opts;
  final bool warn;
  const Fld(this.k, this.l, [this.t = 't', this.opts = const [], this.warn = false]);
}

const turler = ['giren=Depoya giriş', 'cikan=Makinaya yakıt (depodan)', 'alim=Dışarıdan alım'];

Future<R?> showForm(BuildContext c, String title, List<Fld> fl, R init, {bool canDelete = false}) =>
    showModalBottomSheet<R>(context: c, isScrollControlled: true, showDragHandle: true, builder: (_) => _FormSheet(title, fl, init, canDelete));

class _FormSheet extends StatefulWidget {
  final String title;
  final List<Fld> fl;
  final R init;
  final bool canDelete;
  const _FormSheet(this.title, this.fl, this.init, this.canDelete);
  @override
  State<_FormSheet> createState() => _FormState();
}

class _FormState extends State<_FormSheet> {
  final ctl = <String, TextEditingController>{};
  @override
  void initState() {
    super.initState();
    for (final f in widget.fl) {
      var v = widget.init[f.k] ?? '';
      if (f.k == 'kdv_oran' && v.isEmpty) v = S.ayar['kdv_oran'] ?? '20';
      if (f.t == 'd') v = dshow(v.isEmpty ? todayIso() : v);
      if (f.t == 's' && v.isEmpty) v = f.opts.first.split('=').first;
      if (f.t == 'n') v = BinlikFmt.goster(v);
      ctl[f.k] = TextEditingController(text: v);
    }
  }

  Future<void> _save() async {
    final o = <String, String>{};
    for (final f in widget.fl) {
      var v = ctl[f.k]!.text.trim();
      if (f.warn && v.isNotEmpty) {
        final r = await confirmSimilar(context, v, f.opts, f.l.split(' ').first);
        if (r == null) return;
        v = r;
        ctl[f.k]!.text = r;
      }
      o[f.k] = f.t == 'd' ? dparse(v) : (f.t == 'n' ? BinlikFmt.duz(v) : v);
    }
    if (!mounted) return;
    Navigator.pop(context, o);
  }

  void _auto() {
    if (widget.init['id'] != null) return;
    final u = ctl['ucret'];
    if (u == null || u.text.trim().isNotEmpty) return;
    final k = ctl['makina']?.text ?? '';
    if (k.trim().isEmpty) return;
    final v = S.lastUcret(ctl['musteri']?.text ?? '', k);
    if (v != null) u.text = BinlikFmt.goster(v);
  }

  Widget _field(Fld f) {
    final c = ctl[f.k]!;
    if (f.t == 'b') {
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(f.l),
        value: c.text == '1',
        onChanged: (v) => setState(() => c.text = v == true ? '1' : ''),
      );
    }
    if (f.t == 's') {
      return DropdownButtonFormField<String>(
        initialValue: c.text,
        decoration: InputDecoration(labelText: f.l, border: const OutlineInputBorder()),
        items: [for (final o in f.opts) DropdownMenuItem(value: o.split('=').first, child: Text(o.split('=').last))],
        onChanged: (v) => c.text = v ?? c.text,
      );
    }
    Widget? suf;
    if (f.t == 'p') {
      suf = PopupMenuButton<String>(
        icon: const Icon(Icons.arrow_drop_down),
        onSelected: (v) => setState(() {
          c.text = v;
          _auto();
        }),
        itemBuilder: (_) => [for (final o in f.opts) PopupMenuItem(value: o, child: Text(o))],
      );
    } else if (f.t == 'd') {
      suf = IconButton(
        icon: const Icon(Icons.event),
        onPressed: () async {
          final d = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2040));
          if (d != null) setState(() => c.text = dshow(d.toIso8601String()));
        },
      );
    } else if (f.t == 'g') {
      suf = IconButton(
        icon: const Icon(Icons.my_location),
        tooltip: 'Şu anki konumu al',
        onPressed: () async {
          final l = await Nat.location();
          if (!mounted) return;
          if (l == null) {
            msg(context, 'Konum alınamadı (konum iznini verin, GPS\'i açın).');
          } else {
            setState(() => c.text = '${l[0].toStringAsFixed(6)},${l[1].toStringAsFixed(6)}');
          }
        },
      );
    }
    final tf = TextField(
      controller: c,
      onChanged: f.t == 'p'
          ? (_) {
              setState(() {});
              _auto();
            }
          : null,
      inputFormatters: f.t == 'n' ? [BinlikFmt()] : null,
      keyboardType: f.t == 'n' ? const TextInputType.numberWithOptions(decimal: true) : (f.t == 'm' ? TextInputType.multiline : TextInputType.text),
      minLines: f.t == 'm' ? 2 : 1,
      maxLines: f.t == 'm' ? 5 : 1,
      decoration: InputDecoration(labelText: f.l, border: const OutlineInputBorder(), suffixIcon: suf),
    );
    if (f.t != 'p') return tf;
    final sg = c.text.trim().isEmpty ? <String>[] : similar(c.text, f.opts);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      tf,
      if (sg.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const Text('Kayıtlı olanlar:', style: TextStyle(fontSize: 12, color: grey)),
            for (final x in sg) ActionChip(label: Text(x), onPressed: () => setState(() {
                  c.text = x;
                  _auto();
                })),
          ]),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 14),
            for (final f in widget.fl) Padding(padding: const EdgeInsets.only(bottom: 12), child: _field(f)),
            Row(children: [
              if (widget.canDelete)
                TextButton.icon(
                    onPressed: () => Navigator.pop(context, <String, String>{'_del': '1'}),
                    icon: const Icon(Icons.delete_outline, color: red),
                    label: const Text('Sil', style: TextStyle(color: red))),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Vazgeç')),
              const SizedBox(width: 8),
              FilledButton(onPressed: _save, child: const Text('Kaydet')),
            ]),
          ]),
        ),
      );
}

Future<void> editRec(BuildContext c, List<R> list, String title, List<Fld> fl, {R? rec, R? defaults}) async {
  var res = await showForm(c, rec == null ? 'Yeni $title' : '$title düzenle', fl, rec ?? defaults ?? {}, canDelete: rec != null);
  // Yeni kayıt eskisine çok benziyorsa sor
  while (res != null && rec == null) {
    final benzer = benzerKayit(list, {...?defaults, ...res});
    if (benzer == null) break;
    if (!c.mounted) return;
    final secim = await showDialog<String>(
        context: c,
        builder: (d) => AlertDialog(
              title: const Text('Bu kayıt zaten var gibi'),
              content: Text(kayitOzet(identical(list, S.isler) ? 'isler' : (identical(list, S.giderler) ? 'giderler' : 'mazot'), benzer)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d), child: const Text('Vazgeç')),
                TextButton(onPressed: () => Navigator.pop(d, 'duzenle'), child: const Text('Forma dön')),
                FilledButton(onPressed: () => Navigator.pop(d, 'kaydet'), child: const Text('Yine de kaydet')),
              ],
            ));
    if (secim == 'kaydet') break;
    if (secim != 'duzenle' || !c.mounted) return;
    res = await showForm(c, 'Yeni $title', fl, res);
  }
  if (res == null) return;
  if (identical(list, S.notlar) && res['_del'] != '1' && (res['metin'] ?? '').isEmpty) return;
  if (res['kdv'] == '1' && (res['kdv_oran'] ?? '').isNotEmpty) S.ayar['kdv_oran'] = res['kdv_oran']!;
  if (res['_del'] == '1') {
    final idx = rec == null ? -1 : list.indexOf(rec);
    final msgr = ScaffoldMessenger.of(c);
    final silinen = rec;
    list.remove(rec);
    msgr.showSnackBar(SnackBar(
        content: const Text('Kayıt silindi (30 gün çöp kutusunda)'),
        duration: const Duration(seconds: 6),
        action: SnackBarAction(
            label: 'GERİ AL',
            onPressed: () {
              if (silinen != null) {
                list.insert(idx < 0 || idx > list.length ? list.length : idx, silinen);
                S.commit();
              }
            })));
  } else if (rec == null) {
    final n = <String, String>{'id': S.id(), ...(defaults ?? {}), ...res};
    list.add(n);
    S.ensure(n);
  } else {
    rec.addAll(res);
    S.ensure(rec);
  }
  S.commit();
}

List<Fld> isFl() => [
      Fld('musteri', 'Müşteri / Adı Soyadı', 'p', S.musteriler, true),
      const Fld('tarih', 'Tarih', 'd'),
      Fld('makina', 'Makina', 'p', S.makinalar, true),
      Fld('operator', 'Operatör (ops.)', 'p', opNames(), true),
      const Fld('miktar', 'Saat (örn. 02:30) veya sefer sayısı'),
      const Fld('ucret', 'Birim ücret (₺)', 'n'),
      const Fld('kdv', 'KDV ekle (tutara eklenir)', 'b'),
      const Fld('kdv_oran', 'KDV oranı (%)', 'n'),
      const Fld('alinan', 'Alınan (₺)', 'n'),
      const Fld('fatura', 'Tamamına fatura kesildi', 'b'),
      const Fld('fatura_tutar', 'Kısmi fatura: kesilen tutar (₺)', 'n'),
      const Fld('fatura_yok', 'Bu işe fatura kesilmeyecek', 'b'),
      const Fld('santiye', 'Şantiye / adres (ops.)'),
      const Fld('konum', 'Konum (ops.) – simgeye dokunup alın', 'g'),
      const Fld('aciklama', 'Açıklama', 'm'),
    ];
List<Fld> tahsilatFl() => const [Fld('tarih', 'Tarih', 'd'), Fld('alinan', 'Tahsil edilen tutar (₺)', 'n'), Fld('aciklama', 'Açıklama', 'm')];
List<Fld> giderFl() => [
      Fld('kalem', 'Gider kalemi / kişi', 'p', {...S.giderler.map((e) => e['kalem'] ?? '')}.where((e) => e.isNotEmpty).toList(), true),
      const Fld('tarih', 'Tarih', 'd'),
      const Fld('tutar', 'Tutar (₺)', 'n'),
      const Fld('mz', 'Bu gider mazot ödemesi mi?', 's', ['0=Hayır', '1=Evet (mazot borcumdan düşer)']),
      const Fld('tip', 'Gider türü', 's', ['oto=Kalem ayarına göre', 'is=İş gideri', 'harici=İş harici gider (net kâra ve karlılığa dahil değil)']),
      Fld('kmak', 'Karlılıkta bu makinanın gideri (ops.: lastik, tamir vb.)', 'p', S.makinalar),
      const Fld('aciklama', 'Açıklama', 'm'),
    ];
List<Fld> mazotFl() => [
      const Fld('tur', 'Tür', 's', turler),
      const Fld('tarih', 'Tarih', 'd'),
      Fld('makina', 'Makina (depodan çıkış / dışarıdan alımda)', 'p', S.makinalar, true),
      const Fld('litre', 'Litre', 'n'),
      const Fld('tutar', 'Toplam tutar ₺ (alım/girişte, ops.)', 'n'),
      const Fld('aciklama', 'Açıklama', 'm'),
    ];

// ============================ RAPOR (PDF / EXCEL) ============================
class Rep {
  final String title, sub;
  final List<String> head;
  final List<List<Object>> rows;
  final List<Object> foot;
  final Set<int> money;
  final List<Rep> extra;
  final String? photo;
  Rep(this.title, this.head, this.rows, {this.sub = '', this.foot = const [], this.money = const {}, this.extra = const [], this.photo});
}

// Raporda başına bu işaret konan parça (", " ile ayrılmış) kırmızı yazılır
const kirmiziIm = '\u0001';

String cellText(Object v, int col, Rep r, {bool pdf = false}) {
  if (v is num) return r.money.contains(col) ? tl(v.toDouble(), pdf ? 'TL' : '₺') : f2(v.toDouble());
  return v.toString().replaceAll(kirmiziIm, '');
}

String toText(Rep r) {
  final b = StringBuffer('${r.title}\n${r.sub}\n\n');
  for (final row in r.rows) {
    b.writeln([for (var i = 0; i < row.length; i++) cellText(row[i], i, r)].join(' | '));
  }
  if (r.foot.isNotEmpty) b.writeln('\n${[for (var i = 0; i < r.foot.length; i++) cellText(r.foot[i], i, r)].join(' | ')}');
  return b.toString();
}

// ---- PDF ----
Future<pw.ImageProvider?> _img(String? p) async {
  try {
    final b = await photoBytes(p);
    return b == null ? null : pw.MemoryImage(b);
  } catch (_) {
    return null;
  }
}

List<pw.Widget> _pdfBlock(Rep r, {pw.ImageProvider? logo, bool dark = false, pw.ImageProvider? photo, String firm = ''}) {
  final n = r.head.length;
  final w = <int, pw.TableColumnWidth>{};
  for (var i = 0; i < n; i++) {
    var m = r.head[i].length;
    for (final row in r.rows) {
      final l = cellText(row[i], i, r, pdf: true).length;
      if (l > m) m = l;
    }
    w[i] = pw.FlexColumnWidth(m.clamp(4, 26).toDouble());
  }
  final right = [for (var i = 0; i < n; i++) r.rows.isNotEmpty && r.rows.first[i] is num];
  final pOrange = PdfColor.fromHex('#F08A1C');
  final pRed = PdfColor.fromHex('#B91C1C');
  PdfColor? negRed(Object v) => (v is num && v < 0) ? pRed : null;
  pw.Widget cell(String t, int i, {bool bold = false, PdfColor? color}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
        child: pw.Align(
            alignment: right[i] ? pw.Alignment.centerRight : pw.Alignment.centerLeft,
            child: pw.Text(t, style: pw.TextStyle(fontSize: 8.5, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal, color: color))),
      );
  pw.Widget renkliHucre(String ham) {
    final p = ham.split(', ');
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
      child: pw.RichText(
          text: pw.TextSpan(style: const pw.TextStyle(fontSize: 8.5), children: [
        for (var j = 0; j < p.length; j++)
          pw.TextSpan(
              text: '${p[j].replaceAll(kirmiziIm, '')}${j < p.length - 1 ? ', ' : ''}',
              style: p[j].startsWith(kirmiziIm) ? pw.TextStyle(color: pRed, fontWeight: pw.FontWeight.bold) : null),
      ])),
    );
  }

  return [
    pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(color: PdfColor.fromHex('#17181A'), border: pw.Border(bottom: pw.BorderSide(color: pOrange, width: 3))),
      child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(r.title, style: pw.TextStyle(color: PdfColors.white, fontSize: 15, fontWeight: pw.FontWeight.bold)),
            if (r.sub.isNotEmpty) pw.Text(r.sub, style: pw.TextStyle(color: PdfColor.fromHex('#FDBA74'), fontSize: 9)),
            if (firm.isNotEmpty) pw.Text(firm, style: const pw.TextStyle(color: PdfColors.grey400, fontSize: 8)),
            if (r.rows.isNotEmpty) pw.Text('${r.rows.length} kayıt', style: pw.TextStyle(color: pOrange, fontSize: 8, fontWeight: pw.FontWeight.bold)),
          ]),
        ),
        if (logo != null)
          pw.Container(
            padding: const pw.EdgeInsets.all(3),
            decoration: pw.BoxDecoration(color: dark ? PdfColors.black : PdfColors.white, borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4))),
            child: pw.Image(logo, height: 44),
          ),
      ]),
    ),
    pw.SizedBox(height: 8),
    if (photo != null) pw.Container(height: 130, alignment: pw.Alignment.center, margin: const pw.EdgeInsets.only(bottom: 8), child: pw.Image(photo, fit: pw.BoxFit.contain)),
    pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.3),
      columnWidths: w,
      children: [
        pw.TableRow(repeat: true, decoration: pw.BoxDecoration(color: PdfColor.fromHex('#2B2C30')), children: [for (var i = 0; i < n; i++) cell(r.head[i], i, bold: true, color: PdfColors.white)]),
        for (var k = 0; k < r.rows.length; k++)
          pw.TableRow(
              decoration: k.isOdd ? pw.BoxDecoration(color: PdfColor.fromHex('#FFF7ED')) : null,
              children: [for (var i = 0; i < n; i++) r.rows[k][i].toString().contains(kirmiziIm) ? renkliHucre(r.rows[k][i].toString()) : cell(cellText(r.rows[k][i], i, r, pdf: true), i, color: negRed(r.rows[k][i]))]),
        if (r.foot.isNotEmpty)
          pw.TableRow(
              decoration: pw.BoxDecoration(color: PdfColor.fromHex('#FFD9A0')),
              children: [for (var i = 0; i < n; i++) cell(cellText(r.foot[i], i, r, pdf: true), i, bold: true, color: negRed(r.foot[i]))]),
      ],
    ),
    pw.SizedBox(height: 16),
  ];
}

Future<List<int>> toPdf(Rep r) async {
  final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Bold.ttf'));
  final lp = await loadLogo();
  final logo = lp == null ? null : pw.MemoryImage(lp.orig);
  final wmImg = (lp != null && S.ayar['filigran'] != '0') ? pw.MemoryImage(lp.wm) : null;
  final photo = await _img(r.photo);
  final firm = [S.ayar['firma'] ?? '', S.ayar['tel'] ?? ''].where((e) => e.isNotEmpty).join(' · ');
  final doc = pw.Document();
  final wide = r.head.length > 6 || r.extra.any((e) => e.head.length > 6);
  doc.addPage(pw.MultiPage(
    pageTheme: pw.PageTheme(
      pageFormat: wide ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      theme: pw.ThemeData.withFont(base: reg, bold: bold),
      buildBackground: wmImg != null ? (ctx) => pw.FullPage(ignoreMargins: true, child: pw.Center(child: pw.Image(wmImg!, width: 380))) : null,
    ),
    footer: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 4),
      decoration: pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColor.fromHex('#F08A1C'), width: 0.8))),
      child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text(firm.isEmpty ? 'İş Takip · ${dshow(todayIso())}' : '$firm · ${dshow(todayIso())}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        pw.Text('Sayfa ${ctx.pageNumber}/${ctx.pagesCount}', style: pw.TextStyle(fontSize: 8, color: PdfColor.fromHex('#F08A1C'), fontWeight: pw.FontWeight.bold)),
      ]),
    ),
    build: (ctx) => [..._pdfBlock(r, logo: logo, dark: lp?.dark ?? false, photo: photo, firm: firm), for (final e in r.extra) ..._pdfBlock(e, logo: logo, dark: lp?.dark ?? false)],
  ));
  return doc.save();
}

// ---- EXCEL (.xlsx, harici paket gerektirmez) ----
final _crcT = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? (0xEDB88320 ^ (c >> 1)) : (c >> 1);
  }
  return c;
});
int _crc32(List<int> d) {
  var c = 0xFFFFFFFF;
  for (final b in d) {
    c = _crcT[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

Uint8List _zip(Map<String, List<int>> files) {
  final out = BytesBuilder(), cd = BytesBuilder();
  void w16(BytesBuilder b, int v) => b.add([v & 255, (v >> 8) & 255]);
  void w32(BytesBuilder b, int v) => b.add([v & 255, (v >> 8) & 255, (v >> 16) & 255, (v >> 24) & 255]);
  var off = 0;
  files.forEach((name, data) {
    final n = utf8.encode(name), c = _crc32(data);
    w32(out, 0x04034b50);
    w16(out, 20);
    w16(out, 0x0800);
    w16(out, 0);
    w16(out, 0);
    w16(out, 0x21);
    w32(out, c);
    w32(out, data.length);
    w32(out, data.length);
    w16(out, n.length);
    w16(out, 0);
    out.add(n);
    out.add(data);
    w32(cd, 0x02014b50);
    w16(cd, 20);
    w16(cd, 20);
    w16(cd, 0x0800);
    w16(cd, 0);
    w16(cd, 0);
    w16(cd, 0x21);
    w32(cd, c);
    w32(cd, data.length);
    w32(cd, data.length);
    w16(cd, n.length);
    w16(cd, 0);
    w16(cd, 0);
    w16(cd, 0);
    w16(cd, 0);
    w32(cd, 0);
    w32(cd, off);
    cd.add(n);
    off += 30 + n.length + data.length;
  });
  final cdb = cd.toBytes();
  out.add(cdb);
  w32(out, 0x06054b50);
  w16(out, 0);
  w16(out, 0);
  w16(out, files.length);
  w16(out, files.length);
  w32(out, cdb.length);
  w32(out, off);
  w16(out, 0);
  return out.toBytes();
}

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
String _col(int i) {
  var s = '';
  var n = i + 1;
  while (n > 0) {
    final r = (n - 1) % 26;
    s = String.fromCharCode(65 + r) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

const _xh = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
const _styles = '$_xh<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0.00"/></numFmts>'
    '<fonts count="4"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="14"/><name val="Calibri"/></font></fonts>'
    '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FF1F2937"/><bgColor indexed="64"/></patternFill></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="5"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="164" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1" applyNumberFormat="1"/>'
    '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs></styleSheet>';

String _sheetXml(Rep r) {
  final rows = <List<List<Object>>>[]; // her hücre: [değer, stil]
  rows.add([[r.title, 4]]);
  if (r.sub.isNotEmpty) rows.add([[r.sub, 0]]);
  rows.add([]);
  rows.add([for (final h in r.head) [h, 1]]);
  for (final row in r.rows) {
    rows.add([for (var i = 0; i < row.length; i++) [row[i], (row[i] is num && r.money.contains(i)) ? 2 : 0]]);
  }
  if (r.foot.isNotEmpty) rows.add([for (var i = 0; i < r.foot.length; i++) [r.foot[i], (r.foot[i] is num && r.money.contains(i)) ? 3 : 3]]);
  final widths = [for (var i = 0; i < r.head.length; i++) r.head[i].length];
  for (final row in r.rows) {
    for (var i = 0; i < row.length && i < widths.length; i++) {
      final l = row[i] is num ? 14 : row[i].toString().length;
      if (l > widths[i]) widths[i] = l;
    }
  }
  final b = StringBuffer('$_xh<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cols>');
  for (var i = 0; i < widths.length; i++) {
    b.write('<col min="${i + 1}" max="${i + 1}" width="${(widths[i] + 3).clamp(8, 45)}" customWidth="1"/>');
  }
  b.write('</cols><sheetData>');
  for (var ri = 0; ri < rows.length; ri++) {
    b.write('<row r="${ri + 1}">');
    for (var ci = 0; ci < rows[ri].length; ci++) {
      final v = rows[ri][ci][0], s = rows[ri][ci][1];
      final ref = '${_col(ci)}${ri + 1}';
      if (v is num) {
        b.write('<c r="$ref" s="$s"><v>$v</v></c>');
      } else if (v.toString().contains(kirmiziIm)) {
        final p = v.toString().split(', ');
        b.write('<c r="$ref" s="$s" t="inlineStr"><is>');
        for (var j = 0; j < p.length; j++) {
          final stil = p[j].startsWith(kirmiziIm) ? '<b/><color rgb="FFDC2626"/>' : '';
          b.write('<r><rPr>$stil<sz val="11"/><rFont val="Calibri"/></rPr><t xml:space="preserve">${_esc(p[j].replaceAll(kirmiziIm, ''))}${j < p.length - 1 ? ', ' : ''}</t></r>');
        }
        b.write('</is></c>');
      } else {
        b.write('<c r="$ref" s="$s" t="inlineStr"><is><t xml:space="preserve">${_esc(v.toString())}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

List<int> toXlsx(Rep r) {
  final all = [r, ...r.extra];
  final files = <String, List<int>>{};
  final ct = StringBuffer('$_xh<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  final wb = StringBuffer('$_xh<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final rel = StringBuffer('$_xh<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  for (var i = 0; i < all.length; i++) {
    final n = i + 1;
    var name = all[i].title.replaceAll(RegExp(r'[\\/?*\[\]:]'), ' ');
    if (name.length > 28) name = name.substring(0, 28);
    ct.write('<Override PartName="/xl/worksheets/sheet$n.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wb.write('<sheet name="${_esc(name)}${i == 0 ? '' : ' $n'}" sheetId="$n" r:id="rId$n"/>');
    rel.write('<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$n.xml"/>');
    files['xl/worksheets/sheet$n.xml'] = utf8.encode(_sheetXml(all[i]));
  }
  rel.write('<Relationship Id="rId${all.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>');
  ct.write('</Types>');
  wb.write('</sheets></workbook>');
  final ordered = <String, List<int>>{
    '[Content_Types].xml': utf8.encode(ct.toString()),
    '_rels/.rels': utf8.encode('$_xh<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
    'xl/workbook.xml': utf8.encode(wb.toString()),
    'xl/_rels/workbook.xml.rels': utf8.encode(rel.toString()),
    'xl/styles.xml': utf8.encode(_styles),
    ...files,
  };
  return _zip(ordered);
}

Future<String?> shareBytes(List<int> bytes, String name) => saveExport(bytes, name);

Future<void> exportSheet(BuildContext c, String title, Rep Function(int, String?) build,
        {List<String> scopes = const [], String? selLabel, List<String> Function()? selOptions, bool musteri = false, bool multi = false}) =>
    showModalBottomSheet(context: c, showDragHandle: true, isScrollControlled: true, builder: (_) => _ExportSheet(title, build, scopes, selLabel, selOptions, musteri, multi));

class _ExportSheet extends StatefulWidget {
  final String title;
  final Rep Function(int, String?) build;
  final List<String> scopes;
  final String? selLabel;
  final List<String> Function()? selOptions;
  final bool musteri, multi;
  const _ExportSheet(this.title, this.build, this.scopes, this.selLabel, this.selOptions, this.musteri, this.multi);
  @override
  State<_ExportSheet> createState() => _ExportState();
}

class _ExportState extends State<_ExportSheet> {
  int scope = 0;
  String? sel;
  bool busy = false;

  Future<void> _go(String t) async {
    setState(() => busy = true);
    try {
      final r = widget.build(scope, sel);
      final slug = '${norm(r.title).replaceAll(RegExp(r'[^a-z0-9]+'), '_')}_${todayIso()}';
      if (t == 'pdf') {
        final pth = await shareBytes(await toPdf(r), '$slug.pdf');
        if (pth != null && mounted) msg(context, 'İndirilenler klasörüne kaydedildi: $pth');
      } else if (t == 'xlsx') {
        final pth = await shareBytes(toXlsx(r), '$slug.xlsx');
        if (pth != null && mounted) msg(context, 'İndirilenler klasörüne kaydedildi: $pth');
      } else if (t == 'wa') {
        final single = widget.musteri && sel != null && !sel!.startsWith('Kategori: ');
        final txt = single ? waEkstre(sel!) : toWa(r);
        final ph = widget.musteri && sel != null ? S.telefon[norm(sel!)] : null;
        if (txt.length > 3300) {
          await Clipboard.setData(ClipboardData(text: txt));
          if (mounted) msg(context, 'Rapor uzun olduğu için panoya kopyalandı. WhatsApp\'ta yapıştırın.');
          if (mounted) await whatsapp(context, ph, '');
        } else {
          await whatsapp(context, ph, txt);
        }
      } else if (t == 'print' || t == 'printd') {
        if (!Nat.print) {
          if (mounted) msg(context, 'Bu sürümde yazdırma yok (temel sürüm). PDF olarak kaydedip yazdırabilirsiniz.');
        } else {
          final bytes = await toPdf(r);
          final ok = t == 'printd' ? await Nat.printDirect(bytes, slug) : await Nat.printPdf(bytes, slug);
          if (!ok && mounted) msg(context, t == 'printd' ? 'Direkt yazdırılamadı (yazıcı bulunamadı?). "Yazıcıya yazdır" ile deneyin.' : 'Yazdırma iptal edildi veya başlatılamadı.');
        }
      } else {
        await Clipboard.setData(ClipboardData(text: toText(r)));
        if (mounted) msg(context, 'Rapor metni panoya kopyalandı.');
      }
    } catch (e) {
      if (mounted) msg(context, 'Hata: $e');
    }
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
            if (widget.selLabel != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Material(
                  color: sel == null ? cardC(context) : amber.withAlpha(40),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: lineC(context))),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      if (widget.multi) {
                        final m = await pickMulti(context, widget.selLabel!, widget.selOptions!(), sel == null ? [] : sel!.split('\n'));
                        if (m != null) setState(() => sel = m.isEmpty ? null : m.join('\n'));
                        return;
                      }
                      final v = await pickKey(context, widget.selLabel!, widget.selOptions!(), sel);
                      if (v != null) setState(() => sel = v.isEmpty ? null : v);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                      child: Row(children: [
                        Icon(Icons.filter_alt_outlined, color: sel == null ? grey : inkNavy),
                        const SizedBox(width: 8),
                        Expanded(child: Text(sel?.replaceAll('\n', ', ') ?? '${widget.selLabel}: Tümü', style: TextStyle(fontWeight: FontWeight.w600, color: sel == null ? grey : inkNavy))),
                        if (sel != null) InkWell(onTap: () => setState(() => sel = null), child: const Icon(Icons.close, size: 20)) else const Icon(Icons.arrow_drop_down, color: grey),
                      ]),
                    ),
                  ),
                ),
              ),
            if (widget.scopes.length > 1 && sel == null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(spacing: 8, children: [
                  for (var i = 0; i < widget.scopes.length; i++) ChoiceChip(label: Text(widget.scopes[i]), selected: scope == i, onSelected: (_) => setState(() => scope = i)),
                ]),
              ),
            const SizedBox(height: 6),
            if (busy) const LinearProgressIndicator(),
            ListTile(leading: const Icon(Icons.picture_as_pdf, color: red), title: const Text('PDF olarak paylaş / kaydet'), onTap: busy ? null : () => _go('pdf')),
            ListTile(leading: const Icon(Icons.print), title: const Text('Yazıcıya yazdır'), subtitle: const Text('Yazıcıyı seçip yazdırır', style: TextStyle(fontSize: 12)), onTap: busy ? null : () => _go('print')),
            if (isDesktop)
              ListTile(leading: const Icon(Icons.print_outlined, color: green), title: const Text('Varsayılan yazıcıya direkt yazdır'), subtitle: const Text('Pencere açmadan hemen yazdırır', style: TextStyle(fontSize: 12)), onTap: busy ? null : () => _go('printd')),
            ListTile(leading: const Icon(Icons.table_chart, color: green), title: const Text('Excel (.xlsx) olarak paylaş / kaydet'), onTap: busy ? null : () => _go('xlsx')),
            ListTile(leading: const Icon(Icons.chat, color: Color(0xFF25D366)), title: const Text('WhatsApp\'a metin olarak gönder'), onTap: busy ? null : () => _go('wa')),
            ListTile(leading: const Icon(Icons.copy), title: const Text('Metin olarak kopyala'), onTap: busy ? null : () => _go('txt')),
          ]),
        ),
      );
}

// ---- Rapor içerikleri ----
Rep repMusteri(int scope, [String? kat, int y = 0, int mo = 0]) {
  final kk = kat == 'Kategorisiz' ? '' : kat;
  final dn = '${y == 0 ? 'Tüm yıllar' : y}${mo == 0 ? '' : ' · ${aylar[mo]}'}';
  final l = S.custOfP(y, mo).values.where((s) => s.durum != 'yok' && (scope == 0 || s.kalan > 0.5) && (kat == null || S.mCat(s.name) == kk)).toList()..sort((a, b) => b.kalan.compareTo(a.kalan));
  final names = {...l.map((s) => norm(s.name))};
  final det = donemListe(S.isler, y, mo).where((r) => names.contains(norm(r['musteri'] ?? ''))).toList()
    ..sort((a, b) {
      final c = norm(a['musteri'] ?? '').compareTo(norm(b['musteri'] ?? ''));
      return c != 0 ? c : cmpDate(a, b);
    });
  return Rep(
    kat != null ? 'Müşteri - $kat' : (scope == 0 ? 'Müşteri Raporu' : 'Borçlu Müşteriler'),
    ['Müşteri', 'Kategori', 'İş', 'Borç', 'Alınan', 'Kalan', 'Durum', 'En eski ödenmemiş'],
    [for (final s in l) [s.name, S.mCat(s.name), s.n, s.borc, s.alinan, s.kalan, durumAd[s.durum]!, (s.oldest != null && s.kalan > 0.5) ? dshow(s.oldest) : '']],
    sub: 'Dönem: $dn · ${l.length} müşteri · Tarih: ${dshow(todayIso())}',
    foot: ['TOPLAM', '', l.fold<int>(0, (a, s) => a + s.n), l.fold<double>(0.0, (a, s) => a + s.borc), l.fold<double>(0.0, (a, s) => a + s.alinan), l.fold<double>(0.0, (a, s) => a + s.kalan), '', ''],
    money: {3, 4, 5},
    extra: [
      Rep('Is detayi', ['Müşteri', 'Tarih', 'Makina', 'Miktar', 'Birim ücret', 'Toplam ücret', 'KDV', 'Borç', 'Alınan'],
          [for (final r in det) [r['musteri'] ?? '', dshow(r['tarih']), r['makina'] ?? '', r['miktar'] ?? '', toD(r['ucret']), borcNet(r), kdvTutar(r), borc(r), toD(r['alinan'])]],
          sub: 'Dönem: $dn · iş ve tahsilat kayıtları', money: {4, 5, 6, 7, 8})
    ],
  );
}

Rep repGider(int m, [String? sel]) {
  var l = S.byMonth(S.giderler, m);
  String? cat, kalem;
  if (sel != null) {
    if (sel.startsWith('Kategori: ')) {
      cat = sel.substring(10);
    } else {
      kalem = sel;
    }
  }
  if (kalem != null) l = l.where((r) => norm(r['kalem'] ?? '') == norm(kalem!)).toList();
  if (cat != null) l = l.where((r) => S.gCat(r['kalem'] ?? '') == (cat == 'Kategorisiz' ? '' : cat)).toList();
  final tot = sum(l, (r) => toD(r['tutar']));
  if (kalem != null) {
    final d = [...l]..sort(cmpDate);
    return Rep('Gider - $kalem', ['Tarih', 'Açıklama', 'Tutar'], [for (final r in d) [dshow(r['tarih']), r['aciklama'] ?? '', toD(r['tutar'])]],
        sub: 'Dönem: ${donemAdi(m)} · ${l.length} kayıt', foot: ['TOPLAM', '', tot], money: {2});
  }
  final g = groupBy(l, (r) => r['kalem'] ?? '-')..sort((a, b) => sum(b.l, (r) => toD(r['tutar'])).compareTo(sum(a.l, (r) => toD(r['tutar']))));
  final det = [...l]..sort((a, b) {
      final c = norm(a['kalem'] ?? '').compareTo(norm(b['kalem'] ?? ''));
      return c != 0 ? c : cmpDate(a, b);
    });
  final ks = <String, double>{}, kc = <String, int>{};
  for (final r in l) {
    final c0 = S.gCat(r['kalem'] ?? '');
    final c = c0.isEmpty ? 'Kategorisiz' : c0;
    ks[c] = (ks[c] ?? 0) + toD(r['tutar']);
    kc[c] = (kc[c] ?? 0) + 1;
  }
  final kl = ks.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  String turOf(List<R> xs) {
    final h = xs.where(S.isHarici).length;
    return h == 0 ? 'İş gideri' : (h == xs.length ? 'İş harici' : 'Karışık');
  }
  final hTot = sum(l.where(S.isHarici), (r) => toD(r['tutar'])), hCnt = l.where(S.isHarici).length;
  return Rep(
    cat != null ? 'Gider - Kategori $cat' : 'Gider Raporu',
    ['Gider kalemi / kişi', 'Kategori', 'Tür', 'Kayıt', 'Toplam'],
    [for (final x in g) [x.key, S.gCat(x.key), turOf(x.l), x.l.length, sum(x.l, (r) => toD(r['tutar']))]],
    sub: 'Dönem: ${donemAdi(m)} · ${l.length} kayıt · İş gideri: ${tl(tot - hTot, 'TL')} · İş harici: ${tl(hTot, 'TL')}',
    foot: ['TOPLAM', '', '', l.length, tot],
    money: {4},
    extra: [
      Rep('Tür ozeti', ['Tür', 'Kayıt', 'Toplam'], [['İş giderleri (net kâra dahil)', l.length - hCnt, tot - hTot], ['İş harici giderler (net kâra dahil değil)', hCnt, hTot]], sub: 'Giderlerin iş / iş harici ayrımı', foot: ['TOPLAM', l.length, tot], money: {2}),
      if (cat == null && S.gKatList.isNotEmpty) Rep('Kategori ozeti', ['Kategori', 'Kayıt', 'Toplam'], [for (final e in kl) [e.key, kc[e.key]!, e.value]], sub: 'Giderlerin kategorilere göre dağılımı', money: {2}),
      Rep('Gider detayi', ['Tarih', 'Kalem', 'Tür', 'Tutar', 'Açıklama'], [for (final r in det) [dshow(r['tarih']), r['kalem'] ?? '', S.isHarici(r) ? 'İş harici' : 'İş gideri', toD(r['tutar']), r['aciklama'] ?? '']], sub: 'Tüm gider kayıtları', money: {3}),
    ],
  );
}

Rep repMakina(int m, [String? name]) {
  if (name != null && name.contains('\n')) {
    // birden fazla makina: her makina ayrı sayfada
    final reps = [for (final n in name.split('\n')) repMakina(m, n)];
    final f = reps.first;
    return Rep(f.title, f.head, f.rows, sub: f.sub, foot: f.foot, money: f.money, photo: f.photo, extra: [
      ...f.extra,
      for (final r in reps.skip(1)) ...[r, ...r.extra],
    ]);
  }
  if (name != null) {
    final k = norm(name);
    final st = S.makinaStat(m).firstWhere((s) => norm(s.name) == k, orElse: () => MStat(name));
    final jobs = S.byMonth(S.isler, m).where((r) => norm(r['makina'] ?? '') == k).toList()..sort(cmpDate);
    final fuel = S.byMonth(S.mazot, m).where((r) => r['tur'] != 'giren' && norm(r['makina'] ?? '') == k).toList()..sort(cmpDate);
    return Rep(
      'Makina - $name',
      ['Tarih', 'Müşteri', 'Miktar', 'Birim ücret', 'Gelir'],
      [for (final r in jobs) [dshow(r['tarih']), r['musteri'] ?? '', r['miktar'] ?? '', toD(r['ucret']), S.makinaGelir(r)]],
      sub: 'Dönem: ${aylar[m]} · Çalışma: ${st.active ? st.calisma : '-'} · Yakıt: ${f2(st.litre)} L · Gelir: ${tl(st.gelir, 'TL')} · Kâr: ${tl(st.kar, 'TL')}',
      foot: ['TOPLAM', '', '', '', st.gelir],
      money: {3, 4},
      photo: S.foto[k],
      extra: [
        Rep('Yakit', ['Tarih', 'Litre'], [for (final r in fuel) [dshow(r['tarih']), toD(r['litre'])]], sub: 'Yakıt çıkışları', foot: ['TOPLAM', sum(fuel, (r) => toD(r['litre']))])
      ],
    );
  }
  final l = S.makinaStat(m).where((s) => s.active).toList();
  return Rep(
    'Makina Raporu',
    ['Makina', 'Çalışma', 'Mazot L', 'L/birim', 'Gelir', 'Mazot ₺', 'Kâr'],
    [for (final s in l) [s.name, s.calisma, s.litre, s.lPerUnit, s.gelir, s.mazotTl, s.kar]],
    sub: 'Dönem: ${aylar[m]}',
    foot: ['TOPLAM', '', l.fold<double>(0.0, (a, s) => a + s.litre), '', l.fold<double>(0.0, (a, s) => a + s.gelir), l.fold<double>(0.0, (a, s) => a + s.mazotTl), l.fold<double>(0.0, (a, s) => a + s.kar)],
    money: {4, 5, 6},
  );
}

Rep repEkstre(String name, [int y = 0, int mo = 0]) {
  final l = donemListe(S.isler, y, mo).where((r) => norm(r['musteri'] ?? '') == norm(name)).toList()..sort(cmpDate);
  var bak = 0.0;
  final rows = <List<Object>>[];
  for (final r in l) {
    bak += borc(r) - toD(r['alinan']);
    rows.add([dshow(r['tarih']), r['makina'] ?? '', r['miktar'] ?? '', toD(r['ucret']), borcNet(r), kdvTutar(r), borc(r), toD(r['alinan']), bak]);
  }
  final s = S.custOfP(y, mo)[norm(name)];
  return Rep('Ekstre - $name', ['Tarih', 'Makina', 'Miktar', 'Birim ücret', 'Toplam ücret', 'KDV', 'Borç', 'Alınan', 'Bakiye'], rows,
      sub: '${(y == 0 && mo == 0) ? '' : 'Dönem: ${y == 0 ? 'Tüm yıllar' : y}${mo == 0 ? '' : ' · ${aylar[mo]}'} · '}Durum: ${durumAd[s?.durum ?? 'yok']} · Kalan: ${tl(s?.kalan ?? 0, 'TL')} · ${dshow(todayIso())}',
      foot: ['TOPLAM', '', '', '', l.fold<double>(0.0, (a, r) => a + borcNet(r)), l.fold<double>(0.0, (a, r) => a + kdvTutar(r)), s?.borc ?? 0, s?.alinan ?? 0, s?.kalan ?? 0],
      money: {3, 4, 5, 6, 7, 8});
}

// ============================ GRUPLAMA ALTYAPISI ============================
class Grp {
  final String key;
  final List<R> l;
  Grp(this.key, this.l);
  String get last => l.fold('', (a, r) => (r['tarih'] ?? '').compareTo(a) > 0 ? (r['tarih'] ?? '') : a);
}

List<Grp> groupBy(List<R> l, String Function(R) kf) {
  final m = <String, List<R>>{}, names = <String, String>{};
  for (final r in l) {
    final k = kf(r).trim().isEmpty ? 'Belirtilmemiş' : kf(r).trim();
    final n = norm(k);
    names.putIfAbsent(n, () => k);
    (m[n] ??= []).add(r);
  }
  return [for (final e in m.entries) Grp(names[e.key]!, e.value)];
}

class SortOpt {
  final String label;
  final int Function(Grp, Grp) cmp;
  SortOpt(this.label, this.cmp);
}

class GCfg {
  final String title, selLabel;
  final List<R> Function() items;
  final String Function(R) keyOf;
  final List<String> Function() allKeys;
  final List<SortOpt> sorts;
  final Widget Function(BuildContext, Grp) card;
  final Widget Function(BuildContext, R) rec;
  final Widget Function(List<R>) summary;
  final String Function(List<R>) monthSum;
  final void Function(BuildContext, String?) onAdd;
  final bool month;
  final List<String> Function(R)? keysOf;
  final List<String> Function()? cats;
  final String Function(String)? catOf;
  final List<Widget> Function(BuildContext)? actions;
  final List<Widget> Function(BuildContext, String)? detailActions;
  List<String> ks(R r) => keysOf?.call(r) ?? [keyOf(r)];
  GCfg({this.month = true, this.keysOf, this.cats, this.catOf, this.actions, this.detailActions, required this.title, required this.selLabel, required this.items, required this.keyOf, required this.allKeys, required this.sorts, required this.card, required this.rec, required this.summary, required this.monthSum, required this.onAdd});
}

List<Widget> detailRows(BuildContext c, GCfg cfg, List<R> l) {
  final s = [...l]..sort((a, b) => cmpDate(b, a));
  final out = <Widget>[];
  String? cur;
  for (final r in s) {
    final t = r['tarih'] ?? '';
    final m = t.length >= 7 ? t.substring(0, 7) : '';
    if (m != cur) {
      cur = m;
      final grp = s.where((x) => (x['tarih'] ?? '').startsWith(m)).toList();
      final mi = int.tryParse(m.length >= 7 ? m.substring(5, 7) : '') ?? 0;
      out.add(Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Row(children: [
          Text('${aylar[mi]} ${m.length >= 4 ? m.substring(0, 4) : ''}'.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: grey, letterSpacing: .5)),
          const Spacer(),
          Text('${grp.length} kayıt · ${cfg.monthSum(grp)}', style: const TextStyle(fontSize: 12, color: grey)),
        ]),
      ));
    }
    out.add(cfg.rec(c, r));
  }
  return out;
}

List<Grp> groupByCfg(List<R> l, GCfg cfg) {
  final m = <String, List<R>>{}, names = <String, String>{};
  for (final r in l) {
    for (final kk in cfg.ks(r)) {
      final k = kk.trim().isEmpty ? 'Belirtilmemiş' : kk.trim();
      final n = norm(k);
      names.putIfAbsent(n, () => k);
      (m[n] ??= []).add(r);
    }
  }
  return [for (final e in m.entries) Grp(names[e.key]!, e.value)];
}

class GroupView extends StatefulWidget {
  final GCfg cfg;
  const GroupView(this.cfg, {super.key});
  @override
  State<GroupView> createState() => _GVState();
}

class _GVState extends State<GroupView> {
  String q = '';
  int sort = 0;
  String? sel, cat;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final cfg = widget.cfg;
        final all = cfg.items();
        var groups = groupByCfg(all, cfg);
        final k = norm(q);
        if (k.isNotEmpty) {
          groups = groups.where((g) => norm(g.key).contains(k) || g.l.any((r) => r.values.any((v) => norm(v).contains(k)) || norm(dshow(r['tarih'])).contains(k))).toList();
        }
        if (cfg.cats != null && cat != null) {
          groups = groups.where((g) => (cfg.catOf!(g.key).isEmpty ? '__none' : cfg.catOf!(g.key)) == cat).toList();
        }
        groups.sort(cfg.sorts[sort].cmp);
        Grp? sg;
        if (sel != null) {
          for (final g in groupByCfg(all, cfg)) {
            if (norm(g.key) == norm(sel!)) sg = g;
          }
        }
        return Scaffold(
          appBar: AppBar(title: Text(cfg.title), actions: [...?cfg.actions?.call(c), if (cfg.month) const AyDrop()]),
          body: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6), child: searchBox((v) => setState(() => q = v), 'Ara…')),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: Material(
                color: sel == null ? cardC(context) : amber.withAlpha(40),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: lineC(context))),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () async {
                    final v = await pickKey(c, cfg.selLabel, cfg.allKeys(), sel);
                    if (v != null) setState(() => sel = v.isEmpty ? null : v);
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(children: [
                      Icon(Icons.filter_alt_outlined, color: sel == null ? grey : inkNavy),
                      const SizedBox(width: 8),
                      Expanded(child: Text(sel ?? '${cfg.selLabel}: Tümü', style: TextStyle(fontWeight: FontWeight.w600, color: sel == null ? grey : inkNavy), overflow: TextOverflow.ellipsis)),
                      if (sel != null) InkWell(onTap: () => setState(() => sel = null), child: const Padding(padding: EdgeInsets.all(2), child: Icon(Icons.close, size: 20)))
                      else const Icon(Icons.arrow_drop_down, color: grey),
                    ]),
                  ),
                ),
              ),
            ),
            if (sel == null && cfg.sorts.length > 1)
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (var i = 0; i < cfg.sorts.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(label: Text(cfg.sorts[i].label), selected: sort == i, onSelected: (_) => setState(() => sort = i)),
                    ),
                ]),
              ),
            if (sel == null && cfg.cats != null && cfg.cats!().isNotEmpty)
              SizedBox(
                height: 40,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('Tüm kategoriler'), selected: cat == null, onSelected: (_) => setState(() => cat = null))),
                  for (final kt in cfg.cats!())
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(avatar: CircleAvatar(radius: 5, backgroundColor: katColor(kt)), label: Text(kt), selected: cat == kt, onSelected: (_) => setState(() => cat = kt)),
                    ),
                  Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('Kategorisiz'), selected: cat == '__none', onSelected: (_) => setState(() => cat = '__none'))),
                ]),
              ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 6, 12, 90), children: [
                if (sel == null) ...[
                  cfg.summary(all),
                  const SizedBox(height: 10),
                  if (groups.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('Kayıt bulunamadı'))),
                  for (final g in groups) cfg.card(c, g),
                ] else ...[
                  if (sg == null) const EmptyState('Bu dönemde kayıt yok'),
                  if (sg != null) ...[cfg.summary(sg.l), ...detailRows(c, cfg, sg.l)],
                ],
              ]),
            ),
          ]),
          floatingActionButton: FloatingActionButton(onPressed: () => cfg.onAdd(c, sel), child: const Icon(Icons.add)),
        );
      });
}

class GroupDetailPage extends StatelessWidget {
  final GCfg cfg;
  final String keyName;
  const GroupDetailPage(this.cfg, this.keyName, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final l = cfg.items().where((r) => cfg.ks(r).any((x) => norm(x) == norm(keyName))).toList();
        return Scaffold(
          appBar: AppBar(title: Text(keyName, overflow: TextOverflow.ellipsis), actions: [...?cfg.detailActions?.call(c, keyName), if (cfg.month) const AyDrop()]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 90), children: [
            cfg.summary(l),
            const SizedBox(height: 4),
            if (l.isEmpty) const EmptyState('Bu dönemde kayıt yok'),
            ...detailRows(c, cfg, l),
          ]),
          floatingActionButton: FloatingActionButton(onPressed: () => cfg.onAdd(c, keyName), child: const Icon(Icons.add)),
        );
      });
}

// ============================ İŞLER ============================
Widget jobRec(BuildContext c, R r) {
  final b = borc(r), a = toD(r['alinan']), k = b - a;
  final tah = b == 0 && a > 0;
  final pc = S.isFoto.where((f) => f['is'] == r['id']).length;
  if (indirimTutar(r) > 0) {
    return Box(
      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      bottom: 6,
      onTap: () => editRec(c, S.isler, 'indirim', indirimFl, rec: r),
      onLongPress: () => isMenusu(c, r),
      child: Row(children: [
        const Icon(Icons.percent, color: orange, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('İndirim', style: TextStyle(fontWeight: FontWeight.w600)),
            Text('${dshow(r['tarih'])} · ${r['musteri'] ?? ''}', style: const TextStyle(fontSize: 12, color: grey)),
          ]),
        ),
        Text('-${tl(indirimTutar(r))}', style: const TextStyle(fontWeight: FontWeight.w700, color: orange)),
      ]),
    );
  }
  return Box(
    pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    bottom: 6,
    onTap: () => tah ? tahsilatMenu(c, r) : push(c, IsDetayPage(r['id'] ?? '')),
    onLongPress: () => isMenusu(c, r),
    child: Row(children: [
      Icon(tah ? Icons.south_west : Icons.construction, color: tah ? green : inkNavy, size: 20),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(tah ? 'Tahsilat' : '${r['makina'] ?? ''} · ${r['miktar'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600))),
            if (faturaKesilen(r) > 0) ...[const SizedBox(width: 8), Pill(faturaKesilen(r) >= b - 0.5 ? 'Faturalı' : 'Kısmi fatura', blue)],
            if (pc > 0) ...[const SizedBox(width: 8), const Icon(Icons.photo_camera, size: 13, color: grey), Text(' $pc', style: const TextStyle(fontSize: 12, color: grey))],
          ]),
          Text('${dshow(r['tarih'])}${(r['musteri'] ?? '').isEmpty ? '' : ' · ${r['musteri']}'}${(r['operator'] ?? '').isEmpty ? '' : ' · 👷 ${r['operator']}'}${(r['santiye'] ?? '').isEmpty ? '' : ' · 📍 ${r['santiye']}'}${(r['aciklama'] ?? '').isEmpty || tah ? '' : '\n${r['aciklama']}'}', style: const TextStyle(fontSize: 12, color: grey)),
        ]),
      ),
      if (tah) Text('+${tl(a)}', style: const TextStyle(fontWeight: FontWeight.w700, color: green)) else two(tl(b), k.abs() < 0.5 ? 'ödendi' : 'kalan ${tl(k)}', bc: k > 0.5 ? red : green),
    ]),
  );
}

Widget _sumRow(List<Widget> w) => Box(child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: w));

class IslerTab extends StatelessWidget {
  IslerTab({super.key});
  final cfg = GCfg(
    title: 'İşler',
    selLabel: 'Müşteri seç',
    items: () => S.byMonth(S.isler, ayF.value).toList(),
    keyOf: (r) => r['musteri'] ?? '',
    allKeys: () => [...S.musteriler]..sort((a, b) => norm(a).compareTo(norm(b))),
    sorts: [
      SortOpt('En çok borç', (a, b) => (S.cust[norm(b.key)]?.kalan ?? 0).compareTo(S.cust[norm(a.key)]?.kalan ?? 0)),
      SortOpt('En eski ödenmemiş', (a, b) {
        final x = (S.cust[norm(a.key)]?.kalan ?? 0) > 0.5 ? S.cust[norm(a.key)]?.oldest : null;
        final y = (S.cust[norm(b.key)]?.kalan ?? 0) > 0.5 ? S.cust[norm(b.key)]?.oldest : null;
        if (x == null && y == null) return 0;
        if (x == null) return 1;
        if (y == null) return -1;
        return x.compareTo(y);
      }),
      SortOpt('Son işlem', (a, b) => b.last.compareTo(a.last)),
      SortOpt('A–Z', (a, b) => norm(a.key).compareTo(norm(b.key))),
    ],
    card: (c, g) => musteriCard(c, g.key, sub: '${g.l.length} kayıt · dönem borcu ${tl(sum(g.l, borc))}'),
    rec: jobRec,
    summary: (l) => _sumRow([
      two(tl(sum(l, borc)), 'Borç'),
      two(tl(sum(l, (r) => toD(r['alinan']))), 'Alınan'),
      two(tl(sum(l, borc) - sum(l, (r) => toD(r['alinan']))), 'Kalan', ac: red),
    ]),
    monthSum: (l) => 'borç ${tl(sum(l, borc))}',
    onAdd: (c, k) => editRec(c, S.isler, 'iş', isFl(), defaults: k == null ? null : {'musteri': k}),
  );
  @override
  Widget build(BuildContext context) => GroupView(cfg);
}

Widget musteriCard(BuildContext c, String name, {String? sub, CStat? stat}) {
  final s = stat ?? S.cust[norm(name)] ?? CStat(name);
  final rk = S.rank(name);
  final d = s.durum;
  return Box(
    onTap: () => push(c, MusteriDetay(name)),
    color: rk >= 0 ? goldBg : null,
    border: rk >= 0 ? gold : null,
    child: Row(children: [
      Avatar(name),
      const SizedBox(width: 12),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
            if (rk >= 0) const SizedBox(width: 6),
            if (rk >= 0) Pill('★ ${rk + 1}', gold),
            if (S.mCat(name).isNotEmpty) ...[const SizedBox(width: 6), Pill(S.mCat(name), katColor(S.mCat(name)))],
          ]),
          const SizedBox(height: 2),
          Text(sub ?? 'Borç ${tl(s.borc)} · Alınan ${tl(s.alinan)}', style: const TextStyle(fontSize: 12, color: grey)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 4, children: [Pill(durumAd[d]!, durumRenk[d]!), agePill(s)]),
          if (s.borc > 0) ...[
            const SizedBox(height: 7),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: (s.alinan / s.borc).clamp(0.0, 1.0).toDouble()),
                duration: const Duration(milliseconds: 700),
                curve: Curves.easeOutCubic,
                builder: (ctx, v, _) => LinearProgressIndicator(value: v, minHeight: 4, color: durumRenk[d], backgroundColor: lineC(c)),
              ),
            ),
          ],
        ]),
      ),
      const SizedBox(width: 8),
      two(tl(s.kalan), 'kalan', ac: s.kalan > 0.5 ? red : green),
    ]),
  );
}

// ============================ GİDER ============================
class GiderTab extends StatelessWidget {
  GiderTab({super.key});
  late final GCfg cfg = GCfg(
    title: 'Gider',
    selLabel: 'Kalem / kişi seç',
    items: () => S.byMonth(S.giderler, ayF.value).toList(),
    keyOf: (r) => r['kalem'] ?? '',
    allKeys: () => ({...S.giderler.map((e) => (e['kalem'] ?? '').trim())}.where((e) => e.isNotEmpty).toList())..sort((a, b) => norm(a).compareTo(norm(b))),
    cats: () => S.gKatList,
    catOf: (k) => S.gCat(k),
    actions: (c) => [
      IconButton(icon: const Icon(Icons.business_center_outlined), tooltip: 'İş harici giderleri seç', onPressed: () => hariciKalemSec(c)),
      IconButton(icon: const Icon(Icons.category_outlined), tooltip: 'Kategorileri yönet', onPressed: () => push(c, const KatPage(true))),
    ],
    detailActions: (c, k) => [
      IconButton(
          icon: Icon(S.kalemHarici(k) ? Icons.work_off_outlined : Icons.work_outline),
          tooltip: S.kalemHarici(k) ? 'İş harici: iş gideri yap' : 'İş harici gider yap',
          onPressed: () => S.setKalemlerHarici({k: !S.kalemHarici(k)})),
      IconButton(
          icon: const Icon(Icons.label_outline),
          tooltip: 'Kategori ata',
          onPressed: () async {
            final v = await pickCat(c, true, S.gCat(k));
            if (v == null) return;
            if (v.isEmpty) {
              S.gKat.remove(norm(k));
            } else {
              S.gKat[norm(k)] = v;
            }
            S.commit();
          })
    ],
    sorts: [
      SortOpt('En yüksek tutar', (a, b) => sum(b.l, (r) => toD(r['tutar'])).compareTo(sum(a.l, (r) => toD(r['tutar'])))),
      SortOpt('En çok kayıt', (a, b) => b.l.length.compareTo(a.l.length)),
      SortOpt('Son kayıt', (a, b) => b.last.compareTo(a.last)),
      SortOpt('A–Z', (a, b) => norm(a.key).compareTo(norm(b.key))),
    ],
    card: (c, g) {
      final ct = S.gCat(g.key);
      return Box(
        onTap: () => push(c, GroupDetailPage(cfg, g.key)),
        child: Row(children: [
          Avatar(g.key),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Flexible(child: Text(g.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                if (ct.isNotEmpty) ...[const SizedBox(width: 6), Pill(ct, katColor(ct))],
                if (S.kalemHarici(g.key)) ...[const SizedBox(width: 6), const Pill('İş harici', grey)],
              ]),
              Text('${g.l.length} kayıt · son: ${dshow(g.last)}', style: const TextStyle(fontSize: 12, color: grey)),
            ]),
          ),
          Text(tl(sum(g.l, (r) => toD(r['tutar']))), style: const TextStyle(fontWeight: FontWeight.w700, color: red)),
          const Icon(Icons.chevron_right, color: grey),
        ]),
      );
    },
    rec: (c, r) => Box(
      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      bottom: 6,
      onTap: () => editRec(c, S.giderler, 'gider', giderFl(), rec: r),
      child: Row(children: [
        const Icon(Icons.receipt_long, color: red, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Text(dshow(r['tarih']), style: const TextStyle(fontWeight: FontWeight.w600)), if (mzOde(r)) ...[const SizedBox(width: 8), const Pill('Mazot ödemesi', orange)], if (S.isHarici(r)) ...[const SizedBox(width: 8), const Pill('İş harici', grey)]]),
            if ((r['aciklama'] ?? '').isNotEmpty) Text(r['aciklama']!, style: const TextStyle(fontSize: 12, color: grey)),
          ]),
        ),
        Text(tl(toD(r['tutar'])), style: const TextStyle(fontWeight: FontWeight.w700, color: red)),
      ]),
    ),
    summary: (l) => _sumRow([two(tl(sum(l, (r) => toD(r['tutar']))), 'Toplam gider', ac: red), two(tl(sum(l.where(S.isHarici), (r) => toD(r['tutar']))), 'iş harici', ac: grey), two('${l.length}', 'kayıt'), two('${groupBy(l, (r) => r['kalem'] ?? '').length}', 'kalem')]),
    monthSum: (l) => tl(sum(l, (r) => toD(r['tutar']))),
    onAdd: (c, k) => editRec(c, S.giderler, 'gider', giderFl(), defaults: k == null ? null : {'kalem': k}),
  );
  @override
  Widget build(BuildContext context) => GroupView(cfg);
}

// ============================ MAZOT ============================
String _mn(R r) => (r['makina'] ?? '').trim().isEmpty ? 'Makina belirtilmemiş' : r['makina']!.trim();
String mKey(R r) => r['tur'] == 'giren' ? 'Depo girişleri' : (r['tur'] == 'alim' ? 'Dışarıdan alımlar' : _mn(r));
// Dışarıdan alım hem "Dışarıdan alımlar" grubunda hem (makina yazıldıysa) o makinanın grubunda görünür
List<String> mKeys(R r) => r['tur'] == 'giren'
    ? ['Depo girişleri']
    : (r['tur'] == 'alim' ? ['Dışarıdan alımlar', if ((r['makina'] ?? '').trim().isNotEmpty) r['makina']!.trim()] : [_mn(r)]);

class MazotTab extends StatelessWidget {
  MazotTab({super.key});
  late final GCfg cfg = GCfg(
    title: 'Mazot',
    selLabel: 'Makina seç',
    items: () => S.byMonth(S.mazot, ayF.value).toList(),
    keyOf: mKey,
    keysOf: mKeys,
    allKeys: () => ['Depo girişleri', 'Dışarıdan alımlar', ...S.makinalar],
    sorts: [
      SortOpt('En çok litre', (a, b) => sum(b.l, (r) => toD(r['litre'])).compareTo(sum(a.l, (r) => toD(r['litre'])))),
      SortOpt('Son kayıt', (a, b) => b.last.compareTo(a.last)),
      SortOpt('A–Z', (a, b) => norm(a.key).compareTo(norm(b.key))),
    ],
    card: (c, g) {
      final depoG = g.key == 'Depo girişleri', disG = g.key == 'Dışarıdan alımlar';
      final lit = sum(g.l, (r) => toD(r['litre']));
      double tut, fill;
      Color col;
      String sub;
      if (depoG) {
        tut = sum(g.l, (r) => toD(r['tutar']));
        fill = lit == 0 ? 0.0 : (S.depo / lit);
        col = blue;
        sub = '${g.l.length} kayıt · depoda ${f2(S.depo)} L';
      } else if (disG) {
        tut = sum(g.l, (r) => toD(r['tutar']));
        fill = 0.6;
        col = const Color(0xFF00897B);
        sub = '${g.l.length} alım';
      } else {
        final dep = sum(g.l.where((r) => r['tur'] == 'cikan'), (r) => toD(r['litre']));
        final dis = sum(g.l.where((r) => r['tur'] == 'alim'), (r) => toD(r['litre']));
        tut = sum(g.l, S.fuelCost);
        final mx = S.makinaStat(0).fold<double>(0.0, (a, s) => s.litre > a ? s.litre : a);
        fill = mx == 0 ? 0.0 : lit / mx;
        col = mColor(g.key);
        sub = '${g.l.length} kayıt · depodan ${f2(dep)} L · dışarıdan ${f2(dis)} L';
      }
      return Box(
        onTap: () => push(c, GroupDetailPage(cfg, g.key)),
        child: Row(children: [
          TankIcon(col, fill),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(g.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
              Text(sub, style: const TextStyle(fontSize: 12, color: grey)),
            ]),
          ),
          two('${f2(lit)} L', tut > 0 ? ((depoG || disG) ? tl(tut) : '≈ ${tl(tut)}') : ''),
          const Icon(Icons.chevron_right, color: grey),
        ]),
      );
    },
    rec: (c, r) {
      final t = r['tur'], mk = (r['makina'] ?? '').trim();
      final ic = t == 'giren' ? Icons.south_west : (t == 'alim' ? Icons.shopping_cart_outlined : Icons.north_east);
      final cl = t == 'giren' ? green : (t == 'alim' ? const Color(0xFF00897B) : orange);
      final lab = t == 'giren' ? 'Depoya giriş' : (t == 'alim' ? 'Dışarıdan alım${mk.isEmpty ? '' : ' · $mk'}' : 'Depodan${mk.isEmpty ? '' : ' · $mk'}');
      return Box(
        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        bottom: 6,
        onTap: () => editRec(c, S.mazot, 'mazot kaydı', mazotFl(), rec: r),
        child: Row(children: [
          Icon(ic, color: cl, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(dshow(r['tarih']), style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(lab, style: const TextStyle(fontSize: 12, color: grey)),
            ]),
          ),
          two('${r['litre'] ?? '0'} L', toD(r['tutar']) > 0 ? tl(toD(r['tutar'])) : ''),
        ]),
      );
    },
    summary: (l) => Column(children: [
      _sumRow([
        two('${f2(S.depo)} L', 'Depoda (toplam)'),
        two('${f2(sum(l.where((r) => r['tur'] == 'giren'), (r) => toD(r['litre'])))} L', 'Depoya giren'),
        two('${f2(sum(l.where((r) => r['tur'] == 'cikan'), (r) => toD(r['litre'])))} L', 'Depodan çıkan'),
        two('${f2(sum(l.where((r) => r['tur'] == 'alim'), (r) => toD(r['litre'])))} L', 'Dışarıdan'),
      ]),
      _sumRow([
        two(tl(sum(l.where((r) => r['tur'] != 'cikan'), (r) => toD(r['tutar']))), 'Alım tutarı (bilgi)'),
        two(tl(S.mazotOde(ayF.value)), 'Gidere işlenen'),
        two(tl(S.mazotBorcu), 'Kalan mazot borcu', ac: orange),
      ]),
    ]),
    monthSum: (l) => '${f2(sum(l, (r) => toD(r['litre'])))} L',
    onAdd: (c, k) => editRec(c, S.mazot, 'mazot kaydı', mazotFl(),
        defaults: k == 'Depo girişleri' ? {'tur': 'giren'} : (k == 'Dışarıdan alımlar' ? {'tur': 'alim'} : {'tur': 'cikan', if (k != null && k != 'Makina belirtilmemiş') 'makina': k})),
  );
  @override
  Widget build(BuildContext context) => GroupView(cfg);
}

class TankIcon extends StatelessWidget {
  final Color color;
  final double fill;
  const TankIcon(this.color, this.fill, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(width: 36, height: 44, child: CustomPaint(painter: _TankPainter(color, fill)));
}

class _TankPainter extends CustomPainter {
  final Color c;
  final double f;
  _TankPainter(this.c, this.f);
  @override
  void paint(Canvas cv, Size s) {
    final body = RRect.fromRectAndRadius(Rect.fromLTWH(2, 8, s.width - 4, s.height - 10), const Radius.circular(9));
    cv.drawRRect(body, Paint()..color = c.withAlpha(40));
    cv.save();
    cv.clipRRect(body);
    final h = (s.height - 10) * f.clamp(0.1, 1.0);
    cv.drawRect(Rect.fromLTWH(2, 8 + (s.height - 10) - h, s.width - 4, h), Paint()..color = c);
    cv.restore();
    cv.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = c);
    cv.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(s.width / 2 - 6, 0, 12, 7), const Radius.circular(3)), Paint()..color = c);
  }

  @override
  bool shouldRepaint(covariant _TankPainter o) => o.c != c || o.f != f;
}

// ============================ MÜŞTERİ ============================
class MusteriTab extends StatefulWidget {
  const MusteriTab({super.key});
  @override
  State<MusteriTab> createState() => _MusteriState();
}

class _MusteriState extends State<MusteriTab> {
  String q = '', seg = 'hepsi', sirala = 'kalan';
  String? cat;

  Widget _satir(String a, String b, [Color? c]) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1.5),
        child: Row(children: [
          Expanded(child: Text(a, style: const TextStyle(fontSize: 12, color: grey))),
          Text(b, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c)),
        ]),
      );

  Widget _katCard(String? key, String label, Color col, List<CStat> list) {
    final b = list.fold<double>(0.0, (a, s) => a + s.borc), a = list.fold<double>(0.0, (x, s) => x + s.alinan), k = b - a;
    final on = cat == key;
    return GestureDetector(
      onTap: () => setState(() => cat = key),
      child: Container(
        width: 205,
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: on ? col.withAlpha(28) : cardC(context), borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? col : lineC(context), width: on ? 2 : 1)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(radius: 5, backgroundColor: col),
            const SizedBox(width: 6),
            Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800))),
            Text('${list.length} kişi', style: const TextStyle(fontSize: 11, color: grey)),
          ]),
          const SizedBox(height: 6),
          _satir('Toplam iş', tl(b)),
          _satir('Ödenen', tl(a), green),
          _satir('Kalan', tl(k), k > 0.5 ? red : green),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final yilSec = ayF.yil;
        final tum = S.custOf(yilSec).values.toList(); // seçili yılın işleriyle hesaplanmış müşteri durumları
        // Yıl seçiliyken o yıl işi olmayanlar yalnızca "İşi yok" grubunda görünür
        final every = yilSec == 0 ? tum : tum.where((s) => s.durum != 'yok').toList();
        final all = tum.where((s) => cat == null || (S.mCat(s.name).isEmpty ? '__none' : S.mCat(s.name)) == cat).toList();
        final hepsi = yilSec == 0 ? all : all.where((s) => s.durum != 'yok').toList();
        int cnt(String d) => d == 'hepsi' ? hepsi.length : all.where((s) => s.durum == d).length;
        final k = norm(q);
        final l = (k.isNotEmpty ? all.where((s) => norm(s.name).contains(k)) : (seg == 'hepsi' ? hepsi : all.where((s) => s.durum == seg))).toList();
        int Function(CStat, CStat) cmp;
        switch (sirala) {
          case 'borc':
            cmp = (a, b) => b.borc.compareTo(a.borc);
            break;
          case 'ad':
            cmp = (a, b) => norm(a.name).compareTo(norm(b.name));
            break;
          case 'son':
            cmp = (a, b) => (b.last ?? '').compareTo(a.last ?? '');
            break;
          default:
            cmp = (a, b) => seg == 'tam' && k.isEmpty ? b.borc.compareTo(a.borc) : b.kalan.compareTo(a.kalan);
        }
        l.sort(cmp);
        final lBorc = l.fold<double>(0.0, (a, s) => a + s.borc), lAl = l.fold<double>(0.0, (a, s) => a + s.alinan), lKalan = lBorc - lAl;
        final segs = ['hepsi', 'hic', 'kismen', 'tam', if (tum.any((s) => s.durum == 'yok')) 'yok'];
        final y = ayF.yil == 0 ? 'tüm' : '${ayF.yil}';
        final noCat = every.where((s) => S.mCat(s.name).isEmpty).toList();
        final realCat = cat != null && cat != '__none';
        return Scaffold(
          appBar: AppBar(title: const Text('Müşteriler'), actions: [
            const YilDrop(),
            IconButton(icon: const Icon(Icons.ios_share), tooltip: 'Müşteri raporu', onPressed: () => exportSheet(c, 'Müşteri raporu (${donemAdi(0)})', (sc, sel) => repMusteriSel(sc, sel, ayF.yil, 0), scopes: const ['Tüm müşteriler', 'Sadece borçlular'], selLabel: 'Müşteri / kategori seç', selOptions: musteriSelOpts, musteri: true)),
            IconButton(icon: const Icon(Icons.category_outlined), tooltip: 'Kategorileri yönet', onPressed: () => push(c, const KatPage(false))),
            IconButton(icon: const Icon(Icons.campaign_outlined), tooltip: 'Tahsilat listesi (WhatsApp)', onPressed: () => push(c, const TahsilatPage())),
          ]),
          body: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 8), child: searchBox((v) => setState(() => q = v), 'Müşteri ara…')),
            SizedBox(
              height: 128 * yaziK,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                _katCard(null, 'Tüm işler', inkNavy, every),
                for (final kt in S.mKatList) _katCard(kt, kt, katColor(kt), every.where((s) => S.mCat(s.name) == kt).toList()),
                if (S.mKatList.isNotEmpty && noCat.isNotEmpty) _katCard('__none', 'Kategorisiz', grey, noCat),
              ]),
            ),
            if (realCat)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Column(children: [
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.payments),
                      label: Text('"$cat" adına tahsilat al (en eski işten başlayarak dağıt)'),
                      onPressed: () => katTahsilat(c, cat!),
                    ),
                  ),
                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined),
                      label: Text('"$cat" tüm müşteri işlerini tek çıktıda al'),
                      onPressed: () => exportSheet(c, 'Kategori - $cat (${donemAdi(0)})', (a, b) => repKategoriDetay(cat!, 0, ayF.yil, 0)),
                    ),
                  ),
                ]),
              ),
            const SizedBox(height: 6),
            SizedBox(
              height: 42,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                for (final d in segs)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selectedColor: (d == 'hepsi' ? inkNavy : durumRenk[d]!).withAlpha(45),
                      avatar: CircleAvatar(radius: 5, backgroundColor: d == 'hepsi' ? inkNavy : durumRenk[d]),
                      label: Text('${d == 'hepsi' ? 'Hepsi' : durumAd[d]} (${cnt(d)})', style: const TextStyle(fontWeight: FontWeight.w600)),
                      selected: seg == d && k.isEmpty,
                      onSelected: (_) => setState(() {
                        seg = d;
                        q = '';
                      }),
                    ),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 2, 12, 0),
              child: Box(
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                bottom: 0,
                child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                  two('${l.length}', y == 'tüm' ? 'müşteri' : '$y · müşteri'),
                  two(tl(lBorc), 'toplam iş'),
                  two(tl(lAl), 'alınan', ac: green),
                  two(tl(lKalan), 'kalan', ac: lKalan > 0.5 ? red : green),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 0),
              child: Row(children: [
                const Icon(Icons.star, size: 14, color: gold),
                const SizedBox(width: 4),
                Expanded(child: Text(y == 'tüm' ? 'Altın çerçeve: tüm yıllarda en çok iş yapılan 5 müşteri' : 'Altın çerçeve: $y yılında en çok iş yapılan 5 müşteri', style: const TextStyle(fontSize: 12, color: grey))),
                PopupMenuButton<String>(
                  tooltip: 'Sırala',
                  icon: const Icon(Icons.sort, size: 20),
                  initialValue: sirala,
                  onSelected: (v) => setState(() => sirala = v),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'kalan', child: Text('Kalan borca göre')),
                    PopupMenuItem(value: 'borc', child: Text('İş tutarına göre')),
                    PopupMenuItem(value: 'son', child: Text('Son işe göre')),
                    PopupMenuItem(value: 'ad', child: Text('A–Z')),
                  ],
                ),
              ]),
            ),
            Expanded(
              child: l.isEmpty
                  ? Center(child: Text(S.musteriler.isEmpty ? 'Henüz müşteri yok. Sağ alttaki düğmeyle ekleyin.' : (yilSec == 0 ? 'Bu grupta müşteri yok' : 'Seçili yılda bu grupta kayıt yok')))
                  : ListView.builder(padding: const EdgeInsets.fromLTRB(12, 4, 12, 90), itemCount: l.length, itemBuilder: (c, i) => musteriCard(c, l[i].name, stat: l[i])),
            ),
          ]),
          floatingActionButton: FloatingActionButton(
            onPressed: () async {
              final n0 = await askName(c, 'Yeni müşteri');
              if (n0 == null || n0.isEmpty || !c.mounted) return;
              final n = await confirmSimilar(c, n0, S.musteriler, 'Müşteri');
              if (n == null || n.isEmpty) return;
              if (S.musteriler.any((x) => norm(x) == norm(n))) {
                if (c.mounted) msg(c, '"$n" zaten kayıtlı.');
                return;
              }
              S.musteriler.add(n);
              S.commit();
            },
            child: const Icon(Icons.person_add),
          ),
        );
      });
}

class MusteriDetay extends StatelessWidget {
  final String name;
  const MusteriDetay(this.name, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = S.isler.where((r) => norm(r['musteri'] ?? '') == norm(name)).toList();
        final s = S.cust[norm(name)] ?? CStat(name);
        final rk = S.rank(name);
        final cfg = GCfg(
            title: name, selLabel: '', items: () => l, keyOf: (r) => name, allKeys: () => [], sorts: [], card: (c, g) => const SizedBox(), rec: jobRec, summary: (x) => const SizedBox(),
            monthSum: (x) => 'borç ${tl(sum(x, borc))} · alınan ${tl(sum(x, (r) => toD(r['alinan'])))}', onAdd: (c, k) {});
        return Scaffold(
          appBar: AppBar(title: Text(name, overflow: TextOverflow.ellipsis), actions: [
            IconButton(icon: const Icon(Icons.ios_share), tooltip: 'Ekstre', onPressed: () => exportSheet(c, 'Ekstre - $name', (a, b) => repEkstre(name))),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'r') {
                  final n = await askName(c, 'Müşteri adı', name);
                  if (n == null || n.isEmpty) return;
                  for (final r in l) {
                    r['musteri'] = n;
                  }
                  final i = S.musteriler.indexWhere((x) => norm(x) == norm(name));
                  if (i >= 0) S.musteriler[i] = n;
                  if (S.telefon.containsKey(norm(name))) S.telefon[norm(n)] = S.telefon.remove(norm(name))!;
                  if (S.mKat.containsKey(norm(name))) S.mKat[norm(n)] = S.mKat.remove(norm(name))!;
                  S.commit();
                  if (c.mounted) Navigator.pop(c);
                } else if (l.isNotEmpty) {
                  msg(c, 'Bu müşterinin ${l.length} kaydı var. Önce kayıtları silin veya başka müşteriye taşıyın.');
                } else {
                  S.musteriler.removeWhere((x) => norm(x) == norm(name));
                  S.commit();
                  Navigator.pop(c);
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'r', child: Text('Adını değiştir')), PopupMenuItem(value: 'd', child: Text('Müşteriyi sil'))],
            ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
            Box(
              color: rk >= 0 ? goldBg : null,
              border: rk >= 0 ? gold : null,
              child: Row(children: [
                Avatar(name),
                const SizedBox(width: 12),
                Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
                Wrap(spacing: 6, children: [if (rk >= 0) Pill('★ ${rk + 1}. büyük müşteri', gold), Pill(durumAd[s.durum]!, durumRenk[s.durum]!)]),
              ]),
            ),
            Row(children: [
              Expanded(child: StatCard('Borç', tl(s.borc), icon: Icons.work_outline)),
              const SizedBox(width: 8),
              Expanded(child: StatCard('Alınan', tl(s.alinan), color: green, icon: Icons.south_west)),
              const SizedBox(width: 8),
              Expanded(child: StatCard('Kalan', tl(s.kalan), color: s.kalan > 0.5 ? red : green, icon: Icons.hourglass_bottom)),
            ]),
            const SizedBox(height: 10),
            if (s.kalan > 0.5 && s.oldest != null) Align(alignment: Alignment.centerLeft, child: agePill(s)),
            const SizedBox(height: 4),
            Box(
              pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              bottom: 6,
              onTap: () async {
                final t = await askName(c, 'Telefon (WhatsApp için)', S.telefon[norm(name)] ?? '');
                if (t == null) return;
                if (t.isEmpty) {
                  S.telefon.remove(norm(name));
                } else {
                  S.telefon[norm(name)] = t;
                }
                S.commit();
              },
              child: Row(children: [
                const Icon(Icons.phone, size: 18, color: grey),
                const SizedBox(width: 8),
                Expanded(child: Text((S.telefon[norm(name)] ?? '').isEmpty ? 'Telefon ekle (WhatsApp için)' : S.telefon[norm(name)]!, style: TextStyle(color: (S.telefon[norm(name)] ?? '').isEmpty ? grey : null))),
                const Icon(Icons.edit, size: 16, color: grey),
              ]),
            ),
            Box(
              pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              bottom: 6,
              onTap: () async {
                final v = await pickCat(c, false, S.mCat(name));
                if (v == null) return;
                if (v.isEmpty) {
                  S.mKat.remove(norm(name));
                } else {
                  S.mKat[norm(name)] = v;
                }
                S.commit();
              },
              child: Row(children: [
                const Icon(Icons.label_outline, size: 18, color: grey),
                const SizedBox(width: 8),
                Expanded(child: Text(S.mCat(name).isEmpty ? 'Kategori ata (örn. Belediye, Şahıs, Firma)' : S.mCat(name), style: TextStyle(color: S.mCat(name).isEmpty ? grey : null))),
                const Icon(Icons.edit, size: 16, color: grey),
              ]),
            ),
            Box(
              pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              bottom: 6,
              onTap: () => sozDuzenle(c, name),
              child: Row(children: [
                const Icon(Icons.event_note, size: 18, color: grey),
                const SizedBox(width: 8),
                Expanded(
                    child: Text(
                        (S.soz[norm(name)] ?? '').length >= 10 ? 'Ödeme sözü: ${dshow(S.soz[norm(name)]!.substring(0, 10))}${S.soz[norm(name)]!.length > 11 ? ' · ${S.soz[norm(name)]!.substring(11)}' : ''}' : 'Ödeme sözü / tarih ekle',
                        style: TextStyle(color: (S.soz[norm(name)] ?? '').length >= 10 ? null : grey))),
                const Icon(Icons.edit, size: 16, color: grey),
              ]),
            ),
            Row(children: [
              Expanded(child: FilledButton.icon(onPressed: () => editRec(c, S.isler, 'tahsilat', tahsilatFl(), defaults: {'musteri': name, 'aciklama': 'Tahsilat'}), icon: const Icon(Icons.payments), label: const Text('Tahsilat'))),
              const SizedBox(width: 8),
              Expanded(child: OutlinedButton.icon(onPressed: () => editRec(c, S.isler, 'iş', isFl(), defaults: {'musteri': name}), icon: const Icon(Icons.add), label: const Text('İş ekle'))),
              const SizedBox(width: 8),
              IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                tooltip: 'WhatsApp ile hatırlat',
                onPressed: () => showModalBottomSheet(
                    context: c,
                    builder: (x) => SafeArea(
                          child: Column(mainAxisSize: MainAxisSize.min, children: [
                            ListTile(
                                leading: const Icon(Icons.receipt_long, color: green),
                                title: const Text('Detaylı hesap özeti gönder'),
                                subtitle: const Text('Çalışma saati, toplam, ödenen, kalan, iş listesi'),
                                onTap: () {
                                  Navigator.pop(x);
                                  whatsapp(c, S.telefon[norm(name)], waEkstre(name));
                                }),
                            ListTile(
                                leading: const Icon(Icons.notifications_active_outlined, color: orange),
                                title: const Text('Kısa ödeme hatırlatması'),
                                onTap: () {
                                  Navigator.pop(x);
                                  whatsapp(c, S.telefon[norm(name)], hatirlat(s));
                                }),
                          ]),
                        )),
                icon: const Icon(Icons.chat),
              ),
            ]),
            if (s.kalan > 0.5)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SizedBox(width: double.infinity, child: OutlinedButton.icon(onPressed: () => hesapKapat(c, name, s.kalan), icon: const Icon(Icons.percent), label: const Text('Küsuratı sil / hesabı kapat'))),
              ),
            ...detailRows(c, cfg, l),
          ]),
        );
      });
}

// ============================ MAKİNA ============================
class MakinaTab extends StatefulWidget {
  const MakinaTab({super.key});
  @override
  State<MakinaTab> createState() => _MakinaTabState();
}

class _MakinaTabState extends State<MakinaTab> {
  final secili = <String>{}; // boş = tüm makinalar

  // Özet tablo; makina seçildiyse her birinin ayrıntısı da eklenir
  Rep _rapor() {
    final m = ayF.value;
    final l = S.makinaStat(m).where((s) => secili.isEmpty ? s.active : secili.contains(s.name)).toList();
    double top(double Function(MStat) f) => l.fold<double>(0.0, (a, s) => a + f(s));
    final ayrinti = [
      for (final s in l)
        if (secili.isNotEmpty) repMakina(m, s.name)
    ];
    return Rep('Makina Raporu', ['Makina', 'Çalışma', 'Mazot L', 'L/birim', 'Gelir', 'Mazot ₺', 'Kâr'],
        [for (final s in l) [s.name, s.calisma, s.litre, s.lPerUnit, s.gelir, s.mazotTl, s.kar]],
        sub: 'Dönem: ${donemAdi(m)}',
        foot: ['TOPLAM', '', top((s) => s.litre), '', top((s) => s.gelir), top((s) => s.mazotTl), top((s) => s.kar)],
        money: {4, 5, 6},
        extra: [
          for (final d in ayrinti) ...[d, ...d.extra]
        ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final l = S.makinaStat(ayF.value)..sort((a, b) => b.gelir.compareTo(a.gelir));
        final genelL = {for (final x in S.makinaStat(0)) norm(x.name): x.lPerUnit};
        return Scaffold(
          appBar: AppBar(title: const Text('Makinalar'), actions: [
            IconButton(
                icon: Badge(isLabelVisible: S.belgeUyari.isNotEmpty, label: Text('${S.belgeUyari.length}'), child: const Icon(Icons.badge_outlined)),
                tooltip: 'Belgeler (muayene, sigorta…)',
                onPressed: () => push(c, const BelgePage())),
            IconButton(icon: const Icon(Icons.picture_as_pdf), tooltip: 'PDF / Excel', onPressed: () => exportSheet(c, 'Makina raporu', (a, b) => _rapor())),
            const AyDrop(),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            if (l.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  FilterChip(label: const Text('Tümü'), selected: secili.isEmpty, onSelected: (_) => setState(secili.clear)),
                  for (final n in S.makinalar) FilterChip(label: Text(n), selected: secili.contains(n), onSelected: (v) => setState(() => v ? secili.add(n) : secili.remove(n))),
                ]),
              ),
            if (l.isEmpty) const EmptyState('Henüz makina yok. Sağ alttaki + ile ekleyin.', icon: Icons.precision_manufacturing),
            for (final s in l.where((x) => secili.isEmpty || secili.contains(x.name)))
              Box(
                onTap: () => push(c, MakinaDetay(s.name)),
                child: Row(children: [
                  MAvatar(s.name),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                      Text('${s.active ? s.calisma : 'Kayıt yok'} · ${f2(s.litre)} L yakıt', style: const TextStyle(fontSize: 12, color: grey)),
                      if (ayF.value != 0 && s.lPerUnit > 0 && (genelL[norm(s.name)] ?? 0) > 0 && s.lPerUnit > 1.3 * genelL[norm(s.name)]!)
                        Padding(padding: const EdgeInsets.only(top: 3), child: Pill('⛽ Yakıt tüketimi yüksek (${f2(s.lPerUnit)} L/birim, ortalama ${f2(genelL[norm(s.name)]!)})', red)),
                    ]),
                  ),
                  two(tl(s.gelir), 'kâr ${tl(s.kar)}', bc: signC(s.kar)),
                  const Icon(Icons.chevron_right, color: grey),
                ]),
              ),
          ]),
          floatingActionButton: FloatingActionButton(
            onPressed: () async {
              final n0 = await askName(c, 'Yeni makina');
              if (n0 == null || n0.isEmpty || !c.mounted) return;
              final n = await confirmSimilar(c, n0, S.makinalar, 'Makina');
              if (n == null || n.isEmpty || S.makinalar.any((x) => norm(x) == norm(n)) || !c.mounted) return;
              final idx = nextColorIdx();
              if (!c.mounted) return;
              final pick = await pickColor(c, idx);
              S.makinalar.add(n);
              S.renk[norm(n)] = '${pick ?? idx}';
              S.commit();
            },
            child: const Icon(Icons.add),
          ),
        );
      });
}

// Tek satırlık "etiket: değer"
Widget _ozet(String ad, String deger, [Color? renk]) => Row(children: [
      Text('$ad: ', style: const TextStyle(fontSize: 12, color: grey)),
      Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(deger, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: renk)))),
    ]);

class MakinaDetay extends StatelessWidget {
  final String name;
  const MakinaDetay(this.name, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final k = norm(name);
        final jobs = S.byMonth(S.isler, ayF.value).where((r) => norm(r['makina'] ?? '') == k).toList();
        final fuel = S.byMonth(S.mazot, ayF.value).where((r) => r['tur'] != 'giren' && norm(r['makina'] ?? '') == k).toList();
        final st = S.makinaStat(ayF.value).firstWhere((s) => norm(s.name) == k, orElse: () => MStat(name));
        final jc = GCfg(title: '', selLabel: '', items: () => jobs, keyOf: (r) => name, allKeys: () => [], sorts: [], card: (c, g) => const SizedBox(), rec: jobRec, summary: (x) => const SizedBox(), monthSum: (x) => tl(sum(x, borc)), onAdd: (c, k) {});
        final fc = GCfg(
            title: '', selLabel: '', items: () => fuel, keyOf: (r) => name, allKeys: () => [], sorts: [], card: (c, g) => const SizedBox(), summary: (x) => const SizedBox(), monthSum: (x) => '${f2(sum(x, (r) => toD(r['litre'])))} L', onAdd: (c, k) {},
            rec: (c, r) => Box(
                  pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  bottom: 6,
                  onTap: () => editRec(c, S.mazot, 'mazot kaydı', mazotFl(), rec: r),
                  child: Row(children: [
                    Icon(r['tur'] == 'alim' ? Icons.shopping_cart_outlined : Icons.local_gas_station, color: r['tur'] == 'alim' ? const Color(0xFF00897B) : orange, size: 20),
                    const SizedBox(width: 10),
                    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(dshow(r['tarih']), style: const TextStyle(fontWeight: FontWeight.w600)), Text(r['tur'] == 'alim' ? 'Dışarıdan alım' : 'Depodan', style: const TextStyle(fontSize: 12, color: grey))])),
                    two('${r['litre'] ?? '0'} L', toD(r['tutar']) > 0 ? tl(toD(r['tutar'])) : ''),
                  ]),
                ));
        return Scaffold(
          appBar: AppBar(title: Text(name), actions: [
            const AyDrop(),
            PopupMenuButton<String>(
              onSelected: (v) async {
                if (v == 'r') {
                  final n = await askName(c, 'Makina adı', name);
                  if (n == null || n.isEmpty) return;
                  for (final r in [...S.isler, ...S.mazot, ...S.bakim]) {
                    if (norm(r['makina'] ?? '') == k) r['makina'] = n;
                  }
                  final i = S.makinalar.indexWhere((e) => norm(e) == k);
                  if (i >= 0) S.makinalar[i] = n;
                  if (S.foto.containsKey(k)) S.foto[norm(n)] = S.foto.remove(k)!;
                  S.renk[norm(n)] = '${mIdx(name)}';
                  S.renk.remove(k);
                  S.commit();
                  if (c.mounted) Navigator.pop(c);
                } else {
                  S.makinalar.removeWhere((e) => norm(e) == k);
                  S.commit();
                  Navigator.pop(c);
                }
              },
              itemBuilder: (_) => const [PopupMenuItem(value: 'r', child: Text('Adını değiştir')), PopupMenuItem(value: 'd', child: Text('Listeden sil (kayıtlar kalır)'))],
            ),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
            machinePhoto(c, name),
            Box(
              pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onTap: () async {
                final i = await pickColor(c, mIdx(name));
                if (i != null) {
                  S.renk[k] = '$i';
                  S.commit();
                }
              },
              child: Row(children: [
                CircleAvatar(radius: 12, backgroundColor: mColor(name)),
                const SizedBox(width: 12),
                const Expanded(child: Text('Makina rengi (yakıt depo simgesi ve listelerde)', style: TextStyle(fontWeight: FontWeight.w600))),
                const Text('Değiştir', style: TextStyle(color: grey)),
              ]),
            ),
            Box(
              pad: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Column(children: [
                Row(children: [
                  Expanded(child: _ozet('Çalışma', st.active ? st.calisma : '-')),
                  Expanded(child: _ozet('Gelir', tl(st.gelir))),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  Expanded(child: _ozet('Yakıt', '${f2(st.litre)} L')),
                  Expanded(child: _ozet('Kâr', tl(st.kar), signC(st.kar))),
                ]),
              ]),
            ),
            secTitle('Yakıt kayıtları (depodan + dışarıdan alım)'),
            if (fuel.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Kayıt yok', style: TextStyle(color: grey))),
            ...detailRows(c, fc, fuel),
            secTitle('İş kayıtları'),
            if (jobs.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('Kayıt yok', style: TextStyle(color: grey))),
            ...detailRows(c, jc, jobs),
          ]),
          floatingActionButton: FloatingActionButton(
            onPressed: () => showModalBottomSheet(
                context: c,
                builder: (x) => SafeArea(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        ListTile(leading: const Icon(Icons.construction), title: const Text('İş ekle'), onTap: () {
                          Navigator.pop(x);
                          editRec(c, S.isler, 'iş', isFl(), defaults: {'makina': name});
                        }),
                        ListTile(leading: const Icon(Icons.local_gas_station), title: const Text('Yakıt çıkışı ekle (depodan)'), onTap: () {
                          Navigator.pop(x);
                          editRec(c, S.mazot, 'mazot kaydı', mazotFl(), defaults: {'tur': 'cikan', 'makina': name});
                        }),
                        ListTile(leading: const Icon(Icons.shopping_cart_outlined), title: const Text('Dışarıdan yakıt alımı ekle'), onTap: () {
                          Navigator.pop(x);
                          editRec(c, S.mazot, 'mazot kaydı', mazotFl(), defaults: {'tur': 'alim', 'makina': name});
                        }),
                      ]),
                    )),
            child: const Icon(Icons.add),
          ),
        );
      });
}

// ============================ ÖZET ============================
class OzetTab extends StatelessWidget {
  const OzetTab({super.key});

  Widget _chart() {
    final yy = ayF.yil == 0 ? S.year : '${ayF.yil}';
    final b = List.generate(12, (i) => sum(S.isler.where((r) => mon(r) == i + 1 && (r['tarih'] ?? '').startsWith(yy)), borc));
    final g = List.generate(12, (i) => sum(S.giderler.where((r) => mon(r) == i + 1 && (r['tarih'] ?? '').startsWith(yy) && !S.isHarici(r)), (r) => toD(r['tutar'])));
    final mx = [...b, ...g].fold(0.0, (a, v) => v > a ? v : a);
    final sec = ayF.value; // 0 = tüm aylar
    Widget bar(double v, Color c) => TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0, end: mx == 0 || v < 0 ? 0.0 : 100 * v / mx),
        duration: const Duration(milliseconds: 800),
        curve: Curves.easeOutCubic,
        builder: (ctx, h, _) => Container(width: 8, height: h, decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.vertical(top: Radius.circular(3)))));
    return Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Expanded(child: Text('Aylık iş ve gider', style: TextStyle(fontWeight: FontWeight.w700))),
          const CircleAvatar(radius: 4, backgroundColor: blue),
          const Text('  İş   ', style: TextStyle(fontSize: 12, color: grey)),
          const CircleAvatar(radius: 4, backgroundColor: red),
          const Text('  Gider', style: TextStyle(fontSize: 12, color: grey)),
        ]),
        const SizedBox(height: 12),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (var i = 0; i < 12; i++)
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(height: 100, child: Row(crossAxisAlignment: CrossAxisAlignment.end, mainAxisAlignment: MainAxisAlignment.center, children: [bar(b[i], sec == 0 || sec == i + 1 ? blue : blue.withAlpha(90)), const SizedBox(width: 2), bar(g[i], sec == 0 || sec == i + 1 ? red : red.withAlpha(90))])),
                const SizedBox(height: 4),
                Text(aylar[i + 1].substring(0, 3), style: TextStyle(fontSize: 9, color: sec == i + 1 ? amber : grey, fontWeight: sec == i + 1 ? FontWeight.w800 : FontWeight.normal)),
              ]),
            ),
        ]),
      ]),
    );
  }

  // Aylık tahsilat: seçili yılda her ay müşterilerden alınan para (yıl = Tüm yıllar ise veri olan aylar)
  Widget _tahsilatAylik(BuildContext c) {
    final map = tahsilatAylik();
    final keys = map.keys.toList()..sort();
    final mx = map.values.fold(0.0, (a, v) => v > a ? v : a);
    final tot = map.values.fold(0.0, (a, v) => a + v);
    if (keys.isEmpty) return const Box(child: Text('Bu dönemde tahsilat kaydı yok.', style: TextStyle(color: grey)));
    return Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final k in keys)
          InkWell(
            onTap: (map[k] ?? 0) > 0 ? () => tahsilatAyDetay(c, k) : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text('${aylar[int.parse(k.substring(5, 7))]} ${k.substring(0, 4)}', style: TextStyle(fontWeight: FontWeight.w600, color: (map[k] ?? 0) > 0 ? null : grey))),
                  Text(tl(map[k] ?? 0), style: TextStyle(fontWeight: FontWeight.w700, color: (map[k] ?? 0) > 0 ? green : grey)),
                  if ((map[k] ?? 0) > 0) const Icon(Icons.chevron_right, size: 16, color: grey),
                ]),
                const SizedBox(height: 3),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: mx == 0 ? 0.0 : (map[k] ?? 0.0) / mx),
                    duration: const Duration(milliseconds: 800),
                    curve: Curves.easeOutCubic,
                    builder: (ctx, x, _) => LinearProgressIndicator(value: x, minHeight: 5, color: green, backgroundColor: const Color(0xFFE8ECEF))),
                ),
              ]),
            ),
          ),
        const Divider(),
        Row(children: [
          const Expanded(child: Text('TOPLAM', style: TextStyle(fontWeight: FontWeight.w800))),
          Text(tl(tot), style: const TextStyle(fontWeight: FontWeight.w800, color: green)),
        ]),
        const SizedBox(height: 4),
        const Text('Bir aya dokununca hangi müşteriden ne kadar alındığı görünür.', style: TextStyle(fontSize: 11.5, color: grey)),
      ]),
    );
  }

  // KDV özeti: seçili yılda her ay işlere eklenen KDV tutarı; Tüm yıllar seçiliyse yıl toplamları da görünür
  Widget _kdvAylik() {
    final map = kdvAylik();
    final keys = map.keys.toList()..sort();
    final tot = map.values.fold(0.0, (a, v) => a + v);
    if (tot <= 0) return const Box(child: Text('Bu dönemde KDV\'li iş kaydı yok. İş eklerken "KDV ekle" seçilirse burada görünür.', style: TextStyle(color: grey)));
    final yearly = <String, double>{};
    for (final k in keys) {
      yearly[k.substring(0, 4)] = (yearly[k.substring(0, 4)] ?? 0) + (map[k] ?? 0);
    }
    return Box(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final k in keys)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Expanded(child: Text('${aylar[int.parse(k.substring(5, 7))]} ${k.substring(0, 4)}', style: TextStyle(fontWeight: FontWeight.w600, color: (map[k] ?? 0) > 0 ? null : grey))),
              Text(tl(map[k] ?? 0), style: TextStyle(fontWeight: FontWeight.w700, color: (map[k] ?? 0) > 0 ? orange : grey)),
            ]),
          ),
        const Divider(),
        if (ayF.yil == 0)
          for (final e in (yearly.entries.toList()..sort((a, b) => a.key.compareTo(b.key))))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(children: [Expanded(child: Text('${e.key} yılı toplam KDV', style: const TextStyle(fontWeight: FontWeight.w700))), Text(tl(e.value), style: const TextStyle(fontWeight: FontWeight.w700, color: orange))]),
            ),
        Row(children: [
          Expanded(child: Text(ayF.yil == 0 ? 'GENEL TOPLAM KDV' : '${ayF.yil} YILI TOPLAM KDV', style: const TextStyle(fontWeight: FontWeight.w800))),
          Text(tl(tot), style: const TextStyle(fontWeight: FontWeight.w800, color: orange)),
        ]),
        const SizedBox(height: 4),
        const Text('İşe eklenen KDV tutarıdır (iş tarihine göre aylara dağılır). Gider faturalarınızdaki KDV bu rakama dahil değildir.', style: TextStyle(fontSize: 11.5, color: grey)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final m = ayF.value;
        final js = S.byMonth(S.isler, m);
        final borcT = sum(js, borc), alinan = sum(js, (r) => toD(r['alinan']));
        final kalanAll = sum(S.isler, borc) - sum(S.isler, (r) => toD(r['alinan']));
        final kalanD = borcT - alinan; // seçili yıl/ay için müşterilerde kalan
        final donem = donemAdi(m);
        final chartYil = ayF.yil == 0 ? S.year : '${ayF.yil}';
        final gAll = S.byMonth(S.giderler, m);
        final giderTop = sum(gAll, (r) => toD(r['tutar'])); // tüm giderler
        final gHar = sum(gAll.where(S.isHarici), (r) => toD(r['tutar'])); // iş harici giderler
        final gider = giderTop - gHar; // iş giderleri (net kâra yansıyan)
        final yakitOdT = sum(S.byMonth(S.giderler, m).where(yakitOde), (r) => toD(r['tutar']));
        final yakitL = sum(S.byMonth(S.mazot, m).where((r) => r['tur'] != 'giren'), (r) => toD(r['litre']));
        final pInfo = S.avgPricePeriod(ayF.yil, m);
        final ortFiyat = pInfo.price;
        final kdvT = sum(js, kdvTutar);
        final net = borcT - gider, kasa = alinan - giderTop;
        final ms = S.makinaStat(m).where((s) => s.active).toList();
        // Seçili yıl/ay içindeki işlerden müşteri bazında kalan borç
        final borcMap = <String, CStat>{};
        for (final r in js) {
          final k = norm(r['musteri'] ?? '');
          final nm = S.cust[k]?.name ?? ((r['musteri'] ?? '').trim().isEmpty ? 'Belirsiz' : r['musteri']!.trim());
          final cs = borcMap.putIfAbsent(k, () => CStat(nm));
          cs.borc += borc(r);
          cs.alinan += toD(r['alinan']);
        }
        final borclu = (borcMap.values.where((s) => s.kalan > 0.5).toList()..sort((a, b) => b.kalan.compareTo(a.kalan))).take(5).toList();
        // Önceki döneme göre değişim (yıl seçiliyse): yıl görünümünde geçen yıl, ay görünümünde önceki ay
        final yy = ayF.yil;
        int? py, pm;
        if (yy != 0) {
          if (m == 0) {
            py = yy - 1;
            pm = 0;
          } else if (m == 1) {
            py = yy - 1;
            pm = 12;
          } else {
            py = yy;
            pm = m - 1;
          }
        }
        final pj = py == null ? <R>[] : donemListe(S.isler, py, pm!);
        final pg = py == null ? <R>[] : donemListe(S.giderler, py, pm!).where((r) => !S.isHarici(r)).toList();
        final hasPrev = pj.isNotEmpty || pg.isNotEmpty;
        final pBorc = sum(pj, borc), pAl = sum(pj, (r) => toD(r['alinan'])), pGid = sum(pg, (r) => toD(r['tutar']));
        final pNet = pBorc - pGid;
        double? chg(double now, double before) => (!hasPrev || before.abs() < 1) ? null : (now - before) / before.abs() * 100;
        final trLbl = m == 0 ? 'geçen yıla göre' : 'önceki aya göre';
        final kalemMap = <String, double>{};
        for (final r in gAll) {
          if (S.isHarici(r)) continue;
          final k = (r['kalem'] ?? '').trim().isEmpty ? 'Diğer' : (r['kalem'] ?? '').trim();
          kalemMap[k] = (kalemMap[k] ?? 0) + toD(r['tutar']);
        }
        final kalemSrt = kalemMap.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
        final dgLabels = <String>[for (final e in kalemSrt.take(3)) e.key];
        final dgVals = <double>[for (final e in kalemSrt.take(3)) e.value];
        final dgColors = <Color>[for (var i = 0; i < dgLabels.length; i++) donutPal[i]];
        if (kalemSrt.length > 3) {
          dgLabels.add('Diğer iş giderleri');
          dgVals.add(kalemSrt.skip(3).fold(0.0, (a, e) => a + e.value));
          dgColors.add(donutPal[3]);
        }
        if (gHar > 0) {
          dgLabels.add('İş harici');
          dgVals.add(gHar);
          dgColors.add(const Color(0xFF6B7280));
        }
        final bekleyen = js.where((r) => borc(r) - toD(r['alinan']) > 0.5).length;
        Widget donutTahsilat(bool cp) => DonutBox(
            title: 'Tahsilat durumu',
            subtitle: donem,
            center: '%${borcT > 0 ? (alinan / borcT * 100).round() : 0}',
            sub: 'tahsil edildi',
            labels: const ['Alınan', 'Kalan'],
            values: [alinan, (borcT - alinan) < 0 ? 0.0 : (borcT - alinan)],
            colors: const [green, red],
            extra: {'Toplam iş': tl(borcT), 'Bekleyen iş': '$bekleyen adet'},
            compact: cp,
            onTap: () => push(c, const TahsilatPage()));
        Widget donutGider(bool cp) => DonutBox(
            title: 'Gider dağılımı',
            subtitle: donem,
            center: tl(giderTop),
            sub: 'toplam gider',
            labels: dgLabels,
            values: dgVals,
            colors: dgColors,
            compact: cp,
            onTap: () => goTab?.call(6));
        return Scaffold(
          appBar: AppBar(title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [const Text('Özet ve Analiz'), Text('Sürüm 15 · 2.4.0+14 · ${Nat.ad}', style: const TextStyle(fontSize: 10.5, color: Colors.white70, fontWeight: FontWeight.w400))]), actions: [
            IconButton(icon: const Icon(Icons.search), tooltip: 'Genel arama', onPressed: () => push(c, const GenelAramaPage())),
            const AyDrop(),
            PopupMenuButton<String>(
              onSelected: (v) => _menu(c, v),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'a', child: Text('Ayarlar (firma, logo)')),
                PopupMenuItem(value: 'o', child: Text('Özet ekranını düzenle')),
                PopupMenuItem(value: 'b', child: Text('Yedeği panoya kopyala')),
                PopupMenuItem(value: 'r', child: Text('Panodaki yedeği geri yükle')),
                PopupMenuItem(value: 'f', child: Text('Yedeği dosya olarak paylaş')),
                PopupMenuItem(value: 'x', child: Text('Excel olarak yedekle (tablo düzeni)')),
                PopupMenuItem(value: 'd', child: Text('Dosyadan yükle (yedek veya Excel)')),
                PopupMenuItem(value: 'e', child: Text('Tüm verileri sil (boş başla)')),
              ],
            ),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            brandBand(c, kalanD, donem),
            bakimBanner(),
            alacakBanner(),
            uyariBannerlari(),
            ...ozetSirala({
              'kartlar': [
            GridView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              clipBehavior: Clip.none,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: kutuSutun(MediaQuery.of(c).size.width), mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 118 * yaziK),
              children: kartSirala({
                'isToplam': StatCard('Toplam iş (borç)', tl(borcT), icon: Icons.work_outline, trend: chg(borcT, pBorc), trendLabel: trLbl),
                'alinan': StatCard('Alınan', tl(alinan), color: green, icon: Icons.south_west, trend: chg(alinan, pAl), trendLabel: trLbl),
                'donemKalan': StatCard('Müşterilerde kalan ($donem)', tl(kalanD), color: red, icon: Icons.hourglass_bottom),
                'alacak': StatCard('Toplam alacak (tüm zamanlar)', tl(kalanAll), color: red, icon: Icons.account_balance),
                'isGider': StatCard('İş giderleri', tl(gider), color: red, icon: Icons.receipt_long, trend: chg(gider, pGid), upGood: false, trendLabel: trLbl),
                'harici': GestureDetector(onTap: () => hariciKalemSec(c), child: StatCard('İş harici giderler', tl(gHar), color: grey, icon: Icons.business_center_outlined)),
                'net': StatCard('Net kâr (iş – iş gideri)', tl(net), color: signC(net), icon: Icons.trending_up, trend: chg(net, pNet), trendLabel: trLbl),
                'kasa': StatCard('Kasa (alınan – tüm gider)', tl(kasa), color: signC(kasa), icon: Icons.account_balance_wallet_outlined),
                'giderTop': StatCard('Toplam gider (iş + iş harici)', tl(giderTop), color: red, icon: Icons.summarize_outlined),
                'devir': GestureDetector(onTap: () => devirGoster(c), child: StatCard('${devirYili - 1} ve öncesinden devir', tl(devirler().fold<double>(0.0, (a, e) => a + e.value)), color: red, icon: Icons.history_toggle_off)),
                'depo': StatCard('Depoda mazot (şu an)', '${f2(S.depo)} L', icon: Icons.local_gas_station),
              }),
            ),
            const SizedBox(height: 10),
              ],
              'tahsilat': [
            if (borcT > 0) donutTahsilat(false),
              ],
              'gider': [
            if (giderTop > 0) donutGider(false),
              ],
              'mazot': [
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [Icon(Icons.local_gas_station, size: 18, color: orange), SizedBox(width: 6), Text('Mazot', style: TextStyle(fontWeight: FontWeight.w700))]),
                const SizedBox(height: 8),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [two(tl(yakitOdT), 'Petrol/mazot ödemesi'), two('${f2(yakitL)} L', 'Alınan mazot'), two(pInfo.veri ? tl(ortFiyat) : '—', m == 0 ? 'Ort. litre fiyatı' : 'Ort. litre (${aylar[m]})', ac: orange)]),
                const SizedBox(height: 6),
                Text('Ort. litre fiyatı: ${pInfo.aciklama}. Giderde kalem adında “petrol” veya “mazot” geçen ödemeler esas alınır. ${ayF.yil == 0 ? 'Makinaların mazot maliyeti her yılın kendi ortalama fiyatıyla hesaplanır.' : (S.avgPricePeriod(ayF.yil, 0).veri ? 'Makinaların mazot maliyeti ${ayF.yil} yıllık ortalama fiyatla (${tl(S.avgPricePeriod(ayF.yil, 0).price)}) hesaplanır.' : '')}', style: const TextStyle(fontSize: 11.5, color: grey)),
              ]),
            ),
              ],
              'kdv': [
            if (kdvT > 0)
              Box(
                child: Row(children: [
                  const Icon(Icons.percent, color: orange),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Hesaplanan KDV (iş tutarına ve net kâra dahil)', style: TextStyle(fontWeight: FontWeight.w600))),
                  Text(tl(kdvT), style: const TextStyle(fontWeight: FontWeight.w800)),
                ]),
              ),
              ],
              'karlilik': [
            Builder(
                builder: (c) => Box(
                      color: const Color(0xFFEFF6FF),
                      border: blue,
                      onTap: () => push(c, const KarlilikPage()),
                      child: Row(children: [
                        const Icon(Icons.insights, color: blue),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Kârlılık analizi: Bu iş bana gerçekten ne kazandırıyor?', style: TextStyle(fontWeight: FontWeight.w700))),
                        const Icon(Icons.chevron_right, color: grey),
                      ]),
                    )),
              ],
              'teklif': [
            Builder(
                builder: (c) => Box(
                      onTap: () => teklifHazirla(c),
                      child: Row(children: [
                        const Icon(Icons.request_quote, color: green),
                        const SizedBox(width: 10),
                        const Expanded(child: Text('Fiyat teklifi hazırla (PDF)', style: TextStyle(fontWeight: FontWeight.w700))),
                        const Icon(Icons.chevron_right, color: grey),
                      ]),
                    )),
              ],
              'raporlar': [
            secTitle('Raporlar (PDF / Excel)'),
            Box(
              child: Row(children: [
                for (final e in [
                  ['Müşteri\nraporu', 'm', Icons.groups],
                  ['Gider\nraporu', 'g', Icons.receipt_long],
                  ['Makina\nraporu', 'k', Icons.precision_manufacturing],
                  ['Aylık\nözet', 'a', Icons.insights]
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: amber, foregroundColor: Colors.white, minimumSize: const Size(0, 70), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () {
                          if (e[1] == 'm') {
                            exportSheet(c, 'Müşteri raporu ($donem)', (sc, sel) => repMusteriSel(sc, sel, ayF.yil, m), scopes: const ['Tüm müşteriler', 'Sadece borçlular'], selLabel: 'Müşteri / kategori seç', selOptions: musteriSelOpts, musteri: true);
                          } else if (e[1] == 'g') {
                            exportSheet(c, 'Gider raporu ($donem)', (sc, sel) => repGider(m, sel), selLabel: 'Kalem / kategori seç', selOptions: giderSelOpts);
                          } else if (e[1] == 'k') {
                            exportSheet(c, 'Makina raporu ($donem)', (sc, sel) => repMakina(m, sel), selLabel: 'Makina seç (birden fazla seçilebilir)', selOptions: () => [...S.makinalar], multi: true);
                          } else {
                            exportSheet(c, 'Aylık yönetim özeti ($donem)', (sc, sel) => repAylik(m));
                          }
                        },
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(e[2] as IconData, size: 20), const SizedBox(height: 4), Text(e[0] as String, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))]),
                      ),
                    ),
                  ),
              ]),
            ),
              ],
              'aylik': [
            secTitle('Aylık görünüm · $chartYil'),
            _chart(),
              ],
              'aylikTahsilat': [
            secTitle('Aylık tahsilat · $chartYil'),
            _tahsilatAylik(c),
              ],
              'kdvAylik': [
            secTitle('KDV tutarı · ${ayF.yil == 0 ? 'Tüm yıllar' : '${ayF.yil}'}'),
            _kdvAylik(),
              ],
              'yaslandirma': [
            secTitle('Alacak yaşlandırma · $donem'),
            agingCard(S.agingOf(js)),
              ],
              'borclu': [
            secTitle('En çok borçlu 5 müşteri · $donem'),
            if (borclu.isEmpty) const Box(child: Text('Bu dönemde borçlu müşteri yok 🎉')),
            for (final s in borclu)
              Box(
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                bottom: 6,
                onTap: () => push(c, MusteriDetay(s.name)),
                child: Row(children: [
                  Avatar(s.name),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text(tl(s.kalan), style: const TextStyle(fontWeight: FontWeight.w700, color: red)),
                ]),
              ),
              ],
              'top5': [
            secTitle(ayF.yil == 0 ? 'Tüm yılların en büyük 5 müşterisi' : '${ayF.yil} yılının en büyük 5 müşterisi'),
            for (var i = 0; i < S.top5.length; i++)
              Box(
                color: goldBg,
                border: gold,
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                bottom: 6,
                onTap: () => push(c, MusteriDetay(S.top5[i].name)),
                child: Row(children: [
                  Pill('★ ${i + 1}', gold),
                  const SizedBox(width: 10),
                  Expanded(child: Text(S.top5[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600))),
                  Text(tl(S.topTutar(S.top5[i])), style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
              ],
              'makina': [
            secTitle('Makina analizi · $donem'),
            Box(
              pad: EdgeInsets.zero,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columnSpacing: 18,
                  headingTextStyle: const TextStyle(fontWeight: FontWeight.w700, color: grey, fontSize: 12),
                  columns: const [
                    DataColumn(label: Text('Makina')),
                    DataColumn(label: Text('Çalışma')),
                    DataColumn(label: Text('Mazot L'), numeric: true),
                    DataColumn(label: Text('L/birim'), numeric: true),
                    DataColumn(label: Text('Gelir'), numeric: true),
                    DataColumn(label: Text('Mazot ₺'), numeric: true),
                    DataColumn(label: Text('Kâr'), numeric: true),
                  ],
                  rows: [
                    for (final s in ms)
                      DataRow(cells: [
                        DataCell(Row(children: [CircleAvatar(radius: 5, backgroundColor: mColor(s.name)), const SizedBox(width: 6), Text(s.name, style: const TextStyle(fontWeight: FontWeight.w600))])),
                        DataCell(Text(s.calisma)),
                        DataCell(Text(f2(s.litre))),
                        DataCell(Text(f2(s.lPerUnit), style: const TextStyle(fontWeight: FontWeight.bold))),
                        DataCell(Text(tl(s.gelir, ''))),
                        DataCell(Text(tl(s.mazotTl, ''))),
                        DataCell(Text(tl(s.kar, ''), style: TextStyle(color: signC(s.kar), fontWeight: FontWeight.w600))),
                      ]),
                  ],
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Gelire eklenen KDV dahildir, indirimler düşülmüştür. L/birim: litre ÷ (saat veya sefer). Mazot ₺ = litre × fiyatı girilmiş alımların ortalama litre fiyatı.', style: TextStyle(color: grey, fontSize: 12)),
            ),
              ],
            }),
            Builder(builder: (c) => TextButton.icon(onPressed: () => push(c, const OzetDuzenPage()), icon: const Icon(Icons.tune), label: const Text('Özet ekranını düzenle'))),
          ]),
        );
      });

  Future<void> _menu(BuildContext c, String v) async {
    if (v == 'o') {
      push(c, const OzetDuzenPage());
    } else if (v == 'a') {
      push(c, const AyarPage());
    } else if (v == 'x') {
      await yedekXlsxAl(c);
    } else if (v == 'f') {
      try {
        await yedekAl(c);
      } catch (e) {
        if (c.mounted) msg(c, 'Hata: $e');
      }
    } else if (v == 'd') {
      if (!Nat.files) {
        if (c.mounted) msg(c, 'Dosyadan yükleme bu sürümde yok (temel sürüm). Panodan yüklemeyi kullanın.');
        return;
      }
      final ok0 = await showDialog<bool>(
          context: c,
          builder: (x) => AlertDialog(
                title: const Text('Dosyadan yükle'),
                content: const Text('Yedek dosyası (.json) seçerseniz mevcut tüm kayıtların yerine yedek gelir.\n\nExcel (.xlsx) seçerseniz veriler okunur ve ekleme veya yerine koyma seçeneği sorulur.'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Vazgeç')),
                  FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Dosya seç')),
                ],
              ));
      if (ok0 != true) return;
      final t = await Nat.pickJson();
      if (t == null) return;
      if (t.startsWith('XLSX64:')) {
        if (c.mounted) await excelYukle(c, t.substring(7));
        return;
      }
      final ok = S.restore(t);
      if (c.mounted) msg(c, ok ? 'Yedek yüklendi.' : 'Seçilen dosya geçerli bir yedek değil.');
    } else if (v == 'b') {
      await Clipboard.setData(ClipboardData(text: S.export()));
      S.ayar['son_yedek'] = todayIso();
      S.commit();
      if (c.mounted) msg(c, 'Yedek panoya kopyalandı. Bir yere yapıştırıp saklayın.');
    } else if (v == 'r') {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      final ok = S.restore(d?.text ?? '');
      if (c.mounted) msg(c, ok ? 'Yedek geri yüklendi.' : 'Panoda geçerli bir yedek yok.');
    } else {
      final del = v == 'e';
      final ok = await showDialog<bool>(
          context: c,
          builder: (x) => AlertDialog(
                  title: Text(del ? 'Tüm veriler silinsin mi?' : 'Excel verisi yüklensin mi?'),
                  content: Text(del
                      ? 'Tüm müşteri, iş, gider, mazot ve bakım kayıtları silinir; uygulama boş başlar. Bu işlem geri alınamaz.'
                      : 'Mevcut tüm kayıtlar silinir ve Excel dosyanızdan aktarılan örnek veri yüklenir.'),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Vazgeç')),
                    FilledButton(onPressed: () => Navigator.pop(x, true), child: Text(del ? 'Sil' : 'Yükle')),
                  ]));
      if (ok == true) {
        if (del) {
          await S.clearAll();
        } else {
          await S.reset();
        }
      }
    }
  }
}

// ============================ FOTOĞRAF / WHATSAPP ============================
Future<String?> pickPhoto(BuildContext c, String key) async {
  final desk = isDesktop || kWebPlatform;
  final src = desk ? ImageSource.gallery : await showModalBottomSheet<ImageSource>(
      context: c,
      builder: (x) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.photo_library), title: const Text('Galeriden seç'), onTap: () => Navigator.pop(x, ImageSource.gallery)),
              ListTile(leading: const Icon(Icons.photo_camera), title: const Text('Kamera ile çek'), onTap: () => Navigator.pop(x, ImageSource.camera)),
            ]),
          ));
  if (src == null) return null;
  try {
    final img = await ImagePicker().pickImage(source: src, maxWidth: 1400, imageQuality: 85);
    if (img == null) return null;
    return await storePickedPhoto(img, key);
  } catch (e) {
    if (c.mounted) msg(c, 'Fotoğraf alınamadı: $e');
    return null;
  }
}

class MAvatar extends StatelessWidget {
  final String name;
  const MAvatar(this.name, {super.key});
  @override
  Widget build(BuildContext context) {
    final col = mColor(name);
    final p = S.foto[norm(name)];
    if (photoExists(p)) {
      return Container(padding: const EdgeInsets.all(2), decoration: BoxDecoration(shape: BoxShape.circle, color: col), child: CircleAvatar(radius: 20, backgroundImage: photoProvider(p)));
    }
    return CircleAvatar(radius: 22, backgroundColor: col.withAlpha(45), child: Icon(machineIcon(name), color: col, size: 22));
  }
}

Widget machinePhoto(BuildContext c, String name) {
  final k = norm(name);
  final p = S.foto[k];
  final has = photoExists(p);
  return GestureDetector(
    onTap: () => showModalBottomSheet(
        context: c,
        builder: (x) => SafeArea(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ListTile(
                    leading: const Icon(Icons.add_a_photo),
                    title: Text(has ? 'Fotoğrafı değiştir' : 'Fotoğraf ekle'),
                    onTap: () async {
                      Navigator.pop(x);
                      final f = await pickPhoto(c, k);
                      if (f != null) {
                        S.foto[k] = f;
                        S.commit();
                      }
                    }),
                if (has)
                  ListTile(
                      leading: const Icon(Icons.delete_outline, color: red),
                      title: const Text('Fotoğrafı kaldır'),
                      onTap: () {
                        Navigator.pop(x);
                        S.foto.remove(k);
                        S.commit();
                      }),
              ]),
            )),
    child: Container(
      height: 180,
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: cardC(c), borderRadius: BorderRadius.circular(16), border: Border.all(color: lineC(c))),
      child: has
          ? Stack(fit: StackFit.expand, children: [
              photoImage(p, fit: BoxFit.cover),
              const Positioned(right: 8, bottom: 8, child: CircleAvatar(backgroundColor: Colors.black54, child: Icon(Icons.edit, color: Colors.white))),
            ])
          : const Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.add_a_photo_outlined, size: 40, color: grey),
              SizedBox(height: 6),
              Text('Makina fotoğrafı ekle', style: TextStyle(color: grey)),
            ])),
    ),
  );
}

Future<void> whatsapp(BuildContext c, String? phone, String text) async {
  var p = (phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  if (p.startsWith('00')) {
    p = p.substring(2);
  } else if (p.startsWith('0')) {
    p = '90${p.substring(1)}';
  } else if (p.length == 10) {
    p = '90$p';
  }
  final uri = Uri.parse('https://wa.me/$p?text=${Uri.encodeComponent(text)}');
  try {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && c.mounted) msg(c, 'WhatsApp açılamadı.');
  } catch (_) {
    if (c.mounted) msg(c, 'WhatsApp açılamadı.');
  }
}

String hatirlat(CStat s) {
  final f = S.ayar['firma'] ?? '';
  return 'Merhaba ${s.name}, ${s.oldest != null ? '${dshow(s.oldest)} tarihli işlerimizden başlayarak ' : ''}toplam ${tl(s.kalan)} bakiyeniz bulunmaktadır. Müsait olduğunuzda ödemenizi rica ederiz. Teşekkürler.${f.isEmpty ? '' : '\n$f'}';
}

class TahsilatPage extends StatelessWidget {
  const TahsilatPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = S.cust.values.where((s) => s.kalan > 0.5).toList()
          ..sort((a, b) {
            final x = a.oldest, y = b.oldest;
            if (x == null && y == null) return 0;
            if (x == null) return 1;
            if (y == null) return -1;
            return x.compareTo(y);
          });
        return Scaffold(
          appBar: AppBar(title: Text('Tahsilat listesi (${l.length})')),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
              child: Text('Ödemesi en uzun süredir bekleyenler üstte. ${S.alacakGun} günü geçenler kırmızı işaretlenir. Yeşil WhatsApp düğmesi hazır hatırlatma mesajını açar. Telefon kayıtlı değilse kişiyi WhatsApp\'ta siz seçersiniz.', style: const TextStyle(color: grey, fontSize: 12.5)),
            ),
            if (l.isEmpty) const Padding(padding: EdgeInsets.all(40), child: Center(child: Text('Borçlu müşteri yok 🎉'))),
            for (final s in l)
              Box(
                border: (s.oldest != null && daysSince(s.oldest) >= S.alacakGun) ? red : null,
                onTap: () => push(c, MusteriDetay(s.name)),
                child: Row(children: [
                  Avatar(s.name),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${tl(s.kalan)} · ${(S.telefon[norm(s.name)] ?? '').isEmpty ? 'telefon yok' : S.telefon[norm(s.name)]}', style: const TextStyle(fontSize: 12, color: grey)),
                      const SizedBox(height: 4),
                      agePill(s),
                      if ((S.soz[norm(s.name)] ?? '').length >= 10) Padding(padding: const EdgeInsets.only(top: 4), child: Pill('Söz: ${dshow(S.soz[norm(s.name)]!.substring(0, 10))}', gunKala(S.soz[norm(s.name)]!.substring(0, 10)) <= 0 ? red : blue)),
                    ]),
                  ),
                  IconButton.filled(
                    style: IconButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                    onPressed: () => whatsapp(c, S.telefon[norm(s.name)], hatirlat(s)),
                    icon: const Icon(Icons.chat),
                  ),
                ]),
              ),
          ]),
        );
      });
}

// ============================ AYARLAR (FİRMA / LOGO) ============================
class AyarPage extends StatefulWidget {
  const AyarPage({super.key});
  @override
  State<AyarPage> createState() => _AyarState();
}

class _AyarState extends State<AyarPage> {
  late final firma = TextEditingController(text: S.ayar['firma'] ?? '');
  late final tel = TextEditingController(text: S.ayar['tel'] ?? '');
  late final gun = TextEditingController(text: '${S.alacakGun}');
  late final pin = TextEditingController(text: S.ayar['pin'] ?? '');
  late bool filigran = S.ayar['filigran'] != '0';
  late bool noLogo = S.ayar['logo_yok'] == '1';
  String? logo = S.ayar['logo'];

  @override
  Widget build(BuildContext context) {
    final custom = photoExists(logo);
    return Scaffold(
      appBar: AppBar(title: const Text('Ayarlar')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Logo ve firma bilgileri PDF raporlarında görünür.', style: TextStyle(color: grey)),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: () async {
            final f = await pickPhoto(context, 'logo');
            if (f != null) {
              setState(() {
                logo = f;
                noLogo = false;
              });
            }
          },
          child: Container(
            height: 150,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(16), border: Border.all(color: line)),
            child: custom
                ? Padding(padding: const EdgeInsets.all(8), child: photoImage(logo, fit: BoxFit.contain))
                : (noLogo
                    ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.add_photo_alternate_outlined, size: 40, color: Colors.white54), SizedBox(height: 6), Text('Logo ekle', style: TextStyle(color: Colors.white54))]))
                    : Padding(padding: const EdgeInsets.all(8), child: Image.asset('assets/logo.png', fit: BoxFit.contain))),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton(onPressed: () => setState(() { logo = null; noLogo = false; }), child: const Text('Varsayılan logo')),
          TextButton(onPressed: () => setState(() { logo = null; noLogo = true; }), child: const Text('Logoyu kaldır')),
        ]),
        const SizedBox(height: 4),
        TextField(controller: firma, decoration: const InputDecoration(labelText: 'Firma adı', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: tel, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        TextField(controller: gun, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Ödeme hatırlatma süresi (gün)', helperText: 'Ödemesi bu kadar gündür beklenen müşteriler uyarılır (6 ay = 180)', border: OutlineInputBorder())),
        const SizedBox(height: 4),
        const Text('Yazı boyutu', style: TextStyle(fontWeight: FontWeight.w700)),
        Wrap(spacing: 8, children: [
          for (final e in const [['1.0', 'Normal'], ['1.15', 'Büyük'], ['1.3', 'Çok büyük']])
            ChoiceChip(
                label: Text(e[1]),
                selected: yaziK == double.parse(e[0]),
                onSelected: (_) {
                  S.ayar['yazi'] = e[0];
                  S.commit();
                  setState(() {});
                }),
        ]),
        const SizedBox(height: 8),
        const Text('Görünüm', style: TextStyle(fontWeight: FontWeight.w700)),
        Wrap(spacing: 8, children: [
          for (final e in const [['sistem', 'Telefona göre'], ['acik', 'Açık'], ['koyu', 'Koyu']])
            ChoiceChip(
                label: Text(e[1]),
                selected: (S.ayar['tema'] ?? 'sistem') == e[0],
                onSelected: (_) {
                  S.ayar['tema'] = e[0];
                  S.commit();
                  setState(() {});
                }),
        ]),
        if (isDesktop) ...[
          const SizedBox(height: 8),
          const Text('Pencere düzeni (bilgisayar)', style: TextStyle(fontWeight: FontWeight.w700)),
          Wrap(spacing: 8, children: [
            for (final e in const [['tam', 'Tam ekran'], ['orta', 'Geniş'], ['dar', 'Dar (telefon gibi)']])
              ChoiceChip(
                  label: Text(e[1]),
                  selected: (S.ayar['pencere'] ?? 'tam') == e[0],
                  onSelected: (_) {
                    S.ayar['pencere'] = e[0];
                    S.commit();
                    setState(() {});
                  }),
          ]),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Telefon bildirimleri'),
          subtitle: Text(Nat.full ? 'Belge bitişi, ödeme sözü, bakım ve geciken alacak gününde bildirim gelir' : 'Bu sürümde (temel) yok', style: const TextStyle(fontSize: 12)),
          value: S.ayar['bildirim'] != '0' && Nat.full,
          onChanged: Nat.full
              ? (v) {
                  S.ayar['bildirim'] = v ? '1' : '0';
                  S.commit();
                  bildirimleriPlanla();
                  setState(() {});
                }
              : null,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Parmak izi ile aç'),
          subtitle: Text(Nat.full ? 'PIN koyduysanız parmak izi de kullanılır' : 'Bu sürümde (temel) yok', style: const TextStyle(fontSize: 12)),
          value: S.ayar['bio'] == '1' && Nat.full,
          onChanged: Nat.full
              ? (v) async {
                  if (v && !await Nat.bioAvailable()) {
                    if (mounted) msg(context, 'Telefonda kayıtlı parmak izi veya yüz tanıma yok.');
                    return;
                  }
                  S.ayar['bio'] = v ? '1' : '0';
                  S.commit();
                  if (mounted) setState(() {});
                }
              : null,
        ),
        const SizedBox(height: 8),
        TextField(controller: pin, keyboardType: TextInputType.number, obscureText: true, maxLength: 6, decoration: const InputDecoration(labelText: 'Uygulama kilidi PIN (4-6 rakam, boş = kilit yok)', helperText: 'PIN kayıt edilince bir kurtarma kodu verilir', border: OutlineInputBorder())),
        ...ekAyarlar(() => setState(() {})),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Eksik mazot kaydı uyarısı'),
          subtitle: const Text('Makina olağandan fazla çalışıp mazot kaydı girilmemişse Özet ekranında uyarır', style: TextStyle(fontSize: 12)),
          value: S.ayar['mazot_uyari'] != '0',
          onChanged: (v) {
            S.ayar['mazot_uyari'] = v ? '1' : '0';
            S.commit();
            setState(() {});
          },
        ),
        ...gorunumAyarlari(() => setState(() {})),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Işık efektleri'),
          subtitle: const Text('Ekranın iki yanında hareketli parlak ışık ve Özet ekranındaki ışıklı çerçeve. Pil tasarrufu için kapatılabilir.', style: TextStyle(fontSize: 12)),
          value: S.ayar['isik'] != '0',
          onChanged: (v) {
            S.ayar['isik'] = v ? '1' : '0';
            S.commit();
            setState(() {});
          },
        ),
        if (S.ayar['mazot_uyari'] != '0')
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Mazot uyarı payı'),
            subtitle: const Text('Olağan çalışma süresi bu oranda aşılınca uyarır. Düşük oran daha erken uyarır.', style: TextStyle(fontSize: 12)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  icon: const Icon(Icons.remove_circle_outline),
                  tooltip: 'Azalt',
                  onPressed: mazotPayYuzde <= 0
                      ? null
                      : () {
                          S.ayar['mazot_pay'] = '${(mazotPayYuzde - 5).clamp(0, 200)}';
                          S.commit();
                          setState(() {});
                        }),
              Text('%$mazotPayYuzde', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Artır',
                  onPressed: mazotPayYuzde >= 200
                      ? null
                      : () {
                          S.ayar['mazot_pay'] = '${(mazotPayYuzde + 5).clamp(0, 200)}';
                          S.commit();
                          setState(() {});
                        }),
            ]),
          ),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Logoyu PDF arka planına silik (filigran) koy'), value: filigran, onChanged: (v) => setState(() => filigran = v)),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: () async {
            final np = pin.text.trim();
            if (np.isNotEmpty && !RegExp(r'^\d{4,6}$').hasMatch(np)) {
              msg(context, 'PIN 4-6 haneli rakam olmalı.');
              return;
            }
            String? yeniKod;
            if (np.isEmpty) {
              S.ayar.remove('pin');
              S.ayar.remove('pin_kod');
            } else {
              S.ayar['pin'] = np;
              if ((S.ayar['pin_kod'] ?? '').isEmpty) {
                yeniKod = '${10000000 + Random().nextInt(89999999)}';
                S.ayar['pin_kod'] = yeniKod;
              }
            }
            S.ayar['firma'] = firma.text.trim();
            S.ayar['tel'] = tel.text.trim();
            S.ayar['filigran'] = filigran ? '1' : '0';
            S.ayar['gec_gun'] = '${(int.tryParse(gun.text.trim()) ?? 180).clamp(1, 3650)}';
            S.ayar['logo_yok'] = noLogo ? '1' : '0';
            if (logo == null) {
              S.ayar.remove('logo');
            } else {
              S.ayar['logo'] = logo!;
            }
            S.commit();
            if (yeniKod != null && context.mounted) {
              await showDialog(
                  context: context,
                  builder: (x) => AlertDialog(
                        title: const Text('Kurtarma kodunuz'),
                        content: Text('$yeniKod\n\nPIN\'i unutursanız bu kodla sıfırlarsınız. Bir yere not alın.'),
                        actions: [FilledButton(onPressed: () => Navigator.pop(x), child: const Text('Not aldım'))],
                      ));
            }
            if (context.mounted) Navigator.pop(context);
          },
          child: const Text('Kaydet'),
        ),
      ]),
    );
  }
}

// ============================ BAKIM & SERVİS ============================
List<Fld> bakimFl() => [
      Fld('makina', 'Makina / araç', 'p', S.makinalar, true),
      const Fld('tur', 'Bakım türü', 'p', ['Yağ değişimi', 'Yağ filtresi', 'Hava filtresi', 'Yakıt filtresi', 'Hidrolik yağ', 'Gres / yağlama', 'Genel bakım', 'Lastik', 'Fren', 'Akü', 'Diğer']),
      const Fld('tarih', 'Bakım tarihi', 'd'),
      const Fld('saat', 'Bakım saati (örn. 14:30)'),
      const Fld('sayac', 'Motor saati / sayaç (ops.)', 'n'),
      const Fld('aralik', 'Sonraki bakım kaç ÇALIŞMA SAATİ sonra', 'n'),
      const Fld('gun', 'veya kaç GÜN sonra (ops.)', 'n'),
      const Fld('tutar', 'Maliyet ₺ (ops.)', 'n'),
      const Fld('aciklama', 'Açıklama', 'm'),
    ];

Widget bakimRec(BuildContext c, R r) {
  final ar = toD(r['aralik']), gn = toD(r['gun']);
  final bits = [
    dshow(r['tarih']) + ((r['saat'] ?? '').isEmpty ? '' : ' ${r['saat']}'),
    if ((r['sayac'] ?? '').isNotEmpty) 'motor ${r['sayac']} sa',
    if (ar > 0) 'her ${f2(ar)} sa',
    if (gn > 0) 'her ${f2(gn)} gün',
  ];
  return Box(
    pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    bottom: 6,
    onTap: () => editRec(c, S.bakim, 'bakım', bakimFl(), rec: r),
    child: Row(children: [
      Icon(Icons.build_circle, color: inkNavy, size: 22),
      const SizedBox(width: 10),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${r['tur'] ?? 'Bakım'} · ${r['makina'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
          Text(bits.join(' · ') + ((r['aciklama'] ?? '').isEmpty ? '' : '\n${r['aciklama']}'), style: const TextStyle(fontSize: 12, color: grey)),
        ]),
      ),
      if (toD(r['tutar']) > 0) Text(tl(toD(r['tutar'])), style: const TextStyle(fontWeight: FontWeight.w700)),
    ]),
  );
}

Widget bakimCard(BuildContext c, BStat b) {
  final col = b.durum == 'gec' ? red : (b.durum == 'yakin' ? orange : (b.durum == 'ok' ? green : grey));
  final lab = b.durum == 'gec' ? 'GECİKTİ' : (b.durum == 'yakin' ? 'YAKLAŞIYOR' : (b.durum == 'ok' ? 'Zamanı var' : 'Hatırlatma yok'));
  final r = b.r;
  final ks = b.kalanSaat, kg = b.kalanGun;
  final lines = <String>[
    'Son bakım: ${dshow(r['tarih'])}${(r['saat'] ?? '').isEmpty ? '' : ' ${r['saat']}'}${(r['sayac'] ?? '').isEmpty ? '' : ' · motor ${r['sayac']} sa'}',
    if (ks != null) 'Çalışma: ${f2(b.worked)} / ${f2(b.aralik)} sa · ${ks <= 0 ? '${f2(-ks)} sa geçti' : 'kalan ${f2(ks)} sa'}',
    if (kg != null) 'Süre: ${b.days} / ${f2(b.gun)} gün · ${kg <= 0 ? '${-kg} gün geçti' : 'kalan $kg gün'}',
    if (ks != null && toD(r['sayac']) > 0) 'Sonraki bakım: motor ${f2(toD(r['sayac']) + b.aralik)} sa',
  ];
  return Box(
    border: (b.durum == 'gec' || b.durum == 'yakin') ? col : null,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        MAvatar(b.makina),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(b.tur, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text(b.makina, style: const TextStyle(fontSize: 12, color: grey)),
          ]),
        ),
        Pill(lab, col),
      ]),
      if (b.durum != 'bilgi') ...[
        const SizedBox(height: 10),
        ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: b.ratio, color: col, backgroundColor: line, minHeight: 7)),
      ],
      const SizedBox(height: 8),
      for (final t in lines) Text(t, style: const TextStyle(fontSize: 12.5)),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: () => editRec(c, S.bakim, 'bakım', bakimFl(), defaults: {'makina': b.makina, 'tur': b.tur, 'aralik': r['aralik'] ?? '', 'gun': r['gun'] ?? '', 'saat': nowHm()}),
          icon: const Icon(Icons.check_circle_outline),
          label: const Text('Bakımı yaptım – yenile'),
        ),
      ),
    ]),
  );
}

Widget bakimBanner() {
  if (!uyariAcik('bakim')) return const SizedBox();
  final l = S.bakimDurum;
  final g = l.where((b) => b.durum == 'gec').length, y = l.where((b) => b.durum == 'yakin').length;
  if (g + y == 0) return const SizedBox();
  return Box(
    color: const Color(0xFFFFF1F0),
    border: red,
    onTap: () => goTab?.call(5),
    child: Row(children: [
      const Icon(Icons.build_circle, color: red),
      const SizedBox(width: 10),
      Expanded(child: Text('Bakım hatırlatması: $g gecikmiş, $y yaklaşan. Görmek için dokunun.', style: const TextStyle(fontWeight: FontWeight.w600))),
      const Icon(Icons.chevron_right, color: grey),
    ]),
  );
}

class BakimTab extends StatelessWidget {
  BakimTab({super.key});
  late final GCfg cfg = GCfg(
    month: false,
    title: 'Bakım & Servis',
    selLabel: 'Makina seç',
    items: () => S.bakim.toList(),
    keyOf: (r) => r['makina'] ?? '',
    allKeys: () => [...S.makinalar],
    sorts: [
      SortOpt('Son bakım', (a, b) => b.last.compareTo(a.last)),
      SortOpt('A–Z', (a, b) => norm(a.key).compareTo(norm(b.key))),
    ],
    card: (c, g) => Box(
      onTap: () => push(c, GroupDetailPage(cfg, g.key)),
      child: Row(children: [
        MAvatar(g.key),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(g.key, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text('${g.l.length} bakım kaydı · son: ${dshow(g.last)}', style: const TextStyle(fontSize: 12, color: grey)),
          ]),
        ),
        const Icon(Icons.chevron_right, color: grey),
      ]),
    ),
    rec: bakimRec,
    summary: (l) => Builder(builder: (c) {
      final names = {...l.map((r) => norm(r['makina'] ?? ''))};
      final bs = S.bakimDurum.where((b) => names.contains(norm(b.makina))).toList();
      if (bs.isEmpty) {
        return const Box(child: Text('Henüz bakım kaydı yok. + ile ilk bakımı ekleyin. "Kaç saat sonra" bilgisini girerseniz hatırlatma otomatik çalışır.', style: TextStyle(color: grey)));
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [secTitle('Hatırlatmalar'), for (final b in bs) bakimCard(c, b), secTitle('Bakım geçmişi')]);
    }),
    monthSum: (l) => tl(sum(l, (r) => toD(r['tutar']))),
    onAdd: (c, k) => editRec(c, S.bakim, 'bakım', bakimFl(), defaults: {'saat': nowHm(), if (k != null) 'makina': k}),
  );
  @override
  Widget build(BuildContext context) => GroupView(cfg);
}

// ============================ RENK / KATEGORİ / LOGO / UYARILAR ============================
const palette = [
  Color(0xFFE53935), Color(0xFF1E88E5), Color(0xFF43A047), Color(0xFFFB8C00), Color(0xFF8E24AA), Color(0xFF00ACC1), Color(0xFFD81B60), Color(0xFF6D4C41),
  Color(0xFF3949AB), Color(0xFF7CB342), Color(0xFFF4511E), Color(0xFF00897B), Color(0xFFFDD835), Color(0xFF546E7A), Color(0xFF5E35B1), Color(0xFFC0CA33),
];

int mIdx(String name) {
  final k = norm(name);
  final v = int.tryParse(S.renk[k] ?? '');
  if (v != null) return v % palette.length;
  final i = S.makinalar.indexWhere((x) => norm(x) == k);
  return (i < 0 ? name.runes.fold(0, (a, b) => a + b) : i) % palette.length;
}

Color mColor(String name) => palette[mIdx(name)];
Color katColor(String cat) => palette[cat.runes.fold(0, (a, b) => a + b) % palette.length];

int nextColorIdx() {
  final used = S.makinalar.map(mIdx).toSet();
  for (var i = 0; i < palette.length; i++) {
    if (!used.contains(i)) return i;
  }
  return 0;
}

Future<int?> pickColor(BuildContext c, int cur) => showDialog<int>(
    context: c,
    builder: (x) => AlertDialog(
          title: const Text('Renk seç'),
          content: Wrap(spacing: 12, runSpacing: 12, children: [
            for (var i = 0; i < palette.length; i++)
              GestureDetector(
                onTap: () => Navigator.pop(x, i),
                child: CircleAvatar(radius: 20, backgroundColor: palette[i], child: i == cur ? const Icon(Icons.check, color: Colors.white) : null),
              ),
          ]),
        ));

Future<String?> pickCat(BuildContext c, bool gider, String cur) {
  final list = gider ? S.gKatList : S.mKatList;
  return showDialog<String>(
      context: c,
      builder: (x) => AlertDialog(
            title: const Text('Kategori seç'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(shrinkWrap: true, children: [
                ListTile(leading: const Icon(Icons.block), title: const Text('Kategorisiz'), onTap: () => Navigator.pop(x, '')),
                for (final k in list) ListTile(leading: CircleAvatar(radius: 8, backgroundColor: katColor(k)), title: Text(k), selected: k == cur, onTap: () => Navigator.pop(x, k)),
                ListTile(
                    leading: const Icon(Icons.add),
                    title: const Text('Yeni kategori ekle…'),
                    onTap: () async {
                      final n = await askName(c, 'Yeni kategori');
                      if (n == null || n.isEmpty) return;
                      if (!list.any((e) => norm(e) == norm(n))) list.add(n);
                      if (x.mounted) Navigator.pop(x, n);
                    }),
              ]),
            ),
          ));
}

class KatPage extends StatelessWidget {
  final bool gider;
  const KatPage(this.gider, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final list = gider ? S.gKatList : S.mKatList;
        final assign = gider ? S.gKat : S.mKat;
        final unit = gider ? 'kalem' : 'müşteri';
        return Scaffold(
          appBar: AppBar(title: Text(gider ? 'Gider kategorileri' : 'Müşteri kategorileri')),
          body: (list.isEmpty && !gider)
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                          gider
                              ? 'Henüz kategori yok. + ile ekleyin (örn. Personel, Yakıt, Bakım).\nSonra gider kalemlerini bu kategorilere atarsınız.'
                              : 'Henüz kategori yok. + ile ekleyin (örn. Belediye, Şahıs, Firma).\nSonra müşteri sayfasından kategori atarsınız.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: grey))))
              : ListView(padding: const EdgeInsets.all(12), children: [
                  if (gider) ...[
                    Builder(builder: (_) {
                      final tot = sum(S.giderler, (r) => toD(r['tutar'])), har = sum(S.giderler.where(S.isHarici), (r) => toD(r['tutar']));
                      return Box(
                        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        bottom: 8,
                        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
                          two(tl(tot - har), 'iş giderleri', ac: red),
                          two(tl(har), 'iş harici', ac: grey),
                          two(tl(tot), 'toplam'),
                        ]),
                      );
                    }),
                    Row(children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.work_outline, size: 18),
                          label: const Text('Hepsi iş gideri'),
                          onPressed: () => S.setKatlarHarici({for (final k in [...list, '']) k: false}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          icon: const Icon(Icons.work_off_outlined, size: 18),
                          label: const Text('Hepsi iş harici'),
                          onPressed: () => S.setKatlarHarici({for (final k in [...list, '']) k: true}),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    if (list.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text('Henüz kategori yok. + ile ekleyin (örn. Personel, Yakıt, Bakım). Sonra gider kalemlerini bu kategorilere atarsınız.', style: TextStyle(color: grey, fontSize: 12.5)),
                      ),
                  ],
                  for (final k in list)
                    Box(
                      pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      bottom: 8,
                      child: Column(children: [
                        Row(children: [
                          CircleAvatar(radius: 10, backgroundColor: katColor(k)),
                          const SizedBox(width: 12),
                          Expanded(child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
                          Text('${assign.values.where((v) => v == k).length} $unit', style: const TextStyle(color: grey, fontSize: 12)),
                          IconButton(
                              icon: const Icon(Icons.edit, size: 20),
                              onPressed: () async {
                                final n = await askName(c, 'Kategori adı', k);
                                if (n == null || n.isEmpty) return;
                                final i = list.indexOf(k);
                                if (i >= 0) list[i] = n;
                                for (final e in assign.entries.toList()) {
                                  if (e.value == k) assign[e.key] = n;
                                }
                                if (gider) S.katAdiDegisti(k, n);
                                S.commit();
                              }),
                          IconButton(
                              icon: const Icon(Icons.delete_outline, size: 20, color: red),
                              onPressed: () {
                                if (gider) S.katSilindi(k);
                                list.remove(k);
                                assign.removeWhere((a, v) => v == k);
                                S.commit();
                              }),
                        ]),
                        if (gider)
                          Row(children: [
                            const SizedBox(width: 22),
                            Icon(Icons.business_center_outlined, size: 16, color: S.katHarici(k) ? orange : grey),
                            const SizedBox(width: 8),
                            Expanded(child: Text(S.katHarici(k) ? 'İş harici gider (net kâra ve karlılığa dahil değil)' : 'İş gideri', style: TextStyle(fontSize: 12, color: S.katHarici(k) ? orange : grey))),
                            Switch(value: S.katHarici(k), onChanged: (v) => S.setKatHarici(k, v)),
                          ]),
                      ]),
                    ),
                  if (gider)
                    Builder(builder: (_) {
                      final n = {...S.giderler.where((r) => !yakitOde(r) && (r['kalem'] ?? '').trim().isNotEmpty && S.gCat(r['kalem']!).isEmpty).map((r) => norm(r['kalem']!))}.length;
                      return Box(
                        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        bottom: 8,
                        child: Row(children: [
                          const CircleAvatar(radius: 10, backgroundColor: grey),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('Kategorisiz kalemler', style: TextStyle(fontWeight: FontWeight.w600)),
                              Text('$n kalem · ${S.katHarici('') ? 'iş harici' : 'iş gideri'}', style: TextStyle(fontSize: 12, color: S.katHarici('') ? orange : grey)),
                            ]),
                          ),
                          Switch(value: S.katHarici(''), onChanged: (v) => S.setKatHarici('', v)),
                        ]),
                      );
                    }),
                ]),
          floatingActionButton: FloatingActionButton(
            onPressed: () async {
              final n = await askName(c, 'Yeni kategori');
              if (n != null && n.isNotEmpty && !list.any((x) => norm(x) == norm(n))) {
                list.add(n);
                S.commit();
              }
            },
            child: const Icon(Icons.add),
          ),
        );
      });
}

List<String> musteriSelOpts() => [
      for (final k in S.mKatList) 'Kategori: $k',
      if (S.mKatList.isNotEmpty) 'Kategori: Kategorisiz',
      ...([...S.musteriler]..sort((a, b) => norm(a).compareTo(norm(b)))),
    ];

List<String> giderSelOpts() => [
      for (final k in S.gKatList) 'Kategori: $k',
      if (S.gKatList.isNotEmpty) 'Kategori: Kategorisiz',
      ...({...S.giderler.map((e) => (e['kalem'] ?? '').trim())}.where((e) => e.isNotEmpty).toList()..sort((a, b) => norm(a).compareTo(norm(b)))),
    ];

// Kategorideki tüm müşterilerin iş ve tahsilat kayıtları tek çıktıda (müşteri müşteri, ara toplamlı)
Rep repKategoriDetay(String cat, [int sc = 0, int y = 0, int mo = 0]) {
  final key = cat == 'Kategorisiz' ? '' : cat;
  final names = S.custOfP(y, mo).values.where((s) => S.mCat(s.name) == key).map((s) => s.name).toList()..sort((a, b) => norm(a).compareTo(norm(b)));
  final rows = <List<Object>>[];
  var tN = 0.0, tK = 0.0, tB = 0.0, tA = 0.0, kisi = 0;
  for (final n in names) {
    final k = norm(n);
    final jobs = donemListe(S.isler, y, mo).where((r) => norm(r['musteri'] ?? '') == k).toList()..sort(cmpDate);
    if (jobs.isEmpty) continue;
    kisi++;
    var net = 0.0, kdv = 0.0, b = 0.0, a = 0.0;
    for (final r in jobs) {
      final rn = borcNet(r), rk = kdvTutar(r), rb = borc(r), ra = toD(r['alinan']);
      net += rn;
      kdv += rk;
      b += rb;
      a += ra;
      rows.add([n, dshow(r['tarih']), r['makina'] ?? '', r['miktar'] ?? '', toD(r['ucret']), rn, rk, rb, ra]);
    }
    rows.add(['$n TOPLAM', '', '', '', '', net, kdv, b, a]);
    tN += net;
    tK += kdv;
    tB += b;
    tA += a;
  }
  return Rep('Kategori - $cat', ['Müşteri', 'Tarih', 'Makina', 'Miktar', 'Birim ücret', 'Toplam ücret', 'KDV', 'Borç', 'Alınan'], rows,
      sub: 'Dönem: ${y == 0 ? 'Tüm yıllar' : y}${mo == 0 ? '' : ' · ${aylar[mo]}'} · $kisi müşteri · Kalan: ${tl(tB - tA, 'TL')}',
      foot: ['GENEL TOPLAM', '', '', '', '', tN, tK, tB, tA],
      money: {4, 5, 6, 7, 8},
      extra: [repMusteri(sc, cat, y, mo)]);
}

Rep repMusteriSel(int sc, String? sel, [int y = 0, int mo = 0]) => sel == null ? repMusteri(sc, null, y, mo) : (sel.startsWith('Kategori: ') ? repKategoriDetay(sel.substring(10), sc, y, mo) : repEkstre(sel, y, mo));

// Logo: kırpılır; PDF başlığı için orijinal, arka plan için saydam/silik (filigran) sürüm üretilir
class LogoPack {
  final Uint8List orig, wm;
  final bool dark;
  LogoPack(this.orig, this.wm, this.dark);
}

Future<LogoPack?> loadLogo() async {
  try {
    Uint8List? b;
    final p = S.ayar['logo'];
    if (p != null && p.isNotEmpty && photoExists(p)) {
      b = await photoBytes(p);
    } else if (S.ayar['logo_yok'] != '1') {
      final d = await rootBundle.load('assets/logo.png');
      b = d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
    }
    if (b == null) return null;
    final codec = await ui.instantiateImageCodec(b, targetWidth: 700);
    final im = (await codec.getNextFrame()).image;
    final w = im.width, h = im.height;
    final bd = await im.toByteData(format: ui.ImageByteFormat.rawRgba);
    var mode = 0; // 0: saydam zemin, 1: koyu zemin, 2: açık zemin
    var x0 = w, y0 = h, x1 = 0, y1 = 0;
    if (bd != null) {
      final a0 = bd.getUint8(3);
      final l0 = (bd.getUint8(0) + bd.getUint8(1) + bd.getUint8(2)) / 3;
      if (a0 > 200) mode = l0 < 70 ? 1 : (l0 > 185 ? 2 : 0);
      for (var y = 0; y < h; y += 2) {
        for (var x = 0; x < w; x += 2) {
          final o = (y * w + x) * 4;
          final a = bd.getUint8(o + 3);
          final l = (bd.getUint8(o) + bd.getUint8(o + 1) + bd.getUint8(o + 2)) / 3;
          final on = a > 40 && (mode == 0 || (mode == 1 ? l > 60 : l < 195));
          if (on) {
            if (x < x0) x0 = x;
            if (x > x1) x1 = x;
            if (y < y0) y0 = y;
            if (y > y1) y1 = y;
          }
        }
      }
    }
    if (x1 <= x0 || y1 <= y0) {
      x0 = 0;
      y0 = 0;
      x1 = w;
      y1 = h;
    }
    const pad = 6;
    final src = ui.Rect.fromLTRB((x0 - pad).clamp(0, w).toDouble(), (y0 - pad).clamp(0, h).toDouble(), (x1 + pad).clamp(0, w).toDouble(), (y1 + pad).clamp(0, h).toDouble());
    final cw = src.width.round(), ch = src.height.round();
    Future<Uint8List> render(ui.ColorFilter? f) async {
      final rec = ui.PictureRecorder();
      final cv = ui.Canvas(rec);
      cv.drawImageRect(im, src, ui.Rect.fromLTWH(0, 0, cw.toDouble(), ch.toDouble()), ui.Paint()..colorFilter = f);
      final out = await rec.endRecording().toImage(cw, ch);
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      return png!.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    }

    final orig = await render(null);
    // Silik filigran: zemin tamamen şeffaf, logo çok açık gri tonunda (yazıları kapatmaz)
    final List<double> m = mode == 1
        ? [0, 0, 0, 0, 90, 0, 0, 0, 0, 90, 0, 0, 0, 0, 90, .04, .04, .04, 0, 0]
        : (mode == 2 ? [0, 0, 0, 0, 90, 0, 0, 0, 0, 90, 0, 0, 0, 0, 90, -.04, -.04, -.04, 0, 31] : [0, 0, 0, 0, 90, 0, 0, 0, 0, 90, 0, 0, 0, 0, 90, 0, 0, 0, .10, 0]);
    final wm = await render(ui.ColorFilter.matrix(m));
    return LogoPack(orig, wm, mode == 1);
  } catch (_) {
    return null;
  }
}

Widget alacakBanner() {
  if (!uyariAcik('alacak')) return const SizedBox();
  final l = S.gecAlacak;
  if (l.isEmpty) return const SizedBox();
  final t = l.fold<double>(0.0, (a, s) => a + s.kalan);
  return Builder(
      builder: (c) => Box(
            color: const Color(0xFFFFF7ED),
            border: orange,
            onTap: () => push(c, const TahsilatPage()),
            child: Row(children: [
              const Icon(Icons.schedule, color: orange),
              const SizedBox(width: 10),
              Expanded(child: Text('${l.length} müşterinin ödemesi ${S.alacakGun} günü geçti (toplam ${tl(t)}). Tahsilat listesi için dokunun.', style: const TextStyle(fontWeight: FontWeight.w600))),
              const Icon(Icons.chevron_right, color: grey),
            ]),
          ));
}

Widget agingCard([List<double>? data]) {
  final a = data ?? S.aging;
  final tot = a.fold<double>(0.0, (x, y) => x + y);
  const labels = ['0–30 gün', '31–90 gün', '91–180 gün', '180+ gün'];
  const cols = [green, blue, orange, red];
  return Box(
    child: Column(children: [
      for (var i = 0; i < 4; i++)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            SizedBox(width: 78, child: Text(labels[i], style: const TextStyle(fontSize: 12.5))),
            Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: tot == 0 ? 0 : a[i] / tot, color: cols[i], backgroundColor: line, minHeight: 10))),
            SizedBox(width: 96, child: Text(tl(a[i]), textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600))),
          ]),
        ),
    ]),
  );
}

// ============================ İŞ DETAYI / FOTOĞRAF / KÂRLILIK ============================
const asamalar = [
  ['once', 'İş öncesi', 'wb_twilight'],
  ['sirasinda', 'Çalışma sırasında', 'construction'],
  ['sonra', 'İş sonrası', 'task_alt'],
];

String zamanGoster(String? z) => (z != null && z.length >= 16) ? '${dshow(z.substring(0, 10))} ${z.substring(11, 16)}' : (z ?? '');

void fotoGoster(BuildContext c, R f) => showDialog(
    context: c,
    builder: (x) => Dialog(
          backgroundColor: Colors.black,
          insetPadding: const EdgeInsets.all(8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Flexible(
              child: InteractiveViewer(
                child: photoImage(f['yol'], fit: BoxFit.contain, errorBuilder: (_, __, ___) => const Padding(padding: EdgeInsets.all(40), child: Icon(Icons.broken_image, color: Colors.white54, size: 48))),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Expanded(child: Text('${asamalar.firstWhere((a) => a[0] == f['asama'], orElse: () => ['', 'Fotoğraf', ''])[1]} · ${zamanGoster(f['zaman'])}', style: const TextStyle(color: Colors.white))),
                IconButton(
                    icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
                    onPressed: () {
                      try {
                        deletePhoto(f['yol']);
                      } catch (_) {}
                      S.isFoto.remove(f);
                      S.commit();
                      Navigator.pop(x);
                    }),
                IconButton(icon: const Icon(Icons.close, color: Colors.white), onPressed: () => Navigator.pop(x)),
              ]),
            ),
          ]),
        ));

Widget fotoBolum(BuildContext c, String jobId, String asama, String baslik, IconData ic) {
  final l = S.isFoto.where((f) => f['is'] == jobId && f['asama'] == asama).toList()..sort((a, b) => (a['zaman'] ?? '').compareTo(b['zaman'] ?? ''));
  return Box(
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Icon(ic, size: 20, color: inkNavy),
        const SizedBox(width: 8),
        Expanded(child: Text('$baslik (${l.length})', style: const TextStyle(fontWeight: FontWeight.w700))),
        TextButton.icon(
          icon: const Icon(Icons.add_a_photo, size: 18),
          label: const Text('Ekle'),
          onPressed: () async {
            final p = await pickPhoto(c, jobId);
            if (p == null) return;
            S.isFoto.add({'id': S.id(), 'is': jobId, 'asama': asama, 'yol': p, 'zaman': DateTime.now().toIso8601String().substring(0, 16)});
            S.commit();
          },
        ),
      ]),
      if (l.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 2, bottom: 4), child: Text('Henüz fotoğraf yok', style: TextStyle(color: grey, fontSize: 12.5)))
      else
        SizedBox(
          height: 118,
          child: ListView(scrollDirection: Axis.horizontal, children: [
            for (final f in l)
              GestureDetector(
                onTap: () => fotoGoster(c, f),
                child: Container(
                  width: 118,
                  margin: const EdgeInsets.only(right: 8),
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: line),
                  child: Stack(fit: StackFit.expand, children: [
                    photoImage(f['yol'], fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image, color: grey)),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Container(color: Colors.black54, padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3), child: Text(zamanGoster(f['zaman']), style: const TextStyle(color: Colors.white, fontSize: 10), textAlign: TextAlign.center)),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
    ]),
  );
}

Widget profitBox(JobProfit? p) {
  if (p == null) return const Box(child: Text('Bu kayıtta iş tutarı olmadığı için kârlılık hesaplanmadı.', style: TextStyle(color: grey)));
  Widget row(String a, double v, {bool minus = false, bool bold = false, Color? col}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(a, style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w500))),
          Text('${minus ? '– ' : ''}${tl(v)}', style: TextStyle(fontWeight: bold ? FontWeight.w800 : FontWeight.w600, color: col, fontSize: bold ? 16 : 14)),
        ]),
      );
  return Box(
    child: Column(children: [
      row('İş tutarı', p.gelir),
      row('Yakıt payı', p.yakit, minus: true),
      row('Bakım / makina gideri payı', p.bakim, minus: true),
      row('Genel gider payı', p.genel, minus: true),
      const Divider(),
      row('NET KAZANÇ', p.net, bold: true, col: signC(p.net)),
      Align(alignment: Alignment.centerRight, child: Pill('Kâr marjı %${p.marj.toStringAsFixed(1)}', signC(p.net) == Colors.black87 ? grey : signC(p.net))),
      const SizedBox(height: 6),
      const Text('İş tutarına eklenen KDV dahildir, indirimler düşülmüştür. Yakıt ve bakım payı, o makinanın o aydaki giderinin iş tutarına göre dağıtılmasıyla; genel gider payı, o ayki (mazot ödemesi hariç) giderlerin dağıtılmasıyla hesaplanır.', style: TextStyle(fontSize: 11.5, color: grey)),
    ]),
  );
}

class IsDetayPage extends StatelessWidget {
  final String id;
  const IsDetayPage(this.id, {super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final r = S.isler.firstWhere((x) => x['id'] == id, orElse: () => <String, String>{});
        if (r.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (c.mounted) Navigator.maybePop(c);
          });
          return const Scaffold();
        }
        final b = borc(r), a = toD(r['alinan']), k = b - a;
        return Scaffold(
          appBar: AppBar(title: Text(r['musteri'] ?? 'İş', overflow: TextOverflow.ellipsis), actions: [
            IconButton(
                icon: const Icon(Icons.copy_all_outlined),
                tooltip: 'Bu işi kopyala (yeni iş)',
                onPressed: () => editRec(c, S.isler, 'iş', isFl(), defaults: {for (final e in r.entries) if (!{'id', 'alinan', 'tarih', 'aciklama', 'fatura', 'fatura_tutar', 'fatura_no', 'fatura_yok', 'fatura_kdv'}.contains(e.key)) e.key: e.value})),
            IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Düzenle / sil', onPressed: () => editRec(c, S.isler, 'iş', isFl(), rec: r)),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['makina'] ?? ''} · ${r['miktar'] ?? ''} × ${f2(toD(r['ucret']))} ₺', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                if (r['kdv'] != '1' && toD(r['fatura_kdv']) > 0) Text('Faturada eklenen KDV: ${tl(toD(r['fatura_kdv']))}', style: const TextStyle(fontSize: 12.5, color: orange, fontWeight: FontWeight.w600)),
                if (r['kdv'] == '1') Text('KDV %${f2(toD(r['kdv_oran']))}: ${tl(kdvTutar(r))} · KDV hariç ${tl(borcNet(r))}', style: const TextStyle(fontSize: 12.5, color: orange, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text('${dshow(r['tarih'])}${(r['operator'] ?? '').isEmpty ? '' : ' · 👷 ${r['operator']}'}${isEk(r)}${(r['aciklama'] ?? '').isEmpty ? '' : '\n${r['aciklama']}'}', style: const TextStyle(color: grey)),
                const SizedBox(height: 10),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [two(tl(b), 'Tutar'), two(tl(a), 'Alınan', ac: green), two(tl(k), 'Kalan', ac: k > 0.5 ? red : green)]),
              ]),
            ),
            if (b > 0 && r['fatura_yok'] != '1')
              Box(
                onTap: b - faturaKesilen(r) > 0.5 ? () => faturaEkle(c, r) : null,
                child: Row(children: [
                  const Icon(Icons.description_outlined, color: blue),
                  const SizedBox(width: 10),
                  Expanded(child: Text('Faturası kesilen: ${tl(faturaKesilen(r))} · kalan: ${tl(b - faturaKesilen(r))}')),
                  if (b - faturaKesilen(r) > 0.5) const Icon(Icons.add, color: grey),
                ]),
              ),
            if ((r['konum'] ?? '').isNotEmpty)
              Box(
                onTap: () => launchUrl(Uri.parse('https://www.google.com/maps/search/?api=1&query=${r['konum']}'), mode: LaunchMode.externalApplication),
                child: Row(children: [const Icon(Icons.map, color: blue), const SizedBox(width: 10), Expanded(child: Text('Haritada aç (${r['konum']})')), const Icon(Icons.open_in_new, size: 18, color: grey)]),
              ),
            secTitle('Bu iş bana gerçekten ne kazandırdı?'),
            profitBox(S.profit[id]),
            secTitle('Fotoğraflar (tarih-saat ile kaydedilir)'),
            fotoBolum(c, id, 'once', 'İş öncesi', Icons.wb_twilight),
            fotoBolum(c, id, 'sirasinda', 'Çalışma sırasında', Icons.construction),
            fotoBolum(c, id, 'sonra', 'İş sonrası', Icons.task_alt),
          ]),
        );
      });
}

class _Agg {
  double gelir = 0, yakit = 0, bakim = 0, genel = 0;
  int n = 0;
  double get net => gelir - yakit - bakim - genel;
  double get marj => gelir > 0 ? net / gelir * 100 : 0;
  void add(JobProfit p) {
    gelir += p.gelir;
    yakit += p.yakit;
    bakim += p.bakim;
    genel += p.genel;
    n++;
  }
}

// Karlılık analizine hangi gider kalemlerinin gireceğini seçtiren ekran
// Hangi gider kalemlerinin "iş harici" sayılacağını seçtiren ekran
Future<void> hariciKalemSec(BuildContext c) async {
  final tot = <String, double>{}, cnt = <String, int>{}, nm = <String, String>{};
  for (final r in S.giderler) {
    if (yakitOde(r)) continue; // yakıt ödemeleri her zaman iş gideri
    final k = norm(r['kalem'] ?? '');
    final raw = (r['kalem'] ?? '').trim();
    tot[k] = (tot[k] ?? 0) + toD(r['tutar']);
    cnt[k] = (cnt[k] ?? 0) + 1;
    nm.putIfAbsent(k, () => raw.isEmpty ? '(Adsız kalem)' : raw);
  }
  final keys = tot.keys.toList()..sort((a, b) => tot[b]!.compareTo(tot[a]!));
  final sel = <String>{...keys.where((k) => S.kalemHarici(nm[k] == '(Adsız kalem)' ? '' : nm[k]!))};
  var filt = '';
  String ad(String k) => nm[k] == '(Adsız kalem)' ? '' : nm[k]!;
  // Ekrandaki işaretleri kaydeder
  void uygula() {
    final want = <String, bool>{};
    for (final k in keys) {
      final v = sel.contains(k);
      if (v != S.kalemHarici(ad(k))) want[ad(k)] = v;
    }
    if (want.isNotEmpty) S.setKalemlerHarici(want);
  }

  final unc = keys.any((k) => S.gCat(ad(k)).isEmpty);
  await showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    builder: (x) => StatefulBuilder(builder: (x, set) {
      final q = norm(filt);
      final shown = keys.where((k) => q.isEmpty || k.contains(q)).toList();
      final har = keys.where(sel.contains).fold<double>(0.0, (a, k) => a + tot[k]!);
      void kat(String cat, bool v) {
        uygula();
        S.setKatHarici(cat, v);
        set(() => sel
          ..clear()
          ..addAll(keys.where((k) => S.kalemHarici(ad(k)))));
      }

      return SafeArea(
        child: SizedBox(
          height: MediaQuery.of(x).size.height * .88,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
              child: Row(children: [
                const Expanded(child: Text('İş harici giderleri seç', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                IconButton(
                    onPressed: () {
                      uygula();
                      Navigator.pop(x);
                    },
                    icon: const Icon(Icons.close)),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('İşaretli kalemler İŞ HARİCİ gider sayılır: net kârdan ve karlılık analizinden düşülmez, kasada ve gider toplamlarında görünür. Kategori düğmesine dokunursanız o kategorideki tüm kalemler topluca değişir.', style: TextStyle(fontSize: 12, color: grey)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                onChanged: (v) => set(() => filt = v),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Kalem ara', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            if (S.gKatList.isNotEmpty || unc)
              SizedBox(
                height: 46,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final cat in [...S.gKatList, if (unc) ''])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(cat.isEmpty ? 'Kategorisiz' : cat),
                        selected: S.katHarici(cat),
                        showCheckmark: true,
                        onSelected: (v) => kat(cat, v),
                      ),
                    ),
                ]),
              ),
            Row(children: [
              const SizedBox(width: 8),
              TextButton(onPressed: () => set(() => sel.addAll(keys)), child: const Text('Tümünü işaretle')),
              TextButton(onPressed: () => set(sel.clear), child: const Text('Hiçbirini işaretleme')),
              const Spacer(),
              Text('${sel.length}/${keys.length}', style: const TextStyle(color: grey)),
              const SizedBox(width: 16),
            ]),
            const Divider(height: 1),
            Expanded(
              child: ListView(children: [
                for (final k in shown)
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: sel.contains(k),
                    onChanged: (v) => set(() => v == true ? sel.add(k) : sel.remove(k)),
                    title: Text(nm[k]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${cnt[k]} kayıt${(S.gKat[k] ?? '').isEmpty ? '' : ' · ${S.gKat[k]}'}', style: const TextStyle(fontSize: 11.5)),
                    secondary: Text(tl(tot[k]!), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: amber, foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                  onPressed: () {
                    uygula();
                    Navigator.pop(x);
                  },
                  child: Text('Uygula · iş harici toplam ${tl(har)}'),
                ),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}

Future<void> karKalemSec(BuildContext c) async {
  final tot = <String, double>{}, cnt = <String, int>{}, nm = <String, String>{};
  for (final r in S.giderler) {
    if (yakitOde(r)) continue; // yakıt ödemeleri zaten mazot kayıtlarından hesaplanıyor
    if (S.isHarici(r)) continue; // iş harici giderler karlılık analizine girmez
    if ((r['kmak'] ?? '').trim().isNotEmpty) continue; // makinaya atananlar doğrudan o makinadan düşer
    final k = norm(r['kalem'] ?? '');
    final raw = (r['kalem'] ?? '').trim();
    tot[k] = (tot[k] ?? 0) + toD(r['tutar']);
    cnt[k] = (cnt[k] ?? 0) + 1;
    nm.putIfAbsent(k, () => raw.isEmpty ? '(Adsız kalem)' : raw);
  }
  final keys = tot.keys.toList()..sort((a, b) => tot[b]!.compareTo(tot[a]!));
  final sel = <String>{...(S.karDahil ?? keys.toSet())};
  var filt = '';
  await showModalBottomSheet(
    context: c,
    isScrollControlled: true,
    builder: (x) => StatefulBuilder(builder: (x, set) {
      final q = norm(filt);
      final shown = keys.where((k) => q.isEmpty || k.contains(q)).toList();
      final inc = keys.where(sel.contains).fold<double>(0.0, (a, k) => a + tot[k]!);
      return SafeArea(
        child: SizedBox(
          height: MediaQuery.of(x).size.height * .88,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 8, 0),
              child: Row(children: [
                const Expanded(child: Text('Karlılığa dahil edilecek giderler', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
                IconButton(onPressed: () => Navigator.pop(x), icon: const Icon(Icons.close)),
              ]),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text('İşaretli kalemler, işlerin tutarına göre paylaştırılıp kârdan düşülür. İşaretsiz kalemler karlılık hesabına girmez (Gider sekmesi ve Özet etkilenmez).', style: TextStyle(fontSize: 12, color: grey)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                onChanged: (v) => set(() => filt = v),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Kalem ara', isDense: true, border: OutlineInputBorder(borderRadius: BorderRadius.circular(12))),
              ),
            ),
            if (S.gKatList.isNotEmpty)
              SizedBox(
                height: 42,
                child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final cat in S.gKatList)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(cat),
                        onPressed: () {
                          final ks = keys.where((k) => S.gKat[k] == cat).toList();
                          if (ks.isEmpty) return;
                          set(() {
                            if (ks.every(sel.contains)) {
                              sel.removeAll(ks);
                            } else {
                              sel.addAll(ks);
                            }
                          });
                        },
                      ),
                    ),
                ]),
              ),
            Row(children: [
              const SizedBox(width: 8),
              TextButton(onPressed: () => set(() => sel.addAll(keys)), child: const Text('Tümünü seç')),
              TextButton(onPressed: () => set(sel.clear), child: const Text('Hiçbirini seçme')),
              const Spacer(),
              Text('${sel.where(keys.contains).length}/${keys.length}', style: const TextStyle(color: grey)),
              const SizedBox(width: 16),
            ]),
            const Divider(height: 1),
            Expanded(
              child: ListView(children: [
                for (final k in shown)
                  CheckboxListTile(
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: sel.contains(k),
                    onChanged: (v) => set(() => v == true ? sel.add(k) : sel.remove(k)),
                    title: Text(nm[k]!, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${cnt[k]} kayıt${(S.gKat[k] ?? '').isEmpty ? '' : ' · ${S.gKat[k]}'}', style: const TextStyle(fontSize: 11.5)),
                    secondary: Text(tl(tot[k]!), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: amber, foregroundColor: Colors.white, minimumSize: const Size(0, 48)),
                  onPressed: () {
                    final chosen = keys.where(sel.contains).toList();
                    if (chosen.length == keys.length) {
                      S.ayar.remove('kar_dahil');
                    } else {
                      S.ayar['kar_dahil'] = jsonEncode(chosen);
                    }
                    S.commit();
                    Navigator.pop(x);
                  },
                  child: Text('Uygula · dahil edilen ${tl(inc)}'),
                ),
              ),
            ),
          ]),
        ),
      );
    }),
  );
}

class KarlilikPage extends StatefulWidget {
  const KarlilikPage({super.key});
  @override
  State<KarlilikPage> createState() => _KarState();
}

class _KarState extends State<KarlilikPage> {
  int seg = 0;
  bool enAz = false;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([S, ayF]),
      builder: (c, _) {
        final jobs = S.byMonth(S.isler, ayF.value).where((r) => S.profit[r['id'] ?? ''] != null).toList();
        final tot = _Agg();
        final byC = <String, _Agg>{}, byM = <String, _Agg>{}, names = <String, String>{};
        for (final r in jobs) {
          final p = S.profit[r['id']]!;
          tot.add(p);
          final ck = norm(r['musteri'] ?? ''), mk = norm(r['makina'] ?? '');
          names.putIfAbsent('c$ck', () => (r['musteri'] ?? '').trim().isEmpty ? 'Belirsiz' : r['musteri']!.trim());
          names.putIfAbsent('m$mk', () => (r['makina'] ?? '').trim().isEmpty ? 'Makinasız' : r['makina']!.trim());
          (byC[ck] ??= _Agg()).add(p);
          (byM[mk] ??= _Agg()).add(p);
        }
        final ent = (seg == 1 ? byC : byM).entries.toList()..sort((a, b) => enAz ? a.value.net.compareTo(b.value.net) : b.value.net.compareTo(a.value.net));
        final jl = [...jobs]..sort((a, b) => enAz ? S.profit[a['id']]!.net.compareTo(S.profit[b['id']]!.net) : S.profit[b['id']]!.net.compareTo(S.profit[a['id']]!.net));
        final zarar = jobs.where((r) => S.profit[r['id']]!.net < 0).length;
        return Scaffold(
          appBar: AppBar(title: const Text('Kârlılık analizi'), actions: const [AyDrop()]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Gerçek net kazanç', style: TextStyle(color: grey)),
                FittedBox(fit: BoxFit.scaleDown, child: Text(tl(tot.net), style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, color: signC(tot.net)))),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [Pill('Marj %${tot.marj.toStringAsFixed(1)}', signC(tot.net) == Colors.black87 ? grey : signC(tot.net)), Pill('${jobs.length} iş', blue), if (zarar > 0) Pill('$zarar iş zararda', red)]),
                const Divider(height: 22),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [two(tl(tot.gelir), 'İş tutarı'), two(tl(tot.yakit), '– Yakıt'), two(tl(tot.bakim), '– Bakım/makina'), two(tl(tot.genel), '– Genel gider')]),
              ]),
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              title: const Text('Genel giderleri iş payına kat'),
              subtitle: const Text('Kapalıysa sadece yakıt ve bakım düşülür', style: TextStyle(fontSize: 12)),
              value: S.ayar['genel_gider'] != '0',
              onChanged: (v) {
                S.ayar['genel_gider'] = v ? '1' : '0';
                S.commit();
              },
            ),
            Builder(builder: (cc) {
              final hs = S.giderler.where((r) => S.isHarici(r)).toList();
              return Box(
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                bottom: 8,
                onTap: () => hariciKalemSec(cc),
                child: Row(children: [
                  const Icon(Icons.business_center_outlined, color: grey),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('İş harici giderler', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text(hs.isEmpty ? 'Hiçbir kalem iş harici işaretlenmedi. Dokunup seçin (ev, vergi, yatırım vb.).' : '${{...hs.map((r) => norm(r['kalem'] ?? ''))}.length} kalem · ${tl(sum(hs, (r) => toD(r['tutar'])))} · karlılığa ve net kâra dahil değil', style: const TextStyle(fontSize: 12, color: grey)),
                    ]),
                  ),
                  const Icon(Icons.chevron_right, color: grey),
                ]),
              );
            }),
            Builder(builder: (cc) {
              final atanan = S.giderler.where((r) => !yakitOde(r) && !S.isHarici(r) && (r['kmak'] ?? '').trim().isNotEmpty).toList();
              if (atanan.isEmpty) return const SizedBox();
              final byMak = <String, double>{};
              for (final r in atanan) {
                final k = (r['kmak'] ?? '').trim();
                byMak[k] = (byMak[k] ?? 0) + toD(r['tutar']);
              }
              return Box(
                color: goldBg,
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                bottom: 8,
                child: Row(children: [
                  Icon(Icons.precision_manufacturing, color: amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Makinaya atanan giderler: ${tl(sum(atanan, (r) => toD(r['tutar'])))}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text([for (final e in byMak.entries) '${e.key} ${tl(e.value)}'].join(' · '), style: const TextStyle(fontSize: 12, color: grey)),
                      const Text('Bu tutarlar, o makinanın aynı aydaki işlerine paylaştırılır. Makinanın o ay işi yoksa hesaba girmez.', style: TextStyle(fontSize: 11, color: grey)),
                    ]),
                  ),
                ]),
              );
            }),
            Builder(builder: (cc) {
              final dh = S.karDahil;
              final acik = S.ayar['genel_gider'] != '0';
              final disarda = dh == null ? 0.0 : sum(S.giderler.where((r) => !yakitOde(r) && !S.isHarici(r) && (r['kmak'] ?? '').trim().isEmpty && !dh.contains(norm(r['kalem'] ?? ''))), (r) => toD(r['tutar']));
              final adet = dh == null ? 0 : S.giderler.where((r) => !yakitOde(r) && !S.isHarici(r) && (r['kmak'] ?? '').trim().isEmpty).map((r) => norm(r['kalem'] ?? '')).toSet().where(dh.contains).length;
              return Box(
                pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                bottom: 8,
                onTap: acik ? () => karKalemSec(cc) : null,
                child: Row(children: [
                  Icon(Icons.tune, color: amber),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('Hangi gider kalemleri dahil?', style: TextStyle(fontWeight: FontWeight.w700)),
                      Text(!acik ? 'Önce "Genel giderleri iş payına kat" anahtarını açın' : (dh == null ? 'Tüm gider kalemleri dahil' : '$adet kalem seçili · hesaba katılmayan ${tl(disarda)}'), style: const TextStyle(fontSize: 12, color: grey)),
                    ]),
                  ),
                  if (acik) const Icon(Icons.chevron_right, color: grey),
                ]),
              );
            }),
            Wrap(spacing: 8, children: [
              for (final e in const [['İşler', 0], ['Müşteriler', 1], ['Makinalar', 2]]) ChoiceChip(label: Text(e[0] as String), selected: seg == e[1], onSelected: (_) => setState(() => seg = e[1] as int)),
            ]),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('En çok kazandıran'), selected: !enAz, onSelected: (_) => setState(() => enAz = false)),
              ChoiceChip(label: const Text('En az kazandıran / zarar'), selected: enAz, onSelected: (_) => setState(() => enAz = true)),
            ]),
            const SizedBox(height: 10),
            if (jobs.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Bu dönemde tutarlı iş kaydı yok', style: TextStyle(color: grey)))),
            if (seg == 0)
              for (final r in jl)
                _karRow(c, '${r['musteri'] ?? ''}', '${dshow(r['tarih'])} · ${r['makina'] ?? ''} · ${r['miktar'] ?? ''}', S.profit[r['id']]!, () => push(c, IsDetayPage(r['id'] ?? '')))
            else
              for (final e in ent)
                _karAggRow(c, seg == 1 ? names['c${e.key}']! : names['m${e.key}']!, e.value, seg == 1),
          ]),
        );
      });

  Widget _karRow(BuildContext c, String t, String sub, JobProfit p, VoidCallback onTap) => Box(
        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        bottom: 6,
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(sub, style: const TextStyle(fontSize: 12, color: grey)),
              Text('Tutar ${tl(p.gelir)} · yakıt ${tl(p.yakit)} · bakım/makina ${tl(p.bakim)} · genel ${tl(p.genel)}', style: const TextStyle(fontSize: 11, color: grey)),
            ]),
          ),
          two(tl(p.net), '%${p.marj.toStringAsFixed(0)}', ac: signC(p.net), bc: signC(p.net)),
        ]),
      );

  Widget _karAggRow(BuildContext c, String name, _Agg a, bool musteri) => Box(
        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        bottom: 6,
        onTap: musteri ? () => push(c, MusteriDetay(name)) : null,
        child: Row(children: [
          musteri ? Avatar(name) : MAvatar(name),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text('${a.n} iş · tutar ${tl(a.gelir)}', style: const TextStyle(fontSize: 12, color: grey)),
              Text('yakıt ${tl(a.yakit)} · bakım/makina ${tl(a.bakim)} · genel ${tl(a.genel)}', style: const TextStyle(fontSize: 11, color: grey)),
            ]),
          ),
          two(tl(a.net), '%${a.marj.toStringAsFixed(0)}', ac: signC(a.net), bc: signC(a.net)),
        ]),
      );
}

// ---- WhatsApp metinleri ----
String waEkstre(String name, {int maxRows = 25}) {
  final s = S.cust[norm(name)] ?? CStat(name);
  final l = S.isler.where((r) => norm(r['musteri'] ?? '') == norm(name)).toList()..sort(cmpDate);
  double hrs = 0, trips = 0;
  for (final r in l) {
    final q = r['miktar'] ?? '';
    if (q.isEmpty) continue;
    if (q.contains(':')) {
      hrs += qty(q);
    } else {
      trips += qty(q);
    }
  }
  final f = S.ayar['firma'] ?? '';
  final cal = [if (hrs > 0) hm(hrs), if (trips > 0) '${f2(trips)} sefer'].join(' + ');
  final jobs = l.where((r) => borc(r) > 0).toList(), pays = l.where((r) => borc(r) == 0 && toD(r['alinan']) > 0).toList();
  final b = StringBuffer();
  if (f.isNotEmpty) b.writeln('*$f*');
  b.writeln('📋 *Hesap özeti – $name*');
  b.writeln('Tarih: ${dshow(todayIso())}');
  b.writeln();
  b.writeln('🕒 Toplam çalışma: ${cal.isEmpty ? '-' : cal}');
  final indT = sum(l, indirimTutar);
  b.writeln('💰 Toplam tutar: ${tl(s.borc + indT)}');
  if (indT > 0) b.writeln('🏷️ İndirim: ${tl(indT)}');
  b.writeln('✅ Ödenen tutar: ${tl(s.alinan)}');
  b.writeln('⏳ Kalan tutar: *${tl(s.kalan)}*');
  if (s.oldest != null && s.kalan > 0.5) b.writeln('📅 En eski ödenmemiş iş: ${dshow(s.oldest)} (${daysSince(s.oldest)} gün)');
  if (jobs.isNotEmpty) {
    final cut = jobs.length > maxRows ? jobs.length - maxRows : 0;
    b.writeln();
    b.writeln('*İş detayı${cut > 0 ? ' (son $maxRows iş)' : ''}:*');
    for (final r in jobs.skip(cut)) {
      b.writeln('• ${dshow(r['tarih'])} ${r['makina'] ?? ''} ${r['miktar'] ?? ''} × ${f2(toD(r['ucret']))} = ${tl(borc(r))}${r['kdv'] == '1' ? ' (KDV %${f2(toD(r['kdv_oran']))} dahil)' : (kdvTutar(r) > 0 ? ' (KDV ${tl(kdvTutar(r))} dahil)' : '')}${toD(r['alinan']) > 0 ? ' (ödenen ${tl(toD(r['alinan']))})' : ''}');
    }
  }
  if (pays.isNotEmpty) {
    b.writeln();
    b.writeln('*Tahsilatlar:*');
    for (final r in pays.skip(pays.length > 10 ? pays.length - 10 : 0)) {
      b.writeln('• ${dshow(r['tarih'])} ${tl(toD(r['alinan']))}');
    }
  }
  b.writeln();
  b.write('Teşekkür ederiz.');
  return b.toString();
}

String toWa(Rep r) {
  final f = S.ayar['firma'] ?? '';
  final b = StringBuffer();
  if (f.isNotEmpty) b.writeln('*$f*');
  b.writeln('📊 *${r.title}*');
  if (r.sub.isNotEmpty) b.writeln(r.sub);
  b.writeln();
  for (final row in r.rows) {
    b.writeln('• ${[for (var i = 0; i < row.length; i++) cellText(row[i], i, r)].where((e) => e.isNotEmpty).join(' | ')}');
  }
  if (r.foot.isNotEmpty) {
    b.writeln();
    b.writeln('*${[for (var i = 0; i < r.foot.length; i++) cellText(r.foot[i], i, r)].where((e) => e.isNotEmpty).join(' | ')}*');
  }
  return b.toString();
}

// ============================ PUANTAJ (PERSONEL DEVAM TAKİBİ) ============================
Color turColor(R? t) => palette[(int.tryParse(t?['renk'] ?? '') ?? 0) % palette.length];

class PAy {
  final Map<String, int> say = {};
  double calisan = 0, odenen = 0;
}

PAy pAy(String pid, int y, int m) {
  final p = '$y-${m.toString().padLeft(2, '0')}';
  final o = PAy();
  for (final r in S.puantaj) {
    if (r['pid'] != pid || !(r['tarih'] ?? '').startsWith(p)) continue;
    final t = S.turOf(r['tur']);
    if (t == null) continue;
    final id = t['id']!;
    o.say[id] = (o.say[id] ?? 0) + 1;
    final dv = toD(t['deger']);
    o.calisan += dv;
    if (t['ucretli'] == '1') o.odenen += dv > 0 ? dv : 1;
  }
  return o;
}

void setMark(String pid, String iso, String? turId, {bool commit = true}) {
  final old = S.markOf(pid, iso);
  if (turId == null) {
    if (old != null) S.puantaj.remove(old);
  } else if (old != null) {
    old['tur'] = turId;
  } else {
    S.puantaj.add({'id': S.id(), 'pid': pid, 'tarih': iso, 'tur': turId});
  }
  if (commit) S.commit();
}

Future<void> markDetail(BuildContext c, R p, String iso) async {
  final mk = S.markOf(p['id']!, iso);
  final res = await showForm(c, '${p['ad']} · ${dshow(iso)}', const [Fld('giris', 'Geliş saati (örn. 08:00)'), Fld('cikis', 'Çıkış saati (örn. 17:30)'), Fld('not', 'Not', 'm')], mk ?? {});
  if (res == null) return;
  if (mk == null) setMark(p['id']!, iso, 'c', commit: false);
  final m2 = S.markOf(p['id']!, iso);
  if (m2 != null) {
    m2['giris'] = res['giris'] ?? '';
    m2['cikis'] = res['cikis'] ?? '';
    m2['not'] = res['not'] ?? '';
  }
  S.commit();
}

const List<Fld> personFl = [Fld('ad', 'Adı Soyadı'), Fld('gorev', 'Görevi (örn. operatör, şoför)'), Fld('tel', 'Telefon (ops.)'), Fld('ucret', 'Günlük ücret ₺ (hakediş için, ops.)', 'n')];

Future<void> personelSil(BuildContext c, R p) async {
  final ok = await showDialog<bool>(
      context: c,
      builder: (x) => AlertDialog(
            title: Text('"${p['ad'] ?? ''}" silinsin mi?'),
            content: const Text('Bu kişinin puantaj işaretleri ve avansları da silinir.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Vazgeç')),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: red), onPressed: () => Navigator.pop(x, true), child: const Text('Sil')),
            ],
          ));
  if (ok != true) return;
  final id = p['id'] ?? '';
  final idx = S.personel.indexOf(p);
  final marks = S.puantaj.where((m) => m['pid'] == id).toList();
  final avs = S.avans.where((a) => a['pid'] == id).toList();
  final msgr = ScaffoldMessenger.of(c);
  S.personel.remove(p);
  S.puantaj.removeWhere((m) => m['pid'] == id);
  S.avans.removeWhere((a) => a['pid'] == id);
  S.commit();
  msgr.showSnackBar(SnackBar(
      content: Text('"${p['ad'] ?? ''}" silindi'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
          label: 'GERİ AL',
          onPressed: () {
            S.personel.insert(idx < 0 || idx > S.personel.length ? S.personel.length : idx, p);
            S.puantaj.addAll(marks);
            S.avans.addAll(avs);
            S.commit();
          })));
}

Widget personMenu(BuildContext c, R p) => PopupMenuButton<String>(
      tooltip: 'Düzenle / sil',
      icon: const Icon(Icons.more_vert, color: grey),
      onSelected: (v) {
        if (v == 'e') {
          editRec(c, S.personel, 'personel', personFl, rec: p);
        } else {
          personelSil(c, p);
        }
      },
      itemBuilder: (_) => const [
        PopupMenuItem(value: 'e', child: Text('Düzenle')),
        PopupMenuItem(value: 's', child: Text('Sil', style: TextStyle(color: red))),
      ],
    );

Future<void> markSheet(BuildContext c, R p, String iso) {
  final cur = S.markOf(p['id']!, iso);
  final d = DateTime.parse(iso);
  return showModalBottomSheet(
      context: c,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (x) => SafeArea(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${p['ad']} · ${dshow(iso)} ${gunUzun[d.weekday - 1]}', style: Theme.of(c).textTheme.titleMedium)),
                for (final t in S.puanTur)
                  ListTile(
                    dense: true,
                    leading: CircleAvatar(radius: 15, backgroundColor: turColor(t), child: Text(t['kisa'] ?? '', style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w800))),
                    title: Text(t['ad'] ?? ''),
                    subtitle: Text('Gün değeri ${t['deger']} · ${t['ucretli'] == '1' ? 'ücretli' : 'ücretsiz'}', style: const TextStyle(fontSize: 11.5)),
                    trailing: cur?['tur'] == t['id'] ? const Icon(Icons.check_circle, color: green) : null,
                    onTap: () {
                      Navigator.pop(x);
                      setMark(p['id']!, iso, t['id']);
                    },
                  ),
                ListTile(
                    leading: const Icon(Icons.edit_note),
                    title: const Text('Geliş-çıkış saati / not ekle'),
                    onTap: () {
                      Navigator.pop(x);
                      markDetail(c, p, iso);
                    }),
                if (cur != null)
                  ListTile(
                      leading: const Icon(Icons.clear, color: red),
                      title: const Text('İşareti kaldır', style: TextStyle(color: red)),
                      onTap: () {
                        Navigator.pop(x);
                        setMark(p['id']!, iso, null);
                      }),
              ]),
            ),
          ));
}

Widget turPill(R? t) => t == null ? const Pill('İşaretlenmedi', grey) : Pill('${t['kisa']} · ${t['ad']}', turColor(t));

class PuantajTab extends StatefulWidget {
  const PuantajTab({super.key});
  @override
  State<PuantajTab> createState() => _PuanState();
}

class _PuanState extends State<PuantajTab> {
  DateTime day = DateTime.now();
  bool aylik = false, op = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final iso = dstr(day);
        final ay = aylik || op;
        return Scaffold(
          appBar: AppBar(title: const Text('Puantaj'), actions: [
            IconButton(icon: const Icon(Icons.swap_vert), tooltip: 'Personeli sırala', onPressed: () => push(c, const PersonelSiraPage())),
            IconButton(icon: const Icon(Icons.tune), tooltip: 'Gün türleri (izin, rapor…)', onPressed: () => push(c, const TurPage())),
            IconButton(
                icon: const Icon(Icons.ios_share),
                tooltip: 'Rapor (PDF / Excel)',
                onPressed: () => op
                    ? exportSheet(c, 'Operatör raporu (${aylar[day.month]} ${day.year})', (s, sel) => repOperator(day.year, day.month, sel), selLabel: 'Operatör seç', selOptions: () => opNames())
                    : exportSheet(c, 'Puantaj raporu (${aylar[day.month]} ${day.year})', (s, sel) => repPuantaj(day.year, day.month, sel), selLabel: 'Personel seç', selOptions: () => [for (final p in S.personel) p['ad'] ?? ''])),
          ]),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Wrap(spacing: 8, children: [
                ChoiceChip(label: const Text('Günlük giriş'), selected: !aylik && !op, onSelected: (_) => setState(() { aylik = false; op = false; })),
                ChoiceChip(label: const Text('Aylık özet'), selected: aylik && !op, onSelected: (_) => setState(() { aylik = true; op = false; })),
                ChoiceChip(label: const Text('Operatör saatleri'), selected: op, onSelected: (_) => setState(() { op = true; aylik = false; })),
              ]),
            ),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => day = ay ? DateTime(day.year, day.month - 1, 1) : day.subtract(const Duration(days: 1)))),
              TextButton(
                onPressed: () async {
                  final d = await showDatePicker(context: c, initialDate: day, firstDate: DateTime(2020), lastDate: DateTime(2040));
                  if (d != null) setState(() => day = d);
                },
                child: Text(ay ? '${aylar[day.month]} ${day.year}' : '${dshow(iso)} ${gunUzun[day.weekday - 1]}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
              IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => day = ay ? DateTime(day.year, day.month + 1, 1) : day.add(const Duration(days: 1)))),
            ]),
            if (!ay && S.personel.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      icon: const Icon(Icons.done_all),
                      label: const Text('İşaretlenmeyenleri "Çalıştı" yap'),
                      onPressed: () {
                        for (final p in S.personel) {
                          if (S.markOf(p['id']!, iso) == null) setMark(p['id']!, iso, 'c', commit: false);
                        }
                        S.commit();
                      },
                    ),
                  ),
                ]),
              ),
            Expanded(
              child: op
                  ? _opListe(c)
                  : (S.personel.isEmpty
                      ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Henüz personel yok. Sağ alttaki düğmeyle personel ekleyin, sonra her gün geliş-gidişlerini işaretleyin.', textAlign: TextAlign.center, style: TextStyle(color: grey))))
                      : ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 90), children: [for (final p in S.personel) aylik ? _aylikKart(c, p) : _gunKart(c, p, iso)])),
            ),
          ]),
          floatingActionButton: op
              ? null
              : FloatingActionButton(
                  onPressed: () => editRec(c, S.personel, 'personel', const [Fld('ad', 'Adı Soyadı'), Fld('gorev', 'Görevi (örn. operatör, şoför)'), Fld('tel', 'Telefon (ops.)'), Fld('ucret', 'Günlük ücret ₺ (hakediş için, ops.)', 'n')]),
                  child: const Icon(Icons.person_add),
                ),
        );
      });

  Widget _opListe(BuildContext c) {
    final l = opStats(day.year, day.month);
    if (l.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Operatör saatleri için iş eklerken "Operatör" alanını doldurun. Burada her operatörün aylık çalışma saati görünür.', textAlign: TextAlign.center, style: TextStyle(color: grey))));
    }
    return ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
      for (final e in l)
        Box(
          onTap: () => push(c, OperatorPage(e.name, day.year, day.month)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Avatar(e.name),
              const SizedBox(width: 12),
              Expanded(child: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
              two(hm(e.hrs), '${e.n} iş${e.trips > 0 ? ' · ${f2(e.trips)} sefer' : ''}'),
            ]),
            if (e.mak.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(spacing: 6, runSpacing: 4, children: [for (final m in e.mak.entries) Pill('${m.key}: ${hm(m.value)}', mColor(m.key))]),
            ],
          ]),
        ),
    ]);
  }

  Widget _gunKart(BuildContext c, R p, String iso) {
    final mk = S.markOf(p['id']!, iso);
    final t = S.turOf(mk?['tur']);
    final saat = [if ((mk?['giris'] ?? '').isNotEmpty) 'Geliş ${mk!['giris']}', if ((mk?['cikis'] ?? '').isNotEmpty) 'Çıkış ${mk!['cikis']}', if ((mk?['not'] ?? '').isNotEmpty) mk!['not']!].join(' · ');
    return Box(
      onTap: () => markSheet(c, p, iso),
      child: Row(children: [
        Avatar(p['ad'] ?? ''),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p['ad'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            if ((p['gorev'] ?? '').isNotEmpty) Text(p['gorev']!, style: const TextStyle(fontSize: 12, color: grey)),
            if (saat.isNotEmpty) Text(saat, style: const TextStyle(fontSize: 12, color: grey)),
          ]),
        ),
        turPill(t),
        personMenu(c, p),
      ]),
    );
  }

  Widget _aylikKart(BuildContext c, R p) {
    final a = pAy(p['id']!, day.year, day.month);
    final uc = toD(p['ucret']);
    return Box(
      onTap: () => push(c, PersonPage(p['id']!, day.year, day.month)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Avatar(p['ad'] ?? ''),
          const SizedBox(width: 12),
          Expanded(child: Text(p['ad'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
          two('${f2(a.calisan)} gün', uc > 0 ? 'hakediş ${tl(a.odenen * uc)}' : 'çalışılan'),
          personMenu(c, p),
        ]),
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final t in S.puanTur)
            if ((a.say[t['id']] ?? 0) > 0) Pill('${t['kisa']} ${a.say[t['id']]}', turColor(t)),
          if (a.say.isEmpty) const Text('Bu ay işaret yok', style: TextStyle(fontSize: 12, color: grey)),
        ]),
      ]),
    );
  }
}

class PersonPage extends StatefulWidget {
  final String pid;
  final int y, m;
  const PersonPage(this.pid, this.y, this.m, {super.key});
  @override
  State<PersonPage> createState() => _PersonState();
}

class _PersonState extends State<PersonPage> {
  late DateTime ay = DateTime(widget.y, widget.m, 1);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final p = S.personel.firstWhere((x) => x['id'] == widget.pid, orElse: () => <String, String>{});
        if (p.isEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (c.mounted) Navigator.maybePop(c);
          });
          return const Scaffold();
        }
        final a = pAy(widget.pid, ay.year, ay.month);
        final uc = toD(p['ucret']);
        final oh = opStats(ay.year, ay.month).where((e) => norm(e.name) == norm(p['ad'] ?? '')).fold<double>(0.0, (x, e) => x + e.hrs);
        final apre = '${ay.year}-${ay.month.toString().padLeft(2, '0')}';
        final avl = S.avans.where((x) => x['pid'] == widget.pid && (x['tarih'] ?? '').startsWith(apre)).toList()..sort(cmpDate);
        final avT = sum(avl, (r) => toD(r['tutar']));
        final n = DateTime(ay.year, ay.month + 1, 0).day, lead = ay.weekday - 1;
        final cells = <Widget>[
          for (final g in gunAd) Center(child: Text(g, style: const TextStyle(fontSize: 11, color: grey, fontWeight: FontWeight.w700))),
          for (var i = 0; i < lead; i++) const SizedBox(),
          for (var d = 1; d <= n; d++) _gun(c, p, d),
        ];
        return Scaffold(
          appBar: AppBar(title: Text(p['ad'] ?? '', overflow: TextOverflow.ellipsis), actions: [
            IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Düzenle', onPressed: () => editRec(c, S.personel, 'personel', personFl, rec: p)),
            IconButton(icon: const Icon(Icons.delete_outline, color: Colors.white), tooltip: 'Sil', onPressed: () => personelSil(c, p)),
            IconButton(icon: const Icon(Icons.ios_share), onPressed: () => exportSheet(c, 'Puantaj - ${p['ad']}', (s, sel) => repPuantaj(ay.year, ay.month, p['ad']))),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => ay = DateTime(ay.year, ay.month - 1, 1))),
              Text('${aylar[ay.month]} ${ay.year}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => ay = DateTime(ay.year, ay.month + 1, 1))),
            ]),
            Box(
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [two('${f2(a.calisan)}', 'Çalışılan gün'), two('${f2(a.odenen)}', 'Ücretli gün'), if (uc > 0) two(tl(a.odenen * uc), 'Hakediş', ac: green), if (oh > 0) two(hm(oh), 'Operatör saati')]),
                const SizedBox(height: 8),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final t in S.puanTur)
                    if ((a.say[t['id']] ?? 0) > 0) Pill('${t['ad']} ${a.say[t['id']]}', turColor(t)),
                ]),
              ]),
            ),
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  const Icon(Icons.payments_outlined, size: 18),
                  const SizedBox(width: 6),
                  Expanded(child: Text('Avans (${tl(avT)})', style: const TextStyle(fontWeight: FontWeight.w700))),
                  TextButton.icon(icon: const Icon(Icons.add), label: const Text('Avans ekle'), onPressed: () => editRec(c, S.avans, 'avans', avansFl(), defaults: {'pid': widget.pid})),
                ]),
                if (uc > 0) Text('Hakediş ${tl(a.odenen * uc)} – avans ${tl(avT)} = ödenecek ${tl(a.odenen * uc - avT)}', style: const TextStyle(fontWeight: FontWeight.w700, color: green)),
                for (final x in avl)
                  ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${dshow(x['tarih'])} · ${tl(toD(x['tutar']))}'), subtitle: (x['not'] ?? '').isEmpty ? null : Text(x['not']!), onTap: () => editRec(c, S.avans, 'avans', avansFl(), rec: x)),
              ]),
            ),
            GridView.count(crossAxisCount: 7, shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), childAspectRatio: .85, children: cells),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final t in S.puanTur) Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 6, backgroundColor: turColor(t)), const SizedBox(width: 4), Text('${t['kisa']} ${t['ad']}', style: const TextStyle(fontSize: 11.5))]),
            ]),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.weekend),
              label: const Text('Ayın pazar günlerini "Hafta tatili" yap'),
              onPressed: () {
                for (var d = 1; d <= n; d++) {
                  final dt = DateTime(ay.year, ay.month, d);
                  final iso = dstr(dt);
                  if (dt.weekday == 7 && S.markOf(widget.pid, iso) == null) setMark(widget.pid, iso, 't', commit: false);
                }
                S.commit();
              },
            ),
          ]),
        );
      });

  Widget _gun(BuildContext c, R p, int d) {
    final iso = dstr(DateTime(ay.year, ay.month, d));
    final mk = S.markOf(p['id']!, iso);
    final t = S.turOf(mk?['tur']);
    final col = t == null ? null : turColor(t);
    return InkWell(
      onTap: () => markSheet(c, p, iso),
      child: Container(
        margin: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: col?.withAlpha(45) ?? cardC(c), border: Border.all(color: col ?? lineC(c)), borderRadius: BorderRadius.circular(10)),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Text('$d', style: const TextStyle(fontSize: 11, color: grey)),
          Text(t?['kisa'] ?? '', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: col)),
        ]),
      ),
    );
  }
}

class TurPage extends StatelessWidget {
  const TurPage({super.key});

  List<Fld> get _fl => const [
        Fld('ad', 'Tür adı (örn. Düğün izni, Askerlik)'),
        Fld('kisa', 'Kısa kod (1-2 harf)'),
        Fld('deger', 'Çalışılmış gün değeri (1 = tam gün, 0,5 = yarım, 0 = çalışılmadı)', 'n'),
        Fld('ucretli', 'Gün ücreti ödenir mi?', 's', ['1=Evet, ücretli', '0=Hayır, ücretsiz']),
      ];

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) => Scaffold(
            appBar: AppBar(title: const Text('Puantaj gün türleri')),
            body: ListView(padding: const EdgeInsets.all(12), children: [
              const Padding(padding: EdgeInsets.fromLTRB(4, 0, 4, 10), child: Text('İzin, rapor, hastane gibi türleri buradan düzenler, kendi türlerinizi ekleyebilirsiniz. Renk için daireye dokunun.', style: TextStyle(color: grey, fontSize: 12.5))),
              for (final t in S.puanTur)
                Box(
                  pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  bottom: 8,
                  child: Row(children: [
                    GestureDetector(
                      onTap: () async {
                        final i = await pickColor(c, int.tryParse(t['renk'] ?? '') ?? 0);
                        if (i != null) {
                          t['renk'] = '$i';
                          S.commit();
                        }
                      },
                      child: CircleAvatar(radius: 17, backgroundColor: turColor(t), child: Text(t['kisa'] ?? '', style: const TextStyle(fontSize: 12, color: Colors.white, fontWeight: FontWeight.w800))),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t['ad'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('Gün değeri ${t['deger']} · ${t['ucretli'] == '1' ? 'ücretli' : 'ücretsiz'}', style: const TextStyle(fontSize: 12, color: grey)),
                      ]),
                    ),
                    IconButton(
                        icon: const Icon(Icons.edit, size: 20),
                        onPressed: () async {
                          final r = await showForm(c, 'Türü düzenle', _fl, t);
                          if (r == null) return;
                          t.addAll(r);
                          S.commit();
                        }),
                    IconButton(
                        icon: const Icon(Icons.delete_outline, size: 20, color: red),
                        onPressed: () {
                          if (S.puantaj.any((m) => m['tur'] == t['id'])) {
                            msg(c, 'Bu türle işaretlenmiş günler var, silinemez. İsterseniz adını değiştirin.');
                            return;
                          }
                          S.puanTur.remove(t);
                          S.commit();
                        }),
                  ]),
                ),
            ]),
            floatingActionButton: FloatingActionButton.extended(
              icon: const Icon(Icons.add),
              label: const Text('Yeni tür'),
              onPressed: () async {
                final r = await showForm(c, 'Yeni gün türü', _fl, {'deger': '0', 'ucretli': '1'});
                if (r == null || (r['ad'] ?? '').isEmpty) return;
                if (!c.mounted) return;
                final i = await pickColor(c, S.puanTur.length % palette.length);
                final ad = r['ad']!;
                S.puanTur.add({
                  'id': 'u${DateTime.now().microsecondsSinceEpoch}',
                  'ad': ad,
                  'kisa': (r['kisa'] ?? '').isEmpty ? ad.substring(0, 1).toUpperCase() : r['kisa']!,
                  'renk': '${i ?? S.puanTur.length % palette.length}',
                  'deger': (r['deger'] ?? '').isEmpty ? '0' : r['deger']!,
                  'ucretli': r['ucretli'] ?? '1',
                });
                S.commit();
              },
            ),
          ));
}

Rep repPuantaj(int y, int m, [String? sel]) {
  final turler = S.puanTur;
  if (sel != null) {
    final p = S.personel.firstWhere((x) => norm(x['ad'] ?? '') == norm(sel), orElse: () => <String, String>{});
    final n = DateTime(y, m + 1, 0).day;
    final rows = <List<Object>>[];
    for (var d = 1; d <= n; d++) {
      final iso = dstr(DateTime(y, m, d));
      final mk = p.isEmpty ? null : S.markOf(p['id']!, iso);
      final t = S.turOf(mk?['tur']);
      rows.add([dshow(iso), gunAd[DateTime(y, m, d).weekday - 1], t?['ad'] ?? '-', mk?['giris'] ?? '', mk?['cikis'] ?? '', mk?['not'] ?? '']);
    }
    final a = p.isEmpty ? PAy() : pAy(p['id']!, y, m);
    final uc = toD(p['ucret']);
    return Rep('Puantaj - $sel', ['Tarih', 'Gün', 'Durum', 'Geliş', 'Çıkış', 'Not'], rows,
        sub: '${aylar[m]} $y · Çalışılan: ${f2(a.calisan)} gün · Ücretli gün: ${f2(a.odenen)}${uc > 0 ? ' · Hakediş: ${tl(a.odenen * uc, 'TL')}' : ''}');
  }
  final head = ['Personel', for (final t in turler) t['ad'] ?? '', 'Çalışılan gün', 'Hakediş', 'Avans', 'Net ödenecek'];
  final rows = <List<Object>>[];
  double top = 0, hak = 0, avt = 0;
  final apre = '$y-${m.toString().padLeft(2, '0')}';
  for (final p in S.personel) {
    final a = pAy(p['id']!, y, m);
    final h = a.odenen * toD(p['ucret']);
    final av = sum(S.avans.where((x) => x['pid'] == p['id'] && (x['tarih'] ?? '').startsWith(apre)), (r) => toD(r['tutar']));
    top += a.calisan;
    hak += h;
    avt += av;
    rows.add([p['ad'] ?? '', for (final t in turler) a.say[t['id']] ?? 0, a.calisan, h, av, h - av]);
  }
  return Rep('Puantaj Raporu', head, rows, sub: '${aylar[m]} $y · ${S.personel.length} personel', foot: ['TOPLAM', for (final t in turler) '', top, hak, avt, hak - avt], money: {head.length - 3, head.length - 2, head.length - 1});
}

// ============================ BENZER İSİM UYARISI ============================
int lev(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0);
    cur[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      final x = cur[j - 1] + 1, y = prev[j] + 1, z = prev[j - 1] + cost;
      cur[j] = x < y ? (x < z ? x : z) : (y < z ? y : z);
    }
    prev = cur;
  }
  return prev[b.length];
}

String _sortTok(String s) => (s.split(' ')..sort()).join(' ');

// Yazılana benzeyen kayıtlı isimleri bulur: başlangıç harfleri (Ah → Ahmet Öztürk), yazım hatası (Ahmt → Ahmet), kelime sırası
List<String> similar(String v, List<String> opts, {int max = 4}) {
  final q = norm(v);
  if (q.length < 2) return [];
  if (opts.any((o) => norm(o) == q)) return [];
  final scored = <MapEntry<String, int>>[];
  final seen = <String>{};
  for (final o in opts) {
    final n = norm(o);
    if (n.isEmpty || !seen.add(n)) continue;
    var sc = 99;
    final lim = q.length >= 6 ? 2 : (q.length >= 3 ? 1 : 0);
    if (n.startsWith(q) || n.split(' ').any((w) => w.startsWith(q))) {
      sc = 0;
    } else {
      final d = lev(n, q);
      if (d <= lim) {
        sc = d;
      } else {
        final d2 = lev(_sortTok(n), _sortTok(q));
        if (d2 <= lim) sc = d2;
      }
    }
    if (sc < 99) scored.add(MapEntry(o, sc));
  }
  scored.sort((a, b) => a.value != b.value ? a.value.compareTo(b.value) : a.key.length.compareTo(b.key.length));
  return scored.take(max).map((e) => e.key).toList();
}

// Kaydederken: benzer kayıt varsa "bunu mu demek istediniz?" diye sorar. null = vazgeç
Future<String?> confirmSimilar(BuildContext c, String v, List<String> opts, String what) async {
  final sg = similar(v, opts);
  if (sg.isEmpty) return v;
  final r = await showDialog<String>(
      context: c,
      builder: (x) => SimpleDialog(
            title: Text('$what: "$v" kayıtlı değil'),
            children: [
              const Padding(padding: EdgeInsets.fromLTRB(24, 0, 24, 8), child: Text('Şunlardan birini mi demek istediniz?')),
              for (final o in sg)
                SimpleDialogOption(
                  onPressed: () => Navigator.pop(x, o),
                  child: Row(children: [const Icon(Icons.check_circle_outline, color: green), const SizedBox(width: 8), Expanded(child: Text(o, style: const TextStyle(fontWeight: FontWeight.w700)))]),
                ),
              SimpleDialogOption(
                onPressed: () => Navigator.pop(x, ''),
                child: Row(children: [const Icon(Icons.add_circle_outline, color: blue), const SizedBox(width: 8), Expanded(child: Text('Hayır, yeni olarak ekle: "$v"'))]),
              ),
              SimpleDialogOption(onPressed: () => Navigator.pop(x), child: const Text('Vazgeç, düzelteyim', style: TextStyle(color: grey))),
            ],
          ));
  if (r == null) return null;
  return r.isEmpty ? v : r;
}

// ============================ KATEGORİ ADINA TAHSİLAT ============================
Future<void> katTahsilat(BuildContext c, String cat) async {
  final list = S.cust.values.where((s) => S.mCat(s.name) == cat && s.kalan > 0.5).toList();
  final tot = list.fold<double>(0.0, (a, s) => a + s.kalan);
  if (list.isEmpty) {
    msg(c, 'Bu kategoride borçlu müşteri yok.');
    return;
  }
  final res = await showForm(c, '$cat adına tahsilat (toplam borç ${tl(tot)})', const [Fld('tarih', 'Tarih', 'd'), Fld('alinan', 'Alınan tutar (₺)', 'n'), Fld('aciklama', 'Açıklama', 'm')], {'aciklama': 'Kategori tahsilatı: $cat'});
  if (res == null) return;
  final amt = toD(res['alinan']);
  if (amt <= 0) {
    if (c.mounted) msg(c, 'Tutar girilmedi.');
    return;
  }
  if (amt > tot + 0.5) {
    if (c.mounted) msg(c, 'Tutar kategorinin toplam borcunu (${tl(tot)}) aşıyor.');
    return;
  }
  // En eski ödenmemiş işten başlayarak dağıt (FIFO): önce her müşterinin ödenmemiş iş kalemlerini çıkar
  final chunks = <({String tarih, CStat s, double tutar})>[];
  for (final s in list) {
    final jobs = S.isler.where((r) => norm(r['musteri'] ?? '') == norm(s.name) && borc(r) > 0).toList()..sort(cmpDate);
    var rem = s.alinan;
    for (final r in jobs) {
      final b = borc(r);
      if (rem >= b - 0.005) {
        rem -= b;
        continue;
      }
      chunks.add((tarih: r['tarih'] ?? '', s: s, tutar: b - rem));
      rem = 0;
    }
  }
  chunks.sort((a, b) {
    final d = a.tarih.compareTo(b.tarih);
    return d != 0 ? d : a.s.name.compareTo(b.s.name);
  });
  final partMap = <CStat, double>{};
  final firstDate = <CStat, String>{};
  var left = amt;
  for (final ch in chunks) {
    if (left <= 0.004) break;
    final take = left < ch.tutar ? left : ch.tutar;
    partMap[ch.s] = (partMap[ch.s] ?? 0) + take;
    firstDate.putIfAbsent(ch.s, () => ch.tarih);
    left -= take;
  }
  final parts = <MapEntry<CStat, double>>[
    for (final e in partMap.entries)
      if (double.parse(e.value.toStringAsFixed(2)) > 0) MapEntry(e.key, double.parse(e.value.toStringAsFixed(2)))
  ];
  if (!c.mounted) return;
  final ok = await showDialog<bool>(
      context: c,
      builder: (x) => AlertDialog(
            title: Text('${tl(amt)} şöyle dağıtılacak'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(shrinkWrap: true, children: [
                const Text('En eski ödenmemiş işten başlayarak dağıtılır:', style: TextStyle(color: grey, fontSize: 12.5)),
                const SizedBox(height: 6),
                for (final p in parts)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [Expanded(child: Text((firstDate[p.key] ?? '').isEmpty ? p.key.name : '${p.key.name} (${dshow(firstDate[p.key])} işinden)')), Text(tl(p.value), style: const TextStyle(fontWeight: FontWeight.w700))]),
                  ),
              ]),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Vazgeç')),
              FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Onayla')),
            ],
          ));
  if (ok != true) return;
  for (final p in parts) {
    S.isler.add({'id': S.id(), 'musteri': p.key.name, 'tarih': (res['tarih'] ?? '').isEmpty ? todayIso() : res['tarih']!, 'alinan': f2(p.value), 'aciklama': '${res['aciklama'] ?? 'Kategori tahsilatı'} (toplam ${tl(amt)})'});
  }
  S.commit();
  if (c.mounted) msg(c, '${parts.length} müşteriye tahsilat işlendi.');
}

// ============================ OPERATÖR ============================
class OpStat {
  final String name;
  double hrs = 0, trips = 0, gelir = 0;
  int n = 0;
  final Map<String, double> mak = {};
  OpStat(this.name);
}

List<String> opNames() => ({...S.personel.map((p) => (p['ad'] ?? '').trim()), ...S.isler.map((r) => (r['operator'] ?? '').trim())}.where((e) => e.isNotEmpty).toList());

List<OpStat> opStats(int y, int m) {
  final p = '$y-${m.toString().padLeft(2, '0')}';
  final map = <String, OpStat>{};
  for (final r in S.isler) {
    final o = (r['operator'] ?? '').trim();
    if (o.isEmpty || !(r['tarih'] ?? '').startsWith(p)) continue;
    final st = map.putIfAbsent(norm(o), () => OpStat(o));
    final q = r['miktar'] ?? '';
    if (q.contains(':')) {
      st.hrs += qty(q);
      final mk = (r['makina'] ?? '-').trim();
      st.mak[mk] = (st.mak[mk] ?? 0) + qty(q);
    } else {
      st.trips += qty(q);
    }
    st.gelir += borc(r);
    st.n++;
  }
  for (final pr in S.personel) {
    final a = (pr['ad'] ?? '').trim();
    if (a.isNotEmpty) map.putIfAbsent(norm(a), () => OpStat(a));
  }
  return map.values.toList()..sort((a, b) => b.hrs.compareTo(a.hrs));
}

Rep repOperator(int y, int m, [String? sel]) {
  final p = '$y-${m.toString().padLeft(2, '0')}';
  final all = opStats(y, m).where((e) => sel == null || norm(e.name) == norm(sel)).toList();
  final jobs = S.isler.where((r) {
    final o = (r['operator'] ?? '').trim();
    return o.isNotEmpty && (r['tarih'] ?? '').startsWith(p) && (sel == null || norm(o) == norm(sel));
  }).toList()
    ..sort((a, b) {
      final c = norm(a['operator'] ?? '').compareTo(norm(b['operator'] ?? ''));
      return c != 0 ? c : cmpDate(a, b);
    });
  return Rep(
    sel == null ? 'Operatör Raporu' : 'Operatör - $sel',
    ['Operatör', 'İş', 'Çalışma saati', 'Sefer', 'İş tutarı'],
    [for (final e in all) [e.name, e.n, hm(e.hrs), e.trips, e.gelir]],
    sub: '${aylar[m]} $y · aylık çalışma saatleri',
    foot: ['TOPLAM', all.fold<int>(0, (a, e) => a + e.n), hm(all.fold<double>(0.0, (a, e) => a + e.hrs)), all.fold<double>(0.0, (a, e) => a + e.trips), all.fold<double>(0.0, (a, e) => a + e.gelir)],
    money: {4},
    extra: [
      Rep('Is detayi', ['Operatör', 'Tarih', 'Makina', 'Müşteri', 'Miktar', 'Tutar'], [for (final r in jobs) [r['operator'] ?? '', dshow(r['tarih']), r['makina'] ?? '', r['musteri'] ?? '', r['miktar'] ?? '', borc(r)]], sub: 'Operatörün yaptığı işler', money: {5}),
    ],
  );
}

class OperatorPage extends StatefulWidget {
  final String name;
  final int y, m;
  const OperatorPage(this.name, this.y, this.m, {super.key});
  @override
  State<OperatorPage> createState() => _OpState();
}

class _OpState extends State<OperatorPage> {
  late DateTime ay = DateTime(widget.y, widget.m, 1);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final pre = '${ay.year}-${ay.month.toString().padLeft(2, '0')}';
        final st = opStats(ay.year, ay.month).firstWhere((e) => norm(e.name) == norm(widget.name), orElse: () => OpStat(widget.name));
        final jobs = S.isler.where((r) => norm(r['operator'] ?? '') == norm(widget.name) && (r['tarih'] ?? '').startsWith(pre)).toList()..sort((a, b) => cmpDate(b, a));
        return Scaffold(
          appBar: AppBar(title: Text(widget.name, overflow: TextOverflow.ellipsis), actions: [
            IconButton(icon: const Icon(Icons.ios_share), tooltip: 'Rapor', onPressed: () => exportSheet(c, 'Operatör - ${widget.name}', (a, b) => repOperator(ay.year, ay.month, widget.name))),
          ]),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => ay = DateTime(ay.year, ay.month - 1, 1))),
              Text('${aylar[ay.month]} ${ay.year}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => ay = DateTime(ay.year, ay.month + 1, 1))),
            ]),
            Box(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Aylık çalışma saati', style: TextStyle(color: grey)),
                Text(hm(st.hrs), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [two('${st.n}', 'iş'), two(f2(st.trips), 'sefer'), two(tl(st.gelir), 'iş tutarı')]),
                if (st.mak.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(spacing: 6, runSpacing: 4, children: [for (final e in st.mak.entries) Pill('${e.key}: ${hm(e.value)}', blue)]),
                ],
              ]),
            ),
            if (jobs.isEmpty) const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('Bu ay bu operatörle işlenmiş iş yok', style: TextStyle(color: grey)))),
            for (final r in jobs) jobRec(c, r),
          ]),
        );
      });
}

// ============================ YENİ ÖZELLİKLER (v10) ============================
int gunKala(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  if (d == null) return 9999;
  final n = DateTime.now();
  return DateTime(d.year, d.month, d.day).difference(DateTime(n.year, n.month, n.day)).inDays;
}

String isEk(R r) {
  final l = <String>[
    if ((r['santiye'] ?? '').isNotEmpty) '📍 ${r['santiye']}',
    if ((r['irsaliye'] ?? '').isNotEmpty) '🧾 İrsaliye ${r['irsaliye']}',
  ];
  return l.isEmpty ? '' : '\n${l.join(' · ')}';
}

// ---------------- PIN kilidi ----------------
class LockGate extends StatefulWidget {
  final Widget child;
  const LockGate({super.key, required this.child});
  @override
  State<LockGate> createState() => _LockState();
}

class _LockState extends State<LockGate> with WidgetsBindingObserver {
  bool locked = true;
  DateTime? bg;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState st) {
    if (st == AppLifecycleState.paused) bg = DateTime.now();
    if (st == AppLifecycleState.resumed && bg != null) {
      if (S.pin.isNotEmpty && DateTime.now().difference(bg!).inSeconds > 60) setState(() => locked = true);
      bg = null;
    }
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [
        widget.child,
        if (S.pin.isNotEmpty && locked) Positioned.fill(child: PinScreen(onOk: () => setState(() => locked = false))),
      ]);
}

class PinScreen extends StatefulWidget {
  final VoidCallback onOk;
  const PinScreen({super.key, required this.onOk});
  @override
  State<PinScreen> createState() => _PinState();
}

class _PinState extends State<PinScreen> {
  String e = '';
  String? err;
  bool kurtar = false;

  bool get bioOn => Nat.full && S.ayar['bio'] == '1';

  @override
  void initState() {
    super.initState();
    if (bioOn) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  Future<void> _bio() async {
    if (!bioOn || kurtar) return;
    final ok = await Nat.bioAuth('Uygulamayı açmak için parmak izinizi okutun');
    if (ok && mounted) widget.onOk();
  }

  void _tap(String d) {
    final need = kurtar ? 8 : S.pin.length;
    if (e.length >= need) return;
    setState(() {
      e += d;
      err = null;
    });
    if (e.length == need) {
      if (kurtar) {
        if (e == (S.ayar['pin_kod'] ?? '#')) {
          S.ayar.remove('pin');
          S.ayar.remove('pin_kod');
          S.commit();
          widget.onOk();
          return;
        }
      } else if (e == S.pin) {
        widget.onOk();
        return;
      }
      HapticFeedback.heavyImpact();
      setState(() {
        e = '';
        err = kurtar ? 'Kod yanlış' : 'Yanlış PIN';
      });
    }
  }

  Widget _key(String k) => SizedBox(
        width: 88,
        height: 68,
        child: k.isEmpty
            ? null
            : InkWell(
                customBorder: const CircleBorder(),
                onTap: () {
                  if (k == '<') {
                    if (e.isNotEmpty) setState(() => e = e.substring(0, e.length - 1));
                  } else {
                    _tap(k);
                  }
                },
                child: Center(child: Text(k == '<' ? '⌫' : k, style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w500))),
              ),
      );

  @override
  Widget build(BuildContext context) {
    final need = kurtar ? 8 : S.pin.length;
    return Scaffold(
      backgroundColor: navy,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.asset('assets/logo.png', width: 130)),
              const SizedBox(height: 18),
              Text(kurtar ? 'Kurtarma kodunu girin (8 hane)' : 'PIN girin', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
              const SizedBox(height: 14),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var i = 0; i < need; i++) Container(margin: const EdgeInsets.all(5), width: 13, height: 13, decoration: BoxDecoration(shape: BoxShape.circle, color: i < e.length ? amber : Colors.white24)),
              ]),
              SizedBox(height: 26, child: err == null ? null : Center(child: Text(err!, style: const TextStyle(color: Colors.redAccent)))),
              for (final row in const [['1', '2', '3'], ['4', '5', '6'], ['7', '8', '9'], ['', '0', '<']]) Row(mainAxisAlignment: MainAxisAlignment.center, mainAxisSize: MainAxisSize.min, children: [for (final k in row) _key(k)]),
              if (bioOn && !kurtar) IconButton(icon: Icon(Icons.fingerprint, color: amber, size: 44), onPressed: _bio),
              TextButton(
                onPressed: () => setState(() {
                  kurtar = !kurtar;
                  e = '';
                  err = null;
                }),
                child: Text(kurtar ? 'PIN ekranına dön' : 'PIN\'i unuttum', style: const TextStyle(color: Colors.white70)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ============================ EXCEL (.xlsx) İÇE AKTARMA ============================
// Programın Excel düzenini okur: soldan sağa işler | giderler | mazot, aylar alt alta.
// Ek paket gerekmez (zip + xml elle okunur).
class ExcelVeri {
  final List<R> isler = [], giderler = [], mazot = [];
  final List<String> notlar = [];
}

class _XCell {
  final Object? v; // String veya double
  final int st; // biçim (stil) no
  _XCell(this.v, this.st);
}

String _xUnesc(String s) => s
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1) == 'x' ? 16 : 10)))
    .replaceAll('&amp;', '&');

String? _xAttr(String attrs, String name) => RegExp('(?:^|\\s)$name="([^"]*)"').firstMatch(attrs)?.group(1);

Map<String, Uint8List> _xUnzip(Uint8List b) {
  final bd = ByteData.sublistView(b);
  var eocd = -1;
  for (var i = b.length - 22; i >= 0 && i >= b.length - 70000; i--) {
    if (bd.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('Bu bir Excel (.xlsx) dosyası değil');
  final n = bd.getUint16(eocd + 10, Endian.little);
  var p = bd.getUint32(eocd + 16, Endian.little);
  final out = <String, Uint8List>{};
  for (var k = 0; k < n; k++) {
    if (p + 46 > b.length || bd.getUint32(p, Endian.little) != 0x02014b50) break;
    final method = bd.getUint16(p + 10, Endian.little);
    final csize = bd.getUint32(p + 20, Endian.little);
    final nlen = bd.getUint16(p + 28, Endian.little), elen = bd.getUint16(p + 30, Endian.little), clen = bd.getUint16(p + 32, Endian.little);
    final lho = bd.getUint32(p + 42, Endian.little);
    final name = utf8.decode(b.sublist(p + 46, p + 46 + nlen));
    p += 46 + nlen + elen + clen;
    if (!(name == 'xl/workbook.xml' || name == 'xl/_rels/workbook.xml.rels' || name == 'xl/sharedStrings.xml' || name == 'xl/styles.xml' || (name.startsWith('xl/worksheets/') && name.endsWith('.xml')))) continue;
    final ln = bd.getUint16(lho + 26, Endian.little), le = bd.getUint16(lho + 28, Endian.little);
    final start = lho + 30 + ln + le;
    final data = Uint8List.sublistView(b, start, start + csize);
    out[name] = method == 0 ? Uint8List.fromList(data) : inflateRaw(data);
  }
  return out;
}

List<String> _xShared(String xml) {
  final out = <String>[];
  final x = xml.replaceAll(RegExp(r'<si\s*/>'), '<si></si>');
  for (final m in RegExp(r'<si\b[^>]*>(.*?)</si>', dotAll: true).allMatches(x)) {
    final s = m.group(1)!.replaceAll(RegExp(r'<rPh\b.*?</rPh>', dotAll: true), '');
    final sb = StringBuffer();
    for (final t in RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true).allMatches(s)) {
      sb.write(t.group(1));
    }
    out.add(_xUnesc(sb.toString()));
  }
  return out;
}

// Saat biçimli (h:mm) hücre stillerinin numaraları
Set<int> _xTimeStyles(String xml) {
  final custom = <int, String>{};
  for (final m in RegExp(r'<numFmt\b([^>]*)>').allMatches(xml)) {
    final id = int.tryParse(_xAttr(m.group(1)!, 'numFmtId') ?? '');
    final code = _xAttr(m.group(1)!, 'formatCode');
    if (id != null && code != null) custom[id] = _xUnesc(code);
  }
  bool isTime(int id) {
    if ([18, 19, 20, 21, 45, 46, 47].contains(id)) return true;
    final c0 = custom[id];
    if (c0 == null) return false;
    final c = c0.toLowerCase().replaceAll(RegExp(r'"[^"]*"'), '').replaceAll(RegExp(r'\[(?!h\]|m\]|s\])[^\]]*\]'), '');
    return c.contains('h') && !c.contains('d') && !c.contains('y');
  }

  final out = <int>{};
  final block = RegExp(r'<cellXfs\b[^>]*>(.*?)</cellXfs>', dotAll: true).firstMatch(xml)?.group(1) ?? '';
  var i = 0;
  for (final m in RegExp(r'<xf\b([^>]*)>').allMatches(block)) {
    final id = int.tryParse(_xAttr(m.group(1)!, 'numFmtId') ?? '') ?? 0;
    if (isTime(id)) out.add(i);
    i++;
  }
  return out;
}

int _xCol(String letters) {
  var n = 0;
  for (final u in letters.codeUnits) {
    n = n * 26 + (u - 64);
  }
  return n;
}

String _xSaat(double v) {
  final m = (v * 1440).round();
  return '${m ~/ 60}:${(m % 60).toString().padLeft(2, '0')}';
}

ExcelVeri excelOku(Uint8List bytes) {
  final z = _xUnzip(bytes);
  String xml(String n) => z[n] == null ? '' : utf8.decode(z[n]!);
  // gizli olmayan tüm sayfaları bul (her yıl ayrı sayfa olabilir)
  final paths = <String>[];
  final wb = xml('xl/workbook.xml'), rels = xml('xl/_rels/workbook.xml.rels');
  for (final m in RegExp(r'<sheet\b([^>]*)>').allMatches(wb)) {
    if ((_xAttr(m.group(1)!, 'state') ?? '') == 'hidden') continue;
    final rid = _xAttr(m.group(1)!, 'r:id');
    for (final r in RegExp(r'<Relationship\b([^>]*)>').allMatches(rels)) {
      if (_xAttr(r.group(1)!, 'Id') == rid) {
        final t = _xAttr(r.group(1)!, 'Target') ?? '';
        final p = t.startsWith('/') ? t.substring(1) : 'xl/$t';
        if (z[p] != null && !paths.contains(p)) paths.add(p);
      }
    }
  }
  if (paths.isEmpty) {
    paths.addAll(z.keys.where((k) => k.startsWith('xl/worksheets/sheet')).toList()..sort());
  }
  if (paths.isEmpty) throw const FormatException('Excelde sayfa bulunamadı');
  final shared = _xShared(xml('xl/sharedStrings.xml'));
  final timeSt = _xTimeStyles(xml('xl/styles.xml'));

  final d = ExcelVeri();
  var baseId = DateTime.now().microsecondsSinceEpoch;
  String nid() => 'x${baseId++}';
  var duzeltilen = 0;
  for (final sheetPath in paths) {
  // hücreleri oku
  final rows = <int, Map<int, _XCell>>{};
  final sheet = xml(sheetPath);
  for (final m in RegExp(r'<c\b([^>]*?)(?:/>|>(.*?)</c>)', dotAll: true).allMatches(sheet)) {
    final at = m.group(1)!;
    final body = m.group(2);
    if (body == null) continue;
    final ref = RegExp(r'([A-Z]+)(\d+)').firstMatch(_xAttr(at, 'r') ?? '');
    if (ref == null) continue;
    final t = _xAttr(at, 't') ?? '';
    final st = int.tryParse(_xAttr(at, 's') ?? '') ?? 0;
    Object? val;
    if (t == 'inlineStr') {
      val = _xUnesc(RegExp(r'<t\b[^>]*>(.*?)</t>', dotAll: true).allMatches(body).map((e) => e.group(1)).join());
    } else {
      final v = RegExp(r'<v>(.*?)</v>', dotAll: true).firstMatch(body)?.group(1);
      if (v == null) continue;
      if (t == 's') {
        final i = int.tryParse(v) ?? -1;
        val = (i >= 0 && i < shared.length) ? shared[i] : null;
      } else if (t == 'str') {
        val = _xUnesc(v);
      } else if (t == 'b' || t == 'e') {
        val = null;
      } else {
        val = double.tryParse(v);
      }
    }
    if (val == null) continue;
    (rows[int.parse(ref.group(2)!)] ??= {})[_xCol(ref.group(1)!)] = _XCell(val, st);
  }

  String clean(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();
  String txt(int r, int c) {
    final v = rows[r]?[c]?.v;
    if (v is String) return clean(v);
    if (v is double) return f2(v);
    return '';
  }

  double? numAt(int r, int c) {
    final v = rows[r]?[c]?.v;
    if (v is double) return v;
    if (v is String) return double.tryParse(v.replaceAll(',', '.').trim());
    return null;
  }

  String? dateAt(int r, int c) {
    final v = rows[r]?[c]?.v;
    if (v is double) {
      if (v < 36526 || v > 73415) return null;
      final d = DateTime.utc(1899, 12, 30).add(Duration(days: v.floor()));
      return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
    if (v is String) {
      final s = dparse(v);
      return RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(s) ? s : null;
    }
    return null;
  }

  final rn = rows.keys.toList()..sort();

  // başlık satırı: "SAAT-SEFER" ve "TUTAR" sütunlarını bul
  int cE = -1, cG = -1;
  for (final r in rn) {
    for (final e in rows[r]!.entries) {
      final v = e.value.v;
      if (v is! String) continue;
      final n = norm(v).replaceAll(RegExp(r'\s+'), '');
      if (cE < 0 && (n == 'saat-sefer' || n == 'saatsefer')) cE = e.key;
      if (cG < 0 && n == 'tutar') cG = e.key;
    }
    if (cE >= 0) break;
  }
  if (cE < 0) continue;
  if (cG < 0) cG = cE + 10; // bu düzende TUTAR, SAAT-SEFER'in 10 sütun sağında

  for (final r in rn) {
    // ---- İŞ ----
    final dt = dateAt(r, cE - 3), ad = txt(r, cE - 2);
    if (dt != null && ad.isNotEmpty) {
      final e = rows[r]?[cE];
      var miktar = '';
      if (e != null) {
        final v = e.v;
        if (v is double) {
          miktar = v == 0 ? '' : ((timeSt.contains(e.st) && v < 1) ? _xSaat(v) : f2(v)); // 1'den büyük sayı = sefer sayısı
        } else if (v is String) {
          miktar = clean(v);
        }
      }
      var ucret = numAt(r, cE + 1) ?? 0;
      final alinan = numAt(r, cE + 3) ?? 0;
      final borcX = numAt(r, cE + 2); // Excel'deki BORÇ
      final q = qty(miktar);
      var not = '';
      if (borcX != null && borcX > 0.5) {
        if (q > 0 && (borcX - q * ucret).abs() > 1) {
          not = 'Excel borcu ${f2(borcX)} (saat ücreti ${f2(ucret)} girilmişti)';
          ucret = double.parse((borcX / q).toStringAsFixed(2));
          duzeltilen++;
        } else if (q == 0) {
          miktar = '1';
          ucret = borcX;
          not = 'Excel borcu ${f2(borcX)}';
          duzeltilen++;
        }
      }
      final acik = [txt(r, cE + 5), not].where((x) => x.isNotEmpty).join(' · ');
      final rec = <String, String>{
        'id': nid(),
        'tarih': dt,
        'musteri': ad,
        'makina': txt(r, cE - 1),
        'miktar': miktar,
        'ucret': ucret == 0 ? '' : f2(ucret),
        'alinan': alinan == 0 ? '' : f2(alinan),
        'aciklama': acik,
      };
      final ko = numAt(r, cE + 6); // K sütunu: KDV %
      if (ko != null && ko > 0) {
        rec['kdv'] = '1';
        rec['kdv_oran'] = f2(ko);
      }
      rec['operator'] = txt(r, cE + 39); // AR..AU: ek alanlar
      rec['santiye'] = txt(r, cE + 40);
      rec['malzeme'] = txt(r, cE + 41);
      final m3 = numAt(r, cE + 42);
      if (m3 != null && m3 > 0) rec['m3'] = f2(m3);
      rec.removeWhere((k, v) => v.isEmpty && k != 'id');
      d.isler.add(rec);
    }
    // ---- GİDER ----
    final gd = dateAt(r, cG - 2), gk = txt(r, cG - 1), gt = numAt(r, cG);
    if (gd != null && gk.isNotEmpty && gt != null && gt > 0) {
      final rec = <String, String>{'id': nid(), 'kalem': gk, 'tarih': gd, 'tutar': f2(gt), 'mz': '0', 'aciklama': txt(r, cG + 1)};
      if (txt(r, cG + 2) == '1') rec['mz'] = '1'; // Q sütunu: mazot ödemesi işareti
      rec.removeWhere((k, v) => v.isEmpty && k != 'id');
      d.giderler.add(rec);
    }
  }

  // ---- MAZOT: bölüm başlıklarına göre (aylar alt alta tekrarlanır) ----
  final cur = <int, String>{}; // sütun -> bölüm
  for (final r in rn) {
    for (final e in rows[r]!.entries) {
      final v = e.value.v;
      if (v is! String) continue;
      final n = norm(v);
      if (n.contains('depodan alinan mazot')) {
        cur[e.key] = 'cikan';
      } else if (n.contains('petrolden alinan mazot')) {
        cur[e.key] = 'alim';
      } else if (n.contains('depoya giren mazot')) {
        cur[e.key] = 'giren';
      }
    }
    for (final e in cur.entries) {
      final c = e.key;
      final dt = dateAt(r, c);
      if (dt == null) continue;
      if (e.value == 'giren') {
        final l = numAt(r, c + 1);
        if (l != null && l > 0) {
          final rec = <String, String>{'id': nid(), 'tur': 'giren', 'tarih': dt, 'litre': f2(l)};
          final t = numAt(r, c + 3); // AM sütunu: depoya girişin toplam tutarı (varsa)
          if (t != null && t > 0) rec['tutar'] = f2(t);
          d.mazot.add(rec);
        }
      } else {
        final l = numAt(r, c + 2);
        final mk = txt(r, c + 1);
        if (l == null || l <= 0) continue;
        final rec = <String, String>{'id': nid(), 'tur': e.value, 'tarih': dt, 'makina': mk, 'litre': f2(l)};
        if (e.value == 'alim') {
          final t = numAt(r, c + 3);
          if (t != null && t > 0) rec['tutar'] = f2(t);
        }
        rec.removeWhere((k, v) => v.isEmpty && k != 'id');
        d.mazot.add(rec);
      }
    }
  }
  } // sayfa döngüsü sonu
  if (duzeltilen > 0) d.notlar.add('$duzeltilen işte Excel\'deki borç tutarı elle girilmişti; borç aynı kalsın diye birim ücret ona göre ayarlandı (açıklamaya yazıldı).');
  return d;
}

// ============================ EXCEL YEDEĞİ (aynı tablo düzeninde) ============================
// Yıl başına bir sayfa; aylar alt alta; soldan sağa: işler | giderler | mazot. Programa geri yüklenebilir.
class _WC {
  final Object v;
  final int s;
  final String? f;
  _WC(this.v, this.s, [this.f]);
}

const _yedekStyles = '$_xh<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="1"><numFmt numFmtId="165" formatCode="dd\\.mm\\.yyyy"/></numFmts>'
    '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
    '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill><fill><patternFill patternType="solid"><fgColor rgb="FFD9E1F2"/><bgColor indexed="64"/></patternFill></fill></fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="7">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
    '<xf numFmtId="0" fontId="1" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="20" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
    '<xf numFmtId="4" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
    '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';

int _xSerial(String? iso) {
  final d = DateTime.tryParse(iso ?? '');
  return d == null ? 0 : DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1899, 12, 30)).inDays;
}

String _yedekSheet(int y) {
  final cells = <int, Map<int, _WC>>{};
  void put(int r, int c, Object v, [int s = 0, String? f]) => (cells[r] ??= {})[c] = _WC(v, s, f);
  bool inY(R r) => yr(r) == y;
  final isl = S.isler.where(inY).toList()..sort(cmpDate);
  final gid = S.giderler.where(inY).toList()..sort(cmpDate);
  final maz = S.mazot.where(inY).toList()..sort(cmpDate);
  double yB = 0, yA = 0, yG = 0;
  var r0 = 8;
  for (var m = 1; m <= 12; m++) {
    final j = isl.where((r) => mon(r) == m).toList();
    final g = gid.where((r) => mon(r) == m).toList();
    final ck = maz.where((r) => mon(r) == m && r['tur'] == 'cikan').toList();
    final al = maz.where((r) => mon(r) == m && r['tur'] == 'alim').toList();
    final gr = maz.where((r) => mon(r) == m && r['tur'] == 'giren').toList();
    if (j.isEmpty && g.isEmpty && ck.isEmpty && al.isEmpty && gr.isEmpty) continue;
    put(r0, 1, '${aylar[m]} $y', 5);
    put(r0, 32, 'DEPODAN ALINAN MAZOT', 5);
    put(r0, 36, 'DEPOYA GİREN MAZOT', 5);
    final h = r0 + 1;
    const hj = ['SIRA', 'TARİH', 'ADI SOYADI', 'MAKİNA', 'SAAT-SEFER', 'SAAT ÜCRETİ', 'BORÇ', 'ALINAN', 'KALAN', 'AÇIKLAMA', 'KDV %'];
    for (var i = 0; i < hj.length; i++) {
      put(h, i + 1, hj[i], 1);
    }
    const hg = ['SIRA', 'TARİH', 'ADI SOYADI', 'TUTAR', 'AÇIKLAMA', 'MAZOT ÖDEMESİ (1)'];
    for (var i = 0; i < hg.length; i++) {
      put(h, 12 + i, hg[i], 1);
    }
    const hm = ['TARİH', 'MAKİNA', 'LİTRE'];
    for (var i = 0; i < hm.length; i++) {
      put(h, 32 + i, hm[i], 1);
    }
    put(h, 36, 'TARİH', 1);
    put(h, 37, 'LİTRE', 1);
    put(h, 39, 'TOPLAM TUTAR ₺', 1);
    const hx = ['OPERATÖR', 'ŞANTİYE / ADRES', 'MALZEME', 'M3'];
    for (var i = 0; i < hx.length; i++) {
      put(h, 44 + i, hx[i], 1);
    }
    final ds = h + 1;
    // işler
    var sb = 0.0, sa = 0.0;
    for (var i = 0; i < j.length; i++) {
      final r = j[i], row = ds + i;
      final net = borcNet(r), alv = toD(r['alinan']);
      put(row, 1, i + 1);
      put(row, 2, _xSerial(r['tarih']), 2);
      put(row, 3, r['musteri'] ?? '');
      put(row, 4, r['makina'] ?? '');
      final mq = r['miktar'] ?? '';
      final zaman = mq.contains(':');
      if (mq.isNotEmpty) {
        if (zaman) {
          put(row, 5, qty(mq) / 24, 3);
        } else {
          put(row, 5, toD(mq));
        }
      }
      if (toD(r['ucret']) != 0) put(row, 6, toD(r['ucret']), 4);
      put(row, 7, net, 4, zaman ? 'E$row*24*F$row' : 'E$row*F$row');
      if (alv != 0) put(row, 8, alv, 4);
      put(row, 9, net - alv, 4, 'G$row-H$row');
      if ((r['aciklama'] ?? '').isNotEmpty) put(row, 10, r['aciklama']!);
      if (r['kdv'] == '1' && toD(r['kdv_oran']) > 0) put(row, 11, toD(r['kdv_oran']));
      if ((r['operator'] ?? '').isNotEmpty) put(row, 44, r['operator']!);
      if ((r['santiye'] ?? '').isNotEmpty) put(row, 45, r['santiye']!);
      if ((r['malzeme'] ?? '').isNotEmpty) put(row, 46, r['malzeme']!);
      if (toD(r['m3']) != 0) put(row, 47, toD(r['m3']));
      sb += net;
      sa += alv;
    }
    // giderler
    var sg = 0.0;
    for (var i = 0; i < g.length; i++) {
      final r = g[i], row = ds + i;
      put(row, 12, i + 1);
      put(row, 13, _xSerial(r['tarih']), 2);
      put(row, 14, r['kalem'] ?? '');
      put(row, 15, toD(r['tutar']), 4);
      if ((r['aciklama'] ?? '').isNotEmpty) put(row, 16, r['aciklama']!);
      if (r['mz'] == '1') put(row, 17, '1');
      sg += toD(r['tutar']);
    }
    // mazot: depodan çıkış, altında petrolden (dışarıdan) alım; sağda depoya giren
    var sl = 0.0;
    for (var i = 0; i < ck.length; i++) {
      final r = ck[i], row = ds + i;
      put(row, 32, _xSerial(r['tarih']), 2);
      put(row, 33, r['makina'] ?? '');
      put(row, 34, toD(r['litre']));
      sl += toD(r['litre']);
    }
    var altSon = ds + ck.length - 1;
    if (al.isNotEmpty) {
      final tr = ds + ck.length + 1;
      put(tr, 32, 'PETROLDEN ALINAN MAZOT', 5);
      const ha = ['TARİH', 'MAKİNA', 'LİTRE', 'FİYAT'];
      for (var i = 0; i < ha.length; i++) {
        put(tr + 1, 32 + i, ha[i], 1);
      }
      for (var i = 0; i < al.length; i++) {
        final r = al[i], row = tr + 2 + i;
        put(row, 32, _xSerial(r['tarih']), 2);
        put(row, 33, r['makina'] ?? '');
        put(row, 34, toD(r['litre']));
        if (toD(r['tutar']) != 0) put(row, 35, toD(r['tutar']), 4);
      }
      altSon = tr + 1 + al.length;
    }
    var sgl = 0.0;
    for (var i = 0; i < gr.length; i++) {
      final r = gr[i], row = ds + i;
      put(row, 36, _xSerial(r['tarih']), 2);
      put(row, 37, toD(r['litre']));
      if (toD(r['tutar']) != 0) put(row, 39, toD(r['tutar']), 4);
      sgl += toD(r['litre']);
    }
    final son = [ds + j.length - 1, ds + g.length - 1, altSon, ds + gr.length - 1].reduce((a, b) => a > b ? a : b);
    final tr = son + 1;
    put(tr, 1, '${aylar[m]} TOPLAM', 5);
    if (j.isNotEmpty) {
      put(tr, 7, sb, 6, 'SUM(G$ds:G${ds + j.length - 1})');
      put(tr, 8, sa, 6, 'SUM(H$ds:H${ds + j.length - 1})');
      put(tr, 9, sb - sa, 6, 'SUM(I$ds:I${ds + j.length - 1})');
    }
    if (g.isNotEmpty) {
      put(tr, 14, '${aylar[m]} TOPLAM', 5);
      put(tr, 15, sg, 6, 'SUM(O$ds:O${ds + g.length - 1})');
    }
    if (ck.isNotEmpty) {
      put(tr, 32, '${aylar[m]} TOPLAM', 5);
      put(tr, 34, sl, 6, 'SUM(AH$ds:AH${ds + ck.length - 1})');
    }
    if (gr.isNotEmpty) {
      put(tr, 36, '${aylar[m]} TOPLAM', 5);
      put(tr, 37, sgl, 6, 'SUM(AK$ds:AK${ds + gr.length - 1})');
    }
    yB += sb;
    yA += sa;
    yG += sg;
    r0 = tr + 3;
  }
  put(1, 1, 'İŞ TAKİP YEDEĞİ - $y', 5);
  put(2, 1, 'Bu dosya programdan alınan yedektir. Programa "Dosyadan yükle" ile geri yüklenebilir. Başlık satırlarını ve sütun sırasını değiştirmeyin.');
  put(5, 1, '$y TOPLAM', 5);
  put(5, 7, yB, 6);
  put(5, 8, yA, 6);
  put(5, 9, yB - yA, 6);
  put(5, 14, 'GİDER', 5);
  put(5, 15, yG, 6);
  const gen = {1: 6, 2: 12, 3: 28, 4: 16, 5: 11, 6: 12, 7: 14, 8: 14, 9: 14, 10: 30, 11: 8, 12: 6, 13: 12, 14: 26, 15: 14, 16: 28, 17: 10, 32: 12, 33: 14, 34: 10, 35: 12, 36: 12, 37: 10, 39: 16, 44: 16, 45: 22, 46: 12, 47: 8};
  final b = StringBuffer('$_xh<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cols>');
  for (final e in gen.entries) {
    b.write('<col min="${e.key}" max="${e.key}" width="${e.value}" customWidth="1"/>');
  }
  b.write('</cols><sheetData>');
  final rs = cells.keys.toList()..sort();
  for (final r in rs) {
    b.write('<row r="$r">');
    final cs = cells[r]!.keys.toList()..sort();
    for (final c in cs) {
      final w = cells[r]![c]!, ref = '${_col(c - 1)}$r';
      if (w.v is num) {
        b.write('<c r="$ref" s="${w.s}">${w.f == null ? '' : '<f>${_esc(w.f!)}</f>'}<v>${w.v}</v></c>');
      } else {
        b.write('<c r="$ref" s="${w.s}" t="inlineStr"><is><t xml:space="preserve">${_esc(w.v.toString())}</t></is></c>');
      }
    }
    b.write('</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

List<int> yedekXlsx([int? tekYil]) {
  final yil = <int>{};
  for (final l in [S.isler, S.giderler, S.mazot]) {
    for (final r in l) {
      final y = yr(r);
      if (y > 2000) yil.add(y);
    }
  }
  if (yil.isEmpty) yil.add(DateTime.now().year);
  final ys = tekYil != null ? [tekYil] : (yil.toList()..sort());
  final ct = StringBuffer('$_xh<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/><Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/><Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>');
  final wb = StringBuffer('$_xh<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>');
  final rel = StringBuffer('$_xh<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">');
  final files = <String, List<int>>{};
  for (var i = 0; i < ys.length; i++) {
    final n = i + 1;
    ct.write('<Override PartName="/xl/worksheets/sheet$n.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>');
    wb.write('<sheet name="${ys[i]}" sheetId="$n" r:id="rId$n"/>');
    rel.write('<Relationship Id="rId$n" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet$n.xml"/>');
    files['xl/worksheets/sheet$n.xml'] = utf8.encode(_yedekSheet(ys[i]));
  }
  rel.write('<Relationship Id="rId${ys.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/></Relationships>');
  ct.write('</Types>');
  wb.write('</sheets><calcPr fullCalcOnLoad="1"/></workbook>');
  return _zip({
    '[Content_Types].xml': utf8.encode(ct.toString()),
    '_rels/.rels': utf8.encode('$_xh<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'),
    'xl/workbook.xml': utf8.encode(wb.toString()),
    'xl/_rels/workbook.xml.rels': utf8.encode(rel.toString()),
    'xl/styles.xml': utf8.encode(_yedekStyles),
    ...files,
  });
}

// Seçilen Excel'i okuyup mevcut verilere ekler ya da yerine koyar
Future<void> excelYukle(BuildContext c, String b64) async {
  ExcelVeri d;
  try {
    d = excelOku(base64Decode(b64));
  } catch (e) {
    if (c.mounted) msg(c, 'Excel dosyası okunamadı: $e');
    return;
  }
  if (d.isler.isEmpty && d.giderler.isEmpty && d.mazot.isEmpty) {
    if (c.mounted) msg(c, 'Excel dosyasında bu programın düzenine uygun kayıt bulunamadı.');
    return;
  }
  if (!c.mounted) return;
  final mod = await showDialog<String>(
      context: c,
      builder: (x) => AlertDialog(
            title: const Text('Excel verisi bulundu'),
            content: SingleChildScrollView(
              child: Text('${d.isler.length} iş, ${d.giderler.length} gider, ${d.mazot.length} mazot kaydı okundu.'
                  '${d.notlar.isEmpty ? '' : '\n\n${d.notlar.join('\n')}'}'
                  '\n\nEkle: mevcut kayıtlar kalır, Excel\'deki yeni kayıtlar eklenir (aynı kayıtlar tekrar eklenmez).'
                  '\n\nYerine koy: mevcut iş, gider ve mazot kayıtları silinir, yerine Excel\'dekiler gelir.'),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Vazgeç')),
              OutlinedButton(onPressed: () => Navigator.pop(x, 'ekle'), child: const Text('Ekle')),
              FilledButton(onPressed: () => Navigator.pop(x, 'yer'), child: const Text('Yerine koy')),
            ],
          ));
  if (mod == null) return;
  String sig(R r) => [r['tarih'], norm(r['musteri'] ?? r['kalem'] ?? ''), norm(r['makina'] ?? ''), r['miktar'], r['ucret'], r['alinan'], r['tutar'], r['litre'], r['tur']].join('|');
  var a = d.isler, b = d.giderler, m = d.mazot;
  if (mod == 'yer') {
    S.isler = a;
    S.giderler = b;
    S.mazot = m;
    S.musteriler = [];
    S.makinalar = [];
    for (final r in [...a, ...m]) {
      S.ensure(r);
    }
  } else {
    final ex = <String>{...S.isler.map(sig), ...S.giderler.map(sig), ...S.mazot.map(sig)};
    a = a.where((r) => !ex.contains(sig(r))).toList();
    b = b.where((r) => !ex.contains(sig(r))).toList();
    m = m.where((r) => !ex.contains(sig(r))).toList();
    S.isler.addAll(a);
    S.giderler.addAll(b);
    S.mazot.addAll(m);
    for (final r in [...a, ...m]) {
      S.ensure(r);
    }
  }
  S.commit();
  if (c.mounted) msg(c, 'Excel yüklendi: ${a.length} iş, ${b.length} gider, ${m.length} mazot kaydı.');
}

// ---------------- Yedek hatırlatma ----------------
Future<void> yedekXlsxAl(BuildContext c) async {
  try {
    final p = await shareBytes(yedekXlsx(), 'is_takip_excel_yedek_${todayIso()}.xlsx');
    if (p != null && c.mounted) msg(c, 'Excel yedeği kaydedildi: $p');
  } catch (e) {
    if (c.mounted) msg(c, 'Hata: $e');
  }
}

Future<void> yedekAl(BuildContext c) async {
  try {
    final p = await shareBytes(utf8.encode(S.export()), 'is_takip_yedek_${todayIso()}.json');
    S.ayar['son_yedek'] = todayIso();
    S.commit();
    if (p != null && c.mounted) msg(c, 'Yedek kaydedildi: $p');
  } catch (e) {
    if (c.mounted) msg(c, 'Hata: $e');
  }
}

Widget _ban(IconData ic, Color col, String t, VoidCallback onTap) => Box(
      neon: col,
      color: col.withAlpha(22),
      border: col,
      onTap: onTap,
      child: Row(children: [
        Icon(ic, color: col),
        const SizedBox(width: 10),
        Expanded(child: Text(t, style: const TextStyle(fontWeight: FontWeight.w600))),
        const Icon(Icons.chevron_right, color: grey),
      ]),
    );

Widget uyariBannerlari() => Builder(builder: (c) {
      final bu = S.belgeUyari, sg = S.sozGelen;
      final ys = S.ayar['son_yedek'];
      return Column(children: [
        if (uyariAcik('puantaj') && dunPuantajEksik()) _ban(Icons.event_available, red, 'Dünün (${dshow(dunIso())}) puantajı girilmedi. Girmek için dokunun.', () => goTab?.call(7)),
        if (uyariAcik('giris') && dunGirisEksik()) _ban(Icons.edit_note, red, 'Dün (${dshow(dunIso())}) hiç iş veya gider girilmedi.', () => goTab?.call(1)),
        if (uyariAcik('sunum')) ...sunumBannerlari(c),
        ...mazotKayitBannerlari(c),
        if (uyariAcik('belge') && bu.isNotEmpty) _ban(Icons.badge, red, '${bu.length} makina belgesinin (muayene, sigorta…) süresi dolmak üzere veya doldu.', () => push(c, const BelgePage())),
        if (uyariAcik('not') && S.notUyari.isNotEmpty) _ban(Icons.checklist, orange, '${S.notUyari.length} not: ${S.notUyari.take(3).map((r) => r['metin']).join(', ')}', () => push(c, const NotlarPage())),
        if (uyariAcik('soz') && sg.isNotEmpty) _ban(Icons.event_note, blue, '${sg.length} müşterinin ödeme sözü günü geldi.', () => push(c, const TahsilatPage())),
        if (uyariAcik('yedek') && S.isler.isNotEmpty && (ys == null || ys.isEmpty || daysSince(ys) >= 7)) _ban(Icons.cloud_upload_outlined, grey, ys == null || ys.isEmpty ? 'Henüz yedek almadınız. Dokunup yedeği alın.' : 'Son yedekten ${daysSince(ys)} gün geçti. Dokunup yedeği alın.', () => yedekAl(c)),
      ]);
    });

// ---------------- Ödeme sözü ----------------
Future<void> sozDuzenle(BuildContext c, String name) async {
  final cur = S.soz[norm(name)];
  final init = <String, String>{
    if (cur != null && cur.length >= 10) 'tarih': cur.substring(0, 10),
    if (cur != null && cur.length > 11) 'not': cur.substring(11),
  };
  final r = await showForm(c, 'Ödeme sözü – $name', const [Fld('tarih', 'Ödeme sözü tarihi', 'd'), Fld('not', 'Not (örn. ay sonu çek verecek)')], init, canDelete: cur != null);
  if (r == null) return;
  if (r['_del'] == '1') {
    S.soz.remove(norm(name));
  } else {
    S.soz[norm(name)] = '${(r['tarih'] ?? '').isEmpty ? todayIso() : r['tarih']}|${r['not'] ?? ''}';
  }
  S.commit();
}

// ---------------- Makina belgeleri ----------------
List<Fld> belgeFl() => [
      Fld('makina', 'Makina / araç', 'p', S.makinalar, true),
      const Fld('tur', 'Belge türü', 'p', ['Muayene', 'Trafik sigortası', 'Kasko', 'Ruhsat', 'Ehliyet', 'SRC belgesi', 'Psikoteknik', 'Diğer']),
      const Fld('bitis', 'Bitiş tarihi', 'd'),
      const Fld('aciklama', 'Not', 'm'),
    ];

class BelgePage extends StatelessWidget {
  const BelgePage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = [...S.belge]..sort((a, b) => (a['bitis'] ?? '').compareTo(b['bitis'] ?? ''));
        return Scaffold(
          appBar: AppBar(title: const Text('Belgeler & sigorta')),
          body: l.isEmpty
              ? const Center(child: Padding(padding: EdgeInsets.all(32), child: Text('Muayene, trafik sigortası, kasko gibi belgelerin bitiş tarihlerini ekleyin. Süresi dolmadan Özet\'te uyarı çıkar.', textAlign: TextAlign.center, style: TextStyle(color: grey))))
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
                  for (final r in l)
                    Builder(builder: (c2) {
                      final k = gunKala(r['bitis']);
                      final col = k < 0 ? red : (k <= 30 ? orange : green);
                      return Box(
                        onTap: () => editRec(c, S.belge, 'belge', belgeFl(), rec: r),
                        child: Row(children: [
                          MAvatar(r['makina'] ?? ''),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(r['tur'] ?? 'Belge', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                              Text('${r['makina'] ?? ''} · bitiş ${dshow(r['bitis'])}', style: const TextStyle(fontSize: 12, color: grey)),
                            ]),
                          ),
                          Pill(k < 0 ? 'SÜRESİ DOLDU' : (k == 0 ? 'Bugün bitiyor' : '$k gün kaldı'), col),
                        ]),
                      );
                    }),
                ]),
          floatingActionButton: FloatingActionButton(onPressed: () => editRec(c, S.belge, 'belge', belgeFl()), child: const Icon(Icons.add)),
        );
      });
}

// ---------------- Tahsilat makbuzu ----------------
String _say(int n) {
  if (n == 0) return 'Sıfır';
  const bir = ['', 'Bir', 'İki', 'Üç', 'Dört', 'Beş', 'Altı', 'Yedi', 'Sekiz', 'Dokuz'];
  const on = ['', 'On', 'Yirmi', 'Otuz', 'Kırk', 'Elli', 'Altmış', 'Yetmiş', 'Seksen', 'Doksan'];
  final parts = <String>[];
  void yuz(int x) {
    final h = x ~/ 100, t = (x % 100) ~/ 10, b = x % 10;
    if (h > 0) parts.add(h == 1 ? 'Yüz' : '${bir[h]} Yüz');
    if (t > 0) parts.add(on[t]);
    if (b > 0) parts.add(bir[b]);
  }

  final milyar = n ~/ 1000000000, milyon = (n % 1000000000) ~/ 1000000, bin = (n % 1000000) ~/ 1000, kalan = n % 1000;
  if (milyar > 0) {
    yuz(milyar);
    parts.add('Milyar');
  }
  if (milyon > 0) {
    yuz(milyon);
    parts.add('Milyon');
  }
  if (bin > 0) {
    if (bin != 1) yuz(bin);
    parts.add('Bin');
  }
  if (kalan > 0) yuz(kalan);
  return parts.join(' ');
}

String yaziyla(double v) {
  final lira = v.floor();
  final kurus = ((v - lira) * 100).round();
  return '${_say(lira)} Türk Lirası${kurus > 0 ? ' ${_say(kurus)} Kuruş' : ''}';
}

Rep repMakbuz(R r) {
  final ad = (r['musteri'] ?? '').trim();
  final tut = toD(r['alinan']);
  final kalan = S.cust[norm(ad)]?.kalan ?? 0;
  final id = r['id'] ?? '';
  final no = 'MKB-${(r['tarih'] ?? '').replaceAll('-', '')}-${id.length > 4 ? id.substring(id.length - 4) : id}';
  return Rep(
    'TAHSİLAT MAKBUZU',
    ['Bilgi', 'Değer'],
    [
      ['Makbuz no', no],
      ['Tarih', dshow(r['tarih'])],
      ['Müşteri', ad],
      ['Tahsil edilen tutar', tl(tut, 'TL')],
      ['Yazıyla', yaziyla(tut)],
      ['Açıklama', (r['aciklama'] ?? '').isEmpty ? '-' : r['aciklama']!],
      ['Güncel kalan bakiye', tl(kalan, 'TL')],
    ],
    sub: 'Makbuz No: $no · ${dshow(r['tarih'])}',
    extra: [
      Rep('Imza', ['Teslim eden', 'Teslim alan'], [
        ['\n\n\n', '\n\n\n']
      ], sub: 'İmzalar'),
    ],
  );
}

String tahsilatMetni(R r) {
  final ad = (r['musteri'] ?? '').trim();
  final f = S.ayar['firma'] ?? '';
  return '✅ *Tahsilat alındı*${f.isEmpty ? '' : '\n$f'}\nMüşteri: $ad\nTarih: ${dshow(r['tarih'])}\nTutar: *${tl(toD(r['alinan']))}*\nKalan bakiye: ${tl(S.cust[norm(ad)]?.kalan ?? 0)}\nTeşekkür ederiz.';
}

void tahsilatMenu(BuildContext c, R r) => showModalBottomSheet(
    context: c,
    builder: (x) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
                leading: const Icon(Icons.picture_as_pdf, color: red),
                title: const Text('Makbuz oluştur (PDF)'),
                onTap: () async {
                  Navigator.pop(x);
                  try {
                    final id = r['id'] ?? '';
                    final pth = await shareBytes(await toPdf(repMakbuz(r)), 'makbuz_${todayIso()}_${id.length > 4 ? id.substring(id.length - 4) : id}.pdf');
                    if (pth != null && c.mounted) msg(c, 'İndirilenler klasörüne kaydedildi: $pth');
                  } catch (e) {
                    if (c.mounted) msg(c, 'Hata: $e');
                  }
                }),
            ListTile(
                leading: const Icon(Icons.print),
                title: const Text('Makbuzu yazdır'),
                onTap: () {
                  Navigator.pop(x);
                  yazdir(c, repMakbuz(r), 'makbuz_${todayIso()}');
                }),
            ListTile(
                leading: const Icon(Icons.chat, color: Color(0xFF25D366)),
                title: const Text('WhatsApp ile bildir'),
                onTap: () {
                  Navigator.pop(x);
                  whatsapp(c, S.telefon[norm(r['musteri'] ?? '')], tahsilatMetni(r));
                }),
            ListTile(
                leading: const Icon(Icons.edit),
                title: const Text('Düzenle / sil'),
                onTap: () {
                  Navigator.pop(x);
                  editRec(c, S.isler, 'tahsilat', tahsilatFl(), rec: r);
                }),
          ]),
        ));

// ---------------- Fiyat teklifi ----------------
Future<void> teklifHazirla(BuildContext c) async {
  final r = await showForm(
      c,
      'Fiyat teklifi hazırla',
      [
        Fld('musteri', 'Müşteri / Firma', 'p', S.musteriler, true),
        Fld('makina', 'Makina / hizmet', 'p', S.makinalar, true),
        const Fld('miktar', 'Tahmini süre: saat veya sefer sayısı', 'n'),
        const Fld('ucret', 'Birim fiyat (₺ / saat veya sefer)', 'n'),
        const Fld('ek_ad', 'Ek kalem (örn. nakliye, mobilizasyon)'),
        const Fld('ek_tutar', 'Ek kalem tutarı (₺)', 'n'),
        const Fld('kdv', 'KDV ekle (toplama eklenir)', 'b'),
        const Fld('kdv_oran', 'KDV oranı (%)', 'n'),
        const Fld('gecerli', 'Teklif geçerlilik süresi (gün)', 'n'),
        const Fld('not', 'Notlar / şartlar', 'm'),
      ],
      {'gecerli': '15', 'not': 'Teklif geçerlilik süresi içinde geçerlidir.'});
  if (r == null) return;
  final q = toD(r['miktar']), u = toD(r['ucret']), ek = toD(r['ek_tutar']);
  final ara = q * u + ek;
  final kdv = r['kdv'] == '1' ? ara * toD(r['kdv_oran']) / 100 : 0.0;
  final top = ara + kdv;
  if (r['kdv'] == '1' && (r['kdv_oran'] ?? '').isNotEmpty) {
    S.ayar['kdv_oran'] = r['kdv_oran']!;
    S.commit();
  }
  final no = 'TKL-${todayIso().replaceAll('-', '')}-${nowHm().replaceAll(':', '')}';
  final gec = DateTime.now().add(Duration(days: toD(r['gecerli']).round()));
  final rows = <List<Object>>[
    [(r['makina'] ?? '').isEmpty ? 'Hizmet' : r['makina']!, f2(q), u, q * u],
    if ((r['ek_ad'] ?? '').isNotEmpty || ek > 0) [(r['ek_ad'] ?? '').isEmpty ? 'Ek kalem' : r['ek_ad']!, '1', ek, ek],
    if (kdv > 0) ['KDV %${f2(toD(r['kdv_oran']))}', '', '', kdv],
  ];
  final rep = Rep('FİYAT TEKLİFİ', ['Kalem', 'Miktar', 'Birim fiyat', 'Tutar'], rows,
      sub: 'Sayın ${(r['musteri'] ?? '').isEmpty ? 'Yetkili' : r['musteri']} · Teklif No: $no · Tarih: ${dshow(todayIso())} · Geçerlilik: ${dshow(dstr(gec))}',
      foot: [kdv > 0 ? 'GENEL TOPLAM (KDV dahil)' : 'TOPLAM', '', '', top],
      money: {2, 3},
      extra: [if ((r['not'] ?? '').isNotEmpty) Rep('Notlar', ['Notlar / şartlar'], [[r['not']!]], sub: 'Teklif şartları')]);
  if (!c.mounted) return;
  await pdfCikti(c, rep, 'teklif_${todayIso()}');
}

// ---------------- Aylık tahsilat (müşterilerden alınan para) ----------------
// Anahtar 'yyyy-mm'. Yıl seçiliyse o yılın 12 ayı (0 olanlar dahil), Tüm yıllar ise sadece veri olan aylar.
Map<String, double> tahsilatAylik() {
  final y = ayF.yil;
  final m = <String, double>{};
  if (y != 0) {
    for (var i = 1; i <= 12; i++) {
      m['$y-${i.toString().padLeft(2, '0')}'] = 0;
    }
  }
  for (final r in S.isler) {
    final a = toD(r['alinan']);
    final t = r['tarih'] ?? '';
    if (a <= 0 || t.length < 7) continue;
    if (y != 0 && !t.startsWith('$y')) continue;
    final k = t.substring(0, 7);
    m[k] = (m[k] ?? 0) + a;
  }
  return m;
}

// KDV: her ay işlere eklenen KDV tutarı (anahtar 'yyyy-mm')
Map<String, double> kdvAylik() {
  final y = ayF.yil;
  final m = <String, double>{};
  if (y != 0) {
    for (var i = 1; i <= 12; i++) {
      m['$y-${i.toString().padLeft(2, '0')}'] = 0;
    }
  }
  for (final r in S.isler) {
    final k = kdvTutar(r);
    final t = r['tarih'] ?? '';
    if (k <= 0 || t.length < 7) continue;
    if (y != 0 && !t.startsWith('$y')) continue;
    final key = t.substring(0, 7);
    m[key] = (m[key] ?? 0) + k;
  }
  return m;
}

Rep repKdvAylik() {
  final map = kdvAylik();
  final keys = map.keys.toList()..sort();
  final tot = map.values.fold<double>(0.0, (a, v) => a + v);
  return Rep('Aylık KDV', ['Ay', 'KDV tutarı'], [for (final k in keys) ['${aylar[int.parse(k.substring(5, 7))]} ${k.substring(0, 4)}', map[k]!]],
      sub: ayF.yil == 0 ? 'Tüm yıllar' : '${ayF.yil} yılı', foot: ['TOPLAM', tot], money: {1});
}

void tahsilatAyDetay(BuildContext c, String key) {
  final m = <String, double>{}, ad = <String, String>{};
  for (final r in S.isler) {
    final a = toD(r['alinan']);
    final t = r['tarih'] ?? '';
    if (a <= 0 || !t.startsWith(key)) continue;
    final n = (r['musteri'] ?? '').trim().isEmpty ? 'Belirsiz' : r['musteri']!.trim();
    final k = norm(n);
    ad.putIfAbsent(k, () => n);
    m[k] = (m[k] ?? 0) + a;
  }
  final l = m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final tot = l.fold<double>(0.0, (a, e) => a + e.value);
  showDialog(
      context: c,
      builder: (x) => AlertDialog(
            title: Text('${aylar[int.parse(key.substring(5, 7))]} ${key.substring(0, 4)} tahsilatları'),
            content: SizedBox(
              width: double.maxFinite,
              child: ListView(shrinkWrap: true, children: [
                for (final e in l)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [Expanded(child: Text(ad[e.key] ?? e.key)), Text(tl(e.value), style: const TextStyle(fontWeight: FontWeight.w700))]),
                  ),
                const Divider(),
                Row(children: [const Expanded(child: Text('TOPLAM', style: TextStyle(fontWeight: FontWeight.w800))), Text(tl(tot), style: const TextStyle(fontWeight: FontWeight.w800, color: green))]),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('Kapat'))],
          ));
}

Rep repTahsilatAylik() {
  final map = tahsilatAylik();
  final keys = map.keys.toList()..sort();
  final tot = map.values.fold<double>(0.0, (a, v) => a + v);
  return Rep('Aylık Tahsilat', ['Ay', 'Müşterilerden alınan'], [for (final k in keys) ['${aylar[int.parse(k.substring(5, 7))]} ${k.substring(0, 4)}', map[k]!]],
      sub: ayF.yil == 0 ? 'Tüm yıllar' : '${ayF.yil} yılı', foot: ['TOPLAM', tot], money: {1});
}

// ---------------- Aylık yönetim özeti ----------------
Map<String, double> _met(int m) {
  final js = S.byMonth(S.isler, m);
  final gAll = S.byMonth(S.giderler, m);
  final is_ = sum(js, borc), al = sum(js, (r) => toD(r['alinan']));
  final gT = sum(gAll, (r) => toD(r['tutar'])), gH = sum(gAll.where(S.isHarici), (r) => toD(r['tutar'])), g = gT - gH;
  return {'İş tutarı': is_, 'Alınan': al, 'İş giderleri': g, 'İş harici giderler': gH, 'Net kâr (iş – iş gideri)': is_ - g, 'Kasa (alınan – tüm gider)': al - gT};
}

Rep repAylik(int m) {
  final cur = _met(m);
  final prev = m > 1 ? _met(m - 1) : null;
  final rows = <List<Object>>[
    for (final e in cur.entries)
      [
        e.key,
        e.value,
        prev == null ? '-' : prev[e.key]!,
        (prev == null || prev[e.key] == 0) ? '-' : '%${((e.value - prev[e.key]!) / prev[e.key]!.abs() * 100).toStringAsFixed(0)}',
      ],
    ['Müşterilerde kalan (genel)', S.cust.values.fold<double>(0.0, (a, s) => a + s.kalan), '', ''],
    ['${S.alacakGun} günü geçen alacak', S.gecAlacak.fold<double>(0.0, (a, s) => a + s.kalan), '', ''],
  ];
  return Rep('Aylık Yönetim Özeti', ['Gösterge', aylar[m], m > 1 ? aylar[m - 1] : 'Önceki', 'Değişim'], rows,
      sub: '${donemAdi(m)} · ${dshow(todayIso())} tarihli özet', money: {1, 2}, extra: [repTahsilatAylik(), repKdvAylik(), repMakina(m), repMusteri(1, null, ayF.yil, m), repGider(m)]);
}

List<Fld> avansFl() => const [Fld('tarih', 'Tarih', 'd'), Fld('tutar', 'Avans tutarı (₺)', 'n'), Fld('not', 'Not', 'm')];


// ============================ TELEFON BİLDİRİMLERİ ============================
Timer? _planT;
void planlaBildirim() {
  if (!Nat.full) return;
  _planT?.cancel();
  _planT = Timer(const Duration(seconds: 4), bildirimleriPlanla);
}

Future<void> bildirimleriPlanla() async {
  if (!Nat.full) return;
  if (S.ayar['bildirim'] == '0') {
    await Nat.reschedule([]);
    return;
  }
  final raw = <List<Object>>[];
  DateTime? gun(String? iso, {int back = 0}) {
    final d = DateTime.tryParse(iso ?? '');
    return d == null ? null : DateTime(d.year, d.month, d.day, 9).subtract(Duration(days: back));
  }

  void ekle(DateTime? t, String ti, String bo) {
    if (t != null) raw.add([t, ti, bo]);
  }

  for (final r in S.belge) {
    final b = '${r['makina'] ?? ''} · ${r['tur'] ?? 'Belge'}';
    ekle(gun(r['bitis'], back: 30), 'Belge süresi 30 gün sonra doluyor', b);
    ekle(gun(r['bitis'], back: 7), 'Belge süresi 7 gün sonra doluyor', b);
    ekle(gun(r['bitis']), 'Belge süresi bugün doluyor', b);
  }
  S.soz.forEach((k, v) {
    final c = S.cust[k];
    if (c == null || c.kalan <= 0.5 || v.length < 10) return;
    ekle(gun(v.substring(0, 10)), 'Ödeme sözü günü', '${c.name} · ${tl(c.kalan)}');
  });
  for (final c in S.cust.values) {
    if (c.kalan > 0.5 && c.oldest != null) {
      ekle(gun(c.oldest, back: -S.alacakGun), '${S.alacakGun} günü doldu', '${c.name} · ${tl(c.kalan)} hâlâ ödenmedi');
    }
  }
  for (final b in S.bakimDurum) {
    if (b.gun > 0) ekle(gun(b.r['tarih'], back: -b.gun.round()), 'Bakım zamanı', '${b.makina} · ${b.tur}');
  }
  final now = DateTime.now();
  final fut = raw.where((e) => (e[0] as DateTime).isAfter(now)).toList()..sort((a, b) => (a[0] as DateTime).compareTo(b[0] as DateTime));
  final l = <NotifItem>[];
  for (var i = 0; i < fut.length && i < 60; i++) {
    l.add(NotifItem(1000 + i, fut[i][0] as DateTime, fut[i][1] as String, fut[i][2] as String));
  }
  await Nat.reschedule(l);
}


// ============================ YAZDIRMA ============================
Future<void> yazdir(BuildContext c, Rep r, String slug) async {
  if (!Nat.print) {
    if (c.mounted) msg(c, 'Bu sürümde yazdırma yok (temel sürüm). PDF olarak kaydedip yazdırabilirsiniz.');
    return;
  }
  try {
    final ok = await Nat.printPdf(await toPdf(r), slug);
    if (!ok && c.mounted) msg(c, 'Yazdırma iptal edildi veya başlatılamadı.');
  } catch (e) {
    if (c.mounted) msg(c, 'Hata: $e');
  }
}

// PDF olarak kaydet/paylaş ya da yazdır seçimi
Future<void> pdfCikti(BuildContext c, Rep rep, String slug) async {
  final secim = await showModalBottomSheet<String>(
      context: c,
      builder: (x) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.picture_as_pdf, color: red), title: const Text('PDF olarak kaydet / paylaş'), onTap: () => Navigator.pop(x, 'pdf')),
              ListTile(leading: const Icon(Icons.print), title: const Text('Yazıcıya yazdır'), onTap: () => Navigator.pop(x, 'print')),
            ]),
          ));
  if (secim == null) return;
  if (secim == 'print') {
    if (c.mounted) await yazdir(c, rep, slug);
    return;
  }
  try {
    final pth = await shareBytes(await toPdf(rep), '$slug.pdf');
    if (pth != null && c.mounted) msg(c, 'İndirilenler klasörüne kaydedildi: $pth');
  } catch (e) {
    if (c.mounted) msg(c, 'Hata: $e');
  }
}
// ============================ EŞİTLEME GÖSTERGESİ ============================
class BulutSeridi extends StatelessWidget {
  const BulutSeridi({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
      valueListenable: bulutDurum,
      builder: (c, d, _) {
        if (d.isEmpty) return const SizedBox();
        final (IconData ic, Color col, String t) = switch (d) {
          'kaydedildi' => (Icons.cloud_done, green, 'Buluta kaydedildi'),
          'gonderiliyor' => (Icons.cloud_upload, blue, 'Gönderiliyor…'),
          'bekliyor' => (Icons.cloud_off, orange, 'Buluta gitmedi, tekrar denenecek'),
          'cevrimdisi' => (Icons.cloud_off, orange, 'Çevrimdışı açıldı'),
          'gitmedi' => (Icons.error, red, 'Buluta gitmedi. Sayfayı yenileyin'),
          'hata' => (Icons.error, red, 'Kaydedilemedi! Yedek alın'),
          _ => (Icons.cloud_off, grey, 'Eşitleme kapalı: yalnızca bu cihazda'),
        };
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(ic, size: 13, color: col),
            const SizedBox(width: 4),
            Flexible(child: Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 10.5, color: col, fontWeight: FontWeight.w600))),
          ]),
        );
      });
}

// ============================ ÇÖP KUTUSU / GEÇMİŞ / ARAMA ============================
const listeAd = {'isler': 'İş / tahsilat', 'giderler': 'Gider', 'mazot': 'Mazot', 'bakim': 'Bakım', 'personel': 'Personel', 'belge': 'Belge', 'avans': 'Avans', 'puantaj': 'Puantaj', 'notlar': 'Not'};

const alanAd = {
  'musteri': 'Müşteri', 'tarih': 'Tarih', 'makina': 'Makina', 'miktar': 'Saat / sefer', 'ucret': 'Birim ücret', 'alinan': 'Alınan', 'aciklama': 'Açıklama',
  'kalem': 'Kalem', 'tutar': 'Tutar', 'litre': 'Litre', 'tur': 'Tür', 'operator': 'Operatör', 'santiye': 'Şantiye', 'malzeme': 'Malzeme', 'kdv': 'KDV',
  'kdv_oran': 'KDV oranı', 'ad': 'Ad', 'gorev': 'Görev', 'tel': 'Telefon', 'bitis': 'Bitiş', 'not': 'Not', 'kmak': 'Gider makinası', 'tip': 'Gider türü', 'mz': 'Mazot ödemesi', 'metin': 'Not', 'bitti': 'Tamamlandı', 'indirim': 'İndirim', 'fatura': 'Fatura (tamamı)', 'fatura_tutar': 'Faturalanan tutar', 'fatura_no': 'Fatura no', 'fatura_yok': 'Fatura kesilmeyecek', 'fatura_kdv': 'Faturada eklenen KDV'
};

String kayitOzet(String liste, R r) {
  final ad = ['metin', 'musteri', 'kalem', 'makina', 'ad', 'tur'].map((k) => r[k] ?? '').firstWhere((v) => v.isNotEmpty, orElse: () => '');
  final tutar = liste == 'isler' && indirimTutar(r) > 0 ? 'İndirim ${tl(indirimTutar(r))}' : liste == 'isler' ? (borc(r) > 0 ? tl(borc(r)) : tl(toD(r['alinan']))) : (toD(r['tutar']) > 0 ? tl(toD(r['tutar'])) : ((r['litre'] ?? '').isEmpty ? '' : '${r['litre']} L'));
  return [listeAd[liste] ?? liste, ad, dshow(r['tarih']), tutar].where((e) => e.isNotEmpty).join(' · ');
}

class CopPage extends StatefulWidget {
  const CopPage({super.key});
  @override
  State<CopPage> createState() => _CopState();
}

class _CopState extends State<CopPage> {
  final secili = <String>{};

  Future<void> _kaliciSil(List<R> l) async {
    final ok = await showDialog<bool>(
        context: context,
        builder: (d) => AlertDialog(title: Text('${l.length} kayıt kalıcı olarak silinsin mi?'), content: const Text('Bu işlem geri alınamaz.'), actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: red), onPressed: () => Navigator.pop(d, true), child: const Text('Sil')),
            ]));
    if (ok != true) return;
    for (final x in l) {
      S.copKalici(x);
      secili.remove(x['id']);
    }
    S.commit();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = S.cop.reversed.toList();
        final sec = l.where((x) => secili.contains(x['id'])).toList();
        final hepsi = l.isNotEmpty && sec.length == l.length;
        return Scaffold(
          appBar: AppBar(title: const Text('Çöp kutusu')),
          bottomNavigationBar: l.isEmpty
              ? null
              : SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 12, 8),
                    child: Row(children: [
                      Checkbox(
                          value: hepsi,
                          onChanged: (_) => setState(() {
                                secili.clear();
                                if (!hepsi) secili.addAll(l.map((x) => x['id'] ?? ''));
                              })),
                      const Expanded(child: Text('Tümünü seç')),
                      FilledButton.icon(
                          style: FilledButton.styleFrom(backgroundColor: red),
                          onPressed: sec.isEmpty ? null : () => _kaliciSil(sec),
                          icon: const Icon(Icons.delete_forever),
                          label: Text('Sil (${sec.length})')),
                    ]),
                  ),
                ),
          body: l.isEmpty
              ? const EmptyState('Çöp kutusu boş. Silinen kayıtlar 30 gün burada kalır.', icon: Icons.delete_outline)
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: l.length,
                  itemBuilder: (_, n) {
                    final x = l[n];
                    final r = R.from(jsonDecode(x['veri']!) as Map);
                    final kalan = 30 - daysSince(x['zaman']);
                    final id = x['id'] ?? '';
                    return Box(
                      pad: const EdgeInsets.fromLTRB(4, 8, 12, 8),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Checkbox(value: secili.contains(id), onChanged: (v) => setState(() => v == true ? secili.add(id) : secili.remove(id))),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(kayitOzet(x['liste']!, r), style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text('Silindi: ${zamanGoster(x['zaman'])} · $kalan gün sonra kalıcı silinir', style: const TextStyle(fontSize: 12, color: grey)),
                            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                              TextButton(onPressed: () => _kaliciSil([x]), child: const Text('Kalıcı sil', style: TextStyle(color: red))),
                              FilledButton.tonal(onPressed: () => S.copGeriAl(x), child: const Text('Geri al')),
                            ]),
                          ]),
                        ),
                      ]),
                    );
                  }),
        );
      });
}

class GecmisPage extends StatelessWidget {
  const GecmisPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = S.gecmis.reversed.toList();
        return Scaffold(
          appBar: AppBar(title: const Text('Kayıt geçmişi')),
          body: l.isEmpty
              ? const EmptyState('Henüz geçmiş yok. Bundan sonraki ekleme, değiştirme ve silmeler burada görünür.', icon: Icons.history)
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: l.length,
                  itemBuilder: (_, n) {
                    final x = l[n];
                    final (String ad, Color col) = switch (x['islem']) { 'ekle' => ('Eklendi', green), 'sil' => ('Silindi', red), _ => ('Değişti', orange) };
                    return Box(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [Pill(ad, col), const SizedBox(width: 8), Text(zamanGoster(x['zaman']), style: const TextStyle(fontSize: 12, color: grey))]),
                        const SizedBox(height: 4),
                        Text(x['ozet'] ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
                        if ((x['fark'] ?? '').isNotEmpty) Text(x['fark']!, style: const TextStyle(fontSize: 12.5, color: grey)),
                      ]),
                    );
                  }),
        );
      });
}

class GenelAramaPage extends StatefulWidget {
  const GenelAramaPage({super.key});
  @override
  State<GenelAramaPage> createState() => _AramaState();
}

class _AramaState extends State<GenelAramaPage> {
  String q = '';

  bool _uyar(Iterable<String> alanlar) {
    final metin = norm(alanlar.join(' '));
    return norm(q).split(' ').every(metin.contains);
  }

  Widget _satir(IconData ic, String t, String alt, VoidCallback onTap) => Box(
        pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        bottom: 6,
        onTap: onTap,
        child: Row(children: [
          Icon(ic, size: 20, color: inkNavy),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(t, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (alt.isNotEmpty) Text(alt, style: const TextStyle(fontSize: 12, color: grey)),
            ]),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final out = <Widget>[];
        void grup(String ad, List<Widget> w) {
          if (w.isEmpty) return;
          out.add(secTitle('$ad (${w.length})'));
          out.addAll(w.take(50));
          if (w.length > 50) out.add(const Text('İlk 50 sonuç gösteriliyor, aramayı daraltın.', style: TextStyle(color: grey, fontSize: 12)));
        }

        List<R> bul(List<R> l) => l.where((r) => _uyar([...r.entries.where((e) => e.key != 'id' && e.key != 'pid').map((e) => e.value), dshow(r['tarih'])])).toList()..sort((a, b) => cmpDate(b, a));

        if (q.trim().length >= 2) {
          grup('Notlar', [for (final r in bul(S.notlar)) _satir(Icons.checklist, r['metin'] ?? '', dshow(r['tarih']), () => editRec(c, S.notlar, 'not', notFl, rec: r))]);
          grup('Müşteriler', [for (final n in S.musteriler.where((n) => _uyar([n, S.telefon[norm(n)] ?? '']))) _satir(Icons.person, n, 'Kalan ${tl(S.cust[norm(n)]?.kalan ?? 0)}', () => push(c, MusteriDetay(n)))]);
          grup('Makinalar', [for (final n in S.makinalar.where((n) => _uyar([n]))) _satir(Icons.precision_manufacturing, n, '', () => push(c, MakinaDetay(n)))]);
          grup('İş ve tahsilat', [for (final r in bul(S.isler)) jobRec(c, r)]);
          grup('Giderler', [for (final r in bul(S.giderler)) _satir(Icons.receipt_long, '${r['kalem'] ?? ''} · ${tl(toD(r['tutar']))}', '${dshow(r['tarih'])} ${r['aciklama'] ?? ''}', () => editRec(c, S.giderler, 'gider', giderFl(), rec: r))]);
          grup('Mazot', [for (final r in bul(S.mazot)) _satir(Icons.local_gas_station, '${mKey(r)} · ${r['litre'] ?? '0'} L', '${dshow(r['tarih'])} ${r['aciklama'] ?? ''}', () => editRec(c, S.mazot, 'mazot kaydı', mazotFl(), rec: r))]);
          grup('Bakım', [for (final r in bul(S.bakim)) bakimRec(c, r)]);
          grup('Personel', [for (final r in bul(S.personel)) _satir(Icons.badge, r['ad'] ?? '', r['gorev'] ?? '', () => editRec(c, S.personel, 'personel', personFl, rec: r))]);
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Genel arama')),
          body: Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => q = v),
                decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'İsim, makina, tarih, tutar…', border: OutlineInputBorder(borderRadius: BorderRadius.circular(14))),
              ),
            ),
            Expanded(
              child: q.trim().length < 2
                  ? const EmptyState('En az 2 harf yazın', icon: Icons.search)
                  : (out.isEmpty ? const EmptyState('Sonuç bulunamadı') : ListView(padding: const EdgeInsets.fromLTRB(12, 0, 12, 40), children: out)),
            ),
          ]),
        );
      });
}

// Aynı gün, aynı kişi/kalem ve aynı tutarla girilmiş kayıt
R? benzerKayit(List<R> list, R n) {
  bool ayni(R r, String k) => norm(r[k] ?? '') == norm(n[k] ?? '');
  bool sayi(double a, double b) => (a - b).abs() < 0.01;
  for (final r in list) {
    if (!ayni(r, 'tarih')) continue;
    if (identical(list, S.isler)) {
      if ((borc(n) > 0 || toD(n['alinan']) > 0) && ayni(r, 'musteri') && sayi(borc(r), borc(n)) && sayi(toD(r['alinan']), toD(n['alinan']))) return r;
    } else if (identical(list, S.giderler)) {
      if (toD(n['tutar']) > 0 && ayni(r, 'kalem') && sayi(toD(r['tutar']), toD(n['tutar']))) return r;
    } else if (identical(list, S.mazot)) {
      if (toD(n['litre']) > 0 && ayni(r, 'tur') && ayni(r, 'makina') && sayi(toD(r['litre']), toD(n['litre']))) return r;
    }
  }
  return null;
}

// ============================ NOTLAR ============================
const List<Fld> notFl = [Fld('metin', 'Not / yapılacak iş', 'm'), Fld('tarih', 'Hatırlatma tarihi', 'd')];

class NotlarPage extends StatelessWidget {
  const NotlarPage({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final l = [...S.notlar]..sort((a, b) {
            final x = (a['bitti'] == '1' ? 1 : 0) - (b['bitti'] == '1' ? 1 : 0);
            return x != 0 ? x : cmpDate(a, b);
          });
        return Scaffold(
          appBar: AppBar(title: const Text('Notlar ve yapılacaklar')),
          floatingActionButton: FloatingActionButton(onPressed: () => editRec(c, S.notlar, 'not', notFl), child: const Icon(Icons.add)),
          body: l.isEmpty
              ? const EmptyState('Henüz not yok. Sağ alttaki + ile ekleyin.', icon: Icons.checklist)
              : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
                  for (final r in l)
                    Box(
                      pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                      onTap: () => editRec(c, S.notlar, 'not', notFl, rec: r),
                      child: Row(children: [
                        Checkbox(
                            value: r['bitti'] == '1',
                            onChanged: (v) {
                              r['bitti'] = v == true ? '1' : '';
                              S.commit();
                            }),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r['metin'] ?? '', style: TextStyle(fontWeight: FontWeight.w600, decoration: r['bitti'] == '1' ? TextDecoration.lineThrough : null)),
                            Text(dshow(r['tarih']), style: TextStyle(fontSize: 12, color: r['bitti'] != '1' && gunKala(r['tarih']) <= 0 ? red : grey)),
                          ]),
                        ),
                      ]),
                    ),
                ]),
        );
      });
}

// ============================ HESAP KAPATMA / İNDİRİM ============================
const List<Fld> indirimFl = [Fld('tarih', 'Tarih', 'd'), Fld('indirim', 'İndirim tutarı (₺)', 'n'), Fld('aciklama', 'Açıklama', 'm')];

Future<void> hesapKapat(BuildContext c, String name, double kalan) async {
  final res = await showForm(c, '$name · kalan ${tl(kalan)}', const [Fld('tarih', 'Tarih', 'd'), Fld('alinan', 'Şimdi alınan tutar (₺), yoksa boş', 'n')], {});
  if (res == null || !c.mounted) return;
  final alinan = toD(res['alinan']);
  final fark = double.parse((kalan - alinan).toStringAsFixed(2));
  if (fark > 0) {
    final ok = await showDialog<bool>(
        context: c,
        builder: (d) => AlertDialog(title: const Text('Hesap kapatılsın mı?'), content: Text('Alınan: ${tl(alinan)}\nİndirim yazılacak: ${tl(fark)}\n\nMüşterinin borcu sıfırlanır.'), actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Kapat')),
            ]));
    if (ok != true) return;
  }
  final tarih = res['tarih'] ?? todayIso();
  if (alinan > 0) S.isler.add({'id': S.id(), 'musteri': name, 'tarih': tarih, 'alinan': f2(alinan), 'aciklama': 'Tahsilat'});
  if (fark > 0) S.isler.add({'id': S.id(), 'musteri': name, 'tarih': tarih, 'indirim': f2(fark), 'aciklama': 'İndirim (hesap kapatma)'});
  S.commit();
}

// ============================ FATURA TAKİBİ ============================
Future<void> faturaEkle(BuildContext c, R r) => faturaKes(c, [r]);

// Bir veya birkaç işe fatura keser; istenirse KDV ekleyip iş tutarını artırır
Future<void> faturaKes(BuildContext c, List<R> isler) async {
  final kalanlar = [for (final r in isler) borc(r) - faturaKesilen(r)];
  final tek = isler.length == 1;
  final kdvsiz = isler.where((r) => r['kdv'] != '1').length; // KDV eklenebilecek işler
  final tutarC = TextEditingController(text: tek ? BinlikFmt.goster(f2(kalanlar.first)) : '');
  final oranC = TextEditingController(text: S.ayar['kdv_oran'] ?? '20');
  var kdvEkle = false;
  // Her iş için (fatura matrahı, eklenecek KDV)
  List<(double, double)> hesap() {
    final oran = toD(oranC.text);
    return [
      for (var i = 0; i < isler.length; i++)
        () {
          var t = tek ? toD(BinlikFmt.duz(tutarC.text)) : kalanlar[i];
          if (t > kalanlar[i]) t = kalanlar[i];
          if (t < 0) t = 0.0;
          final k = kdvEkle && isler[i]['kdv'] != '1' ? (t * oran).roundToDouble() / 100 : 0.0;
          return (t, k);
        }()
    ];
  }

  final ok = await showDialog<bool>(
      context: c,
      builder: (d) => StatefulBuilder(builder: (d, yenile) {
            final h = hesap();
            final matrah = h.fold<double>(0.0, (a, x) => a + x.$1);
            final kdv = h.fold<double>(0.0, (a, x) => a + x.$2);
            return AlertDialog(
              title: Text(tek ? 'Fatura kes' : '${isler.length} işe fatura kes'),
              content: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(isler.first['musteri'] ?? 'Belirsiz', style: const TextStyle(fontWeight: FontWeight.w700)),
                  if (tek)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TextField(
                          controller: tutarC,
                          inputFormatters: [BinlikFmt()],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          onChanged: (_) => yenile(() {}),
                          decoration: InputDecoration(labelText: 'Fatura tutarı (₺)', helperText: 'Faturasız kalan: ${tl(kalanlar.first)}', border: const OutlineInputBorder())),
                    ),
                  if (kdvsiz > 0)
                    CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: const Text('KDV ekle (fiyat artar)'),
                        value: kdvEkle,
                        onChanged: (v) => yenile(() => kdvEkle = v == true)),
                  if (kdvEkle)
                    TextField(
                        controller: oranC,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => yenile(() {}),
                        decoration: const InputDecoration(labelText: 'KDV oranı (%)', border: OutlineInputBorder())),
                  if (kdvsiz < isler.length) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${isler.length - kdvsiz} işte KDV zaten var, tekrar eklenmez.', style: const TextStyle(fontSize: 12, color: grey))),
                  const SizedBox(height: 10),
                  Text('Tutar: ${tl(matrah)}'),
                  if (kdv > 0) Text('Eklenen KDV: ${tl(kdv)}', style: const TextStyle(color: orange)),
                  Text('Fatura toplamı: ${tl(matrah + kdv)}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                ]),
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Vazgeç')),
                FilledButton(onPressed: matrah > 0 ? () => Navigator.pop(d, true) : null, child: const Text('Fatura kes')),
              ],
            );
          }));
  if (ok != true || !c.mounted) return;
  final h = hesap();
  const alanlar = ['fatura', 'fatura_tutar', 'fatura_kdv'];
  final eski = [
    for (final r in isler) {for (final k in alanlar) k: r[k] ?? ''}
  ];
  for (var i = 0; i < isler.length; i++) {
    final r = isler[i];
    final (t, k) = h[i];
    if (t <= 0) continue;
    final onceki = faturaKesilen(r);
    if (k > 0) r['fatura_kdv'] = f2(toD(r['fatura_kdv']) + k);
    r['fatura_tutar'] = f2(onceki + t + k);
    if (onceki + t + k >= borc(r) - 0.5) r['fatura'] = '1';
  }
  if (kdvEkle) S.ayar['kdv_oran'] = oranC.text.trim();
  S.commit();
  ScaffoldMessenger.of(c).showSnackBar(SnackBar(
      content: Text('${isler.length} işe fatura kesildi'),
      duration: const Duration(seconds: 6),
      action: SnackBarAction(
          label: 'GERİ AL',
          onPressed: () {
            for (var i = 0; i < isler.length; i++) {
              isler[i].addAll(eski[i]);
            }
            S.commit();
          })));
}

class FaturaPage extends StatefulWidget {
  const FaturaPage({super.key});
  @override
  State<FaturaPage> createState() => _FaturaState();
}

class _FaturaState extends State<FaturaPage> {
  int sekme = 0; // 0 = fatura bekleyen, 1 = faturası kesilen
  String q = '';
  final secili = <String>{};

  List<List<R>> _grupla(List<R> l) {
    final g = <String, List<R>>{};
    for (final r in l) {
      (g[norm(r['musteri'] ?? '')] ??= []).add(r);
    }
    return g.values.toList();
  }

  bool _uyar(R r) {
    if (q.trim().isEmpty) return true;
    final metin = norm('${r['musteri'] ?? ''} ${r['makina'] ?? ''} ${dshow(r['tarih'])} ${r['santiye'] ?? ''} ${r['aciklama'] ?? ''}');
    return norm(q).split(' ').every(metin.contains);
  }

  Future<void> _kes(BuildContext c, List<R> l) async {
    await faturaKes(c, l);
    if (mounted) setState(() => secili.removeAll(l.map((r) => r['id'])));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final bas = S.ayar['fatura_bas'] ?? '';
        final tum = S.isler.where((r) => borc(r) > 0 && r['fatura_yok'] != '1' && (r['tarih'] ?? '').compareTo(bas) >= 0 && _uyar(r)).toList()..sort((a, b) => cmpDate(b, a));
        final l = tum.where((r) => sekme == 0 ? borc(r) - faturaKesilen(r) > 0.5 : faturaKesilen(r) > 0).toList();
        final toplam = sum(l, (r) => sekme == 0 ? borc(r) - faturaKesilen(r) : faturaKesilen(r));
        final gruplar = _grupla(l);
        return Scaffold(
          appBar: AppBar(title: const Text('Fatura takibi')),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
            Padding(padding: const EdgeInsets.only(bottom: 10), child: searchBox((v) => setState(() => q = v), 'Müşteri, makina, tarih ara…')),
            Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('Fatura bekleyen'), selected: sekme == 0, onSelected: (_) => setState(() => sekme = 0)),
              ChoiceChip(label: const Text('Kesilen'), selected: sekme == 1, onSelected: (_) => setState(() => sekme = 1)),
              ActionChip(
                  avatar: const Icon(Icons.event, size: 16),
                  label: Text(bas.isEmpty ? 'Tüm tarihler' : '${dshow(bas)} sonrası'),
                  onPressed: () async {
                    final d = await showDatePicker(context: c, initialDate: DateTime.tryParse(bas) ?? DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2040), helpText: 'Şu tarihten itibaren takip et');
                    if (d == null) return;
                    S.ayar['fatura_bas'] = d.toIso8601String().substring(0, 10);
                    S.commit();
                  }),
              if (bas.isNotEmpty)
                ActionChip(
                    label: const Text('Tarihi kaldır'),
                    onPressed: () {
                      S.ayar.remove('fatura_bas');
                      S.commit();
                    }),
            ]),
            const SizedBox(height: 8),
            Box(child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [two(tl(toplam), sekme == 0 ? 'faturasız tutar' : 'faturalanan', ac: sekme == 0 ? red : green), two('${l.length}', 'iş')])),
            if (l.isEmpty) const EmptyState('Bu listede iş yok'),
            for (final g in gruplar.take(40)) ...[
              secTitle('${g.first['musteri'] ?? 'Belirsiz'} · ${tl(sum(g, (r) => sekme == 0 ? borc(r) - faturaKesilen(r) : faturaKesilen(r)))}'),
              if (sekme == 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Builder(builder: (bc) {
                    final sec = g.where((r) => secili.contains(r['id'])).toList();
                    return Row(children: [
                      Expanded(child: FilledButton(onPressed: sec.isEmpty ? null : () => _kes(c, sec), child: Text('Seçilenlere kes (${sec.length})'))),
                      const SizedBox(width: 8),
                      Expanded(child: OutlinedButton(onPressed: () => _kes(c, g), child: Text('Hepsine kes (${g.length})'))),
                    ]);
                  }),
                ),
              for (final r in g.take(50))
                Box(
                  pad: const EdgeInsets.fromLTRB(4, 6, 10, 6),
                  bottom: 6,
                  onTap: () => push(c, IsDetayPage(r['id'] ?? '')),
                  child: Row(children: [
                    if (sekme == 0)
                      Checkbox(value: secili.contains(r['id']), onChanged: (v) => setState(() => v == true ? secili.add(r['id'] ?? '') : secili.remove(r['id'])))
                    else
                      const SizedBox(width: 10),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${dshow(r['tarih'])} · ${r['makina'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('iş ${tl(borc(r))}${kdvTutar(r) > 0 ? ' (KDV ${tl(kdvTutar(r))})' : ''}${faturaKesilen(r) > 0 ? ' · kesilen ${tl(faturaKesilen(r))}' : ''}', style: const TextStyle(fontSize: 12, color: grey)),
                      ]),
                    ),
                    if (sekme == 0) TextButton(onPressed: () => _kes(c, [r]), child: const Text('Kes')),
                  ]),
                ),
              if (g.length > 50) Text('+ ${g.length - 50} iş daha ("Hepsine kes" bunları da kapsar)', style: const TextStyle(color: grey, fontSize: 12)),
            ],
            if (gruplar.length > 40) const Text('İlk 40 müşteri gösteriliyor, arama veya tarih ile daraltın.', style: TextStyle(color: grey, fontSize: 12)),
          ]),
        );
      });
}

// ============================ MAKİNA BOŞ GÜN RAPORU ============================
class BosGunPage extends StatefulWidget {
  const BosGunPage({super.key});
  @override
  State<BosGunPage> createState() => _BosGunState();
}

class _BosGunState extends State<BosGunPage> {
  DateTime ay = DateTime(DateTime.now().year, DateTime.now().month);
  bool yillik = false;
  final secili = <String>{}; // boş = tüm makinalar

  bool get sonDonem => yillik ? ay.year >= DateTime.now().year : (ay.year == DateTime.now().year && ay.month == DateTime.now().month);
  List<String> get makinalar => S.makinalar.where((n) => secili.isEmpty || secili.contains(n)).toList();
  // Yıllıkta seçili yılın bugüne kadarki ayları
  List<int> get aylarListe => yillik ? [for (var i = 1; i <= (ay.year == DateTime.now().year ? DateTime.now().month : 12); i++) i] : [ay.month];
  int gunSayisi(int mo) {
    final now = DateTime.now();
    return (ay.year == now.year && mo == now.month) ? now.day : DateTime(ay.year, mo + 1, 0).day;
  }

  bool pazarMi(int mo, int g) => DateTime(ay.year, mo, g).weekday == DateTime.sunday;

  List<int> _bosGunler(String name, int mo) {
    final on = '${ay.year}-${mo.toString().padLeft(2, '0')}';
    final calisti = <int>{
      for (final r in S.isler)
        if (norm(r['makina'] ?? '') == norm(name) && (r['tarih'] ?? '').startsWith(on) && (r['tarih'] ?? '').length >= 10) int.tryParse(r['tarih']!.substring(8, 10)) ?? 0
    };
    return [
      for (var g = 1; g <= gunSayisi(mo); g++)
        if (!calisti.contains(g)) g
    ];
  }

  // Çalışılan, boş ve boş pazar sayısı
  (int, int, int) _toplam(String name) {
    var dolu = 0, bos = 0, pazar = 0;
    for (final mo in aylarListe) {
      final b = _bosGunler(name, mo);
      final p = b.where((g) => pazarMi(mo, g)).length;
      dolu += gunSayisi(mo) - b.length;
      bos += b.length - p; // boş sayısına pazarlar girmez
      pazar += p;
    }
    return (dolu, bos, pazar);
  }

  // Dönemdeki toplam pazar sayısı (bugüne kadar)
  int _pazarSayisi(int mo) => [for (var g = 1; g <= gunSayisi(mo); g++) if (pazarMi(mo, g)) g].length;
  int get toplamPazar => aylarListe.fold<int>(0, (a, mo) => a + _pazarSayisi(mo));

  int _bosPazar(String name, int mo) => _bosGunler(name, mo).where((g) => pazarMi(mo, g)).length;
  int _bosSayisi(String name, int mo) => _bosGunler(name, mo).length - _bosPazar(name, mo);

  String _gunMetni(int mo, List<int> bos) => bos.map((g) => pazarMi(mo, g) ? '$kirmiziIm$g' : '$g').join(', ');

  Rep _rapor() {
    final rows = <List<Object>>[];
    var calisan = 0, bosT = 0, pazarT = 0;
    for (final name in makinalar) {
      final (dolu, bos, pazar) = _toplam(name);
      calisan += dolu;
      bosT += bos;
      pazarT += pazar;
      rows.add([name, '$dolu', '$pazar', '$bos', if (!yillik) _gunMetni(ay.month, _bosGunler(name, ay.month))]);
    }
    return Rep('Boş Gün Raporu', ['Makina', 'Çalıştı', 'Pazar', 'Boş', if (!yillik) 'Boş günler'], rows,
        sub: '${yillik ? '${ay.year} yılı' : '${aylar[ay.month]} ${ay.year}'} · Toplam pazar: $toplamPazar · kırmızı günler pazar',
        foot: ['TOPLAM', '$calisan', '$pazarT', '$bosT', if (!yillik) ''],
        extra: [
          if (yillik)
            for (final name in makinalar)
              Rep(name, ['Ay', 'Çalıştı', 'Pazar', 'Boş', 'Boş günler'], [
                for (final mo in aylarListe) [aylar[mo], '${gunSayisi(mo) - _bosGunler(name, mo).length}', '${_bosPazar(name, mo)}', '${_bosSayisi(name, mo)}', _gunMetni(mo, _bosGunler(name, mo))]
              ], sub: '${ay.year} yılı · Toplam pazar: $toplamPazar · kırmızı günler pazar'),
        ]);
  }

  void _paylas(BuildContext c) => exportSheet(c, 'Boş gün raporu', (a, b) => _rapor());

  void _kaydir(int yon) {
    final now = DateTime.now();
    var d = yillik ? DateTime(ay.year + yon, ay.month) : DateTime(ay.year, ay.month + yon);
    if (d.isAfter(now)) d = DateTime(now.year, now.month);
    setState(() => ay = d);
  }

  Widget _gunler(String baslik, int mo, List<int> bos) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text.rich(TextSpan(style: const TextStyle(fontSize: 12, color: grey), children: [
          TextSpan(text: baslik, style: const TextStyle(fontWeight: FontWeight.w700)),
          for (var j = 0; j < bos.length; j++) ...[
            TextSpan(text: '${bos[j]}', style: pazarMi(mo, bos[j]) ? const TextStyle(color: red, fontWeight: FontWeight.w800) : null),
            if (j < bos.length - 1) const TextSpan(text: ', '),
          ],
        ])),
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final kartlar = <Widget>[];
        for (final name in makinalar) {
          final (dolu, bos, pazar) = _toplam(name);
          kartlar.add(Box(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15))),
                Text('Çalıştı $dolu · Pazar $pazar · Boş $bos', style: TextStyle(fontWeight: FontWeight.w700, color: bos > dolu ? red : green)),
              ]),
              const SizedBox(height: 6),
              LinearProgressIndicator(value: dolu + bos == 0 ? 0.0 : dolu / (dolu + bos), minHeight: 6, color: green, backgroundColor: red.withAlpha(50)),
              for (final mo in aylarListe)
                if (_bosGunler(name, mo).isNotEmpty) _gunler(yillik ? '${aylar[mo]} (${_bosSayisi(name, mo)}): ' : 'Boş günler: ', mo, _bosGunler(name, mo)),
            ]),
          ));
        }
        return Scaffold(
          appBar: AppBar(title: const Text('Boş gün raporu'), actions: [
            IconButton(icon: const Icon(Icons.picture_as_pdf), tooltip: 'PDF / Excel', onPressed: kartlar.isEmpty ? null : () => _paylas(c)),
          ]),
          body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), children: [
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
              ChoiceChip(label: const Text('Aylık'), selected: !yillik, onSelected: (_) => setState(() => yillik = false)),
              ChoiceChip(label: const Text('Yıllık'), selected: yillik, onSelected: (_) => setState(() => yillik = true)),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => _kaydir(-1)),
              Text(yillik ? '${ay.year}' : '${aylar[ay.month]} ${ay.year}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              IconButton(icon: const Icon(Icons.chevron_right), onPressed: sonDonem ? null : () => _kaydir(1)),
            ]),
            Wrap(spacing: 6, runSpacing: 4, children: [
              FilterChip(label: const Text('Tümü'), selected: secili.isEmpty, onSelected: (_) => setState(secili.clear)),
              for (final n in S.makinalar) FilterChip(label: Text(n), selected: secili.contains(n), onSelected: (v) => setState(() => v ? secili.add(n) : secili.remove(n))),
            ]),
            const SizedBox(height: 10),
            Center(child: Text('Dönemde toplam $toplamPazar pazar', style: const TextStyle(color: red, fontWeight: FontWeight.w700))),
            const SizedBox(height: 8),
            if (kartlar.isEmpty) const EmptyState('Henüz makina yok', icon: Icons.precision_manufacturing),
            ...kartlar,
            if (kartlar.isNotEmpty) Padding(padding: const EdgeInsets.only(bottom: 10), child: FilledButton.icon(onPressed: () => _paylas(c), icon: const Icon(Icons.picture_as_pdf), label: const Text('PDF / Excel al'))),
            const Text('Bir günde o makinaya iş kaydı varsa "çalıştı" sayılır. Birkaç günlük işi tek kayıtla girdiyseniz yalnızca kayıt tarihi sayılır.', style: TextStyle(color: grey, fontSize: 12)),
          ]),
        );
      });
}

// ---- Günün sözü (atasözleri), her gün sıradaki gösterilir ----
const _sozler = [
  'Damlaya damlaya göl olur.',
  'Sabreden derviş muradına ermiş.',
  'İşleyen demir pas tutmaz.',
  'Emek olmadan yemek olmaz.',
  'Ak akçe kara gün içindir.',
  'Ayağını yorganına göre uzat.',
  'Bugünün işini yarına bırakma.',
  'Tatlı dil yılanı deliğinden çıkarır.',
  'Bir elin nesi var, iki elin sesi var.',
  'Acele işe şeytan karışır.',
  'Ne ekersen onu biçersin.',
  'Güneş girmeyen eve doktor girer.',
  'Sakla samanı, gelir zamanı.',
  'Dost kara günde belli olur.',
  'Söz gümüşse sükût altındır.',
  'Borç yiğidin kamçısıdır.',
  'Az veren candan, çok veren maldan.',
  'Taşıma su ile değirmen dönmez.',
  'Yuvarlanan taş yosun tutmaz.',
  'Bin bilsen de bir bilene danış.',
  'İki dinle, bir söyle.',
  'Komşu komşunun külüne muhtaçtır.',
  'Körle yatan şaşı kalkar.',
  'Üzüm üzüme baka baka kararır.',
  'Ağaç yaşken eğilir.',
  'Erken kalkan yol alır.',
  'Kaz gelecek yerden tavuk esirgenmez.',
  'Sütten ağzı yanan yoğurdu üfleyerek yer.',
  'Görünen köy kılavuz istemez.',
  'Çok gezen çok bilir.',
  'Her yokuşun bir inişi vardır.',
  'Sora sora Bağdat bulunur.',
  'Gülü seven dikenine katlanır.',
  'Bal tutan parmağını yalar.',
  'Nerede birlik, orada dirlik.',
  'Akıl yaşta değil baştadır.',
  'Hazıra dağ dayanmaz.',
  'Sabrın sonu selamettir.',
  'Zahmetsiz rahmet olmaz.',
  'Aç tavuk kendini buğday ambarında görür.',
  'Ağır ol da molla desinler.',
  'Alet işler, el övünür.',
  'Balık baştan kokar.',
  'Başa gelen çekilir.',
  'Bir fincan kahvenin kırk yıl hatırı vardır.',
  'Can boğazdan gelir.',
  'Denize düşen yılana sarılır.',
  'Dereyi görmeden paçaları sıvama.',
  'El elden üstündür.',
  'Eldeki bir kuş daldaki iki kuştan iyidir.',
  'Fazla mal göz çıkarmaz.',
  'Gençlikte taş taşı, ihtiyarlıkta ye aşı.',
  'Gözden ırak olan gönülden de ırak olur.',
  'Haydan gelen huya gider.',
  'Her işin başı sağlık.',
  'İnsan yedisinde neyse yetmişinde de odur.',
  'İyilik eden iyilik bulur.',
  'Kalp kalbe karşıdır.',
  'Keskin sirke küpüne zarar.',
  'Kervan yolda düzülür.',
  'Lafla peynir gemisi yürümez.',
  'Mart kapıdan baktırır, kazma kürek yaktırır.',
  'Meyve veren ağaç taşlanır.',
  'Minareyi çalan kılıfını hazırlar.',
  'Öfkeyle kalkan zararla oturur.',
  'Pilav yiyen kaşığını yanında taşır.',
  'Rüzgâr eken fırtına biçer.',
  'Son pişmanlık fayda etmez.',
  'Tencere yuvarlanmış, kapağını bulmuş.',
  'Ummadık taş baş yarar.',
  'Vakit nakittir.',
  'Yalancının mumu yatsıya kadar yanar.',
  'Yerinde ağır olan kazanır.',
  'Yiğit lakabıyla anılır.',
  'Zararın neresinden dönülse kârdır.',
  'Bakarsan bağ olur, bakmazsan dağ olur.',
  'Ağlamayan çocuğa meme vermezler.',
  'Çalışan kazanır.',
  'Kazma elin kuyusunu, kazarlar kuyunu.',
  'Misafir umduğunu değil bulduğunu yer.',
  'Ne oldum dememeli, ne olacağım demeli.',
  'Ölçmeden biçme.',
  'Su akarken testiyi doldurmalı.',
  'Terazi var, tartı var; her işin bir vakti var.',
  'Yavaş giden yorulmaz.',
  'Atılan ok geri dönmez.',
  'Baki kalan bu kubbede hoş bir sada imiş.',
  'Doğruluk dost kapısıdır.',
  'Sel gider, kum kalır.',
  'Hamama giren terler.',
];

String gununSozu() {
  final n = DateTime.now();
  final gun = DateTime.utc(n.year, n.month, n.day).difference(DateTime.utc(2026)).inDays;
  return _sozler[gun % _sozler.length];
}

// ============================ BİNLİK AYIRMA ============================
// Ekranda 125.000,5 görünür; kayda 125000.5 olarak yazılır
class BinlikFmt extends TextInputFormatter {
  static String _bicim(String s) {
    final p = s.split(',');
    final tam = p[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (x) => '.');
    return p.length > 1 ? '$tam,${p.sublist(1).join()}' : tam;
  }

  static String goster(String v) {
    final s = v.trim().replaceAll(',', '.');
    if (s.isEmpty || double.tryParse(s) == null) return v;
    return _bicim(s.replaceAll('.', ','));
  }

  static String duz(String v) => v.replaceAll('.', '').replaceAll(',', '.');

  @override
  TextEditingValue formatEditUpdate(TextEditingValue eski, TextEditingValue yeni) {
    var t = yeni.text;
    var imlec = yeni.selection.end < 0 ? t.length : yeni.selection.end;
    final fark = t.length - eski.text.length;
    if (fark == 1 && imlec > 0 && t[imlec - 1] == '.') {
      t = t.replaceRange(imlec - 1, imlec, ','); // nokta tuşu ondalık sayılır
    } else if (fark > 1 && RegExp(r'^\d+\.\d{1,2}$').hasMatch(t)) {
      t = t.replaceAll('.', ','); // yapıştırılan 12.5
    } else if (fark == -1 && imlec > 0 && imlec < eski.text.length && eski.text[imlec] == '.') {
      t = t.replaceRange(imlec - 1, imlec, ''); // ayraç silinirse önündeki rakam da silinir
      imlec--;
    }
    String sade(String s) => s.replaceAll(RegExp(r'[^0-9,]'), '');
    final out = _bicim(sade(t));
    final once = sade(t.substring(0, imlec)).length;
    var yer = 0;
    for (var say = 0; yer < out.length && say < once; yer++) {
      if (out[yer] != '.') say++;
    }
    return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: yer));
  }
}

// ============================ İŞ KAYDI BASILI TUTMA MENÜSÜ ============================
void isMenusu(BuildContext c, R r) {
  final b = borc(r), a = toD(r['alinan']);
  final musteriKalan = S.cust[norm(r['musteri'] ?? '')]?.kalan ?? 0;
  final kalan = (b - a) < musteriKalan ? b - a : musteriKalan;
  showModalBottomSheet(
      context: c,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (x) {
        Widget sec(IconData ic, String ad, VoidCallback f, [Color? renk]) => ListTile(
              leading: Icon(ic, color: renk),
              title: Text(ad),
              onTap: () {
                Navigator.pop(x);
                f();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (b > 0) ...[
                sec(Icons.edit_outlined, 'Düzenle', () => editRec(c, S.isler, 'iş', isFl(), rec: r)),
                sec(Icons.copy_all_outlined, 'Kopyala (yeni iş)', () => editRec(c, S.isler, 'iş', isFl(), defaults: {for (final e in r.entries) if (!{'id', 'alinan', 'tarih', 'aciklama', 'fatura', 'fatura_tutar', 'fatura_no', 'fatura_yok', 'fatura_kdv'}.contains(e.key)) e.key: e.value})),
                if (kalan > 0.5) sec(Icons.payments, 'Tahsil et (${tl(kalan)})', () => editRec(c, S.isler, 'tahsilat', tahsilatFl(), defaults: {'musteri': r['musteri'] ?? '', 'alinan': f2(kalan), 'aciklama': 'Tahsilat'})),
                if (r['fatura_yok'] != '1' && b - faturaKesilen(r) > 0.5) sec(Icons.description_outlined, 'Fatura kes', () => faturaEkle(c, r)),
              ] else if (indirimTutar(r) > 0)
                sec(Icons.edit_outlined, 'Düzenle', () => editRec(c, S.isler, 'indirim', indirimFl, rec: r))
              else
                sec(Icons.receipt_long, 'Tahsilat seçenekleri', () => tahsilatMenu(c, r)),
              sec(Icons.delete_outline, 'Sil', () {
                final i = S.isler.indexOf(r);
                if (i < 0) return;
                final msgr = ScaffoldMessenger.of(c);
                S.isler.removeAt(i);
                S.commit();
                msgr.showSnackBar(SnackBar(
                    content: const Text('Kayıt silindi (30 gün çöp kutusunda)'),
                    duration: const Duration(seconds: 6),
                    action: SnackBarAction(
                        label: 'GERİ AL',
                        onPressed: () {
                          S.isler.insert(i > S.isler.length ? S.isler.length : i, r);
                          S.commit();
                        })));
              }, red),
            ]),
          ),
        );
      });
}

// ============================ ÖZET DÜZENİ ============================
const ozetAdlari = {
  'kartlar': 'Toplam kartları', 'tahsilat': 'Tahsilat pastası', 'gider': 'Gider pastası', 'mazot': 'Mazot kutusu', 'kdv': 'KDV kutusu',
  'karlilik': 'Kârlılık analizi', 'teklif': 'Fiyat teklifi', 'raporlar': 'Raporlar', 'aylik': 'Aylık iş ve gider grafiği',
  'aylikTahsilat': 'Aylık tahsilat', 'kdvAylik': 'Aylık KDV', 'yaslandirma': 'Alacak yaşlandırma', 'borclu': 'En çok borçlu 5 müşteri',
  'top5': 'En büyük 5 müşteri', 'makina': 'Makina analizi'
};

const kartAdlari = {
  'isToplam': 'Toplam iş (borç)', 'alinan': 'Alınan', 'donemKalan': 'Müşterilerde kalan', 'alacak': 'Toplam alacak (tüm zamanlar)',
  'isGider': 'İş giderleri', 'harici': 'İş harici giderler', 'net': 'Net kâr', 'kasa': 'Kasa', 'giderTop': 'Toplam gider', 'depo': 'Depoda mazot', 'devir': 'Geçen yıllardan devir'
};

// Kayıtlı sıra: (ad, görünür mü). Gizli olanın adı "-" ile saklanır
List<(String, bool)> ozetDuzeni([String anahtar = 'ozet', Map<String, String> adlar = ozetAdlari]) {
  final out = <(String, bool)>[];
  final gorulen = <String>{};
  for (var p in (S.ayar[anahtar] ?? '').split(',')) {
    final acik = !p.startsWith('-');
    if (!acik) p = p.substring(1);
    if (adlar.containsKey(p) && gorulen.add(p)) out.add((p, acik));
  }
  for (final k in adlar.keys) {
    if (!gorulen.contains(k)) out.add((k, true));
  }
  return out;
}

List<Widget> ozetSirala(Map<String, List<Widget>> bolumler) => [
      for (final (k, acik) in ozetDuzeni())
        if (acik) ...?bolumler[k]
    ];

List<Widget> kartSirala(Map<String, Widget> kartlar) => [
      for (final (k, acik) in ozetDuzeni('ozetKart', kartAdlari))
        if (acik && kartlar[k] != null) KartRengi(kartRenkleri()[k], child: kartlar[k]!)
    ];

// ---- Kutu renkleri ----
class KartRengi extends InheritedWidget {
  final Color? renk;
  const KartRengi(this.renk, {super.key, required super.child});
  static Color? of(BuildContext c) => c.dependOnInheritedWidgetOfExactType<KartRengi>()?.renk;
  @override
  bool updateShouldNotify(KartRengi old) => old.renk != renk;
}

const kutuRenkleri = <int, String>{
  0xFF2563EB: 'Mavi', 0xFF0891B2: 'Turkuaz', 0xFF0F766E: 'Petrol', 0xFF16A34A: 'Yeşil',
  0xFF65A30D: 'Fıstık', 0xFFCA8A04: 'Sarı', 0xFFF08A1C: 'Turuncu', 0xFFDC2626: 'Kırmızı',
  0xFFDB2777: 'Pembe', 0xFF7C3AED: 'Mor', 0xFF92400E: 'Kahve', 0xFF64748B: 'Gri',
};

// "kutu:renk" çiftleri virgülle saklanır
Map<String, Color> kartRenkleri() => {
      for (final p in (S.ayar['kart_renk'] ?? '').split(','))
        if (p.split(':').length == 2 && int.tryParse(p.split(':')[1]) != null) p.split(':')[0]: Color(int.parse(p.split(':')[1]))
    };

void kartRengiSec(BuildContext c, String kart) {
  void kaydet(int? kod) {
    final m = {
      for (final p in (S.ayar['kart_renk'] ?? '').split(','))
        if (p.contains(':')) p.split(':')[0]: p.split(':')[1]
    };
    if (kod == null) {
      m.remove(kart);
    } else {
      m[kart] = '$kod';
    }
    S.ayar['kart_renk'] = m.entries.map((e) => '${e.key}:${e.value}').join(',');
    S.commit();
  }

  showDialog<void>(
      context: c,
      builder: (x) => AlertDialog(
            title: Text('${kartAdlari[kart]} rengi'),
            content: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final e in kutuRenkleri.entries)
                ActionChip(
                    avatar: CircleAvatar(backgroundColor: Color(e.key)),
                    label: Text(e.value),
                    onPressed: () {
                      kaydet(e.key);
                      Navigator.pop(x);
                    }),
            ]),
            actions: [
              TextButton(
                  onPressed: () {
                    kaydet(null);
                    Navigator.pop(x);
                  },
                  child: const Text('Varsayılan')),
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Kapat')),
            ],
          ));
}

class OzetDuzenPage extends StatelessWidget {
  const OzetDuzenPage({super.key});

  void _kaydet(String anahtar, List<(String, bool)> l) {
    S.ayar[anahtar] = l.map((e) => e.$2 ? e.$1 : '-${e.$1}').join(',');
    S.commit();
  }

  // Bir listenin aç/kapat ve yukarı/aşağı satırları
  List<Widget> _satirlar(String anahtar, Map<String, String> adlar) {
    final l = ozetDuzeni(anahtar, adlar);
    void tasi(int i, int yon) {
      final x = l.removeAt(i);
      l.insert(i + yon, x);
      _kaydet(anahtar, l);
    }

    return [
      for (var i = 0; i < l.length; i++)
        Box(
          pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          bottom: 6,
          child: Row(children: [
            Switch(
                value: l[i].$2,
                onChanged: (v) {
                  l[i] = (l[i].$1, v);
                  _kaydet(anahtar, l);
                }),
            const SizedBox(width: 8),
            Expanded(child: Text(adlar[l[i].$1]!, style: TextStyle(fontWeight: FontWeight.w600, color: l[i].$2 ? null : grey))),
            if (anahtar == 'ozetKart')
              Builder(
                  builder: (c) => IconButton(
                      icon: Icon(kartRenkleri()[l[i].$1] == null ? Icons.palette_outlined : Icons.circle, color: kartRenkleri()[l[i].$1]),
                      tooltip: 'Renk',
                      onPressed: () => kartRengiSec(c, l[i].$1))),
            IconButton(icon: const Icon(Icons.arrow_upward), tooltip: 'Yukarı', onPressed: i == 0 ? null : () => tasi(i, -1)),
            IconButton(icon: const Icon(Icons.arrow_downward), tooltip: 'Aşağı', onPressed: i == l.length - 1 ? null : () => tasi(i, 1)),
          ]),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) => Scaffold(
            appBar: AppBar(title: const Text('Özet ekranını düzenle'), actions: [
              TextButton(
                  onPressed: () {
                    S.ayar.remove('ozet');
                    S.ayar.remove('ozetKart');
                    S.ayar.remove('kart_renk');
                    S.commit();
                  },
                  child: const Text('Sıfırla', style: TextStyle(color: Colors.white))),
            ]),
            body: ListView(padding: const EdgeInsets.all(12), children: [
              secTitle('Üstteki toplam kutuları'),
              ..._satirlar('ozetKart', kartAdlari),
              secTitle('Ekran bölümleri'),
              ..._satirlar('ozet', ozetAdlari),
            ]),
          ));
}

// ============================ GÜN SONU ÖZETİ ============================
class GunSonuPage extends StatefulWidget {
  const GunSonuPage({super.key});
  @override
  State<GunSonuPage> createState() => _GunSonuState();
}

class _GunSonuState extends State<GunSonuPage> {
  DateTime gun = DateTime.now();

  String _iso(DateTime d) => d.toIso8601String().substring(0, 10);
  String _ad(R r, String alan, String bos) => (r[alan] ?? '').trim().isEmpty ? bos : r[alan]!.trim();

  String _metin() {
    final g = _iso(gun), yarin = _iso(DateTime(gun.year, gun.month, gun.day + 1));
    final kayit = S.isler.where((r) => r['tarih'] == g).toList();
    final isler = kayit.where((r) => borcNet(r) > 0).toList();
    final alinanlar = kayit.where((r) => toD(r['alinan']) > 0).toList();
    final giderler = S.giderler.where((r) => r['tarih'] == g).toList();
    final mazot = S.mazot.where((r) => r['tarih'] == g).toList();
    final isTop = sum(isler, borc), alinan = sum(alinanlar, (r) => toD(r['alinan'])), gider = sum(giderler, (r) => toD(r['tutar']));
    final verilen = sum(mazot.where((r) => r['tur'] != 'giren'), (r) => toD(r['litre']));
    final giren = sum(mazot.where((r) => r['tur'] == 'giren'), (r) => toD(r['litre']));
    final firma = (S.ayar['firma'] ?? '').trim();

    final b = <String>['${firma.isEmpty ? '' : '$firma\n'}GÜN SONU ÖZETİ – ${dshow(g)}', ''];
    b.add('İŞLER (${isler.length}): ${tl(isTop)}');
    for (final r in isler) {
      final m = (r['makina'] ?? '').trim();
      b.add('• ${_ad(r, 'musteri', 'Belirsiz')}${m.isEmpty ? '' : ' – $m'}: ${tl(borc(r))}');
    }
    b.addAll(['', 'ALINAN PARA: ${tl(alinan)}']);
    for (final r in alinanlar) {
      b.add('• ${_ad(r, 'musteri', 'Belirsiz')}: ${tl(toD(r['alinan']))}');
    }
    b.addAll(['', 'HARCAMALAR: ${tl(gider)}']);
    for (final r in giderler) {
      b.add('• ${_ad(r, 'kalem', 'Diğer')}: ${tl(toD(r['tutar']))}');
    }
    b.addAll(['', 'MAZOT']);
    b.add('• Makinelere verilen/alınan: ${f2(verilen)} L');
    if (giren > 0) b.add('• Depoya giren: ${f2(giren)} L');
    b.add('• Depoda şu an: ${f2(S.depo)} L');

    final v = <String>[];
    for (final s in S.cust.values.where((s) => s.kalan > 0.5)) {
      final soz = S.soz[norm(s.name)] ?? '';
      if (soz.length >= 10 && soz.substring(0, 10) == yarin) v.add('• Ödeme sözü: ${s.name} (kalan ${tl(s.kalan)})');
    }
    for (final r in S.notlar.where((r) => r['bitti'] != '1' && r['tarih'] == yarin)) {
      v.add('• Not: ${r['metin'] ?? ''}');
    }
    b.addAll(['', 'ERTESİ GÜN (${dshow(yarin)})']);
    b.addAll(v.isEmpty ? ['• Kayıtlı ödeme sözü veya not yok.'] : v);
    return b.join('\n');
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final t = _metin();
        return Scaffold(
          appBar: AppBar(title: const Text('Gün sonu özeti')),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Önceki gün', onPressed: () => setState(() => gun = DateTime(gun.year, gun.month, gun.day - 1))),
              Expanded(child: Text(dshow(_iso(gun)), textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
              IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Sonraki gün', onPressed: () => setState(() => gun = DateTime(gun.year, gun.month, gun.day + 1))),
            ]),
            Box(child: SelectableText(t)),
            const SizedBox(height: 10),
            FilledButton.icon(icon: const Icon(Icons.send), label: const Text('WhatsApp ile gönder'), onPressed: () => whatsapp(c, null, t)),
            const SizedBox(height: 8),
            OutlinedButton.icon(
                icon: const Icon(Icons.copy),
                label: const Text('Metni kopyala'),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: t));
                  if (c.mounted) msg(c, 'Özet kopyalandı.');
                }),
          ]),
        );
      });
}

// ============================ AYLIK / YILLIK SUNUM (PDF) ============================
// donem: 'yyyy-mm' (ay) veya 'yyyy' (yıl)
String sunumAdi(String donem) => donem.length == 4 ? '$donem yılı' : '${aylar[int.parse(donem.substring(5, 7))]} ${donem.substring(0, 4)}';

bool _veriVar(String donem) => S.isler.any((r) => (r['tarih'] ?? '').startsWith(donem)) || S.giderler.any((r) => (r['tarih'] ?? '').startsWith(donem));

// Ayarlanan günden (varsayılan 3) itibaren geçen ayın, Ocak'ın o gününden itibaren geçen yılın sunumu (indirilene kadar) hatırlatılır
List<Widget> sunumBannerlari(BuildContext c) {
  final n = DateTime.now();
  final ay = DateTime(n.year, n.month - 1).toIso8601String().substring(0, 7);
  final yil = '${n.year - 1}';
  return [
    if (n.day >= sunumGunu && S.ayar['sunum_ay'] != ay && _veriVar(ay)) _ban(Icons.slideshow, blue, '${sunumAdi(ay)} sunumu hazır. İndirmek için dokunun.', () => sunumIndir(c, ay)),
    if ((n.month > 1 || n.day >= sunumGunu) && S.ayar['sunum_yil'] != yil && _veriVar(yil)) _ban(Icons.slideshow, green, '${sunumAdi(yil)} sunumu hazır. İndirmek için dokunun.', () => sunumIndir(c, yil)),
  ];
}

void sunumSec(BuildContext c) {
  final n = DateTime.now();
  final secenek = [
    DateTime(n.year, n.month - 1).toIso8601String().substring(0, 7),
    todayIso().substring(0, 7),
    '${n.year - 1}',
    '${n.year}',
  ];
  showModalBottomSheet(
      context: c,
      builder: (x) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final d in secenek)
                ListTile(
                    leading: const Icon(Icons.slideshow),
                    title: Text('${sunumAdi(d)} sunumu'),
                    onTap: () {
                      Navigator.pop(x);
                      sunumIndir(c, d);
                    }),
            ]),
          ));
}

Future<void> sunumIndir(BuildContext c, String donem) async {
  if (!_veriVar(donem)) {
    msg(c, '${sunumAdi(donem)} için kayıt yok.');
    return;
  }
  try {
    final yol = await saveExport(await sunumPdf(donem), 'sunum_$donem.pdf');
    // Yalnızca bitmiş dönem "indirildi" sayılır
    final yilMi = donem.length == 4;
    final bitti = donem.compareTo(todayIso().substring(0, donem.length)) < 0;
    if (bitti) {
      S.ayar[yilMi ? 'sunum_yil' : 'sunum_ay'] = donem;
      S.commit();
    }
    if (c.mounted && yol != null) msg(c, 'Sunum kaydedildi: $yol');
  } catch (e) {
    if (c.mounted) msg(c, 'Sunum hazırlanamadı: $e');
  }
}

Future<List<int>> sunumPdf(String donem) async {
  final reg = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Regular.ttf'));
  final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/LiberationSans-Bold.ttf'));
  final lacivert = PdfColor.fromHex('#14304F'), turuncu = PdfColor.fromHex('#F08A1C');
  String para(double v) => tl(v, 'TL');

  final isler = S.isler.where((r) => (r['tarih'] ?? '').startsWith(donem)).toList();
  final giderler = S.giderler.where((r) => (r['tarih'] ?? '').startsWith(donem)).toList();
  final isGiderleri = giderler.where((r) => !S.isHarici(r)).toList();
  final toplamIs = sum(isler, borc), alinan = sum(isler, (r) => toD(r['alinan']));
  final gider = sum(giderler, (r) => toD(r['tutar'])), isGider = sum(isGiderleri, (r) => toD(r['tutar']));
  final net = toplamIs - isGider;

  // Ada göre toplama
  List<MapEntry<String, double>> grupla(Iterable<R> l, String alan, double Function(R) f) {
    final m = <String, double>{}, ad = <String, String>{};
    for (final r in l) {
      final v = f(r);
      if (v == 0) continue;
      final t = (r[alan] ?? '').trim().isEmpty ? 'Belirsiz' : r[alan]!.trim();
      final k = norm(t);
      ad.putIfAbsent(k, () => t);
      m[k] = (m[k] ?? 0) + v;
    }
    return [for (final e in m.entries) MapEntry(ad[e.key]!, e.value)]..sort((a, b) => b.value.compareTo(a.value));
  }

  pw.Widget kutu(String ad, String deger) => pw.Container(
      width: 245,
      padding: const pw.EdgeInsets.all(14),
      decoration: pw.BoxDecoration(border: pw.Border(left: pw.BorderSide(color: turuncu, width: 4)), color: PdfColors.grey100),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(ad, style: const pw.TextStyle(fontSize: 12, color: PdfColors.grey700)),
        pw.SizedBox(height: 6),
        pw.Text(deger, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold, color: lacivert)),
      ]));

  pw.Widget cubuklar(List<MapEntry<String, double>> l) {
    if (l.isEmpty) return pw.Text('Bu dönemde kayıt yok.');
    final mx = l.fold(0.0, (a, e) => e.value > a ? e.value : a);
    return pw.Column(children: [
      for (final e in l.take(8))
        pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 6),
            child: pw.Row(children: [
              pw.SizedBox(width: 190, child: pw.Text(e.key, maxLines: 1, style: const pw.TextStyle(fontSize: 13))),
              pw.SizedBox(width: 420, child: pw.Align(alignment: pw.Alignment.centerLeft, child: pw.Container(width: mx <= 0 || e.value <= 0 ? 0 : 420 * e.value / mx, height: 16, color: turuncu))),
              pw.Expanded(child: pw.Text(para(e.value), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold))),
            ])),
    ]);
  }

  final doc = pw.Document();
  void slayt(String baslik, pw.Widget govde) {
    doc.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(32),
        theme: pw.ThemeData.withFont(base: reg, bold: bold),
        build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
              pw.Container(color: lacivert, padding: const pw.EdgeInsets.all(14), child: pw.Text('$baslik – ${sunumAdi(donem)}', style: pw.TextStyle(color: PdfColors.white, fontSize: 20, fontWeight: pw.FontWeight.bold))),
              pw.SizedBox(height: 24),
              govde,
            ])));
  }

  final firma = (S.ayar['firma'] ?? '').trim();
  slayt(
      firma.isEmpty ? 'Faaliyet sunumu' : firma,
      pw.Wrap(spacing: 14, runSpacing: 14, children: [
        kutu('Toplam iş', para(toplamIs)),
        kutu('Dönem işlerinden alınan', para(alinan)),
        kutu('Dönem işlerinden kalan', para(toplamIs - alinan)),
        kutu('İş giderleri', para(isGider)),
        kutu('İş harici giderler', para(gider - isGider)),
        kutu('Net kâr', para(net)),
        kutu('Kasa (alınan - tüm gider)', para(alinan - gider)),
        kutu('İş sayısı', '${isler.where((r) => borcNet(r) > 0).length}'),
      ]));
  if (donem.length == 4) {
    final ayIs = [for (var i = 1; i <= 12; i++) MapEntry(aylar[i], sum(isler.where((r) => (r['tarih'] ?? '').startsWith('$donem-${i.toString().padLeft(2, '0')}')), borc))];
    final ayGider = [for (var i = 1; i <= 12; i++) sum(giderler.where((r) => (r['tarih'] ?? '').startsWith('$donem-${i.toString().padLeft(2, '0')}')), (r) => toD(r['tutar']))];
    slayt(
        'Ay ay iş ve gider',
        pw.TableHelper.fromTextArray(
            headers: ['Ay', 'Toplam iş', 'Toplam gider'],
            data: [for (var i = 0; i < 12; i++) [ayIs[i].key, para(ayIs[i].value), para(ayGider[i])]],
            cellStyle: const pw.TextStyle(fontSize: 11),
            headerStyle: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold),
            cellAlignments: {1: pw.Alignment.centerRight, 2: pw.Alignment.centerRight}));
  }
  slayt('En çok iş yapılan müşteriler', cubuklar(grupla(isler, 'musteri', borc)));
  slayt('Makine gelirleri (KDV dahil)', cubuklar(grupla(isler, 'makina', S.makinaGelir)));
  slayt('Gider kalemleri', cubuklar(grupla(giderler, 'kalem', (r) => toD(r['tutar']))));
  return doc.save();
}

// ============================ EKSİK MAZOT KAYDI UYARISI ============================
class MazotEksik {
  final String makina, sonTarih;
  final double sonLitre, lSaat, calisilan, beklenen; // beklenen: uyarı vermeden çalışabileceği saat
  MazotEksik(this.makina, this.sonTarih, this.sonLitre, this.lSaat, this.calisilan, this.beklenen);
}

// Yanlış alarmı azaltan pay (Ayarlar'dan değiştirilir, varsayılan %25): beklenen saatin bu kadar fazlasına kadar uyarılmaz
int get mazotPayYuzde => int.tryParse(S.ayar['mazot_pay'] ?? '') ?? 25;

double _ortanca(List<double> l) {
  l.sort();
  final o = l.length ~/ 2;
  return l.length.isOdd ? l[o] : (l[o - 1] + l[o]) / 2;
}

// Yalnızca saatle (ör. 02:30) girilen işler sayılır; sefer sayısıyla girilenler hesaba katılmaz
List<MazotEksik> mazotEksikler() {
  final out = <MazotEksik>[];
  final bugun = todayIso();
  for (final ad in S.makinalar) {
    final k = norm(ad);
    final alim = <String, double>{}; // gün -> litre
    for (final r in S.mazot) {
      final t = r['tarih'] ?? '', l = toD(r['litre']);
      if (r['tur'] == 'giren' || norm(r['makina'] ?? '') != k || t.length < 10 || l <= 0) continue;
      alim[t] = (alim[t] ?? 0) + l;
    }
    if (alim.length < 3) continue; // ortalama için en az 3 ayrı gün mazot kaydı gerekir
    final gunler = alim.keys.toList()..sort();
    final isler = S.isler.where((r) => norm(r['makina'] ?? '') == k && (r['miktar'] ?? '').contains(':') && (r['tarih'] ?? '').compareTo(bugun) <= 0).toList();
    final tuketim = <double>[], aralik = <double>[];
    for (var i = 0; i + 1 < gunler.length; i++) {
      final saat = sum(isler.where((r) => r['tarih']!.compareTo(gunler[i]) >= 0 && r['tarih']!.compareTo(gunler[i + 1]) < 0), (r) => qty(r['miktar'] ?? ''));
      if (saat <= 0) continue;
      tuketim.add(alim[gunler[i]]! / saat);
      aralik.add(saat);
    }
    if (tuketim.length < 2) continue;
    final lSaat = _ortanca(tuketim), son = gunler.last;
    final calisilan = sum(isler.where((r) => r['tarih']!.compareTo(son) > 0), (r) => qty(r['miktar'] ?? ''));
    final yeter = alim[son]! / lSaat, olagan = _ortanca(aralik);
    final beklenen = yeter > olagan ? yeter : olagan;
    if (calisilan > beklenen * (1 + mazotPayYuzde / 100)) out.add(MazotEksik(ad, son, alim[son]!, lSaat, calisilan, beklenen));
  }
  return out;
}

List<Widget> mazotKayitBannerlari(BuildContext c) {
  if (S.ayar['mazot_uyari'] == '0') return const [];
  final l = mazotEksikler();
  if (l.isEmpty) return const [];
  return [
    _ban(Icons.local_gas_station, red, 'Mazot kaydı eksik olabilir: ${l.map((e) => e.makina).join(', ')}. Ayrıntı için dokunun.', () => mazotEksikGoster(c, l)),
  ];
}

void mazotEksikGoster(BuildContext c, List<MazotEksik> l) {
  showDialog<void>(
      context: c,
      builder: (x) => AlertDialog(
            title: const Text('Eksik mazot kaydı olabilir'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final e in l)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('${e.makina}\nSon mazot: ${dshow(e.sonTarih)}, ${f2(e.sonLitre)} L\nSonrasında çalışma: ${f2(e.calisilan)} saat (olağan: yaklaşık ${f2(e.beklenen)} saat)\nOrtalama tüketim: ${f2(e.lSaat)} L/saat\nTahmini yakılan: ${f2(e.calisilan * e.lSaat)} L'),
                  ),
              ]),
            ),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(x);
                    S.ayar['mazot_uyari'] = '0';
                    S.commit();
                    msg(c, 'Uyarı kapatıldı. Ayarlar ekranından tekrar açabilirsiniz.');
                  },
                  child: const Text('Uyarıyı kapat')),
              TextButton(onPressed: () => Navigator.pop(x), child: const Text('Kapat')),
              FilledButton(
                  onPressed: () {
                    Navigator.pop(x);
                    goTab?.call(2);
                  },
                  child: const Text('Mazot ekranına git')),
            ],
          ));
}

// ============================ KİŞİSEL AYARLAR ============================
// Alt menüye konabilen ekranlar: sıra -> (ikon, seçili ikon, ad). Özet hep ilk düğmedir
const sekmeler = <int, (IconData, IconData, String)>{
  1: (Icons.agriculture_outlined, Icons.agriculture, 'İşler'),
  3: (Icons.groups_outlined, Icons.groups, 'Müşteri'),
  6: (Icons.payments_outlined, Icons.payments, 'Gider'),
  2: (Icons.local_gas_station_outlined, Icons.local_gas_station, 'Mazot'),
  4: (Icons.precision_manufacturing_outlined, Icons.precision_manufacturing, 'Makina'),
  5: (Icons.build_circle_outlined, Icons.build_circle, 'Bakım'),
  7: (Icons.event_available_outlined, Icons.event_available, 'Puantaj'),
};

// Seçili en çok 3 ekran (Ayarlar'da hiç dokunulmadıysa İşler, Müşteri, Gider)
List<int> altMenu() {
  final v = S.ayar['alt_menu'];
  if (v == null) return [1, 3, 6];
  return [
    for (final p in v.split(','))
      if (sekmeler.containsKey(int.tryParse(p))) int.parse(p)
  ].take(3).toList();
}

int sekmeUyari(int n) => n == 3 ? S.gecAlacak.length : (n == 4 ? S.belgeUyari.length : (n == 5 ? S.dueCount : 0));

// Diğer menüsünden gizlenenler. Alt menüde olmayan ekranlar 'e<sıra>' adıyla tutulur
const digerAdlari = <String, String>{
  'harita': 'İşlerim haritada',
  'fatura': 'Fatura takibi', 'bosgun': 'Boş gün raporu', 'gunsonu': 'Gün sonu özeti', 'sunum': 'Aylık / yıllık sunum',
  'notlar': 'Notlar ve yapılacaklar', 'gecmis': 'Kayıt geçmişi', 'cop': 'Çöp kutusu',
};

Set<String> digerGizliler() => (S.ayar['diger_gizli'] ?? '').split(',').where((e) => e.isNotEmpty).toSet();

bool digerGizli(String ad) => digerGizliler().contains(ad);

String dunIso() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - 1).toIso8601String().substring(0, 10);
}

// Personel kayıtlıysa ve dün için kimseye puantaj girilmemişse
bool dunPuantajEksik() => !tatilMi(dunIso()) && S.personel.isNotEmpty && !S.puantaj.any((r) => r['tarih'] == dunIso());

// Dün tarihli ne iş ne gider kaydı varsa (hiç kaydı olmayan yeni kurulumda uyarmaz)
bool dunGirisEksik() => !tatilMi(dunIso()) && (S.isler.isNotEmpty || S.giderler.isNotEmpty) && !S.isler.any((r) => r['tarih'] == dunIso()) && !S.giderler.any((r) => r['tarih'] == dunIso());

// ---- Tatil günleri ----
bool get pazarTatil => S.ayar['pazar_tatil'] != '0';

List<String> tatilGunleri() => (S.ayar['tatiller'] ?? '').split(',').where((e) => e.isNotEmpty).toList()..sort();

// Sabit tarihli resmî tatiller (ay-gün). Yarım günler (arefe, 28 Ekim) tatil sayılmaz
const sabitTatiller = ['01-01', '04-23', '05-01', '05-19', '07-15', '08-30', '10-29'];

// Dinî bayramlar her yıl kayar: yeni yılın tarihleri buraya eklenir
const dinBayramlari = [
  '2027-03-09', '2027-03-10', '2027-03-11', // Ramazan Bayramı
  '2027-05-16', '2027-05-17', '2027-05-18', '2027-05-19', // Kurban Bayramı
];

bool get resmiTatil => S.ayar['resmi_tatil'] != '0';

bool tatilMi(String iso) =>
    (pazarTatil && DateTime.parse(iso).weekday == DateTime.sunday) ||
    (resmiTatil && (sabitTatiller.contains(iso.substring(5, 10)) || dinBayramlari.contains(iso))) ||
    tatilGunleri().contains(iso);

// Pazar günleri, işareti olmayan personele "Hafta tatili" yazılır. İşlenen pazar tekrar işlenmez,
// böylece elle silinen veya değiştirilen işaret geri gelmez. İlk kullanımda yalnızca bu ayın pazarları işlenir.
void pazarTatiliIsle() {
  if (!pazarTatil || S.personel.isEmpty || S.turOf('t') == null) return;
  final n = DateTime.now();
  final ayBasi = dstr(DateTime(n.year, n.month, 1));
  final son = S.ayar['pazar_son'] ?? '';
  var degisti = false;
  for (var d = DateTime(n.year, n.month, 1); !d.isAfter(n); d = DateTime(d.year, d.month, d.day + 1)) {
    final iso = dstr(d);
    if (d.weekday != DateTime.sunday || iso.compareTo(son) <= 0 || iso.compareTo(ayBasi) < 0) continue;
    for (final p in S.personel) {
      if (S.markOf(p['id']!, iso) == null) setMark(p['id']!, iso, 't', commit: false);
    }
    S.ayar['pazar_son'] = iso;
    degisti = true;
  }
  if (degisti) S.commit();
}

bool uyariAcik(String ad) => S.ayar['uy_$ad'] != '0';

const acilisAdlari = <String, String>{
  'alacak': 'Geciken alacaklar', 'soz': 'Ödeme sözü', 'bakim': 'Bakımı gelen araçlar', 'belge': 'Makina belgeleri',
  'puantaj': 'Dünün puantajı girilmedi', 'giris': 'Dün iş veya gider girilmedi',
};

// Açılış penceresi ayarı. Ödeme sözü, puantaj ve giriş için hiç dokunulmadıysa Özet uyarısı ayarı geçerlidir
bool acilisAcik(String ad) => (S.ayar['uy_acilis_$ad'] ?? (const ['soz', 'puantaj', 'giris'].contains(ad) ? S.ayar['uy_$ad'] : null)) != '0';

int get sunumGunu => (int.tryParse(S.ayar['sunum_gun'] ?? '') ?? 3).clamp(1, 28);

const anaRenkler = <int, String>{
  varsayilanRenk: 'Turuncu', 0xFF2563EB: 'Mavi', 0xFF15803D: 'Yeşil', 0xFFDC2626: 'Kırmızı',
  0xFF7C3AED: 'Mor', 0xFF0F766E: 'Petrol', 0xFFCA8A04: 'Sarı', 0xFF475569: 'Gri',
};

const uyariAdlari = <String, String>{
  'bakim': 'Bakım', 'alacak': 'Geciken alacak', 'belge': 'Makina belgeleri', 'not': 'Notlar',
  'soz': 'Ödeme sözü', 'puantaj': 'Dünün puantajı girilmedi', 'giris': 'Dün iş veya gider girilmedi', 'yedek': 'Yedek hatırlatma', 'sunum': 'Aylık / yıllık sunum',
};

List<Widget> ekAyarlar(VoidCallback yenile) {
  void kaydet(String k, String v) {
    S.ayar[k] = v;
    S.commit();
    yenile();
  }

  Widget baslik(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
  final menu = altMenu();
  return [
    baslik('Ana renk'),
    Wrap(spacing: 8, runSpacing: 6, children: [
      for (final e in anaRenkler.entries)
        ChoiceChip(avatar: CircleAvatar(backgroundColor: Color(e.key)), showCheckmark: false, label: Text(e.value), selected: anaRenkKodu == e.key, onSelected: (_) => kaydet('ana_renk', '${e.key}')),
    ]),
    baslik('Alt menü (Özet ve Diğer sabit, en çok 3 ekran seçin)'),
    Wrap(spacing: 8, runSpacing: 6, children: [
      for (final e in sekmeler.entries)
        FilterChip(
            label: Text(e.value.$3),
            selected: menu.contains(e.key),
            onSelected: !menu.contains(e.key) && menu.length >= 3 ? null : (v) => kaydet('alt_menu', (v ? [...menu, e.key] : menu.where((n) => n != e.key)).join(','))),
    ]),
    const Text('Başka ekran eklemek için önce seçili birini kaldırın. Sıra, seçtiğiniz sıradır.', style: TextStyle(fontSize: 12, color: grey)),
    baslik('Diğer menüsünde gösterilecekler'),
    for (final e in <String, String>{
      for (final s in sekmeler.entries)
        if (!menu.contains(s.key)) 'e${s.key}': s.value.$3,
      ...digerAdlari,
    }.entries)
      SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          title: Text(e.value),
          value: !digerGizli(e.key),
          onChanged: (v) {
            final l = digerGizliler()..remove(e.key);
            if (!v) l.add(e.key);
            kaydet('diger_gizli', l.join(','));
          }),
    baslik('Tatil günleri'),
    SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Pazar günleri hafta tatili'),
        subtitle: const Text('Puantaja otomatik ücretli "Hafta tatili" yazılır, ertesi gün uyarı çıkmaz'),
        value: pazarTatil,
        onChanged: (v) {
          S.ayar['pazar_tatil'] = v ? '1' : '0';
          if (v) pazarTatiliIsle();
          S.commit();
          yenile();
        }),
    SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Resmî tatiller ve dinî bayramlar'),
        subtitle: const Text('Ertesi gün uyarı çıkmaz. Dinî bayram tarihleri yalnızca 2027 için kayıtlı'),
        value: resmiTatil,
        onChanged: (v) => kaydet('resmi_tatil', v ? '1' : '0')),
    const Text('Diğer tatil günleri (ertesi gün uyarı çıkmaz):', style: TextStyle(fontSize: 12, color: grey)),
    Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final g in tatilGunleri()) InputChip(label: Text(dshow(g)), onDeleted: () => kaydet('tatiller', tatilGunleri().where((x) => x != g).join(','))),
      Builder(
          builder: (c) => ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Tatil günü ekle'),
              onPressed: () async {
                final d = await showDatePicker(context: c, initialDate: DateTime.now(), firstDate: DateTime(2025), lastDate: DateTime(2036));
                if (d != null) kaydet('tatiller', {...tatilGunleri(), dstr(d)}.join(','));
              })),
    ]),
    baslik('Yıllık veriler'),
    Builder(builder: (c) => OutlinedButton.icon(icon: const Icon(Icons.calendar_month), label: const Text('Yıllık veri ekle / sil'), onPressed: () => push(c, const YilVeriPage()))),
    baslik('Açılış hatırlatma penceresi'),
    SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: const Text('Günde yalnızca bir kez göster'),
        value: S.ayar['acilis_gunde_bir'] != '0',
        onChanged: (v) => kaydet('acilis_gunde_bir', v ? '1' : '0')),
    for (final e in acilisAdlari.entries)
      SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(e.value), value: acilisAcik(e.key), onChanged: (v) => kaydet('uy_acilis_${e.key}', v ? '1' : '0')),
    baslik('Özet ekranındaki uyarılar'),
    for (final e in uyariAdlari.entries)
      SwitchListTile(contentPadding: EdgeInsets.zero, dense: true, title: Text(e.value), value: uyariAcik(e.key), onChanged: (v) => kaydet('uy_${e.key}', v ? '1' : '0')),
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('Sunum günü'),
      subtitle: const Text('Ayın bu gününden itibaren geçen ayın sunumu hatırlatılır', style: TextStyle(fontSize: 12)),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(icon: const Icon(Icons.remove_circle_outline), tooltip: 'Azalt', onPressed: sunumGunu <= 1 ? null : () => kaydet('sunum_gun', '${sunumGunu - 1}')),
        Text('$sunumGunu', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        IconButton(icon: const Icon(Icons.add_circle_outline), tooltip: 'Artır', onPressed: sunumGunu >= 28 ? null : () => kaydet('sunum_gun', '${sunumGunu + 1}')),
      ]),
    ),
  ];
}

// ============================ PERSONEL SIRALAMA ============================
class PersonelSiraPage extends StatelessWidget {
  const PersonelSiraPage({super.key});

  void _tasi(int i, int yon) {
    final p = S.personel.removeAt(i);
    S.personel.insert(i + yon, p);
    S.commit();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) => Scaffold(
            appBar: AppBar(title: const Text('Personeli sırala')),
            body: ListView(padding: const EdgeInsets.all(12), children: [
              if (S.personel.isEmpty) const Text('Henüz personel yok.', textAlign: TextAlign.center),
              for (var i = 0; i < S.personel.length; i++)
                Box(
                  pad: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  bottom: 6,
                  child: Row(children: [
                    Expanded(child: Text(S.personel[i]['ad'] ?? '', style: const TextStyle(fontWeight: FontWeight.w700))),
                    IconButton(icon: const Icon(Icons.arrow_upward), tooltip: 'Yukarı', onPressed: i == 0 ? null : () => _tasi(i, -1)),
                    IconButton(icon: const Icon(Icons.arrow_downward), tooltip: 'Aşağı', onPressed: i == S.personel.length - 1 ? null : () => _tasi(i, 1)),
                  ]),
                ),
            ]),
          ));
}

// ============================ GEÇEN YILLARDAN DEVİR ============================
// Seçili yıl ("Tüm yıllar"da içinde bulunulan yıl) öncesinden kalan alacaklar
int get devirYili => ayF.yil == 0 ? DateTime.now().year : ayF.yil;

// Müşteri bazında: eski yılların borcundan, sonradan yapılan fazla ödemeler (tahsilatlar ve indirimler) düşülür
List<MapEntry<String, double>> devirler() {
  final y = devirYili;
  final eski = <String, double>{}, odenen = <String, double>{}, ad = <String, String>{};
  for (final r in S.isler) {
    final m = (r['musteri'] ?? '').trim();
    final k = norm(m);
    ad.putIfAbsent(k, () => m.isEmpty ? 'Belirsiz' : m);
    final fark = borc(r) - toD(r['alinan']);
    if (yr(r) < y) {
      eski[k] = (eski[k] ?? 0) + fark;
    } else if (fark < 0) {
      odenen[k] = (odenen[k] ?? 0) - fark;
    }
  }
  return [
    for (final e in eski.entries)
      if (e.value - (odenen[e.key] ?? 0) > 0.5) MapEntry(ad[e.key]!, e.value - (odenen[e.key] ?? 0))
  ]..sort((a, b) => b.value.compareTo(a.value));
}

void devirGoster(BuildContext c) {
  final l = devirler();
  showDialog<void>(
      context: c,
      builder: (x) => AlertDialog(
            title: Text('${devirYili - 1} ve öncesinden devir'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                if (l.isEmpty) const Text('Devreden alacak yok.'),
                for (final e in l)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(children: [
                      Expanded(child: Text(e.key)),
                      Text(tl(e.value), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('Kapat'))],
          ));
}

// ============================ YILLIK VERİ EKLE / SİL ============================
// Yalnızca tarihli kayıtlar: iş/tahsilat, gider, mazot, puantaj ve avans
Map<String, List<R>> get _yilListeleri => {'isler': S.isler, 'giderler': S.giderler, 'mazot': S.mazot, 'puantaj': S.puantaj, 'avans': S.avans};
const _yilAdlari = {'isler': 'İş ve tahsilat', 'giderler': 'Gider', 'mazot': 'Mazot', 'puantaj': 'Puantaj', 'avans': 'Avans'};

Future<bool> _yilOnay(BuildContext c, String baslik, String metin) async =>
    await showDialog<bool>(
        context: c,
        builder: (x) => AlertDialog(title: Text(baslik), content: SingleChildScrollView(child: Text(metin)), actions: [
              TextButton(onPressed: () => Navigator.pop(x, false), child: const Text('Vazgeç')),
              FilledButton(onPressed: () => Navigator.pop(x, true), child: const Text('Evet')),
            ])) ==
    true;

Future<void> yilSil(BuildContext c, int y) async {
  final sayi = [for (final e in _yilListeleri.entries) '${_yilAdlari[e.key]}: ${e.value.where((r) => yr(r) == y).length}'].join('\n');
  if (!await _yilOnay(c, '$y yılı silinsin mi?', '$sayi\n\nÖnce tüm verilerin yedeği indirilecek. Devir, depo mazotu ve toplamlar değişir. Müşteri, makina ve personel adları silinmez.')) return;
  if (!c.mounted) return;
  try {
    await shareBytes(utf8.encode(S.export()), 'yedek_${y}_silmeden_once_${todayIso()}.json');
  } catch (e) {
    if (c.mounted) msg(c, 'Yedek alınamadı, hiçbir şey silinmedi: $e');
    return;
  }
  if (!c.mounted) return;
  if (!await _yilOnay(c, 'Son onay', 'Yedek dosyasının indiğini kontrol edin. $y yılının kayıtları silinsin mi?')) return;
  for (final l in _yilListeleri.values) {
    l.removeWhere((r) => yr(r) == y);
  }
  S.commit();
  if (c.mounted) msg(c, '$y yılının kayıtları silindi.');
}

// Yedek dosyasından yalnızca seçilen yılı ekler; var olan kayıtlar değiştirilmez
Future<void> yilEkle(BuildContext c, int y) async {
  try {
    final t = await Nat.pickJson();
    if (t == null || !c.mounted) return;
    if (t.startsWith('XLSX64:')) {
      await yilExcelEkle(c, y, t.substring(7));
      return;
    }
    final j = jsonDecode(t) as Map<String, dynamic>;
    List<R> oku(String k) => [
          for (final m in (j[k] ?? []) as List) {for (final e in (m as Map).entries) '${e.key}': '${e.value ?? ''}'}
        ];
    final yeni = <String, List<R>>{};
    for (final e in _yilListeleri.entries) {
      // Aynı kimlikte ya da (kimliksiz eski yedekte) birebir aynı içerikte kayıt varsa eklenmez
      String anahtar(R r) => e.key == 'puantaj' ? '${r['pid']}|${r['tarih']}' : ((r['id'] ?? '').isNotEmpty ? r['id']! : jsonEncode(r));
      String icerik(R r) => jsonEncode({for (final k in r.keys.toList()..sort()) if (k != 'id') k: r[k]});
      final var_ = {for (final r in e.value) anahtar(r), for (final r in e.value) icerik(r)};
      yeni[e.key] = [
        for (final r in oku(e.key))
          if (yr(r) == y && !var_.contains(anahtar(r)) && !((r['id'] ?? '').isEmpty && var_.contains(icerik(r)))) r
      ];
    }
    final toplam = yeni.values.fold<int>(0, (a, l) => a + l.length);
    if (toplam == 0) {
      msg(c, 'Dosyada $y yılına ait eklenecek yeni kayıt yok.');
      return;
    }
    final sayi = [for (final e in yeni.entries) '${_yilAdlari[e.key]}: ${e.value.length}'].join('\n');
    if (!await _yilOnay(c, '$y yılı eklensin mi?', '$sayi\n\nMevcut kayıtlar değiştirilmez.')) return;

    // Eklenen kayıtların kullandığı adlar, personel ve gün türleri
    for (final r in [...yeni['isler']!, ...yeni['mazot']!]) {
      final m = (r['makina'] ?? '').trim(), mu = (r['musteri'] ?? '').trim();
      if (m.isNotEmpty && !S.makinalar.any((x) => norm(x) == norm(m))) S.makinalar.add(m);
      if (mu.isNotEmpty && !S.musteriler.any((x) => norm(x) == norm(mu))) S.musteriler.add(mu);
    }
    final kisiler = {for (final r in [...yeni['puantaj']!, ...yeni['avans']!]) r['pid']};
    for (final p in oku('personel')) {
      if (kisiler.contains(p['id']) && !S.personel.any((x) => x['id'] == p['id'])) S.personel.add(p);
    }
    for (final tur in oku('puantur')) {
      if (yeni['puantaj']!.any((r) => r['tur'] == tur['id']) && S.turOf(tur['id']) == null) S.puanTur.add(tur);
    }
    for (final e in _yilListeleri.entries) {
      e.value.addAll(yeni[e.key]!);
    }
    S.commit();
    if (c.mounted) msg(c, '$toplam kayıt eklendi.');
  } catch (_) {
    if (c.mounted) msg(c, 'Dosya okunamadı. Uygulamadan alınmış bir .json veya .xlsx yedek seçin.');
  }
}

class YilVeriPage extends StatefulWidget {
  const YilVeriPage({super.key});
  @override
  State<YilVeriPage> createState() => _YilVeriState();
}

class _YilVeriState extends State<YilVeriPage> {
  int yil = DateTime.now().year - 1;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) => Scaffold(
            appBar: AppBar(title: const Text('Yıllık veri ekle / sil')),
            body: ListView(padding: const EdgeInsets.all(16), children: [
              DropdownButtonFormField<int>(
                  initialValue: yil,
                  decoration: const InputDecoration(labelText: 'Yıl'),
                  items: [for (var y = 2020; y <= DateTime.now().year + 1; y++) DropdownMenuItem(value: y, child: Text('$y'))],
                  onChanged: (v) => setState(() => yil = v ?? yil)),
              const SizedBox(height: 12),
              Box(child: Text([for (final e in _yilListeleri.entries) '${_yilAdlari[e.key]}: ${e.value.where((r) => yr(r) == yil).length} kayıt'].join('\n'))),
              const SizedBox(height: 12),
              FilledButton.icon(icon: const Icon(Icons.upload_file), label: Text('Yedekten $yil verilerini ekle'), onPressed: () => yilEkle(c, yil)),
              const SizedBox(height: 10),
              OutlinedButton.icon(icon: const Icon(Icons.table_view), label: Text('$yil verilerini Excel olarak yedekle'), onPressed: () => yilExcelYedek(c, yil)),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                  icon: const Icon(Icons.delete_forever, color: red),
                  label: Text('$yil verilerini sil', style: const TextStyle(color: red)),
                  onPressed: () => yilSil(c, yil)),
            ]),
          ));
}

Future<void> yilExcelYedek(BuildContext c, int y) async {
  if (![...S.isler, ...S.giderler, ...S.mazot].any((r) => yr(r) == y)) {
    msg(c, '$y yılında Excel\'e yazılacak iş, gider veya mazot kaydı yok.');
    return;
  }
  try {
    final p = await shareBytes(yedekXlsx(y), 'is_takip_${y}_excel_yedek_${todayIso()}.xlsx');
    if (p != null && c.mounted) msg(c, 'Excel yedeği kaydedildi: $p');
  } catch (e) {
    if (c.mounted) msg(c, 'Hata: $e');
  }
}

// Excel'den yalnızca seçilen yılın iş, gider ve mazot kayıtlarını ekler
Future<void> yilExcelEkle(BuildContext c, int y, String b64) async {
  final d = excelOku(base64Decode(b64));
  String sig(R r) => [r['tarih'], norm(r['musteri'] ?? r['kalem'] ?? ''), norm(r['makina'] ?? ''), r['miktar'], r['ucret'], r['alinan'], r['tutar'], r['litre'], r['tur']].join('|');
  final ex = <String>{...S.isler.map(sig), ...S.giderler.map(sig), ...S.mazot.map(sig)};
  List<R> sec(List<R> l) => l.where((r) => yr(r) == y && !ex.contains(sig(r))).toList();
  final a = sec(d.isler), b = sec(d.giderler), m = sec(d.mazot);
  if (a.isEmpty && b.isEmpty && m.isEmpty) {
    msg(c, 'Excel dosyasında $y yılına ait eklenecek yeni kayıt bulunamadı.');
    return;
  }
  if (!await _yilOnay(c, '$y yılı eklensin mi?', 'İş ve tahsilat: ${a.length}\nGider: ${b.length}\nMazot: ${m.length}\n\nMevcut kayıtlar değiştirilmez.')) return;
  S.isler.addAll(a);
  S.giderler.addAll(b);
  S.mazot.addAll(m);
  for (final r in [...a, ...m]) {
    S.ensure(r);
  }
  S.commit();
  if (c.mounted) msg(c, '${a.length + b.length + m.length} kayıt eklendi.');
}

// ============================ GÖRÜNÜM ============================
int kutuSutun(double genislik) {
  switch (S.ayar['kutu']) {
    case 'kucuk':
      return (genislik ~/ 200).clamp(3, 8);
    case 'buyuk':
      return (genislik ~/ 640).clamp(1, 4);
    default:
      return (genislik ~/ 320).clamp(2, 6);
  }
}

// ad -> (ana renk, açık/koyu, neon şiddeti)
const hazirTemalar = <String, (int, String, int)>{
  'Klasik': (varsayilanRenk, 'sistem', 2),
  'Gece mavisi': (0xFF2563EB, 'koyu', 3),
  'Şantiye sarısı': (0xFFCA8A04, 'koyu', 2),
  'Orman yeşili': (0xFF15803D, 'koyu', 1),
  'Sade beyaz': (0xFF475569, 'acik', 0),
};

void temaUygula((int, String, int) t) {
  S.ayar['ana_renk'] = '${t.$1}';
  S.ayar['tema'] = t.$2;
  S.ayar['neon_guc'] = '${t.$3}';
  // Tema bütün görünsün diye tek tek seçilen renkler temizlenir
  S.ayar.remove('neon_renk');
  S.ayar.remove('kart_renk');
  S.commit();
}

List<Widget> gorunumAyarlari(VoidCallback yenile) {
  void kaydet(String k, String? v) {
    if (v == null) {
      S.ayar.remove(k);
    } else {
      S.ayar[k] = v;
    }
    S.commit();
    yenile();
  }

  Widget baslik(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(t, style: const TextStyle(fontWeight: FontWeight.w700)));
  final neonK = int.tryParse(S.ayar['neon_renk'] ?? '');
  return [
    baslik('Hazır temalar'),
    Wrap(spacing: 8, runSpacing: 6, children: [
      for (final e in hazirTemalar.entries)
        ActionChip(
            avatar: CircleAvatar(backgroundColor: Color(e.value.$1)),
            label: Text(e.key),
            onPressed: () {
              temaUygula(e.value);
              yenile();
            }),
    ]),
    const Text('Tema seçmek tek tek verdiğiniz kutu renklerini sıfırlar.', style: TextStyle(fontSize: 12, color: grey)),
    baslik('Neon şiddeti'),
    Wrap(spacing: 8, children: [
      for (final e in const [[0, 'Kapalı'], [1, 'Az'], [2, 'Orta'], [3, 'Güçlü']])
        ChoiceChip(label: Text(e[1] as String), selected: neonGuc == e[0], onSelected: (_) => kaydet('neon_guc', '${e[0]}')),
    ]),
    baslik('Neon rengi'),
    Wrap(spacing: 8, runSpacing: 6, children: [
      ChoiceChip(label: const Text('Kutunun rengi'), selected: neonK == null, onSelected: (_) => kaydet('neon_renk', null)),
      for (final e in kutuRenkleri.entries)
        ChoiceChip(avatar: CircleAvatar(backgroundColor: Color(e.key)), showCheckmark: false, label: Text(e.value), selected: neonK == e.key, onSelected: (_) => kaydet('neon_renk', '${e.key}')),
    ]),
    baslik('Özet kutu boyutu'),
    Wrap(spacing: 8, children: [
      for (final e in const [['kucuk', 'Küçük'], ['orta', 'Orta'], ['buyuk', 'Büyük']])
        ChoiceChip(label: Text(e[1]), selected: (S.ayar['kutu'] ?? 'orta') == e[0], onSelected: (_) => kaydet('kutu', e[0])),
    ]),
    SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Açılış ekranı'),
        subtitle: const Text('Uygulama açılırken logo ve firma adı gösterilir', style: TextStyle(fontSize: 12)),
        value: S.ayar['acilis_ekrani'] != '0',
        onChanged: (v) => kaydet('acilis_ekrani', v ? '1' : '0')),
  ];
}

// ============================ AÇILIŞ EKRANI ============================
bool _acilisBitti = false; // oturumda bir kez gösterilir

class AcilisEkrani extends StatefulWidget {
  const AcilisEkrani({super.key});
  @override
  State<AcilisEkrani> createState() => _AcilisEkraniState();
}

class _AcilisEkraniState extends State<AcilisEkrani> {
  late bool goster = !_acilisBitti && S.ayar['acilis_ekrani'] != '0';
  bool soluyor = false;

  @override
  void initState() {
    super.initState();
    _acilisBitti = true;
    if (goster) {
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (mounted) setState(() => soluyor = true);
      });
    }
  }

  Widget _logo() {
    final p = S.ayar['logo'];
    if (p != null && p.isNotEmpty && photoExists(p)) return Image(image: photoProvider(p)!, width: 200, height: 160, fit: BoxFit.contain);
    if (S.ayar['logo_yok'] == '1') return const SizedBox();
    return Image.asset('assets/logo.png', width: 200, height: 160, fit: BoxFit.contain, errorBuilder: (_, __, ___) => const SizedBox());
  }

  @override
  Widget build(BuildContext context) {
    if (!goster) return const SizedBox.shrink();
    final firma = (S.ayar['firma'] ?? '').trim();
    return AnimatedOpacity(
      opacity: soluyor ? 0 : 1,
      duration: const Duration(milliseconds: 350),
      onEnd: () {
        if (soluyor && mounted) setState(() => goster = false);
      },
      child: GestureDetector(
        onTap: () => setState(() => soluyor = true), // dokununca geçilir
        child: Material(
          color: const Color(0xFF0C0C0E),
          child: Center(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: const Duration(milliseconds: 800),
              curve: Curves.easeOutCubic,
              builder: (c, v, child) => Opacity(opacity: v, child: Transform.scale(scale: 0.85 + 0.15 * v, child: child)),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                _logo(),
                const SizedBox(height: 18),
                Text(firma.isEmpty ? 'İş Takip' : firma,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800, shadows: [Shadow(color: neonRenk(amber), blurRadius: 18)])),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

// ============================ İŞLERİM HARİTADA ============================
// Konum varsa koordinat, yoksa şantiye/adres metni kullanılır
String isYeri(R r) {
  final k = (r['konum'] ?? '').trim();
  return k.isNotEmpty ? k : (r['santiye'] ?? '').trim();
}

Future<void> haritaAc(BuildContext c, List<String> duraklar) async {
  // Başlangıç verilmez: Google Haritalar bulunduğunuz yerden başlatır
  final uri = Uri.https('www.google.com', '/maps/dir/', {
    'api': '1',
    'destination': duraklar.last,
    if (duraklar.length > 1) 'waypoints': duraklar.sublist(0, duraklar.length - 1).join('|'),
    'travelmode': 'driving',
  });
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && c.mounted) msg(c, 'Harita açılamadı.');
}

class HaritaPage extends StatefulWidget {
  const HaritaPage({super.key});
  @override
  State<HaritaPage> createState() => _HaritaState();
}

class _HaritaState extends State<HaritaPage> {
  DateTime gun = DateTime.now();
  final List<String> rota = []; // seçilen iş kimlikleri, seçim sırasıyla
  static const enCok = 10;

  void _gunDegis(int n) => setState(() {
        gun = DateTime(gun.year, gun.month, gun.day + n);
        rota.clear();
      });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: S,
      builder: (c, _) {
        final iso = gun.toIso8601String().substring(0, 10);
        final isler = S.isler.where((r) => r['tarih'] == iso && borcNet(r) >= 0 && (r['musteri'] ?? '').trim().isNotEmpty).toList();
        final yerli = isler.where((r) => isYeri(r).isNotEmpty).toList();
        rota.removeWhere((id) => !yerli.any((r) => r['id'] == id));
        final secilen = [for (final id in rota) yerli.firstWhere((r) => r['id'] == id)];
        return Scaffold(
          appBar: AppBar(title: const Text('İşlerim haritada')),
          body: ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Önceki gün', onPressed: () => _gunDegis(-1)),
              Expanded(
                  child: TextButton.icon(
                      icon: const Icon(Icons.event),
                      label: Text(dshow(iso)),
                      onPressed: () async {
                        final d = await showDatePicker(context: c, initialDate: gun, firstDate: DateTime(2020), lastDate: DateTime(2040));
                        if (d != null && mounted) {
                          setState(() {
                            gun = d;
                            rota.clear();
                          });
                        }
                      })),
              IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Sonraki gün', onPressed: () => _gunDegis(1)),
            ]),
            if (yerli.isEmpty)
              const Box(child: Text('Bu gün için konumu veya adresi olan iş yok. İş kaydına konum ya da şantiye adresi ekleyin.', style: TextStyle(color: grey))),
            for (final r in yerli)
              Box(
                pad: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                child: Row(children: [
                  Checkbox(
                      value: rota.contains(r['id']),
                      onChanged: (v) {
                        if (v == true && rota.length >= enCok) {
                          msg(c, 'Bir rotaya en çok $enCok iş eklenebilir.');
                          return;
                        }
                        setState(() => v == true ? rota.add(r['id']!) : rota.remove(r['id']));
                      }),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('${rota.contains(r['id']) ? '${rota.indexOf(r['id']!) + 1}. ' : ''}${r['musteri'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('${r['makina'] ?? ''} · ${isYeri(r)}', style: const TextStyle(fontSize: 12, color: grey)),
                    ]),
                  ),
                  IconButton(icon: const Icon(Icons.directions, color: blue), tooltip: 'Yol tarifi', onPressed: () => haritaAc(c, [isYeri(r)])),
                ]),
              ),
            if (isler.length > yerli.length) Text('${isler.length - yerli.length} işte konum ve adres yok.', style: const TextStyle(fontSize: 12, color: grey)),
            if (secilen.isNotEmpty) ...[
              const SizedBox(height: 10),
              FilledButton.icon(icon: const Icon(Icons.route), label: Text('Rotayı aç (${secilen.length} durak)'), onPressed: () => haritaAc(c, [for (final r in secilen) isYeri(r)])),
              const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text('Duraklar işaretleme sırasıyla gider. Telefon tarayıcısında Google Haritalar 4 duraktan fazlasını göstermeyebilir.', style: TextStyle(fontSize: 12, color: grey))),
            ],
          ]),
        );
      });
}
