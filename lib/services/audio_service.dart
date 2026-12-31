import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart';
import 'package:ku_gou_music/api/song/song.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio_background/just_audio_background.dart';
import 'package:ku_gou_music/models/audio_quality.dart';
import 'package:ku_gou_music/models/song_loudness.dart';
import 'song_cache_service.dart';
import 'play_history_service.dart';

class AudioService extends GetxService {
  final player = AudioPlayer();
  final Rx<AudioState> audioState = AudioState.paused.obs;
  final Rx<Duration> position = Duration.zero.obs;
  final Rx<Duration> duration = Duration.zero.obs;
  final RxBool isBuffering = false.obs;
  final RxDouble volume = 0.7.obs;
  final RxBool isShuffled = false.obs;
  final Rx<LoopMode> loopMode = LoopMode.off.obs;
  final RxInt currentIndex = 0.obs;
  // 1. 逻辑歌单：只存歌曲的元数据（ID、歌名等），不存 URL
  final RxList<SongItemStruct> songList = <SongItemStruct>[].obs;
  List<AudioSource> playlist = [];
  // 2. 记录已加载的歌曲 hash（按 hash 记录，插入歌曲导致索引偏移时依然准确）
  final Set<String> _loadedHashes = {};
  bool isLoadingIndices = false;

  /// 正在进行的预加载任务（按歌曲 hash 去重，不同歌曲之间不再互斥阻塞）
  final Map<String, Future<void>> _inflightPrefetches = {};

  /// 播放器序列变更串行锁，避免并发预加载交叉执行 remove/insert 导致错位
  Future<void> _playerSeqLock = Future.value();

  Future<T> _withPlayerLock<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _playerSeqLock = _playerSeqLock.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// 播放列表代数计数器：每次 setPlaylist 自增，
  /// 用于让旧的后台预加载任务自动失效，避免污染新播放列表
  int _playlistGeneration = 0;

  /// 播放意图代次：每次手动播放/暂停或切歌自增，
  /// 用于取消异步取址/加载期间已被后续暂停指令覆盖的自动开播
  int _playIntentGeneration = 0;

  /// 最近一次获取播放URL失败的原因（用于 UI 提示）
  String? lastUrlError;

  final Rx<SongItemStruct?> currentSong = Rx<SongItemStruct?>(null);

  final _historyService = PlayHistoryService();

  /// 播放队列持久化存储（保存歌曲元数据与当前索引，启动时恢复）
  final _storage = GetStorage();
  static const String _queueStorageKey = 'play_queue';
  Worker? _currentIndexPersistWorker;
  String? _lastPersistedPayload;

  /// 恢复队列期间忽略播放器序列事件（加载失败时可能上报空序列默认索引）
  bool _restoringQueue = false;

  // ========== 缓存相关 ==========

  /// 缓存服务
  final _cacheService = Get.find<SongCacheService>();

  /// 当前期望音质（用户可切换，默认标准）
  final Rx<AudioQuality> preferredQuality = AudioQuality.standard.obs;

  /// 蝰蛇音效 quality 原始值（viper_atmos/viper_clear/viper_tape），
  /// 非空时优先于 preferredQuality 传给 getMusicUrls，且不读写本地缓存
  final RxString viperEffectQuality = ''.obs;

  /// 响度规格化开关（来自设置「平衡音频响度」）
  final RxBool loudnessNormalizationEnabled = false.obs;

  /// 当前歌曲的响度增益系数（线性，0.01~3.0），无数据时为 1.0
  double _currentLoudnessGain = 1.0;

  /// 已获取过的响度数据（hash -> 响度信息），
  /// 用于切歌与缓存命中时计算当前歌曲的响度增益
  final Map<String, SongLoudness> _loudnessByHash = {};

  /// 记录最近一次应用的音质设置，用于检测设置变化
  String _lastQualitySetting = '';

  /// 静音前音量（用于全局快捷键恢复音量）
  double _volumeBeforeMute = 0.7;

  /// 后台预缓存进行中标志
  bool _isPrefetchCaching = false;

  StreamSubscription? _positionSubscription;
  StreamSubscription? _playerStateSubscription;
  StreamSubscription? _durationSubscription;
  StreamSubscription? _bufferingSubscription;
  StreamSubscription? _sequenceSubscription;
  StreamSubscription? _currentIndexSubscription;

  @override
  void onInit() {
    super.onInit();
    _initPlayerListeners();
    _syncSoundSettings();
    _currentIndexPersistWorker = ever(currentIndex, (_) => _persistQueue());
  }

