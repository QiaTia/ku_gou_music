import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/ranking/discover_new_song_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/discover_playlist_content.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_layout.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking_content.dart';
import 'package:ku_gou_music/views/home/pc/router/config.dart' as router_config;
import 'package:ku_gou_music/views/playlist/playlist.dart' show PlaylistScreen;

Map<String, dynamic> _decodeBody(Object? raw) {
  if (raw is Map) return Map<String, dynamic>.from(raw);
  if (raw is String) {
    final decoded = jsonDecode(raw);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
  }
  return const <String, dynamic>{};
}

class _FakeDiscoverAdapter implements HttpClientAdapter {
  Completer<void>? categoryGate;
  int categoryIdForGate = 12;
  final Map<int, Completer<void>> rankGates = <int, Completer<void>>{};
  final List<int> playlistCategoryRequests = <int>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    Map<String, dynamic> body;

    if (path.contains('get_other_list_file_nofilt')) {
      body = {
        'status': 1,
        'error_code': 0,
        'data': {
          'list_info': {
            'specialname': '歌单分类11-0',
            'specialid': 1100,
            'intro': 'Hero 联动测试歌单',
            'count': 4,
            'play_count': 12345,
            'nickname': '酷狗音乐人',
          },
          'songs': [
            for (var i = 0; i < 4; i++)
              {
                'hash': 'detail_hash_$i',
                'audio_id': i + 1,
                'timelen': 180000,
                'name': '歌手甲 - 详情曲目$i',
                'cover': '',
                'fileid': i + 1,
              },
          ],
        },
      };
    } else if (path.contains('get_tags_by_type')) {
      body = {
        'status': 1,
        'data': [
          {
            'tag_name': '华语',
            'tag_id': '1',
            'son': [
              {'tag_name': '流行', 'tag_id': '11'},
              {'tag_name': '民谣', 'tag_id': '12'},
            ],
          },
          {
            'tag_name': '欧美',
            'tag_id': '2',
            'son': [
              {'tag_name': '摇滚', 'tag_id': '21'},
              {'tag_name': '电子', 'tag_id': '22'},
            ],
          },
        ],
      };
    } else if (path.contains('special_recommend')) {
      final data = _decodeBody(options.data);
      final sr = data['special_recommend'] is Map
          ? Map<String, dynamic>.from(data['special_recommend'] as Map)
          : const <String, dynamic>{};
      final categoryId = (sr['categoryid'] as num?)?.toInt() ?? 0;
      playlistCategoryRequests.add(categoryId);
      if (categoryId == categoryIdForGate && categoryGate != null) {
        await categoryGate!.future;
      }
      body = {
        'data': {
          'special_list': [
            for (var i = 0; i < 6; i++)
              {
                'specialid': categoryId * 100 + i,
                'global_collection_id': 'cid_${categoryId}_$i',
                'specialname': '歌单分类$categoryId-$i',
                'intro': '分类 $categoryId 的精选歌单简介',
                'play_count': 12345,
                'imgurl': '',
              },
          ],
        },
      };
    } else if (path.contains('/rank/list')) {
      body = {
        'status': 1,
        'data': {
          'info': [
            for (final item in [(101, '热歌榜'), (102, '飙升榜'), (103, '新歌榜')])
              {
                'rankid': item.$1,
                'rankname': item.$2,
                'imgurl': '',
                'intro': '排序方式：按播放量\n更新频率：每日',
              },
          ],
        },
      };
    } else if (path.contains('/rank/audio')) {
      final data = _decodeBody(options.data);
      final rankId = int.tryParse('${data['rank_id']}') ?? 101;
      final page = (data['page'] as num?)?.toInt() ?? 1;
      final count = page == 1 ? 30 : 5;
      final gate = rankGates[rankId];
      if (gate != null) await gate.future;
      body = {
        'status': 1,
        'data': {
          'total': 35,
          'songlist': [
            for (var i = 0; i < count; i++)
              {
                'songname': '榜单${rankId}歌曲${(page - 1) * 30 + i}',
                'author_name': '歌手$rankId',
                'album_name': '专辑$rankId',
                'audio_id': rankId * 10000 + (page - 1) * 30 + i,
                'filename': '歌手$rankId - 榜单${rankId}歌曲${(page - 1) * 30 + i}',
                'deprecated': {
                  'hash': 'rh_${rankId}_${(page - 1) * 30 + i}',
                  'duration': 210000,
                },
              },
          ],
        },
      };
    } else if (path.contains('mobile_newalbum_sp')) {
      body = {
        'status': 1,
        'data': {
          'chn': [
            for (var i = 0; i < 4; i++)
              {
                'albumid': 9001 + i,
                'albumname': i == 0 ? '新专辑A1' : '华语专辑A$i',
                'singername': '歌手甲',
                'publishtime': '2026-12-20',
                'songcount': 10,
                'imgurl': '',
              },
          ],
          'eur': [
            for (var i = 0; i < 2; i++)
              {
                'albumid': 8001 + i,
                'albumname': '欧美专辑E$i',
                'singername': 'Singer E',
                'publishtime': '2026-12-19',
                'songcount': 8,
                'imgurl': '',
              },
          ],
          'jpn': const [],
          'kor': const [],
        },
      };
    } else if (path.contains('/api/v3/album/song')) {
      body = {
        'status': 1,
        'data': {
          'total': 2,
          'info': [
            {
              'hash': 'ah1',
              'filename': '歌手甲 - 专辑曲目1',
              'duration': 200,
              'audio_id': 7001,
            },
            {
              'hash': 'ah2',
              'filename': '歌手甲 - 专辑曲目2',
              'duration': 190,
              'audio_id': 7002,
            },
          ],
        },
      };
    } else if (path.contains('newsong_publish')) {
      final data = _decodeBody(options.data);
      final page = (data['page'] as num?)?.toInt() ?? 1;
      body = {
        'data': [
          for (var i = 0; i < 20; i++)
            {
              'hash': 'nh_${page}_$i',
              'songname': '新歌第${page}页-$i',
              'author_name': '新歌作者$i',
              'filename': '新歌作者$i - 新歌第${page}页-$i',
              'timelength': 200000,
              'album_id': 6000 + i,
              'album_name': '新专辑$i',
            },
        ],
        'total': 45,
      };
    } else {
      body = <String, dynamic>{};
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
  late _FakeDiscoverAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_discover_test_');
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
    await GetStorage.init(SettingsController.boxName);
    await GetStorage.init('lyric_cache');
  });

  setUp(() {
    Get.reset();
    originalAdapter = req.dio.httpClientAdapter;
    adapter = _FakeDiscoverAdapter();
    req.dio.httpClientAdapter = adapter;
    GetStorage().remove('activeDiscoverRankId');
    GetStorage().write('selectedRankIds', <int>[101, 102]);
    Get.put(SettingsController());
    Get.find<SettingsController>().values['greetings'] = 'off';
    Get.put(SongCacheService());
    Get.put(AudioService());
    Get.put(MusicController());
    Get.put(DiscoverController(), permanent: true);
  });

  tearDown(() async {
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  Future<void> pumpDiscover(
    WidgetTester tester, {
    Size size = const Size(1280, 800),
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        key: ValueKey('discover-${size.width}x${size.height}-$brightness'),
        theme: ThemeData(
          brightness: brightness,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFFF5E8A),
            brightness: brightness,
          ),
        ),
        home: const RankingPage(),
        routes: {
          '/playlist/detail': router_config.appRoutes['/playlist/detail']!,
          '/search': (_) => const Scaffold(body: Text('search-stub')),
        },
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String tabName) async {
    await tester.tap(find.byKey(ValueKey('discoverTab_$tabName')));
    await tester.pumpAndSettle();
  }

  test('英文词典包含发现页新词条且动态数量模板可匹配', () async {
    final raw = await rootBundle.loadString('assets/i18n/en.json');
    final dict = (jsonDecode(raw) as Map).cast<String, dynamic>();
    for (final key in [
      '歌单分类',
      '榜单选择',
      '发行地区',
      '按风格与场景，淘到对味的歌单',
      '@count首',
      '第 @page / @total 页',
    ]) {
      expect(dict[key], isNotNull, reason: 'en.json 缺少词条: $key');
    }

    Get.addTranslations({
      'en_US': {
        '@count首': '@count songs',
        '第 @page / @total 页': 'Page @page / @total',
      },
    });
    Get.locale = const Locale('en', 'US');
    expect('@count首'.trParams({'count': '10'}), '10 songs');
    expect(
      '第 @page / @total 页'.trParams({'page': '2', 'total': '5'}),
      'Page 2 / 5',
    );
  });

  testWidgets('四个板块统一壳层，切 Tab 保活筛选状态且不重复请求', (tester) async {
    await pumpDiscover(tester);

    expect(find.text('发现'), findsOneWidget);
    expect(find.text('按风格与场景，淘到对味的歌单'), findsOneWidget);
    expect(find.text('歌单分类11-0'), findsOneWidget);
    final initialPlaylistRequests = adapter.playlistCategoryRequests.length;

    // 切到欧美分类
    await tester.tap(find.text('欧美'));
    await tester.pumpAndSettle();
    expect(find.text('歌单分类21-0'), findsOneWidget);
    final playlistRequestsAfterCategory =
        adapter.playlistCategoryRequests.length;

    // 切到新碟并切换地区，再切回歌单：筛选状态与数据都保留
    await openTab(tester, 'newAlbum');
    expect(find.text('新专辑A1'), findsOneWidget);
    expect(find.text('按风格与场景，淘到对味的歌单'), findsNothing);
    expect(find.text('新鲜发行的专辑，从第一首听完整张'), findsOneWidget);
    await tester.tap(find.text('欧美'));
    await tester.pumpAndSettle();
    expect(find.text('欧美专辑E0'), findsOneWidget);
    expect(find.text('新专辑A1'), findsNothing);

    await openTab(tester, 'playlist');
    expect(find.text('歌单分类21-0'), findsOneWidget);
    expect(
      adapter.playlistCategoryRequests.length,
      playlistRequestsAfterCategory,
    );

    // 榜单与新歌也能正常加载
    await openTab(tester, 'ranking');
    expect(find.text('热歌榜'), findsWidgets);
    expect(find.text('榜单101歌曲0'), findsOneWidget);
    expect(find.text('榜单101歌曲0'), findsOneWidget);

    await openTab(tester, 'newSong');
    expect(find.text('新歌第1页-0'), findsOneWidget);
    expect(find.text('播放全部'), findsOneWidget);
    expect(
      initialPlaylistRequests,
      lessThanOrEqualTo(playlistRequestsAfterCategory),
    );
  });

  testWidgets('切换歌单分类请求期间筛选栏不消失、旧网格不闪空', (tester) async {
    await pumpDiscover(tester);
    expect(find.text('歌单分类11-0'), findsOneWidget);

    adapter.categoryGate = Completer<void>();
    adapter.categoryIdForGate = 12;
    await tester.tap(find.text('民谣'));
    await tester.pump(const Duration(milliseconds: 100));

    final controller = Get.find<DiscoverPlaylistController>();
    expect(controller.isLoading.value, isTrue);
    // 面板、主分类、子分类和旧数据都仍在，不被整屏骨架替换
    expect(find.text('歌单分类'), findsOneWidget);
    expect(find.text('民谣'), findsWidgets);
    expect(find.text('歌单分类11-0'), findsOneWidget);

    adapter.categoryGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('歌单分类12-0'), findsOneWidget);
  });

  testWidgets('新碟卡片点击后打开曲目弹窗并可关闭', (tester) async {
    await pumpDiscover(tester);
    await openTab(tester, 'newAlbum');

    await tester.tap(find.text('新专辑A1'));
    await tester.pumpAndSettle();

    expect(find.text('专辑曲目1'), findsOneWidget);
    expect(find.text('专辑曲目2'), findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('新歌分页器随列表自然滚动到底后展示且不遮挡歌曲', (tester) async {
    await pumpDiscover(tester, size: const Size(1080, 768));
    await openTab(tester, 'newSong');

    final controller = Get.find<DiscoverNewSongController>();
    expect(controller.totalSongPages.value, 3);

    final scrollableFinder = find
        .descendant(
          of: find.byType(DiscoverNewSongContent),
          matching: find.byType(Scrollable),
        )
        .first;
    final position = tester.state<ScrollableState>(scrollableFinder).position;

    // 未滚动到末尾时，分页器不悬浮固定在底部
    expect(find.byIcon(Icons.chevron_right_rounded), findsNothing);

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();

    final nextIcon = find.byIcon(Icons.chevron_right_rounded);
    expect(nextIcon, findsOneWidget);
    final nextButtonBottom = tester.getBottomLeft(nextIcon).dy;
    expect(nextButtonBottom, lessThan(768 - BottomControl.barHeight));

    await tester.tap(nextIcon);
    await tester.pumpAndSettle();

    expect(controller.currentSongPage.value, 2);
    expect(find.text('新歌第2页-0'), findsOneWidget);
  });

  testWidgets('PC 小窗下四个 Tab 随页面滚动缩小吸顶并释放滚动空间', (tester) async {
    await pumpDiscover(tester, size: const Size(1080, 768));
    await openTab(tester, 'newSong');

    final headerFinder = find.byKey(const ValueKey('discoverStickyHeader'));
    final listFinder = find
        .descendant(
          of: find.byType(DiscoverNewSongContent),
          matching: find.byType(CustomScrollView),
        )
        .first;

    final initialHeaderHeight = tester.getSize(headerFinder).height;
    final initialListHeight = tester.getSize(listFinder).height;
    expect(initialHeaderHeight, greaterThan(130));

    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(DiscoverNewSongContent),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    // 向下滚动后标题区收起，四个 Tab 缩小吸顶到顶部标题栏
    position.jumpTo(300);
    await tester.pumpAndSettle();

    final collapsedHeaderHeight = tester.getSize(headerFinder).height;
    expect(collapsedHeaderHeight, lessThan(60));
    expect(tester.getTopLeft(headerFinder).dy, closeTo(0, 0.5));

    final tabItemRect = tester.getRect(
      find.byKey(const ValueKey('discoverTab_newSong')),
    );
    expect(tabItemRect.top, greaterThanOrEqualTo(0));
    expect(tabItemRect.bottom, lessThanOrEqualTo(collapsedHeaderHeight));

    final collapsedListHeight = tester.getSize(listFinder).height;
    expect(collapsedListHeight, greaterThan(initialListHeight + 70));

    // 回到顶部后标题区恢复展开
    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(
      tester.getSize(headerFinder).height,
      closeTo(initialHeaderHeight, 0.5),
    );
  });

  testWidgets('发现歌单封面 Hero 与真实歌单详情页往返联动且不与其他壳层 Hero 冲突', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF5E8A)),
        ),
        routes: {
          '/playlist/detail': router_config.appRoutes['/playlist/detail']!,
        },
        home: Scaffold(
          body: IndexedStack(
            index: 1,
            children: [
              // 模拟首页壳层保活中仍存在同 gid 的 Hero（首页使用 tag = gid）
              const Hero(
                tag: 'cid_11_0',
                child: SizedBox(width: 120, height: 120),
              ),
              const DiscoverPlaylistContent(),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find
        .ancestor(
          of: find.text('歌单分类11-0'),
          matching: find.byType(DiscoverMediaCard),
        )
        .first;
    final cardHeroFinder = find.descendant(
      of: card,
      matching: find.byType(Hero),
    );
    expect(cardHeroFinder, findsOneWidget);
    final heroTag =
        (cardHeroFinder.evaluate().single.widget as Hero).tag as String;
    expect(heroTag, isNot('cid_11_0'));

    // 前进：飞行中段与落地后均无 Hero 冲突，详情页接收同一 tag
    await tester.tap(find.text('歌单分类11-0'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.byType(PlaylistScreen), findsOneWidget);
    final detailScreen = tester.widget<PlaylistScreen>(
      find.byType(PlaylistScreen),
    );
    expect(detailScreen.heroTag, heroTag);
    expect(
      find.descendant(
        of: find.byType(PlaylistScreen),
        matching: find.byWidgetPredicate((w) => w is Hero && w.tag == heroTag),
      ),
      findsOneWidget,
    );

    // 返回：反向 Hero 飞行同样正常回到发现页卡片封面
    Get.back();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.byType(PlaylistScreen), findsNothing);
    expect(cardHeroFinder, findsOneWidget);
  });

  testWidgets('榜单只保留单一垂直滚动区，切榜单防旧响应覆盖并支持加载更多', (tester) async {
    await pumpDiscover(tester);
    await openTab(tester, 'ranking');

    final controller = Get.find<DiscoverRankingController>();
    expect(controller.activeRankId.value, 101);
    expect(controller.activeSongs, hasLength(30));

    Finder verticalScrollViews() => find.descendant(
      of: find.byType(RankingContent),
      matching: find.byWidgetPredicate(
        (w) => w is ScrollView && w.scrollDirection == Axis.vertical,
      ),
    );

    expect(verticalScrollViews(), findsOneWidget);

    // 快速从 102 切到 103，旧 102 的慢响应不能覆盖 103
    final slow102 = Completer<void>();
    adapter.rankGates[102] = slow102;
    final pending102 = controller.selectRank(102);
    await tester.pump(const Duration(milliseconds: 50));
    controller.selectRank(103);
    // 103 完成后 UI 空闲，pumpAndSettle 返回；被 gate 卡住的旧 102 不会阻塞它
    await tester.pumpAndSettle();
    slow102.complete();
    await tester.pumpAndSettle();
    await pending102;

    expect(controller.activeRankId.value, 103);
    expect(
      controller.activeSongs.every((s) => s.hash.startsWith('rh_103_')),
      isTrue,
    );
    expect(find.text('榜单103歌曲0'), findsOneWidget);
    expect(find.text('榜单102歌曲0'), findsNothing);

    // 点击横向选择器正常切换，且记忆选中项
    await tester.tap(find.byKey(const ValueKey('rankSelector_102')));
    await tester.pumpAndSettle();
    expect(controller.activeRankId.value, 102);
    expect(GetStorage().read('activeDiscoverRankId'), 102);

    // 分页追加在同一列表中，仍然只有一个垂直滚动区
    controller.loadMore();
    await tester.pumpAndSettle();
    expect(controller.currentPage, 2);
    expect(controller.activeSongs, hasLength(35));
    expect(verticalScrollViews(), findsOneWidget);
  });

  testWidgets('吸顶前后选中胶囊指示块高度贴合内层，底部圆角不被裁切', (tester) async {
    await pumpDiscover(tester, size: const Size(1080, 768));
    await openTab(tester, 'newSong');

    void verifyIndicatorFits() {
      final tabFinder = find.byKey(const ValueKey('discoverTab_newSong'));
      final stackFinder = find
          .ancestor(of: tabFinder, matching: find.byType(Stack))
          .first;
      final indicator = find
          .descendant(of: stackFinder, matching: find.byType(DecoratedBox))
          .first;
      final tabRect = tester.getRect(tabFinder);
      final indicatorRect = tester.getRect(indicator);
      final headerBottom = tester
          .getBottomLeft(find.byKey(const ValueKey('discoverStickyHeader')))
          .dy;

      expect(indicatorRect.top, closeTo(tabRect.top, 0.5));
      expect(indicatorRect.bottom, closeTo(tabRect.bottom, 0.5));
      expect(headerBottom - indicatorRect.bottom, greaterThanOrEqualTo(6));
    }

    verifyIndicatorFits();

    final position = tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(DiscoverNewSongContent),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;
    position.jumpTo(300);
    await tester.pumpAndSettle();
    verifyIndicatorFits();
  });

  testWidgets('移动端 320/360/390 与横屏矮屏在深浅色下四个板块均无溢出', (tester) async {
    for (final brightness in [Brightness.light, Brightness.dark]) {
      for (final size in [
        const Size(320, 740),
        const Size(360, 800),
        const Size(390, 844),
        const Size(844, 390),
      ]) {
        await pumpDiscover(tester, size: size, brightness: brightness);
        for (final tab in ['playlist', 'ranking', 'newAlbum', 'newSong']) {
          await openTab(tester, tab);
          expect(
            tester.takeException(),
            isNull,
            reason: '${size.width}x${size.height} $brightness 切换 $tab 后溢出',
          );
        }
      }
    }
  });
}
