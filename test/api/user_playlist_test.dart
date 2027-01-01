import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/api/user/user.dart';

void main() {
  group('parseUserPlaylistItems', () {
    test('读取 data.info 并过滤非 Map 元素', () {
      final items = parseUserPlaylistItems({
        'status': 1,
        'data': {
          'info': [
            {'name': '我喜欢', 'listid': 11},
            'invalid',
            {'name': '收藏的歌单', 'listid': '22'},
          ],
        },
      });
      expect(items, hasLength(2));
      expect(items.first['name'], '我喜欢');
      expect(items.last['listid'], '22');
    });

    test('info 为空列表时回退旧字段 data.list', () {
      final items = parseUserPlaylistItems({
        'data': {
          'info': const [],
          'list': [
            {'name': '旧接口歌单', 'listid': 33},
          ],
        },
      });
      expect(items, hasLength(1));
      expect(items.first['name'], '旧接口歌单');
    });

    test('仅提供 data.list 时兼容读取', () {
      final items = parseUserPlaylistItems({
        'data': {
          'list': [
            {'name': '旧接口歌单', 'listid': 33},
          ],
        },
      });
      expect(items.single['listid'], 33);
    });

    test('异常响应体返回空列表', () {
      expect(parseUserPlaylistItems(null), isEmpty);
      expect(parseUserPlaylistItems({'status': 0}), isEmpty);
      expect(parseUserPlaylistItems({'data': 'oops'}), isEmpty);
      expect(parseUserPlaylistItems({'data': {'info': 'oops'}}), isEmpty);
    });
  });
}
