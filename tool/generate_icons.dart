import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart';

/// 从主图标原图生成 macOS / Windows / Android / iOS 四平台图标。
///
/// 运行方式（项目根目录）：
///   dart run tool/generate_icons.dart
///
/// 输入：assets/icon/app_icon_master.png（满版方形、主体居中）
/// 同时更新 Windows 系统托盘使用的 assets/app_icon.ico。
void main() {
  const masterPath = 'assets/icon/app_icon_master.png';
  final masterFile = File(masterPath);
  if (!masterFile.existsSync()) {
    stderr.writeln('找不到主图标: $masterPath');
    exitCode = 1;
    return;
  }

  final master = decodePng(masterFile.readAsBytesSync())!;
  stdout.writeln('主图尺寸: ${master.width}x${master.height}');

  final disc = detectVinylDisc(master);
  stdout.writeln(
    '唱片圆心: (${disc.cx.toStringAsFixed(1)}, ${disc.cy.toStringAsFixed(1)}), 半径: ${disc.radius.toStringAsFixed(1)}',
  );

  // ---------- iOS：满版方形、不透明（无 alpha 通道），系统自行套圆角遮罩 ----------
  generateIos(master);

  // ---------- macOS：Big Sur 风格圆角矩形 + 约 10% 留白 + 柔和投影 ----------
  final macMaster = buildMacIcon(master, 1024);
  generateMacFromMaster(macMaster);

  // ---------- Android：旧版圆角图标 + Android 8+ Adaptive Icon ----------
  generateAndroid(master, disc);

  // ---------- Windows：多尺寸 ICO（窗口图标 + 系统托盘图标） ----------
  final winIco = encodeIcoMulti([
    for (final s in [16, 24, 32, 48, 64, 128, 256]) buildSquircle(master, s, 0.22),
  ]);
  File('windows/runner/resources/app_icon.ico')
    ..writeAsBytesSync(winIco, flush: true);
  File('assets/app_icon.ico')
    ..writeAsBytesSync(winIco, flush: true);
  // macOS / Linux 系统托盘图标（squircle 风格小尺寸 PNG）
  File('assets/tray_icon.png').writeAsBytesSync(
    encodePng(buildSquircle(master, 64, 0.22), level: 9),
    flush: true,
  );
  stdout.writeln('Windows ICO 与托盘 PNG 已写入 windows/runner/resources 与 assets/');

  // 保存透明底唱片主体素材，便于后续复用
  final vinylCutout = buildVinylCutout(master, disc, 1024);
  File('assets/icon/app_icon_foreground.png')
    .writeAsBytesSync(encodePng(vinylCutout, level: 9), flush: true);

  // 输出效果预览图（模拟 iOS 圆角、macOS 投影、Android 圆形/圆角自适应遮罩）
  Directory('build').createSync(recursive: true);
  File('build/icon_preview.png')
      .writeAsBytesSync(encodePng(buildPreview(master, macMaster, disc)));
  stdout.writeln('预览图: build/icon_preview.png');
}

class DiscInfo {
  final double cx;
  final double cy;
  final double radius;
  const DiscInfo(this.cx, this.cy, this.radius);
}

/// 黑胶唱片是画面中唯一的深色大块区域，据此定位圆心与半径。
DiscInfo detectVinylDisc(Image master) {
  var minX = master.width, minY = master.height, maxX = 0, maxY = 0;
  for (var y = 0; y < master.height; y += 4) {
    for (var x = 0; x < master.width; x += 4) {
      final p = master.getPixel(x, y);
      if (p.r < 110 && p.g < 110 && p.b < 110) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  final cx = (minX + maxX) / 2.0;
  final cy = (minY + maxY) / 2.0;
  final radius = ((maxX - minX) + (maxY - minY)) / 4.0;
  return DiscInfo(cx, cy, radius);
}

/// 圆角矩形有符号距离（负值在内部）。
double roundedRectSdf(double x, double y, double cx, double cy, double halfW,
    double halfH, double radius) {
  final qx = (x - cx).abs() - (halfW - radius);
  final qy = (y - cy).abs() - (halfH - radius);
  final ox = math.max(qx, 0.0);
  final oy = math.max(qy, 0.0);
  return math.sqrt(ox * ox + oy * oy) + math.min(math.max(qx, qy), 0.0) - radius;
}

/// 满版方形主图 -> 圆角矩形（squircle 风格圆角）图标。
Image buildSquircle(Image master, int size, double radiusRatio,
    {double insetRatio = 0.0}) {
  final resized = copyResize(master,
      width: size,
      height: size,
      interpolation: Interpolation.cubic,
      linearBlend: true);
  final out = Image(width: size, height: size, numChannels: 4);
  final margin = size * insetRatio;
  final inner = size - margin * 2;
  final cx = size / 2.0;
  final half = inner / 2.0;
  final r = inner * radiusRatio;

  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final cov =
          (0.5 - roundedRectSdf(x + 0.5, y + 0.5, cx, cx, half, half, r))
              .clamp(0.0, 1.0);
      final p = resized.getPixel(x, y);
      // 透明边缘用内侧颜色填充，避免缩放产生暗边
      out.setPixelRgba(x, y, p.r, p.g, p.b, (cov * 255).round());
    }
  }
  return out;
}

