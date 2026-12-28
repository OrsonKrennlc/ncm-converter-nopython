// 无 Visual Studio 官方安装时的便携 MSVC + CMake Ninja 回退构建。
// 仅在标准 `flutter build windows --release` 不可用时使用。
// 输出目录与官方构建保持一致：build/windows/x64/runner/Release

import 'dart:io';

import 'package:path/path.dart' as p;

String? _findFile(List<String> patterns) {
  for (final String pat in patterns) {
    final File f = File(pat);
    if (f.existsSync()) return f.path;
  }
  return null;
}

Future<void> main() async {
  if (!Platform.isWindows) {
    stderr.writeln('本回退脚本仅用于 Windows。');
    exit(2);
  }
  final String repo = Directory.current.path;
  final String env = Platform.environment['PATH'] ?? '';

  // 1. 定位 MSVC（便携 BuildTools 或环境变量指定）
  final String? msvcDir = Platform.environment['NCM_PORTABLE_MSVC'] ??
      _findFile(<String>[
        r'D:\BuildTools\VC\Tools\MSVC\14.44.35207',
      ]) ??
      _firstSubDir(r'D:\BuildTools\VC\Tools\MSVC');

  // 2. 定位 Windows SDK（优先 VS 官方 Include/Lib，其次本机 NuGet 解压目录）
  final String sdkIncRoot = Platform.environment['NCM_PORTABLE_SDK_INC'] ??
      r'D:\WinSDK_Inc\c\Include';
  final String sdkLibUm = Platform.environment['NCM_PORTABLE_SDK_LIB_UM'] ??
      r'D:\WinSDK\c\um\x64';
  final String sdkLibUcrt = Platform.environment['NCM_PORTABLE_SDK_LIB_UCRT'] ??
      r'D:\WinSDK\c\ucrt\x64';
  final String sdkBin = Platform.environment['NCM_PORTABLE_SDK_BIN'] ??
      r'D:\WinSDK_Inc\c\bin';

  if (msvcDir == null) {
    stderr.writeln('未找到便携 MSVC 工具链，请使用 Visual Studio 构建。');
    exit(2);
  }

  final String? sdkVer = _findVersionDir(sdkIncRoot);
  final cmake = Platform.environment['NCM_PORTABLE_CMAKE'] ??
      _findFile(<String>[r'D:\tools\pybin\cmake\data\bin\cmake.exe']) ??
      'cmake';
  final ninja = Platform.environment['NCM_PORTABLE_NINJA'] ??
      _findFile(<String>[r'D:\tools\pybin\bin\ninja.exe']) ??
      'ninja';

  if (sdkVer == null) {
    stderr.writeln('未找到 Windows SDK 头文件目录。');
    exit(2);
  }

  final String sdkInc = p.join(sdkIncRoot, sdkVer);
  final String sdkBinVer = p.join(sdkBin, sdkVer, 'x64');
  final String flutterRoot = _resolveFlutterRoot();

  final Map<String, String> envMap = <String, String>{
    'PATH': '${p.join(msvcDir, r'bin\Hostx64\x64')};$sdkBinVer;$env',
    'INCLUDE': '${p.join(msvcDir, 'include')};${p.join(sdkInc, 'ucrt')};'
        '${p.join(sdkInc, 'shared')};${p.join(sdkInc, 'um')};'
        '${p.join(sdkInc, 'winrt')};${p.join(sdkInc, 'cppwinrt')}',
    'LIB': '${p.join(msvcDir, r'lib\x64')};$sdkLibUcrt;$sdkLibUm',
  };

  final String ephemeral =
      p.join(repo, 'windows', 'flutter', 'ephemeral');
  final String cfgFile = p.join(ephemeral, 'generated_config.cmake');
  File(cfgFile).writeAsStringSync('''
file(TO_CMAKE_PATH "${_forward(flutterRoot)}" FLUTTER_ROOT)
file(TO_CMAKE_PATH "${_forward(repo)}" PROJECT_DIR)
set(FLUTTER_VERSION "3.0.0" PARENT_SCOPE)
set(FLUTTER_VERSION_MAJOR 3 PARENT_SCOPE)
set(FLUTTER_VERSION_MINOR 0 PARENT_SCOPE)
set(FLUTTER_VERSION_PATCH 0 PARENT_SCOPE)
set(FLUTTER_VERSION_BUILD 3 PARENT_SCOPE)
list(APPEND FLUTTER_TOOL_ENVIRONMENT
  "FLUTTER_ROOT=${_escapeB(flutterRoot)}"
  "PROJECT_DIR=${_escapeB(repo)}"
  "FLUTTER_EPHEMERAL_DIR=${_escapeB(ephemeral)}"
  "FLUTTER_TARGET=${_escapeB(p.join(repo, 'lib', 'main.dart'))}"
  "DART_DEFINITIONS="
  "FLUTTER_BUILD_NAME=3.0.0"
  "FLUTTER_BUILD_NUMBER=3"
  "TREE_SHAKE_ICONS=true"
)
''');

  final String installPrefix =
      p.join(repo, 'build', 'windows', 'x64', 'runner', 'Release');

  Future<int> run(List<String> args, {Map<String, String>? extraEnv}) async {
    final ProcessResult r = await Process.run(args.first, args.sublist(1),
        workingDirectory: repo, environment: extraEnv ?? envMap, runInShell: true);
    stdout.write(r.stdout);
    stderr.write(r.stderr);
    return r.exitCode;
  }

  print('[Ninja] 1/3 tool_backend (AOT + flutter_assets)...');
  int   code = await run(<String>[
    p.join(flutterRoot, 'packages', 'flutter_tools', 'bin', 'tool_backend.bat'),
    'windows-x64', 'Release',
  ], extraEnv: <String, String>{
    ...envMap,
    'FLUTTER_ROOT': flutterRoot,
    'PROJECT_DIR': repo,
    'FLUTTER_EPHEMERAL_DIR': ephemeral,
    'FLUTTER_TARGET': p.join(repo, 'lib', 'main.dart'),
  });
  if (code != 0) exit(code);

  print('[Ninja] 2/3 CMake configure...');
  code = await run(<String>[
    cmake, '-S', p.join(repo, 'windows'), '-B', p.join(repo, 'build', 'windows', 'x64'),
    '-G', 'Ninja', '-DCMAKE_BUILD_TYPE=Release',
    '-DCMAKE_MAKE_PROGRAM=${_forward(ninja)}',
    '-DCMAKE_CXX_COMPILER=cl.exe', '-DCMAKE_C_COMPILER=cl.exe', '-DCMAKE_RC_COMPILER=rc.exe',
    '-DCMAKE_INSTALL_PREFIX=${_forward(installPrefix)}',
  ]);
  if (code != 0) exit(code);

  print('[Ninja] 3/3 CMake build --target install...');
  code = await run(<String>[cmake, '--build', p.join(repo, 'build', 'windows', 'x64'), '--target', 'install']);
  if (code != 0) exit(code);

  print('[Ninja] 构建完成: ${p.join(installPrefix, 'NCMConverter.exe')}');
}

