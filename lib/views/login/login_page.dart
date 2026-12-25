import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:window_manager/window_manager.dart';

import 'password_login.dart';
import 'qr_login.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  static const double _brandPaneWidth = 380;

  int _activeIndex = 0;

  void _switchTab(int index) {
    if (_activeIndex == index) return;
    setState(() => _activeIndex = index);
  }

  bool get _showWindowControls {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) {
      return false;
    }
    if (!Get.isRegistered<SettingsController>()) return true;
    return Get.find<SettingsController>().values['nativeTitleBar'] != 'on';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final isDark = theme.brightness == Brightness.dark;
    final isWide = MediaQuery.sizeOf(context).width >= 860;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      body: Stack(
        children: [
          // 柔和的主题色环境光背景（轻量径向渐变，避免厚重霓虹玻璃）
          Positioned(
            top: -140,
            left: -120,
            child: _ambientGlow(
              460,
              primary.withValues(alpha: isDark ? 0.16 : 0.1),
            ),
          ),
          Positioned(
            bottom: -180,
            right: -140,
            child: _ambientGlow(
              520,
              primary.withValues(alpha: isDark ? 0.12 : 0.07),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _buildTopBar(context),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 20,
                        ),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: (constraints.maxHeight - 40).clamp(
                              0.0,
                              double.infinity,
                            ),
                          ),
                          child: Center(
                            child: isWide
                                ? _buildWideCard(context)
                                : _buildCompactCard(context),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ambientGlow(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, Colors.transparent]),
        ),
      ),
    );
  }

  // ==================== 顶栏与窗口控制 ====================

  Widget _buildTopBar(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    return SizedBox(
      height: 52,
      child: Row(
        children: [
          const SizedBox(width: 16),
          if (canPop)
            _BackButton(onTap: () => Navigator.of(context).maybePop()),
          Expanded(
            child: isDesktop
                ? const DragToMoveArea(child: SizedBox.expand())
                : const SizedBox.shrink(),
          ),
          if (_showWindowControls) ...[
            _WindowButton(
              icon: Icons.remove_rounded,
              onTap: windowManager.minimize,
            ),
            _WindowButton(
              icon: Icons.crop_square_rounded,
              onTap: _toggleMaximize,
            ),
            _WindowButton(
              icon: Icons.close_rounded,
              isClose: true,
              onTap: windowManager.close,
            ),
          ] else
            const SizedBox(width: 12),
        ],
      ),
    );
  }

  static Future<void> _toggleMaximize() async {
    if (await windowManager.isMaximized()) {
      await windowManager.restore();
    } else {
      await windowManager.maximize();
    }
  }

  // ==================== 宽屏双栏卡片 ====================

  Widget _buildWideCard(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return Container(
      width: 920,
      height: 560,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: onSurface.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: isDark ? 0.08 : 0.1),
            blurRadius: 48,
            offset: const Offset(0, 20),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: _brandPaneWidth, child: _buildBrandPanel(context)),
          Expanded(child: _buildFormPanel(context)),
        ],
      ),
    );
  }

  Widget _buildBrandPanel(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final deepPrimary = Color.lerp(primary, Colors.black, 0.2) ?? primary;
    final softPrimary = Color.lerp(primary, Colors.white, 0.1) ?? primary;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [softPrimary, deepPrimary],
        ),
      ),
      child: Stack(
        children: [
          // 唱片纹理感的装饰圆环与柔光圆
          Positioned(
            top: -70,
            right: -70,
            child: _decorRing(220, Colors.white.withValues(alpha: 0.1)),
          ),
          Positioned(
            top: -20,
            right: -20,
            child: _decorRing(120, Colors.white.withValues(alpha: 0.09)),
          ),
          Positioned(
            bottom: -110,
            left: -80,
            child: _decorRing(320, Colors.white.withValues(alpha: 0.09)),
          ),
          Positioned(
            bottom: -40,
            left: -20,
            child: _decorRing(180, Colors.white.withValues(alpha: 0.08)),
          ),
          Positioned(
            right: 28,
            bottom: 92,
            child: Icon(
              Icons.music_note_rounded,
              size: 96,
              color: Colors.white.withValues(alpha: 0.1),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 品牌标识
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.35),
                        ),
                      ),
                      child: const Icon(
                        Icons.music_note_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const Text(
                      'KuGou Music',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  '让好音乐陪伴每一刻'.tr,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.3,
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  '登录后同步你的歌单与收藏'.tr,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.85),
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),
                const Spacer(),
                // 音质徽章点缀
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: const [
                    _QualityChip(label: 'Hi-Res'),
                    _QualityChip(label: 'SQ'),
                    _QualityChip(label: 'FLAC'),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _decorRing(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: color, width: 1.5),
        ),
      ),
    );
  }

  // ==================== 右侧登录表单区 ====================

  Widget _buildFormPanel(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final isCompact = MediaQuery.sizeOf(context).width < 860;

    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: isCompact ? 24 : 44,
        vertical: isCompact ? 28 : 32,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: isCompact ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (isCompact) ...[
            // 窄屏在表单上方展示品牌标识（宽屏已在左侧品牌区展示，避免重复）
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        theme.colorScheme.primary,
                        Color.lerp(
                              theme.colorScheme.primary,
                              Colors.black,
                              0.16,
                            ) ??
                            theme.colorScheme.primary,
                      ],
                    ),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                    Icons.music_note_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  'KuGou Music',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
          ],
          Text(
            '欢迎回来'.tr,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: onSurface,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '登录后同步你的歌单与收藏'.tr,
            style: TextStyle(
              fontSize: 13,
              color: onSurface.withValues(alpha: 0.55),
            ),
          ),
          const SizedBox(height: 22),
          _buildSegmentedSwitch(context),
          const SizedBox(height: 24),
          SizedBox(
            height: 286,
            child: Center(
              child: SingleChildScrollView(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  child: _activeIndex == 0
                      ? const PasswordLogin(key: ValueKey('loginFormPassword'))
                      : const QrLogin(key: ValueKey('loginFormQr')),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompactCard(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxWidth: 440),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: onSurface.withValues(alpha: 0.08)),
        boxShadow: [
          BoxShadow(
            color: primary.withValues(alpha: isDark ? 0.06 : 0.08),
            blurRadius: 32,
            offset: const Offset(0, 16),
          ),
        ],
      ),
      child: _buildFormPanel(context),
    );
  }

  Widget _buildSegmentedSwitch(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;

    final items = [
      (key: 'loginTabPassword', label: '密码登录'.tr, icon: Icons.key_rounded),
      (
        key: 'loginTabQr',
        label: '扫码登录'.tr,
        icon: Icons.qr_code_scanner_rounded,
      ),
    ];

    return Container(
      height: 44,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: onSurface.withValues(alpha: isDark ? 0.08 : 0.05),
        borderRadius: BorderRadius.circular(12),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final segmentWidth = constraints.maxWidth / 2;
          return Stack(
            children: [
              // 滑动指示块
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                left: _activeIndex * segmentWidth,
                top: 0,
                bottom: 0,
                width: segmentWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: isDark
                        ? Color.lerp(onSurface, Colors.black, 0.85)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(9),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 8,
                        offset: const Offset(0, 2),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < items.length; i++)
                    Expanded(
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          key: ValueKey(items[i].key),
                          onTap: () => _switchTab(i),
                          borderRadius: BorderRadius.circular(9),
                          child: Center(
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  items[i].icon,
                                  size: 16,
                                  color: _activeIndex == i
                                      ? primary
                                      : onSurface.withValues(alpha: 0.55),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    items[i].label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: _activeIndex == i
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                      color: _activeIndex == i
                                          ? primary
                                          : onSurface.withValues(alpha: 0.6),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

class _QualityChip extends StatelessWidget {
  final String label;

  const _QualityChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

class _BackButton extends StatelessWidget {
  final VoidCallback onTap;

  const _BackButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: onSurface.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(
            Icons.arrow_back_rounded,
            size: 20,
            color: onSurface.withValues(alpha: 0.8),
          ),
        ),
      ),
    );
  }
}

class _WindowButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onTap;
  final bool isClose;

  const _WindowButton({
    required this.icon,
    required this.onTap,
    this.isClose = false,
  });

  @override
  State<_WindowButton> createState() => _WindowButtonState();
}

class _WindowButtonState extends State<_WindowButton> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final iconColor =
        Theme.of(context).textTheme.bodyMedium?.color ?? Colors.black87;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovering = true),
      onExit: (_) => setState(() => _hovering = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: 44,
          height: 36,
          color: _hovering
              ? (widget.isClose
                    ? const Color(0xFFE81123)
                    : Colors.black.withValues(alpha: 0.07))
              : Colors.transparent,
          child: Icon(
            widget.icon,
            size: 17,
            color: _hovering && widget.isClose ? Colors.white : iconColor,
          ),
        ),
      ),
    );
  }
}
