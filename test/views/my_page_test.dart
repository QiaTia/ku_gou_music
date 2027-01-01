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
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/search/search_album_info.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/store/user.dart';
import 'package:ku_gou_music/views/my/my.dart';
import 'package:ku_gou_music/views/search/search.dart'
    show showSearchAlbumDialog;

class _FakeUserAdapter implements HttpClientAdapter {
  final List<String> requestedPaths = <String>[];
  int listenCount = 2;
  String nickname = '登录昵称';

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    requestedPaths.add(path);
    Map<String, dynamic> body;

    if (path.contains('/v3/get_my_info')) {
      body = {
        'status': 1,
        'data': {
          'nickname': nickname,
          'pGrade': 7,
          'descri': '测试个性签名内容',
          'gender': 1,
          'duration': 200,
          'follows': 12,
          'fans': 34,
          'friends': 5,
          'visitors': 66,
          'rtime': 1500000000,
        },
      };
    } else if (path.contains('/v1/get_union_vip')) {
      body = {
        'status': 1,
        'data': {
          'busi_vip': [
            {'is_vip': 1},
            {'is_vip': 0},
          ],
        },
      };
    } else if (path.contains('/v7/get_all_list')) {
      body = {
        'status': 1,
        'data': {
          'info': [
            {
              'name': '我的自建歌单',
              'list_create_userid': 888,
              'global_collection_id': 'collection_1_100_0',
              'count': 21,
              'pic': '',
              'create_time': 1,
            },
            {
              'name': '我喜欢',
              'list_create_userid': 888,
              'global_collection_id': 'collection_like_0',
              'count': 99,
              'pic': '',
            },
            {
              'name': '收藏的歌单A',
              'list_create_userid': 999,
              'global_collection_id': 'collection_col_1',
              'list_create_gid': 'collection_3_999_42_0',
              'count': 15,
              'pic': '',
            },
            {
              'name': '收藏的专辑A',
              'list_create_userid': 999,
              'global_collection_id': 'collection_album_1',
              'albumid': 555,
              'count': 12,
              'pic': '',
              'authors': [
                {'name': '专辑歌手甲'},
              ],
            },
          ],
        },
      };
    } else if (path.contains('/v2/get_list')) {
      body = {
        'status': 1,
        'data': {
          'lists': [
            for (var i = 0; i < listenCount; i++)
              {
                'hash': 'like_hash_$i',
                'name': '歌手乙 - 喜欢单曲$i',
                'singername': '歌手乙',
                'duration': 180,
                'image': '',
              },
          ],
        },
      };
    } else if (path.contains('/v4/follow_list')) {
      body = {
        'status': 1,
        'data': {
          'total': 2,
          'lists': [
            {'nickname': '关注歌手A', 'pic': '', 'singerid': 77, 'source': 7},
            {'nickname': '好友小明', 'pic': '', 'singerid': 0, 'source': 1},
          ],
        },
      };
    } else if (path.contains('/api/v3/album/song')) {
      body = {
        'status': 1,
        'data': {
          'total': 2,
          'info': [
            {
              'hash': 'alb_h1',
              'filename': '专辑歌手甲 - 专辑曲目一',
              'duration': 180,
              'audio_id': 9001,
            },
            {
              'hash': 'alb_h2',
              'filename': '专辑歌手甲 - 专辑曲目二',
              'duration': 190,
              'audio_id': 9002,
            },
          ],
        },
      };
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

  late _FakeUserAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_my_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempDir.path,
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('com.ryanheise.just_audio.methods'),
          (call) async => null,
        );
    await GetStorage.init();
  });

  setUp(() async {
    Get.reset();
    userInstance.clearUser();
    await GetStorage().remove('library:listen-section-hidden');

    originalAdapter = req.dio.httpClientAdapter;
    adapter = _FakeUserAdapter();
    req.dio.httpClientAdapter = adapter;

    Get.put(SongCacheService());
    Get.put(AudioService());
    Get.put(MusicController());
  });

  tearDown(() async {
    userInstance.clearUser();
    await GetStorage().remove('library:listen-section-hidden');
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
  });

  void trapOverflows(WidgetTester tester) {
    final messages = <String>[];
    final original = FlutterError.onError;
    FlutterError.onError = (details) {
      messages.add(details.exception.toString());
      original?.call(details);
    };
    addTearDown(() {
      FlutterError.onError = original;
      expect(
        messages.where((m) => m.contains('overflowed')).toList(),
        isEmpty,
        reason: '发现溢出异常: $messages',
      );
    });
  }

  group('MyScreen 我的页面', () {
    testWidgets('未登录显示登录引导且不发起个人数据接口请求', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(const GetMaterialApp(home: MyScreen()));
      await tester.pumpAndSettle();

      expect(find.text('我的'), findsOneWidget);
      expect(find.text('登录后查看我的音乐'), findsOneWidget);
      expect(find.text('立即登录'), findsOneWidget);
      expect(
        adapter.requestedPaths.where((p) => p.contains('/v3/get_my_info')),
        isEmpty,
      );
    });

    testWidgets('资料卡、我喜欢听折叠恢复、五个分类 Tab 切换正常', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      trapOverflows(tester);

      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '登录昵称',
        'pic': '',
      });

      await tester.pumpWidget(const GetMaterialApp(home: MyScreen()));
      await tester.pumpAndSettle();

      expect(find.text('登录昵称'), findsWidgets);
      expect(find.text('测试个性签名内容'), findsOneWidget);
      expect(find.text('VIP 概念版'), findsOneWidget);
      expect(find.text('签到'), findsOneWidget);
      expect(find.text('我喜欢听'), findsOneWidget);
      expect(find.text('我的自建歌单'), findsOneWidget);
      expect(find.text('创建歌单'), findsOneWidget);

      // 收起「我喜欢听」后歌曲隐藏，再次点击可恢复展开（替代旧版不可恢复关闭）
      expect(find.text('喜欢单曲0'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.keyboard_arrow_up_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('喜欢单曲0'), findsNothing);

      await tester.tap(find.byIcon(Icons.keyboard_arrow_down_rounded).first);
      await tester.pumpAndSettle();
      expect(find.text('喜欢单曲0'), findsOneWidget);

      // 切换我收藏的歌单
      await tester.tap(find.text('我收藏的歌单'));
      await tester.pumpAndSettle();
      expect(find.text('收藏的歌单A'), findsOneWidget);

      // 切换我收藏的专辑（作者名作为副标题展示）
      await tester.tap(find.text('我收藏的专辑'));
      await tester.pumpAndSettle();
      expect(find.text('收藏的专辑A'), findsOneWidget);
      expect(find.text('专辑歌手甲'), findsOneWidget);

      // 切换关注的歌手 / 好友
      await tester.tap(find.text('我关注的歌手'));
      await tester.pumpAndSettle();
      expect(find.text('关注歌手A'), findsOneWidget);

      await tester.tap(find.text('我关注的好友'));
      await tester.pumpAndSettle();
      expect(find.text('好友小明'), findsOneWidget);
    });

    testWidgets('手机横屏 844x390：资料区与分类 Tab 正常展示且无溢出', (tester) async {
      tester.view.physicalSize = const Size(844, 390);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      trapOverflows(tester);

      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '登录昵称',
        'pic': '',
      });

      await tester.pumpWidget(const GetMaterialApp(home: MyScreen()));
      await tester.pumpAndSettle();

      expect(find.text('登录昵称'), findsWidgets);
      // 横屏高度有限，先滚动到分类 Tab 区域再切换
      await tester.drag(
        find.byType(CustomScrollView),
        const Offset(0, -420),
      );
      await tester.pumpAndSettle();
      final tabFinder = find.text('我收藏的歌单');
      await tester.ensureVisible(tabFinder);
      await tester.pumpAndSettle();
      await tester.tap(tabFinder);
      await tester.pumpAndSettle();
      expect(find.text('收藏的歌单A'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('收藏的歌单打开详情时优先使用原歌单 list_create_gid', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      trapOverflows(tester);

      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '登录昵称',
        'pic': '',
      });

      await tester.pumpWidget(
        GetMaterialApp(
          home: const MyScreen(),
          getPages: [
            GetPage(
              name: '/playlist/detail',
              page: () => Text('detail:${Get.arguments?['id']}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我收藏的歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收藏的歌单A'));
      await tester.pumpAndSettle();

      expect(find.text('detail:collection_3_999_42_0'), findsOneWidget);
    });

    testWidgets('自建歌单无 list_create_gid 时回退 global_collection_id 打开', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      trapOverflows(tester);

      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '登录昵称',
        'pic': '',
      });

      await tester.pumpWidget(
        GetMaterialApp(
          home: const MyScreen(),
          getPages: [
            GetPage(
              name: '/playlist/detail',
              page: () => Text('detail:${Get.arguments?['id']}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('我的自建歌单'));
      await tester.pumpAndSettle();

      expect(find.text('detail:collection_1_100_0'), findsOneWidget);
    });

    testWidgets('超过 8 首喜欢单曲支持展开更多/收起', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      adapter.listenCount = 12;
      trapOverflows(tester);

      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '登录昵称',
        'pic': '',
      });

      await tester.pumpWidget(const GetMaterialApp(home: MyScreen()));
      await tester.pumpAndSettle();

      // 12 首歌曲存在，但默认只渲染前 8 首
      expect(find.text('展开更多'), findsOneWidget);
      expect(find.textContaining('喜欢单曲'), findsNWidgets(8));

      await tester.tap(find.text('展开更多'));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
      expect(find.text('展开更多'), findsNothing);
      expect(find.textContaining('喜欢单曲'), findsNWidgets(12));
    });

    testWidgets('320/360 窄屏与横屏矮屏深浅色下资料与卡片均无溢出', (tester) async {
      trapOverflows(tester);
      adapter.listenCount = 6;
      userInstance.onLogin({
        'token': 'test-token',
        'userid': 888,
        'nickname': '这是一个长度超长的测试用户昵称用来验证单行省略不溢出',
        'pic': '',
      });

      for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
        for (final size in [
          const Size(320, 780),
          const Size(360, 800),
          const Size(800, 420),
          const Size(1280, 800),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;

          await tester.pumpWidget(
            GetMaterialApp(
              themeMode: themeMode,
              theme: ThemeData.light(useMaterial3: true),
              darkTheme: ThemeData.dark(useMaterial3: true),
              home: const MyScreen(),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: '尺寸 $size 模式 $themeMode 出现异常',
          );
        }
      }
    });

    testWidgets('专辑弹窗点击播放全部会写入本地专辑播放历史', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await PlayHistoryService().clearAll();
      await tester.pumpWidget(
        GetMaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showSearchAlbumDialog(
                    context,
                    const SearchAlbumInfo(
                      albumId: 555,
                      albumName: '测试历史专辑',
                      singer: '专辑歌手甲',
                      songCount: 2,
                    ),
                  ),
                  child: const Text('open-album'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-album'));
      await tester.pumpAndSettle();
      expect(find.text('专辑曲目一'), findsOneWidget);

      await tester.tap(find.text('播放全部'));
      await tester.pump(const Duration(milliseconds: 100));

      final albums = PlayHistoryService().getAlbums();
      expect(albums.length, 1);
      expect(albums.first.id, '555');
      expect(albums.first.name, '测试历史专辑');
      expect(albums.first.singerName, '专辑歌手甲');
      expect(albums.first.songCount, 2);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 10));
    });
  });
}
