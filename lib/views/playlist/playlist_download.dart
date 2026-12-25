import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';
import 'package:ku_gou_music/api/song/song.dart';
import 'package:ku_gou_music/api/top/top.dart';
import 'package:ku_gou_music/services/audio_service.dart';

import 'playlist.controller.dart';

class _DownloadProgress {
  final ValueNotifier<int> done = ValueNotifier<int>(0);
  final ValueNotifier<String> currentName = ValueNotifier<String>('');
  final ValueNotifier<int> success = ValueNotifier<int>(0);
  final ValueNotifier<int> failed = ValueNotifier<int>(0);
  bool cancelled = false;

  void dispose() {
    done.dispose();
    currentName.dispose();
    success.dispose();
    failed.dispose();
  }
}

String _safeFileName(String input) {
  final cleaned = input
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  final trimmed = cleaned.length > 110 ? cleaned.substring(0, 110) : cleaned;
  return trimmed.isEmpty ? 'song' : trimmed;
}

/// 解析下载保存目录（优先系统下载目录，失败退回应用文档目录）
Future<Directory> resolveDownloadDirectory(
  String playlistName, {
  bool groupByPlaylist = true,
}) async {
  Directory base;
  try {
    if (Platform.isAndroid) {
      base =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      base =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
    }
  } catch (_) {
    base = await getApplicationDocumentsDirectory();
  }
  var dir = Directory('${base.path}${Platform.pathSeparator}KuGouMusic');
  if (groupByPlaylist && playlistName.trim().isNotEmpty) {
    dir = Directory(
      '${dir.path}${Platform.pathSeparator}${_safeFileName(playlistName)}',
    );
  }
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  return dir;
}

/// 下载一首歌曲（仅下载完整版，不静默下载试听片段），返回保存路径；失败返回 null
Future<String?> downloadSingleSongFile(
  SongItemStruct song,
  Directory targetDir,
  Dio dio, {
  String preferredApiQuality = '128',
  String preferredExt = 'mp3',
}) async {
  // 依次尝试偏好音质与标准音质（均请求完整版 freePart=0，不静默下载试听片段）
  final qualities = <String>[
    if (preferredApiQuality != '128') preferredApiQuality,
    '128',
  ];
  for (final q in qualities) {
    try {
      final res = await getMusicUrls(hash: song.hash, quality: q, freePart: 0);
      final urls = res.body?['url'];
      if (urls is! List || urls.isEmpty || urls.first.toString().isEmpty) {
        continue;
      }
      final cdnUrl = urls.first.toString();
      final ext = q == 'flac' || q == 'high' ? 'flac' : preferredExt;
      final baseName = _safeFileName('${song.author} - ${song.name}');
      final file = File(
        '${targetDir.path}${Platform.pathSeparator}$baseName.$ext',
      );
      if (await file.exists() && await file.length() > 10 * 1024) {
        return file.path;
      }

      final tmpPath = '${file.path}.part';
      await dio.download(
        cdnUrl,
        tmpPath,
        options: Options(receiveTimeout: const Duration(seconds: 60)),
      );
      final tmpFile = File(tmpPath);
      if (!await tmpFile.exists() || await tmpFile.length() < 1024) {
        if (await tmpFile.exists()) await tmpFile.delete();
        continue;
      }
      if (await file.exists()) await file.delete();
      await tmpFile.rename(file.path);
      return file.path;
    } catch (_) {
      continue;
    }
  }
  return null;
}

/// 批量下载歌单歌曲并展示实时进度对话框
Future<void> downloadSongsWithProgress(
  BuildContext context,
  List<SongItemStruct> songs, {
  required String playlistName,
  bool groupByPlaylist = true,
}) async {
  if (songs.isEmpty) {
    Get.snackbar('提示'.tr, '暂无可下载的歌曲'.tr, snackPosition: SnackPosition.BOTTOM);
    return;
  }

  AudioService? audio;
  if (Get.isRegistered<AudioService>()) {
    audio = Get.find<AudioService>();
  }
  final preferredQuality = audio?.preferredQuality.value.apiValue ?? '128';
  final preferredExt = audio?.preferredQuality.value.extName ?? 'mp3';

  final progress = _DownloadProgress();
  final dio = Dio();
  var dialogOpen = true;

  // ignore: use_build_context_synchronously
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      return PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text('下载歌曲'.tr),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ValueListenableBuilder<int>(
                  valueListenable: progress.done,
                  builder: (_, done, _) {
                    final total = songs.length;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '已完成 \${done} / \${total}'.tr
                              .replaceAll(r'${done}', done.toString())
                              .replaceAll(r'${total}', total.toString()),
                        ),
                        const SizedBox(height: 10),
                        LinearProgressIndicator(
                          value: total > 0 ? done / total : 0,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<String>(
                  valueListenable: progress.currentName,
                  builder: (_, name, _) => Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                progress.cancelled = true;
                if (dialogOpen) {
                  dialogOpen = false;
                  Navigator.of(ctx).pop();
                }
              },
              child: Text('取消'.tr),
            ),
          ],
        ),
      );
    },
  );

  final dir = await resolveDownloadDirectory(
    playlistName,
    groupByPlaylist: groupByPlaylist,
  );

  for (final song in songs) {
    if (progress.cancelled) break;
    progress.currentName.value = '${song.author} - ${song.name}';
    final path = await downloadSingleSongFile(
      song,
      dir,
      dio,
      preferredApiQuality: preferredQuality,
      preferredExt: preferredExt,
    );
    if (progress.cancelled) break;
    if (path != null) {
      progress.success.value++;
    } else {
      progress.failed.value++;
    }
    progress.done.value++;
  }

  if (dialogOpen) {
    dialogOpen = false;
    // ignore: use_build_context_synchronously
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  final success = progress.success.value;
  final failed = progress.failed.value;
  final cancelled = progress.cancelled;
  final pathText = dir.path;
  progress.dispose();

  if (context.mounted) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          cancelled ? '下载已取消'.tr : (failed == 0 ? '下载完成'.tr : '部分歌曲下载失败'.tr),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '成功 \${success} 首，失败 \${failed} 首'.tr
                  .replaceAll(r'${success}', success.toString())
                  .replaceAll(r'${failed}', failed.toString()),
            ),
            const SizedBox(height: 12),
            Text('保存位置'.tr, style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 4),
            SelectableText(pathText, style: Theme.of(ctx).textTheme.bodySmall),
          ],
        ),
        actions: [
          if (Platform.isWindows)
            TextButton.icon(
              onPressed: () {
                Process.run('explorer.exe', [pathText]);
              },
              icon: const Icon(Icons.folder_open_rounded, size: 18),
              label: Text('打开文件夹'.tr),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text('知道了'.tr),
          ),
        ],
      ),
    );
  }
}

String playlistShareUrl(String gid, PlaylistModel? info) {
  final specialId = info?.specialid;
  if (specialId != null && specialId > 0) {
    return 'https://www.kugou.com/yy/special/single/$specialId.html';
  }
  return 'https://www.kugou.com/';
}

String songShareUrl(SongItemStruct song) {
  return 'https://www.kugou.com/song/#hash=${song.hash}&audio_name=${Uri.encodeComponent(song.name)}';
}

Future<void> copyShareText(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    Get.snackbar(
      '提示'.tr,
      '分享链接已复制到剪贴板'.tr,
      snackPosition: SnackPosition.BOTTOM,
    );
  }
}
