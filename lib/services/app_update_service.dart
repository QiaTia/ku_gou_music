import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:ku_gou_music/models/update/update_manifest.dart';
import 'package:ota_update/ota_update.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pub_semver/pub_semver.dart';

enum UpdateStatus {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  verifying,
  readyToInstall,
  installing,
  error,
  unsupported,
}

/// 失败阶段：决定弹窗标题以及「重试」是重新检查更新还是重新执行更新
enum UpdateFailureStage { check, download, install }

class UpdateException implements Exception {
  UpdateException(this.message);

  final String message;

  @override
  String toString() => message;
}

typedef UpdateProcessStarter =
    Future<void> Function(
      String executable,
      List<String> arguments, {
      ProcessStartMode mode,
    });

typedef UpdateProcessRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> arguments,
    );

typedef UpdateUrlOpener = Future<void> Function(String url);

/// 应用更新服务：从 GitHub Releases 检测更新、下载校验并分发到各平台安装流程。
///
/// - 检测主路径：读取 Release 附件 `latest.json`（无 API 限流），失败或缺少当前平台资产时
///   回退 GitHub REST API 扫描历史 Release。
/// - 桌面端（Windows 便携 ZIP / macOS .app ZIP）：应用内下载、SHA-256 校验、解压到暂存目录，
///   退出后由 `assets/update/` 下的助手脚本替换安装目录并重启。
/// - Android：交给 `ota_update` 下载并调起系统安装。
/// - iOS / Linux 不支持，设置项隐藏。
class AppUpdateService extends GetxService {
  static const String repoOwner = 'QiaTia';
  static const String repoName = 'ku_gou_music';
  static const String manifestUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest/download/latest.json';
  static const String releasesApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases?per_page=10';
  static const String releasesPageUrl =
      'https://github.com/$repoOwner/$repoName/releases';

  static const String boxName = 'update';
  static const String settingsBoxName = 'app_settings';

  static const Duration checkInterval = Duration(hours: 24);
  static const String _envVersion = String.fromEnvironment('APP_VERSION');

