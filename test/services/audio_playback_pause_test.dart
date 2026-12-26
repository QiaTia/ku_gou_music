import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:just_audio_platform_interface/just_audio_platform_interface.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/audio_quality.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;

/// 模拟 Darwin 原生层语义：play 的回调直到 pause/complete 才完成。
class _DarwinLikeAudioPlayerPlatform extends AudioPlayerPlatform {
  final _events = StreamController<PlaybackEventMessage>.broadcast();
  final _data = StreamController<PlayerDataMessage>.broadcast();

  int playCalls = 0;
  int pauseCalls = 0;
  final List<int?> loadInitialIndices = [];
  Completer<PlayResponse>? _playCompleter;

  _DarwinLikeAudioPlayerPlatform(super.id);

  @override
  Stream<PlaybackEventMessage> get playbackEventMessageStream => _events.stream;

  @override
  Stream<PlayerDataMessage> get playerDataMessageStream => _data.stream;

  void _emitReady({int index = 0}) {
    _events.add(
      PlaybackEventMessage(
        processingState: ProcessingStateMessage.ready,
        updateTime: DateTime.now(),
        updatePosition: Duration.zero,
        bufferedPosition: const Duration(minutes: 3),
        duration: const Duration(minutes: 3),
        icyMetadata: null,
        currentIndex: index,
        androidAudioSessionId: null,
      ),
    );
  }

  @override
  Future<LoadResponse> load(LoadRequest request) async {
    loadInitialIndices.add(request.initialIndex);
    _emitReady(index: request.initialIndex ?? 0);
    return LoadResponse(duration: const Duration(minutes: 3));
  }

  @override
  Future<PlayResponse> play(PlayRequest request) {
    playCalls++;
    _data.add(PlayerDataMessage(playing: true));
    _emitReady();
    final completer = _playCompleter ??= Completer<PlayResponse>();
    return completer.future;
  }

  @override
  Future<PauseResponse> pause(PauseRequest request) async {
    pauseCalls++;
    _data.add(PlayerDataMessage(playing: false));
    _emitReady();
    final completer = _playCompleter;
    _playCompleter = null;
    if (completer != null && !completer.isCompleted) {
      completer.complete(PlayResponse());
    }
    return PauseResponse();
  }

  @override
  Future<SeekResponse> seek(SeekRequest request) async => SeekResponse();

  @override
  Future<SetVolumeResponse> setVolume(SetVolumeRequest request) async =>
      SetVolumeResponse();

  @override
  Future<SetSpeedResponse> setSpeed(SetSpeedRequest request) async =>
      SetSpeedResponse();

  @override
  Future<SetLoopModeResponse> setLoopMode(SetLoopModeRequest request) async =>
      SetLoopModeResponse();

  @override
  Future<SetShuffleModeResponse> setShuffleMode(
    SetShuffleModeRequest request,
  ) async => SetShuffleModeResponse();

  @override
  Future<SetShuffleOrderResponse> setShuffleOrder(
    SetShuffleOrderRequest request,
  ) async => SetShuffleOrderResponse();

  @override
  Future<SetAutomaticallyWaitsToMinimizeStallingResponse>
  setAutomaticallyWaitsToMinimizeStalling(
    SetAutomaticallyWaitsToMinimizeStallingRequest request,
  ) async => SetAutomaticallyWaitsToMinimizeStallingResponse();

  @override
  Future<ConcatenatingInsertAllResponse> concatenatingInsertAll(
    ConcatenatingInsertAllRequest request,
  ) async {
    _emitReady(index: request.index);
    return ConcatenatingInsertAllResponse();
  }

  @override
  Future<ConcatenatingRemoveRangeResponse> concatenatingRemoveRange(
    ConcatenatingRemoveRangeRequest request,
  ) async {
    _emitReady();
    return ConcatenatingRemoveRangeResponse();
  }

  Future<void> closeStreams() async {
    await _events.close();
    await _data.close();
  }
}

class _FakeJustAudioPlatform extends JustAudioPlatform {
  final List<_DarwinLikeAudioPlayerPlatform> players = [];

  @override
  Future<AudioPlayerPlatform> init(InitRequest request) async {
    final player = _DarwinLikeAudioPlayerPlatform(request.id);
    players.add(player);
    return player;
  }

  @override
  Future<DisposePlayerResponse> disposePlayer(
    DisposePlayerRequest request,
  ) async => DisposePlayerResponse();

  @override
  Future<DisposeAllPlayersResponse> disposeAllPlayers(
    DisposeAllPlayersRequest request,
  ) async => DisposeAllPlayersResponse();
}

class _CachedSongCacheService extends SongCacheService {
  final Map<String, Completer<Uri?>> gates = {};
  final Set<String> entered = {};

  @override
  Future<bool> hasCache(String hash) async => true;

  @override
  Future<Uri?> getLocalFileUri(
    String hash, {
    AudioQuality? preferredQuality,
  }) async {
    final gate = gates[hash];
    if (gate != null) {
      entered.add(hash);
      await gate.future;
    }
    return Uri.file('/tmp/$hash.mp3');
  }
}

