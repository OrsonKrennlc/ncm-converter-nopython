import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
// 兼容 Flutter 3.47 之前（内置 material）与之后（拆分 material_ui）两个时代。
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'src/cli.dart';
import 'src/converter.dart';
import 'src/platform_utils.dart';
import 'src/winui_theme.dart';

void main(List<String> args) {
  WidgetsFlutterBinding.ensureInitialized();
  if (args.isNotEmpty) {
    // 带命令行参数时进入 CLI 模式，挂接父控制台输出并返回对应退出码。
    attachParentConsole();
    final CliResult result = runCli(args, writeConsoleLine);
    exit(result.exitCode);
  }
  runApp(const NcmApp());
}

/// 保留旧常量名映射到 WinUI 浅色，避免外部引用失效。
class NcmColors {
  static const Color bg = WinUiColors.mica;
  static const Color panel = WinUiColors.card;
  static const Color accent = WinUiColors.accent;
  static const Color text = WinUiColors.textPrimary;
  static const Color dim = WinUiColors.textSecondary;
}

class NcmApp extends StatelessWidget {
  const NcmApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'NCM 转换器',
      debugShowCheckedModeBanner: false,
      theme: WinUiTheme.light(),
      home: const NcmHomePage(),
    );
  }
}

enum LogKind { info, ok, skip, fail }

class LogEntry {
  final String text;
  final LogKind kind;
  const LogEntry(this.text, this.kind);
}

/// 允许测试中注入自定义转换回调。
typedef ConvertRunner = Future<ConvertResult> Function(
    String inputPath, ConvertOptions options);

typedef FfmpegProbe = bool Function();
typedef FilePickerFn = Future<List<String>> Function();
typedef DirectoryPickerFn = Future<String?> Function();

class NcmHomePage extends StatefulWidget {
  final ConvertRunner? convertRunner;
  final FfmpegProbe? ffmpegProbe;
  final FilePickerFn? filePicker;
  final DirectoryPickerFn? directoryPicker;

  const NcmHomePage({
    super.key,
    this.convertRunner,
    this.ffmpegProbe,
    this.filePicker,
    this.directoryPicker,
  });

  @override
  State<NcmHomePage> createState() => _NcmHomePageState();
}

class _NcmHomePageState extends State<NcmHomePage> {
  final TextEditingController _outDirCtrl = TextEditingController();
  final ScrollController _logScroll = ScrollController();

  bool _overwrite = false;
  bool _extractCover = false;
  bool _toMp3 = false;
  late bool _ffmpegAvailable;

  bool _busy = false;
  bool _dragging = false;
  int _total = 0;
  int _done = 0;
  int _ok = 0;
  int _skipped = 0;
  int _failed = 0;

  final List<LogEntry> _logs = <LogEntry>[];

  @override
  void initState() {
    super.initState();
    _ffmpegAvailable = widget.ffmpegProbe?.call() ?? Converter.ffmpegAvailable;
  }

  @override
  void dispose() {
    _outDirCtrl.dispose();
    _logScroll.dispose();
    super.dispose();
  }

