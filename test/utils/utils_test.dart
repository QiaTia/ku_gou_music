import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/utils/utils.dart';

void main() {
  group('parseIntOrNull', () {
    test('解析 int / num / 数字字符串', () {
      expect(parseIntOrNull(12), 12);
      expect(parseIntOrNull(12.9), 12);
      expect(parseIntOrNull(' 42 '), 42);
      expect(parseIntOrNull('42'), 42);
    });

    test('无法解析时返回 null', () {
      expect(parseIntOrNull(null), isNull);
      expect(parseIntOrNull(''), isNull);
      expect(parseIntOrNull('abc'), isNull);
      expect(parseIntOrNull(true), isNull);
      expect(parseIntOrNull(const <String, dynamic>{}), isNull);
    });
  });
}
