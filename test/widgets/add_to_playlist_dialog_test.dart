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
import 'package:ku_gou_music/widgets/add_to_playlist_dialog.dart';

class _FakePlaylistAdapter implements HttpClientAdapter {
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
              'name': '我创建的歌单',
              'listid': 11,
              'list_create_userid': 888,
              'count': 3,
              'pic': '',
            },
            {
              'name': '别人收藏的歌单',
              'listid': 22,
              'list_create_userid': 999,
              'count': 5,
              'pic': '',
            },
            {
              'name': '旧接口无归属字段',
              'listid': 33,
              'count': 2,
              'pic': '',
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

  late _FakePlaylistAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_dialog_test_');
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
    adapter = _FakePlaylistAdapter();
    req.dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    userInstance.clearUser();
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
  });

  testWidgets('弹窗解析 data.info、只展示自建歌单并使用 listid 添加', (tester) async {
    final song = SongItemStruct(
      hash: 'hash_1',
      audio_id: 1,
      timelen: 1000,
      mvhash: '',
      origin_name: '歌手 - 测试歌曲',
      privilege: 0,
      author: '歌手',
      is_hq: false,
      name: '测试歌曲',
      is_sq: false,
      cover: '',
    );

    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAddToPlaylistDialog(context, song),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('我创建的歌单'), findsOneWidget);
    expect(find.text('别人收藏的歌单'), findsNothing);
    expect(find.text('旧接口无归属字段'), findsOneWidget);
    expect(find.text('3首'), findsOneWidget);

    await tester.tap(find.text('我创建的歌单'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    final addRequests = adapter.requests
        .where((r) => r.path.contains('/add_song'))
        .toList();
    expect(addRequests, hasLength(1));
    // 请求拦截层会把 data 编码成 JSON 字符串再交给 Dio
    final rawData = addRequests.single.data;
    final data = rawData is String
        ? jsonDecode(rawData) as Map<String, dynamic>
        : rawData as Map;
    expect(data['listid'], 11);

    // 等待添加成功 Snackbar 自动消失，避免测试结束时残留动画 Ticker
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
