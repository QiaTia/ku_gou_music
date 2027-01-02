import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/models/update/update_manifest.dart';
import 'package:ku_gou_music/services/app_update_service.dart';

class _FakeResponse {
  _FakeResponse.json(Object data, {this.status = 200})
    : body = jsonEncode(data),
      bytes = null,
      headers = {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      };

  _FakeResponse.text(this.body)
    : status = 200,
      bytes = null,
      headers = {
        Headers.contentTypeHeader: [Headers.textPlainContentType],
      };

  _FakeResponse.bytes(this.bytes)
    : status = 200,
      body = null,
      headers = {
        Headers.contentTypeHeader: ['application/octet-stream'],
      };

  final int status;
  final String? body;
  final List<int>? bytes;
  final Map<String, List<String>> headers;
}

class _FakeUpdateAdapter implements HttpClientAdapter {
  final Map<String, _FakeResponse> routes = {};
  final List<String> requested = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final url = options.uri.toString();
    requested.add(url);
    final response = routes[url];
    if (response == null) {
      return ResponseBody.fromString(
        jsonEncode({'message': 'Not Found'}),
        404,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (response.bytes != null) {
      return ResponseBody.fromBytes(
        response.bytes!,
        response.status,
        headers: response.headers,
      );
    }
    return ResponseBody.fromString(
      response.body ?? '',
      response.status,
      headers: response.headers,
    );
  }

  @override
  void close({bool force = false}) {}
}

const _windowsAssetName = 'kugou-music-windows-x64.zip';
const _windowsUrlV11 =
    'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.11/kugou-music-windows-x64.zip';
const _windowsUrlV12 =
    'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-windows-x64.zip';
const _checksumUrlV11 =
    'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.11/SHA256SUMS.txt';

Map<String, Object> _assetJson({
  required String name,
  required int size,
  required String sha256,
  required String url,
}) => {'name': name, 'size': size, 'sha256': sha256, 'url': url};

Map<String, Object> _manifestJson({
  required String version,
  required Map<String, Object> assets,
  String notes = '- test change',
}) => {
  'schema': 1,
  'version': version,
  'tag': 'v$version',
  'publishedAt': '2027-01-02T00:00:00Z',
  'releaseNotes': notes,
  'releaseUrl':
      'https://github.com/QiaTia/ku_gou_music/releases/tag/v$version',
  'assets': assets,
};

Map<String, Object> _manifestWithWindows({
  String version = '1.0.12',
  String sha256 = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
  int size = 123,
  String url = _windowsUrlV12,
  String notes = '- test change',
}) => _manifestJson(
  version: version,
  notes: notes,
  assets: {
    UpdatePlatformKeys.windowsX64: _assetJson(
      name: _windowsAssetName,
      size: size,
      sha256: sha256,
      url: url,
    ),
  },
);

Uint8List _buildZip(String exeName) {
  final content = utf8.encode('new-binary');
  final archive = Archive()
    ..addFile(ArchiveFile(exeName, content.length, content));
  return ZipEncoder().encodeBytes(archive);
}

String _executableName() =>
    Platform.resolvedExecutable.replaceAll('\\', '/').split('/').last;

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempRoot;

  setUpAll(() async {
    tempRoot = await Directory.systemTemp.createTemp('kgm_update_service_test_');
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

  Future<AppUpdateService> buildService({
    required _FakeUpdateAdapter adapter,
    String version = '1.0.10',
    String platformKey = UpdatePlatformKeys.windowsX64,
    bool releaseMode = true,
    DateTime Function()? now,
    UpdateProcessRunner? processRunner,
    UpdateProcessStarter? processStarter,
    void Function(int code)? exitApp,
    Directory? updatesDir,
    String? executablePath,
  }) async {
    final dio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      ),
    );
    dio.httpClientAdapter = adapter;
    final dir =
        updatesDir ?? Directory('${tempRoot.path}/updates_${DateTime.now().microsecondsSinceEpoch}');
    final service = AppUpdateService(
      dio: dio,
      versionOverride: version,
      platformKeyOverride: platformKey,
      releaseModeOverride: releaseMode,
      now: now,
      processRunner: processRunner,
      processStarter: processStarter,
      exitApp: exitApp,
      updatesDirLoader: () async => dir,
      executablePathOverride: executablePath,
    );
    await service.init();
    return service;
  }

