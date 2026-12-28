// 在 Windows 未开启「开发者模式」且无管理员权限时，Flutter 原生插件符号链接创建会失败
// （ERROR_PRIVILEGE_NOT_HELD 1314）。本脚本使用 NTFS Junction（无需特权、支持跨盘）预建链接，
// Flutter 工具检测到目标一致后会自动跳过符号链接创建。

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

Future<void> main() async {
  if (!Platform.isWindows) {
    print('非 Windows 平台，无需处理插件符号链接。');
    return;
  }
  final Directory root = Directory.current;
  final File depFile = File(p.join(root.path, '.flutter-plugins-dependencies'));
  if (!depFile.existsSync()) {
    print('未找到 .flutter-plugins-dependencies，请先运行 flutter pub get。');
    return;
  }
  final Map<String, dynamic> json =
      jsonDecode(depFile.readAsStringSync()) as Map<String, dynamic>;
  final Map<String, dynamic> plugins =
      (json['plugins'] as Map<String, dynamic>? ?? <String, dynamic>{});
  final List<dynamic> winPlugins =
      (plugins['windows'] as List<dynamic>? ?? <dynamic>[]);

  final String linkDir = p.join(
      root.path, 'windows', 'flutter', 'ephemeral', '.plugin_symlinks');
  Directory(linkDir).createSync(recursive: true);

  for (final dynamic item in winPlugins) {
    final Map<String, dynamic> m = item as Map<String, dynamic>;
    final String name = m['name'] as String;
    final String target = p.normalize((m['path'] as String).trim());
    final String linkPath = p.join(linkDir, name);

    // 若已存在正确的链接则跳过
    try {
      if (Link(linkPath).existsSync() && p.canonicalize(Link(linkPath).targetSync()) == p.canonicalize(target)) {
        continue;
      }
    } catch (_) {}

    if (Link(linkPath).existsSync() || Directory(linkPath).existsSync()) {
      try {
        Link(linkPath).deleteSync();
      } catch (_) {
        // 若是普通目录则用 rd 删除空目录
        Process.runSync('cmd', <String>['/c', 'rd', linkPath]);
      }
    }

    final ProcessResult r = Process.runSync(
      'powershell',
      <String>[
        '-NoProfile',
        '-Command',
        'New-Item -ItemType Junction -Path "$linkPath" -Target "$target" | Out-Null',
      ],
    );
    if (r.exitCode != 0) {
      stderr.writeln('创建插件链接失败 ($name): ${r.stderr}');
    } else {
      print('已创建插件 Junction: $name -> $target');
    }
  }
}
