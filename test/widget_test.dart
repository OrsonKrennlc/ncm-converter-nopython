import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ncm_converter/main.dart';
import 'package:ncm_converter/src/converter.dart';
import 'package:ncm_converter/src/winui_theme.dart';

void main() {
  Future<void> setDesktopSize(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1020, 760);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
  }

  testWidgets('浅色 WinUI 主界面渲染标题、按钮和设置项', (WidgetTester tester) async {
    await setDesktopSize(tester);
    await tester.pumpWidget(const NcmApp());
    await tester.pumpAndSettle();

    expect(find.text('NCM 转换器'), findsOneWidget);
    expect(find.text('拖放 .ncm 文件或文件夹到此处'), findsOneWidget);
    expect(find.text('选择文件'), findsOneWidget);
    expect(find.text('选择文件夹'), findsOneWidget);
    expect(find.text('导出封面图'), findsOneWidget);
    expect(find.text('覆盖同名文件'), findsOneWidget);
    expect(find.text('转换记录'), findsOneWidget);

    // 验证浅色主题（背景为 Mica 浅色而非深色）
    final BuildContext ctx = tester.element(find.byType(Scaffold));
    expect(Theme.of(ctx).scaffoldBackgroundColor, WinUiColors.mica);
    expect(find.byType(WinUiSwitch), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('缺少 ffmpeg 时禁用转 MP3 开关并提示', (WidgetTester tester) async {
    await setDesktopSize(tester);
    await tester.pumpWidget(MaterialApp(
      theme: WinUiTheme.light(),
      home: NcmHomePage(ffmpegProbe: () => false),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('未检测到 ffmpeg'), findsWidgets);
    final WinUiSettingsCard mp3Card = tester.widget<WinUiSettingsCard>(
      find.widgetWithText(WinUiSettingsCard, '自动转为 MP3'),
    );
    final WinUiSwitch mp3Switch = mp3Card.trailing as WinUiSwitch;
    expect(mp3Switch.onChanged, isNull);
  });

  testWidgets('模拟选择文件并执行转换，更新 InfoBar 计数与彩色日志', (WidgetTester tester) async {
    await setDesktopSize(tester);

    final files = writeSampleSuiteForWidget();
    final List<String> paths = files;

    await tester.pumpWidget(MaterialApp(
      theme: WinUiTheme.light(),
      home: NcmHomePage(
        ffmpegProbe: () => true,
        filePicker: () async => <String>[paths[0], paths[1]],
        convertRunner: (String path, ConvertOptions opts) async {
          if (path == paths[0]) {
            return const ConvertResult.ok('周杰伦 - 晴天.mp3 (1.1 MB)', '晴天');
          }
          return const ConvertResult.fail(
              '不是有效的 NCM 文件（文件头不匹配）', 'broken');
        },
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('选择文件'));
    await tester.pumpAndSettle();

    expect(find.text('完成！成功 1，失败 1，跳过 0'), findsOneWidget);
    expect(find.textContaining('[OK] 周杰伦 - 晴天.mp3'), findsOneWidget);
    expect(find.textContaining('不是有效的 NCM 文件'), findsWidgets);
    expect(tester.takeException(), isNull);

    Directory('${Directory.systemTemp.path}/ncm_widget_suite_v3')
        .deleteSync(recursive: true);
  });
}

List<String> writeSampleSuiteForWidget() {
  final Directory dir =
      Directory('${Directory.systemTemp.path}/ncm_widget_suite_v3')
        ..createSync(recursive: true);
  final File a = File('${dir.path}/a.ncm')..writeAsBytesSync(<int>[1, 2, 3]);
  final File b = File('${dir.path}/b.ncm')..writeAsBytesSync(<int>[4, 5, 6]);
  return <String>[a.path, b.path];
}
