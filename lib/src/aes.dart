// 纯 Dart 实现的 AES-128（ECB 模式 + PKCS#7 填充处理）。
// 不依赖任何第三方包或原生库，保证 Windows / macOS 行为完全一致，
// 也可以脱离 Flutter 引擎在 `dart compile exe` 中直接编译运行。

import 'dart:typed_data';

/// AES-128 分组密码（仅实现 NCM 所需的 16 字节密钥、10 轮运算）。
class Aes128 {
  static const int blockSize = 16;

  static final Uint8List _sBox = _buildSBox();
  static final Uint8List _invSBox = _buildInvSBox(_sBox);

  final Uint8List _key;
  late final List<Uint8List> _roundKeys;

  Aes128(Uint8List key) : _key = Uint8List.fromList(key) {
    if (_key.length != 16) {
      throw ArgumentError('AES-128 密钥必须是 16 字节，实际 ${_key.length}');
    }
    _roundKeys = _expandKey(_key);
  }

  static int _xtime(int x) {
    final int r = (x << 1) & 0xff;
    return (x & 0x80) != 0 ? r ^ 0x1b : r;
  }

  static int _gmul(int a, int b) {
    int result = 0;
    int aa = a;
    int bb = b;
    while (bb != 0) {
      if ((bb & 1) != 0) result ^= aa;
      aa = _xtime(aa);
      bb >>= 1;
    }
    return result & 0xff;
  }

  static int _rotl8(int x, int n) => ((x << n) | (x >> (8 - n))) & 0xff;