/// 圆形遮罩图标。
Image buildCircle(Image master, int size) {
  final resized = copyResize(master,
      width: size,
      height: size,
      interpolation: Interpolation.cubic,
      linearBlend: true);
  final out = Image(width: size, height: size, numChannels: 4);
  final c = size / 2.0;
  final r = size / 2.0 - 0.5;
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      final dx = x + 0.5 - c, dy = y + 0.5 - c;
      final dist = math.sqrt(dx * dx + dy * dy);
      final cov = (r - dist + 0.5).clamp(0.0, 1.0);
      final p = resized.getPixel(x, y);
      out.setPixelRgba(x, y, p.r, p.g, p.b, (cov * 255).round());
    }
  }
  return out;
}

/// 将唱片本体按正圆抠出（外圈向内收一点以去除粉色底边与投影）。
/// 输出透明底正方形图，唱片圆盘正好撑满宽度。
Image buildVinylCutout(Image master, DiscInfo disc, int outSize) {
  final rIn = disc.radius - 4.0; // 内缩 4px，避开边缘粉色过渡
  final diameter = (rIn * 2).round();
  final x0 = (disc.cx - rIn).round();
  final y0 = (disc.cy - rIn).round();

  final cropped = copyCrop(master,
      x: x0, y: y0, width: diameter, height: diameter);
  final cut = Image(width: diameter, height: diameter, numChannels: 4);
  final half = diameter / 2.0;
  for (var y = 0; y < diameter; y++) {
    for (var x = 0; x < diameter; x++) {
      final dx = x + 0.5 - half, dy = y + 0.5 - half;
      final dist = math.sqrt(dx * dx + dy * dy);
      final cov = (half - 0.5 - dist).clamp(0.0, 1.0);
      final p = cropped.getPixel(x, y);
      // 半透明边缘颜色向唱片外圈深色靠拢，彻底消除粉色溢边
      final rim = 36.0;
      final rr = rim + (p.r - rim) * cov;
      final gg = rim + (p.g - rim) * cov;
      final bb = rim + (p.b - rim) * cov;
      cut.setPixelRgba(x, y, rr, gg, bb, (cov * 255).round());
    }
  }
  return copyResize(cut,
      width: outSize,
      height: outSize,
      interpolation: Interpolation.cubic,
      linearBlend: true);
}

/// macOS 图标：1024 画布中放置 824x824 圆角主体（Apple HIG 网格），外加柔和投影。
Image buildMacIcon(Image master, int canvasSize) {
  final bodySize = (canvasSize * (824 / 1024)).round();
  final body = buildSquircle(master, bodySize, 186 / 824.0);
  final out = Image(width: canvasSize, height: canvasSize, numChannels: 4);

  final offset = (canvasSize - bodySize) / 2.0;
  final cx = canvasSize / 2.0;
  final half = bodySize / 2.0;
  final r = bodySize * (186 / 824.0);
  final shadowOffsetY = canvasSize * 0.016;
  final shadowSpread = canvasSize * 0.032;

  for (var y = 0; y < canvasSize; y++) {
    for (var x = 0; x < canvasSize; x++) {
      final dShadow = roundedRectSdf(x + 0.5, y + 0.5 - shadowOffsetY, cx, cx,
          half, half, r);
      var shadowA = 0.0;
      if (dShadow > 0 && dShadow < shadowSpread) {
        final t = 1.0 - dShadow / shadowSpread;
        shadowA = t * t * 0.28;
      }

      final bx = x - offset;
      final by = y - offset;
      var bodyA = 0.0;
      var pr = 0.0, pg = 0.0, pb = 0.0;
      if (bx >= 0 && by >= 0 && bx < bodySize && by < bodySize) {
        final p = body.getPixel(bx.floor(), by.floor());
        bodyA = p.a.toDouble() / 255.0;
        pr = p.r.toDouble();
        pg = p.g.toDouble();
        pb = p.b.toDouble();
      }

      final outA = bodyA + shadowA * (1 - bodyA);
      if (outA <= 0) continue;
      final sr = 40.0, sg = 18.0, sb = 36.0;
      final rOut = (pr * bodyA + sr * shadowA * (1 - bodyA)) / outA;
      final gOut = (pg * bodyA + sg * shadowA * (1 - bodyA)) / outA;
      final bOut = (pb * bodyA + sb * shadowA * (1 - bodyA)) / outA;
      out.setPixelRgba(
          x, y, rOut, gOut, bOut, (outA * 255).round());
    }
  }
  return out;
}

