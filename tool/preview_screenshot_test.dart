// 生成浅色 WinUI 界面的高清预览图（加载系统中文字体供测试沙箱渲染）。
// 正式 App 本身不打包字体，直接使用操作系统默认字体。
import 'dart:io';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ncm_converter/main.dart';
import 'package:ncm_converter/src/converter.dart';
import 'package:ncm_converter/src/winui_theme.dart';

void main() {
  testWidgets('render WinUI light preview png', (WidgetTester tester) async {
    ByteData freshBytes() => ByteData.sublistView(
        Uint8List.fromList(File(r'C:/Windows/Fonts/msyh.ttc').readAsBytesSync()));
    for (final String family in <String>[
      'PreviewFont', 'Microsoft YaHei UI', 'Microsoft YaHei', 'Consolas'
    ]) {
      final FontLoader l = FontLoader(family);
      l.addFont(Future<ByteData>.value(freshBytes()));
      await l.load();
    }

    tester.view.physicalSize = const Size(1020, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final Directory tempDir =
        Directory('${Directory.systemTemp.path}/ncm_preview_mock')
          ..createSync(recursive: true);
    final List<String> mockPaths = <String>[];
    for (int i = 0; i < 3; i++) {
      final File f = File('${tempDir.path}/demo_$i.ncm')..writeAsBytesSync(<int>[1, 2]);
      mockPaths.add(f.path);
    }
    addTearDown(() => tempDir.deleteSync(recursive: true));

    final GlobalKey boundaryKey = GlobalKey();
    final ThemeData baseTheme = WinUiTheme.light();

    await tester.pumpWidget(RepaintBoundary(
      key: boundaryKey,
      child: MaterialApp(
        theme: baseTheme.copyWith(
          textTheme: baseTheme.textTheme.apply(fontFamily: 'PreviewFont'),
          primaryTextTheme: baseTheme.primaryTextTheme.apply(fontFamily: 'PreviewFont'),
        ),
        debugShowCheckedModeBanner: false,
        home: NcmHomePage(
          ffmpegProbe: () => true,
          filePicker: () async => mockPaths,
          convertRunner: (String path, ConvertOptions opts) async {
            if (path.endsWith('demo_0.ncm')) {
              return const ConvertResult.ok('周杰伦 - 晴天.mp3 (9.4 MB)', '晴天');
            } else if (path.endsWith('demo_1.ncm')) {
              return const ConvertResult.ok('林俊杰 - 江南.flac (24.1 MB) +封面', '江南');
            }
            return const ConvertResult.skip('已存在同名文件，跳过: 周杰伦 - 七里香.mp3');
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('选择文件'));
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final RenderRepaintBoundary boundary =
          boundaryKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.0);
      final ByteData? data = await image.toByteData(format: ui.ImageByteFormat.png);
      final File out = File('docs/images/ui-preview-light.png');
      out.parent.createSync(recursive: true);
      out.writeAsBytesSync(data!.buffer.asUint8List());
      print('preview saved');
    });
  });
}
