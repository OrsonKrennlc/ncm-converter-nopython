// 测试用合成 NCM 生成器：按真实 NCM 容器格式与 AES/RC4 算法构造 .ncm 文件。
// 纯 Dart 实现，仅用于测试与新旧版本交叉验证，不参与生产逻辑。

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ncm_converter/src/aes.dart';
import 'package:ncm_converter/src/ncm_crypto.dart';

/// 生成一个完整合法的 NCM 文件字节。
Uint8List buildSyntheticNcm({
  required List<int> audioPlain,
  String musicName = '测试歌曲',
  List<dynamic> artists = const <dynamic>[<dynamic>['测试歌手', 12345]],
  String format = 'mp3',
  String album = '测试专辑',
  List<int>? rc4KeyBytes,
  List<int> coverBytes = const <int>[0x89, 0x50, 0x4e, 0x47, 1, 2, 3, 4, 5, 6],
  bool omitMetaPrefix = false,
}) {
  final Uint8List rc4Key = Uint8List.fromList(
      rc4KeyBytes ?? List<int>.generate(16, (int i) => (i * 37 + 11) & 0xff));

  final BytesBuilder builder = BytesBuilder();

  // 1. Magic + 2B gap
  builder.add('CTENFDAM'.codeUnits);
  builder.add(<int>[0x70, 0x01]);

  // 2. Key block
  final List<int> keyPlain =
      <int>[...'neteasecloudmusic'.codeUnits, ...rc4Key];
  final Uint8List keyCipher =
      Aes128(NcmCrypto.coreKey).encryptEcb(padPkcs7(keyPlain));
  final Uint8List keyEnc = Uint8List.fromList(keyCipher);
  for (int i = 0; i < keyEnc.length; i++) {
    keyEnc[i] ^= NcmCrypto.xorKey;
  }
  _writeUint32Le(builder, keyEnc.length);
  builder.add(keyEnc);

  // 3. Metadata block
  final Map<String, dynamic> meta = <String, dynamic>{
    'musicName': musicName,
    'album': album,
    'format': format,
    'artist': artists,
  };
  final String jsonPart = jsonEncode(meta);
  final String fullMeta = omitMetaPrefix ? jsonPart : 'music:$jsonPart';
  final Uint8List metaCipher =
      Aes128(NcmCrypto.metaKey).encryptEcb(padPkcs7(utf8.encode(fullMeta)));
  final String b64 = base64Encode(metaCipher);
  final List<int> metaTextBytes =
      utf8.encode("163 key(Don't modify):$b64").map((int b) => b ^ NcmCrypto.xorMeta).toList();
  _writeUint32Le(builder, metaTextBytes.length);
  builder.add(metaTextBytes);

  // 4. CRC + 5B gap + cover
  builder.add(<int>[0, 0, 0, 0]);
  builder.add(<int>[0, 0, 0, 0, 0]);
  _writeUint32Le(builder, coverBytes.length);
  builder.add(coverBytes);

  // 5. Audio encrypted with 256-byte periodic keystream
  final Uint8List ks = NcmCrypto.buildKeyStream(rc4Key);
  final Uint8List audioCipher = Uint8List(audioPlain.length);
  for (int i = 0; i < audioPlain.length; i++) {
    audioCipher[i] = audioPlain[i] ^ ks[i & 0xff];
  }
  builder.add(audioCipher);
  return builder.toBytes();
}

void _writeUint32Le(BytesBuilder b, int value) {
  final ByteData bd = ByteData(4)..setUint32(0, value, Endian.little);
  b.add(bd.buffer.asUint8List());
}

/// 生成带指定文件头的伪音频字节（内容确定性伪随机，可跨 MB 边界测试密钥流对齐）。
Uint8List makeFakeAudio(String headerAscii, int size, {int seed = 42}) {
  final Random rng = Random(seed);
  final Uint8List data = Uint8List(size);
  for (int i = 0; i < size; i++) {
    data[i] = rng.nextInt(256);
  }
  for (int i = 0; i < headerAscii.length && i < size; i++) {
    data[i] = headerAscii.codeUnitAt(i);
  }
  return data;
}

/// 在指定目录生成一组场景各异的样本 .ncm，返回文件路径列表。
List<File> writeSampleSuite(String dirPath) {
  final Directory dir = Directory(dirPath)..createSync(recursive: true);
  final List<File> files = <File>[
    File('${dir.path}/sample_mp3.ncm')
      ..writeAsBytesSync(buildSyntheticNcm(
        audioPlain: makeFakeAudio('ID3', 1200000, seed: 1), // >1MB 跨块
        musicName: '晴天',
        artists: <dynamic>[<dynamic>['周杰伦', 6452]],
        format: 'mp3',
        album: '叶惠美',
      )),
    File('${dir.path}/sample_flac_multi.ncm')
      ..writeAsBytesSync(buildSyntheticNcm(
        audioPlain: makeFakeAudio('fLaC', 70000, seed: 2),
        musicName: '告白/气球:测试?',
        artists: <dynamic>[<dynamic>['周杰伦', 1], <dynamic>['杨瑞代', 2]],
        format: 'flac',
        coverBytes: const <int>[0xff, 0xd8, 0xff, 0xe0, 9, 8, 7],
      )),
    File('${dir.path}/sample_fallback.ncm')
      ..writeAsBytesSync(buildSyntheticNcm(
        audioPlain: makeFakeAudio('RIFF', 4096, seed: 3),
        musicName: '',
        artists: <dynamic>[],
        format: 'mp3',
        omitMetaPrefix: true, // 测试无 music: 前缀的元数据
      )),
    File('${dir.path}/broken_magic.ncm')
      ..writeAsBytesSync(utf8.encode('NOT_A_NCM_FILE_AT_ALL')),
  ];
  return files;
}
