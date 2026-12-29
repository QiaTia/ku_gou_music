import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';

/// 系统设置服务：处理「阻止系统休眠」与「禁用后台节流」两个运行期开关。
///
/// - 阻止系统休眠：Windows 通过原生通道调用 SetThreadExecutionState；
///   macOS 启动 caffeinate；Linux 启动 systemd-inhibit。
/// - 禁用后台节流：开启后定时调度帧，避免窗口隐藏/最小化时引擎与 Dart 计时器空闲。
class SystemSettingsService extends GetxService {
  SystemSettingsService({
    MethodChannel? channel,
    SettingsController? settings,
    bool? isDesktop,
    bool? isWindows,
  }) : _channel = channel ?? const MethodChannel('ku_gou_music/system'),
       _isDesktop = isDesktop ?? _detectDesktop(),
       _isWindows = isWindows ?? Platform.isWindows,
       _injectedSettings = settings;

  final MethodChannel _channel;
  final bool _isDesktop;
  final bool _isWindows;
  final SettingsController? _injectedSettings;

  SettingsController? _settings;
  Worker? _worker;
  Process? _inhibitProcess;
  Timer? _keepAliveTimer;
  bool _preventSleepEnabled = false;
  bool _backgroundThrottlingDisabled = false;
  bool _disposed = false;
  bool _initialized = false;

  /// 是否已开启阻止系统休眠
  bool get preventSleepEnabled => _preventSleepEnabled;

  /// 是否已开启禁用后台节流（帧保活计时器运行中）
  bool get backgroundThrottlingDisabled => _backgroundThrottlingDisabled;

  @visibleForTesting
  bool get keepAliveActive => _keepAliveTimer?.isActive ?? false;

  static bool _detectDesktop() {
    if (kIsWeb) return false;
    return Platform.isWindows || Platform.isMacOS || Platform.isLinux;
  }

  @override
  void onInit() {
    super.onInit();
    if (!_isDesktop) return;
    _settings =
        _injectedSettings ??
        (Get.isRegistered<SettingsController>()
            ? Get.find<SettingsController>()
            : null);
    _initialized = true;

    _preventSleepEnabled =
        _settings?.values['preventAppSuspension'] == 'on';
    _backgroundThrottlingDisabled =
        _settings?.values['backgroundThrottling'] == 'on';
    unawaited(_applyPreventSleep(_preventSleepEnabled));
    _applyBackgroundThrottling(_backgroundThrottlingDisabled);

    if (_settings != null) {
      _worker = ever(_settings!.values, (_) {
        final preventSleep =
            _settings!.values['preventAppSuspension'] == 'on';
        if (preventSleep != _preventSleepEnabled) {
          _preventSleepEnabled = preventSleep;
          unawaited(_applyPreventSleep(preventSleep));
        }
        final disableThrottling =
            _settings!.values['backgroundThrottling'] == 'on';
        if (disableThrottling != _backgroundThrottlingDisabled) {
          _backgroundThrottlingDisabled = disableThrottling;
          _applyBackgroundThrottling(disableThrottling);
        }
      });
    }
  }

  Future<void> _invokePreventSleep(bool enabled) async {
    try {
      await _channel.invokeMethod<bool>('setPreventSleep', enabled);
    } catch (e) {
      debugPrint('设置阻止系统休眠失败: $e');
    }
  }

  Future<void> _applyPreventSleep(bool enabled) async {
    if (_disposed) return;
    if (_isWindows) {
      await _invokePreventSleep(enabled);
      return;
    }
    if (!_isWindows && Platform.isMacOS) {
      _inhibitProcess?.kill();
      _inhibitProcess = null;
      if (enabled) {
        try {
          _inhibitProcess = await Process.start('caffeinate', [
            '-d',
            '-i',
            '-w',
            '$pid',
          ]);
        } catch (e) {
          debugPrint('启动 caffeinate 失败: $e');
        }
      }
      return;
    }
    if (!_isWindows && Platform.isLinux) {
      _inhibitProcess?.kill();
      _inhibitProcess = null;
      if (enabled) {
        try {
          _inhibitProcess = await Process.start('systemd-inhibit', [
            '--what=idle:sleep',
            '--why=KugouMusic playback',
            '--mode=block',
            'sleep',
            'infinity',
          ]);
        } catch (e) {
          debugPrint('启动 systemd-inhibit 失败: $e');
        }
      }
    }
  }

  void _applyBackgroundThrottling(bool disabled) {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    if (!disabled || _disposed) return;
    _keepAliveTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_disposed) return;
      try {
        SchedulerBinding.instance.scheduleFrame();
      } catch (_) {
        // 绑定尚未就绪时忽略
      }
    });
  }

  @override
  void onClose() {
    _disposed = true;
    _worker?.dispose();
    _worker = null;
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    _inhibitProcess?.kill();
    _inhibitProcess = null;
    if (_initialized && _isWindows && _preventSleepEnabled) {
      unawaited(_invokePreventSleep(false));
    }
    _preventSleepEnabled = false;
    _backgroundThrottlingDisabled = false;
    _initialized = false;
    super.onClose();
  }
}
