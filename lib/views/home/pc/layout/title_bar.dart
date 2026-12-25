import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/views/home/pc/router/router.dart';

bool isTyping = false;
final searchFieldColor = Color(0xFF1E1E1E);

class TitleSearchField extends StatefulWidget {
  final String hintText;
  final String? initialKeyword;
  final double width;

  /// 自定义提交回调（如搜索页内原地搜索，不再重复 push 路由）；
  /// 为空时保持默认跳转 `/search` 行为。
  final ValueChanged<String>? onSubmitted;

  /// 输入内容变化回调（搜索页用于在清空输入时回到历史页）
  final ValueChanged<String>? onChanged;

  const TitleSearchField({
    super.key,
    required this.hintText,
    this.initialKeyword = '',
    this.width = 260,
    this.onSubmitted,
    this.onChanged,
  });

  @override
  State<StatefulWidget> createState() => _TitleSearchFieldState();
}

class _TitleSearchFieldState extends State<TitleSearchField> {
  late String hintText;
  TextEditingController textController = TextEditingController();
  final displayCancelNotifier = ValueNotifier(false);
  final FocusNode focusNode = FocusNode();

  void displayCancelOrNot() {
    if (textController.text != '') {
      displayCancelNotifier.value = true;
    } else {
      displayCancelNotifier.value = false;
    }
  }

  @override
  void initState() {
    super.initState();
    hintText = widget.hintText;
    textController.text = widget.initialKeyword ?? '';
    textController.addListener(displayCancelOrNot);
    displayCancelOrNot();
    focusNode.addListener(() {
      if (focusNode.hasFocus) {
        isTyping = true;
      } else {
        isTyping = false;
      }
      if (mounted) setState(() {});
    });
  }

  @override
  void didUpdateWidget(covariant TitleSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final next = widget.initialKeyword;
    if (next != null &&
        next != oldWidget.initialKeyword &&
        next != textController.text) {
      textController.text = next;
    }
  }

  @override
  void dispose() {
    textController.removeListener(displayCancelOrNot);
    textController.dispose();
    focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final onSurface = theme.colorScheme.onSurface;
    final focused = focusNode.hasFocus;
    final borderColor = focused
        ? theme.colorScheme.primary.withValues(alpha: 0.45)
        : onSurface.withValues(alpha: 0.06);

    // 外层容器固定 40px 高，内部 Row 手动排列图标与 TextField：
    // 不依赖 InputDecorator 的前缀/后缀基线布局，图标、文字、光标中心线严格重合。
    return Center(
      child: Container(
        key: const ValueKey('titleSearchFieldBox'),
        width: widget.width,
        height: 40,
        decoration: BoxDecoration(
          color: onSurface.withValues(alpha: isDark ? 0.075 : 0.045),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            const SizedBox(width: 10),
            Icon(
              Icons.search_rounded,
              size: 20,
              color: onSurface.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: textController,
                focusNode: focusNode,
                style: const TextStyle(fontSize: 13.5, height: 1.3),
                cursorHeight: 18,
                cursorWidth: 1.6,
                textInputAction: TextInputAction.search,
                maxLines: 1,
                onChanged: widget.onChanged,
                onSubmitted: (value) {
                  final keyword = value.trim();
                  if (keyword.isEmpty) return;
                  focusNode.unfocus();
                  final custom = widget.onSubmitted;
                  if (custom != null) {
                    custom(keyword);
                  } else {
                    Get.toNamed(
                      '/search',
                      arguments: {'initialKeyword': keyword},
                    );
                  }
                },
                decoration: InputDecoration(
                  isCollapsed: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hint: Text(
                    hintText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.3,
                      color: onSurface.withValues(alpha: 0.48),
                    ),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: displayCancelNotifier,
              builder: (context, value, child) {
                if (!value) return const SizedBox(width: 10);
                return Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: IconButton(
                    onPressed: () {
                      textController.clear();
                      widget.onChanged?.call('');
                    },
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    splashRadius: 16,
                    tooltip: '清空'.tr,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: onSurface.withValues(alpha: 0.55),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class TitleBar extends StatelessWidget implements PreferredSizeWidget {
  final double height;
  final String? title;
  final Widget? searchField;
  final bool? showBackButton;
  final VoidCallback? onBack;

  /// 右侧自定义操作按钮列表
  final List<Widget>? actions;
  final displayCancelNotifier = ValueNotifier(false);

  TitleBar({
    super.key,
    this.title,
    this.searchField,
    this.actions,
    this.showBackButton,
    this.onBack,
    this.height = kToolbarHeight,
  });

  @override
  Size get preferredSize => Size.fromHeight(height);

  @override
  Widget build(BuildContext context) {
    final controller = Get.isRegistered<LocalRouterController>()
        ? Get.find<LocalRouterController>()
        : null;
    final size = MediaQuery.of(context).size;
    final isMobile = size.width < size.height;
    final paddingTop = MediaQuery.of(context).padding.top;

    return LayoutBuilder(
      builder: (context, constraints) => ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Container(
            height: 75 + paddingTop,
            padding: EdgeInsets.only(top: paddingTop),
            width: constraints.maxWidth,
            decoration: BoxDecoration(
              color: Theme.of(
                context,
              ).scaffoldBackgroundColor.withValues(alpha: 0.7),
              border: Border(
                bottom: BorderSide(
                  color: Colors.white.withValues(alpha: 0.15),
                  width: 0.5,
                ),
              ),
            ),
            child: Center(
              child: Row(
                children: [
                  SizedBox(width: 10),
                  Obx(() {
                    final canBackLocal = controller?.canBack.value ?? false;
                    final showBack =
                        showBackButton ?? (canBackLocal && !isMobile);
                    if (!showBack) return const SizedBox.shrink();
                    return IconButton(
                      onPressed:
                          onBack ??
                          () {
                            if (canBackLocal) {
                              controller?.goBack();
                            } else if (Get.key.currentState?.canPop() ??
                                false) {
                              Get.back();
                            }
                          },
                      icon: const Icon(Icons.arrow_back),
                    );
                  }),
                  // 标题区域
                  if (title != null)
                    Expanded(
                      child: Text(
                        title!,
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                  // 搜索框
                  if (searchField != null)
                    Expanded(child: SizedBox(child: searchField)),
                  // 占位或actions
                  if (actions != null && actions!.isNotEmpty) ...[
                    Spacer(),
                    ...actions!,
                  ] else if (searchField == null) ...[
                    Spacer(),
                  ],
                  // 默认设置按钮（如果没有自定义actions时显示）
                  if (actions == null)
                    IconButton(
                      onPressed: () {
                        Get.toNamed('/settings');
                      },
                      icon: Icon(Icons.settings_outlined, size: 20),
                    ),
                  SizedBox(width: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
