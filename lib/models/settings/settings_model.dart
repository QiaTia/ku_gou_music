import 'package:flutter/material.dart';

/// 设置项的可用平台（对应 Vue 版 settings.js 中的 available 字段）
enum SettingAvailability { all, client, desktop, win32, darwin, web, appUpdate }

/// 设置项交互类型
enum SettingItemType {
  /// 卡片上直接渲染开关（选项恰为 on/off）
  toggle,

  /// 点击卡片打开选项弹窗
  select,

  /// 点击卡片直接执行动作
  action,

  /// 字体选择（弹窗内含搜索框与字体列表）
  font,

  /// 音频输出设备（弹窗内动态枚举设备）
  audioOutput,
}

/// 单个可选项
class SettingOption {
  final String displayText;
  final String value;
  const SettingOption(this.displayText, this.value);
}

/// 单个设置项
class SettingItem {
  final String key;
  final String label;
  final IconData icon;
  final SettingItemType type;
  final List<SettingOption> options;
  final String? defaultValue;
  final String? defaultDisplayText;

  /// 值区文字前的 emoji 前缀（对齐 Vue 版 item.icon）
  final String emoji;
  final String? selectionTitle;

  /// 选择后保持弹窗打开（用于联动展示扩展内容）
  final bool keepOpen;
  final bool showRefreshHint;
  final String refreshHintText;
  final String? helpLink;

  /// action / 特殊项的值区固定文字（如「重新查看」「操作」）
  final String? customText;
  final SettingAvailability availability;

  /// 非支持平台尝试修改时展示的不可用原因（对齐 MoeKoe unavailableText）
  final String? unavailableText;

  const SettingItem({
    required this.key,
    required this.label,
    required this.icon,
    this.type = SettingItemType.select,
    this.options = const [],
    this.defaultValue,
    this.defaultDisplayText,
    this.emoji = '',
    this.selectionTitle,
    this.keepOpen = false,
    this.showRefreshHint = false,
    this.refreshHintText = '',
    this.helpLink,
    this.customText,
    this.availability = SettingAvailability.all,
    this.unavailableText,
  });
}

/// 设置分组
class SettingSection {
  final String title;
  final IconData icon;
  final List<SettingItem> items;
  const SettingSection({
    required this.title,
    required this.icon,
    required this.items,
  });
}

/// 快捷键配置
class ShortcutConfig {
  final String label;
  final String defaultValue;
  const ShortcutConfig(this.label, this.defaultValue);
}

const _on = SettingOption('打开', 'on');
const _off = SettingOption('关闭', 'off');

