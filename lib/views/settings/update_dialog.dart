import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/models/update/update_manifest.dart';
import 'package:ku_gou_music/services/app_update_service.dart';

/// 打开更新弹窗。[manual] 为 true 时立即发起一次手动检查；false 用于启动自动检查命中后弹窗。
Future<void> showUpdateDialog({
  required AppUpdateService service,
  bool manual = true,
}) async {
  if (manual) unawaited(service.checkForUpdate(manual: true));
  await Get.dialog<void>(
    UpdateDialog(service: service),
    barrierDismissible: false,
  );
}

class UpdateDialog extends StatelessWidget {
  final AppUpdateService service;

  const UpdateDialog({super.key, required this.service});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = service.status.value;
      final manifest = service.latest.value;
      return AlertDialog(
        surfaceTintColor: Colors.transparent,
        title: Text(_titleFor(status, service.failureStage.value).tr),
        content: SizedBox(
          width: 400,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 360),
            child: SingleChildScrollView(
              child: _buildBody(context, status, manifest),
            ),
          ),
        ),
        actions: _buildActions(context, status, manifest),
      );
    });
  }

  String _titleFor(UpdateStatus status, UpdateFailureStage stage) {
    switch (status) {
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        return '正在检查更新';
      case UpdateStatus.upToDate:
        return '已是最新版本';
      case UpdateStatus.available:
        return '发现新版本';
      case UpdateStatus.downloading:
      case UpdateStatus.verifying:
        return '正在下载更新';
      case UpdateStatus.readyToInstall:
        return '更新已就绪';
      case UpdateStatus.installing:
        return '正在安装更新';
      case UpdateStatus.error:
        switch (stage) {
          case UpdateFailureStage.check:
            return '检查更新失败';
          case UpdateFailureStage.download:
            return '下载更新失败';
          case UpdateFailureStage.install:
            return '安装更新失败';
        }
      case UpdateStatus.unsupported:
        return '无法检查更新';
    }
  }

  Widget _buildBody(
    BuildContext context,
    UpdateStatus status,
    UpdateManifest? manifest,
  ) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.62);
    switch (status) {
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        return Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('正在检查更新…'.tr)),
          ],
        );
      case UpdateStatus.upToDate:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildLine('当前已是最新版本'.tr),
            const SizedBox(height: 8),
            _buildVersionRow(context, '当前版本'.tr, 'v${service.currentVersion}'),
          ],
        );
      case UpdateStatus.available:
        final asset = service.asset.value;
        final notes = (manifest?.releaseNotes ?? '').trim();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildVersionRow(
              context,
              '当前版本'.tr,
              'v${service.currentVersion}',
            ),
            const SizedBox(height: 4),
            _buildVersionRow(
              context,
              '新版本'.tr,
              'v${manifest?.version ?? ''}',
              emphasize: true,
            ),
            const SizedBox(height: 12),
            Text(
              '更新内容'.tr,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.04),
                borderRadius: BorderRadius.circular(8),
              ),
              child: notes.isEmpty
                  ? Text('暂无更新说明'.tr, style: TextStyle(fontSize: 12.5, color: muted))
                  : SelectableText(
                      notes,
                      style: TextStyle(
                        fontSize: 12.5,
                        height: 1.5,
                        color: theme.colorScheme.onSurface.withValues(alpha: 0.8),
                      ),
                    ),
            ),
            if (!service.canInstallInApp) ...[
              const SizedBox(height: 10),
              _buildHint('当前构建不支持应用内安装，请前往发布页下载'.tr),
            ] else if (asset == null || !asset.hasChecksum) ...[
              const SizedBox(height: 10),
              _buildHint('该版本缺少安装包校验信息，请前往发布页下载'.tr),
            ],
          ],
        );
      case UpdateStatus.downloading:
        final progress = service.progress.value.clamp(0.0, 1.0).toDouble();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildVersionRow(context, '新版本'.tr, 'v${manifest?.version ?? ''}', emphasize: true),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress > 0 ? progress : null,
                minHeight: 8,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('正在下载更新'.tr, style: TextStyle(fontSize: 12.5, color: muted)),
                Text(
                  '${(progress * 100).round()}%',
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
            ),
          ],
        );
      case UpdateStatus.verifying:
        return Row(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2.2),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('正在校验安装包…'.tr)),
          ],
        );
      case UpdateStatus.readyToInstall:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildVersionRow(context, '新版本'.tr, 'v${manifest?.version ?? ''}', emphasize: true),
            const SizedBox(height: 12),
            Text('更新包已下载并校验通过，重启应用后完成安装。'.tr),
          ],
        );
      case UpdateStatus.installing:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    (service.isAndroidSupported
                            ? '正在安装更新，请在系统弹窗中确认。'
                            : '正在重启并应用更新…')
                        .tr,
                  ),
                ),
              ],
            ),
          ],
        );
      case UpdateStatus.error:
        final message = service.errorMessage.value;
        return Text(
          (message.isEmpty ? '检查更新失败，请稍后重试' : message).tr,
        );
      case UpdateStatus.unsupported:
        final message = service.errorMessage.value;
        return Text(
          (message.isEmpty ? '当前平台不支持应用内更新' : message).tr,
        );
    }
  }

  List<Widget> _buildActions(
    BuildContext context,
    UpdateStatus status,
    UpdateManifest? manifest,
  ) {
    void close() => Navigator.of(context).pop();

    switch (status) {
      case UpdateStatus.idle:
      case UpdateStatus.checking:
        return [
          TextButton(onPressed: close, child: Text('取消'.tr)),
        ];
      case UpdateStatus.upToDate:
        return [
          FilledButton(onPressed: close, child: Text('确定'.tr)),
        ];
      case UpdateStatus.available:
        final canUpdate = service.canInstallInApp &&
            (service.asset.value?.hasChecksum ?? false);
        return [
          TextButton(
            onPressed: () {
              service.ignoreCurrentVersion();
              close();
            },
            child: Text('忽略此版本'.tr),
          ),
          TextButton(onPressed: close, child: Text('稍后'.tr)),
          TextButton(
            onPressed: () => unawaited(service.openReleasePage()),
            child: Text('前往发布页'.tr),
          ),
          FilledButton(
            onPressed: canUpdate ? () => unawaited(service.beginUpdate()) : null,
            child: Text('立即更新'.tr),
          ),
        ];
      case UpdateStatus.downloading:
        return [
          TextButton(
            onPressed: () => unawaited(service.cancelDownload()),
            child: Text('取消'.tr),
          ),
        ];
      case UpdateStatus.verifying:
        return const [];
      case UpdateStatus.readyToInstall:
        return [
          TextButton(onPressed: close, child: Text('稍后'.tr)),
          FilledButton(
            onPressed: () => unawaited(service.install()),
            child: Text('立即重启更新'.tr),
          ),
        ];
      case UpdateStatus.installing:
        if (!service.isAndroidSupported) return const [];
        return [
          TextButton(onPressed: close, child: Text('取消'.tr)),
        ];
      case UpdateStatus.error:
        return [
          TextButton(onPressed: close, child: Text('取消'.tr)),
          TextButton(
            onPressed: () => unawaited(service.openReleasePage()),
            child: Text('前往发布页'.tr),
          ),
          FilledButton(
            onPressed: () => unawaited(service.retry()),
            child: Text('重试'.tr),
          ),
        ];
      case UpdateStatus.unsupported:
        return [
          TextButton(onPressed: close, child: Text('取消'.tr)),
          TextButton(
            onPressed: () => unawaited(service.openReleasePage()),
            child: Text('前往发布页'.tr),
          ),
        ];
    }
  }

  Widget _buildLine(String text) {
    return Text(text, style: const TextStyle(fontSize: 13.5, height: 1.6));
  }

  Widget _buildHint(String text) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.info_outline, size: 15, color: Color(0xFFD97706)),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 12.5, color: Color(0xFFD97706)),
          ),
        ),
      ],
    );
  }

  Widget _buildVersionRow(
    BuildContext context,
    String label,
    String value, {
    bool emphasize = false,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            color: theme.colorScheme.onSurface.withValues(alpha: 0.62),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: TextStyle(
            fontSize: 13,
            fontWeight: emphasize ? FontWeight.w700 : FontWeight.w500,
            color: emphasize
                ? theme.colorScheme.primary
                : theme.colorScheme.onSurface.withValues(alpha: 0.86),
          ),
        ),
      ],
    );
  }
}
