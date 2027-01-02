import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/models/settings/settings_model.dart';
import 'package:ku_gou_music/services/app_update_service.dart';
import 'package:ku_gou_music/services/audio_output_service.dart';
import 'package:ku_gou_music/utils/layout.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/services/app_log_service.dart';
import 'package:ku_gou_music/views/settings/update_dialog.dart';
import 'package:window_manager/window_manager.dart';

/// 平台不可用的设置项统一给出原因提示并阻止修改。
bool _ensureItemAvailable(SettingsController settings, SettingItem item) {
  if (settings.isItemVisible(item)) return true;
  Get.snackbar(
    '提示'.tr,
    settings.unavailableTextOf(item),
    snackPosition: SnackPosition.BOTTOM,
  );
  return false;
}

/// 设置页面（对齐 MoeKoe Settings.vue 的布局与内容）
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final SettingsController _settings = Get.find<SettingsController>();
  int _activeTab = 0;

  /// 窄屏时左侧栏改为顶部分组 Tab（与 login_page 断点一致）；
  /// 手机横屏即使宽度超过 600 也保持移动端顶部分组 Tab
  bool _isMobileLayout(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 600 ||
      AppLayout.isPhoneLandscape(context);

  @override
  Widget build(BuildContext context) {
    // 隐藏当前平台没有任何可见设置项的分组（如移动端的「系统」分组）
    final sections = _settings.sections
        .where((section) => section.items.any(_settings.isItemVisible))
        .toList();
    final activeTab =
        sections.isEmpty ? 0 : _activeTab.clamp(0, sections.length - 1);
    final isMobile = _isMobileLayout(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final bgColor = Color.alphaBlend(
      primary.withValues(alpha: isDark ? 0.03 : 0.02),
      theme.colorScheme.surface,
    );

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(context, isMobile: isMobile),
            Expanded(
              child: isMobile
                  ? Column(
                      children: [
                        _buildTopTabs(sections, activeTab),
                        Expanded(child: _buildContent(sections, activeTab)),
                      ],
                    )
                  : Row(
                      children: [
                        _buildSidebar(sections, activeTab),
                        Expanded(child: _buildContent(sections, activeTab)),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  void _handleBack() {
    final rootNav = Navigator.of(context, rootNavigator: true);
    if (rootNav.canPop()) {
      rootNav.pop();
      return;
    }
    if (Get.isRegistered<LocalRouterController>()) {
      final router = Get.find<LocalRouterController>();
      if (router.canBack.value) {
        router.goBack();
      } else {
        router.navigateTo('/home');
      }
    }
  }

  // ==================== 顶栏 ====================

  Widget _buildHeader(BuildContext context, {required bool isMobile}) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDesktop =
        Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: onSurface.withValues(alpha: 0.07),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Tooltip(
            message: '返回'.tr,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                key: const ValueKey('settingsBackButton'),
                onTap: _handleBack,
                borderRadius: BorderRadius.circular(10),
                hoverColor: primary.withValues(alpha: 0.08),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: onSurface.withValues(alpha: 0.12),
                    ),
                  ),
                  child: Icon(
                    Icons.arrow_back_rounded,
                    size: 20,
                    color: onSurface.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Text(
            '设置'.tr,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: onSurface,
            ),
          ),
          if (!isMobile) ...[
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: primary.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                _settings.sections[_activeTab].title.tr,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: primary,
                ),
              ),
            ),
          ],
          Expanded(
            child: isDesktop
                ? const DragToMoveArea(child: SizedBox.expand())
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  // ==================== 移动端顶部分组 Tab ====================

  /// 窄屏下替代左侧栏：分组以图标+文字芯片横向滑动切换（样式对齐左侧栏激活态）
  Widget _buildTopTabs(List<SettingSection> sections, int activeTab) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: onSurface.withValues(alpha: 0.07),
            width: 1,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      height: 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: sections.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, index) {
          final section = sections[index];
          final active = activeTab == index;
          return GestureDetector(
            onTap: () => setState(() => _activeTab = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active
                    ? primary.withValues(alpha: 0.12)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    section.icon,
                    size: 16,
                    color: active ? primary : onSurface.withValues(alpha: 0.6),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    section.title.tr,
                    style: TextStyle(
                      fontSize: 14,
                      color: active
                          ? primary
                          : onSurface.withValues(alpha: 0.65),
                      fontWeight: active ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ==================== 左侧分组栏 ====================

  Widget _buildSidebar(List<SettingSection> sections, int activeTab) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      width: 232,
      decoration: BoxDecoration(
        color: isDark
            ? onSurface.withValues(alpha: 0.02)
            : Colors.white.withValues(alpha: 0.45),
        border: Border(
          right: BorderSide(color: onSurface.withValues(alpha: 0.07), width: 1),
        ),
      ),
      child: Column(
        children: [
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(14, 18, 14, 8),
              itemCount: sections.length,
              itemBuilder: (context, index) {
                final section = sections[index];
                final active = activeTab == index;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: active
                        ? primary.withValues(alpha: isDark ? 0.2 : 0.11)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      hoverColor: primary.withValues(alpha: 0.06),
                      onTap: () => setState(() => _activeTab = index),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 11,
                        ),
                        child: Row(
                          children: [
                            Icon(
                              section.icon,
                              size: 19,
                              color: active
                                  ? primary
                                  : onSurface.withValues(alpha: 0.6),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                section.title.tr,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  color: active
                                      ? primary
                                      : onSurface.withValues(alpha: 0.82),
                                  fontWeight: active
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ),
                            if (active)
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: primary.withValues(alpha: 0.8),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          // 底部：恢复出厂设置 + 版本号（全屏后不再被底栏遮挡）
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Divider(
                  height: 1,
                  thickness: 1,
                  color: onSurface.withValues(alpha: 0.07),
                ),
                const SizedBox(height: 10),
                _buildResetButton(),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    _versionLabel(),
                    style: TextStyle(
                      fontSize: 11,
                      color: onSurface.withValues(alpha: 0.45),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResetButton() {
    const danger = Color(0xFFE5484D);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('settingsResetButton'),
        onTap: _openResetConfirmation,
        borderRadius: BorderRadius.circular(8),
        hoverColor: danger.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Row(
            children: [
              const Icon(Icons.restart_alt_rounded, size: 16, color: danger),
              const SizedBox(width: 8),
              Text(
                '恢复出厂设置'.tr,
                style: const TextStyle(fontSize: 12.5, color: danger),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== 右侧内容区 ====================

  Widget _buildContent(List<SettingSection> sections, int activeTab) {
    final section = sections[activeTab];
    final primary = Theme.of(context).colorScheme.primary;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final visibleItems = section.items
        .where((item) => _settings.isItemVisible(item))
        .toList();
    final isMobile = _isMobileLayout(context);

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      child: ListView(
        key: ValueKey(activeTab),
        padding: EdgeInsets.fromLTRB(
          isMobile ? 16 : 28,
          isMobile ? 18 : 24,
          isMobile ? 16 : 28,
          32,
        ),
        children: [
          // 分组标题：图标徽标 + 标题
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(section.icon, size: 22, color: primary),
              ),
              const SizedBox(width: 14),
              Text(
                section.title.tr,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          // 设置卡片网格：横向行式卡片（左图标标题，右控件/值）
          LayoutBuilder(
            builder: (context, constraints) {
              const gap = 14.0;
              final columns = (constraints.maxWidth / 360).floor().clamp(1, 3);
              final cardWidth =
                  (constraints.maxWidth - gap * (columns - 1)) / columns;
              return Obx(
                // 显式注册集合依赖：任何设置值/提示变化都会重建卡片网格
                () {
                  _settings.values.length;
                  _settings.refreshHints.length;
                  // 音频输出设备名称与切换能力异步加载完成后同步刷新卡片显示
                  if (Get.isRegistered<AudioOutputService>()) {
                    final audioOutput = Get.find<AudioOutputService>();
                    audioOutput.devices.length;
                    audioOutput.selectedDeviceId.value;
                    audioOutput.switchingSupported.value;
                  }
                  return Wrap(
                    spacing: gap,
                    runSpacing: gap,
                    children: visibleItems
                        .map(
                          (item) => SizedBox(
                            width: cardWidth,
                            child: _SettingCard(
                              item: item,
                              settings: _settings,
                              onOpenSelection: () => _openSelection(item),
                              onAction: () => _runAction(item),
                            ),
                          ),
                        )
                        .toList(),
                  );
                },
              );
            },
          ),
          if (isMobile) ...[
            const SizedBox(height: 28),
            Center(child: _buildResetButton()),
            const SizedBox(height: 10),
            Center(
              child: Text(
                _versionLabel(),
                style: TextStyle(
                  fontSize: 11,
                  color: onSurface.withValues(alpha: 0.45),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _platformName() {
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    return 'Unknown';
  }

  String _versionLabel() {
    final service = Get.isRegistered<AppUpdateService>()
        ? Get.find<AppUpdateService>()
        : null;
    final version = service?.currentVersion ?? '';
    final shown = version.isEmpty ? '1.0.0' : version;
    return 'KuGou Music  ·  v$shown - ${_platformName()}';
  }

  // ==================== 交互入口 ====================

  void _openSelection(SettingItem item) {
    Get.dialog(_SelectionDialog(item: item, settings: _settings));
  }

  void _runAction(SettingItem item) {
    switch (item.key) {
      case 'shortcuts':
        Get.dialog(_ShortcutDialog(settings: _settings));
        break;
      case 'onboardingGuide':
        Get.snackbar('提示'.tr, '新手引导即将上线'.tr);
        break;
      case 'pwa':
        Get.snackbar('提示'.tr, '请在 Web 环境下安装'.tr);
        break;
      case 'checkUpdate':
        final service = Get.isRegistered<AppUpdateService>()
            ? Get.find<AppUpdateService>()
            : Get.put(AppUpdateService());
        unawaited(showUpdateDialog(service: service, manual: true));
        break;
      default:
        break;
    }
  }

  Future<void> _runLogAction(String action) async {
    if (action == 'open-path') {
      try {
        final dir = await AppLogService.logDirectory();
        if (Platform.isWindows) {
          await Process.start('explorer', [dir.path]);
        } else if (Platform.isMacOS) {
          await Process.start('open', [dir.path]);
        } else if (Platform.isLinux) {
          await Process.start('xdg-open', [dir.path]);
        }
      } catch (e) {
        Get.snackbar('提示'.tr, '打开目录失败: $e'.tr);
      }
    } else if (action == 'export-log') {
      try {
        final file = await AppLogService.exportLog();
        if (file == null) {
          Get.snackbar('提示'.tr, '当前无运行日志可导出'.tr);
        } else {
          Get.snackbar(
            '导出成功'.tr,
            '日志已脱敏并导出到:\n${file.path}',
            duration: const Duration(seconds: 5),
            snackPosition: SnackPosition.BOTTOM,
          );
        }
      } catch (e) {
        Get.snackbar('提示'.tr, '导出日志失败: $e'.tr);
      }
    }
  }

  void _openResetConfirmation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : Colors.white,
        surfaceTintColor: Colors.transparent,
        title: Text('提示'.tr),
        content: Text('你确认要恢复出厂设置吗？此操作会清空所有本地设置。'.tr),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('取消'.tr),
          ),
          TextButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await _settings.resetAll();
              Get.snackbar('提示'.tr, '恢复出厂设置成功'.tr);
            },
            child: Text('确定'.tr, style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}

// ==================== 设置卡片 ====================

class _SettingCard extends StatefulWidget {
  final SettingItem item;
  final SettingsController settings;
  final VoidCallback onOpenSelection;
  final VoidCallback onAction;

  const _SettingCard({
    required this.item,
    required this.settings,
    required this.onOpenSelection,
    required this.onAction,
  });

  @override
  State<_SettingCard> createState() => _SettingCardState();
}

class _SettingCardState extends State<_SettingCard> {
  bool _hovered = false;

  bool get _isToggle => widget.item.type == SettingItemType.toggle;

  void _handleTap() {
    final item = widget.item;
    if (!_ensureItemAvailable(widget.settings, item)) return;
    if (item.type == SettingItemType.action) {
      widget.onAction();
      return;
    }
    if (_isToggle) {
      widget.settings.toggle(item);
      return;
    }
    widget.onOpenSelection();
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final isDark = theme.brightness == Brightness.dark;
    final showHint = widget.settings.refreshHints.contains(item.key);
    final enabled = widget.settings.values[item.key] == 'on';

    String? subtitle;
    Color subtitleColor = onSurface.withValues(alpha: 0.52);
    if (item.showRefreshHint && showHint) {
      subtitle = item.refreshHintText.tr;
      subtitleColor = const Color(0xFFD97706);
    } else if (_isToggle) {
      subtitle = enabled ? '开启'.tr : '关闭'.tr;
    }

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        height: 76,
        decoration: BoxDecoration(
          color: isDark
              ? onSurface.withValues(alpha: _hovered ? 0.06 : 0.035)
              : (_hovered ? primary.withValues(alpha: 0.03) : Colors.white),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: _hovered
                ? primary.withValues(alpha: 0.4)
                : onSurface.withValues(alpha: 0.08),
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: primary.withValues(alpha: _hovered ? 0.09 : 0.0),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: _handleTap,
            borderRadius: BorderRadius.circular(14),
            splashColor: primary.withValues(alpha: 0.06),
            highlightColor: primary.withValues(alpha: 0.04),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                children: [
                  // 左侧图标徽标
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: isDark ? 0.18 : 0.09),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(item.icon, size: 19, color: primary),
                  ),
                  const SizedBox(width: 12),
                  // 标题 + 状态/提示副行
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.label.tr,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: onSurface.withValues(alpha: 0.9),
                          ),
                        ),
                        if (subtitle != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            subtitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: subtitleColor,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  // 右侧控件区
                  if (item.helpLink != null) ...[
                    GestureDetector(
                      onTap: () => _openHelpLink(item.helpLink!),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.help_outline_rounded,
                          size: 17,
                          color: onSurface.withValues(alpha: 0.45),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                  ],
                  if (_isToggle)
                    _SettingSwitch(
                      value: enabled,
                      onChanged: () {
                        if (_ensureItemAvailable(widget.settings, item)) {
                          widget.settings.toggle(item);
                        }
                      },
                    )
                  else
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 128),
                      child: item.type == SettingItemType.action
                          ? _buildActionPill()
                          : _buildSelectValue(),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildActionPill() {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        widget.settings.displayTextOf(widget.item).tr,
        textAlign: TextAlign.center,
        overflow: TextOverflow.ellipsis,
        maxLines: 1,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: primary,
        ),
      ),
    );
  }

  Widget _buildSelectValue() {
    final item = widget.item;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final muted = onSurface.withValues(alpha: 0.58);
    return Row(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Flexible(
          child: Text(
            widget.settings.displayTextOf(item).tr,
            style: TextStyle(fontSize: 12.5, color: muted),
            overflow: TextOverflow.ellipsis,
            maxLines: 1,
          ),
        ),
        const SizedBox(width: 2),
        Icon(Icons.chevron_right_rounded, size: 18, color: muted),
      ],
    );
  }

  void _openHelpLink(String url) {
    try {
      if (Platform.isWindows) {
        Process.start('explorer', [url]);
      } else if (Platform.isMacOS) {
        Process.start('open', [url]);
      } else if (Platform.isLinux) {
        Process.start('xdg-open', [url]);
      }
    } catch (_) {
      Get.snackbar('帮助链接'.tr, url);
    }
  }
}

/// 自定义开关（对齐 Vue 版 40x22 圆角滑块）
class _SettingSwitch extends StatelessWidget {
  final bool value;
  final VoidCallback onChanged;

  const _SettingSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return GestureDetector(
      onTap: onChanged,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 40,
        height: 22,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value
              ? primary
              : (Theme.of(context).brightness == Brightness.dark
                    ? Colors.white24
                    : const Color(0xFFD9D9D9)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 200),
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.15),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ==================== 选项弹窗 ====================

class _SelectionDialog extends StatefulWidget {
  final SettingItem item;
  final SettingsController settings;

  const _SelectionDialog({required this.item, required this.settings});

  @override
  State<_SelectionDialog> createState() => _SelectionDialogState();
}

class _SelectionDialogState extends State<_SelectionDialog> {
  String _fontSearch = '';

  // 表单状态（代理 / RPC）
  final _formController = TextEditingController();
  bool _testing = false;
  String _testResult = '';
  bool _testSuccess = false;

  // 音频输出设备
  bool _audioLoading = false;
  List<AudioOutputDeviceInfo> _audioDevices = const [];
  bool _audioSwitchingSupported = false;

  // DPI 滑杆
  late double _dpiScale;

  SettingItem get item => widget.item;
  SettingsController get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _dpiScale = double.tryParse(settings.values['dpiScale'] ?? '1.0') ?? 1.0;
    if (item.key == 'proxy') {
      _formController.text = settings.values['proxyUrl'] ?? '';
    }
    if (item.key == 'apiBaseUrlMode') {
      _formController.text = settings.values['apiBaseUrl'] ?? '';
    }
    if (item.type == SettingItemType.audioOutput) {
      _loadAudioDevices();
    }
  }

  Future<void> _loadAudioDevices() async {
    final service = Get.isRegistered<AudioOutputService>()
        ? Get.find<AudioOutputService>()
        : null;
    if (service == null) {
      if (mounted) {
        setState(() {
          _audioLoading = false;
          _audioDevices = const [];
          _audioSwitchingSupported = false;
        });
      }
      return;
    }
    setState(() {
      _audioLoading = true;
      _audioSwitchingSupported = service.switchingSupported.value;
    });
    final list = await service.loadDevices();
    if (!mounted) return;
    setState(() {
      _audioLoading = false;
      _audioDevices = list;
      _audioSwitchingSupported = service.switchingSupported.value;
    });
  }

  @override
  void dispose() {
    _formController.dispose();
    super.dispose();
  }

  void _selectOption(SettingOption option) {
    if (!_ensureItemAvailable(settings, item)) return;
    // 日志项：直接执行动作，不保存
    if (item.key == 'log') {
      Navigator.of(context).pop();
      final pageState = context.findAncestorStateOfType<_SettingsPageState>();
      pageState?._runLogAction(option.value);
      return;
    }
    settings.setValue(item.key, option.value);
    if (!item.keepOpen) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final mediaHeight = MediaQuery.of(context).size.height;

    return Dialog(
      // 原版弹窗为纯白底（M3 默认会用主色染 surfaceContainerHigh，导致整块偏色）
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? Theme.of(context).colorScheme.surface
          : Colors.white,
      // 防御性关闭 M3 色调叠加（当前 Flutter 默认已透明）
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 400,
          maxHeight: mediaHeight * 0.62,
        ),
        child: Stack(
          children: [
            Padding(
              padding: const EdgeInsets.all(25),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    (item.selectionTitle ?? item.label).tr,
                    style: const TextStyle(fontSize: 20),
                  ),
                  const SizedBox(height: 20),
                  // 字体搜索框
                  if (item.type == SettingItemType.font)
                    TextField(
                      decoration: InputDecoration(
                        hintText: '搜索字体...'.tr,
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.all(12),
                      ),
                      onChanged: (v) => setState(() => _fontSearch = v),
                    ),
                  // 选项列表 / 特殊内容（显式注册依赖，值变化时重建弹窗内容）
                  Flexible(
                    child: Obx(() {
                      settings.values.length;
                      return _buildBody();
                    }),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(96, 40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text('关闭'.tr, style: TextStyle(fontSize: 16)),
                  ),
                ],
              ),
            ),
            // 帮助链接
            if (item.helpLink != null)
              Positioned(
                top: 12,
                right: 12,
                child: GestureDetector(
                  onTap: () {
                    try {
                      if (Platform.isWindows) {
                        Process.start('explorer', [item.helpLink!]);
                      } else if (Platform.isMacOS) {
                        Process.start('open', [item.helpLink!]);
                      } else if (Platform.isLinux) {
                        Process.start('xdg-open', [item.helpLink!]);
                      }
                    } catch (_) {
                      Get.snackbar('帮助链接'.tr, item.helpLink!);
                    }
                  },
                  child: Icon(Icons.help_outline, size: 18, color: primary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    switch (item.key) {
      case 'highDpi':
        return _buildOptionsWithExtra(extra: _buildDpiSlider());
      case 'apiMode':
        return _buildOptionsWithExtra(
          extra: settings.values['apiMode'] == 'on' ? _buildApiInfo() : null,
        );
      case 'apiBaseUrlMode':
        return _buildOptionsWithExtra(
          extra: settings.values['apiBaseUrlMode'] == 'custom'
              ? _buildApiUrlForm()
              : null,
        );
      case 'proxy':
        return _buildOptionsWithExtra(
          extra: settings.values['proxy'] == 'on' ? _buildProxyForm() : null,
        );
      default:
        break;
    }

    if (item.type == SettingItemType.font) return _buildFontList();
    if (item.type == SettingItemType.audioOutput) return _buildAudioList();
    return _buildOptionList(item.options);
  }

  Widget _buildOptionsWithExtra({Widget? extra}) {
    return ListView(
      shrinkWrap: true,
      children: [...item.options.map(_optionTile), ?extra],
    );
  }

  Widget _buildOptionList(List<SettingOption> options) {
    return ListView(
      shrinkWrap: true,
      children: options.map(_optionTile).toList(),
    );
  }

  Widget _optionTile(SettingOption option) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: Theme.of(
            context,
          ).colorScheme.primary.withValues(alpha: 0.08),
          onTap: () => _selectOption(option),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Text(option.displayText.tr),
          ),
        ),
      ),
    );
  }

  // ---------- 字体列表 ----------

  Widget _buildFontList() {
    final query = _fontSearch.toLowerCase();
    final fonts = SettingsController.fontOptions
        .where(
          (o) => query.isEmpty || o.displayText.toLowerCase().contains(query),
        )
        .toList();
    if (fonts.isEmpty) {
      return Center(child: Text('默认字体'.tr));
    }
    return ListView(
      shrinkWrap: true,
      children: fonts.map((option) {
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              hoverColor: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.08),
              onTap: () {
                settings.setValue(item.key, option.value);
                Navigator.of(context).pop();
              },
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  option.displayText.tr,
                  style: TextStyle(
                    fontFamily: option.value.isEmpty ? null : option.value,
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  // ---------- 音频输出设备 ----------

  Widget _buildAudioList() {
    if (_audioLoading) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text('正在获取设备列表...'.tr),
      );
    }
    final selected = settings.values['audioOutputDevice'] ?? 'default';
    final isSelectedDefault = selected.isEmpty || selected == 'default';
    return ListView(
      shrinkWrap: true,
      children: [
        _audioOptionTile('默认'.tr, 'default', selected: isSelectedDefault),
        ..._audioDevices.map(
          (d) => _audioOptionTile(
            d.isDefault ? '${d.name}（系统默认）'.tr : d.name,
            d.id,
            selected: !isSelectedDefault && selected == d.id,
          ),
        ),
        if (_audioDevices.isEmpty)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              (_audioSwitchingSupported
                      ? '未检测到其他音频输出设备'
                      : '当前平台由系统自动选择输出设备')
                  .tr,
              style: const TextStyle(color: Color(0xFF999999), fontSize: 13),
            ),
          )
        else if (!_audioSwitchingSupported)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              '当前平台由系统自动选择输出设备'.tr,
              style: const TextStyle(color: Color(0xFF999999), fontSize: 13),
            ),
          ),
      ],
    );
  }

  Widget _audioOptionTile(
    String label,
    String id, {
    required bool selected,
  }) {
    final primary = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Material(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: primary.withValues(alpha: 0.08),
          onTap: () => _selectAudioDevice(id),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                if (selected)
                  Icon(Icons.check_rounded, size: 18, color: primary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _selectAudioDevice(String id) async {
    final service = Get.isRegistered<AudioOutputService>()
        ? Get.find<AudioOutputService>()
        : null;
    if (id != 'default' &&
        service != null &&
        !service.switchingSupported.value) {
      Get.snackbar(
        '提示'.tr,
        '当前平台不支持手动切换音频输出设备'.tr,
        snackPosition: SnackPosition.BOTTOM,
      );
      return;
    }
    if (service != null) {
      final ok = await service.selectDevice(id);
      if (!mounted) return;
      if (!ok) {
        Get.snackbar(
          '提示'.tr,
          '切换音频输出设备失败'.tr,
          snackPosition: SnackPosition.BOTTOM,
        );
        return;
      }
    }
    settings.setValue(item.key, id);
    if (mounted) Navigator.of(context).pop();
  }

  // ---------- 高 DPI 滑杆 ----------

  Widget _buildDpiSlider() {
    return Container(
      margin: const EdgeInsets.only(top: 15),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Theme.of(context).scaffoldBackgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '缩放因子: ${_dpiScale.toStringAsFixed(1)}'.tr,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(width: 8),
              Text(
                '实时生效'.tr,
                style: TextStyle(fontSize: 12, color: Color(0xFF666666)),
              ),
            ],
          ),
          Slider(
            value: _dpiScale,
            min: 0.5,
            max: 2.0,
            divisions: 15,
            onChanged: (v) {
              setState(() => _dpiScale = v);
              settings.setValue('dpiScale', v.toStringAsFixed(1));
            },
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '0.5',
                  style: TextStyle(fontSize: 12, color: Color(0xFF666666)),
                ),
                Text(
                  '1.0',
                  style: TextStyle(fontSize: 12, color: Color(0xFF666666)),
                ),
                Text(
                  '1.5',
                  style: TextStyle(fontSize: 12, color: Color(0xFF666666)),
                ),
                Text(
                  '2.0',
                  style: TextStyle(fontSize: 12, color: Color(0xFF666666)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------- API 模式信息 ----------

  Widget _buildApiInfo() {
    return Container(
      margin: const EdgeInsets.only(top: 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _readonlyField('API地址'.tr, '内置接口服务'.tr),
          _readonlyField('WebSocket地址'.tr, 'ws://127.0.0.1:6520'),
          const SizedBox(height: 5),
          Text(
            '默认 API 提示：当前使用内置接口服务，地址仅供查看。'.tr,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: Color(0xFF999999)),
          ),
        ],
      ),
    );
  }

  Widget _readonlyField(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 14, color: Color(0xFF333333)),
          ),
          const SizedBox(height: 5),
          TextField(
            controller: TextEditingController(text: value),
            readOnly: true,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 8,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(5),
                borderSide: const BorderSide(color: Color(0xFFCCCCCC)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ---------- RPC 地址表单 ----------

  Widget _buildApiUrlForm() {
    return _buildForm(
      placeholder: 'RPC地址（留空使用默认）'.tr,
      onTest: () async {
        setState(() {
          _testing = true;
          _testResult = '正在测试...'.tr;
        });
        final (ok, msg) = await settings.testApiBaseUrl(_formController.text);
        if (!mounted) return;
        setState(() {
          _testing = false;
          _testResult = msg;
          _testSuccess = ok;
        });
      },
      onSave: () {
        final url = _formController.text.trim();
        if (url.isEmpty) {
          settings.setValue('apiBaseUrlMode', 'default');
          settings.setValue('apiBaseUrl', '');
        } else {
          Uri? uri;
          try {
            uri = Uri.parse(url);
          } catch (_) {}
          if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
            Get.snackbar('提示'.tr, '请输入有效的 URL'.tr);
            return;
          }
          settings.setValue('apiBaseUrlMode', 'custom');
          settings.setValue('apiBaseUrl', url);
        }
        Navigator.of(context).pop();
      },
    );
  }

  // ---------- 代理表单 ----------

  Widget _buildProxyForm() {
    return _buildForm(
      placeholder: '代理地址，如 http://127.0.0.1:7890'.tr,
      onTest: () async {
        setState(() {
          _testing = true;
          _testResult = '正在测试...'.tr;
        });
        final (ok, msg) = await settings.testProxy(_formController.text);
        if (!mounted) return;
        setState(() {
          _testing = false;
          _testResult = msg;
          _testSuccess = ok;
        });
      },
      onSave: () {
        final url = _formController.text.trim();
        if (url.isNotEmpty) {
          Uri? uri;
          try {
            uri = Uri.parse(url);
          } catch (_) {}
          if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
            Get.snackbar('提示'.tr, '仅支持 http/https 代理'.tr);
            return;
          }
        }
        settings.setValue('proxy', url.isEmpty ? 'off' : 'on');
        settings.setValue('proxyUrl', url);
        Navigator.of(context).pop();
      },
    );
  }

  Widget _buildForm({
    required String placeholder,
    required Future<void> Function() onTest,
    required VoidCallback onSave,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 15),
      child: Column(
        children: [
          TextField(
            controller: _formController,
            decoration: InputDecoration(
              hintText: placeholder,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 10,
                vertical: 10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(5),
                borderSide: const BorderSide(color: Color(0xFFCCCCCC)),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _testing ? null : onTest,
                  child: Text(_testing ? '正在测试...'.tr : '测试连接'.tr),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ElevatedButton(
                  onPressed: onSave,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    foregroundColor: Colors.white,
                  ),
                  child: Text('保存设置'.tr),
                ),
              ),
            ],
          ),
          if (_testResult.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                _testResult,
                style: TextStyle(
                  fontSize: 13,
                  height: 1.4,
                  color: _testSuccess
                      ? const Color(0xFF4CAF50)
                      : const Color(0xFFE53935),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// ==================== 快捷键弹窗 ====================

class _ShortcutDialog extends StatefulWidget {
  final SettingsController settings;

  const _ShortcutDialog({required this.settings});

  @override
  State<_ShortcutDialog> createState() => _ShortcutDialogState();
}

class _ShortcutDialogState extends State<_ShortcutDialog> {
  late Map<String, String> _temp;
  String? _recordingKey;
  final FocusNode _keyFocus = FocusNode();

  static final _specialKeys = <LogicalKeyboardKey, String>{
    LogicalKeyboardKey.space: 'Space',
    LogicalKeyboardKey.arrowUp: 'Up',
    LogicalKeyboardKey.arrowDown: 'Down',
    LogicalKeyboardKey.arrowLeft: 'Left',
    LogicalKeyboardKey.arrowRight: 'Right',
    LogicalKeyboardKey.escape: 'Esc',
    LogicalKeyboardKey.backspace: 'Backspace',
    LogicalKeyboardKey.delete: 'Delete',
    LogicalKeyboardKey.enter: 'Return',
    LogicalKeyboardKey.tab: 'Tab',
    LogicalKeyboardKey.pageUp: 'PageUp',
    LogicalKeyboardKey.pageDown: 'PageDown',
    LogicalKeyboardKey.home: 'Home',
    LogicalKeyboardKey.end: 'End',
    LogicalKeyboardKey.numpad0: 'num0',
    LogicalKeyboardKey.numpad1: 'num1',
    LogicalKeyboardKey.numpad2: 'num2',
    LogicalKeyboardKey.numpad3: 'num3',
    LogicalKeyboardKey.numpad4: 'num4',
    LogicalKeyboardKey.numpad5: 'num5',
    LogicalKeyboardKey.numpad6: 'num6',
    LogicalKeyboardKey.numpad7: 'num7',
    LogicalKeyboardKey.numpad8: 'num8',
    LogicalKeyboardKey.numpad9: 'num9',
    LogicalKeyboardKey.numpadDecimal: 'numdec',
    LogicalKeyboardKey.numpadAdd: 'numadd',
    LogicalKeyboardKey.numpadSubtract: 'numsub',
    LogicalKeyboardKey.numpadMultiply: 'nummult',
    LogicalKeyboardKey.numpadDivide: 'numdiv',
  };

  SettingsController get settings => widget.settings;

  @override
  void initState() {
    super.initState();
    _temp = Map<String, String>.from(settings.shortcuts);
  }

  @override
  void dispose() {
    _keyFocus.dispose();
    super.dispose();
  }

  String _displayShortcut(String key) {
    var display = _temp[key] ?? '';
    if (display.isEmpty) return '';
    display = display.replaceAll('Meta', Platform.isMacOS ? '⌘' : 'Win');
    display = display.replaceAllMapped(
      RegExp(r'num(dec|add|sub|mult|div|\d)'),
      (m) => 'Num${m.group(1)}',
    );
    return display;
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final recording = _recordingKey;
    if (recording == null) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.handled;

    final pressed = HardwareKeyboard.instance.logicalKeysPressed;
    final keys = <String>[];
    if (pressed.contains(LogicalKeyboardKey.metaLeft) ||
        pressed.contains(LogicalKeyboardKey.metaRight)) {
      keys.add('Meta');
    }
    if (pressed.contains(LogicalKeyboardKey.controlLeft) ||
        pressed.contains(LogicalKeyboardKey.controlRight)) {
      keys.add('Ctrl');
    }
    if (pressed.contains(LogicalKeyboardKey.altLeft) ||
        pressed.contains(LogicalKeyboardKey.altRight)) {
      keys.add('Alt');
    }
    if (pressed.contains(LogicalKeyboardKey.shiftLeft) ||
        pressed.contains(LogicalKeyboardKey.shiftRight)) {
      keys.add('Shift');
    }

    final key = event.logicalKey;
    final isModifier = {
      LogicalKeyboardKey.controlLeft,
      LogicalKeyboardKey.controlRight,
      LogicalKeyboardKey.altLeft,
      LogicalKeyboardKey.altRight,
      LogicalKeyboardKey.shiftLeft,
      LogicalKeyboardKey.shiftRight,
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.metaRight,
    }.contains(key);

    if (isModifier) {
      if (keys.isNotEmpty) {
        setState(() {
          _temp[recording] = '${keys.join('+')}+请按下其他键'.tr;
        });
      }
      return KeyEventResult.handled;
    }

    final label = _specialKeys[key] ?? key.keyLabel.toUpperCase();
    if (keys.isEmpty) {
      Get.snackbar('提示'.tr, '快捷键必须包含至少一个修饰键 (Ctrl/Alt/Shift/Win)'.tr);
      return KeyEventResult.handled;
    }

    keys.add(label);
    final combo = keys.join('+');
    final conflict = _temp.entries.firstWhere(
      (e) => e.value == combo && e.key != recording,
      orElse: () => const MapEntry('', ''),
    );
    if (conflict.key.isNotEmpty) {
      final conflictLabel =
          settings.shortcutConfigs[conflict.key]?.label.tr ?? conflict.key;
      Get.snackbar('提示'.tr, '该快捷键与「$conflictLabel」的快捷键冲突'.tr);
      return KeyEventResult.handled;
    }

    setState(() {
      _temp[recording] = combo;
      _recordingKey = null;
    });
    return KeyEventResult.handled;
  }

  void _save() {
    final invalid = _temp.entries.where(
      (e) =>
          e.value.isNotEmpty &&
          !e.value
              .split('+')
              .any((k) => const {'Ctrl', 'Alt', 'Shift', 'Meta'}.contains(k)),
    );
    if (invalid.isNotEmpty) {
      Get.snackbar('提示'.tr, '存在无效的快捷键设置，请确保每个快捷键都包含修饰键'.tr);
      return;
    }
    settings.saveShortcuts(_temp);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final mediaHeight = MediaQuery.of(context).size.height;

    return Focus(
      focusNode: _keyFocus,
      onKeyEvent: _onKeyEvent,
      child: Dialog(
        // 与原版一致：纯白弹窗底
        backgroundColor: Theme.of(context).brightness == Brightness.dark
            ? Theme.of(context).colorScheme.surface
            : Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 500,
            maxHeight: mediaHeight * 0.75,
          ),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '快捷键设置'.tr,
                  style: TextStyle(fontSize: 18),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: settings.shortcutConfigs.entries.map((entry) {
                      final key = entry.key;
                      final config = entry.value;
                      final recording = _recordingKey == key;
                      final display = _displayShortcut(key);
                      return Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(config.label.tr),
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _recordingKey = key;
                                      _temp[key] = '请按下修饰键'.tr;
                                    });
                                    _keyFocus.requestFocus();
                                  },
                                  child: Container(
                                    constraints: const BoxConstraints(
                                      minWidth: 150,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: recording
                                          ? primary
                                          : const Color(0xFFF5F5F5),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            display.isEmpty
                                                ? '点击设置快捷键'.tr
                                                : display,
                                            style: TextStyle(
                                              fontSize: 15,
                                              color: recording
                                                  ? Colors.white
                                                  : null,
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                        if ((_temp[key] ?? '').isNotEmpty &&
                                            !recording)
                                          GestureDetector(
                                            onTap: () =>
                                                setState(() => _temp[key] = ''),
                                            child: Container(
                                              margin: const EdgeInsets.only(
                                                left: 8,
                                              ),
                                              width: 15,
                                              height: 15,
                                              decoration: BoxDecoration(
                                                color: Colors.black.withValues(
                                                  alpha: 0.1,
                                                ),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                Icons.close,
                                                size: 10,
                                                color: Color(0xFF666666),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1, color: Color(0xFFEEEEEE)),
                        ],
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: Text('取消'.tr),
                    ),
                    const SizedBox(width: 12),
                    ElevatedButton(
                      onPressed: _save,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                      ),
                      child: Text('保存'.tr),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