SongItemStruct _song(String hash) => SongItemStruct(
  hash: hash,
  audio_id: 1,
  timelen: 180000,
  mvhash: '',
  origin_name: 'Artist - $hash',
  privilege: 0,
  author: 'Artist',
  is_hq: false,
  name: hash,
  is_sq: false,
  cover: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late JustAudioPlatform originalPlatform;
  late _FakeJustAudioPlatform fakePlatform;
  late _CachedSongCacheService fakeCache;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_pause_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.audio_session'),
          (call) async => call.method == 'setActive' ? true : null,
        );
    await GetStorage.init();
  });

  setUp(() async {
    originalPlatform = JustAudioPlatform.instance;
    fakePlatform = _FakeJustAudioPlatform();
    JustAudioPlatform.instance = fakePlatform;
    Get.reset();
    fakeCache = _CachedSongCacheService();
    Get.put<SongCacheService>(fakeCache);
    await GetStorage().remove('play_queue');
  });

  tearDown(() async {
    Get.reset();
    JustAudioPlatform.instance = originalPlatform;
    for (final p in fakePlatform.players) {
      await p.closeStreams();
    }
  });

  Future<(AudioService, MusicController)> createServices() async {
    final service = Get.put(AudioService());
    final controller = Get.put(MusicController());
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return (service, controller);
  }

  _DarwinLikeAudioPlayerPlatform activePlayerPlatform() => fakePlatform.players
      .lastWhere((p) => p.playCalls > 0 || p.pauseCalls > 0);

  test('播放中第一次点击暂停立即生效，不会因 play Future 完成而重新播放', () async {
    final (service, controller) = await createServices();
    await service.setPlaylist([_song('song_a')], index: 0);

    final ok = await service
        .playSongAtIndex(0)
        .timeout(const Duration(seconds: 2));
    expect(ok, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 30));
    final platform = activePlayerPlatform();
    expect(controller.isPlaying, isTrue);
    expect(platform.playCalls, 1);

    // 播放中点击底部暂停按钮一次
    await controller.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(controller.isPlaying, isFalse);
    expect(service.player.playing, isFalse);
    expect(platform.pauseCalls, 1);
    expect(platform.playCalls, 1, reason: '暂停完成后不允许旧的切歌链路再次补发 play()');

    await service.player.dispose();
  });

  test('切新歌取址期间点击暂停一次，迟到的新歌加载完成后不会自动开播', () async {
    final (service, controller) = await createServices();
    await service.setPlaylist([_song('song_a')], index: 0);

    // 先让第一首进入播放状态
    await controller.togglePlayPause();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(controller.isPlaying, isTrue);

    // 切到尚未缓存完成的第二首（阻塞在本地缓存查询阶段模拟慢网络）
    final gate = Completer<Uri?>();
    fakeCache.gates['song_b'] = gate;
    final switchFuture = service.addAndPlay(_song('song_b'));

    while (!fakeCache.entered.contains('song_b')) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    // 旧歌仍在播放，用户点击一次底部暂停
    await controller.togglePlayPause();
    expect(controller.isPlaying, isFalse);

    final platform = activePlayerPlatform();
    final playCallsBeforeRelease = platform.playCalls;

    gate.complete(Uri.file('/tmp/song_b.mp3'));
    final ok = await switchFuture.timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(ok, isTrue);
    expect(controller.isPlaying, isFalse);
    expect(service.player.playing, isFalse);
    expect(
      platform.playCalls,
      playCallsBeforeRelease,
      reason: '已被暂停指令取消的切歌加载完成后不得自动调用 player.play()',
    );

    await service.player.dispose();
  });

  test('并发 setPlaylist 只有最新请求绑定播放器，旧请求不会用新歌单配旧索引', () async {
    final (service, _) = await createServices();
    final gate = Completer<Uri?>();
    fakeCache.gates['slow_first'] = gate;

    final first = service.setPlaylist([_song('slow_first')], index: 0);
    while (!fakeCache.entered.contains('slow_first')) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    final second = service.setPlaylist(
      [_song('fast_a'), _song('fast_b')],
      index: 1,
    );
    await second.timeout(const Duration(seconds: 2));
    gate.complete(Uri.file('/tmp/slow_first.mp3'));
    await first.timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 30));

    expect(service.songList.length, 2);
    expect(service.currentSong.value?.hash, 'fast_b');
    expect(service.currentIndex.value, 1);
    expect(service.player.sequence.length, 2);
    final platform = fakePlatform.players.lastWhere(
      (p) => p.loadInitialIndices.isNotEmpty,
    );
    expect(
      platform.loadInitialIndices,
      [1],
      reason: '被取代的旧 setPlaylist 不得再向播放器绑定旧索引',
    );

    await service.player.dispose();
  });

  test('播放队列持久化：重启后恢复歌曲列表、当前索引与当前歌曲且不自动播放', () async {
    final (service, _) = await createServices();
    await service
        .setPlaylist([_song('song_a'), _song('song_b')], index: 1)
        .timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(service.currentSong.value?.hash, 'song_b');

    final raw = GetStorage().read<String>('play_queue');
    expect(raw, isNotNull);
    final decoded = jsonDecode(raw!) as Map<String, dynamic>;
    expect(
      (decoded['songs'] as List).map((e) => (e as Map)['hash']).toList(),
      ['song_a', 'song_b'],
    );
    expect(decoded['currentIndex'], 1);

    // 模拟重启：新建 AudioService 并从本地存储恢复上一条队列
    final restoredService = AudioService();
    await restoredService
        .restoreSavedQueue()
        .timeout(const Duration(seconds: 2));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(
      restoredService.songList.map((s) => s.hash).toList(),
      ['song_a', 'song_b'],
    );
    expect(restoredService.currentIndex.value, 1);
    expect(restoredService.currentSong.value?.hash, 'song_b');
    expect(restoredService.audioState.value, isNot(AudioState.playing));

    await restoredService.player.dispose();
    await service.player.dispose();
  });
}
