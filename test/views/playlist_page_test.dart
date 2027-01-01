import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/api/request/request.dart' as req;
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/controllers/settings_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/views/playlist/playlist.controller.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart';
import 'package:ku_gou_music/widgets/player_artwork_hero.dart';

const int _kTotalSongs = 135;

Map<String, dynamic> _songJson(int i) {
  final author = switch (i) {
    0 => 'Zed',
    1 => 'Amy',
    2 => 'Mike',
    _ => 'Singer ${(i % 20).toString().padLeft(2, '0')}',
  };
  final songName = switch (i) {
    0 => 'Alpha-Remix',
    5 => 'SpecialTarget Song',
    _ => '歌曲 $i',
  };
  final map = <String, dynamic>{
    'hash': 'hash_$i',
    'audio_id': i + 1,
    'timelen': (120 + i) * 1000,
    'mvhash': i % 4 == 0 ? 'mv_hash_$i' : '',
    'name': '$author - $songName',
    'privilege': i.isEven ? 10 : 0,
    'relate_goods': i.isEven ? [1, 2, 3] : [],
    'cover': '',
    'fileid': i + 100,
  };
  if (i % 5 != 0) {
    map['albuminfo'] = {'name': 'Album ${i % 4}'};
  }
  return map;
}

class _FakePlaylistAdapter implements HttpClientAdapter {
  final List<int> requestedBeginIdx = <int>[];
  Completer<void>? playUrlGate;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.uri.path;
    Map<String, dynamic> payload;
    if (path.contains('get_other_list_file_nofilt')) {
      final beginIdx =
          int.tryParse(options.uri.queryParameters['begin_idx'] ?? '0') ?? 0;
      requestedBeginIdx.add(beginIdx);
      final songs = <Map<String, dynamic>>[];
      for (var i = beginIdx; i < beginIdx + 100 && i < _kTotalSongs; i++) {
        songs.add(_songJson(i));
      }
      payload = {
        'status': 1,
        'error_code': 0,
        'data': {
          'list_info': {
            'specialname': '测试精选歌单',
            'specialid': 8888,
            'intro': List.filled(
              4,
              '这是一段用于验证简介展开收起的长文本，确保不会出现半行被固定高度裁掉的问题。',
            ).join(),
            'count': _kTotalSongs,
            'play_count': 123456,
            'nickname': '酷狗音乐人',
            'update_time': 1767225600,
            'tags': [
              {'tag_name': '欧美', 'tag_id': 1},
              {'tag_name': '流行', 'tag_id': 2},
            ],
          },
          'songs': songs,
        },
      };
    } else {
      final gate = playUrlGate;
      if (gate != null) await gate.future;
      payload = {'status': 0, 'error_code': 20018, 'url': <String>[]};
    }
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SimpleTranslations extends Translations {
  @override
  Map<String, Map<String, String>> get keys => {
    'zh_CN': const {},
    'en_US': const {},
  };
}

Future<void> _pumpUntilLoaded(WidgetTester tester) async {
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 80));
  }
}