  static Uint8List _buildSBox() {
    final Uint8List box = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      final int inv = i == 0 ? 0 : _gfPow(i, 254);
      box[i] = (inv ^
              _rotl8(inv, 1) ^
              _rotl8(inv, 2) ^
              _rotl8(inv, 3) ^
              _rotl8(inv, 4) ^
              0x63) &
          0xff;
    }
    return box;
  }

  static Uint8List _buildInvSBox(Uint8List box) {
    final Uint8List inv = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      inv[box[i]] = i;
    }
    return inv;
  }

  static int _gfPow(int base, int exp) {
    int result = 1;
    int b = base;
    int e = exp;
    while (e > 0) {
      if ((e & 1) != 0) result = _gmul(result, b);
      b = _gmul(b, b);
      e >>= 1;
    }
    return result;
  }

  static List<Uint8List> _expandKey(Uint8List key) {
    // 44 个字（每个字 4 字节），共 11 个轮密钥。
    final Uint8List w = Uint8List(176);
    w.setRange(0, 16, key);
    int rcon = 1;
    for (int bytePos = 16; bytePos < 176; bytePos += 4) {
      final Uint8List temp = Uint8List.fromList(w.sublist(bytePos - 4, bytePos));
      if (bytePos % 16 == 0) {
        // RotWord
        final int t = temp[0];
        temp[0] = temp[1];
        temp[1] = temp[2];
        temp[2] = temp[3];
        temp[3] = t;
        // SubWord
        for (int i = 0; i < 4; i++) {
          temp[i] = _sBox[temp[i]];
        }
        temp[0] ^= rcon;
        rcon = _xtime(rcon);
      }
      for (int i = 0; i < 4; i++) {
        w[bytePos + i] = w[bytePos - 16 + i] ^ temp[i];
      }
    }
    return List<Uint8List>.generate(
      11,
      (int round) => Uint8List.fromList(w.sublist(round * 16, round * 16 + 16)),
    );
  }

  /// 解密单个 16 字节分组。
  Uint8List decryptBlock(List<int> input) {
    if (input.length != 16) {
      throw ArgumentError('AES 分组必须为 16 字节');
    }
    final Uint8List s = Uint8List.fromList(input);
    _addRoundKey(s, _roundKeys[10]);

    for (int round = 9; round >= 1; round--) {
      _invShiftRows(s);
      _invSubBytes(s);
      _addRoundKey(s, _roundKeys[round]);
      _invMixColumns(s);
    }

    _invShiftRows(s);
    _invSubBytes(s);
    _addRoundKey(s, _roundKeys[0]);
    return s;
  }

  /// 加密单个 16 字节分组（主要用于测试与合成测试样本）。
  Uint8List encryptBlock(List<int> input) {
    if (input.length != 16) {
      throw ArgumentError('AES 分组必须为 16 字节');
    }
    final Uint8List s = Uint8List.fromList(input);
    _addRoundKey(s, _roundKeys[0]);

    for (int round = 1; round <= 9; round++) {
      _subBytes(s);
      _shiftRows(s);
      _mixColumns(s);
      _addRoundKey(s, _roundKeys[round]);
    }

    _subBytes(s);
    _shiftRows(s);
    _addRoundKey(s, _roundKeys[10]);
    return s;
  }

  Uint8List decryptEcb(Uint8List data) {
    if (data.length % 16 != 0) {
      throw ArgumentError('AES 输入长度不是 16 的倍数 (${data.length})');
    }
    final Uint8List out = Uint8List(data.length);
    for (int offset = 0; offset < data.length; offset += 16) {
      final Uint8List block = decryptBlock(data.sublist(offset, offset + 16));
      out.setRange(offset, offset + 16, block);
    }
    return out;
  }

  Uint8List encryptEcb(Uint8List data) {
    if (data.length % 16 != 0) {
      throw ArgumentError('AES 输入长度不是 16 的倍数 (${data.length})');
    }
    final Uint8List out = Uint8List(data.length);
    for (int offset = 0; offset < data.length; offset += 16) {
      final Uint8List block = encryptBlock(data.sublist(offset, offset + 16));
      out.setRange(offset, offset + 16, block);
    }
    return out;
  }

  static void _addRoundKey(Uint8List s, Uint8List rk) {
    for (int i = 0; i < 16; i++) {
      s[i] ^= rk[i];
    }
  }

  static void _subBytes(Uint8List s) {
    for (int i = 0; i < 16; i++) {
      s[i] = _sBox[s[i]];
    }
  }

  static void _invSubBytes(Uint8List s) {
    for (int i = 0; i < 16; i++) {
      s[i] = _invSBox[s[i]];
    }
  }

  static void _shiftRows(Uint8List s) {
    final Uint8List t = Uint8List.fromList(s);
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        s[r + 4 * c] = t[r + 4 * ((c + r) % 4)];
      }
    }
  }

  static void _invShiftRows(Uint8List s) {
    final Uint8List t = Uint8List.fromList(s);
    for (int r = 0; r < 4; r++) {
      for (int c = 0; c < 4; c++) {
        s[r + 4 * c] = t[r + 4 * ((c - r + 4) % 4)];
      }
    }
  }

  static void _mixColumns(Uint8List s) {
    for (int c = 0; c < 4; c++) {
      final int b = 4 * c;
      final int a0 = s[b];
      final int a1 = s[b + 1];
      final int a2 = s[b + 2];
      final int a3 = s[b + 3];
      s[b] = _gmul(a0, 2) ^ _gmul(a1, 3) ^ a2 ^ a3;
      s[b + 1] = a0 ^ _gmul(a1, 2) ^ _gmul(a2, 3) ^ a3;
      s[b + 2] = a0 ^ a1 ^ _gmul(a2, 2) ^ _gmul(a3, 3);
      s[b + 3] = _gmul(a0, 3) ^ a1 ^ a2 ^ _gmul(a3, 2);
    }
  }

  static void _invMixColumns(Uint8List s) {
    for (int c = 0; c < 4; c++) {
      final int b = 4 * c;
      final int a0 = s[b];
      final int a1 = s[b + 1];
      final int a2 = s[b + 2];
      final int a3 = s[b + 3];
      s[b] = _gmul(a0, 14) ^ _gmul(a1, 11) ^ _gmul(a2, 13) ^ _gmul(a3, 9);
      s[b + 1] = _gmul(a0, 9) ^ _gmul(a1, 14) ^ _gmul(a2, 11) ^ _gmul(a3, 13);
      s[b + 2] = _gmul(a0, 13) ^ _gmul(a1, 9) ^ _gmul(a2, 14) ^ _gmul(a3, 11);
      s[b + 3] = _gmul(a0, 11) ^ _gmul(a1, 13) ^ _gmul(a2, 9) ^ _gmul(a3, 14);
    }
  }
}

/// 去掉 PKCS#7 尾部填充；若尾部不构成合法填充则原样返回。
Uint8List stripPkcs7(Uint8List data) {
  if (data.isEmpty) return data;
  final int pad = data[data.length - 1];
  if (pad > 0 && pad <= 16 && data.length >= pad) {
    bool allPad = true;
    for (int i = data.length - pad; i < data.length; i++) {
      if (data[i] != pad) {
        allPad = false;
        break;
      }
    }
    if (allPad) {
      return Uint8List.fromList(data.sublist(0, data.length - pad));
    }
  }
  return data;
}

/// 添加 PKCS#7 填充（测试与构造样本用）。
Uint8List padPkcs7(List<int> data) {
  final int pad = 16 - (data.length % 16);
  final Uint8List out = Uint8List(data.length + pad);
  out.setRange(0, data.length, data);
  for (int i = data.length; i < out.length; i++) {
    out[i] = pad;
  }
  return out;
}
