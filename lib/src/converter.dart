// 文件转换流程、ffmpeg 调用、文件名与输入路径处理（纯 Dart，跨平台）。

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'ncm_crypto.dart';

class ConvertOptions {
  final String outputDir;
  final bool overwrite;
  final bool extractCover;
  final bool toMp3;

  const ConvertOptions({
    this.outputDir = '',
    this.overwrite = false,
    this.extractCover = false,
    this.toMp3 = false,
  });
}

class ConvertResult {
  final bool success;
  final bool skipped;
  final String message;
  final String detail;
  final String? outputPath;

  const ConvertResult({
    required this.success,
    required this.skipped,
    required this.message,
    required this.detail,
    this.outputPath,
  });

  const ConvertResult.ok(String message, String detail,
      {String? outputPath})
      : this(
          success: true,
          skipped: false,
          message: message,
          detail: detail,
          outputPath: outputPath,
        );

  const ConvertResult.skip(String message)
      : this(
          success: false,
          skipped: true,
          message: message,
          detail: '',
          outputPath: null,
        );

  const ConvertResult.fail(String message, String detail)
      : this(
          success: false,
          skipped: false,
          message: message,
          detail: detail,
          outputPath: null,
        );
}

class Converter {
  /// 查找 ffmpeg 可执行文件：程序同目录、PATH、以及 macOS 常见的 Homebrew/MacPorts 目录。
  /// macOS 从 Finder/Dock 启动的 .app 默认 PATH 不含 /opt/homebrew/bin，必须额外查找。
  static String? findFfmpeg({Map<String, String>? environment}) {
    final String binName =
        Platform.isWindows ? 'ffmpeg.exe' : 'ffmpeg';
    final List<String> candidates = <String>[];

    final String exeDir = p.dirname(Platform.resolvedExecutable);
    candidates.add(p.join(exeDir, binName));

    final Map<String, String> env =
        environment ?? Platform.environment;
    final String pathEnv = env['PATH'] ?? env['Path'] ?? '';
    final String sep = Platform.isWindows ? ';' : ':';
    for (final String dir in pathEnv.split(sep)) {
      final String clean = dir.trim().replaceAll('"', '');
      if (clean.isNotEmpty) candidates.add(p.join(clean, binName));
    }

    if (!Platform.isWindows) {
      candidates.addAll(<String>[
        '/opt/homebrew/bin/ffmpeg',
        '/usr/local/bin/ffmpeg',
        '/opt/local/bin/ffmpeg',
      ]);
    }

    for (final String cand in candidates) {
      try {
        if (File(cand).existsSync()) return cand;
      } catch (_) {
        // 忽略无效路径
      }
    }
    return null;
  }

  static bool get ffmpegAvailable => findFfmpeg() != null;

  static void transcode(String input, String output, String bitrate,
      {String? ffmpegPath}) {
    final String? ffmpeg = ffmpegPath ?? findFfmpeg();
    if (ffmpeg == null) {
      throw const NcmException('未找到 ffmpeg（放到本程序同目录，或安装到 PATH 即可启用 MP3 转码）');
    }

    Directory(p.dirname(output)).createSync(recursive: true);
    final ProcessResult r = Process.runSync(
      ffmpeg,
      <String>[
        '-y',
        '-i', input,
        '-codec:a', 'libmp3lame',
        '-b:a', bitrate,
        '-map_metadata', '0',
        '-id3v2_version', '3',
        output,
      ],
      runInShell: false,
    );

    if (r.exitCode != 0) {
      final String err = r.stderr.toString().trim();
      final List<String> lines =
          err.split('\n').map((String s) => s.trim()).where((String s) => s.isNotEmpty).toList();
      final String tail = lines.isNotEmpty ? lines.last : 'exit ${r.exitCode}';
      throw NcmException('ffmpeg 转码失败: $tail');
    }
  }

