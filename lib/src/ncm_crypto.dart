// NCM 文件头解析、元数据解密与变体 RC4 音频流解密（纯 Dart，无第三方依赖）。

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'aes.dart';

class NcmException implements Exception {
  final String message;
  const NcmException(this.message);

  @override
  String toString() => message;
}

/// NCM 文件头解密后的全部信息。
class NcmHeader {
  final Uint8List rc4Key;
  String musicName;
  String artistName;
  String albumName;
  String metaFormat;
  int audioOffset;
  int audioSize;
  Uint8List coverData;
  final Map<String, dynamic> rawMeta;

  NcmHeader({
    required this.rc4Key,
    this.musicName = '',
    this.artistName = '',
    this.albumName = '',
    this.metaFormat = '',
    this.audioOffset = 0,
    this.audioSize = 0,
    Uint8List? coverData,
    Map<String, dynamic>? rawMeta,
  })  : coverData = coverData ?? Uint8List(0),
        rawMeta = rawMeta ?? <String, dynamic>{};
}

class NcmCrypto {
  static final Uint8List coreKey = _hexToBytes('687a4852416d736f356b496e62617857');
  static final Uint8List metaKey = _hexToBytes('2331346c6a6b5f215c5d2630553c2728');
  static const int xorKey = 0x64;
  static const int xorMeta = 0x63;
  static const int bufferSize = 1024 * 1024;
  static const String metaMarker = "key(Don't modify):";

