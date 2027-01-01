import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/api/search/search.dart' as search_api;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/models/search/search_complex_response.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/utils/utils.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart'
    show SongItemStruct;
import 'package:ku_gou_music/views/search/search.controller.dart'
    as search_ctrl;
import 'package:ku_gou_music/views/search/search.dart';

/// 避免单测触发真实 just_audio 平台通道与网络请求
class _FakeAudioService extends AudioService {
  final List<SongItemStruct> played = [];
  final List<SongItemStruct> nextList = [];
  final List<SongItemStruct> queued = [];

  @override
  Future<bool> addAndPlay(SongItemStruct song) async {
    played.add(song);
    currentSong.value = song;
    return true;
  }

  @override
  Future<void> setPlaylist(List<SongItemStruct> songs, {int index = 0}) async {
    songList.assignAll(songs);
    if (songs.isNotEmpty) currentSong.value = songs[index];
  }

  @override
  Future<bool> playSongAtIndex(int index) async {
    if (index < 0 || index >= songList.length) return false;
    currentSong.value = songList[index];
    return true;
  }

  @override
  Future<void> insertNext(SongItemStruct song) async {
    nextList.add(song);
  }

  @override
  Future<void> addToQueue(SongItemStruct song) async {
    queued.add(song);
  }

  @override
  Future<void> play() async {}
}

/// 模拟 Web 端五个分类接口的 HttpClientAdapter
class _FakeSearchAdapter implements HttpClientAdapter {
  final Map<String, List<String>> requestedKeywords = {};
  final Map<String, List<int>> requestedPages = {};
  bool failSpecial = false;
  bool failAll = false;
  bool failAlbumSongs = false;
  bool richMode = false;
  int songTotal = 1;
  Completer<void>? slowGate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    if (path.contains('/api/v3/album/song')) {
      if (failAlbumSongs) {
        return _jsonResponse({'status': 0});
      }
      return _jsonResponse({
        'status': 1,
        'data': {
          'total': 2,
          'info': [
            {
              'hash': 'album_h1',
              'filename': '周杰伦 - 魔杰座曲目1',
              'duration': 240,
              'audio_id': 9001,
              'mvhash': 'mv_album_1',
              'sqhash': 'sq1',
              '320hash': 'hq1',
              'privilege': 0,
              'trans_param': {
                'union_cover':
                    'http://imge.kugou.com/stdmusic/{size}/cover.jpg',
              },
            },
            {
              'hash': 'album_h2',
              'filename': '周杰伦 - 魔杰座曲目2',
              'duration': 210,
              'audio_id': 9002,
            },
          ],
        },
      });
    }

    String? type;
    for (final t in ['song', 'special', 'album', 'mv', 'author']) {
      if (path.contains('/search/$t')) {
        type = t;
        break;
      }
    }
    final keyword = options.queryParameters['keyword']?.toString() ?? '';
    final page = int.tryParse('${options.queryParameters['page'] ?? 1}') ?? 1;
    if (type != null) {
      requestedKeywords.putIfAbsent(type, () => []).add(keyword);
      requestedPages.putIfAbsent(type, () => []).add(page);
      if (keyword == '慢词' && slowGate != null) {
        await slowGate!.future;
      }
    }

    if (failAll || (failSpecial && type == 'special')) {
      return _jsonResponse({'status': 0, 'error_code': 20006, 'msg': 'err'});
    }

