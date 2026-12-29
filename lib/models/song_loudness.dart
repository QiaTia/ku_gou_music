import 'dart:math' as math;

/// 歌曲响度信息（来自 getMusicUrls 响应顶层字段）
///
/// 酷狗 `/v5/url` 响应示例：
/// `volume: -12.6`（综合响度，LUFS）、`volume_peak: -0.9`（峰值，dBFS）、
/// `volume_gain: 0`（建议增益，dB）。
class SongLoudness {
  /// 综合响度（LUFS），例如 -12.6
  final double? volume;

  /// 峰值（dBFS），例如 -0.9 或 1.3（可能大于 0，表示真峰值超过 0 dBFS）
  final double? peak;

  /// 接口建议增益（dB）
  final double? gain;

  const SongLoudness({this.volume, this.peak, this.gain});

  bool get hasData => volume != null || gain != null;

  /// 从接口响应体解析响度信息，无有效字段时返回 null
  static SongLoudness? fromApiBody(Map<String, dynamic>? body) {
    if (body == null) return null;
    final volume = _toDouble(body['volume']);
    final peak = _toDouble(body['volume_peak']);
    final gain = _toDouble(body['volume_gain']);
    if (volume == null && peak == null && gain == null) return null;
    return SongLoudness(volume: volume, peak: peak, gain: gain);
  }

  static double? _toDouble(Object? raw) {
    if (raw is num) return raw.toDouble();
    if (raw is String) return double.tryParse(raw);
    return null;
  }

  /// 归一化增益系数（线性），目标响度 -14 LUFS，峰值限制 0.95 防削波
  ///
  /// 1. 按目标响度与歌曲综合响度计算增益：10^((-14 - volume) / 20)
  /// 2. 叠加接口建议增益 volume_gain（dB）
  /// 3. 若应用增益后峰值超过 0.95，则按峰值反推上限
  double get normalizationGain {
    if (!hasData) return 1.0;
    final volumeLufs = volume ?? 0.0;
    final volumeGain = gain ?? 0.0;
    // 无有效响度数据时不做调整
    if (volumeLufs == 0.0 && volumeGain == 0.0) return 1.0;

    const targetLoudness = -14.0;
    const maxPeakLinear = 0.95;
    var factor = 1.0;
    if (volumeLufs != 0.0) {
      factor *= math.pow(10, (targetLoudness - volumeLufs) / 20).toDouble();
    }
    if (volumeGain != 0.0) {
      factor *= math.pow(10, volumeGain / 20).toDouble();
    }
    // volume_peak 为 dBFS，需先换算为线性峰值再限制削波
    final peakDb = peak;
    if (peakDb != null) {
      final peakLinear = math.pow(10, peakDb / 20).toDouble();
      if (peakLinear > 0 && peakLinear * factor > maxPeakLinear) {
        factor = maxPeakLinear / peakLinear;
      }
    }
    return factor.clamp(0.01, 4.0);
  }

  Map<String, dynamic> toJson() => {
        'volume': volume,
        'volume_peak': peak,
        'volume_gain': gain,
      };
}
