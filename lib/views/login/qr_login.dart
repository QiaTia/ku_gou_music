import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:ku_gou_music/api/login/qr.dart';
import 'package:ku_gou_music/store/user.dart';

class QrLogin extends StatefulWidget {
  const QrLogin({super.key});

  @override
  State<QrLogin> createState() => _QrLoginState();
}

class _QrLoginState extends State<QrLogin> {
  String? _qrCode;
  Uint8List? _qrImgBytes;
  Timer? _pollTimer;
  bool _isLoading = true;
  bool _polling = false;
  bool _scanned = false;
  bool _expired = false;
  bool _hasError = false;

  @override
  void initState() {
    super.initState();
    _createQrCode();
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _createQrCode() async {
    _pollTimer?.cancel();
    setState(() {
      _isLoading = true;
      _hasError = false;
      _scanned = false;
      _expired = false;
    });

    try {
      final result = await createQrByLogin();
      if (!mounted) return;
      final qrImgStr = result['qrImg'];
      Uint8List? bytes;
      if (qrImgStr != null && qrImgStr.contains(',')) {
        bytes = base64Decode(qrImgStr.split(',')[1]);
      }
      setState(() {
        _qrCode = result['qrCode'];
        _qrImgBytes = bytes;
        _isLoading = false;
      });
      _startPolling();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (_qrCode == null || _polling || !mounted) return;
      _polling = true;
      try {
        final response = await checkQrStatus(_qrCode!);
        if (!mounted) return;
        final status = response.body?['data']?['status'];

        if (status == 4) {
          _pollTimer?.cancel();
          userInstance.onLogin(response.body!['data'] ?? {});
          Get.back(result: true);
          Get.showSnackbar(
            GetSnackBar(
              message: '登录成功'.tr,
              duration: const Duration(seconds: 2),
            ),
          );
        } else if (status == 2) {
          if (!_scanned) setState(() => _scanned = true);
        } else if (status == 0) {
          // 二维码已过期：停止轮询并展示刷新遮罩
          _pollTimer?.cancel();
          setState(() {
            _expired = true;
            _scanned = false;
          });
        } else {
          if (_scanned) setState(() => _scanned = false);
        }
      } catch (_) {
        // 单次轮询网络异常忽略，等待下一周期重试
      } finally {
        _polling = false;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildQrContainer(context),
        const SizedBox(height: 14),
        Text(
          '使用酷狗音乐 App 扫码'.tr,
          style: TextStyle(
            color: onSurface.withValues(alpha: 0.88),
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '打开酷狗音乐 → 我的 → 扫一扫'.tr,
          style: TextStyle(
            color: onSurface.withValues(alpha: 0.5),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 2),
        _buildRefreshButton(),
      ],
    );
  }

  Widget _buildQrContainer(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final canTapRefresh = _expired || _hasError;

    return GestureDetector(
      onTap: canTapRefresh ? _createQrCode : null,
      child: Container(
        width: 192,
        height: 192,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          color: Colors.white,
          border: Border.all(color: onSurface.withValues(alpha: 0.08)),
          boxShadow: [
            BoxShadow(
              color: primary.withValues(alpha: 0.1),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildQrBaseContent(primary),
              if (_scanned || _expired) _buildStatusOverlay(primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQrBaseContent(Color primary) {
    if (_isLoading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 26,
              height: 26,
              child: CircularProgressIndicator(
                strokeWidth: 2.4,
                valueColor: AlwaysStoppedAnimation<Color>(primary),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Loading...',
              style: TextStyle(color: Colors.black45, fontSize: 12),
            ),
          ],
        ),
      );
    }

    if (_hasError) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: Colors.redAccent,
              size: 32,
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '二维码加载失败，点击重试'.tr,
                style: const TextStyle(color: Colors.black54, fontSize: 11),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      );
    }

    if (_qrImgBytes != null) {
      return Image.memory(
        _qrImgBytes!,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => const Center(
          child: Icon(Icons.qr_code_2_rounded, size: 64, color: Colors.black26),
        ),
      );
    }

    return const Center(
      child: Icon(Icons.qr_code_2_rounded, size: 64, color: Colors.black26),
    );
  }

  Widget _buildStatusOverlay(Color primary) {
    return Container(
      color: Colors.white.withValues(alpha: 0.96),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            _expired ? Icons.refresh_rounded : Icons.verified_rounded,
            size: 38,
            color: _expired ? primary : const Color(0xFF2EB872),
          ),
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              _expired ? '二维码已过期，点击刷新'.tr : '已扫码，请在手机上确认'.tr,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.black87,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRefreshButton() {
    final primary = Theme.of(context).colorScheme.primary;
    return TextButton.icon(
      onPressed: _isLoading ? null : _createQrCode,
      style: TextButton.styleFrom(
        foregroundColor: primary,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        minimumSize: const Size(0, 32),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      icon: const Icon(Icons.refresh_rounded, size: 16),
      label: Text(
        '刷新二维码'.tr,
        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
      ),
    );
  }
}
