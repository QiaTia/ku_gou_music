import 'dart:convert';

/// KRC 歌词解析结果（转换为标准 LRC 文本，供播放页/状态栏/桌面歌词复用）
class KrcLyricsResult {
  final String mainLrc;
  final String? translationLrc;
  final String? romanizationLrc;

  const KrcLyricsResult({
    required this.mainLrc,
    this.translationLrc,
    this.romanizationLrc,
  });
}

/// 解析酷狗 KRC 歌词文本。
///
/// KRC 行格式：`[start,duration]<offset,duration,0>字<...>...`，
/// `[language:base64]` 中保存 JSON：`content` 为多语言歌词段，
/// `type == 1` 为翻译歌词、`type == 0` 为音译歌词（每行与主歌词按行号对应）。
KrcLyricsResult? parseKrcLyrics(String krcText) {
  if (krcText.trim().isEmpty) return null;
  final lines = krcText.split(RegExp(r'\r?\n'));

  List<List<String>>? translationLines;
  List<List<String>>? romanizationLines;
  for (final rawLine in lines) {
    final trimmed = rawLine.trim();
    if (!trimmed.startsWith('[language:')) continue;
    final match = RegExp(r'^\[language:(.*)\]$').firstMatch(trimmed);
    if (match == null) continue;
    final data = _decodeLanguageData(match.group(1) ?? '');
    if (data == null) break;
    final sections = (data['content'] as List?) ?? const [];
    for (final section in sections) {
      if (section is! Map) continue;
      final lyricContent = section['lyricContent'];
      if (lyricContent is! List) continue;
      final normalized = <List<String>>[];
      for (final line in lyricContent) {
        if (line is List) {
          normalized.add(line.map((e) => e?.toString() ?? '').toList());
        } else {
          normalized.add([line?.toString() ?? '']);
        }
      }
      if (section['type'] == 1 && translationLines == null) {
        translationLines = normalized;
      } else if (section['type'] == 0 && romanizationLines == null) {
        romanizationLines = normalized;
      }
    }
    break;
  }

  final lineRegExp = RegExp(r'^\[(\d+),(\d+)\](.*)$');
  final tagRegExp = RegExp(r'<[^>]*>');
  final mainBuf = StringBuffer();
  final transBuf = StringBuffer();
  final romanBuf = StringBuffer();
  var mainCount = 0;
  var transCount = 0;
  var romanCount = 0;
  var lineIndex = 0;

  for (final rawLine in lines) {
    final match = lineRegExp.firstMatch(rawLine.trim());
    if (match == null) continue;
    final startMs = int.tryParse(match.group(1) ?? '') ?? 0;
    final content = match.group(3) ?? '';
    final mainText = content.replaceAll(tagRegExp, '').trim();
    final index = lineIndex++;
    if (mainText.isEmpty) continue;

    var transText = '';
    if (translationLines != null && index < translationLines.length) {
      transText = translationLines[index].join('').trim();
    }
    var romanText = '';
    if (romanizationLines != null && index < romanizationLines.length) {
      romanText = romanizationLines[index].join('').trim();
    }

    final stamp = _formatLrcTime(startMs);
    mainBuf.writeln('$stamp$mainText');
    mainCount++;
    if (transText.isNotEmpty && transText != mainText) {
      transBuf.writeln('$stamp$transText');
      transCount++;
    }
    if (romanText.isNotEmpty && romanText != mainText) {
      romanBuf.writeln('$stamp$romanText');
      romanCount++;
    }
  }

  if (mainCount == 0) return null;
  return KrcLyricsResult(
    mainLrc: mainBuf.toString().trimRight(),
    translationLrc: transCount > 0 ? transBuf.toString().trimRight() : null,
    romanizationLrc: romanCount > 0 ? romanBuf.toString().trimRight() : null,
  );
}

Map<String, dynamic>? _decodeLanguageData(String code) {
  try {
    final cleaned = code.replaceAll(RegExp(r'[^A-Za-z0-9+/=]'), '');
    final padded = cleaned.padRight(
      cleaned.length + (4 - cleaned.length % 4) % 4,
      '=',
    );
    final text = utf8.decode(base64Decode(padded));
    final decoded = jsonDecode(text);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  } catch (_) {
    // 忽略损坏的翻译数据
  }
  return null;
}

String _formatLrcTime(int ms) {
  final total = ms < 0 ? 0 : ms;
  final minutes = total ~/ 60000;
  final seconds = (total % 60000) ~/ 1000;
  final millis = total % 1000;
  return '[${minutes.toString().padLeft(2, '0')}:'
      '${seconds.toString().padLeft(2, '0')}.'
      '${millis.toString().padLeft(3, '0')}]';
}