  /// 转换单个 NCM（或直接拖入的 FLAC/WAV）。本函数为纯同步实现，
  /// 在 GUI 中可通过 Isolate.run 放到后台隔离区执行，避免阻塞界面。
  static ConvertResult convert(String inputPath, ConvertOptions options,
      {String? ffmpegPath}) {
    final String ext = p.extension(inputPath).toLowerCase();

    try {
      final String destDir = options.outputDir.trim().isEmpty
          ? p.dirname(inputPath)
          : options.outputDir.trim();

      // 直接拖入的 FLAC/WAV：调 ffmpeg 转 MP3
      if (ext == '.flac' || ext == '.wav') {
        final String mp3Name = '${p.basenameWithoutExtension(inputPath)}.mp3';
        final String mp3Path = p.join(destDir, mp3Name);
        if (File(mp3Path).existsSync() && !options.overwrite) {
          return ConvertResult.skip('已存在同名文件，跳过: $mp3Name');
        }
        Directory(destDir).createSync(recursive: true);
        transcode(inputPath, mp3Path, '320k', ffmpegPath: ffmpegPath);
        final int size = File(mp3Path).lengthSync();
        return ConvertResult.ok(mp3Name, sizeText(size), outputPath: mp3Path);
      }

      if (ext != '.ncm') {
        return ConvertResult.fail('不支持的文件类型: $ext', p.basename(inputPath));
      }

      final NcmHeader info = NcmCrypto.readHeader(inputPath);
      String guess =
          NcmCrypto.detectFormat(NcmCrypto.peekAudioHeader(inputPath, info, 16));
      if (guess == 'unknown') {
        guess = info.metaFormat.isEmpty ? 'unknown' : info.metaFormat.toLowerCase();
      }

      String fmt = info.metaFormat.isEmpty ? guess : info.metaFormat.toLowerCase();
      const Set<String> known = <String>{'mp3', 'flac', 'wav', 'ogg', 'm4a', 'wma'};
      if (!known.contains(fmt)) {
        fmt = guess == 'unknown' ? 'mp3' : guess;
      }

      final String name = buildName(info, fmt, p.basenameWithoutExtension(inputPath));
      final String destPath = p.join(destDir, name);

      if (File(destPath).existsSync() && !options.overwrite) {
        return ConvertResult.skip('已存在同名文件，跳过: $name');
      }

      Directory(destDir).createSync(recursive: true);
      final int bytes = NcmCrypto.decryptAudio(inputPath, info, destPath);

      final StringBuffer sb = StringBuffer('$name (${sizeText(bytes)})');

      if (options.extractCover && info.coverData.isNotEmpty) {
        try {
          String coverExt = '.jpg';
          if (info.coverData.length > 4 &&
              info.coverData[0] == 0x89 &&
              info.coverData[1] == 0x50 &&
              info.coverData[2] == 0x4e &&
              info.coverData[3] == 0x47) {
            coverExt = '.png';
          }
          final String coverPath = p.join(
              destDir, '${p.basenameWithoutExtension(name)}$coverExt');
          File(coverPath).writeAsBytesSync(info.coverData);
          sb.write(' +封面');
        } catch (e) {
          sb.write(' (封面提取失败: $e)');
        }
      }

      String finalOutput = destPath;
      if (options.toMp3 && (fmt == 'flac' || fmt == 'wav' || fmt == 'ogg')) {
        try {
          final String mp3Path =
              p.join(destDir, '${p.basenameWithoutExtension(name)}.mp3');
          transcode(destPath, mp3Path, '320k', ffmpegPath: ffmpegPath);
          File(destPath).deleteSync();
          finalOutput = mp3Path;
          sb.write(' → ${p.basename(mp3Path)}');
        } catch (e) {
          sb.write(' (转 MP3 失败: $e)');
        }
      }

      return ConvertResult.ok(sb.toString(), p.basenameWithoutExtension(inputPath),
          outputPath: finalOutput);
    } on NcmException catch (e) {
      return ConvertResult.fail(e.message, p.basename(inputPath));
    } on FileSystemException catch (e) {
      return ConvertResult.fail('IO 错误: ${e.message}', p.basename(inputPath));
    } catch (e) {
      return ConvertResult.fail('错误: $e', p.basename(inputPath));
    }
  }

  static Future<ConvertResult> convertAsync(
      String inputPath, ConvertOptions options) async {
    // 小文件直接在当前 isolate 转换更省开销；较大文件放到后台 isolate，避免卡住界面。
    final int len = File(inputPath).lengthSync();
    if (len < 256 * 1024) {
      return convert(inputPath, options);
    }
    return Isolate.run(() => convert(inputPath, options));
  }

  static String buildName(NcmHeader info, String fmt, String fallbackStem) {
    final String artist =
        isGarbled(info.artistName) ? '' : info.artistName.trim();
    String song = isGarbled(info.musicName) ? '' : info.musicName.trim();
    if (song.isEmpty) song = fallbackStem;

    final String name = artist.isNotEmpty
        ? '${sanitizeFileName(artist)} - ${sanitizeFileName(song)}'
        : sanitizeFileName(song);
    return '$name.$fmt';
  }

  static String sanitizeFileName(String s) {
    if (s.isEmpty) return '';
    final StringBuffer sb = StringBuffer();
    for (int i = 0; i < s.length; i++) {
      final int c = s.codeUnitAt(i);
      final bool bad = c == 0x5c || // \
          c == 0x2f || // /
          c == 0x3a || // :
          c == 0x2a || // *
          c == 0x3f || // ?
          c == 0x22 || // "
          c == 0x3c || // <
          c == 0x3e || // >
          c == 0x7c || // |
          c < 32 ||
          c == 127;
      sb.writeCharCode(bad ? 0x5f : c);
    }
    String r = sb.toString().trim();
    while (r.endsWith('.') || r.endsWith(' ')) {
      r = r.substring(0, r.length - 1);
    }
    r = r.trim();
    return r.isEmpty ? 'unnamed' : r;
  }