  static Uint8List _hexToBytes(String hex) {
    final Uint8List out = Uint8List(hex.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  static bool _startsWithAscii(List<int> data, String ascii) {
    if (data.length < ascii.length) return false;
    for (int i = 0; i < ascii.length; i++) {
      if (data[i] != ascii.codeUnitAt(i)) return false;
    }
    return true;
  }

  static Uint8List _readExactly(RandomAccessFile raf, int count, String what) {
    final Uint8List buf = Uint8List(count);
    int off = 0;
    while (off < count) {
      final int n = raf.readIntoSync(buf, off, count - off);
      if (n <= 0) {
        throw NcmException('$what不完整: 期望 $count 字节，实际 $off 字节');
      }
      off += n;
    }
    return buf;
  }

  static int _readUint32Le(RandomAccessFile raf, String what) {
    final Uint8List b = _readExactly(raf, 4, what);
    return ByteData.sublistView(b).getUint32(0, Endian.little);
  }

  /// 读取并解密 NCM 文件头。
  static NcmHeader readHeader(String path) {
    final File file = File(path);
    RandomAccessFile raf;
    try {
      raf = file.openSync(mode: FileMode.read);
    } on FileSystemException catch (e) {
      throw NcmException('无法打开文件: ${e.message}');
    }

    try {
      final int fileLength = raf.lengthSync();
      final Uint8List magic = raf.readSync(8);
      if (magic.length != 8 || !_startsWithAscii(magic, 'CTENFDAM')) {
        throw const NcmException('不是有效的 NCM 文件（文件头不匹配）');
      }

      raf.setPositionSync(10); // 跳过 2 字节 gap
      final int keyLen = _readUint32Le(raf, '密钥长度');
      if (keyLen <= 0 || keyLen > 4 * 1024 * 1024) {
        throw NcmException('密钥块长度异常: $keyLen');
      }

      final Uint8List keyData = _readExactly(raf, keyLen, '密钥数据');
      for (int i = 0; i < keyData.length; i++) {
        keyData[i] ^= xorKey;
      }
      final Uint8List plainKey = Aes128(coreKey).decryptEcb(keyData);
      if (!_startsWithAscii(plainKey, 'neteasecloudmusic')) {
        throw const NcmException('密钥块解密后标志位不匹配，文件可能已损坏');
      }
      final Uint8List rc4Key =
          stripPkcs7(Uint8List.fromList(plainKey.sublist(17)));
      if (rc4Key.isEmpty) {
        throw const NcmException('RC4 密钥为空');
      }

      final int metaLen = _readUint32Le(raf, '元数据长度');
      if (metaLen <= 0 || metaLen > 16 * 1024 * 1024) {
        throw NcmException('元数据长度异常: $metaLen');
      }
      final Uint8List metaRaw = _readExactly(raf, metaLen, '元数据');
      for (int i = 0; i < metaRaw.length; i++) {
        metaRaw[i] ^= xorMeta;
      }

      final Map<String, dynamic> meta = _parseMetadata(metaRaw);

      // CRC32 (4B) + gap (5B) + coverLen (4B)
      raf.readSync(4);
      raf.readSync(5);
      final Uint8List coverLenBuf = raf.readSync(4);
      int coverLen = 0;
      if (coverLenBuf.length == 4) {
        coverLen = ByteData.sublistView(coverLenBuf).getUint32(0, Endian.little);
      }
      Uint8List coverData = Uint8List(0);
      if (coverLen > 0 && coverLen < 50 * 1024 * 1024) {
        coverData = _readExactly(raf, coverLen, '封面数据');
      }

      final int audioOffset = raf.positionSync();
      final int audioSize = fileLength - audioOffset;

      return NcmHeader(
        rc4Key: rc4Key,
        musicName: _metaString(meta['musicName']),
        albumName: _metaString(meta['album']).isNotEmpty
            ? _metaString(meta['album'])
            : _metaString(meta['albumName']),
        artistName: _parseArtists(meta['artist']),
        metaFormat: _metaString(meta['format']),
        audioOffset: audioOffset,
        audioSize: audioSize < 0 ? 0 : audioSize,
        coverData: coverData,
        rawMeta: meta,
      );
    } finally {
      raf.closeSync();
    }
  }

  static String _metaString(dynamic v) {
    if (v == null) return '';
    if (v is String) return v;
    if (v is num) return v.toString();
    return '';
  }

  static String _parseArtists(dynamic node) {
    if (node is! List) return '';
    final List<String> names = <String>[];
    for (final dynamic item in node) {
      final String name = _flattenArtist(item);
      if (name.isNotEmpty) names.add(name);
    }
    return names.join('、');
  }

  static String _flattenArtist(dynamic node) {
    if (node is List) {
      if (node.isEmpty) return '';
      return _flattenArtist(node.first);
    }
    if (node == null) return '';
    return node.toString();
  }

  static Map<String, dynamic> _parseMetadata(Uint8List xoredRaw) {
    final String text = utf8.decode(xoredRaw, allowMalformed: true);
    final int pos = text.indexOf(metaMarker);
    if (pos < 0) {
      throw const NcmException("元数据格式异常：缺少 key(Don't modify) 前缀");
    }

    final String tail = text.substring(pos + metaMarker.length);
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < tail.length; i++) {
      final int c = tail.codeUnitAt(i);
      final bool ok = (c >= 65 && c <= 90) ||
          (c >= 97 && c <= 122) ||
          (c >= 48 && c <= 57) ||
          c == 43 ||
          c == 47 ||
          c == 61;
      if (ok) sb.writeCharCode(c);
    }
    String b64 = sb.toString();
    final int mod = b64.length % 4;
    if (mod != 0) b64 = b64 + ('=' * (4 - mod));

    Uint8List encrypted;
    try {
      encrypted = base64Decode(b64);
    } catch (e) {
      throw NcmException('元数据 Base64 解码失败: $e');
    }

    final int padNeed = (16 - encrypted.length % 16) % 16;
    if (padNeed != 0) {
      final Uint8List padded = Uint8List(encrypted.length + padNeed);
      padded.setRange(0, encrypted.length, encrypted);
      encrypted = padded;
    }

    final Uint8List plain = stripPkcs7(Aes128(metaKey).decryptEcb(encrypted));
    String jsonText = utf8.decode(plain, allowMalformed: true);
    if (jsonText.startsWith('music:')) {
      jsonText = jsonText.substring(6);
    }
    jsonText = extractJsonObject(jsonText);

    try {
      final dynamic decoded = jsonDecode(jsonText);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      throw const NcmException('元数据 JSON 不是对象');
    } on NcmException {
      rethrow;
    } catch (e) {
      throw NcmException('元数据 JSON 解析失败: $e');
    }
  }

  /// 从字符串中提取第一个大括号配对平衡的 JSON 对象（忽略字符串内的括号）。
  static String extractJsonObject(String s) {
    final int start = s.indexOf('{');
    if (start < 0) {
      throw const NcmException('元数据中找不到 JSON 对象');
    }
    int depth = 0;
    bool inStr = false;
    bool escaped = false;
    for (int i = start; i < s.length; i++) {
      final int c = s.codeUnitAt(i);
      if (inStr) {
        if (escaped) {
          escaped = false;
        } else if (c == 0x5c) {
          escaped = true;
        } else if (c == 0x22) {
          inStr = false;
        }
        continue;
      }
      if (c == 0x22) {
        inStr = true;
      } else if (c == 0x7b) {
        depth++;
      } else if (c == 0x7d) {
        depth--;
        if (depth == 0) return s.substring(start, i + 1);
      }
    }
    throw const NcmException('元数据 JSON 未闭合');
  }

  /// 标准 RC4 KSA + 网易变体 PRGA，预计算 256 字节周期密钥流表。
  static Uint8List buildKeyStream(Uint8List key) {
    if (key.isEmpty) throw const NcmException('RC4 密钥为空');
    final Uint8List s = Uint8List(256);
    for (int i = 0; i < 256; i++) {
      s[i] = i;
    }
    int j = 0;
    for (int i = 0; i < 256; i++) {
      j = (j + s[i] + key[i % key.length]) & 0xff;
      final int t = s[i];
      s[i] = s[j];
      s[j] = t;
    }

    final Uint8List ks = Uint8List(256);
    for (int p = 0; p < 256; p++) {
      final int i = (p + 1) & 0xff;
      final int jj = (i + s[i]) & 0xff;
      ks[p] = s[(s[i] + s[jj]) & 0xff];
    }
    return ks;
  }

  /// 将 NCM 音频流解密写入目标文件，返回写入字节数。
  static int decryptAudio(String srcPath, NcmHeader info, String destPath) {
    final Uint8List ks = buildKeyStream(info.rc4Key);
    final RandomAccessFile fin = File(srcPath).openSync(mode: FileMode.read);
    final RandomAccessFile fout =
        File(destPath).openSync(mode: FileMode.write);
    try {
      fin.setPositionSync(info.audioOffset);
      int written = 0;
      int remaining = info.audioSize;
      final Uint8List buffer = Uint8List(bufferSize);
      while (remaining > 0) {
        final int want = remaining < buffer.length ? remaining : buffer.length;
        int read = 0;
        while (read < want) {
          final int n = fin.readIntoSync(buffer, read, want - read);
          if (n <= 0) break;
          read += n;
        }
        if (read <= 0) break;

        final int k = written & 0xff;
        for (int i = 0; i < read; i++) {
          buffer[i] ^= ks[(k + i) & 0xff];
        }
        fout.writeFromSync(buffer, 0, read);
        written += read;
        remaining -= read;
      }
      return written;
    } finally {
      fin.closeSync();
      fout.closeSync();
    }
  }

  /// 读取一小段解密后的音频头，用于探测真实格式。
  static Uint8List peekAudioHeader(String srcPath, NcmHeader info, int count) {
    final Uint8List ks = buildKeyStream(info.rc4Key);
    final int n = info.audioSize < count ? info.audioSize : count;
    if (n <= 0) return Uint8List(0);
    final Uint8List buf = Uint8List(n);
    final RandomAccessFile fin = File(srcPath).openSync(mode: FileMode.read);
    try {
      fin.setPositionSync(info.audioOffset);
      int off = 0;
      while (off < n) {
        final int r = fin.readIntoSync(buf, off, n - off);
        if (r <= 0) break;
        off += r;
      }
    } finally {
      fin.closeSync();
    }
    for (int i = 0; i < n; i++) {
      buf[i] ^= ks[i & 0xff];
    }
    return buf;
  }

  static String detectFormat(List<int> head) {
    if (head.length >= 3 &&
        head[0] == 0x49 &&
        head[1] == 0x44 &&
        head[2] == 0x33) {
      return 'mp3';
    }
    if (head.length >= 4 &&
        head[0] == 0x66 &&
        head[1] == 0x4c &&
        head[2] == 0x61 &&
        head[3] == 0x43) {
      return 'flac';
    }
    if (head.length >= 4 &&
        head[0] == 0x52 &&
        head[1] == 0x49 &&
        head[2] == 0x46 &&
        head[3] == 0x46) {
      return 'wav';
    }
    if (head.length >= 4 &&
        head[0] == 0x4f &&
        head[1] == 0x67 &&
        head[2] == 0x67 &&
        head[3] == 0x53) {
      return 'ogg';
    }
    if (head.length >= 2 && head[0] == 0xff && (head[1] & 0xe0) == 0xe0) {
      return 'mp3';
    }
    if (head.length >= 12 &&
        head[4] == 0x66 &&
        head[5] == 0x74 &&
        head[6] == 0x79 &&
        head[7] == 0x70) {
      return 'm4a';
    }
    return 'unknown';
  }
}
