import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/models/update/update_manifest.dart';
import 'package:ku_gou_music/services/app_update_service.dart';
import 'package:ku_gou_music/views/settings/update_dialog.dart';

Future<void> _pumpFrames(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

// GetStorage 在 flush 后会异步写 .bak 备份文件，可能与递归删除临时目录竞争。
Future<void> _deleteTempDir(Directory dir) async {
  for (var i = 0; i < 20; i++) {
    try {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }
}

const _windowsUrl =
    'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-windows-x64.zip';

UpdateAsset _asset() => const UpdateAsset(
  name: 'kugou-music-windows-x64.zip',
  size: 1024,
  sha256:
      'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  url: _windowsUrl,
);

UpdateManifest _manifest() => UpdateManifest(
  version: '1.0.12',
  tag: 'v1.0.12',
  releaseNotes: '- 新增自动检测更新\n- 修复若干问题',
  releaseUrl: 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.12',
  assets: {UpdatePlatformKeys.windowsX64: _asset()},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;

  setUpAll(() async {
    tempRoot = await Directory.systemTemp.createTemp('kgm_update_dialog_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => tempRoot.path,
        );
    await GetStorage.init(AppUpdateService.boxName);
    await GetStorage.init(AppUpdateService.settingsBoxName);
  });

  tearDownAll(() async {
    await _deleteTempDir(tempRoot);
  });

  setUp(() async {
    await GetStorage(AppUpdateService.boxName).erase();
    await GetStorage(AppUpdateService.settingsBoxName).erase();
  });

  Future<AppUpdateService> buildService() async {
    final service = AppUpdateService(
      dio: Dio(),
      versionOverride: '1.0.10',
      platformKeyOverride: UpdatePlatformKeys.windowsX64,
      releaseModeOverride: true,
      updatesDirLoader: () async => tempRoot,
    );
    await service.init();
    return service;
  }

  Future<void> openDialog(
    WidgetTester tester,
    AppUpdateService service,
  ) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () =>
                    showUpdateDialog(service: service, manual: false),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await _pumpFrames(tester);
  }

  testWidgets('available 状态展示版本与更新内容，忽略版本后关闭弹窗', (tester) async {
    final service = await buildService();
    service.latest.value = _manifest();
    service.asset.value = _asset();
    service.status.value = UpdateStatus.available;

    await openDialog(tester, service);

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('v1.0.10'), findsOneWidget);
    expect(find.text('v1.0.12'), findsOneWidget);
    expect(find.text('更新内容'), findsOneWidget);
    expect(find.textContaining('- 新增自动检测更新'), findsOneWidget);
    expect(find.text('忽略此版本'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
    expect(find.text('前往发布页'), findsOneWidget);
    expect(find.text('立即更新'), findsOneWidget);

    await tester.tap(find.text('忽略此版本'));
    await _pumpFrames(tester);

    expect(find.byType(UpdateDialog), findsNothing);
    expect(
      GetStorage(AppUpdateService.boxName).read<String>('ignoredVersion'),
      '1.0.12',
    );
  });

  testWidgets('upToDate 状态展示当前版本并可关闭', (tester) async {
    final service = await buildService();
    service.status.value = UpdateStatus.upToDate;

    await openDialog(tester, service);

    expect(find.text('已是最新版本'), findsOneWidget);
    expect(find.text('当前已是最新版本'), findsOneWidget);
    expect(find.text('v1.0.10'), findsOneWidget);

    await tester.tap(find.text('确定'));
    await _pumpFrames(tester);
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('checking 状态展示加载提示', (tester) async {
    final service = await buildService();
    service.status.value = UpdateStatus.checking;

    await openDialog(tester, service);

    expect(find.text('正在检查更新'), findsOneWidget);
    expect(find.text('正在检查更新…'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('downloading 状态展示进度与百分比', (tester) async {
    final service = await buildService();
    service.latest.value = _manifest();
    service.asset.value = _asset();
    service.progress.value = 0.42;
    service.status.value = UpdateStatus.downloading;

    await openDialog(tester, service);

    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('42%'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
  });

  testWidgets('readyToInstall 状态展示重启更新按钮', (tester) async {
    final service = await buildService();
    service.latest.value = _manifest();
    service.asset.value = _asset();
    service.status.value = UpdateStatus.readyToInstall;

    await openDialog(tester, service);

    expect(find.text('更新已就绪'), findsOneWidget);
    expect(find.text('更新包已下载并校验通过，重启应用后完成安装。'), findsOneWidget);
    expect(find.text('立即重启更新'), findsOneWidget);
    expect(find.text('稍后'), findsOneWidget);
  });

  testWidgets('error 状态展示错误信息与重试/发布页操作', (tester) async {
    final service = await buildService();
    service.errorMessage.value = '网络连接失败，请检查网络后重试';
    service.status.value = UpdateStatus.error;

    await openDialog(tester, service);

    expect(find.text('检查更新失败'), findsOneWidget);
    expect(find.text('网络连接失败，请检查网络后重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('前往发布页'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await _pumpFrames(tester);
    expect(find.byType(UpdateDialog), findsNothing);
  });

  testWidgets('error 状态按失败阶段显示对应标题', (tester) async {
    final service = await buildService();
    service.errorMessage.value = '安装包校验失败，请重试';
    service.failureStage.value = UpdateFailureStage.download;
    service.status.value = UpdateStatus.error;

    await openDialog(tester, service);

    expect(find.text('下载更新失败'), findsOneWidget);
    expect(find.text('安装包校验失败，请重试'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);

    service.errorMessage.value = '安装更新失败，请前往发布页手动下载';
    service.failureStage.value = UpdateFailureStage.install;
    await _pumpFrames(tester, 2);

    expect(find.text('安装更新失败'), findsOneWidget);
    expect(find.text('安装更新失败，请前往发布页手动下载'), findsOneWidget);
  });

  testWidgets('available 状态缺少校验信息时禁用立即更新', (tester) async {
    final service = await buildService();
    service.latest.value = UpdateManifest(
      version: '1.0.12',
      tag: 'v1.0.12',
      releaseNotes: '',
      releaseUrl: '',
      assets: {
        UpdatePlatformKeys.windowsX64: const UpdateAsset(
          name: 'kugou-music-windows-x64.zip',
          size: 1024,
          sha256: '',
          url: _windowsUrl,
        ),
      },
    );
    service.asset.value = service.latest.value!.assetFor(
      UpdatePlatformKeys.windowsX64,
    );
    service.status.value = UpdateStatus.available;

    await openDialog(tester, service);

    expect(find.text('该版本缺少安装包校验信息，请前往发布页下载'), findsOneWidget);
    final button = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '立即更新'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('unsupported 状态展示原因', (tester) async {
    final service = await buildService();
    service.errorMessage.value = '当前设备架构暂无可用安装包';
    service.status.value = UpdateStatus.unsupported;

    await openDialog(tester, service);

    expect(find.text('无法检查更新'), findsOneWidget);
    expect(find.text('当前设备架构暂无可用安装包'), findsOneWidget);
    expect(find.text('前往发布页'), findsOneWidget);
  });
}
