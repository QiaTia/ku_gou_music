import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/login/login.dart';
import 'package:ku_gou_music/api/request/request.dart';
import 'package:ku_gou_music/store/user.dart';

/// 手机号验证码登录（对应参考实现的 `/captcha/sent` + `/login/cellphone`）
class PhoneLogin extends StatefulWidget {
  const PhoneLogin({super.key});

  @override
  State<PhoneLogin> createState() => _PhoneLoginState();
}

class _PhoneLoginState extends State<PhoneLogin> {
  final _phoneController = TextEditingController();
  final _codeController = TextEditingController();
  final _phoneFocus = FocusNode();
  final _codeFocus = FocusNode();

  Timer? _countdownTimer;
  bool _isLoading = false;
  bool _isSendingCaptcha = false;
  int _countdown = 0;

  String? _phoneError;
  String? _codeError;

  bool _showAccountSelection = false;
  List<Map<String, dynamic>> _accountList = const [];

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _phoneController.dispose();
    _codeController.dispose();
    _phoneFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  // ==================== 校验与提示 ====================

  static final RegExp _phonePattern = RegExp(r'^1\d{10}$');

  bool _validatePhone() {
    final mobile = _phoneController.text.trim();
    String? error;
    if (mobile.isEmpty) {
      error = '请输入手机号码'.tr;
    } else if (!_phonePattern.hasMatch(mobile)) {
      error = '手机号格式错误'.tr;
    }
    setState(() => _phoneError = error);
    return error == null;
  }

  bool _validateCode() {
    final code = _codeController.text.trim();
    final error = code.isEmpty ? '请输入验证码'.tr : null;
    setState(() => _codeError = error);
    return error == null;
  }

  void _showMessage(String message) {
    Get.showSnackbar(
      GetSnackBar(message: message, duration: const Duration(seconds: 2)),
    );
  }

