import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/home/pc/home/home.dart';
import 'package:ku_gou_music/views/home/pc/layout/bottom_control.dart';
import 'package:ku_gou_music/views/home/pc/home/home.controller.dart';
import 'package:ku_gou_music/views/home/pc/home/home_recommend_cards.dart';
import 'package:ku_gou_music/views/home/pc/layout/title_bar.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.controller.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

class _FakeHomeAdapter implements HttpClientAdapter {
  final List<int> requestedCardIds = <int>[];
  bool failPlaylist = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Map<String, dynamic> body;
    if (options.path.contains('single_card_recommend')) {
      final cardId = int.tryParse('${options.queryParameters['card_id']}') ?? 1;
      requestedCardIds.add(cardId);
      final songs = List.generate(16, (i) {
        return {
          'songid': cardId * 1000 + i,
          'songname': '歌曲 $cardId-$i',
          'hash': 'hash_${cardId}_$i',
          'author_name': '歌手 $i',
          'time_length': 210,
          'publish_date': '2026-01-01',
          'sizable_cover': '',
          'file_size': 1024,
        };
      });
      body = {
        'data': {
          'sign': 'sign',
          'song_list_size': songs.length,
          'song_list': songs,
        },
      };
    } else if (options.path.contains('special_recommend')) {
      if (failPlaylist) {
        throw DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
        );
      }
      body = {
        'data': {
          'special_list': List.generate(10, (i) {
            return {
              'specialname': '精选歌单 $i 这是一个足够长的标题用于测试两行截断',
              'intro': '这是歌单简介，用于测试移动端卡片简介不会溢出布局',
              'imgurl': '',
              'play_count': 123456,
              'global_collection_id': 'cid_$i',
            };
          }),
        },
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
  late _FakeHomeAdapter adapter;
  late HttpClientAdapter originalAdapter;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_home_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    await GetStorage.init();
  });

  setUp(() {
    Get.reset();
    originalAdapter = req.dio.httpClientAdapter;
    adapter = _FakeHomeAdapter();
    req.dio.httpClientAdapter = adapter;
  });

  tearDown(() {
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
  });

  Future<LocalRouterController> pumpHome(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final router = Get.put(
      LocalRouterController(
        initialRoute: '/home',
        routes: {
          '/home': (_) => const HomeTopPage(),
          '/discover': (_) => const Scaffold(
            body: Text('discover-stub', textDirection: TextDirection.ltr),
          ),
          '/settings': (_) => const Scaffold(body: SizedBox()),
          '/search': (_) => const Scaffold(body: SizedBox()),
        },
      ),
    );

    await tester.pumpWidget(
      GetMaterialApp(
        theme: ThemeData(
          brightness: brightness,
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFFFF5E8A),
            brightness: brightness,
          ),
          scaffoldBackgroundColor: brightness == Brightness.dark
              ? const Color(0xFF141218)
              : const Color(0xFFFBF8FA),
        ),
        home: const Scaffold(body: LocalRouter()),
        getPages: [
          GetPage(
            name: '/playlist/detail',
            page: () => const Scaffold(body: Text('playlist-detail-page')),
          ),
        ],
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('桌面端首页展示三张大卡、紧凑歌曲网格与歌单网格，支持样式与模式切换', (tester) async {
    await pumpHome(tester, size: const Size(1280, 800));

    expect(find.byType(HomeTopPage), findsOneWidget);
    expect(find.byType(HomeRecommendCards), findsOneWidget);
    expect(find.byType(TitleSearchField), findsOneWidget);
    expect(find.text('推荐歌曲'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);
    expect(find.text('音乐榜单'), findsOneWidget);
    expect(find.text('精选歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);

    final controller = Get.find<HomeTopController>();
    expect(controller.recommendSongList.length, 16);
    expect(controller.recommendPlayList.length, 10);

    // 切换卡片样式（海报 -> 图标 -> 海报）
    controller.toggleRecommendCardStyle();
    await tester.pumpAndSettle();
    expect(controller.useIconCardStyle.value, isTrue);
    expect(tester.takeException(), isNull);

    // 电台模式循环切换
    controller.cycleRadioMode();
    await tester.pumpAndSettle();
    expect(controller.radioMode.value, 2);
    expect(find.text('经典怀旧金曲精选'), findsOneWidget);
    expect(find.text('KuGou FM · 经典怀旧'), findsOneWidget);

    controller.toggleRecommendCardStyle();
    await tester.pumpAndSettle();
    expect(controller.useIconCardStyle.value, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击排行榜卡跳转发现页并切换到音乐榜单 Tab', (tester) async {
    final router = await pumpHome(tester, size: const Size(1280, 800));
    expect(router.currentRoute, '/home');

    await tester.tap(find.text('音乐榜单'));
    await tester.pumpAndSettle();

    expect(router.currentRoute, '/discover');
    expect(Get.find<DiscoverController>().activeTab.value, DiscoverTab.ranking);
    expect(find.text('discover-stub'), findsOneWidget);
  });

  testWidgets('移动端 390x844 浅色/深色无溢出、支持展开收起与底部歌曲菜单、避让底栏', (tester) async {
    await pumpHome(
      tester,
      size: const Size(390, 844),
      brightness: Brightness.dark,
    );

    expect(find.byType(TitleSearchField), findsOneWidget);
    expect(find.text('推荐歌曲'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 默认折叠展示 10 首（存在展开按钮），点击展开全部展示全部 16 首
    final homeController = Get.find<HomeTopController>();
    expect(
      find.text(homeController.recommendSongList[9].songname),
      findsOneWidget,
    );
    expect(find.text('展开全部'), findsOneWidget);

    await tester.ensureVisible(find.text('展开全部'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('展开全部'));
    await tester.pumpAndSettle();
    expect(find.text('收起'), findsOneWidget);
    expect(
      find.text(
        homeController.recommendSongList[15].songname,
        skipOffstage: false,
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('收起'));
    await tester.pumpAndSettle();
    expect(find.text('展开全部'), findsOneWidget);

    // 点击单曲卡片更多按钮弹出移动端底部操作菜单
    final moreButtons = find.byIcon(Icons.more_horiz_rounded);
    expect(moreButtons, findsWidgets);
    await tester.ensureVisible(moreButtons.first);
    await tester.pumpAndSettle();
    await tester.tap(moreButtons.first);
    await tester.pumpAndSettle();

    expect(find.byType(BottomSheet), findsWidgets);
    expect(tester.takeException(), isNull);

    // 关闭底部弹窗后校验底部滚动留白以避开悬浮液态玻璃底栏
    Navigator.of(tester.element(find.byType(BottomSheet).last)).pop();
    await tester.pumpAndSettle();

    final scrollView = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView).first,
    );
    final bottomPadding = (scrollView.padding as EdgeInsets).bottom;
    expect(bottomPadding, greaterThanOrEqualTo(108));

    // 滚动到底部确认推荐歌单内容不被底部区域遮挡且无异常
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -1400),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机横屏 844x390：单行头部、横向推荐卡与紧凑留白，无溢出', (tester) async {
    await pumpHome(tester, size: const Size(844, 390));

    expect(find.byType(HomeTopPage), findsOneWidget);
    expect(find.text('推荐歌曲'), findsOneWidget);
    expect(find.text('推荐歌单'), findsOneWidget);

    // 横屏底部使用移动壳层留白而非桌面播放条留白
    final scrollView = tester.widget<SingleChildScrollView>(
      find.byType(SingleChildScrollView).first,
    );
    final bottomPadding = (scrollView.padding as EdgeInsets).bottom;
    expect(bottomPadding, lessThan(108));

    // 滚动到底部确认歌单区可完整访问
    await tester.drag(
      find.byType(SingleChildScrollView).first,
      const Offset(0, -1200),
    );
    await tester.pumpAndSettle();
    expect(find.text('精选歌单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面端歌曲操作菜单立即弹出且不被底部播放栏遮挡，队列操作即时反馈', (tester) async {
    Get.put(SongCacheService());
    Get.put(AudioService());
    Get.put(MusicController());

    await pumpHome(tester, size: const Size(1280, 800));

    final moreButtons = find.byIcon(Icons.more_horiz_rounded);
    await tester.ensureVisible(moreButtons.first);
    await tester.pumpAndSettle();

    // 挑选屏幕下半部可见的「...」按钮（尽量靠近底部播放栏）
    Finder? bottomMore;
    double lowestDy = 0;
    final count = moreButtons.evaluate().length;
    for (var i = 0; i < count; i++) {
      final candidate = moreButtons.at(i);
      final rect = tester.getRect(candidate);
      if (rect.top < 80 || rect.bottom > 760) continue;
      if (candidate.hitTestable().evaluate().isEmpty) continue;
      if (rect.bottom > lowestDy) {
        lowestDy = rect.bottom;
        bottomMore = candidate;
      }
    }
    expect(bottomMore, isNotNull, reason: '屏幕上应存在可见的歌曲更多按钮');

    await tester.tap(bottomMore!);
    await tester.pump(); // 单次 pump 即完成弹出，无过渡延迟

    expect(find.text('立即播放'), findsOneWidget);
    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('添加到歌单'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);

    final bottomBarTop =
        tester.view.physicalSize.height - BottomControl.barHeight;
    final lastItemBottom = tester.getBottomLeft(find.text('收藏')).dy;
    expect(
      lastItemBottom,
      lessThan(bottomBarTop - BottomControl.barHeight * 0.1),
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('下一首播放'));
    await tester.pump();
    await tester.pumpAndSettle();

    expect(find.text('已加入下一首播放'), findsOneWidget);
    expect(Get.find<AudioService>().songList, hasLength(1));
    expect(tester.takeException(), isNull);

    Get.closeAllSnackbars();
    await tester.pumpAndSettle();
  });

  testWidgets('窄屏 360x740 顶栏与三卡布局紧凑无溢出，点击精选歌单卡进入歌单详情', (tester) async {
    await pumpHome(tester, size: const Size(360, 740));

    final searchWidth = tester.getSize(find.byType(TitleSearchField)).width;
    expect(searchWidth, greaterThan(250));
    expect(searchWidth, lessThanOrEqualTo(340));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('精选歌单'));
    await tester.pumpAndSettle();
    expect(find.text('playlist-detail-page'), findsOneWidget);
  });
}