  /// 将设置页「声音」分组接入播放链路：
  /// 启动时应用一次，之后监听设置变化实时生效（音质变化会重载当前歌曲）
  void _syncSoundSettings() {
    if (!Get.isRegistered<SettingsController>()) return;
    final settings = Get.find<SettingsController>();
    _lastQualitySetting = settings.values['quality'] ?? '128';
    _applyQualitySetting(_lastQualitySetting);
    loudnessNormalizationEnabled.value =
        settings.values['loudnessNormalization'] == 'on';
    _applyEffectiveVolume();

    ever(settings.values, (_) {
      final quality = settings.values['quality'] ?? '128';
      if (quality != _lastQualitySetting) {
        _lastQualitySetting = quality;
        _applyQualitySetting(quality);
        _reloadForQualityChange();
      }
      final loudnessOn = settings.values['loudnessNormalization'] == 'on';
      if (loudnessOn != loudnessNormalizationEnabled.value) {
        loudnessNormalizationEnabled.value = loudnessOn;
        _applyEffectiveVolume();
      }
    });
  }

  /// 将设置的 quality 值映射到播放器：
  /// 128/320/flac/high → AudioQuality 枚举；viper_* → 蝰蛇音效直传
  void _applyQualitySetting(String value) {
    final mapped = AudioQuality.fromApiValue(value);
    if (mapped != null) {
      preferredQuality.value = mapped;
      viperEffectQuality.value = '';
    } else if (value.startsWith('viper_')) {
      preferredQuality.value = AudioQuality.flac;
      viperEffectQuality.value = value;
    }
  }

  /// 音质切换后重载当前歌曲（保留播放进度与播放状态）
  Future<void> _reloadForQualityChange() async {
    final song = currentSong.value;
    if (song == null || songList.isEmpty) return;
    final index = currentIndex.value.clamp(0, songList.length - 1);
    final wasPlaying = audioState.value == AudioState.playing;
    final intent = _playIntentGeneration;
    final pos = position.value;
    await setPlaylist(List<SongItemStruct>.from(songList), index: index);
    if (pos > Duration.zero) {
      await player.seek(pos, index: index);
    }
    if (wasPlaying && intent == _playIntentGeneration) {
      _startPlayerPlayback();
    }
  }

  /// 实际应用到播放器的音量 = 用户音量 × 响度增益
  /// （just_audio 音量上限 1.0，超过部分会被截断，衰减可完整生效）
  void _applyEffectiveVolume() {
    final gain = loudnessNormalizationEnabled.value ? _currentLoudnessGain : 1.0;
    player.setVolume((volume.value * gain).clamp(0.0, 1.0));
  }

  /// 根据当前歌曲已缓存的响度数据更新增益并应用
  void _applyLoudnessForCurrentSong() {
    final hash = currentSong.value?.hash;
    final loudness = hash == null ? null : _loudnessByHash[hash];
    _currentLoudnessGain = loudness?.normalizationGain ?? 1.0;
    _applyEffectiveVolume();
  }

  /// 仅当 [hash] 仍是当前播放歌曲时应用响度（避免后台预加载下一首时串改当前歌曲增益）
  void _applyLoudnessIfCurrent(String hash) {
    if (currentSong.value?.hash != hash) return;
    _applyLoudnessForCurrentSong();
  }