  static bool isGarbled(String s) {
    if (s.isEmpty) return true;
    int bad = 0;
    for (int i = 0; i < s.length; i++) {
      final int c = s.codeUnitAt(i);
      if (c < 32 || (c >= 128 && c < 160)) bad++;
    }
    return bad * 10 > s.length * 3;
  }

  static String sizeText(int bytes) {
    final double mb = bytes / (1024.0 * 1024.0);
    if (mb >= 1) return '${mb.toStringAsFixed(1)} MB';
    return '${(bytes / 1024.0).round()} KB';
  }

  /// 展开命令行/拖拽输入（文件、文件夹、通配符）为去重后的文件列表。
  /// 目录默认只扫描 `.ncm`；`allowLooseAudio=true` 时额外包含 `.flac/.wav`（供 GUI 拖拽显式文件/文件夹使用）。
  static List<String> expandInputs(
    Iterable<String> inputs,
    bool recursive, {
    bool allowLooseAudioInDir = false,
  }) {
    final List<String> result = <String>[];
    final Set<String> seen = <String>{};
    final String cmpSuffix = '.ncm';

    bool acceptFile(String path) {
      final String ext = p.extension(path).toLowerCase();
      if (ext == cmpSuffix) return true;
      if (allowLooseAudioInDir && (ext == '.flac' || ext == '.wav')) return true;
      return false;
    }

    void addFile(String f) {
      final String full = p.normalize(p.absolute(f));
      final String key = Platform.isWindows ? full.toLowerCase() : full;
      if (seen.add(key)) result.add(full);
    }

    void walkDir(String dir, bool recurse) {
      try {
        final Directory d = Directory(dir);
        if (!d.existsSync()) return;
        for (final FileSystemEntity entity in d.listSync(followLinks: false)) {
          if (entity is File) {
            if (acceptFile(entity.path)) addFile(entity.path);
          } else if (entity is Directory && recurse) {
            walkDir(entity.path, true);
          }
        }
      } catch (_) {
        // 跳过无权限目录
      }
    }

    for (final String raw in inputs) {
      final String item = raw.trim().replaceAll('"', '');
      if (item.isEmpty) continue;
      try {
        // 注意：Windows 下 Dart 的 existsSync 对含 * 或 ? 的路径会抛 errno 123，
        // 因此通配符必须先于 existsSync 分支判断。
        if (item.contains('*') || item.contains('?')) {
          final String dirPart = p.dirname(item);
          final String dir = dirPart.isEmpty ? '.' : dirPart;
          final String pattern = p.basename(item);
          final StringBuffer reBuf = StringBuffer('^');
          for (final int ch in pattern.codeUnits) {
            final String c = String.fromCharCode(ch);
            if (c == '*') {
              reBuf.write('.*');
            } else if (c == '?') {
              reBuf.write('.');
            } else {
              reBuf.write(RegExp.escape(c));
            }
          }
          reBuf.write(r'$');
          final RegExp reg = RegExp(reBuf.toString(), caseSensitive: !Platform.isLinux);
          if (Directory(dir).existsSync()) {
            if (recursive) {
              _walkGlob(dir, true, reg, addFile);
            } else {
              _walkGlob(dir, false, reg, addFile);
            }
          }
        } else if (Directory(item).existsSync()) {
          walkDir(item, recursive);
        } else if (File(item).existsSync()) {
          addFile(item);
        }
      } catch (_) {
        // 忽略无法访问的项
      }
    }
    return result;
  }

  static void _walkGlob(String dir, bool recurse, RegExp reg, void Function(String) add) {
    try {
      for (final FileSystemEntity e in Directory(dir).listSync(followLinks: false)) {
        if (e is File && reg.hasMatch(p.basename(e.path))) {
          add(e.path);
        } else if (e is Directory && recurse) {
          _walkGlob(e.path, true, reg, add);
        }
      }
    } catch (_) {}
  }

  /// GUI 拖入路径展开：显式拖入的 .flac/.wav 文件会被处理，目录中仅扫描 .ncm，
  /// 避免把刚转换出的音频又捡回来二次处理（与旧版行为一致）。
  static List<String> expandForUi(Iterable<String> paths) {
    final List<String> explicit = <String>[];
    final List<String> dirs = <String>[];
    for (final String s in paths) {
      if (Directory(s).existsSync()) {
        dirs.add(s);
      } else if (File(s).existsSync()) {
        explicit.add(s);
      }
    }
    final List<String> found = <String>[...explicit];
    final Set<String> lower = explicit
        .map((String e) => p.normalize(p.absolute(e)).toLowerCase())
        .toSet();
    for (final String d in dirs) {
      for (final String f in expandInputs(<String>[d], true)) {
        if (lower.add(f.toLowerCase())) found.add(f);
      }
    }
    return found.where((String f) {
      final String ext = p.extension(f).toLowerCase();
      return ext == '.ncm' || ext == '.flac' || ext == '.wav';
    }).toList();
  }
}

