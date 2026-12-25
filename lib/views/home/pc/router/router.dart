import 'dart:async';

import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// 一级 Tab 壳层：懒加载 IndexedStack 保活已访问 Tab，切换时不再 push 路由栈。
///
/// 搜索、设置、歌单详情等二级页面统一走根 Navigator（Get.toNamed），
/// 从而共享根 Navigator 的 HeroController、原生转场和系统返回手势。
class LocalRouter extends GetWidget<LocalRouterController> {
  const LocalRouter({super.key});

  @override
  Widget build(BuildContext context) {
    return Obx(
      () => _LocalTabStack(
        controller: controller,
        currentRoute: controller.currentRoute,
      ),
    );
  }
}

class _LocalTabStack extends StatefulWidget {
  final LocalRouterController controller;
  final String currentRoute;

  const _LocalTabStack({required this.controller, required this.currentRoute});

  @override
  State<_LocalTabStack> createState() => _LocalTabStackState();
}

class _LocalTabStackState extends State<_LocalTabStack> {
  final Set<String> _visitedRoutes = <String>{};
  final Map<String, Widget> _cachedPages = <String, Widget>{};

  @override
  void initState() {
    super.initState();
    _visitedRoutes.add(widget.currentRoute);
  }

  Widget _pageFor(String name) {
    return _cachedPages.putIfAbsent(
      name,
      () => KeyedSubtree(
        key: ValueKey<String>('local-shell-$name'),
        child: Builder(builder: widget.controller.routes[name]!),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final routeNames = widget.controller.routeNames;
    if (routeNames.isEmpty) return const SizedBox.shrink();

    final activeRoute = routeNames.contains(widget.currentRoute)
        ? widget.currentRoute
        : routeNames.first;
    _visitedRoutes.add(activeRoute);

    return IndexedStack(
      index: routeNames.indexOf(activeRoute),
      children: [
        for (final name in routeNames)
          if (_visitedRoutes.contains(name))
            TickerMode(enabled: name == activeRoute, child: _pageFor(name))
          else
            const SizedBox.shrink(),
      ],
    );
  }
}

class LocalRouterController extends GetxController {
  final String initialRoute;
  final Map<String, WidgetBuilder> routes;
  final RxString _currentRoute = RxString('');
  final Rx<Map<String, WidgetBuilder>> _routeMap =
      Rx<Map<String, WidgetBuilder>>({});

  /// 已访问过的一级壳路由（不再记录搜索/设置等二级页面）。
  final List<String> openRouteList = <String>[];

  String get currentRoute => _currentRoute.value;
  RxString get currentRouteRx => _currentRoute;
  RxBool canBack = false.obs;

  List<String> get routeNames => _routeMap.value.keys.toList();

  LocalRouterController({this.initialRoute = '', required this.routes}) {
    _currentRoute.value = initialRoute;
    _routeMap.value = routes;
    if (initialRoute.isNotEmpty) openRouteList.add(initialRoute);
  }

  /// 一级页面原地切换；搜索、设置等独立页面统一交给根 Navigator。
  bool navigateTo(String name, [dynamic arguments]) {
    if (name == '/search' || name == '/settings') {
      unawaited(Get.toNamed(name, arguments: arguments));
      return true;
    }

    final builder = _routeMap.value[name];
    if (builder == null) return false;
    if (name != _currentRoute.value) {
      _currentRoute.value = name;
      if (!openRouteList.contains(name)) openRouteList.add(name);
    }
    canBack.value = false;
    return true;
  }

  void goBack() {
    final rootNavigator = Get.key.currentState;
    if (rootNavigator != null && rootNavigator.canPop()) {
      rootNavigator.pop();
      return;
    }
    if (_routeMap.value.containsKey(initialRoute) &&
        _currentRoute.value != initialRoute) {
      navigateTo(initialRoute);
    }
  }

  WidgetBuilder? get currentPage => _routeMap.value[currentRoute];
}