String _forward(String s) => s.replaceAll('\\', '/');
String _escapeB(String s) => s.replaceAll(r'\', r'\\');

String? _firstSubDir(String dir) {
  final Directory d = Directory(dir);
  if (!d.existsSync()) return null;
  final List<FileSystemEntity> list = d.listSync().whereType<Directory>().toList();
  return list.isNotEmpty ? list.last.path : null;
}

String? _findVersionDir(String dir) {
  final Directory d = Directory(dir);
  if (!d.existsSync()) return null;
  for (final FileSystemEntity e in d.listSync()) {
    if (e is Directory && File(p.join(e.path, 'windows.h')).existsSync()) {
      return p.basename(e.path);
    }
    // um/windows.h 结构
    if (e is Directory && File(p.join(e.path, 'um', 'windows.h')).existsSync()) {
      return p.basename(e.path);
    }
  }
  return null;
}

String _resolveFlutterRoot() {
  final String? envRoot = Platform.environment['FLUTTER_ROOT'];
  if (envRoot != null && Directory(envRoot).existsSync()) return envRoot;
  final ProcessResult r = Process.runSync('where', <String>['flutter']);
  if (r.exitCode == 0) {
    final String first = r.stdout.toString().trim().split(RegExp(r'\r?\n')).first.trim();
    return p.dirname(p.dirname(first));
  }
  if (Directory(r'D:\flutter-sdk\flutter').existsSync()) return r'D:\flutter-sdk\flutter';
  throw StateError('未找到 Flutter SDK');
}
