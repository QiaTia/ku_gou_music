import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/controllers/music_controller.dart';
import 'package:ku_gou_music/services/audio_service.dart';
import 'package:ku_gou_music/services/song_cache_service.dart';
import 'package:ku_gou_music/services/play_history_service.dart';
import 'package:ku_gou_music/views/home/pc/recently/recently.controller.dart';
import 'package:ku_gou_music/views/home/pc/recently/recently.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RecentlyController controller;

  setUpAll(() async {
    // 模拟 path_provider 平台通道，使用独立临时目录避免并行测试争用同一 GetStorage.gs 文件锁
    final tempDir = await Directory.systemTemp.createTemp('kgm_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );
    await GetStorage.init();
  });

  setUp(() async {
    // 注册依赖（顺序：SongCacheService -> AudioService -> MusicController）
    if (!Get.isRegistered<SongCacheService>()) {
      Get.put(SongCacheService());
    }
    if (!Get.isRegistered<AudioService>()) {
      Get.put(AudioService());
    }
    if (!Get.isRegistered<MusicController>()) {
      Get.put(MusicController());
    }
    if (!Get.isRegistered<LocalRouterController>()) {
      Get.put(
        LocalRouterController(
          initialRoute: '/',
          routes: {'/': (context) => const SizedBox.shrink()},
        ),
      );
    }

    final service = PlayHistoryService();
    await service.clearAll();

    controller = RecentlyController();
    Get.put(controller);
  });

  tearDown(() async {
    Get.delete<RecentlyController>();
    final service = PlayHistoryService();
    await service.clearAll();
  });

  group('RecentlyPage Widget Tests', () {
    testWidgets('页面应该显示Tab栏', (WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 验证Tab文字存在
      expect(find.text('歌曲'), findsOneWidget);
      expect(find.text('歌单'), findsOneWidget);
      expect(find.text('专辑'), findsOneWidget);
    });

    testWidgets('空状态应该显示提示文字', (WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 验证空状态提示
      expect(find.text('暂无最近播放的歌曲'), findsOneWidget);
    });

    testWidgets('点击Tab应该切换内容', (WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 点击"歌单"Tab
      await tester.tap(find.text('歌单'));
      await tester.pumpAndSettle();

      // 验证切换到歌单Tab
      expect(find.text('暂无最近播放的歌单'), findsOneWidget);

      // 点击"专辑"Tab
      await tester.tap(find.text('专辑'));
      await tester.pumpAndSettle();

      // 验证切换到专辑Tab
      expect(find.text('暂无最近播放的专辑'), findsOneWidget);
    });

    testWidgets('点击编辑按钮应该进入编辑模式', (WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 点击编辑按钮
      final editButton = find.byIcon(Icons.edit_outlined);
      expect(editButton, findsOneWidget);

      await tester.tap(editButton);
      await tester.pumpAndSettle();

      // 验证进入编辑模式（应该显示"完成"按钮）
      expect(find.text('完成'), findsOneWidget);
    });

    testWidgets('编辑模式下应该显示全选按钮', (WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 进入编辑模式
      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();

      // 验证全选按钮存在
      expect(find.text('全选'), findsOneWidget);
    });

    testWidgets('有歌曲时应该显示歌曲列表', (WidgetTester tester) async {
      // 添加测试数据
      final service = PlayHistoryService();
      await service.addSong(
        SongPlayHistory(
          id: '1',
          name: '测试歌曲',
          cover: 'cover.jpg',
          playTime: DateTime.now().millisecondsSinceEpoch,
          hash: 'hash1',
          author: '测试歌手',
        ),
      );
      controller.loadHistory();

      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 验证歌曲名称显示
      expect(find.text('测试歌曲'), findsOneWidget);
      expect(find.text('测试歌手'), findsOneWidget);

      // 卸载组件树并推进时间以触发图片缓存清理定时器，避免测试结束残留 Timer
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 12));
    });

    testWidgets('有歌单时应该显示歌单列表', (WidgetTester tester) async {
      // 添加测试数据
      final service = PlayHistoryService();
      await service.addPlaylist(
        PlaylistPlayHistory(
          id: 'pl1',
          name: '测试歌单',
          cover: 'cover.jpg',
          playTime: DateTime.now().millisecondsSinceEpoch,
          nickname: '测试用户',
          songCount: 10,
        ),
      );
      controller.loadHistory();

      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 切换到歌单Tab
      await tester.tap(find.text('歌单'));
      await tester.pumpAndSettle();

      // 验证歌单信息显示
      expect(find.text('测试歌单'), findsOneWidget);
      expect(find.text('by 测试用户'), findsOneWidget);
    });

    testWidgets('有专辑时应该显示专辑列表', (WidgetTester tester) async {
      // 添加测试数据
      final service = PlayHistoryService();
      await service.addAlbum(
        AlbumPlayHistory(
          id: 'album1',
          name: '测试专辑',
          cover: 'cover.jpg',
          playTime: DateTime.now().millisecondsSinceEpoch,
          singerName: '测试歌手',
          songCount: 12,
        ),
      );
      controller.loadHistory();

      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      // 切换到专辑Tab
      await tester.tap(find.text('专辑'));
      await tester.pumpAndSettle();

      // 验证专辑信息显示
      expect(find.text('测试专辑'), findsOneWidget);
      expect(find.text('测试歌手'), findsOneWidget);
    });

    testWidgets('编辑模式复选框与已选计数实时刷新，同 id 歌曲删除互不影响', (WidgetTester tester) async {
      final service = PlayHistoryService();
      final now = DateTime.now().millisecondsSinceEpoch;
      await service.addSong(
        SongPlayHistory(
          id: '0',
          name: '第一首',
          cover: '',
          playTime: now - 1000,
          hash: 'hashFirst',
          author: '歌手甲',
        ),
      );
      await service.addSong(
        SongPlayHistory(
          id: '0',
          name: '第二首',
          cover: '',
          playTime: now,
          hash: 'hashSecond',
          author: '歌手乙',
        ),
      );
      controller.loadHistory();

      await tester.pumpWidget(const GetMaterialApp(home: RecentlyPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();

      // 点选「第一首」后复选框立即刷新（旧实现复选框选中态不更新）
      await tester.tap(find.text('第一首'));
      await tester.pumpAndSettle();
      expect(controller.selectedIds, <String>{'song:hashFirst'});
      expect(find.text('1 项已选'), findsWidgets);
      var checked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((c) => c.value == true)
          .length;
      expect(checked, 1);

      // 全选 / 取消全选实时生效
      await tester.tap(find.text('全选'));
      await tester.pumpAndSettle();
      expect(controller.selectedIds.length, 2);
      expect(find.text('取消全选'), findsOneWidget);
      checked = tester
          .widgetList<Checkbox>(find.byType(Checkbox))
          .where((c) => c.value == true)
          .length;
      expect(checked, 2);

      await tester.tap(find.text('取消全选'));
      await tester.pumpAndSettle();
      expect(controller.selectedIds, isEmpty);

      // 只删选中的「第一首」，同为 id='0' 的「第二首」保留在列表和存储里
      await tester.tap(find.text('第一首'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      await tester.pumpAndSettle();
      expect(find.text('确定要删除选中的 1 个项目吗？'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('删除'),
        ),
      );
      await tester.pumpAndSettle();

      expect(controller.songHistory.length, 1);
      expect(controller.songHistory.first.name, '第二首');
      final stored = service.getSongs();
      expect(stored.length, 1);
      expect(stored.first.hash, 'hashSecond');
    });

    test('按日分组排序、相对时间与双单位时长格式化正确', () {
      final now = DateTime(2026, 5, 20, 12, 0);
      SongPlayHistory song(String id, DateTime time) => SongPlayHistory(
        id: id,
        name: '歌$id',
        cover: '',
        playTime: time.millisecondsSinceEpoch,
        hash: 'h$id',
        author: '作者',
      );
      final songs = [
        song('older', DateTime(2026, 5, 10, 8)),
        song('yesterday', DateTime(2026, 5, 19, 22)),
        song('today2', DateTime(2026, 5, 20, 11, 50)),
        song('today1', DateTime(2026, 5, 20, 9)),
      ];

      final groups = groupSongHistoryByDay(songs, now: now);
      expect(groups.map((g) => g.label).toList(), ['今天', '昨天', '2026-05-10']);
      expect(groups.first.items.map((s) => s.id).toList(), [
        'today2',
        'today1',
      ]);

      expect(
        formatHistoryRelativeTime(now.millisecondsSinceEpoch - 30000, now: now),
        '刚刚',
      );
      expect(
        formatHistoryRelativeTime(
          now.millisecondsSinceEpoch - 5 * 60000,
          now: now,
        ),
        '5分钟前',
      );
      expect(
        formatHistoryRelativeTime(
          now.millisecondsSinceEpoch - 3 * 3600000,
          now: now,
        ),
        '3小时前',
      );
      expect(
        formatHistoryRelativeTime(
          now.millisecondsSinceEpoch - 2 * 86400000,
          now: now,
        ),
        '2天前',
      );
      expect(formatHistoryDuration(269000), '4:29');
      expect(formatHistoryDuration(0), '');
      expect(formatHistoryDuration(3661000), '61:01');
    });

    testWidgets('320/360 窄屏与横屏矮屏在列表和编辑模式下均无溢出', (WidgetTester tester) async {
      final service = PlayHistoryService();
      final now = DateTime.now().millisecondsSinceEpoch;
      for (var i = 0; i < 12; i++) {
        await service.addSong(
          SongPlayHistory(
            id: '$i',
            name: '很长的歌曲名称用来测试省略号不溢出的情况第$i首',
            cover: '',
            playTime: now - i * 3600000,
            hash: 'h_overflow_$i',
            author: '很长的歌手名字组合测试$i',
            timelen: 200000,
          ),
        );
      }
      await service.addPlaylist(
        PlaylistPlayHistory(
          id: 'pl_overflow',
          name: '测试歌单名称很长很长的情况',
          cover: '',
          playTime: now,
          songCount: 88,
        ),
      );
      await service.addAlbum(
        AlbumPlayHistory(
          id: 'al_overflow',
          name: '专辑名称也很长很长的情况',
          cover: '',
          playTime: now,
          singerName: '歌手名字',
          songCount: 10,
        ),
      );
      controller.loadHistory();

      final overflow = <String>[];
      final origError = FlutterError.onError;
      FlutterError.onError = (details) {
        overflow.add(details.exception.toString());
        origError?.call(details);
      };
      addTearDown(() => FlutterError.onError = origError);
      addTearDown(tester.view.reset);

      for (final size in [
        const Size(320, 740),
        const Size(360, 800),
        const Size(700, 380),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          GetMaterialApp(
            theme: size.height < 500 ? ThemeData.dark() : ThemeData.light(),
            home: const RecentlyPage(),
          ),
        );
        await tester.pumpAndSettle();

        for (final label in ['歌曲', '歌单', '专辑']) {
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$size $label');
        }

        await tester.tap(find.text('歌曲'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.edit_outlined));
        await tester.pumpAndSettle();
        expect(find.text('全选'), findsOneWidget);

        final songText = find.textContaining('很长的歌曲名称').first;
        await tester.ensureVisible(songText);
        await tester.pumpAndSettle();
        await tester.tap(songText);
        await tester.pumpAndSettle();
        expect(controller.selectedIds.length, 1);

        await tester.tap(find.text('完成'));
        await tester.pumpAndSettle();
      }

      expect(
        overflow.where((m) => m.contains('overflowed')).toList(),
        isEmpty,
        reason: overflow.join('\n'),
      );
    });

    testWidgets('PC 底部播放条存在时页头与底部删除按钮均可见可用', (WidgetTester tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final service = PlayHistoryService();
      await service.addSong(
        SongPlayHistory(
          id: '42',
          name: '待删除的歌曲',
          cover: '',
          playTime: DateTime.now().millisecondsSinceEpoch,
          hash: 'hashToDelete',
          author: '歌手',
        ),
      );
      controller.loadHistory();

      // 模拟桌面壳层：内容区延伸至底部 80px 播放条下方，播放条悬浮在上层
      await tester.pumpWidget(
        GetMaterialApp(
          home: Stack(
            children: [
              Positioned.fill(child: const RecentlyPage()),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 80,
                child: ColoredBox(
                  color: Colors.black,
                  child: SizedBox.expand(),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.edit_outlined));
      await tester.pumpAndSettle();

      final headerDeleteWrap = find.byKey(
        const ValueKey('recentlyHeaderDeleteButton'),
      );
      final headerDeleteBtn = find.descendant(
        of: headerDeleteWrap,
        matching: find.byType(TextButton),
      );
      expect(headerDeleteWrap, findsOneWidget);
      expect(tester.widget<TextButton>(headerDeleteBtn).onPressed, isNull);

      // 底部删除按钮整条位于 80px 播放条上方（不被遮挡），初始未选中时禁用
      final bottomDelete = find.widgetWithText(FilledButton, '删除');
      expect(bottomDelete, findsOneWidget);
      expect(tester.getRect(bottomDelete).bottom, lessThanOrEqualTo(720));

      // 选中歌曲后页头删除按钮立即可用，点击经确认删除成功
      await tester.tap(find.text('待删除的歌曲'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextButton>(headerDeleteBtn).onPressed, isNotNull);

      await tester.tap(headerDeleteBtn);
      await tester.pumpAndSettle();
      expect(find.text('确定要删除选中的 1 个项目吗？'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('删除'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待删除的歌曲'), findsNothing);
      expect(service.getSongs(), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
