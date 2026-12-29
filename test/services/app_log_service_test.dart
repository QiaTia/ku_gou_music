import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ku_gou_music/services/app_log_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('日志写入、脱敏与导出', () async {
    final tempDir = await Directory.systemTemp.createTemp('kgm_log_test_');
    addTearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (MethodCall methodCall) async => tempDir.path,
        );

    await AppLogService.init();
    AppLogService.write('token: secret123 13800138000 userid=9527');
    final dir = await AppLogService.logDirectory();
    expect(dir.path, contains('logs'));
    final logFile = File('${dir.path}${Platform.pathSeparator}app.log');
    expect(await logFile.exists(), isTrue);

    final exported = await AppLogService.exportLog();
    expect(exported, isNotNull);
    final content = await exported!.readAsString();
    expect(content, contains('***'));
    expect(content, isNot(contains('secret123')));
    expect(content, isNot(contains('13800138000')));
    expect(content, isNot(contains('9527')));

    expect(AppLogService.sanitize('password: abc123'), 'password: ***');
  });
}