void generateIos(Image master) {
  final dir = Directory('ios/Runner/Assets.xcassets/AppIcon.appiconset');
  final contents =
      jsonDecode(File('${dir.path}/Contents.json').readAsStringSync()) as Map;
  final images = contents['images'] as List;
  final written = <String>{};
  for (final item in images.cast<Map<String, dynamic>>()) {
    final filename = item['filename'] as String?;
    if (filename == null) continue;
    final sizePt = double.parse((item['size'] as String).split('x').first);
    final scaleStr = (item['scale'] as String).replaceAll('x', '');
    final px = (sizePt * double.parse(scaleStr)).round();
    final resized = copyResize(master,
        width: px,
        height: px,
        interpolation: Interpolation.cubic,
        linearBlend: true);
    // iOS App Store 图标必须不含 alpha 通道
    final rgb = Image(width: px, height: px, numChannels: 3);
    for (var y = 0; y < px; y++) {
      for (var x = 0; x < px; x++) {
        final p = resized.getPixel(x, y);
        rgb.setPixelRgb(x, y, p.r, p.g, p.b);
      }
    }
    File('${dir.path}/$filename').writeAsBytesSync(encodePng(rgb, level: 9));
    written.add(filename);
  }
  stdout.writeln('iOS 图标已生成 ${written.length} 个文件');
}

void generateMacFromMaster(Image macMaster) {
  final dir = Directory('macos/Runner/Assets.xcassets/AppIcon.appiconset');
  for (final s in [16, 32, 64, 128, 256, 512, 1024]) {
    final img = s == 1024
        ? macMaster
        : copyResize(macMaster,
            width: s,
            height: s,
            interpolation: Interpolation.cubic,
            linearBlend: true);
    File('${dir.path}/app_icon_$s.png')
        .writeAsBytesSync(encodePng(img, level: 9), flush: true);
  }
  stdout.writeln('macOS 图标已生成 7 个尺寸');
}

