// Ham (raw) DEFLATE çözücü, saf Dart. Web'de dart:io ZLibCodec olmadığı için kullanılır.
// RFC 1951; zlib'in "puff" örneğinin Dart karşılığıdır.
import 'dart:typed_data';

class _Huff {
  final List<int> count = List<int>.filled(16, 0);
  final List<int> symbol;
  _Huff(int n) : symbol = List<int>.filled(n, 0);
}

class _Inflater {
  final Uint8List inp;
  int pos = 0;
  int bitBuf = 0;
  int bitCnt = 0;
  final List<int> out = <int>[];
  _Inflater(this.inp);

  int bits(int need) {
    var val = bitBuf;
    while (bitCnt < need) {
      if (pos >= inp.length) throw const FormatException('Sıkıştırılmış veri eksik');
      val |= inp[pos++] << bitCnt;
      bitCnt += 8;
    }
    bitBuf = val >> need;
    bitCnt -= need;
    return val & ((1 << need) - 1);
  }

  static int _construct(_Huff h, List<int> length, int off, int n) {
    for (var l = 0; l <= 15; l++) {
      h.count[l] = 0;
    }
    for (var s = 0; s < n; s++) {
      h.count[length[off + s]]++;
    }
    if (h.count[0] == n) return 0;
    var left = 1;
    for (var l = 1; l <= 15; l++) {
      left <<= 1;
      left -= h.count[l];
      if (left < 0) return left;
    }
    final offs = List<int>.filled(16, 0);
    for (var l = 1; l < 15; l++) {
      offs[l + 1] = offs[l] + h.count[l];
    }
    for (var s = 0; s < n; s++) {
      final l = length[off + s];
      if (l != 0) h.symbol[offs[l]++] = s;
    }
    return left;
  }

  int _decode(_Huff h) {
    var code = 0, first = 0, index = 0;
    for (var l = 1; l <= 15; l++) {
      code |= bits(1);
      final count = h.count[l];
      if (code - count < first) return h.symbol[index + (code - first)];
      index += count;
      first += count;
      first <<= 1;
      code <<= 1;
    }
    throw const FormatException('Geçersiz sıkıştırma kodu');
  }

  static const _lens = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
  static const _lext = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
  static const _dists = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
  static const _dext = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];

  void _codes(_Huff lencode, _Huff distcode) {
    while (true) {
      var sym = _decode(lencode);
      if (sym < 256) {
        out.add(sym);
      } else if (sym == 256) {
        return;
      } else {
        sym -= 257;
        if (sym >= 29) throw const FormatException('Geçersiz uzunluk kodu');
        final len = _lens[sym] + bits(_lext[sym]);
        final ds = _decode(distcode);
        if (ds >= 30) throw const FormatException('Geçersiz uzaklık kodu');
        final dist = _dists[ds] + bits(_dext[ds]);
        if (dist > out.length) throw const FormatException('Geçersiz uzaklık');
        var from = out.length - dist;
        for (var i = 0; i < len; i++) {
          out.add(out[from++]);
        }
      }
    }
  }

  void _stored() {
    bitBuf = 0;
    bitCnt = 0;
    if (pos + 4 > inp.length) throw const FormatException('Sıkıştırılmış veri eksik');
    final len = inp[pos] | (inp[pos + 1] << 8);
    final nlen = inp[pos + 2] | (inp[pos + 3] << 8);
    pos += 4;
    if (len != (~nlen & 0xFFFF)) throw const FormatException('Bozuk blok');
    if (pos + len > inp.length) throw const FormatException('Sıkıştırılmış veri eksik');
    for (var i = 0; i < len; i++) {
      out.add(inp[pos++]);
    }
  }

  _Huff? _fixedLen;
  _Huff? _fixedDist;
  void _fixed() {
    if (_fixedLen == null) {
      final l = List<int>.filled(288, 0);
      for (var s = 0; s < 144; s++) {
        l[s] = 8;
      }
      for (var s = 144; s < 256; s++) {
        l[s] = 9;
      }
      for (var s = 256; s < 280; s++) {
        l[s] = 7;
      }
      for (var s = 280; s < 288; s++) {
        l[s] = 8;
      }
      _fixedLen = _Huff(288);
      _construct(_fixedLen!, l, 0, 288);
      final d = List<int>.filled(30, 5);
      _fixedDist = _Huff(30);
      _construct(_fixedDist!, d, 0, 30);
    }
    _codes(_fixedLen!, _fixedDist!);
  }

  static const _order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

  void _dynamic() {
    final nlen = bits(5) + 257;
    final ndist = bits(5) + 1;
    final ncode = bits(4) + 4;
    if (nlen > 286 || ndist > 30) throw const FormatException('Bozuk blok');
    final lengths = List<int>.filled(320, 0);
    for (var i = 0; i < ncode; i++) {
      lengths[_order[i]] = bits(3);
    }
    final lencode = _Huff(288);
    if (_construct(lencode, lengths, 0, 19) != 0) throw const FormatException('Bozuk kod tablosu');
    var idx = 0;
    while (idx < nlen + ndist) {
      var sym = _decode(lencode);
      if (sym < 16) {
        lengths[idx++] = sym;
      } else {
        var len = 0;
        if (sym == 16) {
          if (idx == 0) throw const FormatException('Bozuk kod tablosu');
          len = lengths[idx - 1];
          sym = 3 + bits(2);
        } else if (sym == 17) {
          sym = 3 + bits(3);
        } else {
          sym = 11 + bits(7);
        }
        if (idx + sym > nlen + ndist) throw const FormatException('Bozuk kod tablosu');
        while (sym-- > 0) {
          lengths[idx++] = len;
        }
      }
    }
    if (lengths[256] == 0) throw const FormatException('Bozuk kod tablosu');
    final lc = _Huff(288);
    final dc = _Huff(30);
    if (_construct(lc, lengths, 0, nlen) < 0) throw const FormatException('Bozuk kod tablosu');
    if (_construct(dc, lengths, nlen, ndist) < 0) throw const FormatException('Bozuk kod tablosu');
    _codes(lc, dc);
  }

  Uint8List run() {
    int last;
    do {
      last = bits(1);
      final type = bits(2);
      if (type == 0) {
        _stored();
      } else if (type == 1) {
        _fixed();
      } else if (type == 2) {
        _dynamic();
      } else {
        throw const FormatException('Geçersiz blok türü');
      }
    } while (last == 0);
    return Uint8List.fromList(out);
  }
}

Uint8List inflateRawBytes(List<int> data) => _Inflater(data is Uint8List ? data : Uint8List.fromList(data)).run();
