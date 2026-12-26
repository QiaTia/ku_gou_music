import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/config/util.dart';

void main() {
  group('cryptoMd5', () {
    test('字符串 MD5', () {
      expect(cryptoMd5('hello'), '5d41402abc4b2a76b9719d911017c592');
    });

    test('空字符串 MD5', () {
      expect(cryptoMd5(''), 'd41d8cd98f00b204e9800998ecf8427e');
    });

    test('中文 MD5', () {
      final result = cryptoMd5('周杰伦');
      expect(result.length, 32);
      expect(result, isNot(''));
    });

    test('Map 类型自动 JSON 编码后 MD5', () {
      final result = cryptoMd5({'key': 'value'});
      expect(result.length, 32);
    });

    test('List 类型自动 JSON 编码后 MD5', () {
      final result = cryptoMd5([1, 2, 3]);
      expect(result.length, 32);
    });

    test('相同输入产生相同输出', () {
      expect(cryptoMd5('test'), cryptoMd5('test'));
    });

    test('不同输入产生不同输出', () {
      expect(cryptoMd5('abc'), isNot(cryptoMd5('def')));
    });
  });

  group('cryptoSha1', () {
    test('字符串 SHA1', () {
      expect(cryptoSha1('hello'), 'aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d');
    });

    test('空字符串 SHA1', () {
      expect(cryptoSha1(''), 'da39a3ee5e6b4b0d3255bfef95601890afd80709');
    });

    test('相同输入产生相同输出', () {
      expect(cryptoSha1('test'), cryptoSha1('test'));
    });
  });

  group('randomString', () {
    test('默认长度为 16', () {
      expect(randomString().length, 16);
    });

    test('指定长度', () {
      expect(randomString(8).length, 8);
      expect(randomString(32).length, 32);
    });

    test('只包含数字和大写字母', () {
      final result = randomString(100);
      expect(result, matches(r'^[0-9A-Z]+$'));
    });

    test('两次生成结果不同', () {
      expect(randomString(), isNot(randomString()));
    });
  });

  group('randomNumber', () {
    test('默认长度为 16', () {
      expect(randomNumber().length, 16);
    });

    test('指定长度', () {
      expect(randomNumber(8).length, 8);
    });

    test('只包含数字', () {
      final result = randomNumber(100);
      expect(result, matches(r'^[0-9]+$'));
    });
  });

  group('parseCookieString', () {
    test('移除 Domain 属性', () {
      final result = parseCookieString('token=abc; Domain=.kugou.com; path=/');
      expect(result.contains('Domain'), false);
      expect(result.contains('path'), false);
      expect(result.contains('token=abc'), true);
    });

    test('移除 HttpOnly', () {
      final result = parseCookieString('token=abc;HttpOnly');
      expect(result, 'token=abc');
    });

    test('移除 expires 属性', () {
      final result = parseCookieString(
          'token=abc; expires=Thu, 01 Jan 2099 00:00:00 GMT; path=/');
      expect(result.contains('expires'), false);
      expect(result.contains('token=abc'), true);
    });

    test('空字符串返回空', () {
      expect(parseCookieString(''), '');
    });
  });

  group('cookieToJson', () {
    test('正常解析', () {
      final result = cookieToJson('token=abc123; userid=456');
      expect(result['token'], 'abc123');
      expect(result['userid'], '456');
    });

    test('空字符串返回空 Map', () {
      expect(cookieToJson(''), {});
    });

    test('null 返回空 Map', () {
      expect(cookieToJson(null), {});
    });

    test('单个键值对', () {
      final result = cookieToJson('key=value');
      expect(result['key'], 'value');
      expect(result.length, 1);
    });

    test('忽略无等号的项', () {
      final result = cookieToJson('key=value; invalid');
      expect(result['key'], 'value');
      expect(result.length, 1);
    });
  });

  group('getGuid', () {
    test('格式正确 (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx)', () {
      final guid = getGuid();
      expect(guid.length, 36);
      expect(guid[8], '-');
      expect(guid[13], '-');
      expect(guid[18], '-');
      expect(guid[23], '-');
    });

    test('两次生成不同', () {
      expect(getGuid(), isNot(getGuid()));
    });
  });

  group('calculateMid', () {
    test('返回非空字符串', () {
      final mid = calculateMid('test_input');
      expect(mid.isNotEmpty, true);
    });

    test('相同输入产生相同输出', () {
      expect(calculateMid('hello'), calculateMid('hello'));
    });

    test('不同输入产生不同输出', () {
      expect(calculateMid('a'), isNot(calculateMid('b')));
    });

    test('返回纯数字字符串', () {
      final mid = calculateMid('test');
      expect(mid, matches(r'^[0-9]+$'));
    });
  });

  group('AES 加密/解密', () {
    test('指定 key 和 iv 时加密返回十六进制字符串', () {
      final key = '1234567890abcdef';
      final iv = 'abcdef1234567890';
      final result = cryptoAesEncrypt('hello world', key: key, iv: iv);
      expect(result, isA<String>());
      expect((result as String).length, greaterThan(0));
    });

    test('指定 key 和 iv 时加密后可正确解密', () {
      final key = '1234567890abcdef';
      final iv = 'abcdef1234567890';
      final encrypted = cryptoAesEncrypt('hello world', key: key, iv: iv);
      final decrypted = cryptoAesDecrypt(encrypted as String, key, iv);
      expect(decrypted, 'hello world');
    });

    test('不指定 key 时返回 Map 包含 str 和 key', () {
      final result = cryptoAesEncrypt('test data');
      expect(result.containsKey('str'), true);
      expect(result.containsKey('key'), true);
      expect(result['str'].length, greaterThan(0));
      expect(result['key'].length, 16);
    });

    test('JSON 数据加密解密 round-trip', () {
      final key = '1234567890abcdef';
      final iv = 'abcdef1234567890';
      final data = {'name': '周杰伦', 'song': '晴天'};
      final encrypted = cryptoAesEncrypt(data, key: key, iv: iv);
      final decrypted = cryptoAesDecrypt(encrypted as String, key, iv);
      expect(decrypted, isA<Map>());
      expect(decrypted['name'], '周杰伦');
      expect(decrypted['song'], '晴天');
    });

    test('不指定 iv 时使用 key 的 MD5 派生', () {
      final encrypted =
          cryptoAesEncrypt('test', key: 'mykey12345678901') as Map;
      final decrypted = cryptoAesDecrypt(
        encrypted['str'] as String,
        'mykey12345678901',
      );
      expect(decrypted, 'test');
    });
  });

  group('播放列表 AES 加密/解密', () {
    test('加密返回包含 key 和 str 的 Map', () {
      final result = playlistAesEncrypt({'data': 'test'});
      expect(result.containsKey('key'), true);
      expect(result.containsKey('str'), true);
      expect(result['key']!.length, 6);
    });

    test('加密后可正确解密', () {
      final data = {'songs': [1, 2, 3], 'name': '我的歌单'};
      final encrypted = playlistAesEncrypt(data);
      final decrypted = playlistAesDecrypt(encrypted);
      expect(decrypted, isA<Map>());
      expect(decrypted['name'], '我的歌单');
    });

    test('字符串数据加密解密', () {
      final encrypted = playlistAesEncrypt('hello playlist');
      final decrypted = playlistAesDecrypt(encrypted);
      expect(decrypted, 'hello playlist');
    });
  });

  group('RSA 加密', () {
    test('cryptoRSAEncrypt 返回十六进制字符串', () {
      final result = cryptoRSAEncrypt('short data');
      expect(result, isA<String>());
      expect(result, matches(r'^[0-9a-f]+$'));
    });

    test('cryptoRSAEncrypt 相同输入产生相同输出', () {
      final a = cryptoRSAEncrypt('test');
      final b = cryptoRSAEncrypt('test');
      expect(a, b);
    });

    test('数据超过密钥长度时抛出异常', () {
      final longData = 'x' * 200;
      expect(() => cryptoRSAEncrypt(longData), throwsA(isA<ArgumentError>()));
    });

    test('rsaEncrypt2 (PKCS1) 返回十六进制字符串', () {
      final result = rsaEncrypt2('test data');
      expect(result, isA<String>());
      expect(result, matches(r'^[0-9a-f]+$'));
    });
  });

  group('KRC 歌词解码', () {
    test('空数据返回空字符串', () {
      expect(decodeLyrics(Uint8List(0)), '');
      expect(decodeLyrics(Uint8List(3)), '');
    });

    test('null 安全处理', () {
      expect(decodeLyrics(null), '');
    });

    test('Base64 字符串输入', () {
      final bytes = Uint8List.fromList([0, 0, 0, 0, 64, 71, 97, 119]);
      final base64Str = base64Encode(bytes);
      final result = decodeLyrics(base64Str);
      expect(result, isA<String>());
    });

    test('List<int> 输入', () {
      final bytes = [0, 0, 0, 0, 64, 71, 97, 119];
      final result = decodeLyrics(bytes);
      expect(result, isA<String>());
    });
  });
}