void generateAndroid(Image master, DiscInfo disc) {
  const resDir = 'android/app/src/main/res';
  const densities = {
    'mipmap-mdpi': (48, 108),
    'mipmap-hdpi': (72, 162),
    'mipmap-xhdpi': (96, 216),
    'mipmap-xxhdpi': (144, 324),
    'mipmap-xxxhdpi': (192, 432),
  };

  // 从主图四角采样渐变背景色，保证与主图底色无缝衔接
  final tl = master.getPixel(
      (master.width * 0.08).round(), (master.height * 0.08).round());
  final br = master.getPixel(
      (master.width * 0.92).round(), (master.height * 0.92).round());
  final bgSize = 432;
  final bg = Image(width: bgSize, height: bgSize, numChannels: 4);
  for (var y = 0; y < bgSize; y++) {
    for (var x = 0; x < bgSize; x++) {
      final t = 0.5 * (x / (bgSize - 1)) + 0.5 * (y / (bgSize - 1));
      bg.setPixelRgba(
        x,
        y,
        tl.r + (br.r - tl.r) * t,
        tl.g + (br.g - tl.g) * t,
        tl.b + (br.b - tl.b) * t,
        255,
      );
    }
  }
  Directory('$resDir/mipmap-nodpi').createSync(recursive: true);
  File('$resDir/mipmap-nodpi/ic_launcher_background.png')
      .writeAsBytesSync(encodePng(bg, level: 9));

  // 自适应前景：唱片直径占画布 56%，完全落在 66dp/108dp（约 61%）安全圆内
  final cutout = buildVinylCutout(master, disc, 512);
  for (final entry in densities.entries) {
    final folder = entry.value;
    final legacySize = folder.$1;
    final fgSize = folder.$2;
    final dir = Directory('$resDir/${entry.key}')..createSync(recursive: true);

    // 旧版图标：圆角方形 + 圆形图标
    File('${dir.path}/ic_launcher.png').writeAsBytesSync(
        encodePng(buildSquircle(master, legacySize, 0.22), level: 9));
    File('${dir.path}/ic_launcher_round.png')
        .writeAsBytesSync(encodePng(buildCircle(master, legacySize), level: 9));

    // Adaptive Icon 前景层（透明底）
    final fg = Image(width: fgSize, height: fgSize, numChannels: 4);
    final discD = (fgSize * 0.56).round();
    final discImg = copyResize(cutout,
        width: discD,
        height: discD,
        interpolation: Interpolation.cubic,
        linearBlend: true);
    final start = ((fgSize - discD) / 2).round();
    for (var y = 0; y < discD; y++) {
      for (var x = 0; x < discD; x++) {
        final p = discImg.getPixel(x, y);
        fg.setPixelRgba(start + x, start + y, p.r, p.g, p.b, p.a);
      }
    }
    File('${dir.path}/ic_launcher_foreground.png')
        .writeAsBytesSync(encodePng(fg, level: 9));
  }

  // Android 8.0+ 自适应图标声明
  const adaptiveXml = '''<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <background android:drawable="@mipmap/ic_launcher_background" />
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
''';
  final anydpi = Directory('$resDir/mipmap-anydpi-v26')
    ..createSync(recursive: true);
  File('${anydpi.path}/ic_launcher.xml').writeAsStringSync(adaptiveXml);
  File('${anydpi.path}/ic_launcher_round.xml').writeAsStringSync(adaptiveXml);
  stdout.writeln('Android 旧版与自适应图标已生成');
}

/// 手写标准多帧 ICO 容器（每帧内嵌 PNG，Windows Vista+ 原生支持）。
Uint8List encodeIcoMulti(List<Image> images) {
  final pngs = [for (final img in images) encodePng(img, level: 9)];
  final headerSize = 6 + 16 * images.length;
  final total = headerSize + pngs.fold<int>(0, (sum, p) => sum + p.length);
  final buffer = Uint8List(total);
  final view = ByteData.sublistView(buffer);

  view.setUint16(0, 0, Endian.little); // reserved
  view.setUint16(2, 1, Endian.little); // type = icon
  view.setUint16(4, images.length, Endian.little);

  var offset = headerSize;
  for (var i = 0; i < images.length; i++) {
    final img = images[i];
    final entry = 6 + i * 16;
    buffer[entry] = img.width >= 256 ? 0 : img.width;
    buffer[entry + 1] = img.height >= 256 ? 0 : img.height;
    buffer[entry + 2] = 0; // palette count
    buffer[entry + 3] = 0; // reserved
    view.setUint16(entry + 4, 1, Endian.little); // planes
    view.setUint16(entry + 6, 32, Endian.little); // bpp
    view.setUint32(entry + 8, pngs[i].length, Endian.little);
    view.setUint32(entry + 12, offset, Endian.little);
    buffer.setRange(offset, offset + pngs[i].length, pngs[i]);
    offset += pngs[i].length;
  }
  return buffer;
}

