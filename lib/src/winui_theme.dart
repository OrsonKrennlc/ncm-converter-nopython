// WinUI 3 (Windows App SDK Fluent Design) 浅色主题与基础控件。
// 圆角规范：控件 4px（ControlCornerRadius），容器/卡片 8px（OverlayCornerRadius）。

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class WinUiColors {
  static const Color mica = Color(0xFFF3F3F3);
  static const Color card = Color(0xFFFFFFFF);
  static const Color cardSecondary = Color(0xFFF9F9F9);
  static const Color layerAlt = Color(0xFFF4F4F4);
  static const Color cardStroke = Color(0x12000000);
  static const Color divider = Color(0x0F000000);

  static const Color accent = Color(0xFF0067C0);
  static const Color accentHover = Color(0xFF1975C9);
  static const Color accentPressed = Color(0xFF0056A8);
  static const Color accentTint = Color(0xFFEAF3FC);

  static const Color textPrimary = Color(0xE4000000);
  static const Color textSecondary = Color(0x99000000);
  static const Color textTertiary = Color(0x72000000);
  static const Color textDisabled = Color(0x5C000000);

  static const Color controlFill = Color(0xB3FFFFFF);
  static const Color controlStroke = Color(0x0F000000);
  static const Color controlStrokeBottom = Color(0x29000000);
  static const Color controlHover = Color(0xFFF0F0F0);

  // WinUI 浅色主题状态色（深文字保证可读性）
  static const Color success = Color(0xFF107C10);
  static const Color successBg = Color(0xFFDFF6DD);
  static const Color caution = Color(0xFF9D5D00);
  static const Color cautionBg = Color(0xFFFFF4CE);
  static const Color critical = Color(0xFFC42B1C);
  static const Color criticalBg = Color(0xFFFDE7E9);
  static const Color infoBg = Color(0xFFE5F1FB);
}

class WinUiTheme {
  static const double controlRadius = 4.0;
  static const double cardRadius = 8.0;

  static ThemeData light() {
    final ThemeData base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: WinUiColors.mica,
      canvasColor: WinUiColors.mica,
      colorScheme: const ColorScheme.light(
        primary: WinUiColors.accent,
        onPrimary: Colors.white,
        surface: WinUiColors.card,
        onSurface: WinUiColors.textPrimary,
        error: WinUiColors.critical,
      ),
      dividerColor: WinUiColors.divider,
      splashFactory: InkRipple.splashFactory,
      hoverColor: const Color(0x08000000),
      highlightColor: const Color(0x0D000000),
      checkboxTheme: base.checkboxTheme,
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: const Color(0xF9F9F9FF),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: WinUiColors.controlStroke),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x1A000000), blurRadius: 8, offset: Offset(0, 2)),
          ],
        ),
        textStyle: const TextStyle(fontSize: 12, color: WinUiColors.textPrimary),
      ),
    );
  }

  static ButtonStyle accentButtonStyle() {
    return ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> s) {
        if (s.contains(WidgetState.disabled)) return const Color(0xFFCCCCCC);
        if (s.contains(WidgetState.pressed)) return WinUiColors.accentPressed;
        if (s.contains(WidgetState.hovered)) return WinUiColors.accentHover;
        return WinUiColors.accent;
      }),
      foregroundColor: const WidgetStatePropertyAll<Color>(Colors.white),
      overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      elevation: const WidgetStatePropertyAll<double>(0),
      minimumSize: const WidgetStatePropertyAll<Size>(Size(120, 34)),
      padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 14, vertical: 7)),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius)),
      ),
      textStyle: const WidgetStatePropertyAll<TextStyle>(
        TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          fontFamilyFallback: <String>[
            'Microsoft YaHei UI',
            'Microsoft YaHei',
            'PingFang SC',
          ],
        ),
      ),
    );
  }

  static ButtonStyle standardButtonStyle({bool compact = false}) {
    return ButtonStyle(
      backgroundColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> s) {
        if (s.contains(WidgetState.disabled)) return const Color(0x4DFFFFFF);
        if (s.contains(WidgetState.pressed)) return const Color(0x99F3F3F3);
        if (s.contains(WidgetState.hovered)) return const Color(0xE6F9F9F9);
        return WinUiColors.controlFill;
      }),
      foregroundColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> s) {
        return s.contains(WidgetState.disabled)
            ? WinUiColors.textDisabled
            : WinUiColors.textPrimary;
      }),
      overlayColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      elevation: const WidgetStatePropertyAll<double>(0),
      side: WidgetStateProperty.resolveWith<BorderSide>((Set<WidgetState> s) {
        if (s.contains(WidgetState.disabled)) {
          return const BorderSide(color: Color(0x16000000), width: 1);
        }
        return const BorderSide(color: Color(0x14000000), width: 1);
      }),
      minimumSize: WidgetStatePropertyAll<Size>(
          Size(compact ? 68 : 110, compact ? 30 : 34)),
      padding: WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: compact ? 10 : 14, vertical: 6)),
      shape: WidgetStatePropertyAll<OutlinedBorder>(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(controlRadius)),
      ),
      textStyle: const WidgetStatePropertyAll<TextStyle>(
        TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          fontFamilyFallback: <String>[
            'Microsoft YaHei UI',
            'Microsoft YaHei',
            'PingFang SC',
          ],
        ),
      ),
    );
  }
}

