import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;
import 'package:ku_gou_music/views/playlist/playlist.dart' show collectSongToLike;

class _FakeLikeAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    Map<String, dynamic> body;
    if (options.path.contains('/v7/get_all_list')) {
      body = {
        'status': 1,
        'data': {
          'info': [
            {
              'name': '自建歌单',
              'listid': 10,
              'list_create_userid': 888,
              'count': 1,
            },
            {
              'name': '我喜欢',
              'listid': '42',
              'list_create_userid': 888,
              'count': 2,
            },
          ],
        },
      };
    } else if (options.path.contains('/add_song')) {
      body = {'status': 1};
    } else {
      body = {'status': 1, 'data': const <String, dynamic>{}};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeLikeAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_like_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    userInstance.clearUser();
    userInstance.onLogin({
      'token': 'test-token',
      'userid': 888,
      'nickname': '登录昵称',
      'pic': '',
    });
    originalAdapter = req.dio.httpClientAdapter;
    adapter = _FakeLikeAdapter();
    req.dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    userInstance.clearUser();
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
  });

  testWidgets('收藏到我喜欢：读取 data.info、匹配中文歌单名并使用 listid', (tester) async {
    final song = SongItemStruct(
      hash: 'hash_like',
      audio_id: 7,
      timelen: 1000,
      mvhash: '',
      origin_name: '歌手 - 喜欢歌',
      privilege: 0,
      author: '歌手',
      is_hq: false,
      name: '喜欢歌',
      is_sq: false,
      cover: '',
    );

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => collectSongToLike(song),
              child: const Text('like'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('like'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final addRequests = adapter.requests
        .where((r) => r.path.contains('/add_song'))
        .toList();
    expect(addRequests, hasLength(1));
    final rawData = addRequests.single.data;
    final data = rawData is String
        ? jsonDecode(rawData) as Map<String, dynamic>
        : rawData as Map;
    expect(data['listid'], 42);

    // 等待 Snackbar 自动关闭，避免残留动画 Ticker
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