    switch (type) {
      case 'song':
        if (richMode) {
          return _jsonResponse({
            'status': 1,
            'data': {
              'total': 2,
              'lists': [
                {
                  'ID': 1001,
                  'SongName': '<em>晴天</em>',
                  'SingerName': '周杰伦',
                  'FileHash': 'hash_qingtian',
                  'Duration': 269,
                  'AlbumName': '叶惠美',
                  'SQFileHash': 'sq_qt',
                  'MvHash': 'mv_qt_hash',
                  'Image': 'http://imge.kugou.com/stdmusic/{size}/a.jpg',
                },
                {
                  'ID': 1002,
                  'SongName': '稻香',
                  'SingerName': '周杰伦',
                  'FileHash': 'hash_daoxiang',
                  'Duration': 223,
                  'AlbumName': '魔杰座',
                },
              ],
            },
          });
        }
        final total = songTotal;
        final start = (page - 1) * 30;
        final count = total - start < 30 ? (total - start) : 30;
        final items = [
          for (var i = 0; i < count; i++)
            {
              'ID': total == 1 && page == 1 ? 1001 : start + i + 1,
              'SongName': total == 1 && page == 1
                  ? '$keyword同名曲'
                  : '$keyword曲${start + i}',
              'SingerName': '周杰伦',
              'FileHash': total == 1 && page == 1
                  ? 'hash_${keyword}_song'
                  : 'hash_${keyword}_${start + i}',
              'Duration': 269,
              'Image': '',
            },
        ];
        return _jsonResponse({
          'status': 1,
          'data': {'total': total, 'lists': items},
        });
      case 'special':
        return _jsonResponse({
          'status': 1,
          'data': {
            'total': 1,
            'lists': [
              {
                'specialid': 2001,
                'specialname': '$keyword精选歌单',
                'img': '',
                'intro': '精选介绍',
                'song_count': 18,
                'play_count': 12345,
                'nickname': '歌单达人',
                'gid': 'collection_3_2001_1_0',
                // Web 接口真实返回中 abtags / theme 为数组
                'abtags': ['流行', '经典'],
                'theme': ['青春'],
              },
            ],
          },
        });
      case 'album':
        return _jsonResponse({
          'status': 1,
          'data': {
            'total': 1,
            'lists': [
              {
                'albumid': 3001,
                'albumname': richMode ? '范特西' : '$keyword专辑',
                'singer': '周杰伦',
                'img': 'http://imge.kugou.com/stdmusic/240/cover.jpg',
                'songcount': 10,
                'publish_time': '2001-09-14',
              },
            ],
          },
        });
      case 'mv':
        return _jsonResponse({
          'status': 1,
          'data': {
            'total': 1,
            'lists': [
              {
                'MvID': 4001,
                'MvName': '$keyword MV',
                'Pic': 'mv_pic.jpg',
                'MvHash': richMode ? 'mv_hash_4001' : '',
                'SingerName': '周杰伦',
                'Duration': 240,
                'MvHashMark': '1080P',
              },
            ],
          },
        });
      case 'author':
        if (richMode) {
          return _jsonResponse({
            'status': 1,
            'data': {
              'total': 3,
              'lists': [
                {
                  'AuthorId': 5002,
                  'AuthorName': '周杰伦后援会',
                  'IsReal': 0,
                  'Avatar': '',
                  'AudioCount': 3,
                },
                {
                  'AuthorId': 5003,
                  'AuthorName': '杰威尔电台',
                  'IsReal': 0,
                  'Avatar': '',
                },
                {
                  'AuthorId': 3520,
                  'AuthorName': '<em>周杰伦</em>',
                  'IsReal': 1,
                  'Avatar':
                      'http://singerimg.kugou.com/uploadpic/softhead/400/a.jpg',
                  'AudioCount': 300,
                },
              ],
            },
          });
        }
        return _jsonResponse({
          'status': 1,
          'data': {
            'total': 1,
            'lists': [
              {'AuthorId': 5001, 'AuthorName': '<em>周</em>杰伦', 'Avatar': ''},
            ],
          },
        });
    }

