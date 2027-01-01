/// 格式化展示毫秒
String formatMilliseconds(int milliseconds) {
  Duration duration = Duration(milliseconds: milliseconds);
  return duration.toString().split('.').first.padLeft(8, "0");
}

/// 图片地址统一升级为 https，避免明文 http 被系统安全策略拦截
String ensureHttps(String url) {
  return url.startsWith('http://') ? 'https://${url.substring(7)}' : url;
}

String getImageUri(String url, {int size = 480, Pattern reg = '{size}'}) {
  return ensureHttps(url.replaceAll(reg, size.toString()));
}

/// 去除搜索接口返回的 HTML 高亮标记（如 <em>关键词</em>）
String stripHtmlTags(String input) {
  return input.replaceAll(RegExp(r'<[^>]*>'), '');
}

/// 将接口返回的整数 / 数字 / 数字字符串解析为 int，无法解析时返回 null
int? parseIntOrNull(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// 格式化秒数为 mm:ss
String formatDuration(int seconds) {
  final m = seconds ~/ 60;
  final s = (seconds % 60).toString().padLeft(2, '0');
  return '$m:$s';
}
