// 独立命令行版本入口：可用 `dart compile exe bin/ncm_converter.dart` 编译为单文件原生 CLI。
import 'dart:io';

import 'package:ncm_converter/src/cli.dart';

Future<void> main(List<String> args) async {
  final CliResult result = runCli(args, stdioLineWriter());
  exit(result.exitCode);
}