  void _initPlayerListeners() async {
    // 2. 配置音频会话 (处理耳机、电话打断)
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    // 音频打断与耳机拔出已由 just_audio（handleInterruptions: true）统一处理：
    // 它会记录 _playInterrupted 仅在打断前确实播放时才恢复。此处不再重复订阅，
    // 避免打断结束或手动暂停后无条件 player.play() 导致意外恢复播放。

    /// 播放进度监听
    _positionSubscription = player.positionStream.listen((pos) {
      position.value = pos;
    });

    /// 音频时长监听
    _durationSubscription = player.durationStream.listen((dur) {
      duration.value = dur ?? Duration.zero;
    });

    /// 播放状态监听
    _playerStateSubscription = player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        // print('completed');
        audioState.value = AudioState.completed;
        // nextLoop();
      }
      audioState.value = state.playing ? AudioState.playing : AudioState.paused;
      isBuffering.value = state.processingState == ProcessingState.buffering;
    });

    /// 缓冲进度监听
    // _bufferingSubscription = player.bufferedPositionStream.listen((sequence) {
    //   print(sequence);
    // });

    /// 当前播放歌曲监听
    _sequenceSubscription = player.sequenceStateStream.listen((sequence) {
      final index = sequence.currentIndex;
      if (index == null) return;
      if (_restoringQueue) return;
      // 忽略空序列与越界索引：切歌/加载失败瞬间播放器可能上报空序列默认索引
      if (sequence.sequence.isEmpty) return;
      if (index < 0 || index >= songList.length) return;
      currentIndex.value = index;
      currentSong.value = songList[index];
      // 切歌后按当前歌曲的响度数据重新计算增益
      _applyLoudnessForCurrentSong();
      // 自动记录播放历史
      _recordPlayHistory(songList[index]);
      final nextIndex = index + 1;
      if (nextIndex >= 0 && nextIndex < songList.length) {
        unawaited(_prefetchSong(songList[nextIndex]));
      }
      // 后台预缓存接下来的歌曲
      _prefetchCacheForUpcoming();
    });

    // _currentIndexSubscription = player.currentIndexStream.listen((index) {
    //   if (index != null) {
    //     currentIndex.value = index;
    //   }
    // });
  }

  /// 播放结束，进入下一首
  void nextLoop() async {
    _playIntentGeneration++;
    if (loopMode.value == LoopMode.one) {
      await player.seek(Duration.zero);
    } else {
      await next();
    }
    _startPlayerPlayback();
  }

  Future<void> setPlaylist(List<SongItemStruct> songs, {int index = 0}) async {
    // 使旧的后台预加载任务失效，避免它们用旧索引污染新播放列表
    final generation = ++_playlistGeneration;
    // 递增代数已使旧预加载结果失效，无需阻塞等待旧任务完成
    _inflightPrefetches.clear();
    isLoadingIndices = false;
    songList.clear();
    playlist.clear();
    songList.assignAll(songs);
    _loadedHashes.clear();
    final sources = List<AudioSource>.generate(
      songs.length,
      (i) => _generateSilenceSource(songs[i]),
    );
    playlist = sources;
    // 💡 核心 2：使用新版 API 绑定列表
    if (songs.isEmpty || index < 0 || index >= songs.length) {
      currentSong.value = null;
      currentIndex.value = 0;
      _persistQueue();
      return;
    }
    currentSong.value = songs[index];
    currentIndex.value = index;
    _persistQueue();
    await _prefetchSong(songs[index]);
    await _withPlayerLock(() async {
      // 锁内再次校验代次并使用本请求的 sources 快照，避免旧请求用新歌单配旧索引
      if (generation != _playlistGeneration) return;
      await player.setAudioSources(
        sources,
        initialIndex: index,
        initialPosition: Duration.zero,
        shuffleOrder: DefaultShuffleOrder(),
      );
      await player.seek(Duration.zero, index: index);
    });
  }

  /// 下发播放指令并立即返回。
  ///
  /// 注意：just_audio 的 `player.play()` Future 语义是「播放结束或被暂停时完成」，
  /// 绝不能直接 await 等待它，否则第一次暂停会触发切歌链路的后续成功回调把歌重新播起来。
  Future<void> play() async {
    _playIntentGeneration++;
    _startPlayerPlayback();
  }

  Future<void> pause() async {
    // 立即使尚未完成的切歌取址/加载自动开播失效
    _playIntentGeneration++;
    await player.pause();
  }

  void _startPlayerPlayback() {
    unawaited(
      player.play().catchError((Object e) {
        // 被新的加载或暂停打断属于正常并发场景，其余异常仅记录不中断 UI
        if (e is! PlayerInterruptedException) {
          print('⚠️ 播放启动异常: $e'.tr);
        }
      }),
    );
  }

  Future<void> seek(Duration position) async {
    await player.seek(position);
  }

  Future<void> seekToSeconds(double seconds) async {
    await player.seek(Duration(milliseconds: (seconds * 1000).toInt()));
  }

  Future<void> next() async {
    // final nextIndex = currentIndex.value + 1;
    await player.seekToNext();
    // await playSongAtIndex((nextIndex >= playlist.length - 1) ? 0 : nextIndex);
  }

  Future<void> previous() async {
    await player.seekToPrevious();
    // if (position.value.inSeconds > 3) {
    //   await seek(Duration.zero);
    // } else {
    //   final nextIndex = currentIndex.value - 1;
    //   await player.seekToPrevious();
    //   await playSongAtIndex((nextIndex < 0) ? playlist.length - 1 : nextIndex);
    // }
  }

  Future<void> setVolume(double value) async {
    volume.value = value;
    _applyEffectiveVolume();
  }

  /// 静音/恢复音量（全局快捷键「静音」使用）
  Future<void> toggleMute() async {
    if (volume.value > 0.0001) {
      _volumeBeforeMute = volume.value;
      await setVolume(0);
    } else {
      await setVolume(_volumeBeforeMute > 0.0001 ? _volumeBeforeMute : 0.7);
    }
  }

  Future<void> toggleShuffle() async {
    isShuffled.value = !isShuffled.value;
    await player.setShuffleModeEnabled(isShuffled.value);
  }

  Future<void> setLoopMode(LoopMode mode) async {
    await player.setLoopMode(mode);
    loopMode.value = mode;
  }

  Future<void> addToQueue(SongItemStruct song) async {
    // 若该歌曲（按 hash 判定）已在列表中，直接返回，避免重复入队
    if (songList.any((s) => s.hash == song.hash)) return;
    // songList 与 playlist 必须保持等长，索引 i 才能稳定映射到 songList[i]
    final insertIndex = songList.length;
    songList.add(song);
    playlist.add(_generateSilenceSource(song));
    _persistQueue();
    unawaited(_syncPlaceholderToPlayer(insertIndex, song));
    // 队列立即更新，播放地址后台预加载，避免点击后长时间无反馈
    unawaited(_prefetchSong(song));
  }

  /// 将歌曲追加到播放列表并立即切换播放该歌曲。
  ///
  /// - 若歌曲（按 hash 判定）已在播放列表中，则直接切换到已有条目，避免重复入队；
  /// - 否则追加到列表末尾，并预加载播放地址后切歌。
  ///
  /// 返回 true 表示已成功获取播放资源并开始播放；
  /// 返回 false 表示未能获取资源（如 VIP 无权限 / 无版权）。
  Future<bool> addAndPlay(SongItemStruct song) async {
    final existingIndex = songList.indexWhere((s) => s.hash == song.hash);
    if (existingIndex >= 0) {
      return playSongAtIndex(existingIndex);
    }

    songList.add(song);
    playlist.add(_generateSilenceSource(song));
    _persistQueue();
    return playSongAtIndex(songList.length - 1);
  }

  /// 插入歌曲到下一首播放（当前播放歌曲之后）
  Future<void> insertNext(SongItemStruct song) async {
    final insertIndex = (currentIndex.value + 1).clamp(0, songList.length);
    songList.insert(insertIndex, song);
    playlist.insert(insertIndex, _generateSilenceSource(song));
    _persistQueue();
    unawaited(_syncPlaceholderToPlayer(insertIndex, song));
    // 队列立即生效，播放地址后台预加载
    unawaited(_prefetchSong(song));
  }

  /// 播放指定索引的歌曲
  /// 返回 true 表示歌曲资源已成功加载并尝试播放；
  /// 返回 false 表示未能获取到歌曲资源（如 VIP 无权限/无版权）或播放出错
  Future<bool> playSongAtIndex(int index) async {
    if (index < 0 || index >= songList.length) return false;
    final intent = ++_playIntentGeneration;
    final generation = _playlistGeneration;
    final targetSong = songList[index];
    // 先同步当前歌曲与索引，底部栏立即响应点击，网络取址在后台进行
    currentSong.value = targetSong;
    currentIndex.value = index;
    _persistQueue();
    await _prefetchSong(targetSong);
    // 预加载后仍不在已加载集合中，说明资源获取失败
    if (!_loadedHashes.contains(targetSong.hash)) {
      return false;
    }
    try {
      await _withPlayerLock(() async {
        if (generation != _playlistGeneration) return;
        final targetIndex = songList.indexWhere(
          (s) => s.hash == targetSong.hash,
        );
        if (targetIndex < 0) return;
        currentIndex.value = targetIndex;
        if (player.sequence.length != playlist.length) {
          await player.setAudioSources(
            playlist,
            initialIndex: targetIndex,
            initialPosition: Duration.zero,
            shuffleOrder: DefaultShuffleOrder(),
          );
        } else {
          await player.seek(Duration.zero, index: targetIndex);
        }
      });
      // 已切换歌单（代次变化）时不得继续开播旧歌曲
      if (generation != _playlistGeneration) return false;
      // 取址/排队期间若用户已点击暂停（或切了别的歌），只完成资源准备，不强行开播
      if (intent == _playIntentGeneration) {
        _startPlayerPlayback();
      }
      return true;
    } catch (e) {
      print('⚠️ 播放第 $index 首失败: $e'.tr);
      return false;
    }
  }

  Future<void> clearPlaylist() async {
    // 递增代数，避免清空后仍在进行的预加载回调把旧歌曲重新插回播放器
    _playlistGeneration++;
    _playIntentGeneration++;
    playlist.clear();
    _loadedHashes.clear();
    _inflightPrefetches.clear();
    isLoadingIndices = false;
    songList.clear();
    currentSong.value = null;
    currentIndex.value = 0;
    position.value = Duration.zero;
    duration.value = Duration.zero;
    _persistQueue();
    await player.stop();
  }

  /// 音质从高到低的顺序（与设置页及接口 quality 参数保持一致）
  static const List<String> _qualityLevels = [
    '128',
    '320',
    'flac',
    'high',
    'viper_atmos',
    'viper_clear',
    'viper_tape',
  ];

  /// 生成当前音质选择对应的降级链（从所选音质逐级降到标准音质）
  @visibleForTesting
  static List<String> qualityFallbackChain(String? selectedQuality) {
    final selected = selectedQuality ?? '';
    final index = _qualityLevels.indexOf(selected);
    if (index < 0) return const ['128'];
    return List<String>.unmodifiable(
      _qualityLevels.sublist(0, index + 1).reversed,
    );
  }

  /// 生成试听回退候选：只尝试所选音质与标准音质，避免高阶音质不可用时
  /// 试听阶段再次遍历整条降级链，导致请求数与切歌等待时间成倍增加。
  @visibleForTesting
  static List<String> trialFallbackChain(String? selectedQuality) {
    final fullChain = qualityFallbackChain(selectedQuality);
    if (fullChain.length <= 1) return fullChain;
    return List<String>.unmodifiable([fullChain.first, '128']);
  }

  /// 获取歌曲播放URL，支持音质降级与试听回退：
  /// 1. 从当前选择的音质开始逐级降级请求（高音质无权限/资源时回退到较低音质）；
  /// 2. 完整版均无地址且已登录时，仅对所选音质和标准音质尝试试听片段（freePart=1）。
  Future<_PlayUrlResult> _fetchPlayUrls(
    String hash, {
    bool includeTrialFallback = true,
  }) async {
    lastUrlError = null;
    final selectedQuality = viperEffectQuality.value.isNotEmpty
        ? viperEffectQuality.value
        : preferredQuality.value.apiValue;
    final qualityCandidates = qualityFallbackChain(selectedQuality);
    final trialCandidates = trialFallbackChain(selectedQuality);
    final primaryFreePart = userInstance.token.isEmpty ? 1 : 0;
    int? lastPrimaryCode;
    int? lastFallbackCode;
    var sawLoginExpired = false;

    Future<_PlayUrlResult?> tryQualities({
      required int freePart,
      required bool isFallback,
      required List<String> candidates,
    }) async {
      for (final quality in candidates) {
        ResponseOptions res;
        try {
          res = await getMusicUrls(
            hash: hash,
            quality: quality,
            freePart: freePart,
          );
        } catch (e) {
          // 单个音质请求异常时跳过该音质，继续尝试后续候选
          print(
            '⚠️ 获取播放URL异常 (hash=$hash, quality=$quality, freePart=$freePart): $e'
                .tr,
          );
          continue;
        }
        final body = res.body;
        final urls = body?['url'];
        final code = body?['error_code'];
        if (urls is List && urls.isNotEmpty) {
          final trial = isTrialResponse(
            body,
            requestedFreePart: freePart,
          );
          if (isFallback) {
            print(
              trial ? '✅ 已回退到试听片段播放'.tr : '✅ 已回退到免费完整版播放'.tr,
            );
          }
          return _PlayUrlResult(
            urls: urls,
            loudness: SongLoudness.fromApiBody(body),
            isTrial: trial,
            bitRate: _parseBitRate(body),
          );
        }
        if (isFallback) {
          lastFallbackCode ??= code;
        } else {
          lastPrimaryCode ??= code;
        }
        if (code == 20018) {
          sawLoginExpired = true;
        }
        print(
          '⚠️ 获取播放URL为空 (hash=$hash, quality=$quality, freePart=$freePart)，响应: $body'.tr,
        );
      }
      return null;
    }

    final primaryResult = await tryQualities(
      freePart: primaryFreePart,
      isFallback: false,
      candidates: qualityCandidates,
    );
    if (primaryResult != null) return primaryResult;

    if (primaryFreePart != 1 && includeTrialFallback) {
      final fallbackResult = await tryQualities(
        freePart: 1,
        isFallback: true,
        candidates: trialCandidates,
      );
      if (fallbackResult != null) return fallbackResult;
    }

    lastUrlError = _describeUrlError(
      sawLoginExpired ? 20018 : lastPrimaryCode,
      lastFallbackCode,
    );
    return const _PlayUrlResult(urls: []);
  }

  /// 判断接口返回的播放地址是否为试听片段
  ///
  /// - 请求 freePart=0 并拿到地址：一定是完整音频；
  /// - 请求 freePart=1 时，免费歌曲仍会返回完整音频并带 `is_full_audio=1`；
  /// - 付费歌曲的试听片段没有 `is_full_audio`，且 `hash_offset.end_ms`
  ///   小于歌曲总时长（例如 60000ms < 324000ms）。
  static bool isTrialResponse(
    Map<String, dynamic>? body, {
    required int requestedFreePart,
  }) {
    if (body == null) return false;
    if (requestedFreePart != 1) return false;
    if (body['is_full_audio'] == 1) return false;
    final offset = body['hash_offset'];
    if (offset is Map) {
      final endMs = _toDouble(offset['end_ms']);
      final timeLength = _toDouble(body['timeLength']);
      if (endMs != null && endMs > 0 && timeLength != null && timeLength > 0) {
        if (endMs < timeLength * 1000) return true;
      }
    }
    // freePart=1 且没有完整音频标记：保守视为试听，避免把片段写入完整缓存
    return true;
  }

  static int _parseBitRate(Map<String, dynamic>? body) {
    final raw = body?['bitRate'];
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw) ?? 0;
    return 0;
  }

  static double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw);
    return null;
  }

  /// 按接口返回的实际码率确定缓存音质，避免高音质请求被降级后仍按高音质入库
  AudioQuality _resolveCacheQuality(_PlayUrlResult result) {
    return AudioQuality.fromApiBitrate(result.bitRate) ?? preferredQuality.value;
  }

  /// 根据酷狗返回的错误码生成可读的失败原因
  String _describeUrlError(int? primaryCode, int? fallbackCode) {
    // 20018：登录态失效/无权限（内置默认 token 已过期）
    if (primaryCode == 20018) {
      return '当前登录状态已失效或无权限，请重新登录后再试'.tr;
    }
    // 31863：该歌曲没有试听片段
    if (fallbackCode == 31863 || primaryCode == 31863) {
      return '该歌曲暂无试听资源，可能需要开通 VIP'.tr;
    }
    return '无法获取歌曲资源，可能为 VIP 歌曲或暂无版权'.tr;
  }

  Future<void> _syncPlaceholderToPlayer(int index, SongItemStruct song) async {
    try {
      await _withPlayerLock(() async {
        // 播放器已有列表时同步插入占位符，保持与逻辑列表等长
        if (player.sequence.isNotEmpty &&
            player.sequence.length == songList.length - 1) {
          await player.insertAudioSource(index, _generateSilenceSource(song));
        }
      });
    } catch (_) {}
  }

  /// 核心方法：预加载歌曲URL（按歌曲 hash 并发去重，同一首歌共享 Future）
  Future<void> _prefetchSong(SongItemStruct song) {
    if (_loadedHashes.contains(song.hash)) return Future.value();
    final inflight = _inflightPrefetches[song.hash];
    if (inflight != null) return inflight;

    isLoadingIndices = true;
    late final Future<void> task;
    task = _doPrefetchSong(song).whenComplete(() {
      if (identical(_inflightPrefetches[song.hash], task)) {
        _inflightPrefetches.remove(song.hash);
      }
      isLoadingIndices = _inflightPrefetches.isNotEmpty;
    });
    _inflightPrefetches[song.hash] = task;
    return task;
  }

  Future<void> _doPrefetchSong(SongItemStruct song) async {
    if (_loadedHashes.contains(song.hash) ||
        !songList.any((s) => s.hash == song.hash)) {
      return;
    }
    // 记录开始时的播放列表代数，用于检测预加载过程中播放列表是否已切换
    final generation = _playlistGeneration;
    try {
      // 蝰蛇音效流不读写本地缓存（缓存的是普通音质文件，会产生无效音效）
      final canUseLocalCache = viperEffectQuality.value.isEmpty;

      // ===== 优先检查本地缓存 =====
      Uri? audioUri;
      final localUri = canUseLocalCache
          ? await _cacheService.getLocalFileUri(
              song.hash,
              preferredQuality: preferredQuality.value,
            )
          : null;
      if (localUri != null) {
        // 缓存命中：直接使用本地文件
        audioUri = localUri;
        // 从缓存记录补齐响度数据（缓存命中时也能应用「平衡音频响度」）
        final cachedEntry = await _cacheService.getCachedEntry(
          song.hash,
          preferredQuality: preferredQuality.value,
        );
        final cachedLoudness = cachedEntry?.loudness;
        if (cachedLoudness != null && cachedLoudness.hasData) {
          _loudnessByHash[song.hash] = cachedLoudness;
        } else {
          _loudnessByHash.remove(song.hash);
        }
        _applyLoudnessIfCurrent(song.hash);
        print('✅ 缓存命中: ${song.name} (${song.hash})'.tr);
      } else {
        // 缓存未命中：走网络URL（带试听回退）
        final result = await _fetchPlayUrls(song.hash);
        if (result.urls.isEmpty) {
          throw Exception('No URL found for song: ${song.name}');
        }
        audioUri = Uri.parse(result.urls.first.toString());

        // ===== 记录并应用响度规格化数据 =====
        final loudness = result.loudness;
        if (loudness != null && loudness.hasData) {
          _loudnessByHash[song.hash] = loudness;
        } else {
          _loudnessByHash.remove(song.hash);
        }
        _applyLoudnessIfCurrent(song.hash);

        // ===== 后台缓存下载（不阻塞播放；蝰蛇音效/试听片段不落盘） =====
        if (canUseLocalCache && !result.isTrial) {
          final cacheQuality = _resolveCacheQuality(result);
          _cacheService
              .cacheFromUrl(
                hash: song.hash,
                cdnUrl: result.urls.first.toString(),
                quality: cacheQuality,
                requestedQuality: preferredQuality.value,
                songName: song.name,
                author: song.author,
                actualBitrate: result.bitRate,
                loudness: loudness,
              )
              .then((path) {
                if (path != null) {
                  print('💾 后台缓存完成: ${song.name} -> $path'.tr);
                }
              })
              .catchError((e) {
                // 静默处理，不影响播放
                print('⚠️ 后台缓存失败: $e'.tr);
              });
        } else if (result.isTrial) {
          print('⏭️ 试听片段不写入缓存: ${song.name}'.tr);
        }
      }

      // 关键：网络请求完成后，检查播放列表是否已被切换（代数不匹配）
      // 若已切换，丢弃本次结果，避免用旧索引写入新播放列表
      if (generation != _playlistGeneration) {
        return;
      }
      await _withPlayerLock(() async {
        // 网络请求期间列表可能插入/删除，重新定位当前索引
        final i = songList.indexWhere((s) => s.hash == song.hash);
        if (i < 0 || i >= playlist.length) {
          return;
        }

        final resolvedUri = audioUri;
        if (resolvedUri == null) return;
        playlist[i] = AudioSource.uri(
          resolvedUri,
          tag: MediaItem(
            id: song.hash,
            title: song.name,
            artist: song.author,
            artUri: song.cover.startsWith('http')
                ? Uri.tryParse(song.cover)
                : null, // 锁屏封面图（仅使用完整 http(s) 地址，避免空地址异常）
          ),
        );
        // 播放器序列与逻辑列表等长时原位替换占位符，否则交由下次播放前整体同步
        final playerLen = player.sequence.length;
        if (playerLen == playlist.length && i < playerLen) {
          await player.removeAudioSourceAt(i);
          await player.insertAudioSource(i, playlist[i]);
        }
        _loadedHashes.add(song.hash);
      });
    } catch (e) {
      print(e);
      print("⚠️ 预加载第 ${song.hash} 首歌失败，等用户真切到那首时再重试".tr);
    }
  }

  /// 后台预缓存接下来的N首歌
  /// 在当前歌曲播放后触发，预下载队列中接下来的歌曲
  Future<void> _prefetchCacheForUpcoming() async {
    if (_isPrefetchCaching) return;
    // 蝰蛇音效模式下不预缓存（音效流不落盘）
    if (viperEffectQuality.value.isNotEmpty) return;
    _isPrefetchCaching = true;

    try {
      const int prefetchCount = 3; // 预缓存接下来3首
      final startIndex = currentIndex.value + 1;
      final endIndex = (startIndex + prefetchCount).clamp(0, songList.length);

      for (int i = startIndex; i < endIndex; i++) {
        final song = songList[i];
        // 只缓存当前音质尚未缓存的歌
        final cachedUri = await _cacheService.getLocalFileUri(
          song.hash,
          preferredQuality: preferredQuality.value,
        );
        if (cachedUri == null) {
          try {
            final result = await _fetchPlayUrls(
              song.hash,
              includeTrialFallback: false,
            );
            // 试听片段不做缓存，避免后续播放误把片段当完整音频
            if (result.urls.isNotEmpty && !result.isTrial) {
              await _cacheService.cacheFromUrl(
                hash: song.hash,
                cdnUrl: result.urls.first.toString(),
                quality: _resolveCacheQuality(result),
                requestedQuality: preferredQuality.value,
                songName: song.name,
                author: song.author,
                actualBitrate: result.bitRate,
                loudness: result.loudness,
              );
              print('💾 预缓存完成: ${song.name}'.tr);
            }
          } catch (e) {
            print('⚠️ 预缓存失败: ${song.name} - $e'.tr);
          }
        }
      }
    } finally {
      _isPrefetchCaching = false;
    }
  }

  /// 生成一个极短的静音 AudioSource 作为占位符
  /// (使用 Base64 编码的 1秒静音 WAV，避免依赖本地文件)
  AudioSource _generateSilenceSource(SongItemStruct song) {
    // 1秒静音 WAV 的 Base64
    const String silentWavBase64 =
        "UklGRiQAAABXQVZFZm10IBAAAAABAAEARKwAAIhYAQACABAAZGF0YQAAAAA=";

    return AudioSource.uri(
      Uri.parse('data:audio/wav;base64,$silentWavBase64'),
      // 🌟 关键修复：给占位符也打上完整的 MediaItem 标签！
      tag: MediaItem(
        id: song.hash,
        title: song.name,
        artist: song.author,
        artUri: song.cover.startsWith('http') ? Uri.tryParse(song.cover) : null,
        // 如果有其他字段如 album, duration 也可以在这里填上
      ),
    );
  }

  /// 记录播放历史
  void _recordPlayHistory(SongItemStruct song) {
    try {
      final historyItem = SongPlayHistory(
        id: song.audio_id.toString(),
        name: song.name,
        cover: song.cover,
        playTime: DateTime.now().millisecondsSinceEpoch,
        hash: song.hash,
        author: song.author,
        timelen: song.timelen,
        privilege: song.privilege,
        isSq: song.is_sq,
        isHq: song.is_hq,
        mvhash: song.mvhash,
      );
      _historyService.addSong(historyItem);
    } catch (e) {
      // 静默处理，不影响播放
    }
  }

  // ========== 播放队列持久化 ==========

  /// 将当前播放队列（歌曲元数据与当前索引）写入本地存储
  void _persistQueue() {
    try {
      final payload = jsonEncode({
        'version': 1,
        'currentIndex': currentIndex.value,
        'songs': songList.map((song) => song.toJson()).toList(),
      });
      // 同一操作可能同时触发 ever(currentIndex) 与显式保存，避免重复序列化与落盘
      if (payload == _lastPersistedPayload) return;
      _lastPersistedPayload = payload;
      _storage.write(_queueStorageKey, payload).ignore();
    } catch (_) {
      // 持久化失败不影响正常播放
    }
  }

  /// 读取上次保存的播放队列
  ({List<SongItemStruct> songs, int currentIndex})? _loadSavedQueue() {
    try {
      final raw = _storage.read<String>(_queueStorageKey);
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final rawSongs = decoded['songs'];
      if (rawSongs is! List) return null;
      final songs = <SongItemStruct>[];
      for (final item in rawSongs) {
        if (item is! Map) continue;
        final song = SongItemStruct.fromStorageJson(
          Map<String, dynamic>.from(item),
        );
        if (song.hash.isNotEmpty) songs.add(song);
      }
      if (songs.isEmpty) return null;
      final rawIndex = decoded['currentIndex'];
      final index = rawIndex is num
          ? rawIndex.toInt()
          : int.tryParse('$rawIndex') ?? 0;
      return (songs: songs, currentIndex: index);
    } catch (_) {
      return null;
    }
  }

  /// 启动时恢复上次关闭前的播放队列（恢复后保持暂停，不自动播放）
  Future<void> restoreSavedQueue() async {
    if (songList.isNotEmpty) return;
    final saved = _loadSavedQueue();
    if (saved == null || saved.songs.isEmpty) return;
    final songs = saved.songs;
    final index = math.max(0, math.min(saved.currentIndex, songs.length - 1));
    _restoringQueue = true;
    try {
      await setPlaylist(songs, index: index);
    } catch (e) {
      // 音频资源准备失败时仍保留已恢复的队列元数据
      debugPrint('restore queue prepare failed: $e');
    } finally {
      // 播放器加载失败期间可能回写默认序列事件，确保恢复后的当前歌曲与索引不变
      if (currentIndex.value != index ||
          currentSong.value?.hash != songs[index].hash) {
        currentIndex.value = index;
        currentSong.value = songs[index];
        _persistQueue();
      }
      _restoringQueue = false;
    }
  }

  @override
  void onClose() {
    _currentIndexPersistWorker?.dispose();
    _positionSubscription?.cancel();
    _playerStateSubscription?.cancel();
    _durationSubscription?.cancel();
    _bufferingSubscription?.cancel();
    _sequenceSubscription?.cancel();
    _currentIndexSubscription?.cancel();
    player.dispose();
    super.onClose();
  }
}

enum AudioState { playing, paused, completed, error, loading }

/// 一次播放地址请求的结果
class _PlayUrlResult {
  final List<dynamic> urls;

  /// 接口返回的响度数据（用于「平衡音频响度」）
  final SongLoudness? loudness;

  /// 是否为试听片段（试听片段不写入本地缓存）
  final bool isTrial;

  /// 接口返回的实际码率（bps），用于判断实际音质
  final int bitRate;

  const _PlayUrlResult({
    required this.urls,
    this.loudness,
    this.isTrial = false,
    this.bitRate = 0,
  });
}
