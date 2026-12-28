// 命令行模式实现（纯 Dart），供 GUI 带参调用与独立 CLI 可执行文件共用。

import 'dart:io';

import 'package:path/path.dart' as p;

import 'converter.dart';

const String kAppVersion = '3.0.0';

typedef LineWriter = void Function(String line);

class CliResult {
  final int exitCode;
  const CliResult(this.exitCode);
}

/// 执行 CLI 逻辑并返回进程退出码（0 全部成功，1 部分成功，2 有失败或跳过）。
/// [write] 用于输出一行文本（不带换行符）。Linux/macOS 下 [closeout] 可空。
CliResult runCli(List<String> argv, LineWriter write) {
  final List<String> inputs = <String>[];
  String outDir = '';
  bool force = false;
  bool recursive = false;
  bool cover = false;
  bool toMp3 = false;
  bool quiet = false;
  bool dry = false;
  bool showHelp = false;
  bool showVersion = false;

  for (int i = 0; i < argv.length; i++) {
    final String a = argv[i];
    switch (a) {
      case '-o':
      case '--output':
        if (i + 1 < argv.length) outDir = argv[++i];
        break;
      case '-f':
      case '--force':
        force = true;
        break;
      case '-r':
      case '--recursive':
        recursive = true;
        break;
      case '--cover':
        cover = true;
        break;
      case '--to-mp3':
        toMp3 = true;
        break;
      case '-q':
      case '--quiet':
        quiet = true;
        break;
      case '--dry-run':
        dry = true;
        break;
      case '-h':
      case '--help':
        showHelp = true;
        break;
      case '-v':
      case '--version':
        showVersion = true;
        break;
      default:
        if (a.startsWith('-')) {
          write('未知参数: $a');
        } else {
          inputs.add(a);
        }
    }
  }

  if (showHelp) {
    writeHelp(write);
    return const CliResult(0);
  }
  if (showVersion) {
    write('NCMConverter $kAppVersion (Flutter, no Python)');
    return const CliResult(0);
  }
  if (inputs.isEmpty) {
    writeHelp(write);
    return const CliResult(2);
  }

  final List<String> files = Converter.expandInputs(inputs, recursive);
  if (files.isEmpty) {
    write('错误: 未找到任何 .ncm / .flac / .wav 文件');
    return const CliResult(2);
  }

  if (dry) {
    write('将要转换 ${files.length} 个文件:');
    for (final String f in files) {
      write('  $f');
    }
    return const CliResult(0);
  }

  int ok = 0;
  int skipped = 0;
  int failed = 0;

  for (int i = 0; i < files.length; i++) {
    if (!quiet) write('[${i + 1}/${files.length}] ${p.basename(files[i])}');
    final ConvertResult r = Converter.convert(
      files[i],
      ConvertOptions(
        outputDir: outDir,
        overwrite: force,
        extractCover: cover,
        toMp3: toMp3,
      ),
    );
    if (r.success) {
      ok++;
      if (!quiet) write('  [OK] ${r.message}');
    } else if (r.skipped) {
      skipped++;
      write('  [跳过] ${r.message}');
    } else {
      failed++;
      write('  [失败] ${r.message}');
    }
  }

  if (!quiet) {
    write('-' * 50);
    write('完成: 成功 $ok, 跳过 $skipped, 失败 $failed');
  }

  if (failed == 0 && skipped == 0) return const CliResult(0);
  if (ok > 0) return const CliResult(1);
  return const CliResult(2);
}

void writeHelp(LineWriter write) {
  write('');
  write('NCM Converter $kAppVersion - 网易云音乐 NCM 解密工具 (Flutter)');
  write('-' * 66);
  write('用法: NCMConverter <文件|文件夹|通配符> [选项]');
  write('      不带参数运行时打开图形界面。');
  write('');
  write('选项:');
  write('  -o, --output <目录>   输出目录（默认与源文件同目录）');
  write('  -f, --force           覆盖已存在的输出文件');
  write('  -r, --recursive       递归搜索子文件夹');
  write('      --cover           同时导出封面图');
  write('      --to-mp3          解密后若是 FLAC/WAV/OGG，用 ffmpeg 转 MP3 (320k)');
  write('      --dry-run         仅列出将要转换的文件');
  write('  -q, --quiet           静默模式');
  write('  -v, --version         显示版本');
  write('  -h, --help            显示本帮助');
  write('');
  write('示例:');
  write('  NCMConverter song.ncm');
  write('  NCMConverter /Music/NCM -r --cover');
  write('');
}

/// 独立 CLI 程序入口使用的辅助：把 Dart 标准 stdout 接到 LineWriter。
LineWriter stdioLineWriter() {
  return (String line) {
    stdout.writeln(line);
    stdout.flush();
  };
}
