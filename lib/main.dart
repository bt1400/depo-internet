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
const navy = Color(0xFF17181A);
const amber = Color(0xFFF08A1C);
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
double kdvTutar(R r) => r['kdv'] == '1' ? borcNet(r) * toD(r['kdv_oran']) / 100 : 0; // KDV tutarı
double borc(R r) => borcNet(r) + kdvTutar(r); // müşterinin ödeyeceği (KDV varsa dahil)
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
  String get durum => (borc <= 0 && alinan <= 0) ? 'yok' : (alinan <= 0 ? 'hic' : (kalan <= 0.5 ? 'tam' : 'kismen'));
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
      out[r['id'] ?? ''] = JobProfit(b, (fuel[k] ?? 0) * sh, (bak[k] ?? 0) * sh, (gen[ay] ?? 0) * gs);
    }
    return _pf = out;
  }

  // ---- v10: çek/senet, belgeler, avans, ödeme sözü, PIN ----
  List<R> cek = [], belge = [], avans = [];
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

  List<R> get cekUyari => cek.where((r) => (r['durum'] ?? 'bekliyor') == 'bekliyor' && gunKala(r['vade']) <= 7).toList();
  List<R> get belgeUyari => belge.where((r) => gunKala(r['bitis']) <= 30).toList();
  List<CStat> get sozGelen => cust.values.where((s) {
        final v = soz[norm(s.name)];
        return v != null && v.length >= 10 && s.kalan > 0.5 && gunKala(v.substring(0, 10)) <= 0;
      }).toList();

  Future<void> load() async {
    var raw = await loadStateRaw() ?? '';
    if (raw.isEmpty) {
      raw = await rootBundle.loadString('assets/data.json');
      saveStateRaw(raw);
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
    cek = lr('cek');
    belge = lr('belge');
    avans = lr('avans');
    soz = lm('soz');
  }

  String export() => jsonEncode({'isler': isler, 'giderler': giderler, 'mazot': mazot, 'musteriler': musteriler, 'makinalar': makinalar, 'bakim': bakim, 'telefon': telefon, 'foto': foto, 'ayar': ayar, 'gkat': gKat, 'mkat': mKat, 'renk': renk, 'gkatl': gKatList, 'mkatl': mKatList, 'isfoto': isFoto, 'personel': personel, 'puantaj': puantaj, 'puantur': puanTur, 'cek': cek, 'belge': belge, 'avans': avans, 'soz': soz});
  void commit() {
    _cs = null;
    _csYear = {};
    _hk = null;
    _top = null;
    _pf = null;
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
  // Tüm verileri sil: kayıtlar, müşteriler, makinalar, bakım, personel, çek ve fotoğraflar silinir; ayarlar (logo, PIN, firma adı) kalır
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
a