    return _jsonResponse({});
  }

  static ResponseBody _jsonResponse(Map<String, dynamic> body) {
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

SearchComplexGroup _groupOf(SearchComplexResponse res, String type) {
  return res.lists.firstWhere((g) => g.type == type);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeSearchAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_search_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    await GetStorage.init();
  });

  late _FakeAudioService fakeAudio;

  setUp(() {
    Get.reset();
    GetStorage().remove('search_page_history');
    originalAdapter = req.dio.httpClientAdapter;
    adapter = _FakeSearchAdapter();
    req.dio.httpClientAdapter = adapter;

    Get.put(SongCacheService());
    fakeAudio = _FakeAudioService();
    Get.put<AudioService>(fakeAudio);
    Get.put(MusicController());
  });

  tearDown(() async {
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('searchComplex 聚合 Web 各分类结果并兼容歌单数组字段', () async {
    final result = await search_api.searchComplex('周');
    final songGroup = _groupOf(result, 'song');
    final collectGroup = _groupOf(result, 'collect');
    final authorGroup = _groupOf(result, 'author');

    expect(songGroup.songList, hasLength(1));
    expect(songGroup.songList.first.displaySongName, '周同名曲');
    expect(collectGroup.collectList, hasLength(1));
    expect(collectGroup.collectList.first.playCount, '12345');
    expect(collectGroup.collectList.first.songCount, 18);
    expect(collectGroup.collectList.first.gid, 'collection_3_2001_1_0');
    expect(authorGroup.authorList.first.displayAuthorName, '周杰伦');
    expect(adapter.requestedKeywords['song'], ['周']);
    expect(adapter.requestedKeywords['special'], ['周']);
  });

  test('searchComplex 个别分类失败不影响其他分组，全部失败才抛异常', () async {
    adapter.failSpecial = true;
    final partial = await search_api.searchComplex('周');
    expect(_groupOf(partial, 'song').songList, hasLength(1));
    expect(_groupOf(partial, 'collect').lists, isEmpty);

    adapter.failAll = true;
    expect(() => search_api.searchComplex('周'), throwsA(anything));
  });

  test('SearchController 连续搜索时旧慢响应不会覆盖新关键词结果', () async {
    final controller = search_ctrl.SearchController();
    adapter.slowGate = Completer<void>();

    final slowFuture = controller.search('慢词');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final fastFuture = controller.search('快词');
    await fastFuture;

    adapter.slowGate!.complete();
    await slowFuture;

    expect(controller.keyword.value, '快词');
    expect(controller.complexResult.value, isNotNull);
    expect(
      _groupOf(controller.complexResult.value!, 'song').songList.first.songName,
      '快词同名曲',
    );
    expect(controller.isFailed.value, isFalse);
  });

  test('SearchController 全部接口失败时置 isFailed', () async {
    adapter.failAll = true;
    final controller = search_ctrl.SearchController();
    await controller.search('周');
    expect(controller.isFailed.value, isTrue);
    expect(controller.isLoading.value, isFalse);
  });

  Future<LocalRouterController> pumpSearchApp(
    WidgetTester tester, {
    String initialRoute = '/home',
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = Get.put(
      LocalRouterController(
        initialRoute: initialRoute,
        routes: {'/home': (_) => const Scaffold(body: Text('home-page'))},
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        theme: theme,
        home: const Scaffold(body: LocalRouter()),
        routes: {
          '/search': (context) {
            final args =
                ModalRoute.of(context)?.settings.arguments
                    as Map<String, dynamic>?;
            return SearchPage(
              initialKeyword: args?['initialKeyword'] as String?,
            );
          },
        },
        getPages: [
          GetPage(
            name: '/player',
            page: () => const Scaffold(body: SizedBox()),
          ),
          GetPage(
            name: '/mv',
            page: () => const Scaffold(body: Text('mv-page')),
          ),
          GetPage(
            name: '/artist/detail',
            page: () => const Scaffold(body: Text('artist-page')),
          ),
          GetPage(
            name: '/playlist/detail',
            page: () => const Scaffold(body: Text('playlist-page')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('进入搜索页只发起一轮请求并展示综合结果，不再显示搜索失败', (tester) async {
    final router = await pumpSearchApp(tester);
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    expect(find.text('搜索失败'), findsNothing);
    expect(find.text('搜尋失敗'), findsNothing);
    expect(find.text('周杰伦'), findsWidgets);
    expect(find.text('周同名曲'), findsWidgets);
    expect(find.textContaining('<em>'), findsNothing);
    expect(find.text('周精选歌单'), findsOneWidget);
    // 综合 Tab 只发起一轮 5 个分类请求
    expect(adapter.requestedKeywords['song'], ['周']);
    expect(adapter.requestedKeywords['special'], ['周']);
    expect(adapter.requestedKeywords['author'], ['周']);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('已在搜索页时再次提交新关键词能触发新搜索并展示新结果', (tester) async {
    await pumpSearchApp(tester);
    final router = Get.find<LocalRouterController>();

    // 第一次搜索（模拟全部失败）
    adapter.failAll = true;
    router.navigateTo('/search', {'initialKeyword': '不存在的词'});
    await tester.pumpAndSettle();
    expect(find.text('搜索失败'), findsOneWidget);
    expect(find.byType(Scrollable), findsWidgets); // Tab 栏保持可切换

    // 在搜索页顶栏输入新关键词并回车
    adapter.failAll = false;
    final textField = find.byType(TextField).last;
    await tester.enterText(textField, '林俊杰');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(find.text('搜索失败'), findsNothing);
    expect(find.text('林俊杰同名曲'), findsWidgets);
    expect(Get.currentRoute, '/search');
    expect(router.currentRoute, '/home');
    expect(adapter.requestedKeywords['song'], contains('林俊杰'));
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  test('ensureHttps 与 getImageUri 统一将 http 图片升级为 https', () {
    expect(
      ensureHttps('http://imge.kugou.com/a.jpg'),
      'https://imge.kugou.com/a.jpg',
    );
    expect(
      getImageUri('http://imge.kugou.com/{size}/a.jpg', size: 240),
      'https://imge.kugou.com/240/a.jpg',
    );
    expect(
      getImageUri('https://imge.kugou.com/a.jpg'),
      'https://imge.kugou.com/a.jpg',
    );
  });

  test('SearchController 分类分页 loadMore 追加数据且不重复请求', () async {
    adapter.songTotal = 45;
    final controller = search_ctrl.SearchController()..onInit();
    await controller.search('周');
    await controller.searchByType('song');

    expect(controller.loadedCount('song'), 30);
    expect(controller.totalCount('song'), 45);
    expect(controller.hasMore('song'), isTrue);

    await controller.loadMore('song');
    expect(controller.loadedCount('song'), 45);
    expect(controller.hasMore('song'), isFalse);
    expect(controller.isLoadingMore.value, isFalse);
    expect(adapter.requestedPages['song']!.last, 2);

    final callsBefore = adapter.requestedPages['song']!.length;
    await controller.loadMore('song');
    expect(controller.loadedCount('song'), 45);
    expect(adapter.requestedPages['song']!.length, callsBefore);
  });

  test('搜索历史支持去重置顶、读取、删除与清空', () async {
    final controller = search_ctrl.SearchController()..onInit();
    await controller.search('周杰伦');
    await controller.search('林俊杰');
    await controller.search('周杰伦');

    expect(controller.searchHistory.toList(), ['周杰伦', '林俊杰']);

    final restored = search_ctrl.SearchController()..onInit();
    expect(restored.searchHistory.toList(), ['周杰伦', '林俊杰']);

    restored.removeHistory('林俊杰');
    expect(restored.searchHistory.toList(), ['周杰伦']);
    restored.clearHistory();
    expect(restored.searchHistory.toList(), isEmpty);
  });

  testWidgets('综合页真实歌手优先与首字头像兜底、单曲默认不高亮且点击不跳全屏、回车不叠路由', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester);
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    // 搜索页在根 Navigator 上，一级壳路由记录不增长
    expect(router.openRouteList.length, 1);

    // 真实歌手（IsReal=1）排在非歌手账号之前
    final jayPositions = find
        .text('周杰伦')
        .evaluate()
        .map((e) => tester.getTopLeft(find.byWidget(e.widget)).dx);
    final minJayDx = jayPositions.reduce((a, b) => a < b ? a : b);
    expect(minJayDx, lessThan(tester.getTopLeft(find.text('周杰伦后援会')).dx));

    // 无头像账号使用名字首字兜底，不再使用灰色小人图标
    expect(find.text('杰'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsNothing);

    // 综合页补充展示专辑分组
    expect(find.text('范特西'), findsOneWidget);

    // 单曲默认颜色不为播放高亮色，点击后原地播放并高亮
    final songFinder = find.text('晴天');
    expect(songFinder, findsOneWidget);
    final scheme = Theme.of(tester.element(songFinder)).colorScheme;
    final beforeStyle = tester.widget<Text>(songFinder).style;
    expect(beforeStyle?.color, isNot(scheme.primary));

    await tester.tap(songFinder);
    await tester.pumpAndSettle();

    expect(fakeAudio.played.map((s) => s.name), contains('晴天'));
    expect(Get.currentRoute, '/search');
    expect(router.currentRoute, '/home');
    final afterStyle = tester.widget<Text>(songFinder).style;
    expect(afterStyle?.color, scheme.primary);

    // 页内回车原地搜索，不 push 新 SearchPage
    final textField = find.byType(TextField).last;
    await tester.enterText(textField, '林俊杰');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(adapter.requestedKeywords['song']!.last, '林俊杰');
    // 搜索页在根 Navigator 上，一级壳路由记录不增长，页内搜索也不叠新页面
    expect(router.openRouteList.length, 1);
    expect(Get.currentRoute, '/search');
    expect(find.byType(SearchPage), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SearchPage), findsNothing);
    expect(find.text('home-page'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('单曲更多菜单与右键菜单弹出并避开底部控制栏，下一首播放生效', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester);
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await tester.pumpAndSettle();

    final nextFinder = find.text('下一首播放');
    expect(nextFinder, findsOneWidget);
    expect(find.text('添加到歌单'), findsOneWidget);
    expect(
      tester.getBottomLeft(nextFinder).dy,
      lessThan(800 - BottomControl.barHeight),
    );

    await tester.tap(nextFinder);
    await tester.pumpAndSettle();
    expect(fakeAudio.nextList, hasLength(1));
    expect(find.text('下一首播放'), findsNothing);

    // 右键单击歌名同样弹出菜单
    await tester.tap(find.text('稻香'), buttons: kSecondaryMouseButton);
    await tester.pumpAndSettle();
    expect(find.text('下一首播放'), findsOneWidget);

    await tester.tapAt(const Offset(8, 120));
    await tester.pumpAndSettle();
    expect(find.text('下一首播放'), findsNothing);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('搜索页是独立根路由且系统返回键直接 pop 回首页，不触发退出确认', (tester) async {
    await pumpSearchApp(tester);

    Get.toNamed('/search', arguments: {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    expect(find.byType(SearchPage), findsOneWidget);
    expect(Get.currentRoute, '/search');
    final route = ModalRoute.of(tester.element(find.byType(SearchPage)));
    expect(route, isA<MaterialPageRoute<dynamic>>());
    expect(route?.settings.name, '/search');
    expect(find.byIcon(Icons.arrow_back), findsOneWidget);

    // 模拟 Android 系统返回键
    final handled = await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(handled, isTrue);
    expect(find.byType(SearchPage), findsNothing);
    expect(find.text('home-page'), findsOneWidget);
    expect(Get.isSnackbarOpen, isFalse);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('点击专辑打开曲目弹窗并支持播放全部，点击 MV 卡片跳转 MV 页', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester);
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('范特西'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('范特西'));
    await tester.pumpAndSettle();

    expect(find.text('魔杰座曲目1'), findsOneWidget);
    expect(find.text('魔杰座曲目2'), findsOneWidget);
    expect(find.text('共 2 首'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(Dialog),
        matching: find.byIcon(Icons.close_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('魔杰座曲目1'), findsNothing);

    final mvTitle = find.text('周 MV');
    await tester.ensureVisible(mvTitle);
    await tester.pumpAndSettle();
    await tester.tap(mvTitle);
    await tester.pumpAndSettle();

    expect(find.text('mv-page'), findsOneWidget);
    Navigator.of(
      tester.element(find.text('mv-page')),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    expect(find.text('mv-page'), findsNothing);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('窄屏手机尺寸下各分类 Tab 自适应布局无溢出，深色模式吸顶栏无硬编码白色', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester, theme: ThemeData.dark());
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    for (final tab in ['单曲', '歌单', '专辑', 'MV', '歌手']) {
      final tabFinder = find.text(tab).first;
      await tester.ensureVisible(tabFinder);
      await tester.pumpAndSettle();
      await tester.tap(tabFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$tab 在窄屏深色模式下溢出');
    }

    // 切回综合验证吸顶 Tab 容器背景跟随主题而非写死白色
    final generalTab = find.text('综合').first;
    await tester.ensureVisible(generalTab);
    await tester.pumpAndSettle();
    await tester.tap(generalTab);
    await tester.pumpAndSettle();
    expect(find.text('周同名曲'), findsNothing); // richMode 下为晴天
    expect(find.text('晴天'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('手机横屏 844x390 下各分类 Tab 自适应布局无溢出', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester, theme: ThemeData.dark());
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    tester.view.physicalSize = const Size(844, 390);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpAndSettle();

    for (final tab in ['单曲', '歌单', '专辑', 'MV', '歌手']) {
      final tabFinder = find.text(tab).first;
      await tester.ensureVisible(tabFinder);
      await tester.pumpAndSettle();
      await tester.tap(tabFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$tab 在手机横屏下溢出');
    }
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });

  testWidgets('320/360/420 窄窗口下输入框提示单行不裁切且 6 个分类 Tab 完整可见可点', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester, theme: ThemeData.dark());
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();

    final overflowMessages = <String>[];
    final originalOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      overflowMessages.add(details.exception.toString());
      originalOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = originalOnError);

    for (final themeMode in [ThemeMode.light, ThemeMode.dark]) {
      for (final width in [320.0, 360.0, 420.0]) {
        tester.view.physicalSize = Size(width, 760);
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          GetMaterialApp(
            themeMode: themeMode,
            theme: ThemeData.light(),
            darkTheme: ThemeData.dark(),
            home: const SearchPage(initialKeyword: '周'),
          ),
        );
        await tester.pumpAndSettle();

        // 提示文本只单行省略不换行，几何高度收在 TextField 内部
        final hintFinder = find.text('搜索歌曲、歌手、歌单...');
        expect(hintFinder, findsOneWidget);
        final hintText = tester.widget<Text>(hintFinder);
        expect(hintText.maxLines, 1);
        expect(hintText.softWrap, isFalse);
        expect(hintText.overflow, TextOverflow.ellipsis);

        // TextField 外层容器（输入框背景框）与前后按钮严格同高、中心线重合
        final fieldRect = tester.getRect(
          find.byKey(const ValueKey('searchPageInput')),
        );
        final inputBoxRect = tester.getRect(
          find.byKey(const ValueKey('titleSearchFieldBox')),
        );
        expect(fieldRect.height, closeTo(40, 0.1));
        final backRect = tester.getRect(
          find.byKey(const ValueKey('searchPageBackButton')),
        );
        final settingsIconButton = find.ancestor(
          of: find.byIcon(Icons.settings_outlined),
          matching: find.byType(IconButton),
        );
        final settingsRect = tester.getRect(settingsIconButton);
        expect(inputBoxRect.height, closeTo(40, 0.1));
        expect(backRect.height, closeTo(40, 0.1));
        expect(settingsRect.height, closeTo(40, 0.1));
        expect(inputBoxRect.center.dy, closeTo(backRect.center.dy, 0.5));
        expect(settingsRect.center.dy, closeTo(backRect.center.dy, 0.5));

        // 框内放大镜、返回箭头、设置齿轮三个图标同为 20px 且垂直中心一致
        final prefixIconRect = tester.getRect(
          find.byIcon(Icons.search_rounded).first,
        );
        final backIconRect = tester.getRect(find.byIcon(Icons.arrow_back));
        final settingsIconRect = tester.getRect(
          find.byIcon(Icons.settings_outlined),
        );
        expect(prefixIconRect.size, const Size(20, 20));
        expect(backIconRect.size, const Size(20, 20));
        expect(settingsIconRect.size, const Size(20, 20));
        expect(prefixIconRect.center.dy, closeTo(inputBoxRect.center.dy, 0.5));

        final hintRect = tester.getRect(hintFinder);
        expect(hintRect.height, lessThan(22));
        expect(hintRect.center.dy, closeTo(inputBoxRect.center.dy, 1.0));
        expect(hintRect.top, greaterThanOrEqualTo(inputBoxRect.top));
        expect(hintRect.bottom, lessThanOrEqualTo(inputBoxRect.bottom));
        expect(hintRect.right, lessThanOrEqualTo(inputBoxRect.right));

        // 6 个分类 Tab 无需横向滑动直接可点
        for (var i = 0; i < 6; i++) {
          final tabKey = find.byKey(ValueKey<String>('searchTab_$i'));
          final rect = tester.getRect(tabKey);
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(width));
          await tester.tap(tabKey);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    }

    expect(
      overflowMessages.where((m) => m.contains('overflowed')).toList(),
      isEmpty,
      reason: overflowMessages.join('\n'),
    );
    await _flushCacheTimers(tester);
  });

  testWidgets('点击搜索框清空按钮回到搜索历史页', (tester) async {
    adapter.richMode = true;
    final router = await pumpSearchApp(tester);
    router.navigateTo('/search', {'initialKeyword': '周'});
    await tester.pumpAndSettle();
    expect(find.text('搜索历史'), findsNothing);

    final clearIcon = find.descendant(
      of: find.byKey(const ValueKey('searchPageInput')),
      matching: find.byIcon(Icons.close_rounded),
    );
    expect(clearIcon, findsOneWidget);
    await tester.tap(clearIcon);
    await tester.pumpAndSettle();

    expect(find.text('输入关键词开始搜索'), findsOneWidget);
    expect(find.text('搜索历史'), findsOneWidget);
    // 搜索框文本也已清空，输入框中无残留关键词
    final tf = tester.widget<TextField>(find.byType(TextField));
    expect(tf.controller?.text, isEmpty);
    expect(tester.takeException(), isNull);
    await _flushCacheTimers(tester);
  });
}

/// 卸载组件树并推进时间以触发缓存管理器的延迟清理定时器，避免测试结束残留 Timer
Future<void> _flushCacheTimers(WidgetTester tester) async {
  // 组件树保持挂载时小步推进时间，让 snackbar 自然到期并完成退出动画与 overlay 清理
  for (var i = 0; i < 24 && Get.isSnackbarOpen; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 12));
}