/// 生成一张拼图预览，直观检查各平台遮罩效果。
Image buildPreview(Image master, Image macMaster, DiscInfo disc) {
  const w = 1700;
  const h = 960;
  final canvas = Image(width: w, height: h, numChannels: 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      canvas.setPixelRgba(x, y, 244, 245, 248, 255);
    }
  }

  void paste(Image src, int x0, int y0) {
    for (var y = 0; y < src.height; y++) {
      for (var x = 0; x < src.width; x++) {
        final p = src.getPixel(x, y);
        if (p.a == 0) continue;
        final dst = canvas.getPixel(x0 + x, y0 + y);
        final a = p.a / 255.0;
        canvas.setPixelRgba(
          x0 + x,
          y0 + y,
          p.r * a + dst.r * (1 - a),
          p.g * a + dst.g * (1 - a),
          p.b * a + dst.b * (1 - a),
          255,
        );
      }
    }
  }

  // 第一排：大尺寸效果（iOS 圆角 / macOS 原样 / Android 圆形遮罩 / Android 圆角方形遮罩）
  const big = 300;
  final iosRounded = buildSquircle(master, big, 0.2237);
  paste(iosRounded, 40, 40);
  paste(copyResize(macMaster, width: big, height: big), 360, 40);

  // Android 自适应模拟：背景层 + 前景层按 66/108 圆形遮罩裁切
  final cutout = buildVinylCutout(master, disc, 512);
  Image adaptiveSim(int size, bool circle) {
    final out = Image(width: size, height: size, numChannels: 4);
    final tl = master.getPixel((master.width * 0.08).round(),
        (master.height * 0.08).round());
    final br = master.getPixel((master.width * 0.92).round(),
        (master.height * 0.92).round());
    final discD = (size * 0.56 * (108 / 108)).round();
    final discImg = copyResize(cutout,
        width: discD, height: discD, interpolation: Interpolation.cubic);
    // 自适应图标实际可视区域以 108dp 视口中心 66dp 为安全圆；模拟桌面 72dp 可视圆
    final visibleR = size * (72 / 108) / 2.0;
    final maskR = circle ? visibleR : size / 2;
    final cornerR = circle ? size.toDouble() : size * 0.22;
    final fgStart = ((size - discD) / 2).round();
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        var inside = true;
        if (circle) {
          final dx = x + 0.5 - size / 2, dy = y + 0.5 - size / 2;
          final d = math.sqrt(dx * dx + dy * dy);
          inside = d <= maskR;
        } else {
          inside = roundedRectSdf(x + 0.5, y + 0.5, size / 2, size / 2,
                      size / 2, size / 2, cornerR) <= 0;
        }
        if (!inside) {
          out.setPixelRgba(x, y, 0, 0, 0, 0);
          continue;
        }
        final t = 0.5 * (x / size) + 0.5 * (y / size);
        var r = tl.r + (br.r - tl.r) * t;
        var g = tl.g + (br.g - tl.g) * t;
        var b = tl.b + (br.b - tl.b) * t;
        final fx = x - fgStart, fy = y - fgStart;
        if (fx >= 0 && fy >= 0 && fx < discD && fy < discD) {
          final fp = discImg.getPixel(fx, fy);
          final fa = fp.a / 255.0;
          r = fp.r * fa + r * (1 - fa);
          g = fp.g * fa + g * (1 - fa);
          b = fp.b * fa + b * (1 - fa);
        }
        out.setPixelRgba(x, y, r, g, b, 255);
      }
    }
    return out;
  }

  paste(adaptiveSim(big, true), 680, 40);
  paste(adaptiveSim(big, false), 1000, 40);
  paste(buildSquircle(master, big, 0.22), 1320, 40);
  // 画布宽度 1700，最后一列右边缘 1620，留足边界不越界

  // 第二排：小尺寸清晰度检查（iOS 60、macOS 128/64/32/16、Android 192/96/48、Windows 48/32/16）
  var xCursor = 40;
  void rowPaste(Image img) {
    paste(img, xCursor, 460);
    xCursor += img.width + 28;
  }

  rowPaste(buildSquircle(master, 120, 0.2237));
  rowPaste(buildSquircle(master, 60, 0.2237));
  for (final s in [128, 64, 32, 16]) {
    rowPaste(copyResize(macMaster,
        width: s, height: s, interpolation: Interpolation.cubic));
  }
  for (final s in [192, 96, 48]) {
    rowPaste(buildCircle(master, s));
  }
  for (final s in [48, 32, 16]) {
    rowPaste(buildSquircle(master, s, 0.22));
  }

  // 模拟托盘深色背景上的小图标
  final darkStrip = Image(width: 300, height: 80, numChannels: 4);
  for (var y = 0; y < 80; y++) {
    for (var x = 0; x < 300; x++) {
      darkStrip.setPixelRgba(x, y, 32, 34, 42, 255);
    }
  }
  paste(darkStrip, 40, 780);
  for (var i = 0; i < 3; i++) {
    paste(buildSquircle(master, 32, 0.22), 60 + i * 80, 804);
  }
  paste(buildSquircle(master, 16, 0.22), 280, 812);

  return canvas;
}