/// 构建设置分组（对齐 MoeKoe Settings.vue 的内容）
List<SettingSection> buildSettingSections() => [
      SettingSection(
        title: '界面',
        icon: Icons.palette_outlined,
        items: [
          SettingItem(
            key: 'language',
            label: '语言',
            icon: Icons.language,
            defaultValue: '',
            defaultDisplayText: '🌏 自动',
            selectionTitle: '选择语言',
            options: [
              SettingOption('🇨🇳 简体中文', 'zh-CN'),
              SettingOption('🇨🇳 繁體中文', 'zh-TW'),
              SettingOption('🇺🇸 English', 'en'),
              SettingOption('🇷🇺 Русский', 'ru'),
              SettingOption('🇯🇵 日本語', 'ja'),
              SettingOption('🇰🇷 한국어', 'ko'),
            ],
          ),
          SettingItem(
            key: 'themeColor',
            label: '主色调',
            icon: Icons.brush_outlined,
            defaultValue: 'pink',
            selectionTitle: '选择主色调',
            emoji: '🎨 ',
            options: [
              SettingOption('少女粉', 'pink'),
              SettingOption('男男蓝', 'blue'),
              SettingOption('头顶绿', 'green'),
              SettingOption('蜜柑橙', 'orange'),
            ],
          ),
          SettingItem(
            key: 'theme',
            label: '外观',
            icon: Icons.dark_mode_outlined,
            defaultValue: 'light',
            selectionTitle: '选择外观',
            options: [
              SettingOption('🌗 自动', 'auto'),
              SettingOption('☀️ 浅色', 'light'),
              SettingOption('🌙 深色', 'dark'),
            ],
          ),
          SettingItem(
            key: 'customTrayMenu',
            label: '托盘菜单',
            icon: Icons.window_outlined,
            defaultValue: 'native',
            selectionTitle: '托盘菜单',
            options: [
              SettingOption('原生', 'native'),
              SettingOption('高级', 'custom'),
            ],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
          ),
        ],
      ),
      SettingSection(
        title: '声音',
        icon: Icons.volume_up_outlined,
        items: [
          SettingItem(
            key: 'quality',
            label: '音质选择',
            icon: Icons.headphones_outlined,
            defaultValue: '128',
            selectionTitle: '音质选择',
            emoji: '🎧 ',
            options: [
              SettingOption('标准音质 - 128Kbps', '128'),
              SettingOption('高品音质 - 320Kbps', '320'),
              SettingOption('FLAC 无损', 'flac'),
              SettingOption('Hi-Res 无损', 'high'),
              SettingOption('蝰蛇全景', 'viper_atmos'),
              SettingOption('蝰蛇超清', 'viper_clear'),
              SettingOption('蝰蛇母带', 'viper_tape'),
            ],
          ),
          SettingItem(
            key: 'loudnessNormalization',
            label: '平衡音频响度',
            icon: Icons.tune,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '平衡音频响度(实验性)',
            emoji: '🎚️ ',
            options: [_on, _off],
          ),
          SettingItem(
            key: 'pauseOnAudioOutputChange',
            label: '输出设备变化自动暂停',
            icon: Icons.swap_horiz,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '输出设备变化自动暂停(实验性)',
            emoji: '🎧 ',
            options: [_on, _off],
            helpLink:
                'https://music.moekoe.cn/guide/auto-pause-on-output-device-change.html',
          ),
          SettingItem(
            key: 'audioOutputDevice',
            label: '音频输出设备',
            icon: Icons.speaker_outlined,
            type: SettingItemType.audioOutput,
            defaultValue: 'default',
            defaultDisplayText: '默认',
            selectionTitle: '音频输出设备(实验性)',
            emoji: '🔊 ',
            helpLink: 'https://music.moekoe.cn/guide/audio-output-device.html',
          ),
          SettingItem(
            key: 'greetings',
            label: '启动问候语',
            icon: Icons.waving_hand_outlined,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '启动问候语',
            emoji: '👋 ',
            options: [_on, _off],
          ),
        ],
      ),
      SettingSection(
        title: '歌词',
        icon: Icons.music_note_outlined,
        items: [
          SettingItem(
            key: 'desktopLyrics',
            label: '显示桌面歌词',
            icon: Icons.desktop_windows_outlined,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '显示桌面歌词',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '桌面歌词仅支持桌面端',
          ),
          SettingItem(
            key: 'desktopLyricsLocked',
            label: '锁定桌面歌词位置',
            icon: Icons.lock_outline_rounded,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '锁定桌面歌词位置',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '桌面歌词仅支持桌面端',
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'desktopLyricsFont',
            label: '歌词字体设置',
            icon: Icons.font_download_outlined,
            type: SettingItemType.font,
            defaultValue: '',
            defaultDisplayText: '默认字体',
            selectionTitle: '歌词字体设置',
            keepOpen: true,
            helpLink: 'https://music.moekoe.cn/guide/font-settings.html',
            availability: SettingAvailability.desktop,
            unavailableText: '桌面歌词仅支持桌面端',
          ),
          SettingItem(
            key: 'statusBarLyrics',
            label: '状态栏歌词',
            icon: Icons.view_headline_rounded,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '状态栏歌词',
            options: [
              SettingOption('打开(仅支持Mac)', 'on'),
              _off,
            ],
            availability: SettingAvailability.darwin,
            unavailableText: '状态栏歌词仅支持 macOS',
            // 开关即时创建/移除系统状态栏歌词，无需重启
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'miniPlayer',
            label: '小屏播放器',
            icon: Icons.picture_in_picture_alt_outlined,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '小屏播放器（随启动打开）',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '小屏播放器仅支持桌面端',
          ),
          SettingItem(
            key: 'lyricsTranslation',
            label: '歌词翻译',
            icon: Icons.translate,
            type: SettingItemType.toggle,
            defaultValue: 'on',
            selectionTitle: '歌词翻译',
            options: [_on, _off],
            // 播放页监听设置实时切换翻译显示
            showRefreshHint: false,
          ),
        ],
      ),
      SettingSection(
        title: '系统',
        icon: Icons.settings_outlined,
        items: [
          SettingItem(
            key: 'gpuAcceleration',
            label: '禁用GPU加速(重启生效)',
            icon: Icons.memory,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '禁用GPU加速(重启生效)',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
            showRefreshHint: true,
            refreshHintText: '重启后生效',
          ),
          SettingItem(
            key: 'highDpi',
            label: '适配高DPI',
            icon: Icons.aspect_ratio,
            defaultValue: 'off',
            selectionTitle: '适配高DPI',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
            keepOpen: true,
            // 界面缩放实时生效
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'minimizeToTray',
            label: '关闭时最小化到托盘',
            icon: Icons.minimize,
            type: SettingItemType.toggle,
            defaultValue: 'on',
            selectionTitle: '关闭时最小化到托盘',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
          ),
          SettingItem(
            key: 'startMinimized',
            label: '启动时最小化',
            icon: Icons.fullscreen_exit,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '启动时最小化',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
          ),
          SettingItem(
            key: 'preventAppSuspension',
            label: '阻止系统休眠',
            icon: Icons.schedule,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '阻止系统休眠',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
            // 运行期实时生效
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'shortcuts',
            label: '全局快捷键',
            icon: Icons.keyboard_outlined,
            type: SettingItemType.action,
            customText: '自定义快捷键',
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
          ),
          SettingItem(
            key: 'log',
            label: '日志',
            icon: Icons.description_outlined,
            defaultValue: '',
            selectionTitle: '日志',
            customText: '操作',
            options: [
              SettingOption('打开目录', 'open-path'),
              SettingOption('导出日志', 'export-log'),
            ],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
          ),
          SettingItem(
            key: 'backgroundThrottling',
            label: '禁用后台节流',
            icon: Icons.flash_on,
            type: SettingItemType.toggle,
            defaultValue: 'off',
            selectionTitle: '禁用后台节流',
            options: [_on, _off],
            availability: SettingAvailability.desktop,
            unavailableText: '仅支持桌面端',
            // 运行期实时生效
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'autoCheckUpdate',
            label: '自动检查更新',
            icon: Icons.system_update_alt,
            type: SettingItemType.toggle,
            defaultValue: 'on',
            selectionTitle: '自动检查更新',
            options: [_on, _off],
            availability: SettingAvailability.appUpdate,
            unavailableText: '当前平台不支持应用内更新',
            showRefreshHint: false,
          ),
          SettingItem(
            key: 'checkUpdate',
            label: '检查更新',
            icon: Icons.update,
            type: SettingItemType.action,
            customText: '立即检查',
            availability: SettingAvailability.appUpdate,
            unavailableText: '当前平台不支持应用内更新',
          ),
        ],
      ),
    ];

/// 全局快捷键配置（对齐 Vue 版 createShortcutConfigs）
Map<String, ShortcutConfig> buildShortcutConfigs() => {
      'mainWindow': ShortcutConfig('显示/隐藏主窗口', 'Ctrl+Shift+S'),
      'quitApp': ShortcutConfig('退出主程序', 'Ctrl+Q'),
      'prevTrack': ShortcutConfig('上一首', 'Alt+Ctrl+Left'),
      'nextTrack': ShortcutConfig('下一首', 'Alt+Ctrl+Right'),
      'playPause': ShortcutConfig('暂停播放', 'Alt+Ctrl+Space'),
      'volumeUp': ShortcutConfig('音量增加', 'Alt+Ctrl+Up'),
      'volumeDown': ShortcutConfig('音量减小', 'Alt+Ctrl+Down'),
      'mute': ShortcutConfig('静音', 'Alt+Ctrl+M'),
      'like': ShortcutConfig('添加我喜欢', 'Alt+Ctrl+L'),
      'mode': ShortcutConfig('切换播放模式', 'Alt+Ctrl+P'),
      'toggleDesktopLyrics': ShortcutConfig('显示/隐藏桌面歌词', 'Alt+Ctrl+D'),
    };