  group('检测更新', () {
    test('latest.json 命中当前平台资产且版本更新时返回 available', () async {
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(notes: '- 新增自动更新'),
        );
      final service = await buildService(adapter: adapter);

      await service.checkForUpdate(manual: true);

      expect(service.status.value, UpdateStatus.available);
      expect(service.latest.value?.version, '1.0.12');
      expect(service.latest.value?.releaseNotes, '- 新增自动更新');
      expect(service.asset.value?.name, _windowsAssetName);
      expect(service.asset.value?.hasChecksum, isTrue);
      expect(service.currentVersion, '1.0.10');
      expect(service.canInstallInApp, isTrue);
      expect(
        GetStorage(AppUpdateService.boxName).read<String>('lastCheckAt'),
        isNotNull,
      );
    });

    test('语义化版本比较：1.0.10 不会被认为小于 1.0.9', () async {
      final adapter = _FakeUpdateAdapter();
      final service = await buildService(adapter: adapter, version: '1.0.10');

      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        _manifestWithWindows(version: '1.0.9', url: _windowsUrlV11),
      );
      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.upToDate);
      expect(service.latest.value?.version, '1.0.9');

      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        _manifestWithWindows(version: '1.0.10'),
      );
      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.upToDate);

      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        _manifestWithWindows(version: '1.0.11', url: _windowsUrlV11),
      );
      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.available);
      expect(service.latest.value?.version, '1.0.11');
    });

    test('latest.json 缺少当前平台资产时回退 API，跳过缺资产与预发布版本', () async {
      final adapter = _FakeUpdateAdapter();
      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        _manifestJson(
          version: '1.0.12',
          assets: {
            UpdatePlatformKeys.androidArm64: _assetJson(
              name: 'kugou-music-android-arm64.apk',
              size: 10,
              sha256: 'c' * 64,
              url:
                  'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-android-arm64.apk',
            ),
          },
        ),
      );
      adapter.routes[AppUpdateService.releasesApiUrl] = _FakeResponse.json([
        {
          'tag_name': 'v1.0.13-beta.1',
          'draft': false,
          'prerelease': true,
          'html_url': 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.13-beta.1',
          'body': 'prerelease',
          'assets': [
            {
              'name': _windowsAssetName,
              'size': 100,
              'browser_download_url': _windowsUrlV12,
            },
          ],
        },
        {
          'tag_name': 'v1.0.12',
          'draft': false,
          'prerelease': false,
          'html_url': 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.12',
          'body': 'no windows asset',
          'assets': [
            {
              'name': 'kugou-music-android-arm64.apk',
              'size': 10,
              'browser_download_url':
                  'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-android-arm64.apk',
            },
          ],
        },
        {
          'tag_name': 'v1.0.11',
          'draft': false,
          'prerelease': false,
          'html_url': 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.11',
          'body': 'windows release',
          'assets': [
            {
              'name': _windowsAssetName,
              'size': 321,
              'browser_download_url': _windowsUrlV11,
            },
            {
              'name': 'SHA256SUMS.txt',
              'size': 90,
              'browser_download_url': _checksumUrlV11,
            },
          ],
        },
      ]);
      adapter.routes[_checksumUrlV11] = _FakeResponse.text(
        '${'b' * 64}  $_windowsAssetName\n${'d' * 64}  other.zip\n',
      );
      final service = await buildService(adapter: adapter, version: '1.0.10');

      await service.checkForUpdate();

      expect(service.status.value, UpdateStatus.available);
      expect(service.latest.value?.version, '1.0.11');
      expect(service.latest.value?.releaseNotes, 'windows release');
      expect(service.asset.value?.name, _windowsAssetName);
      expect(service.asset.value?.size, 321);
      expect(service.asset.value?.sha256, 'b' * 64);
      expect(adapter.requested, contains(AppUpdateService.releasesApiUrl));
      expect(adapter.requested, contains(_checksumUrlV11));
    });

    test('latest.json 404 时回退 API；API 也失败时给出可读错误', () async {
      final adapter = _FakeUpdateAdapter();
      adapter.routes[AppUpdateService.releasesApiUrl] = _FakeResponse.json(
        [
          {
            'tag_name': 'v1.0.11',
            'draft': false,
            'prerelease': false,
            'html_url': 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.11',
            'body': 'notes',
            'assets': [
              {
                'name': _windowsAssetName,
                'size': 321,
                'browser_download_url': _windowsUrlV11,
              },
            ],
          },
        ],
      );
      final service = await buildService(adapter: adapter);

      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.available);
      expect(service.latest.value?.version, '1.0.11');
      // API 回退且缺少 SHA256SUMS.txt：资产可用但禁止应用内安装
      expect(service.asset.value?.hasChecksum, isFalse);

      adapter.routes[AppUpdateService.releasesApiUrl] = _FakeResponse.json(
        {'message': 'API rate limit exceeded'},
        status: 403,
      );
      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.error);
      expect(service.errorMessage.value, contains('GitHub 接口访问受限'));
    });

    test('API 中没有适用于当前平台的安装包时报错', () async {
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.releasesApiUrl] = _FakeResponse.json([
          {
            'tag_name': 'v1.0.12',
            'draft': false,
            'prerelease': false,
            'assets': [
              {
                'name': 'kugou-music-android-arm64.apk',
                'size': 10,
                'browser_download_url':
                    'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-android-arm64.apk',
              },
            ],
          },
        ]);
      final service = await buildService(adapter: adapter);

      await service.checkForUpdate();

      expect(service.status.value, UpdateStatus.error);
      expect(service.errorMessage.value, '未找到适用于当前平台的安装包');
    });

    test('不支持的平台架构返回 unsupported', () async {
      final adapter = _FakeUpdateAdapter();
      final service = await buildService(adapter: adapter, platformKey: '');

      await service.checkForUpdate();

      expect(service.isSupported, isFalse);
      expect(service.status.value, UpdateStatus.unsupported);
      expect(service.errorMessage.value, '当前设备架构暂无可用安装包');
      expect(adapter.requested, isEmpty);
    });

    test('网络异常映射为可读提示', () async {
      final adapter = _FakeUpdateAdapter();
      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        {'bad': 'data'},
      );
      final service = await buildService(adapter: adapter);

      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.error);
      expect(service.errorMessage.value, '更新信息格式无效');

      // 清单与 API 均返回非法结构时展示解析错误
      final adapter2 = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.text('not-json')
        ..routes[AppUpdateService.releasesApiUrl] = _FakeResponse.text('not-json');
      final service2 = await buildService(adapter: adapter2);
      await service2.checkForUpdate();
      expect(service2.status.value, UpdateStatus.error);
      expect(service2.errorMessage.value, '更新信息格式无效');
    });
  });

  group('自动检查与忽略版本', () {
    test('启动自动检查遵循 24h 节流、设置开关与忽略版本', () async {
      var now = DateTime.utc(2027, 1, 2, 12);
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(),
        );
      final service = await buildService(
        adapter: adapter,
        now: () => now,
      );

      expect(await service.shouldAutoPrompt(), isTrue);
      expect(adapter.requested.length, 1);

      // 24 小时内不重复检查
      expect(await service.shouldAutoPrompt(), isFalse);
      expect(adapter.requested.length, 1);

      // 超过 24 小时再次检查并弹窗
      now = now.add(const Duration(hours: 25));
      expect(await service.shouldAutoPrompt(), isTrue);
      expect(adapter.requested.length, 2);

      // 忽略当前版本后不再自动弹窗，但手动检查仍可见
      service.ignoreCurrentVersion();
      now = now.add(const Duration(hours: 25));
      expect(await service.shouldAutoPrompt(), isFalse);
      expect(adapter.requested.length, 3);
      await service.checkForUpdate(manual: true);
      expect(adapter.requested.length, 4);
      expect(service.status.value, UpdateStatus.available);

      // 关闭自动检查后不再发起请求
      await GetStorage(
        AppUpdateService.settingsBoxName,
      ).write('autoCheckUpdate', 'off');
      now = now.add(const Duration(hours: 25));
      expect(await service.shouldAutoPrompt(), isFalse);
      expect(adapter.requested.length, 4);
    });

    test('非 release 构建不自动检查', () async {
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(),
        );
      final service = await buildService(adapter: adapter, releaseMode: false);

      expect(await service.shouldAutoPrompt(), isFalse);
      expect(adapter.requested, isEmpty);
      expect(service.canInstallInApp, isFalse);
    });
  });

  group('桌面端下载、校验与安装', () {
    test('下载后校验 SHA-256、解压并进入 readyToInstall', () async {
      final zip = _buildZip(_executableName());
      final digest = sha256.convert(zip).toString();
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(sha256: digest, size: zip.length),
        )
        ..routes[_windowsUrlV12] = _FakeResponse.bytes(zip);
      final updatesDir = Directory('${tempRoot.path}/updates_ok');
      final service = await buildService(
        adapter: adapter,
        updatesDir: updatesDir,
      );

      await service.checkForUpdate();
      await service.beginUpdate();

      expect(service.status.value, UpdateStatus.readyToInstall);
      expect(service.progress.value, 1.0);
      final stagedExe = File(
        '${updatesDir.path}${Platform.pathSeparator}1.0.12'
        '${Platform.pathSeparator}staged${Platform.pathSeparator}${_executableName()}',
      );
      expect(await stagedExe.exists(), isTrue);
    });

    test('SHA-256 不匹配时报错且不进入 readyToInstall', () async {
      final zip = _buildZip(_executableName());
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(sha256: 'f' * 64, size: zip.length),
        )
        ..routes[_windowsUrlV12] = _FakeResponse.bytes(zip);
      final updatesDir = Directory('${tempRoot.path}/updates_bad_hash');
      final service = await buildService(
        adapter: adapter,
        updatesDir: updatesDir,
      );

      await service.checkForUpdate();
      await service.beginUpdate();

      expect(service.status.value, UpdateStatus.error);
      expect(service.errorMessage.value, '安装包校验失败，请重试');
      final stagedExe = File(
        '${updatesDir.path}${Platform.pathSeparator}1.0.12'
        '${Platform.pathSeparator}staged${Platform.pathSeparator}${_executableName()}',
      );
      expect(await stagedExe.exists(), isFalse);
    });

    test('缺少校验信息的资产禁止应用内安装', () async {
      final adapter = _FakeUpdateAdapter();
      final service = await buildService(adapter: adapter);
      service.latest.value = UpdateManifest(
        version: '1.0.12',
        tag: 'v1.0.12',
        releaseNotes: '',
        releaseUrl: '',
        assets: {
          UpdatePlatformKeys.windowsX64: const UpdateAsset(
            name: _windowsAssetName,
            size: 10,
            sha256: '',
            url: _windowsUrlV12,
          ),
        },
      );
      service.asset.value = service.latest.value!.assetFor(
        UpdatePlatformKeys.windowsX64,
      );
      service.status.value = UpdateStatus.available;

      await service.beginUpdate();

      expect(service.status.value, UpdateStatus.error);
      expect(service.errorMessage.value, '该版本缺少安装包校验信息，请前往发布页下载');
    });

    test('安装阶段启动 PowerShell 助手并退出应用', () async {
      final zip = _buildZip(_executableName());
      final digest = sha256.convert(zip).toString();
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(sha256: digest, size: zip.length),
        )
        ..routes[_windowsUrlV12] = _FakeResponse.bytes(zip);
      final started = <String>[];
      final args = <List<String>>[];
      int? exitedCode;
      final updatesDir = Directory('${tempRoot.path}/updates_install');
      final service = await buildService(
        adapter: adapter,
        updatesDir: updatesDir,
        processStarter:
            (executable, arguments, {mode = ProcessStartMode.normal}) async {
              started.add(executable);
              args.add(arguments);
            },
        exitApp: (code) => exitedCode = code,
      );

      await service.checkForUpdate();
      await service.beginUpdate();
      expect(service.status.value, UpdateStatus.readyToInstall);

      await service.install();

      expect(started, ['powershell.exe']);
      expect(args.single, contains('-File'));
      expect(args.single, contains('-ParentPid'));
      expect(args.single, contains('$pid'));
      expect(args.single, contains('-StagedDir'));
      expect(args.single, contains('-InstallDir'));
      expect(args.single, contains(_executableName()));
      expect(exitedCode, 0);
      expect(service.status.value, UpdateStatus.installing);
      final script = File(
        '${updatesDir.path}${Platform.pathSeparator}apply_update.ps1',
      );
      expect(await script.exists(), isTrue);
      expect(await script.readAsString(), contains('StagedDir'));
      expect(await script.readAsString(), contains('Move-Directory'));
      expect(await script.readAsString(), contains('Start-OldApp'));
    });

    test('macOS 安装阶段启动助手脚本、传入结果文件并退出应用', () async {
      final zip = _buildZip('KugouMusic');
      final digest = sha256.convert(zip).toString();
      const macUrl =
          'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-macos-arm64.zip';
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestJson(
            version: '1.0.12',
            assets: {
              UpdatePlatformKeys.macosArm64: _assetJson(
                name: 'kugou-music-macos-arm64.zip',
                size: zip.length,
                sha256: digest,
                url: macUrl,
              ),
            },
          ),
        )
        ..routes[macUrl] = _FakeResponse.bytes(zip);
      final started = <String>[];
      final args = <List<String>>[];
      int? exitedCode;
      final updatesDir = Directory('${tempRoot.path}/updates_macos');
      const currentApp = '/Applications/KugouMusic.app';
      final service = await buildService(
        adapter: adapter,
        platformKey: UpdatePlatformKeys.macosArm64,
        updatesDir: updatesDir,
        executablePath: '$currentApp/Contents/MacOS/KugouMusic',
        processRunner: (executable, arguments) async {
          final staged = Directory(arguments.last);
          Directory('${staged.path}${Platform.pathSeparator}KugouMusic.app')
              .createSync(recursive: true);
          return ProcessResult(0, 0, '', '');
        },
        processStarter:
            (executable, arguments, {mode = ProcessStartMode.normal}) async {
              started.add(executable);
              args.add(arguments);
            },
        exitApp: (code) => exitedCode = code,
      );

      await service.checkForUpdate();
      await service.beginUpdate();
      expect(service.status.value, UpdateStatus.readyToInstall);

      await service.install();

      expect(started, ['/bin/sh']);
      expect(exitedCode, 0);
      expect(service.status.value, UpdateStatus.installing);
      final script = File(
        '${updatesDir.path}${Platform.pathSeparator}apply_update.sh',
      );
      expect(await script.exists(), isTrue);
      expect(await script.readAsString(), contains('write_result'));
      expect(args.single[0], script.path);
      expect(args.single[1], '$pid');
      expect(args.single[2], endsWith('KugouMusic.app'));
      expect(args.single[3], currentApp);
      expect(
        args.single[4],
        '${updatesDir.path}${Platform.pathSeparator}update_result.json',
      );
    });
  });

  group('错误重试与更新结果', () {
    test('下载校验失败后重试直接重新执行更新', () async {
      final zip = _buildZip(_executableName());
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
          _manifestWithWindows(sha256: 'f' * 64, size: zip.length),
        )
        ..routes[_windowsUrlV12] = _FakeResponse.bytes(zip);
      final service = await buildService(
        adapter: adapter,
        updatesDir: Directory('${tempRoot.path}/updates_retry_download'),
      );

      await service.checkForUpdate();
      await service.beginUpdate();
      expect(service.status.value, UpdateStatus.error);
      expect(service.failureStage.value, UpdateFailureStage.download);
      final manifestRequests = adapter.requested
          .where((u) => u == AppUpdateService.manifestUrl)
          .length;
      expect(adapter.requested.where((u) => u == _windowsUrlV12).length, 1);

      await service.retry();

      // 重试直接重新下载，而不是重新检查更新
      expect(service.status.value, UpdateStatus.error);
      expect(service.failureStage.value, UpdateFailureStage.download);
      expect(service.errorMessage.value, '安装包校验失败，请重试');
      expect(adapter.requested.where((u) => u == _windowsUrlV12).length, 2);
      expect(
        adapter.requested.where((u) => u == AppUpdateService.manifestUrl).length,
        manifestRequests,
      );
    });

    test('检查更新失败后重试重新检查更新', () async {
      final adapter = _FakeUpdateAdapter()
        ..routes[AppUpdateService.manifestUrl] = _FakeResponse.text('not-json');
      final service = await buildService(adapter: adapter);

      await service.checkForUpdate();
      expect(service.status.value, UpdateStatus.error);
      expect(service.failureStage.value, UpdateFailureStage.check);

      adapter.routes[AppUpdateService.manifestUrl] = _FakeResponse.json(
        _manifestWithWindows(),
      );
      await service.retry();

      expect(service.status.value, UpdateStatus.available);
      expect(service.failureStage.value, UpdateFailureStage.check);
      expect(
        adapter.requested.where((u) => u == AppUpdateService.manifestUrl).length,
        2,
      );
    });

    test('启动时读取并清理上次更新结果，失败时返回原因', () async {
      final adapter = _FakeUpdateAdapter();
      final updatesDir = Directory('${tempRoot.path}/updates_result')
        ..createSync(recursive: true);
      final resultFile = File(
        '${updatesDir.path}${Platform.pathSeparator}update_result.json',
      );
      // 上次更新成功后的残留结果文件应被静默清理
      await resultFile.writeAsString(
        jsonEncode({'status': 'success', 'message': ''}),
      );
      final service = await buildService(
        adapter: adapter,
        updatesDir: updatesDir,
      );

      expect(await service.consumeUpdateFailure(), isNull);
      expect(await resultFile.exists(), isFalse);

      // 无结果文件时不报错
      expect(await service.consumeUpdateFailure(), isNull);

      // 失败结果返回原因并清理文件
      await resultFile.writeAsString(
        jsonEncode({'status': 'failed', 'message': 'Replace failed: locked'}),
      );
      expect(await service.consumeUpdateFailure(), 'Replace failed: locked');
      expect(await resultFile.exists(), isFalse);
    });

    test('非桌面平台不读取更新结果文件', () async {
      final adapter = _FakeUpdateAdapter();
      final updatesDir = Directory('${tempRoot.path}/updates_result_android')
        ..createSync(recursive: true);
      final resultFile = File(
        '${updatesDir.path}${Platform.pathSeparator}update_result.json',
      );
      await resultFile.writeAsString(
        jsonEncode({'status': 'failed', 'message': 'boom'}),
      );
      final service = await buildService(
        adapter: adapter,
        platformKey: UpdatePlatformKeys.androidArm64,
        updatesDir: updatesDir,
      );

      expect(await service.consumeUpdateFailure(), isNull);
      expect(await resultFile.exists(), isTrue);
    });
  });

  group('清单与模型解析', () {
    test('版本号解析支持 v 前缀与 +build 后缀', () {
      expect(parseUpdateVersion('v1.0.10')?.toString(), '1.0.10');
      expect(parseUpdateVersion('1.2.3+45')?.toString(), '1.2.3');
      expect(parseUpdateVersion('release-1.0.0'), isNull);
      expect(parseUpdateVersion(''), isNull);
    });

    test('清单格式与资产名校验', () {
      expect(UpdateManifest.fromJson({'schema': 2}), isNull);
      expect(
        UpdateManifest.fromJson({
          'schema': 1,
          'version': 'bad',
          'assets': <String, Object>{},
        }),
        isNull,
      );
      final manifest = UpdateManifest.fromJson({
        'schema': 1,
        'version': 'v1.0.12',
        'tag': 'v1.0.12',
        'releaseNotes': 'notes',
        'releaseUrl': 'https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.12',
        'assets': {
          // 文件名与平台约定不一致，应被拒绝
          UpdatePlatformKeys.windowsX64: _assetJson(
            name: 'other.zip',
            size: 10,
            sha256: 'a' * 64,
            url: _windowsUrlV12,
          ),
          // SHA-256 非法，应被忽略
          UpdatePlatformKeys.androidArm64: _assetJson(
            name: 'kugou-music-android-arm64.apk',
            size: 10,
            sha256: 'not-a-sha',
            url:
                'https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.12/kugou-music-android-arm64.apk',
          ),
        },
      });
      expect(manifest, isNotNull);
      expect(manifest!.version, '1.0.12');
      expect(manifest.parsedVersion.toString(), '1.0.12');
      expect(manifest.assetFor(UpdatePlatformKeys.windowsX64), isNull);
      expect(manifest.assetFor(UpdatePlatformKeys.androidArm64), isNull);
      expect(manifest.assetFor('linux-x64'), isNull);
    });

    test('资产 JSON 拒绝路径穿越与非 https 地址', () {
      expect(
        UpdateAsset.fromJson({
          'name': '../evil.zip',
          'size': 10,
          'sha256': 'a' * 64,
          'url': _windowsUrlV12,
        }),
        isNull,
      );
      expect(
        UpdateAsset.fromJson({
          'name': _windowsAssetName,
          'size': 10,
          'sha256': 'a' * 64,
          'url': 'http://example.com/a.zip',
        }),
        isNull,
      );
      expect(
        UpdateAsset.fromJson({
          'name': _windowsAssetName,
          'size': 0,
          'sha256': 'a' * 64,
          'url': _windowsUrlV12,
        }),
        isNull,
      );
    });
  });
}
