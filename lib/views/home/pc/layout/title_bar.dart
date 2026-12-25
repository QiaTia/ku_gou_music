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

  const TitleSearchField({
    super.key,
    required this.hintText,
    this.initialKeyword = '',
    this.width = 260,
    this.onSubmitted,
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
    focusNode.addListener(() {
      if (focusNode.hasFocus) {
        isTyping = true;
      } else {
        isTyping = false;
      }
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
    return Center(
      child: SizedBox(
        width: widget.width,
        height: 40,
        child: TextField(
          controller: textController,
          focusNode: focusNode,
          style: TextStyle(fontSize: 14),
          onSubmitted: (value) {
            final keyword = value.trim();
            if (keyword.isEmpty) return;
            focusNode.unfocus();
            final custom = widget.onSubmitted;
            if (custom != null) {
              custom(keyword);
            } else {
              Get.toNamed('/search', arguments: {'initialKeyword': keyword});
            }
          },

          decoration: InputDecoration(
            hint: Text(hintText, style: TextStyle(fontSize: 14)),

            contentPadding: EdgeInsets.all(0),
            prefixIcon: Icon(Icons.search),
            suffixIcon: ValueListenableBuilder(
              valueListenable: displayCancelNotifier,
              builder: (context, value, child) {
                return value
                    ? IconButton(
                        onPressed: () {
                          textController.clear();
                        },
                        icon: Icon(Icons.close, size: 20),
                      )
                    : SizedBox.shrink();
              },
            ),
            filled: true,
            // fillColor: searchFieldColor,
            // hoverColor: Colors.transparent,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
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
