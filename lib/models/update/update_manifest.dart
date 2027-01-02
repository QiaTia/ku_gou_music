import 'package:pub_semver/pub_semver.dart';

/// 更新清单中的平台 key 与对应安装包文件名（与 CI 生成 latest.json 的约定一致）
class UpdatePlatformKeys {
  UpdatePlatformKeys._();

  static const String androidArm64 = 'android-arm64';
  static const String windowsX64 = 'windows-x64';
  static const String macosArm64 = 'macos-arm64';

  static const List<String> all = [androidArm64, windowsX64, macosArm64];

  static String? assetNameFor(String platformKey) {
    switch (platformKey) {
      case androidArm64:
        return 'kugou-music-android-arm64.apk';
      case windowsX64:
        return 'kugou-music-windows-x64.zip';
      case macosArm64:
        return 'kugou-music-macos-arm64.zip';
      default:
        return null;
    }
  }
}

/// 解析版本号，允许 `v` 前缀并忽略 `+build` 后缀；解析失败返回 null
Version? parseUpdateVersion(String raw) {
  var text = raw.trim();
  if (text.startsWith('v') || text.startsWith('V')) {
    text = text.substring(1);
  }
  final plus = text.indexOf('+');
  if (plus >= 0) text = text.substring(0, plus);
  try {
    return Version.parse(text);
  } on FormatException {
    return null;
  }
}

final RegExp _sha256Pattern = RegExp(r'^[0-9a-fA-F]{64}$');

/// 单个平台安装包信息
class UpdateAsset {
  final String name;
  final int size;

  /// SHA-256 十六进制摘要；API 回退且缺少 SHA256SUMS.txt 时可能为空（禁止应用内安装）
  final String sha256;
  final String url;

  const UpdateAsset({
    required this.name,
    required this.size,
    required this.sha256,
    required this.url,
  });

  bool get hasChecksum => _sha256Pattern.hasMatch(sha256);

  static UpdateAsset? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final size = raw['size'];
    final sha256 = raw['sha256'];
    final url = raw['url'];
    if (name is! String || name.isEmpty) return null;
    // 仅允许纯文件名，避免路径穿越
    if (name.contains('/') ||
        name.contains('\\') ||
        name == '.' ||
        name == '..') {
      return null;
    }
    if (size is! int || size <= 0) return null;
    if (sha256 is! String || !_sha256Pattern.hasMatch(sha256)) return null;
    if (url is! String) return null;
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return null;
    return UpdateAsset(name: name, size: size, sha256: sha256, url: url);
  }
}

/// Release 清单（latest.json 解析结果或 API 回退重建结果）
class UpdateManifest {
  final int schema;
  final String version;
  final String tag;
  final String releaseNotes;
  final String releaseUrl;
  final Map<String, UpdateAsset> assets;

  const UpdateManifest({
    this.schema = 1,
    required this.version,
    required this.tag,
    required this.releaseNotes,
    required this.releaseUrl,
    required this.assets,
  });

  Version? get parsedVersion => parseUpdateVersion(version);

  /// 仅当资产存在且文件名与平台约定一致时返回，防止清单把其它平台/任意路径资产当成本平台包
  UpdateAsset? assetFor(String platformKey) {
    final expected = UpdatePlatformKeys.assetNameFor(platformKey);
    if (expected == null) return null;
    final asset = assets[platformKey];
    if (asset == null || asset.name != expected) return null;
    return asset;
  }

  static UpdateManifest? fromJson(Object? raw) {
    if (raw is! Map) return null;
    if (raw['schema'] != 1) return null;
    final versionRaw = raw['version'];
    if (versionRaw is! String) return null;
    final parsed = parseUpdateVersion(versionRaw);
    if (parsed == null) return null;

    final assetsRaw = raw['assets'];
    final assets = <String, UpdateAsset>{};
    if (assetsRaw is Map) {
      for (final entry in assetsRaw.entries) {
        final key = entry.key;
        if (key is! String || !UpdatePlatformKeys.all.contains(key)) continue;
        final asset = UpdateAsset.fromJson(entry.value);
        if (asset != null) assets[key] = asset;
      }
    }

    final tagRaw = raw['tag'];
    final notesRaw = raw['releaseNotes'];
    final urlRaw = raw['releaseUrl'];

    return UpdateManifest(
      schema: 1,
      version: parsed.toString(),
      tag: tagRaw is String ? tagRaw : '',
      releaseNotes: notesRaw is String ? notesRaw : '',
      releaseUrl: urlRaw is String ? urlRaw : '',
      assets: Map.unmodifiable(assets),
    );
  }
}
