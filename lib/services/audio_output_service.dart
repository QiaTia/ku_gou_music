import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';

import 'audio_service.dart';

/// 音频输出设备信息
class AudioOutputDeviceInfo {
  final String id;
  final String name;
  final bool isDefault;

  const AudioOutputDeviceInfo({
    required this.id,
    required this.name,
    this.isDefault = false,
  });
}

/// 音频输出设备服务
///
/// - Windows：通过原生通道枚举/切换播放器的输出设备（跟随系统或指定设备）；
/// - Android / iOS / macOS：通过 audio_session 枚举输出设备（系统自动路由，不支持手动切换）；
/// - 监听「输出设备变化自动暂停」设置，设备变化时自动暂停播放。
class AudioOutputService extends GetxService {
  AudioOutputService({
    MethodChannel? channel,
    bool? isWindows,
    SettingsController? settings,
    AudioService? audio,
  }) : _channel = channel ?? const MethodChannel('ku_gou_music/audio_output'),
       _isWindows = isWindows ?? Platform.isWindows,
       _injectedSettings = settings,
       _injectedAudio = audio;

  final MethodChannel _channel;
  final bool _isWindows;
  final SettingsController? _injectedSettings;
  final AudioService? _injectedAudio;

  /// 当前可选输出设备列表（不含「默认」项，默认项由 UI 固定提供）
  final RxList<AudioOutputDeviceInfo> devices = <AudioOutputDeviceInfo>[].obs;

  /// 是否正在加载设备列表
  final RxBool loading = false.obs;

  /// 是否支持手动切换输出设备（当前仅 Windows 支持）
  final RxBool switchingSupported = false.obs;

  /// 当前选中的设备 id，'default' 表示跟随系统
  final RxString selectedDeviceId = 'default'.obs;

  bool _autoPauseEnabled = false;
  Timer? _pollTimer;
  bool _polling = false;
  String? _lastDeviceSignature;
  StreamSubscription<void>? _noisySubscription;
  StreamSubscription<AudioDevicesChangedEvent>? _devicesSubscription;
  Worker? _settingsWorker;
  bool _disposed = false;

  @override
  void onInit() {
    super.onInit();
    unawaited(_bootstrap());
  }

  Future<void> _bootstrap() async {
    switchingSupported.value = _isWindows;
    final settings =
        _injectedSettings ??
        (Get.isRegistered<SettingsController>()
            ? Get.find<SettingsController>()
            : null);
    selectedDeviceId.value = _normalizeId(
      settings?.values['audioOutputDevice'],
    );
    _autoPauseEnabled = settings?.values['pauseOnAudioOutputChange'] == 'on';

    if (_isWindows) {
      await loadDevices();
      if (_disposed) return;
      final savedId = selectedDeviceId.value;
      final deviceMissing =
          savedId != 'default' &&
          devices.isNotEmpty &&
          deviceNameOf(savedId) == null;
      if (deviceMissing) {
        // 上次选择的设备已不存在，回退到跟随系统
        selectedDeviceId.value = 'default';
        settings?.setValue('audioOutputDevice', 'default');
        await _applyDevice('default');
      } else {
        final ok = await _applyDevice(savedId);
        if (!ok && savedId != 'default') {
          selectedDeviceId.value = 'default';
          settings?.setValue('audioOutputDevice', 'default');
          await _applyDevice('default');
        }
      }
    }

    if (_disposed) return;
    if (settings != null) {
      _settingsWorker = ever(settings.values, (_) {
        final id = _normalizeId(settings.values['audioOutputDevice']);
        if (id != selectedDeviceId.value) {
          unawaited(_selectDeviceFromSetting(settings, id));
        }
        final autoPause = settings.values['pauseOnAudioOutputChange'] == 'on';
        if (autoPause != _autoPauseEnabled) {
          _autoPauseEnabled = autoPause;
          _syncAutoPause();
        }
      });
    }

    await _listenAudioSession();
    if (_disposed) return;
    _syncAutoPause();
  }

  Future<void> _selectDeviceFromSetting(
    SettingsController settings,
    String id,
  ) async {
    final previous = selectedDeviceId.value;
    final ok = await selectDevice(id);
    if (!ok && settings.values['audioOutputDevice'] != previous) {
      // 切换失败时回写原设备，保持设置与实际输出一致
      settings.setValue('audioOutputDevice', previous);
    }
  }

  String _normalizeId(String? raw) {
    final value = raw?.trim() ?? '';
    if (value.isEmpty || value == 'default') return 'default';
    return value;
  }

