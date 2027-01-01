# 构建与发布

本文档说明 CI/CD 发布流程（`.github/workflows/release.yml`）与本地构建方式。

## CI/CD 自动发布

### 触发方式

推送任意 tag 即触发 Windows / macOS / Android 三大平台的发行版构建，并自动创建 GitHub Release：

```bash
git tag v1.0.0
git push origin v1.0.0
```

也支持在 GitHub Actions 页面手动触发（`workflow_dispatch`），用于调试 workflow 本身；手动触发只上传 Action artifacts，不会创建 Release。

若只想对 `v*` 格式的 tag 发布，可把 workflow 中的 `tags: ['**']` 改为 `tags: ['v*']`。

### 构建矩阵

| 平台 | 架构 | Runner | 产物 |
| --- | --- | --- | --- |
| Android | arm64-v8a | ubuntu-latest | `kugou-music-android-arm64.apk` + `kugou-music-android.aab`（通用 AAB） |
| Windows | x64 | windows-latest | `kugou-music-windows-x64.zip` |
| macOS | arm64 | macos-15-intel（交叉编译） | `kugou-music-macos-arm64.zip`（ad-hoc 签名） |

所有产物汇总后由 `release` job 通过 `softprops/action-gh-release` 发布到对应 tag 的 GitHub Release，并自动生成 Release Notes。

> **部分平台失败仍会发版**：只要 Android / Windows / macOS 中至少一个构建成功，就会创建 Release，并在 Release Notes 中标注各平台结果。macOS 失败时，`flutter build macos --release` 的完整输出会保存为 `macos-build-error-log` artifact，关键错误行同时写入 Job Summary 与 `::error::` 注解，可在 Actions 运行页直接查看。

每个 job 的固定流程：checkout → Flutter 3.44.1（stable，缓存）→ `flutter pub get` → 构建 → 打包重命名 → 上传 artifact（保留 30 天）。

> `.freezed.dart` / `.g.dart` 生成代码已全部提交到仓库，CI 不执行 `build_runner`（模型改动请在本地重新生成后提交）。

> Flutter 3.44.1 的 `flutter build windows` / `flutter build macos` 不支持 `--target-platform`。因当前 GitHub 托管 macOS arm64 runner 容量紧张、作业常无法分配，macOS 在 `macos-15-intel` 上通过 `FLUTTER_XCODE_ARCHS=arm64` 交叉编译出纯 arm64 应用（xcodebuild 与 Dart AOT 快照均为 arm64，打包前用 `lipo -archs` 校验）。

> **macOS 全量使用 Swift Package Manager，无需安装 CocoaPods**：上游 `hotkey_manager_macos` 0.2.x 未提供 SwiftPM 清单，导致 Flutter 回退到 CocoaPods；项目通过 `dependency_overrides` 使用 `third_party/hotkey_manager_macos` 本地 fork 补齐 `Package.swift`（依赖 `soffes/HotKey` 0.2.1 的 SwiftPM 版本），与 `system_tray` / `media_kit_*` 的处理方式一致。

### Android 签名（可选）

在仓库 **Settings → Secrets and variables → Actions** 配置以下 secrets 后，workflow 自动解码 keystore 并用其签名；未配置时回退 debug 签名：

| Secret | 说明 |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | keystore 文件的 base64 编码（`base64 -w0 upload-keystore.jks`） |
| `ANDROID_KEY_ALIAS` | key 别名 |
| `ANDROID_KEY_PASSWORD` | key 密码 |
| `ANDROID_STORE_PASSWORD` | keystore 密码 |

> 可用 `keytool -list -keystore upload-keystore.jks` 查看 keystore 内实际别名。CI 在构建前会校验别名/密码：若 `ANDROID_KEY_ALIAS` 与证书不匹配，会自动检测并使用实际别名（给出 warning）；PKCS12 格式（.p12 改名为 .jks）会自动采用 store 密码作为 key 密码，避免长时间编译后才报签名错误。

### 注意事项

- **macOS 必须在 macOS runner 上构建**（GitHub 免费额度可用，但 macOS 分钟数按 10 倍计费）
- 本流程不配置 Apple 证书：macOS 产物为 **ad-hoc 签名**。如需分发给他人，需自行配置证书 / 描述文件后重签
- tag 发布不启用并发取消（`cancel-in-progress: false`），确保产物完整

## 本地构建

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs

flutter build apk --release --target-platform android-arm64  # Android 仅 arm64（同 CI）
flutter build appbundle --release                            # Android 通用 AAB
flutter build ios --release                                  # iOS（需 macOS + Xcode）
FLUTTER_XCODE_ARCHS=arm64 flutter build macos --release      # macOS 仅 arm64（同 CI）
flutter build windows --release               # Windows
flutter build linux --release                 # Linux
```

各平台产物位置：

| 平台 | 路径 |
| --- | --- |
| Android APK | `build/app/outputs/flutter-apk/` |
| Android AAB | `build/app/outputs/bundle/release/` |
| Windows | `build/windows/x64/runner/Release/` |
| Linux | `build/linux/x64/release/bundle/` |
| macOS | `build/macos/Build/Products/Release/*.app` |
| iOS | `build/ios/iphoneos/Runner.app` |

## 应用图标

项目集成 `icons_launcher`（pubspec 已声明），可用配置文件重新生成各平台应用图标。