  void _appendLog(String text, LogKind kind) {
    setState(() {
      _logs.add(LogEntry(text, kind));
    });
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  Future<List<String>> _pickFilesPlatform() async {
    if (widget.filePicker != null) return widget.filePicker!();
    const XTypeGroup ncmGroup =
        XTypeGroup(label: 'NCM 音频', extensions: <String>['ncm']);
    const XTypeGroup audioGroup =
        XTypeGroup(label: '无损音频', extensions: <String>['flac', 'wav']);
    final List<XFile> files = await openFiles(
      acceptedTypeGroups: <XTypeGroup>[ncmGroup, audioGroup],
      confirmButtonText: '转换',
    );
    return files.map((XFile f) => f.path).toList();
  }

  Future<String?> _pickDirPlatform() {
    if (widget.directoryPicker != null) return widget.directoryPicker!();
    return getDirectoryPath(confirmButtonText: '选择');
  }

  Future<void> _pickFiles() async {
    if (_busy) return;
    final List<String> paths = await _pickFilesPlatform();
    if (paths.isNotEmpty) {
      _startConvert(paths);
    }
  }

  Future<void> _pickInputFolder() async {
    if (_busy) return;
    final String? dir = await _pickDirPlatform();
    if (dir != null && dir.isNotEmpty) {
      _startConvert(<String>[dir]);
    }
  }

  Future<void> _browseOutputDir() async {
    final String? dir = await _pickDirPlatform();
    if (dir != null && dir.isNotEmpty) {
      setState(() {
        _outDirCtrl.text = dir;
      });
    }
  }

  Future<void> _copyLogs() async {
    if (_logs.isEmpty) return;
    final String text = _logs.map((LogEntry e) => e.text).join('\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('日志已复制到剪贴板'),
          backgroundColor: WinUiColors.accent,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _openOutputDir() async {
    final String dir = _outDirCtrl.text.trim();
    if (dir.isNotEmpty && Directory(dir).existsSync()) {
      await revealDirectory(dir);
    } else {
      _appendLog('提示：未指定输出目录（默认与源文件同目录）。', LogKind.info);
    }
  }

  Future<void> _startConvert(List<String> rawPaths) async {
    if (_busy) {
      _appendLog('还有任务正在转换，请稍候。', LogKind.skip);
      return;
    }
    final List<String> targets = Converter.expandForUi(rawPaths);
    if (targets.isEmpty) {
      _appendLog('未找到可处理的 .ncm / .flac / .wav 文件。', LogKind.skip);
      return;
    }

    final ConvertOptions opts = ConvertOptions(
      outputDir: _outDirCtrl.text.trim(),
      overwrite: _overwrite,
      extractCover: _extractCover,
      toMp3: _toMp3 && _ffmpegAvailable,
    );

    setState(() {
      _busy = true;
      _total = targets.length;
      _done = 0;
      _ok = 0;
      _skipped = 0;
      _failed = 0;
    });
    _appendLog('开始转换 ${targets.length} 个文件...', LogKind.info);

    final ConvertRunner runner =
        widget.convertRunner ?? Converter.convertAsync;

    for (int i = 0; i < targets.length; i++) {
      ConvertResult r;
      try {
        r = await runner(targets[i], opts);
      } catch (e) {
        r = ConvertResult.fail('异常: $e', p.basename(targets[i]));
      }
      if (!mounted) return;
      setState(() {
        _done++;
        if (r.success) {
          _ok++;
          _logs.add(LogEntry('[OK] ${r.message}', LogKind.ok));
        } else if (r.skipped) {
          _skipped++;
          _logs.add(LogEntry('[跳过] ${r.message}', LogKind.skip));
        } else {
          _failed++;
          _logs.add(LogEntry('[失败] ${p.basename(targets[i])}: ${r.message}', LogKind.fail));
        }
      });
      _scrollToBottom();
    }

    if (!mounted) return;
    setState(() {
      _busy = false;
    });
  }

  Color _logColor(LogKind kind) {
    switch (kind) {
      case LogKind.ok:
        return WinUiColors.success;
      case LogKind.skip:
        return WinUiColors.caution;
      case LogKind.fail:
        return WinUiColors.critical;
      case LogKind.info:
        return WinUiColors.textPrimary;
    }
  }

  WinUiInfoBarSeverity get _infoBarSeverity {
    if (_busy) return WinUiInfoBarSeverity.info;
    if (_total == 0) {
      return _ffmpegAvailable ? WinUiInfoBarSeverity.info : WinUiInfoBarSeverity.warning;
    }
    if (_failed > 0) return WinUiInfoBarSeverity.warning;
    return WinUiInfoBarSeverity.success;
  }

  String _statusText() {
    if (_busy) {
      return '正在转换第 $_done / $_total 个文件...';
    }
    if (_total == 0) {
      return _ffmpegAvailable
          ? '就绪 · 拖入文件或点击上方按钮开始转换'
          : '就绪 · 未检测到 ffmpeg，FLAC 自动转 MP3 已关闭';
    }
    return '完成！成功 $_ok，失败 $_failed，跳过 $_skipped';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _buildHeader(),
              const SizedBox(height: 16),
              Expanded(flex: 34, child: _buildDropZone()),
              const SizedBox(height: 14),
              _buildSettingsGroup(),
              const SizedBox(height: 14),
              _buildProgressSection(),
              const SizedBox(height: 10),
              Expanded(flex: 28, child: _buildLogCard()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: <Widget>[
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: WinUiColors.accent,
            borderRadius: BorderRadius.circular(WinUiTheme.cardRadius),
          ),
          child: const Icon(Icons.music_note_rounded, color: Colors.white, size: 26),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                'NCM 转换器',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                  color: WinUiColors.textPrimary,
                  height: 1.15,
                ),
              ),
              SizedBox(height: 3),
              Text(
                '网易云音乐格式还原 · 纯解密不重新编码 · 无需 Python',
                style: TextStyle(fontSize: 12.5, color: WinUiColors.textSecondary),
              ),
            ],
          ),
        ),
        TextButton.icon(
          onPressed: _busy ? null : _openOutputDir,
          icon: const Icon(Icons.folder_open_outlined, size: 16, color: WinUiColors.textSecondary),
          label: const Text('打开输出目录',
              style: TextStyle(fontSize: 12.5, color: WinUiColors.textSecondary)),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 32),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(WinUiTheme.controlRadius)),
          ),
        ),
        const SizedBox(width: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0x0A000000),
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Text('v3.0.0',
              style: TextStyle(fontSize: 11.5, color: WinUiColors.textSecondary)),
        ),
      ],
    );
  }

  Widget _buildDropZone() {
    return DropTarget(
      onDragEntered: (DropEventDetails details) {
        setState(() => _dragging = true);
      },
      onDragExited: (DropEventDetails details) {
        setState(() => _dragging = false);
      },
      onDragDone: (DropDoneDetails details) {
        setState(() => _dragging = false);
        if (details.files.isNotEmpty) {
          _startConvert(details.files.map((DropItem f) => f.path).toList());
        }
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        decoration: BoxDecoration(
          color: _dragging ? WinUiColors.accentTint : WinUiColors.card,
          borderRadius: BorderRadius.circular(WinUiTheme.cardRadius),
          border: Border.all(
            color: _dragging ? WinUiColors.accent : WinUiColors.cardStroke,
            width: _dragging ? 1.8 : 1,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              width: _dragging ? 54 : 48,
              height: _dragging ? 54 : 48,
              decoration: BoxDecoration(
                color: _dragging ? WinUiColors.accent : WinUiColors.accentTint,
                shape: BoxShape.circle,
              ),
              child: Icon(
                _dragging ? Icons.download_done_rounded : Icons.downloading_rounded,
                size: _dragging ? 28 : 24,
                color: _dragging ? Colors.white : WinUiColors.accent,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              _dragging ? '松开鼠标立即开始转换' : '拖放 .ncm 文件或文件夹到此处',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: WinUiColors.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            const Text('支持批量与目录递归扫描，也可直接拖入 FLAC / WAV 转 MP3',
                style: TextStyle(fontSize: 12.5, color: WinUiColors.textSecondary)),
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: _busy ? null : _pickFiles,
                  icon: const Icon(Icons.music_note_outlined, size: 17),
                  label: const Text('选择文件'),
                  style: WinUiTheme.accentButtonStyle(),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _pickInputFolder,
                  icon: const Icon(Icons.folder_open_outlined, size: 17),
                  label: const Text('选择文件夹'),
                  style: WinUiTheme.standardButtonStyle(),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsGroup() {
    return Container(
      decoration: BoxDecoration(
        color: WinUiColors.card,
        borderRadius: BorderRadius.circular(WinUiTheme.cardRadius),
        border: Border.all(color: WinUiColors.cardStroke),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          WinUiSettingsCard(
            icon: Icons.output_rounded,
            title: '输出位置',
            subtitle: _outDirCtrl.text.trim().isEmpty
                ? '默认与源文件在同一文件夹'
                : _outDirCtrl.text.trim(),
            onTap: _busy ? null : _browseOutputDir,
            enabled: !_busy,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SizedBox(
                  width: 210,
                  height: 32,
                  child: TextField(
                    controller: _outDirCtrl,
                    onChanged: (_) => setState(() {}),
                    style: const TextStyle(
                        fontSize: 12.5, color: WinUiColors.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: WinUiColors.layerAlt,
                      hintText: '留空 = 与源文件同目录',
                      hintStyle: const TextStyle(
                          fontSize: 12, color: WinUiColors.textTertiary),
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      border: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(WinUiTheme.controlRadius),
                        borderSide:
                            const BorderSide(color: WinUiColors.cardStroke),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(WinUiTheme.controlRadius),
                        borderSide:
                            const BorderSide(color: WinUiColors.cardStroke),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius:
                            BorderRadius.circular(WinUiTheme.controlRadius),
                        borderSide: const BorderSide(
                            color: WinUiColors.accent, width: 1.5),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _busy ? null : _browseOutputDir,
                  style: WinUiTheme.standardButtonStyle(compact: true),
                  child: const Text('浏览…', style: TextStyle(fontSize: 13)),
                ),
              ],
            ),
          ),
          _divider(),
          WinUiSettingsCard(
            icon: Icons.music_note_rounded,
            title: '自动转为 MP3',
            subtitle: _ffmpegAvailable
                ? '将 FLAC / WAV / OGG 转为 320kbps MP3'
                : '未检测到 ffmpeg.exe，放入程序同目录或加入 PATH 后可用',
            enabled: _ffmpegAvailable && !_busy,
            onTap: (!_ffmpegAvailable || _busy)
                ? null
                : () => setState(() => _toMp3 = !_toMp3),
            trailing: WinUiSwitch(
              value: _toMp3 && _ffmpegAvailable,
              label: _ffmpegAvailable ? '' : '缺少 ffmpeg',
              onChanged: (!_ffmpegAvailable || _busy)
                  ? null
                  : (bool v) => setState(() => _toMp3 = v),
            ),
          ),
          _divider(),
          WinUiSettingsCard(
            icon: Icons.image_outlined,
            title: '导出封面图',
            subtitle: '将内嵌专辑封面另存为 PNG / JPG',
            enabled: !_busy,
            onTap: _busy
                ? null
                : () => setState(() => _extractCover = !_extractCover),
            trailing: WinUiSwitch(
              value: _extractCover,
              onChanged: _busy ? null : (bool v) => setState(() => _extractCover = v),
            ),
          ),
          _divider(),
          WinUiSettingsCard(
            icon: Icons.content_copy_outlined,
            title: '覆盖同名文件',
            subtitle: '默认保留已有文件并跳过重复转换',
            enabled: !_busy,
            onTap: _busy
                ? null
                : () => setState(() => _overwrite = !_overwrite),
            trailing: WinUiSwitch(
              value: _overwrite,
              onChanged: _busy ? null : (bool v) => setState(() => _overwrite = v),
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider() => const Padding(
        padding: EdgeInsets.only(left: 52, right: 16),
        child: Divider(height: 1, thickness: 1, color: WinUiColors.divider),
      );

  Widget _buildProgressSection() {
    final double value = _total == 0 ? 0.0 : (_done / _total).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: SizedBox(
            height: 4,
            child: LinearProgressIndicator(
              value: value,
              color: WinUiColors.accent,
              backgroundColor: const Color(0xFFE0E0E0),
            ),
          ),
        ),
        const SizedBox(height: 8),
        WinUiInfoBar(severity: _infoBarSeverity, message: _statusText()),
      ],
    );
  }

  Widget _buildLogCard() {
    return Container(
      decoration: BoxDecoration(
        color: WinUiColors.card,
        borderRadius: BorderRadius.circular(WinUiTheme.cardRadius),
        border: Border.all(color: WinUiColors.cardStroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Container(
            height: 38,
            padding: const EdgeInsets.only(left: 14, right: 8),
            decoration: const BoxDecoration(
              border: Border(
                  bottom: BorderSide(color: WinUiColors.divider, width: 1)),
            ),
            child: Row(
              children: <Widget>[
                const Text('转换记录',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: WinUiColors.textPrimary)),
                const Spacer(),
                TextButton(
                  onPressed: _logs.isEmpty ? null : _copyLogs,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(54, 28),
                    foregroundColor: WinUiColors.textSecondary,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('复制'),
                ),
                TextButton(
                  onPressed: () => setState(() => _logs.clear()),
                  style: TextButton.styleFrom(
                    minimumSize: const Size(54, 28),
                    foregroundColor: WinUiColors.textSecondary,
                    textStyle: const TextStyle(fontSize: 12),
                  ),
                  child: const Text('清空'),
                ),
              ],
            ),
          ),
          Expanded(
            child: _logs.isEmpty
                ? const Center(
                    child: Text('暂无转换记录',
                        style: TextStyle(
                            color: WinUiColors.textTertiary, fontSize: 12)),
                  )
                : ListView.builder(
                    key: const Key('logList'),
                    controller: _logScroll,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    itemCount: _logs.length,
                    itemBuilder: (BuildContext context, int index) {
                      final LogEntry e = _logs[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2.5),
                        child: Text(
                          e.text,
                          style: TextStyle(
                            fontFamily: 'Consolas',
                            fontFamilyFallback: const <String>[
                              'Microsoft YaHei',
                              'monospace'
                            ],
                            fontSize: 12,
                            height: 1.35,
                            color: _logColor(e.kind),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