PlaylistController _controllerOf(WidgetTester tester) {
  return tester
      .widget<PlaylistSongList>(find.byType(PlaylistSongList).first)
      .controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakePlaylistAdapter adapter;
  late HttpClientAdapter originalAdapter;
  String? clipboardText;

  setUpAll(() async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_playlist_test_');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (MethodCall call) async => tempDir.path,
    );
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.ryanheise.just_audio.methods'),
      (MethodCall call) async => null,
    );
    const jsonCodec = JSONMethodCodec();
    messenger.setMockMessageHandler('flutter/platform', (ByteData? data) async {
      if (data == null) return null;
      final call = jsonCodec.decodeMethodCall(data);
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map;
        clipboardText = args['text']?.toString();
      }
      return jsonCodec.encodeSuccessEnvelope(null);
    });
    await GetStorage.init();
    await GetStorage.init(SettingsController.boxName);
    await GetStorage.init('lyric_cache');
  });

  setUp(() {
    clipboardText = null;
    adapter = _FakePlaylistAdapter();
    originalAdapter = req.dio.httpClientAdapter;
    req.dio.httpClientAdapter = adapter;

    if (!Get.isRegistered<SettingsController>()) {
      Get.put(SettingsController());
    }
    if (!Get.isRegistered<SongCacheService>()) {
      Get.put(SongCacheService());
    }
    if (!Get.isRegistered<AudioService>()) {
      Get.put(AudioService());
    }
    if (!Get.isRegistered<MusicController>()) {
      Get.put(MusicController());
    }
    final settings = Get.find<SettingsController>();
    settings.values['greetings'] = 'off';
    Get.find<AudioService>().songList.clear();
    Get.find<AudioService>().currentSong.value = null;
  });

  tearDown(() {
    req.dio.httpClientAdapter = originalAdapter;
    Get.reset();
  });

  Future<void> pumpPlaylist(
    WidgetTester tester,
    Size size, {
    String id = 'collection_test_1',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      GetMaterialApp(
        locale: const Locale('zh', 'CN'),
        translations: _SimpleTranslations(),
        getPages: [
          GetPage(
            name: '/player',
            page: () => const Scaffold(body: Text('player-stub')),
          ),
          GetPage(
            name: '/mv',
            page: () => const Scaffold(body: Text('mv-stub')),
          ),
        ],
        home: PlaylistScreen(id: id, name: '测试精选歌单', pic: ''),
      ),
    );
    await _pumpUntilLoaded(tester);
  }

  test('歌曲字段解析与时长格式正确', () {
    expect(formatSongDuration(221000), '03:41');
    expect(formatSongDuration(3661000), '1:01:01');

    final parsed = SongItemStruct.fromJson({
      'hash': 'abc',
      'audio_id': 10,
      'timelen': 180000,
      'name': '张三 - 歌名-特别版 (Remix)',
      'albuminfo': {'name': '测试专辑'},
      'relate_goods': [1, 2, 3],
    });
    expect(parsed.author, '张三');
    expect(parsed.name, '歌名-特别版 (Remix)');
    expect(parsed.album, '测试专辑');
    expect(parsed.is_sq, isTrue);
    expect(parsed.is_hq, isTrue);
  });

  testWidgets('手机横屏 844x390：保持移动端歌单头部与列表且无溢出', (tester) async {
    await pumpPlaylist(tester, const Size(844, 390));

    expect(tester.takeException(), isNull);
    expect(find.text('测试精选歌单'), findsWidgets);
    // 横屏高度有限，滚动后移动端操作区与列表应正常构建
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.textContaining('播放全部'), findsWidgets);
    // 手机横屏使用移动端单行列表（更多按钮为竖向图标）而非桌面宽版表格
    expect(find.byIcon(Icons.more_vert_rounded), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PC 宽屏：分页自动拉全、专辑与时间列正确、重建不重复清空', (tester) async {
    await pumpPlaylist(tester, const Size(1280, 800));

    expect(tester.takeException(), isNull);
    final controller = _controllerOf(tester);
    expect(controller.playlist.length, _kTotalSongs);
    expect(controller.totalCount.value, _kTotalSongs);

    // 专辑列展示真实专辑名，空专辑回退 '-'
    expect(find.text('Album 1'), findsWidgets);
    expect(find.text('-'), findsWidgets);
    // 时间列为 mm:ss，不再出现 00:xx:xx 的小时前缀
    expect(find.text('02:00'), findsWidgets);
    expect(find.text('00:02:00'), findsNothing);
    expect(find.text('播放全部 (135)'), findsWidgets);

    // 多次触发重建后列表不被清空，也不会反复重发请求
    final requestCount = adapter.requestedBeginIdx.length;
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(controller.playlist.length, _kTotalSongs);
    expect(adapter.requestedBeginIdx.length, requestCount);
  });

  testWidgets('PC 宽屏：歌单内搜索与表头点击排序生效', (tester) async {
    await pumpPlaylist(tester, const Size(1280, 800));
    final controller = _controllerOf(tester);

    final searchField = find.byType(TextField).first;
    await tester.enterText(searchField, 'SpecialTarget');
    await tester.pump();
    expect(controller.displayPlaylist.length, 1);
    expect(controller.displayPlaylist.first.name, 'SpecialTarget Song');
    expect(find.text('SpecialTarget Song'), findsWidgets);

    await tester.enterText(searchField, '');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(controller.displayPlaylist.length, _kTotalSongs);

    // 表头「歌手」排序：Amy 最小、Zed 最大，再次点击切换降序
    final authorSortCell = find
        .ancestor(of: find.text('歌手'), matching: find.byType(GestureDetector))
        .first;
    await tester.tap(authorSortCell);
    await tester.pump();
    expect(controller.sortField.value, 'author');
    expect(controller.displayPlaylist.first.author, 'Amy');

    await tester.tap(authorSortCell);
    await tester.pump();
    expect(controller.sortAscending.value, isFalse);
    expect(controller.displayPlaylist.first.author, 'Zed');
  });

  testWidgets('PC 宽屏：更多菜单包含完整操作，分享可复制链接到剪贴板', (tester) async {
    await pumpPlaylist(tester, const Size(1280, 800));

    await tester.tap(find.byIcon(Icons.more_horiz_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('下一首播放'), findsOneWidget);
    expect(find.text('添加到播放队列'), findsOneWidget);
    expect(find.text('收藏到「我喜欢」'), findsOneWidget);
    expect(find.text('播放MV'), findsOneWidget);

    final shareItem = find.widgetWithText(PopupMenuItem<String>, '分享');
    await tester.ensureVisible(shareItem);
    await tester.pumpAndSettle();
    await tester.tap(shareItem, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(clipboardText, isNotNull);
    expect(clipboardText, contains('hash_0'));

    // 关闭分享成功 snackbar 并推进计时器与退场动画
    Get.closeAllSnackbars();
    for (var i = 0; i < 15; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  });

  testWidgets('移动端：紧凑头部、简介展开收起、底部菜单与歌内搜索可用', (tester) async {
    await pumpPlaylist(tester, const Size(390, 844));

    expect(tester.takeException(), isNull);
    final controller = _controllerOf(tester);
    expect(controller.playlist.length, _kTotalSongs);

    // 主播放按钮 + 紧凑列表行（封面缩略图容器存在）
    expect(
      find.ancestor(
        of: find.text('播放全部 (135)').first,
        matching: find.byType(FilledButton),
      ),
      findsWidgets,
    );

    // 简介默认 2 行，展开后无行数限制，可再次收起（无固定像素裁半行）
    final introTextFinder = find
        .descendant(of: find.byType(ExpandText), matching: find.byType(Text))
        .first;
    expect(introTextFinder, findsOneWidget);
    expect(tester.widget<Text>(introTextFinder).maxLines, 2);

    await tester.ensureVisible(find.text('展开'));
    await tester.pump();
    await tester.tap(find.text('展开'));
    await tester.pump();
    expect(tester.widget<Text>(introTextFinder).maxLines, isNull);
    expect(find.text('收起'), findsOneWidget);

    await tester.tap(find.text('收起'));
    await tester.pump();
    expect(tester.widget<Text>(introTextFinder).maxLines, 2);

    // 打开单曲底部操作菜单并关闭
    await tester.tap(find.byIcon(Icons.more_vert_rounded).first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('下一首播放'), findsOneWidget);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('下一首播放'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));

    // 展开移动端歌内搜索并过滤
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, 'SpecialTarget');
    await tester.pump();
    expect(controller.displayPlaylist.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('点击播放立即跳转播放页不等网络取址，快速连点不叠多个播放页', (tester) async {
    await pumpPlaylist(tester, const Size(1280, 800));

    final gate = Completer<void>();
    adapter.playUrlGate = gate;

    // 宽屏行首展示封面 Hero，且封面 Hero tag 随播放页参数传递用于飞行过渡
    final rowInkWell = find
        .ancestor(of: find.text('歌曲 1'), matching: find.byType(InkWell))
        .first;
    final rowHeroFinder = find.descendant(
      of: rowInkWell,
      matching: find.byType(PlayerArtworkHero),
    );
    expect(rowHeroFinder, findsOneWidget);
    final sourceHeroTag = tester.widget<PlayerArtworkHero>(rowHeroFinder).tag;

    // 点击「歌曲 1」，取址请求仍被 gate 挂起，页面已立即跳转到播放页
    await tester.tap(find.text('歌曲 1'));
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(find.text('player-stub'), findsOneWidget);
    expect(Get.currentRoute, '/player');
    final audio = Get.find<AudioService>();
    expect(audio.currentSong.value?.hash, 'hash_1');
    expect(audio.currentIndex.value, 1);
    final playerArgs = ModalRoute.of(
      tester.element(find.text('player-stub')),
    )?.settings.arguments;
    expect(playerArgs, isA<Map<String, dynamic>>());
    expect(
      (playerArgs as Map<String, dynamic>)['artworkHeroTag'],
      sourceHeroTag,
    );

    gate.complete();
    adapter.playUrlGate = null;
    for (var i = 0; i < 25; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('player-stub'), findsOneWidget);

    // 只压入了一个播放页：一次返回即回到歌单
    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('player-stub'), findsNothing);
    expect(find.text('歌曲 1'), findsOneWidget);

    // 回到歌单后模拟同帧连续触发两次不同位置的播放：只压一个路由且以后一次为准
    final playlistController = _controllerOf(tester);
    final music = Get.find<MusicController>();
    final songs = List.of(playlistController.displayPlaylist);
    startPlaylistPlaybackAndOpenPlayer(
      musicController: music,
      songs: songs,
      startIndex: 2,
    );
    startPlaylistPlaybackAndOpenPlayer(
      musicController: music,
      songs: songs,
      startIndex: 3,
    );
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('player-stub'), findsOneWidget);
    expect(audio.currentSong.value?.hash, 'hash_3');

    Get.back();
    await tester.pumpAndSettle();
    expect(find.text('player-stub'), findsNothing);
    expect(find.text('歌曲 1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 12));
  });
}