/// WinUI 3 胶囊开关（ToggleSwitch）：白底灰圈 + 灰点关闭，蓝底 + 白点开启。
class WinUiSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? label;

  const WinUiSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.label,
  });

  @override
  State<WinUiSwitch> createState() => _WinUiSwitchState();
}

class _WinUiSwitchState extends State<WinUiSwitch> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final bool enabled = widget.onChanged != null;
    final bool on = widget.value;

    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: GestureDetector(
          onTap: enabled ? () => widget.onChanged!(!on) : null,
          child: Tooltip(
            message: widget.label ?? '',
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 40,
              height: 20,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: on
                    ? (_hovered && enabled
                        ? WinUiColors.accentHover
                        : WinUiColors.accent)
                    : (_hovered && enabled ? const Color(0xFFF7F7F7) : Colors.white),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                  color: on
                      ? Colors.transparent
                      : (_hovered && enabled
                          ? const Color(0xB3000000)
                          : const Color(0x80000000)),
                  width: 1.5,
                ),
              ),
              child: AnimatedAlign(
                duration: const Duration(milliseconds: 120),
                curve: Curves.easeOutCubic,
                alignment: on ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: on ? Colors.white : const Color(0x99000000),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// WinUI 3 设置卡片行（SettingsCard）：左图标 + 标题 + 说明，右侧任意控件。
class WinUiSettingsCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;
  final bool enabled;

  const WinUiSettingsCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(WinUiTheme.controlRadius),
        onTap: enabled ? onTap : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          child: Row(
            children: <Widget>[
              SizedBox(
                width: 24,
                child: Icon(icon, size: 19, color: enabled ? WinUiColors.accent : WinUiColors.textDisabled),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: enabled ? WinUiColors.textPrimary : WinUiColors.textDisabled,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12,
                        color: enabled ? WinUiColors.textSecondary : WinUiColors.textDisabled,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

enum WinUiInfoBarSeverity { info, success, warning, error }

/// WinUI 3 InfoBar 信息提示条。
class WinUiInfoBar extends StatelessWidget {
  final WinUiInfoBarSeverity severity;
  final String message;

  const WinUiInfoBar({
    super.key,
    required this.severity,
    required this.message,
  });

  @override
  Widget build(BuildContext context) {
    Color bg;
    Color fg;
    IconData icon;
    switch (severity) {
      case WinUiInfoBarSeverity.success:
        bg = WinUiColors.successBg;
        fg = WinUiColors.success;
        icon = Icons.check_circle_outline_rounded;
        break;
      case WinUiInfoBarSeverity.warning:
        bg = WinUiColors.cautionBg;
        fg = WinUiColors.caution;
        icon = Icons.warning_amber_rounded;
        break;
      case WinUiInfoBarSeverity.error:
        bg = WinUiColors.criticalBg;
        fg = WinUiColors.critical;
        icon = Icons.error_outline_rounded;
        break;
      case WinUiInfoBarSeverity.info:
        bg = WinUiColors.infoBg;
        fg = WinUiColors.accent;
        icon = Icons.info_outline_rounded;
        break;
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(WinUiTheme.controlRadius),
        border: Border.all(color: fg.withAlpha(26)),
      ),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12.5,
                color: WinUiColors.textPrimary,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
