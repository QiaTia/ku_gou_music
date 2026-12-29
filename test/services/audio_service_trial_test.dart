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