  AppUpdateService({
    Dio? dio,
    GetStorage? updateBox,
    GetStorage? settingsBox,
    Future<String> Function()? versionLoader,
    DateTime Function()? now,
    UpdateProcessStarter? processStarter,
    UpdateProcessRunner? processRunner,
    UpdateUrlOpener? openUrl,
    void Function(int code)? exitApp,
    Future<Directory> Function()? updatesDirLoader,
    String? platformKeyOverride,
    String? versionOverride,
    bool? releaseModeOverride,
    String? executablePathOverride,
  }) : _dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 10),
               receiveTimeout: const Duration(seconds: 20),
               sendTimeout: const Duration(seconds: 10),
               followRedirects: true,
               headers: {'User-Agent': _userAgent},
             ),
           ),
       _updateBox = updateBox,
       _settingsBox = settingsBox,
       _versionLoader = versionLoader,
       _now = now ?? DateTime.now,
       _processStarter =
           processStarter ??
           ((executable, arguments, {mode = ProcessStartMode.normal}) async {
             await Process.start(executable, arguments, mode: mode);
           }),
       _processRunner =
           processRunner ??
           ((executable, arguments) => Process.run(executable, arguments)),
       _openUrl = openUrl ?? _defaultOpenUrl,
       _exitApp = exitApp ?? exit,
       _updatesDirLoader = updatesDirLoader,
       _platformKeyOverride = platformKeyOverride,
       _versionOverride = versionOverride,
       _releaseMode = releaseModeOverride ?? kReleaseMode,
       _executablePathOverride = executablePathOverride;

  static const String _userAgent = 'ku_gou_music-updater';

  final Dio _dio;
  final GetStorage? _updateBox;
  final GetStorage? _settingsBox;
  final Future<String> Function()? _versionLoader;
  final DateTime Function() _now;
  final UpdateProcessStarter _processStarter;
  final UpdateProcessRunner _processRunner;
  final UpdateUrlOpener _openUrl;
  final void Function(int code) _exitApp;
  final Future<Directory> Function()? _updatesDirLoader;
  final String? _platformKeyOverride;
  final String? _versionOverride;
  final bool _releaseMode;
  final String? _executablePathOverride;

  String get _executablePath =>
      _executablePathOverride ?? Platform.resolvedExecutable;

  late GetStorage _box;
  late GetStorage _settings;

  bool _initialized = false;
  String _currentVersion = '';
  String? _platformKey;
  Directory? _stagedDir;
  CancelToken? _downloadCancelToken;
  StreamSubscription<OtaEvent>? _otaSubscription;

  final Rx<UpdateStatus> status = UpdateStatus.idle.obs;
  final Rxn<UpdateManifest> latest = Rxn<UpdateManifest>();
  final Rxn<UpdateAsset> asset = Rxn<UpdateAsset>();
  final RxDouble progress = 0.0.obs;
  final RxString errorMessage = ''.obs;
  final Rx<UpdateFailureStage> failureStage = UpdateFailureStage.check.obs;

  /// 当前版本号：CI 通过 `--dart-define=APP_VERSION` 注入，本地开发回退 package_info_plus
  String get currentVersion => _currentVersion;

  /// 当前平台对应的资产 key；null 表示平台或架构不受支持
  String? get platformKey => _platformKey;

  bool get isSupported => _platformKey != null;

  bool get isAndroidSupported => _platformKey == UpdatePlatformKeys.androidArm64;

  bool get isDesktopSupported =>
      _platformKey == UpdatePlatformKeys.windowsX64 ||
      _platformKey == UpdatePlatformKeys.macosArm64;

  /// 当前构建是否允许应用内安装（release 构建且平台受支持）
  bool get canInstallInApp => _releaseMode && isSupported;

  bool get _osSupported =>
      _platformKeyOverride != null ||
      Platform.isAndroid ||
      Platform.isWindows ||
      Platform.isMacOS;

  Future<void> init() async {
    if (_initialized) return;
    _box = _updateBox ?? GetStorage(boxName);
    _settings = _settingsBox ?? GetStorage(settingsBoxName);
    await _loadVersion();
    _platformKey = _resolvePlatformKey();
    _initialized = true;
  }

  @override
  void onClose() {
    _otaSubscription?.cancel();
    _otaSubscription = null;
    _downloadCancelToken?.cancel('dispose');
    _downloadCancelToken = null;
    super.onClose();
  }

  // ==================== 平台与版本 ====================

  String? _resolvePlatformKey() {
    final override = _platformKeyOverride;
    if (override != null) return override.isEmpty ? null : override;
    if (Platform.isAndroid) {
      return Abi.current() == Abi.androidArm64
          ? UpdatePlatformKeys.androidArm64
          : null;
    }
    if (Platform.isWindows) return UpdatePlatformKeys.windowsX64;
    if (Platform.isMacOS) {
      return Abi.current() == Abi.macosArm64
          ? UpdatePlatformKeys.macosArm64
          : null;
    }
    return null;
  }

  Future<void> _loadVersion() async {
    var raw = _versionOverride ?? _envVersion;
    if (raw.trim().isEmpty) {
      try {
        raw = _versionLoader != null
            ? await _versionLoader()
            : (await PackageInfo.fromPlatform()).version;
      } catch (e) {
        debugPrint('[Update] failed to load app version: $e');
        raw = '0.0.0';
      }
    }
    final parsed = parseUpdateVersion(raw);
    _currentVersion = parsed?.toString() ?? '0.0.0';
  }

  // ==================== 检测更新 ====================

  /// 启动延迟自动检查：release 构建 + 设置开启 + 24h 节流 + 未被忽略时返回 true。
  Future<bool> shouldAutoPrompt() async {
    if (!_initialized) await init();
    if (!_releaseMode) return false;
    if (!_osSupported || !isSupported) return false;
    final autoCheck = _settings.read<String>('autoCheckUpdate') ?? 'on';
    if (autoCheck != 'on') return false;
    final lastRaw = _box.read<String>('lastCheckAt');
    final last = lastRaw == null ? null : DateTime.tryParse(lastRaw);
    if (last != null &&
        _now().toUtc().difference(last.toUtc()) < checkInterval) {
      return false;
    }
    await checkForUpdate(manual: false);
    if (status.value != UpdateStatus.available) return false;
    return _box.read<String>('ignoredVersion') != latest.value?.version;
  }

  /// 检查更新。[manual] 为 false 时（自动检查）调用方静默处理错误。
  Future<void> checkForUpdate({bool manual = true}) async {
    if (!_initialized) await init();
    final current = status.value;
    if (current == UpdateStatus.checking ||
        current == UpdateStatus.downloading ||
        current == UpdateStatus.verifying ||
        current == UpdateStatus.readyToInstall ||
        current == UpdateStatus.installing) {
      return;
    }
    errorMessage.value = '';
    failureStage.value = UpdateFailureStage.check;
    latest.value = null;
    asset.value = null;
    _stagedDir = null;
    if (!_osSupported) {
      _setUnsupported('当前平台不支持应用内更新');
      return;
    }
    if (_platformKey == null) {
      _setUnsupported('当前设备架构暂无可用安装包');
      return;
    }
    status.value = UpdateStatus.checking;
    try {
      final manifest = await _resolveManifest();
      final candidate = manifest.parsedVersion;
      final currentVersion = parseUpdateVersion(_currentVersion);
      if (candidate == null) throw UpdateException('更新信息格式无效');
      latest.value = manifest;
      asset.value = manifest.assetFor(_platformKey!);
      if (currentVersion == null || candidate > currentVersion) {
        status.value = UpdateStatus.available;
      } else {
        status.value = UpdateStatus.upToDate;
      }
      _box.write('lastCheckAt', _now().toUtc().toIso8601String());
    } catch (e) {
      latest.value = null;
      asset.value = null;
      status.value = UpdateStatus.error;
      errorMessage.value = _friendlyError(e);
      debugPrint('[Update] check failed: $e');
    }
  }

  /// 出错后重试：下载/安装失败且已有可用资产时直接重新执行更新，否则重新检查更新
  Future<void> retry() async {
    if (!_initialized) await init();
    final canRetryUpdate =
        failureStage.value != UpdateFailureStage.check &&
        latest.value != null &&
        asset.value != null;
    if (canRetryUpdate) {
      status.value = UpdateStatus.available;
      await beginUpdate();
      return;
    }
    await checkForUpdate(manual: true);
  }

  /// 读取并清理桌面端更新助手留下的结果文件；上次更新失败时返回失败原因
  Future<String?> consumeUpdateFailure() async {
    if (!_initialized) await init();
    if (!isDesktopSupported) return null;
    try {
      final root = await _updatesRoot();
      final file = File(
        '${root.path}${Platform.pathSeparator}update_result.json',
      );
      if (!await file.exists()) return null;
      final raw = await file.readAsString();
      try {
        await file.delete();
      } catch (_) {}
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded['status'] == 'failed') {
        final message = decoded['message'];
        return message is String && message.isNotEmpty
            ? message
            : 'update failed';
      }
    } catch (e) {
      debugPrint('[Update] failed to read update result: $e');
    }
    return null;
  }

  void _setUnsupported(String message) {
    latest.value = null;
    asset.value = null;
    status.value = UpdateStatus.unsupported;
    errorMessage.value = message;
  }

  Future<UpdateManifest> _resolveManifest() async {
    UpdateManifest? fromManifest;
    Object? manifestError;
    try {
      fromManifest = await _fetchLatestManifest();
    } catch (e) {
      manifestError = e;
    }
    if (fromManifest != null && fromManifest.assetFor(_platformKey!) != null) {
      return fromManifest;
    }
    // 清单缺失当前平台资产（部分平台构建失败）或清单不可用时，回退 API 扫描历史 Release
    try {
      return await _fetchManifestFromApi();
    } catch (apiError) {
      debugPrint('[Update] API fallback failed: $apiError');
      if (fromManifest != null) {
        throw UpdateException('当前版本暂无适用于此设备的安装包');
      }
      final manifestIsNotFound =
          manifestError is DioException &&
          manifestError.response?.statusCode == 404;
      throw manifestIsNotFound ? apiError : (manifestError ?? apiError);
    }
  }

  Future<UpdateManifest> _fetchLatestManifest() async {
    final res = await _dio.get<dynamic>(
      manifestUrl,
      options: Options(
        headers: {'Accept': 'application/json', 'User-Agent': _userAgent},
      ),
    );
    if (res.statusCode != 200) {
      throw UpdateException('无法获取更新信息');
    }
    final data = res.data;
    Object? decoded;
    try {
      decoded = data is String ? jsonDecode(data) : data;
    } on FormatException {
      throw UpdateException('更新信息格式无效');
    }
    final manifest = UpdateManifest.fromJson(decoded);
    if (manifest == null) throw UpdateException('更新信息格式无效');
    return manifest;
  }

  Future<UpdateManifest> _fetchManifestFromApi() async {
    final res = await _dio.get<dynamic>(
      releasesApiUrl,
      options: Options(
        headers: {
          'Accept': 'application/vnd.github+json',
          'X-GitHub-Api-Version': '2022-11-28',
          'User-Agent': _userAgent,
        },
      ),
    );
    final data = res.data;
    Object? decoded;
    try {
      decoded = data is String ? jsonDecode(data) : data;
    } on FormatException {
      throw UpdateException('更新信息格式无效');
    }
    if (decoded is! List) throw UpdateException('更新信息格式无效');

    final expectedName = UpdatePlatformKeys.assetNameFor(_platformKey!);
    if (expectedName == null) throw UpdateException('当前设备架构暂无可用安装包');

    final candidates = <({Version version, Map<Object?, Object?> raw})>[];
    for (final item in decoded) {
      if (item is! Map) continue;
      if (item['draft'] == true || item['prerelease'] == true) continue;
      final tag = item['tag_name'];
      if (tag is! String) continue;
      final version = parseUpdateVersion(tag);
      if (version == null) continue;
      candidates.add((
        version: version,
        raw: item.cast<Object?, Object?>(),
      ));
    }
    candidates.sort((a, b) => b.version.compareTo(a.version));

    for (final candidate in candidates) {
      final raw = candidate.raw;
      final assets = raw['assets'];
      if (assets is! List) continue;
      Map<Object?, Object?>? matched;
      Map<Object?, Object?>? checksumAsset;
      for (final item in assets) {
        if (item is! Map) continue;
        if (item['name'] == expectedName) matched = item.cast<Object?, Object?>();
        if (item['name'] == 'SHA256SUMS.txt') {
          checksumAsset = item.cast<Object?, Object?>();
        }
      }
      if (matched == null) continue;
      final url = matched['browser_download_url'];
      final size = matched['size'];
      if (url is! String || size is! int || size <= 0) continue;

      var sha256 = '';
      final checksumUrl = checksumAsset?['browser_download_url'];
      if (checksumUrl is String && checksumUrl.isNotEmpty) {
        try {
          sha256 = await _fetchChecksum(checksumUrl, expectedName);
        } catch (e) {
          debugPrint('[Update] failed to fetch checksum file: $e');
        }
      }

      final body = raw['body'];
      final htmlUrl = raw['html_url'];
      final tag = raw['tag_name'];
      return UpdateManifest(
        version: candidate.version.toString(),
        tag: tag is String ? tag : 'v${candidate.version}',
        releaseNotes: body is String ? body : '',
        releaseUrl: htmlUrl is String ? htmlUrl : releasesPageUrl,
        assets: {
          _platformKey!: UpdateAsset(
            name: expectedName,
            size: size,
            sha256: sha256,
            url: url,
          ),
        },
      );
    }
    throw UpdateException('未找到适用于当前平台的安装包');
  }

  Future<String> _fetchChecksum(String sumsUrl, String fileName) async {
    final res = await _dio.get<String>(
      sumsUrl,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'User-Agent': _userAgent},
      ),
    );
    final text = res.data ?? '';
    final pattern = RegExp(
      r'^([0-9a-fA-F]{64})\s+\*?(.+?)\s*$',
      multiLine: true,
    );
    for (final match in pattern.allMatches(text)) {
      final name = match.group(2)!.trim();
      if (name == fileName) return match.group(1)!.toLowerCase();
    }
    return '';
  }

  String _friendlyError(Object e) {
    if (e is UpdateException) return e.message;
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return '连接超时，请检查网络后重试';
        case DioExceptionType.connectionError:
        case DioExceptionType.unknown:
          return '网络连接失败，请检查网络后重试';
        case DioExceptionType.badResponse:
          final code = e.response?.statusCode;
          if (code == 403 || code == 429) {
            return 'GitHub 接口访问受限，请稍后重试或前往发布页下载';
          }
          if (code == 404) return '未找到更新信息';
          return '检查更新失败，请稍后重试';
        case DioExceptionType.cancel:
          return '已取消';
        default:
          return '检查更新失败，请稍后重试';
      }
    }
    return '检查更新失败，请稍后重试';
  }

  // ==================== 更新操作 ====================

  /// 忽略当前检测到的新版本（后续自动检查不再弹窗，手动检查仍可见）
  void ignoreCurrentVersion() {
    if (!_initialized) return;
    final version = latest.value?.version;
    if (version == null || version.isEmpty) return;
    _box.write('ignoredVersion', version);
  }

  Future<void> openReleasePage() async {
    final fromLatest = latest.value?.releaseUrl ?? '';
    final url = fromLatest.startsWith('https://') ? fromLatest : releasesPageUrl;
    try {
      await _openUrl(url);
    } catch (e) {
      debugPrint('[Update] failed to open release page: $e');
    }
  }

  /// 点击「立即更新」：Android 启动 APK 下载安装，桌面端下载校验并解压到暂存目录
  Future<void> beginUpdate() async {
    if (!_initialized) await init();
    if (!_releaseMode) {
      _fail(
        '当前构建不支持应用内安装，请前往发布页下载',
        stage: UpdateFailureStage.install,
      );
      return;
    }
    final currentAsset = asset.value;
    final manifest = latest.value;
    if (currentAsset == null || manifest == null) return;
    if (status.value != UpdateStatus.available) return;
    if (!currentAsset.hasChecksum) {
      _fail(
        '该版本缺少安装包校验信息，请前往发布页下载',
        stage: UpdateFailureStage.install,
      );
      return;
    }
    errorMessage.value = '';
    if (isAndroidSupported) {
      _startOtaUpdate(currentAsset);
      return;
    }
    if (isDesktopSupported) {
      await _downloadAndPrepare(manifest, currentAsset);
      return;
    }
    _setUnsupported('当前设备架构暂无可用安装包');
  }

  void _startOtaUpdate(UpdateAsset currentAsset) {
    _otaSubscription?.cancel();
    _otaSubscription = null;
    progress.value = 0;
    status.value = UpdateStatus.downloading;
    try {
      // 每次新建 OtaUpdate 实例，确保 execute 传入新的下载参数
      final stream = OtaUpdate().execute(
        currentAsset.url,
        destinationFilename: currentAsset.name,
        sha256checksum: currentAsset.sha256,
      );
      _otaSubscription = stream.listen(
        (event) {
          switch (event.status) {
            case OtaStatus.DOWNLOADING:
              status.value = UpdateStatus.downloading;
              final percent = double.tryParse(event.value ?? '');
              if (percent != null) {
                progress.value = (percent / 100).clamp(0.0, 1.0).toDouble();
              }
              break;
            case OtaStatus.INSTALLING:
            case OtaStatus.INSTALLATION_DONE:
              status.value = UpdateStatus.installing;
              break;
            case OtaStatus.CANCELED:
              progress.value = 0;
              status.value = UpdateStatus.available;
              break;
            case OtaStatus.PERMISSION_NOT_GRANTED_ERROR:
              _fail(
                '缺少安装权限，请在系统设置中允许安装未知应用',
                stage: UpdateFailureStage.install,
              );
              break;
            case OtaStatus.CHECKSUM_ERROR:
              _fail('安装包校验失败，请重试', stage: UpdateFailureStage.install);
              break;
            case OtaStatus.ALREADY_RUNNING_ERROR:
              _fail('已有更新任务正在进行，请稍候', stage: UpdateFailureStage.install);
              break;
            case OtaStatus.DOWNLOAD_ERROR:
            case OtaStatus.INSTALLATION_ERROR:
            case OtaStatus.INTERNAL_ERROR:
              _fail(
                '安装更新失败，请前往发布页手动下载',
                stage: UpdateFailureStage.install,
              );
              break;
          }
        },
        onError: (Object e) {
          debugPrint('[Update] OTA error: $e');
          _fail(
            '安装更新失败，请前往发布页手动下载',
            stage: UpdateFailureStage.install,
          );
        },
      );
    } catch (e) {
      debugPrint('[Update] failed to start OTA: $e');
      _fail(
        '安装更新失败，请前往发布页手动下载',
        stage: UpdateFailureStage.install,
      );
    }
  }

  Future<void> _downloadAndPrepare(
    UpdateManifest manifest,
    UpdateAsset currentAsset,
  ) async {
    final root = await _updatesRoot();
    final versionDir = Directory(
      '${root.path}${Platform.pathSeparator}${manifest.version}',
    );
    final partFile = File(
      '${versionDir.path}${Platform.pathSeparator}${currentAsset.name}.part',
    );
    final packageFile = File(
      '${versionDir.path}${Platform.pathSeparator}${currentAsset.name}',
    );
    final stagedDir = Directory(
      '${versionDir.path}${Platform.pathSeparator}staged',
    );
    progress.value = 0;
    status.value = UpdateStatus.downloading;
    _stagedDir = null;
    final cancelToken = CancelToken();
    _downloadCancelToken = cancelToken;
    try {
      await versionDir.create(recursive: true);
      if (await partFile.exists()) await partFile.delete();
      if (await stagedDir.exists()) await stagedDir.delete(recursive: true);

      await _dio.download(
        currentAsset.url,
        partFile.path,
        cancelToken: cancelToken,
        options: Options(headers: {'User-Agent': _userAgent}),
        onReceiveProgress: (received, total) {
          final expected = total > 0 ? total : currentAsset.size;
          if (expected > 0) {
            progress.value = (received / expected).clamp(0.0, 1.0).toDouble();
          }
        },
      );

      status.value = UpdateStatus.verifying;
      final length = await partFile.length();
      if (length != currentAsset.size) {
        throw UpdateException('安装包大小校验失败');
      }
      final digest = await _sha256File(partFile);
      if (digest.toLowerCase() != currentAsset.sha256.toLowerCase()) {
        throw UpdateException('安装包校验失败，请重试');
      }
      if (await packageFile.exists()) await packageFile.delete();
      await partFile.rename(packageFile.path);

      await stagedDir.create(recursive: true);
      await _extractPackage(packageFile, stagedDir);
      _stagedDir = stagedDir;
      status.value = UpdateStatus.readyToInstall;
    } on DioException catch (e) {
      await _cleanupFailedDownload(partFile, stagedDir);
      if (CancelToken.isCancel(e)) {
        progress.value = 0;
        status.value = UpdateStatus.available;
        return;
      }
      debugPrint('[Update] download failed: $e');
      _fail(_friendlyError(e), stage: UpdateFailureStage.download);
    } catch (e) {
      await _cleanupFailedDownload(partFile, stagedDir);
      debugPrint('[Update] prepare update failed: $e');
      _fail(
        e is UpdateException ? e.message : '下载更新失败，请稍后重试',
        stage: UpdateFailureStage.download,
      );
    } finally {
      if (identical(_downloadCancelToken, cancelToken)) {
        _downloadCancelToken = null;
      }
    }
  }

  Future<void> _cleanupFailedDownload(
    File partFile,
    Directory stagedDir,
  ) async {
    try {
      if (await partFile.exists()) await partFile.delete();
    } catch (_) {}
    try {
      if (await stagedDir.exists()) await stagedDir.delete(recursive: true);
    } catch (_) {}
  }

  Future<void> _extractPackage(File packageFile, Directory stagedDir) async {
    if (_platformKey == UpdatePlatformKeys.windowsX64) {
      await extractFileToDisk(packageFile.path, stagedDir.path);
      final exeName = _basename(_executablePath);
      final exeFile = File('${stagedDir.path}${Platform.pathSeparator}$exeName');
      if (!await exeFile.exists()) {
        throw UpdateException('更新包内容校验失败');
      }
      return;
    }
    if (_platformKey == UpdatePlatformKeys.macosArm64) {
      final result = await _processRunner('ditto', [
        '-x',
        '-k',
        packageFile.path,
        stagedDir.path,
      ]);
      if (result.exitCode != 0) {
        throw UpdateException('更新包解压失败');
      }
      final apps = stagedDir
          .listSync()
          .whereType<Directory>()
          .where((d) => d.path.toLowerCase().endsWith('.app'))
          .toList();
      if (apps.isEmpty) throw UpdateException('更新包内容校验失败');
      return;
    }
    throw UpdateException('当前设备架构暂无可用安装包');
  }

  /// 取消下载（Android 取消 OTA；桌面端取消 Dio 下载并回到可更新状态）
  Future<void> cancelDownload() async {
    if (isAndroidSupported &&
        (status.value == UpdateStatus.downloading ||
            status.value == UpdateStatus.installing)) {
      try {
        await OtaUpdate().cancel();
      } catch (_) {}
      await _otaSubscription?.cancel();
      _otaSubscription = null;
      progress.value = 0;
      status.value = UpdateStatus.available;
      return;
    }
    _downloadCancelToken?.cancel('user-cancel');
  }

  /// 应用已下载的更新：桌面端启动替换助手并退出，Android 由系统安装器处理
  Future<void> install() async {
    if (!_initialized) await init();
    if (!_releaseMode) {
      _fail(
        '当前构建不支持应用内安装，请前往发布页下载',
        stage: UpdateFailureStage.install,
      );
      return;
    }
    if (isAndroidSupported) {
      final currentAsset = asset.value;
      if (currentAsset == null) return;
      if (!currentAsset.hasChecksum) {
        _fail(
          '该版本缺少安装包校验信息，请前往发布页下载',
          stage: UpdateFailureStage.install,
        );
        return;
      }
      _startOtaUpdate(currentAsset);
      return;
    }
    if (status.value != UpdateStatus.readyToInstall) return;
    if (!isDesktopSupported) {
      _setUnsupported('当前设备架构暂无可用安装包');
      return;
    }
    try {
      status.value = UpdateStatus.installing;
      if (_platformKey == UpdatePlatformKeys.windowsX64) {
        await _launchWindowsHelper();
      } else {
        await _launchMacosHelper();
      }
      _exitApp(0);
    } catch (e) {
      debugPrint('[Update] failed to launch update helper: $e');
      _fail(
        '启动更新程序失败，请前往发布页手动下载',
        stage: UpdateFailureStage.install,
      );
    }
  }

  Future<void> _launchWindowsHelper() async {
    final staged = _stagedDir;
    if (staged == null || !await staged.exists()) {
      throw UpdateException('未找到已解压的更新文件');
    }
    final exePath = _executablePath;
    final installDir = File(exePath).parent.path;
    final exeName = _basename(exePath);
    final root = await _updatesRoot();
    final script = await _writeBundledScript(
      'assets/update/apply_update_windows.ps1',
      root,
      'apply_update.ps1',
    );
    final resultFile = File(
      '${root.path}${Platform.pathSeparator}update_result.json',
    );
    if (await resultFile.exists()) await resultFile.delete();
    await _processStarter(
      'powershell.exe',
      [
        '-NoProfile',
        '-ExecutionPolicy',
        'Bypass',
        '-WindowStyle',
        'Hidden',
        '-File',
        script.path,
        '-ParentPid',
        '$pid',
        '-StagedDir',
        staged.path,
        '-InstallDir',
        installDir,
        '-ExeName',
        exeName,
        '-ResultFile',
        resultFile.path,
      ],
      mode: ProcessStartMode.detached,
    );
  }

  Future<void> _launchMacosHelper() async {
    final staged = _stagedDir;
    if (staged == null || !await staged.exists()) {
      throw UpdateException('未找到已解压的更新文件');
    }
    final exePath = _executablePath;
    // .../KugouMusic.app/Contents/MacOS/KugouMusic → .../KugouMusic.app
    final currentApp = Directory(File(exePath).parent.parent.parent.path);
    if (!currentApp.path.toLowerCase().endsWith('.app')) {
      throw UpdateException('未找到当前应用安装位置');
    }
    final newApps = staged
        .listSync()
        .whereType<Directory>()
        .where((d) => d.path.toLowerCase().endsWith('.app'))
        .toList();
    if (newApps.isEmpty) throw UpdateException('更新包内容校验失败');
    final root = await _updatesRoot();
    final script = await _writeBundledScript(
      'assets/update/apply_update_macos.sh',
      root,
      'apply_update.sh',
    );
    final resultFile = File(
      '${root.path}${Platform.pathSeparator}update_result.json',
    );
    if (await resultFile.exists()) await resultFile.delete();
    await _processStarter(
      '/bin/sh',
      [
        script.path,
        '$pid',
        newApps.first.path,
        currentApp.path,
        resultFile.path,
      ],
      mode: ProcessStartMode.detached,
    );
  }

  Future<File> _writeBundledScript(
    String assetKey,
    Directory dir,
    String fileName,
  ) async {
    final content = await rootBundle.loadString(assetKey);
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(content, flush: true);
    return file;
  }

  Future<Directory> _updatesRoot() async {
    final Directory base;
    if (_updatesDirLoader != null) {
      base = await _updatesDirLoader();
    } else {
      final support = await getApplicationSupportDirectory();
      base = Directory('${support.path}${Platform.pathSeparator}updates');
    }
    if (!await base.exists()) await base.create(recursive: true);
    return base;
  }

  Future<String> _sha256File(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  void _fail(
    String message, {
    UpdateFailureStage stage = UpdateFailureStage.check,
  }) {
    failureStage.value = stage;
    status.value = UpdateStatus.error;
    errorMessage.value = message;
  }

  static String _basename(String path) {
    final normalized = path.replaceAll('\\', '/');
    final index = normalized.lastIndexOf('/');
    return index >= 0 ? normalized.substring(index + 1) : normalized;
  }

  static const MethodChannel _urlChannel = MethodChannel(
    'cn.tia.ku_gou_music/url',
  );

  static Future<void> _defaultOpenUrl(String url) async {
    if (Platform.isAndroid) {
      await _urlChannel.invokeMethod<bool>('open', {'url': url});
    } else if (Platform.isWindows) {
      await Process.start('explorer', [url]);
    } else if (Platform.isMacOS) {
      await Process.start('open', [url]);
    } else if (Platform.isLinux) {
      await Process.start('xdg-open', [url]);
    } else {
      throw UnsupportedError('Unsupported platform');
    }
  }
}
