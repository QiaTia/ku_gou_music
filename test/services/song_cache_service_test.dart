import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/models/audio_quality.dart';
import 'package:ku_gou_music/models/song_loudness.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late HttpServer server;
  late SongCacheService service;

  setUpAll(() async {
    HttpOverrides.global = null;
    tempDir = await Directory.systemTemp.createTemp('kgm_cache_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      // 返回大于 1KB 的模拟音频数据，满足缓存文件大小校验
      request.response.add(List<int>.filled(4096, 1));
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await server.close(force: true);
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  setUp(() async {
    service = SongCacheService();
    await service.init();
  });

  tearDown(() {
    service.onClose();
  });

  test('缓存写入后按音质精确命中，并持久化响度数据', () async {
    const hash = 'ABCDEF123456';
    final url = 'http://127.0.0.1:${server.port}/song.mp3';
    final loudness = const SongLoudness(volume: -12.6, peak: -0.9, gain: 0);

    final path = await service.cacheFromUrl(
      hash: hash,
      cdnUrl: url,
      quality: AudioQuality.standard,
      songName: '测试歌曲',
      author: '测试歌手',
      actualBitrate: 128000,
      loudness: loudness,
    );
    expect(path, isNotNull);
    expect(File(path!).existsSync(), isTrue);

    // 精确音质命中
    final cached = await service.getCachedEntry(
      hash,
      preferredQuality: AudioQuality.standard,
    );
    expect(cached, isNotNull);
    expect(cached!.actualBitrate, 128000);
    expect(cached.loudness?.volume, -12.6);
    expect(cached.loudness?.normalizationGain, closeTo(0.8511, 0.001));

    // 指定高品音质时不得回退到标准音质缓存（否则音质设置无效）
    final highPath = await service.getLocalFilePath(
      hash,
      preferredQuality: AudioQuality.high,
    );
    expect(highPath, isNull);

    // 未指定音质时取最佳缓存
    final anyPath = await service.getLocalFilePath(hash);
    expect(anyPath, isNotNull);
  });

  test('接口降级时记录请求音质，后续可按偏好命中降级缓存', () async {
    const hash = 'DOWNGRADE123456';
    final url = 'http://127.0.0.1:${server.port}/downgraded.mp3';

    final path = await service.cacheFromUrl(
      hash: hash,
      cdnUrl: url,
      quality: AudioQuality.standard,
      requestedQuality: AudioQuality.high,
      songName: '降级歌曲',
      author: '测试歌手',
      actualBitrate: 128000,
    );
    expect(path, isNotNull);

    // 偏好高品质时命中此前因接口降级保存的标准音质缓存
    final highPath = await service.getLocalFilePath(
      hash,
      preferredQuality: AudioQuality.high,
    );
    expect(highPath, path);

    // 偏好更高音质时仍需重新请求，不直接回退到更低音质缓存
    final hiresPath = await service.getLocalFilePath(
      hash,
      preferredQuality: AudioQuality.hires,
    );
    expect(hiresPath, isNull);
  });
}
