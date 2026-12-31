import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/models/audio_quality.dart';
import 'package:ku_gou_music/services/audio_service.dart';

void main() {
  group('AudioService.isTrialResponse', () {
    test('请求完整版并拿到地址时不是试听', () {
      expect(
        AudioService.isTrialResponse(
          {'url': ['http://example.com/full.mp3']},
          requestedFreePart: 0,
        ),
        isFalse,
      );
    });

    test('免费歌曲 freePart=1 返回完整音频（is_full_audio=1）不是试听', () {
      expect(
        AudioService.isTrialResponse(
          {
            'is_full_audio': 1,
            'timeLength': 316,
            'hash_offset': {'start_ms': 0, 'end_ms': 0},
          },
          requestedFreePart: 1,
        ),
        isFalse,
      );
    });

    test('VIP 歌曲回退 freePart=1 返回片段时判定为试听', () {
      expect(
        AudioService.isTrialResponse(
          {
            'timeLength': 324,
            'hash_offset': {'start_ms': 0, 'end_ms': 60000},
          },
          requestedFreePart: 1,
        ),
        isTrue,
      );
    });

    test('freePart=1 且无完整音频标记时保守判定为试听', () {
      expect(
        AudioService.isTrialResponse(
          {'url': ['http://example.com/part.mp3']},
          requestedFreePart: 1,
        ),
        isTrue,
      );
    });
  });

  group('AudioService.qualityFallbackChain', () {
    test('从所选音质逐级降级到标准音质', () {
      expect(AudioService.qualityFallbackChain('128'), ['128']);
      expect(AudioService.qualityFallbackChain('320'), ['320', '128']);
      expect(AudioService.qualityFallbackChain('flac'), ['flac', '320', '128']);
      expect(
        AudioService.qualityFallbackChain('high'),
        ['high', 'flac', '320', '128'],
      );
      expect(
        AudioService.qualityFallbackChain('viper_atmos'),
        ['viper_atmos', 'high', 'flac', '320', '128'],
      );
      expect(AudioService.qualityFallbackChain('unknown'), ['128']);
    });

    test('试听回退只尝试所选音质与标准音质，限制请求数', () {
      expect(AudioService.trialFallbackChain('128'), ['128']);
      expect(AudioService.trialFallbackChain('320'), ['320', '128']);
      expect(AudioService.trialFallbackChain('high'), ['high', '128']);
      expect(
        AudioService.trialFallbackChain('viper_tape'),
        ['viper_tape', '128'],
      );
      expect(AudioService.trialFallbackChain('unknown'), ['128']);
    });
  });

  group('AudioQuality.fromApiBitrate', () {
    test('按接口 bitRate（bps）推断实际音质', () {
      expect(AudioQuality.fromApiBitrate(128000), AudioQuality.standard);
      expect(AudioQuality.fromApiBitrate(320000), AudioQuality.high);
      expect(AudioQuality.fromApiBitrate(999000), AudioQuality.flac);
      expect(AudioQuality.fromApiBitrate(2304000), AudioQuality.hires);
      expect(AudioQuality.fromApiBitrate(0), isNull);
    });
  });
}