  String _extractError(dynamic body, String fallback) {
    if (body is ResponseOptions) body = body.body;
    if (body is Map) {
      final data = body['data'];
      if (data is String && data.trim().isNotEmpty) return data.trim();
      if (data is Map) {
        for (final key in const ['error_msg', 'msg', 'message', 'info', 'error']) {
          final value = data[key];
          if (value is String && value.trim().isNotEmpty) return value.trim();
        }
      }
      for (final key in const ['error_msg', 'msg', 'message']) {
        final value = body[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
    }
    return fallback;
  }

  List<Map<String, dynamic>> _extractAccountList(dynamic body) {
    if (body is ResponseOptions) body = body.body;
    if (body is! Map) return const [];
    final data = body['data'];
    if (data is! Map) return const [];
    final infoList = data['info_list'];
    if (infoList is! List) return const [];
    return infoList
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
  }

  // ==================== 发送验证码 ====================

  void _startCountdown() {
    _countdownTimer?.cancel();
    setState(() => _countdown = 60);
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _countdown -= 1;
        if (_countdown <= 0) {
          _countdown = 0;
          timer.cancel();
        }
      });
    });
  }

  Future<void> _sendCaptcha() async {
    if (_isSendingCaptcha || _countdown > 0) return;
    if (!_validatePhone()) return;

    final mobile = _phoneController.text.trim();
    setState(() => _isSendingCaptcha = true);

    try {
      final response = await sendMobileCaptcha(mobile: mobile);
      if (!mounted) return;
      final body = response.body;
      if (body is Map && body['status'] == 1) {
        _showMessage('验证码已发送'.tr);
        _startCountdown();
      } else {
        _showMessage(_extractError(body, '验证码发送失败'.tr));
      }
    } catch (e) {
      if (!mounted) return;
      _showMessage(_extractError(e, '验证码发送失败'.tr));
    } finally {
      if (mounted) setState(() => _isSendingCaptcha = false);
    }
  }

  // ==================== 登录 ====================

  Future<void> _handleLogin({String? userid}) async {
    if (_isLoading) return;

    final mobile = _phoneController.text.trim();
    final code = _codeController.text.trim();

    if (userid == null) {
      final phoneOk = _validatePhone();
      final codeOk = _validateCode();
      if (!phoneOk || !codeOk) return;
    }

    setState(() => _isLoading = true);

    dynamic result;
    try {
      result = await loginByCellphone(
        mobile: mobile,
        code: code,
        userid: userid,
      );
    } catch (e) {
      result = e;
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }

    if (!mounted) return;
    final effectiveBody = result is ResponseOptions ? result.body : result;

    if (effectiveBody is Map && effectiveBody['status'] == 1) {
      final rawData = effectiveBody['data'];
      final data = rawData is Map
          ? Map<String, dynamic>.from(rawData)
          : <String, dynamic>{};
      final dfid = data['dfid'];
      if (dfid is! String || dfid.isEmpty) {
        data['dfid'] = userInstance.dfid;
      }
      userInstance.setNewUser(data);
      Get.back(result: true);
      _showMessage('登录成功'.tr);
      return;
    }

    // 同一手机号绑定多个账号：展示账号选择列表
    final infoList = _extractAccountList(effectiveBody);
    if (userid == null && infoList.isNotEmpty) {
      setState(() {
        _accountList = infoList;
        _showAccountSelection = true;
      });
      return;
    }

    _showMessage(_extractError(effectiveBody, '登录失败'.tr));
  }

  void _backToLogin() {
    setState(() {
      _showAccountSelection = false;
      _accountList = const [];
    });
  }

  // ==================== 构建 UI ====================

  @override
  Widget build(BuildContext context) {
    if (_showAccountSelection && _accountList.isNotEmpty) {
      return _buildAccountSelection();
    }

    final primary = Theme.of(context).colorScheme.primary;
    final canSend = _phoneController.text.trim().isNotEmpty &&
        _countdown == 0 &&
        !_isSendingCaptcha;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildInputField(
          controller: _phoneController,
          focusNode: _phoneFocus,
          hint: '请输入手机号'.tr,
          icon: Icons.smartphone_rounded,
          keyboardType: TextInputType.phone,
          textInputAction: TextInputAction.next,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(11),
          ],
          onChanged: (_) => setState(() => _phoneError = null),
          onSubmitted: (_) => _codeFocus.requestFocus(),
        ),
        if (_phoneError != null) _buildErrorText(_phoneError!),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _buildInputField(
                controller: _codeController,
                focusNode: _codeFocus,
                hint: '请输入验证码'.tr,
                icon: Icons.verified_user_outlined,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) {
                  if (_codeError != null) setState(() => _codeError = null);
                },
                onSubmitted: (_) => _handleLogin(),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                key: const ValueKey('loginSendCodeButton'),
                onPressed: canSend ? _sendCaptcha : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: primary,
                  side: BorderSide(
                    color: canSend
                        ? primary
                        : Theme.of(context)
                            .colorScheme
                            .onSurface
                            .withValues(alpha: 0.18),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: _isSendingCaptcha
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(primary),
                        ),
                      )
                    : Text(
                        _countdown > 0
                            ? '${_countdown}s'
                            : '发送验证码'.tr,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
              ),
            ),
          ],
        ),
        if (_codeError != null) _buildErrorText(_codeError!),
        const SizedBox(height: 24),
        _buildLoginButton(primary),
      ],
    );
  }

  Widget _buildErrorText(String message) {
    final errorColor = Theme.of(context).colorScheme.error;
    return Padding(
      padding: const EdgeInsets.only(top: 6, left: 4),
      child: Text(
        message,
        style: TextStyle(color: errorColor, fontSize: 12),
      ),
    );
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hint,
    required IconData icon,
    FocusNode? focusNode,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    List<TextInputFormatter>? inputFormatters,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;
    final borderColor = onSurface.withValues(alpha: 0.14);

    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      inputFormatters: inputFormatters,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      style: TextStyle(color: onSurface, fontSize: 14.5),
      decoration: InputDecoration(
        hintText: hint,
        isDense: true,
        hintStyle: TextStyle(
          color: onSurface.withValues(alpha: 0.4),
          fontSize: 14,
        ),
        prefixIcon: Icon(
          icon,
          color: onSurface.withValues(alpha: 0.5),
          size: 20,
        ),
        prefixIconConstraints: const BoxConstraints(
          minWidth: 44,
          minHeight: 24,
        ),
        filled: true,
        fillColor: onSurface.withValues(alpha: 0.035),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: primary, width: 1.5),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: borderColor, width: 1),
        ),
      ),
    );
  }

  Widget _buildLoginButton(Color primary) {
    return SizedBox(
      height: 48,
      child: FilledButton(
        key: const ValueKey('loginPhoneSubmitButton'),
        onPressed: _isLoading ? null : () => _handleLogin(),
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: primary.withValues(alpha: 0.5),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: _isLoading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                '立即登录'.tr,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1,
                ),
              ),
      ),
    );
  }

  // ==================== 多账号选择 ====================

  Widget _buildAccountSelection() {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '该手机绑定多个账号，请选择要登录的账号'.tr,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: onSurface.withValues(alpha: 0.65),
            fontSize: 13,
            height: 1.4,
          ),
        ),
        const SizedBox(height: 12),
        for (final account in _accountList)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _buildAccountItem(account),
          ),
        TextButton(
          key: const ValueKey('loginBackToFormButton'),
          onPressed: _isLoading ? null : _backToLogin,
          child: Text(
            '返回登录'.tr,
            style: TextStyle(
              color: onSurface.withValues(alpha: 0.75),
              fontSize: 13.5,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountItem(Map<String, dynamic> account) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final onSurface = theme.colorScheme.onSurface;

    final rawPic = account['pic'];
    final pic = rawPic is String ? rawPic.trim() : '';
    final rawNickname = account['nickname'];
    final nickname = rawNickname is String && rawNickname.isNotEmpty
        ? rawNickname
        : '未命名用户'.tr;
    final userid = account['userid'];
    final grade = account['p_grade'];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('loginAccount-$userid'),
        onTap: _isLoading || userid == null
            ? null
            : () => _handleLogin(userid: userid.toString()),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: onSurface.withValues(alpha: 0.12)),
            color: onSurface.withValues(alpha: 0.03),
          ),
          child: Row(
            children: [
              ClipOval(
                child: SizedBox(
                  width: 40,
                  height: 40,
                  child: pic.isNotEmpty
                      ? Image.network(
                          pic,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              _buildAvatarFallback(onSurface),
                        )
                      : _buildAvatarFallback(onSurface),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nickname,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: primary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            'Lv ${grade ?? 0}',
                            style: TextStyle(
                              color: primary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'UID：${userid ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: onSurface.withValues(alpha: 0.5),
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.arrow_forward_rounded,
                size: 18,
                color: primary,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAvatarFallback(Color onSurface) {
    return Container(
      color: onSurface.withValues(alpha: 0.08),
      alignment: Alignment.center,
      child: Icon(
        Icons.person_rounded,
        size: 22,
        color: onSurface.withValues(alpha: 0.5),
      ),
    );
  }
}