  Future<List<AudioOutputDeviceInfo>> _fetchDevices() async {
    if (_isWindows) {
      final raw = await _channel.invokeListMethod<dynamic>(
        'getAudioOutputDevices',
      );
      final list = <AudioOutputDeviceInfo>[];
      if (raw != null) {
        for (final item in raw) {
          if (item is! Map) continue;
          final id = item['id']?.toString() ?? '';
          if (id.isEmpty) continue;
          list.add(
            AudioOutputDeviceInfo(
              id: id,
              name: item['name']?.toString() ?? id,
              isDefault: item['isDefault'] == true,
            ),
          );
        }
      }
      return list;
    }
    if (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) {
      final session = await AudioSession.instance;
      final available = await session.getDevices(includeInputs: false);
      return available
          .where((d) => d.isOutput)
          .map(
            (d) => AudioOutputDeviceInfo(
              id: d.id,
              name: d.name.isNotEmpty ? d.name : d.type.name,
            ),
          )
          .toList();
    }
    return const [];
  }

  /// 加载当前平台可用的输出设备
  Future<List<AudioOutputDeviceInfo>> loadDevices() async {
    loading.value = true;
    try {
      final list = await _fetchDevices();
      devices.assignAll(list);
    } catch (e) {
      devices.clear();
      debugPrint('加载音频输出设备失败: $e');
    } finally {
      loading.value = false;
    }
    return devices.toList();
  }

  /// 根据设备 id 查找显示名称
  String? deviceNameOf(String id) {
    for (final device in devices) {
      if (device.id == id) return device.name;
    }
    return null;
  }

  /// 切换输出设备（'default' 表示跟随系统）
  Future<bool> selectDevice(String id) async {
    final normalized = _normalizeId(id);
    final previous = selectedDeviceId.value;
    selectedDeviceId.value = normalized;
    if (_isWindows) {
      final ok = await _applyDevice(normalized);
      if (!ok) selectedDeviceId.value = previous;
      return ok;
    }
    // 其他平台由系统自动路由，仅允许跟随系统
    if (normalized != 'default') {
      selectedDeviceId.value = previous;
      return false;
    }
    return true;
  }

  Future<bool> _applyDevice(String id) async {
    if (!_isWindows) return id == 'default';
    try {
      final ok = await _channel.invokeMethod<bool>(
        'setAudioOutputDevice',
        {'id': id == 'default' ? '' : id},
      );
      return ok ?? true;
    } catch (e) {
      debugPrint('切换音频输出设备失败: $e');
      return false;
    }
  }

  /// 监听系统音频设备变化（移动端 / macOS 通过 audio_session）
  Future<void> _listenAudioSession() async {
    if (_isWindows || Platform.isLinux) return;
    try {
      final session = await AudioSession.instance;
      _noisySubscription = session.becomingNoisyEventStream.listen((_) {
        _handleOutputDeviceChanged();
      });
      _devicesSubscription = session.devicesChangedEventStream.listen((event) {
        final outputChanged =
            event.devicesAdded.any((d) => d.isOutput) ||
            event.devicesRemoved.any((d) => d.isOutput);
        if (outputChanged) _handleOutputDeviceChanged();
      });
    } catch (e) {
      debugPrint('监听音频设备变化失败: $e');
    }
  }

  /// 根据「输出设备变化自动暂停」开关启动/停止设备变化监听
  void _syncAutoPause() {
    _pollTimer?.cancel();
    _pollTimer = null;
    if (!_isWindows || !_autoPauseEnabled) return;
    unawaited(_refreshDeviceBaseline());
    _pollTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollOutputDevices());
    });
  }

  String _deviceSignature(List<AudioOutputDeviceInfo> list) {
    final items = list
        .map((d) => '${d.id}|${d.isDefault ? 1 : 0}')
        .toList()
      ..sort();
    return items.join(',');
  }

  Future<void> _refreshDeviceBaseline() async {
    try {
      final list = await _fetchDevices();
      _lastDeviceSignature = _deviceSignature(list);
    } catch (_) {
      _lastDeviceSignature = null;
    }
  }

  Future<void> _pollOutputDevices() async {
    if (!_autoPauseEnabled || _polling || _disposed) return;
    _polling = true;
    try {
      final list = await _fetchDevices();
      final signature = _deviceSignature(list);
      final previous = _lastDeviceSignature;
      _lastDeviceSignature = signature;
      if (previous != null && previous != signature) {
        _handleOutputDeviceChanged();
      }
    } catch (_) {
      // 原生通道暂不可用时忽略本轮轮询
    } finally {
      _polling = false;
    }
  }

  /// 立即执行一次设备变化检测（测试用）
  @visibleForTesting
  Future<void> pollOutputDevicesForTest() => _pollOutputDevices();

  void _handleOutputDeviceChanged() {
    if (!_autoPauseEnabled) return;
    final audio =
        _injectedAudio ??
        (Get.isRegistered<AudioService>() ? Get.find<AudioService>() : null);
    if (audio == null) return;
    if (audio.audioState.value == AudioState.playing) {
      unawaited(audio.pause());
    }
  }

  @override
  void onClose() {
    _disposed = true;
    _pollTimer?.cancel();
    _settingsWorker?.dispose();
    _noisySubscription?.cancel();
    _devicesSubscription?.cancel();
    super.onClose();
  }
}
