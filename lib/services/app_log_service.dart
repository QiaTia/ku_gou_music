import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 应用运行日志服务：捕获 debugPrint / FlutterError 写入本地日志文件，
/// 支持打开日志目录与脱敏导出。
class AppLogService {
  AppLogService._();

  static Directory? _logDirectory;
  static File? _logFile;
  static bool _initialized = false;

  /// 初始化日志目录并接管 debugPrint / FlutterError 输出
  static Future<void> init() async {
    if (_initialized) return;
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}${Platform.pathSeparator}logs');
      await dir.create(recursive: true);
      final file = File('${dir.path}${Platform.pathSeparator}app.log');
      // 日志过大时截断，避免无限增长
      if (await file.exists() && await file.length() > 2 * 1024 * 1024) {
        await file.writeAsString('', flush: true);
      }
      _logDirectory = dir;
      _logFile = file;
      _initialized = true;

      final originalDebugPrint = debugPrint;
      debugPrint = (String? message, {int? wrapWidth}) {
        originalDebugPrint(message, wrapWidth: wrapWidth);
        write(message ?? '');
      };

      final previousOnError = FlutterError.onError;
      FlutterError.onError = (details) {
        previousOnError?.call(details);
        write(
          'ERROR ${details.exceptionAsString()}\n${details.stack ?? ''}',
        );
      };

      write('===== 应用启动 ${DateTime.now().toIso8601String()} =====');
    } catch (e) {
      debugPrint('初始化日志服务失败: $e');
    }
  }

  /// 追加一行日志
  static void write(String message) {
    if (!_initialized) return;
    final file = _logFile;
    if (file == null) return;
    try {
      final now = DateTime.now();
      final line =
          '[${now.toIso8601String()}] ${message.replaceAll('\r\n', '\n')}\n';
      file.writeAsStringSync(line, mode: FileMode.append, flush: true);
    } catch (_) {
      // 忽略日志写入失败
    }
  }

  /// 获取日志目录（不存在时自动创建）
  static Future<Directory> logDirectory() async {
    if (_logDirectory != null) {
      if (!await _logDirectory!.exists()) {
        await _logDirectory!.create(recursive: true);
      }
      return _logDirectory!;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}logs');
    await dir.create(recursive: true);
    _logDirectory = dir;
    return dir;
  }

  /// 日志脱敏：隐藏手机号、token、key、用户标识与密码
  static String sanitize(String content) {
    return content
        .replaceAll(RegExp(r'1[3-9]\d{9}'), '***')
        .replaceAllMapped(
          RegExp(
            r'(token|key|userid|username|password)["\s:=]+[^",\s}]+',
            caseSensitive: false,
          ),
          (m) => '${m.group(1)}: ***',
        );
  }

  /// 导出脱敏日志到下载目录，返回导出文件；没有日志时返回 null
  static Future<File?> exportLog() async {
    final file = _logFile;
    if (file == null || !await file.exists()) return null;
    final content = await file.readAsString();
    if (content.trim().isEmpty) return null;

    Directory? targetDir;
    try {
      targetDir = await getDownloadsDirectory();
    } catch (_) {
      targetDir = null;
    }
    targetDir ??= await logDirectory();
    final now = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final target = File(
      '${targetDir.path}${Platform.pathSeparator}KugouMusic-logs-$stamp.log',
    );
    await target.writeAsString(sanitize(content), flush: true);
    return target;
  }
}
