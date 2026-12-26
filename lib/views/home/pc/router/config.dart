import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/views/artist/artist.dart';
import 'package:ku_gou_music/views/home/pc/plaza/plaza.dart';
import 'package:ku_gou_music/views/home/pc/ranking/ranking.dart';
import 'package:ku_gou_music/views/home/pc/recently/recently.dart';
import 'package:ku_gou_music/views/login/login_page.dart';
import 'package:ku_gou_music/views/music/player_screen.dart';
import 'package:ku_gou_music/views/music/playlist_screen.dart';
import 'package:ku_gou_music/views/mv/mv.dart';
import 'package:ku_gou_music/views/my/my.dart';
import 'package:ku_gou_music/views/playlist/playlist.dart';
import 'package:ku_gou_music/views/search/search.dart';
import 'package:ku_gou_music/views/settings/settings.dart';

import '../home/home.dart';

/// 一级壳路由表（仅 Tab 页面，不含搜索/设置/详情等独立页面）。
Map<String, Widget Function(BuildContext)> routes = {
  '/home': (_) => const HomeTopPage(),
  '/discover': (_) => const RankingPage(),
  '/recently': (_) => const RecentlyPage(),
  '/my': (_) => const MyScreen(),
};

/// 初始路由
const initialRoute = '/home';

Map<String, dynamic>? _argsOf(BuildContext context) {
  final args = ModalRoute.of(context)?.settings.arguments;
  return args is Map<String, dynamic> ? args : null;
}

/// 顶层独立路由表，挂载在根 Navigator 上（GetMaterialApp.routes）。
///
/// 页面切换由根 Navigator 使用平台默认转场（iOS/macOS Cupertino 滑动、
/// Android Material 转场/预测性返回），并与壳层页面共享同一个 Hero scope。
Map<String, Widget Function(BuildContext)> appRoutes = {
  '/search': (context) => SearchPage(
    initialKeyword: _argsOf(context)?['initialKeyword']?.toString(),
  ),
  '/settings': (_) => const SettingsPage(),
  '/player': (context) => MusicPlayerScreen(
    artworkHeroTag: _argsOf(context)?['artworkHeroTag']?.toString(),
  ),
  '/playlist': (_) => const CurrentPlaylistScreen(),
  '/login': (_) => const LoginPage(),
  '/playlist/detail': (context) {
    final args = _argsOf(context);
    return PlaylistScreen(
      name: args?['name'],
      id: args?['id'],
      pic: args?['pic'],
      heroTag: (args?['heroTag'] as String?) ?? '',
    );
  },
  '/artist/detail': (context) {
    final args = _argsOf(context);
    final rawId = args?['singerid'];
    return ArtistScreen(
      singerid: rawId is num ? rawId.toInt() : 0,
      initialFollowed: args?['unfollow'] == true,
    );
  },
  '/mv': (context) {
    final args = _argsOf(context);
    return MvScreen(
      hash: args?['hash']?.toString() ?? '',
      title: args?['title']?.toString() ?? '视频播放'.tr,
    );
  },
  '/plaza': (_) => const PlazaPage(),
};
