import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/models/song_loudness.dart';

void main() {
  group('SongLoudness', () {
    test('从接口响应解析响度字段', () {
      final loudness = SongLoudness.fromApiBody({
        'volume': -12.6,
        'volume_peak': -0.9,
        'volume_gain': 0,
      });
      expect(loudness, isNotNull);
      expect(loudness!.volume, -12.6);
      expect(loudness.peak, -0.9);
      expect(loudness.gain, 0);
      expect(loudness.hasData, isTrue);
    });

    test('无响度字段时返回 null', () {
      expect(SongLoudness.fromApiBody(null), isNull);
      expect(SongLoudness.fromApiBody({'url': []}), isNull);
    });

    test('按 -14 LUFS 目标计算归一化增益', () {
      // 10^((-14 - (-12.6)) / 20) ≈ 0.851
      final loudness = SongLoudness(volume: -12.6, peak: -0.9, gain: 0);
      expect(loudness.normalizationGain, closeTo(0.8511, 0.001));
    });

    test('峰值（dBFS）超过 0.95 线性上限时按峰值限制增益', () {
      // 峰值 0.5dB → 线性 1.059；目标增益 10^((-14+13.1)/20)≈0.901
      // 0.901 * 1.059 > 0.95 → 限制为 0.95 / 1.059 ≈ 0.897
      final loudness = SongLoudness(volume: -13.1, peak: 0.5, gain: 0);
      expect(loudness.normalizationGain, closeTo(0.95 / 1.05925, 0.002));
    });

    test('无有效数据时增益为 1', () {
      expect(const SongLoudness().normalizationGain, 1.0);
      expect(
        const SongLoudness(volume: 0, peak: 0, gain: 0).normalizationGain,
        1.0,
      );
    });
  });
}
