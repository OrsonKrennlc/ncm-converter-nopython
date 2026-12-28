import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ncm_converter/src/aes.dart';
import 'package:ncm_converter/src/cli.dart';
import 'package:ncm_converter/src/converter.dart';
import 'package:ncm_converter/src/ncm_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../tool/ncm_fixture.dart';

Uint8List hex(String s) {
  final Uint8List b = Uint8List(s.length ~/ 2);
  for (int i = 0; i < b.length; i++) {
    b[i] = int.parse(s.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return b;
}

void main() {
  group('AES-128 & PKCS7', () {
    test('FIPS-197 标准测试向量', () {
      final Aes128 aes = Aes128(hex('2b7e151628aed2a6abf7158809cf4f3c'));
      final Uint8List plain = hex('3243f6a8885a308d313198a2e0370734');
      final Uint8List cipher = hex('3925841d02dc09fbdc118597196a0b32');

      expect(aes.encryptBlock(plain), equals(cipher));
      expect(aes.decryptBlock(cipher), equals(plain));
      expect(aes.decryptEcb(aes.encryptEcb(Uint8List.fromList([...plain, ...plain]))),
          equals(Uint8List.fromList([...plain, ...plain])));
    });

    test('PKCS#7 填充与剥离', () {
      final Uint8List padded = padPkcs7(<int>[1, 2, 3]);
      expect(padded.length, 16);
      expect(stripPkcs7(padded), equals(Uint8List.fromList(<int>[1, 2, 3])));

      final Uint8List full = padPkcs7(List<int>.generate(16, (int i) => i));
      expect(full.length, 32);
      expect(stripPkcs7(full), equals(Uint8List.fromList(List<int>.generate(16, (int i) => i))));
    });
  });

  group('NCM 核心解密', () {
    test('解析头部、元数据、封面与跨 1MB 块音频解密', () {
      final Directory tmp = Directory.systemTemp.createTempSync('ncm_test_');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final Uint8List audio = makeFakeAudio('ID3', 1200507, seed: 7); // 非整数块，跨边界
      final File f = File('${tmp.path}/t.ncm')
        ..writeAsBytesSync(buildSyntheticNcm(
          audioPlain: audio,
          musicName: '夜曲',
          artists: <dynamic>[<dynamic>['周杰伦', 1], <dynamic>['群星', 2]],
          format: 'mp3',
          album: '十一月的萧邦',
        ));

      final NcmHeader h = NcmCrypto.readHeader(f.path);
      expect(h.musicName, '夜曲');
      expect(h.artistName, '周杰伦、群星');
      expect(h.albumName, '十一月的萧邦');
      expect(h.metaFormat, 'mp3');
      expect(h.audioSize, audio.length);
      expect(h.coverData.length, 10);

      final String out = '${tmp.path}/out.mp3';
      final int written = NcmCrypto.decryptAudio(f.path, h, out);
      expect(written, audio.length);
      expect(File(out).readAsBytesSync(), equals(audio));
      expect(NcmCrypto.detectFormat(NcmCrypto.peekAudioHeader(f.path, h, 16)), 'mp3');
    });

    test('非 NCM 文件头报错', () {
      final Directory tmp = Directory.systemTemp.createTempSync('ncm_bad_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final File f = File('${tmp.path}/bad.ncm')..writeAsBytesSync(utf8.encode('12345678'));
      expect(() => NcmCrypto.readHeader(f.path), throwsA(isA<NcmException>()));
    });

    test('格式探测覆盖常见魔数', () {
      expect(NcmCrypto.detectFormat(<int>[0x49, 0x44, 0x33]), 'mp3');
      expect(NcmCrypto.detectFormat(<int>[0xff, 0xfb, 0x90, 0]), 'mp3');
      expect(NcmCrypto.detectFormat(<int>[0x66, 0x4c, 0x61, 0x43]), 'flac');
      expect(NcmCrypto.detectFormat(<int>[0x52, 0x49, 0x46, 0x46]), 'wav');
      expect(NcmCrypto.detectFormat(<int>[0x4f, 0x67, 0x67, 0x53]), 'ogg');
      expect(NcmCrypto.detectFormat(<int>[0, 0, 0, 0, 0x66, 0x74, 0x79, 0x70, 1, 2, 3, 4]), 'm4a');
      expect(NcmCrypto.detectFormat(<int>[1, 2, 3]), 'unknown');
    });
  });

  group('Converter 转换与命名', () {
    test('文件名清洗与乱码判断', () {
      expect(Converter.sanitizeFileName('a/b\\c:d*e?f"g<h>i|j'), 'a_b_c_d_e_f_g_h_i_j');
      expect(Converter.sanitizeFileName('  结尾点...  '), '结尾点');
      expect(Converter.sanitizeFileName('   '), 'unnamed');
      expect(Converter.isGarbled(''), isTrue);
      expect(Converter.isGarbled('晴天'), isFalse);
    });

    test('完整 convert 流程：命名、封面、同名跳过', () {
      final Directory tmp = Directory.systemTemp.createTempSync('ncm_conv_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final List<File> files = writeSampleSuite(tmp.path);

      final File flacNcm = files[1];
      final String outDir = '${tmp.path}/out';
      final ConvertResult r1 = Converter.convert(
        flacNcm.path,
        const ConvertOptions(outputDir: '', overwrite: false, extractCover: true),
      );
      expect(r1.success, isTrue, reason: r1.message);
      final File expectedAudio = File('${flacNcm.parent.path}/周杰伦、杨瑞代 - 告白_气球_测试_.flac');
      expect(expectedAudio.existsSync(), isTrue);
      expect(File('${flacNcm.parent.path}/周杰伦、杨瑞代 - 告白_气球_测试_.jpg').existsSync(), isTrue);

      // 同名不覆盖 → skipped
      final ConvertResult r2 = Converter.convert(
        flacNcm.path,
        const ConvertOptions(overwrite: false),
      );
      expect(r2.success, isFalse);
      expect(r2.skipped, isTrue);

      // outDir 参数生效
      final ConvertResult r3 = Converter.convert(
        files[0].path,
        ConvertOptions(outputDir: outDir),
      );
      expect(r3.success, isTrue);
      expect(File('$outDir/周杰伦 - 晴天.mp3').existsSync(), isTrue);
    });

    test('expandForUi 区分目录与显式文件，expandInputs 支持通配符', () {
      final Directory tmp = Directory.systemTemp.createTempSync('ncm_exp_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      File('${tmp.path}/a.ncm').writeAsBytesSync(<int>[1]);
      File('${tmp.path}/b.flac').writeAsBytesSync(<int>[1]);
      Directory('${tmp.path}/sub').createSync();
      File('${tmp.path}/sub/c.ncm').writeAsBytesSync(<int>[1]);

      // 目录扫描只收 .ncm，不收已转出的 .flac
      final List<String> viaDir = Converter.expandInputs(<String>[tmp.path], true);
      expect(viaDir.length, 2);

      // UI 拖入目录 + 显式 flac 文件
      final List<String> viaUi =
          Converter.expandForUi(<String>[tmp.path, '${tmp.path}/b.flac']);
      expect(viaUi.length, 3);

      final List<String> viaGlob =
          Converter.expandInputs(<String>['${tmp.path}/*.ncm'], false);
      expect(viaGlob.length, 1);
    });
  });

  group('CLI 行为与退出码', () {
    test('--version / --help / 无参数 / dry-run / 退出码语义', () {
      final List<String> logs = <String>[];
      expect(runCli(<String>['--version'], logs.add).exitCode, 0);
      expect(logs.join('\n'), contains('3.0.0'));

      logs.clear();
      expect(runCli(<String>['--help'], logs.add).exitCode, 0);

      expect(runCli(<String>[], logs.add).exitCode, 2);

      final Directory tmp = Directory.systemTemp.createTempSync('ncm_cli_');
      addTearDown(() => tmp.deleteSync(recursive: true));
      writeSampleSuite(tmp.path);

      logs.clear();
      final CliResult dry = runCli(<String>[tmp.path, '-r', '--dry-run'], logs.add);
      expect(dry.exitCode, 0);
      expect(File('${tmp.path}/周杰伦 - 晴天.mp3').existsSync(), isFalse);

      // 3 个有效 ncm 成功 + 1 个 broken_magic.ncm 失败 → 退出码 1
      logs.clear();
      final String out = '${tmp.path}/cli_out';
      final CliResult partial =
          runCli(<String>[tmp.path, '-r', '-o', out], logs.add);
      expect(partial.exitCode, 1, reason: logs.join('\n'));
      expect(File('$out/周杰伦 - 晴天.mp3').existsSync(), isTrue);

      // 目录里没有有效 ncm → 退出码 2
      final Directory empty = Directory('${tmp.path}/empty')..createSync();
      expect(runCli(<String>[empty.path], logs.add).exitCode, 2);
    });
  });
}
