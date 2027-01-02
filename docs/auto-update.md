# 自动检测更新（GitHub Releases）实施方案

本文档给出在现有项目上接入「从 GitHub Releases 自动检测更新」的完整落地方案，包含成熟方案对比、发布侧改造、客户端架构、平台安装策略、分阶段任务与验收标准。

## 1. 结论摘要

- **推荐组合**：自研轻量「检测层」+ 成熟「安装能力」：
  - 检测：复用现有 `dio` + `pub_semver` + `crypto`，读取 Release 附件中的 `latest.json` 清单（无 API 限流），失败时回退 GitHub REST API。
  - 版本：`package_info_plus`（已是传递依赖）+ CI 注入的 `APP_VERSION`。
  - Android 安装：`ota_update` 7.x（下载 APK + 校验 SHA-256 + 拉起系统安装，成熟度最高）。
  - Windows / macOS 安装：项目现状是便携 ZIP、macOS 为 ad-hoc 签名且开启沙箱，**不适合直接上 Sparkle/WinSparkle 系更新框架**；采用「应用内下载 + SHA-256 校验 + 退出后由系统脚本替换并重启」的自研助手（已按决策关闭 macOS 沙箱，见 §10）。
- **前置条件**：当前 `pubspec.yaml` 版本固定为 `1.0.0+1`，而 Release tag 已到 `v1.0.10`，二进制内嵌版本与 tag 脱节；必须在同一阶段修好 CI 版本注入与 tag 规范，否则检测逻辑无法正确比较版本。
- **交付节奏**：先上线「检测 + 提示 + 下载校验 + Android 应用内安装」（MVP），再补 Windows / macOS 自替换助手。

## 2. 现状盘点

### 2.1 发布现状（已核实）

| 平台 | 产物 | 说明 |
| --- | --- | --- |
| Android | `kugou-music-android-arm64.apk`、`kugou-music-android.aab` | 仅 arm64 APK 可供应用内更新；未配置 secrets 时回退 debug 签名 |
| Windows | `kugou-music-windows-x64.zip` | `build/windows/x64/runner/Release/*` 打包，便携目录，无安装器，主程序 `ku_gou_music.exe` |
| macOS | `kugou-music-macos-arm64.zip` | 内含 `KugouMusic.app`，arm64、ad-hoc 签名、`app-sandbox=true`、Bundle ID `com.example.kuGouMusic` |
| iOS / Linux | 无 CI 产物 | iOS 无 GitHub 分发渠道；Linux 未纳入发布矩阵 |

- Release 列表（`GET /repos/QiaTia/ku_gou_music/releases`）：最新为 `v1.0.10`；`v1.0.7` 缺 macOS 资产，`v1.0.8` 缺 Android 资产（workflow 允许部分平台失败仍发版），因此**不能假设 latest 一定包含当前平台资产**。
- Release 说明目前只有各平台构建结果 + Full Changelog，没有可展示的更新内容。
- 相关位置：
  - `.github/workflows/release.yml`：`on.push.tags: ['**']`（任意 tag 触发，仓库中甚至存在名为 `Delete` 的 tag）、`softprops/action-gh-release@v2`、`generate_release_notes: true`。
  - `docs/release.md`：描述现有构建与发版流程。
  - `pubspec.yaml:19`：`version: 1.0.0+1`。
  - `lib/views/settings/settings.dart:356`、`:489`：硬编码 `KuGou Music · V1.0.0`。

### 2.2 客户端现状

- 状态管理 / 存储：GetX + `get_storage`（`SettingsController.boxName = 'app_settings'`）。
- 网络：`dio`（`lib/api/request/request.dart` 中的全局 `dio` 带网关请求逻辑，更新请求应使用独立 `Dio` 实例）。
- 依赖中已具备：`dio`、`crypto`（SHA-256）、`archive`（ZIP 解压）、`path_provider`、`package_info_plus`（传递依赖 10.2.2）、`pub_semver`（传递依赖 2.2.1）。
- 未接入：`url_launcher`、`ota_update`、任何更新框架；打开外部链接目前通过 `Process.start('open' / 'explorer' / 'xdg-open')`。
- 设置页：`lib/models/settings/settings_model.dart` 的 `buildSettingSections()` 定义设置项，`lib/views/settings/settings.dart` 的 `_runAction` 分发 `SettingItemType.action`。
- 多窗口子进程（桌面歌词 / 小屏播放器 / 托盘菜单）在 `lib/main.dart` 中 `runApp` 之前提前 `return`，更新逻辑只要放在主流程即可避免子窗口重复执行。
- 应用数据（SQLite 缓存、日志、设置）存于 `getApplicationDocumentsDirectory()` / `getApplicationSupportDirectory()`，**不在安装目录内**，替换程序目录不会丢数据。

### 2.3 必须一并解决的缺口

1. **版本号失联**：CI 未传 `--build-name` / `--build-number`，所有 tag 产物都报告 `1.0.0`；Android `versionCode=1` 恒定，后续 APK 覆盖安装可能触发版本降级/无法升级。
2. **tag 无规范**：任意 tag 都会发 Release，无法可靠解析语义化版本。
3. **缺少校验信息**：Release 无 SHA-256 清单，下载完整性无法校验。
4. **Android 签名**：应用内安装 APK 要求新旧包签名一致；若 CI 回退 debug 签名或 keystore 轮换，更新会安装失败（`INSTALL_FAILED_UPDATE_INCOMPATIBLE`）。
5. **macOS 自更新阻碍**：App Sandbox 会阻止应用及其子进程改写 `/Applications/KugouMusic.app`；ad-hoc 签名无法使用 Sparkle 的完整自动更新链路。
6. **Windows 包形态**：当前为便携 ZIP，WinSparkle / `auto_updater` 只支持安装器（exe/msi）升级。

## 3. 成熟方案调研与选型

> 调研时点：2027-01，基于 pub.dev / GitHub 公开信息。

| 方案 | 能力 | 与本项目的匹配度 | 结论 |
| --- | --- | --- | --- |
| `auto_updater` 2.0.0（Sparkle / WinSparkle FFI） | 桌面端定时检查、原生弹窗、下载安装 | 只读 Sparkle `appcast.xml`，不读 GitHub Releases API；Windows 需安装器 exe/msi（当前是 ZIP）；macOS 需关闭沙箱、非沙箱外还依赖正式签名；正式版发版频率低、Windows 侧 issue 较多 | 不作为一期方案；未来若改用安装器 + Developer ID 签名可重新评估 |
| `desktop_updater` 3.2.x | 自托管签名更新索引、helper 替换、内置 UI、发布 CLI | 3.x 明确要求自建 `baseUrl` + 签名密钥体系，不走 GitHub Releases 直连；接入运维成本高 | 不采用 |
| `distributor_flutter`（Velopack FFI） | 文档声称原生支持 `VelopackGitHubSource` | 要求 Flutter 3.50.1+（当前 3.50.4 满足），但版本仍为 0.x、生态案例少；需要整体切换到 Velopack 打包格式，与现有 ad-hoc macOS 产物不匹配 | 观察，不用于一期 |
| `upgrader` 14.x | 弹窗提示更新 | 桌面端依赖自托管 appcast 且只打开下载链接；Android 靠抓取 Play 商店页面（本项目未上架 Play） | 不适用 |
| `app_updater` 2.1.x | 跨平台原生弹窗 + GitHub Releases 检测 | 只做检测与跳转，不负责下载安装；依赖较新且定制空间有限 | 可作检测层备选，但本方案自研检测更轻量可控 |
| `ota_update` 7.1.0 | Android 下载 + 进度 + SHA-256 + 调起系统安装（7.1 支持 `PackageInstaller`） | Android 端事实标准；需开启 core library desugaring、声明安装权限；维护节奏慢但功能稳定 | **Android 安装采用** |
| 自研检测层（`dio` + Release 清单 + API 回退） | 完全契合本项目 repo、资产命名、半成品 Release、代理/镜像扩展 | 代码量小（约 300–400 行 + 测试），已有依赖覆盖 90% | **采用** |
| 原生自替换助手（Windows PowerShell / macOS sh + `ditto`） | 退出后替换安装目录并重启，支持回滚 | 与现有 ZIP 便携包、ad-hoc 签名零冲突；需自行处理权限与回滚 | **Windows / macOS 安装采用** |

**方案要点**：GitHub Releases 本身不是更新协议，只提供版本元数据与资产下载；把「检测」与「安装」拆开选型，检测自研、安装优先用平台成熟能力，是当前项目约束下风险最低的组合。

## 4. 总体架构

```
┌──────────────────────────────────────────────────────────────┐
│ UI 层                                                         │
│  settings.dart（设置项：自动检查更新 / 检查更新 / 底部版本号）     │
│  update_dialog.dart（检查中 / 已是最新 / 有更新 / 下载 / 安装 / 失败）│
└───────────────────────────┬──────────────────────────────────┘
                            │ Obx 监听状态
┌───────────────────────────▼──────────────────────────────────┐
│ AppUpdateService（lib/services/app_update_service.dart）       │
│  ├─ 检测：latest.json → 失败回退 /releases API                 │
│  ├─ 版本比较：pub_semver + 当前版本（APP_VERSION → package_info）│
│  ├─ 状态机：idle/checking/upToDate/available/downloading/      │
│  │          verifying/readyToInstall/installing/error           │
│  └─ 平台分发：                                               │
│       Android → ota_update                                    │
│       Windows → 下载校验 + archive 解压 + apply_update.ps1      │
│       macOS   → 下载校验 + ditto 解压 + apply_update.sh         │
└───────────────┬───────────────────────────┬──────────────────┘
                │                           │
      GetStorage('update')            GitHub Releases
      lastCheckAt / ignoredVersion     latest.json / assets
```

### 4.1 Release 清单 `latest.json`

CI 在 Release job 生成并随 Release 上传，固定地址：

```
https://github.com/QiaTia/ku_gou_music/releases/latest/download/latest.json
```

```json
{
  "schema": 1,
  "version": "1.0.11",
  "tag": "v1.0.11",
  "publishedAt": "2027-01-05T12:00:00Z",
  "releaseNotes": "## 更新内容\n- ...\n\n## 构建结果\n- Android: success ...",
  "releaseUrl": "https://github.com/QiaTia/ku_gou_music/releases/tag/v1.0.11",
  "assets": {
    "android-arm64": {
      "name": "kugou-music-android-arm64.apk",
      "size": 25372693,
      "sha256": "<64位hex>",
      "url": "https://github.com/QiaTia/ku_gou_music/releases/download/v1.0.11/kugou-music-android-arm64.apk"
    },
    "windows-x64": { "name": "kugou-music-windows-x64.zip", "size": 0, "sha256": "", "url": "" },
    "macos-arm64": { "name": "kugou-music-macos-arm64.zip", "size": 0, "sha256": "", "url": "" }
  }
}
```

- 只写入实际存在的资产（某平台构建失败则省略对应 key）。
- 原生清单无 API 限流，正常路径只发 1 个 CDN 请求；年度/月度更新频率下开销可忽略。
- 清单与资产同源（同一 Release），HTTPS 提供来源认证与传输保护；SHA-256 主要防止下载损坏/截断，不是防仓库被攻破的签名机制（如需强防篡改可后续加 Ed25519 签名清单）。

### 4.2 平台 key 识别

| 运行时判断 | 平台 key | 说明 |
| --- | --- | --- |
| `Platform.isAndroid` 且 `Abi.current() == Abi.androidArm64` | `android-arm64` | 其它 ABI 返回「当前设备架构暂无安装包」 |
| `Platform.isWindows` | `windows-x64` | CI 仅产出 x64 |
| `Platform.isMacOS` 且 `Abi.current() == Abi.macosArm64` | `macos-arm64` | Intel Mac 返回不支持提示 |
| iOS / Linux / 其它 | 不支持 | 隐藏设置项，不执行检查 |

> `Abi` 来自 `dart:ffi`（`import 'dart:ffi' show Abi;`），`Abi.current()` 返回当前运行时的 CPU 架构，常量名为全小写前缀如 `Abi.macosArm64`、`Abi.androidArm64`、`Abi.windowsX64`。

### 4.3 选择候选版本算法

1. 拉取 `latest.json`（独立 `Dio`，超时 10s/15s，`User-Agent: ku_gou_music-updater/<version>`）。
2. 若当前平台 key 存在于 `assets`：候选即该 Release。
3. 若清单 404 / 解析失败 / 当前平台资产缺失：回退 `GET /repos/QiaTia/ku_gou_music/releases?per_page=10`
   - 过滤 `draft` 与 `prerelease`，按 tag 语义化版本降序；
   - 取第一个「存在当前平台资产且版本 > 当前版本」的 Release（解决 `v1.0.7` 这类缺少平台资产的 Release）；
   - 从 `SHA256SUMS.txt` 资产补充 SHA-256（拿不到则拒绝应用内安装，仅允许跳转发布页）。
4. `pub_semver` 比较：`Version.parse('v1.0.10')` → 1.0.10；候选版本 > 当前版本才提示更新；相等返回已是最新。
   - 严禁字符串比较（`'1.0.10' < '1.0.9'`）。
5. `assets` 资产下载 URL 直连 GitHub；下载失败时提供「在浏览器打开 Release 页」兜底。

### 4.4 检查频率与状态持久化

`GetStorage('update')` 存储键：

| key | 作用 |
| --- | --- |
| `lastCheckAt` | 最近一次成功检查的 ISO 时间；自动检查间隔 24h |
| `ignoredVersion` | 用户「忽略此版本」的版本号，自动提示不再弹出（手动检查仍显示） |
| `lastNotifiedVersion` + `lastNotifiedAt` | 自动提示去重（同版本每天最多提示一次） |

- 手动检查忽略间隔，始终访问网络。
- 自动检查：`kReleaseMode` 且 `autoCheckUpdate == 'on'`，启动首帧后延迟约 3–5 秒执行；失败静默写日志，不打扰用户。
- Debug 构建不自动检查（避免开发时反复弹提示），手动检查可查看检测结果，但禁用应用内安装。
- 并发保护：同一时刻只允许一次检查/下载；下载支持取消。

## 5. 发布侧改造（`.github/workflows/release.yml`）

### 5.1 tag 规范与版本注入

- 触发条件从 `tags: ['**']` 收紧为 `tags: ['v*']`（或保留 `['**']` 但第一步校验失败即退出）。
- 新增 `prepare` job 统一计算版本：tag push 时校验并解析 `vX.Y.Z`；`workflow_dispatch` 调试时沿用 `pubspec.yaml` 的 version，保证所有构建 job 始终拿到非空参数：

```yaml
prepare:
  runs-on: ubuntu-latest
  outputs:
    version: ${{ steps.v.outputs.version }}
    build_number: ${{ steps.v.outputs.build_number }}
  steps:
    - uses: actions/checkout@v4
    - name: Resolve version
      id: v
      run: |
        if [[ "$GITHUB_EVENT_NAME" == "push" ]]; then
          TAG="${GITHUB_REF_NAME}"
          if [[ ! "$TAG" =~ ^v([0-9]+)\.([0-9]+)\.([0-9]+)$ ]]; then
            echo "::error::Release tag 必须为 vX.Y.Z，实际: $TAG"; exit 1
          fi
          MAJOR="${BASH_REMATCH[1]}"; MINOR="${BASH_REMATCH[2]}"; PATCH="${BASH_REMATCH[3]}"
        else
          # workflow_dispatch 调试：沿用 pubspec.yaml 的 version（如 1.0.0+1 → 1.0.0）
          VERSION="$(sed -n 's/^version: *\([0-9]*\.[0-9]*\.[0-9]*\).*/\1/p' pubspec.yaml | head -n1)"
          IFS=. read -r MAJOR MINOR PATCH <<< "$VERSION"
        fi
        echo "version=$MAJOR.$MINOR.$PATCH" >> "$GITHUB_OUTPUT"
        echo "build_number=$((10#$MAJOR * 1000000 + 10#$MINOR * 1000 + 10#$PATCH))" >> "$GITHUB_OUTPUT"
```

- 三个构建 job `needs: prepare`，所有 `flutter build` 命令追加：

```text
--build-name ${{ needs.prepare.outputs.version }}
--build-number ${{ needs.prepare.outputs.build_number }}
--dart-define=APP_VERSION=${{ needs.prepare.outputs.version }}
```

  - `--build-name` 写入 Android `versionName`、macOS/iOS `CFBundleShortVersionString`、Windows 版本资源；
  - `--build-number` 写入 Android `versionCode`（`major*1000000 + minor*1000 + patch`，保证单调递增）、`CFBundleVersion`；
  - `--dart-define=APP_VERSION` 作为客户端读取当前版本的权威来源，避免个别平台版本资源未随参数更新（本地开发无该 define 时回退 `package_info_plus`）。
  - 注意 `flutter build windows` 同样支持上述参数（已用 `flutter build windows --help` 确认）。

### 5.2 Release 说明

- `release` job 增加 `actions/checkout@v4`（`fetch-depth: 0`）以获取历史 tag。
- 生成更新内容：`git log --pretty=format:'- %s' <上一tag>..HEAD`（无上一 tag 时取最近 30 条），与现有「构建结果」一起写入 `release-notes.md`。
- 同时作为 `latest.json` 的 `releaseNotes` 与 Release body，客户端更新弹窗直接展示（纯文本/简单 `- ` 列表即可）。

### 5.3 生成 `latest.json` 与 `SHA256SUMS.txt`

在 `release` job 下载完 artifacts、生成好 `release-notes.md` 之后执行（`python3` 预装于 `ubuntu-latest`）：

```yaml
- name: Generate update manifest & checksums
  env:
    VERSION: ${{ needs.prepare.outputs.version }}
    PUBLISHED_AT: ${{ ... }}   # 可用 date -u +%Y-%m-%dT%H:%M:%SZ
  run: |
    python3 - <<'PY'
    import hashlib, json, os
    tag = os.environ["GITHUB_REF_NAME"]; repo = os.environ["GITHUB_REPOSITORY"]
    version = os.environ.get("VERSION") or tag.lstrip("v")
    mapping = {
      "android-arm64": "kugou-music-android-arm64.apk",
      "windows-x64": "kugou-music-windows-x64.zip",
      "macos-arm64": "kugou-music-macos-arm64.zip",
    }
    notes = open("release-notes.md", encoding="utf-8").read() if os.path.exists("release-notes.md") else ""
    assets, sums = {}, []
    for key, name in mapping.items():
        p = os.path.join("artifacts", name)
        if not os.path.isfile(p): continue
        data = open(p, "rb").read()
        digest = hashlib.sha256(data).hexdigest()
        assets[key] = {
          "name": name, "size": len(data), "sha256": digest,
          "url": f"https://github.com/{repo}/releases/download/{tag}/{name}",
        }
        sums.append(f"{digest}  {name}")
    manifest = {
      "schema": 1, "version": version, "tag": tag,
      "publishedAt": os.environ.get("PUBLISHED_AT", ""),
      "releaseNotes": notes,
      "releaseUrl": f"https://github.com/{repo}/releases/tag/{tag}",
      "assets": assets,
    }
    open("latest.json", "w", encoding="utf-8").write(json.dumps(manifest, ensure_ascii=False, indent=2))
    open("SHA256SUMS.txt", "w", encoding="utf-8").write("\n".join(sums) + "\n")
    PY
```

- `softprops/action-gh-release` 的 `files` 增加 `latest.json` 与 `SHA256SUMS.txt`（放在 `artifacts/*` 同级）。
- `release` job 的 `needs` 加入 `prepare`，生成 manifest 时引用 `needs.prepare.outputs.version`。
- 注意：`latest.json` 只随 release 上传，`actions/upload-artifact` 无需保留。

### 5.4 Android 签名提醒

- 应用内安装 APK 是「覆盖安装」，新旧 APK 必须使用同一签名证书。需确保仓库 Secrets 中长期配置同一套 keystore，不能让 CI 回退到 debug 签名。
- 若暂不能保证固定签名，Android 先只提供「检测 + 跳转 Release 下载页」，不要让用户走应用内安装（见 §7）。

## 6. 客户端实现

### 6.1 依赖变更（`pubspec.yaml`）

```yaml
dependencies:
  package_info_plus: ^10.2.2   # 版本读取（原为传递依赖，锁定版本可直接沿用）
  pub_semver: ^2.2.1           # 语义化版本比较（原为传递依赖）
  ota_update: ^7.1.0           # 仅 Android 应用内安装使用
```

- `assets/update/`（Windows/macOS 助手脚本）需要在 `flutter.assets` 中显式新增 `- assets/update/`（Flutter 目录条目不递归子目录）。
- 无需引入 `url_launcher`：沿用项目现有的 `Process.start('open' / 'explorer' / 'xdg-open')` 打开外部链接。

### 6.2 新增 / 修改文件清单

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `lib/models/update/update_manifest.dart` | 新增 | `UpdateAsset` / `UpdateManifest` 不可变模型与 `fromJson` 容错解析 |
| `lib/services/app_update_service.dart` | 新增 | 检测、版本比较、状态机、下载校验、平台安装分发（含 Windows/macOS 助手启动逻辑）、持久化 |
| `lib/views/settings/update_dialog.dart` | 新增 | 更新状态弹窗（手动检查 / 启动自动检查命中后共用） |
| `assets/update/apply_update_windows.ps1` | 新增 | 退出后替换 Windows 安装目录并重启/回滚 |
| `assets/update/apply_update_macos.sh` | 新增 | 退出后替换 .app 并重启/回滚 |
| `lib/main.dart` | 修改 | `Get.put(AppUpdateService())`；首帧后按条件调度自动检查 |
| `lib/models/settings/settings_model.dart` | 修改 | 系统分组新增「自动检查更新」开关与「检查更新」动作项；新增可用平台枚举值 |
| `lib/views/settings/settings.dart` | 修改 | `_runAction` 接入 `checkUpdate`；底部版本号改为动态版本 |
| `lib/controllers/settings_controller.dart` | 修改 | 新平台可用性判定（`isItemVisible`）；必要时读取隐藏键 |
| `assets/i18n/zh_TW.json`、`assets/i18n/en.json`、`assets/i18n/keys.json` | 修改 | 新文案翻译（由 `dart run tool/i18n_extract.dart` 提取，`i18n_check.dart` 校验） |
| `android/app/build.gradle.kts` | 修改 | 开启 core library desugaring（`ota_update` 7.x 要求） |
| `android/app/src/main/AndroidManifest.xml` | 修改 | 添加 `REQUEST_INSTALL_PACKAGES` 权限、`OtaUpdateFileProvider` 与 `InstallResultReceiver` |
| `android/app/src/main/res/xml/filepaths.xml` | 新增 | `ota_update` 内部存储 FileProvider 路径 |
| `macos/Runner/Release.entitlements`、`macos/Runner/DebugProfile.entitlements` | 修改 | 关闭 `com.apple.security.app-sandbox` 以允许自替换（已确认允许） |
| `.github/workflows/release.yml` | 修改 | 见 §5 |
| `docs/release.md` | 修改 | 补充 tag 规范、版本注入、`latest.json` 与校验说明 |
| `test/services/app_update_service_test.dart`、`test/views/update_dialog_test.dart` | 新增 | 见 §8 |

### 6.3 `AppUpdateService` 接口草案

```dart
enum UpdateStatus {
  idle, checking, upToDate, available,
  downloading, verifying, readyToInstall, installing, error, unsupported,
}

class AppUpdateService extends GetxService {
  final Rx<UpdateStatus> status = UpdateStatus.idle.obs;
  final Rxn<UpdateManifest> latest = Rxn<UpdateManifest>();
  final Rx<UpdateAsset?> asset = Rxn<UpdateAsset>();
  final RxDouble progress = 0.0.obs;
  final RxString errorMessage = ''.obs;

  /// 当前版本：优先 APP_VERSION（CI 注入），否则 package_info_plus
  Future<String> currentVersion();
  String? get platformKey;            // android-arm64 / windows-x64 / macos-arm64 / null
  bool get isSupported => platformKey != null;

  Future<void> checkForUpdate({bool manual = false});
  Future<void> downloadAndPrepare();  // 桌面端下载 + 校验 + 解压到暂存目录
  Future<void> install();             // Android: ota_update；桌面端: 启动助手并退出
  void cancelDownload();
  Future<void> maybeAutoCheck();      // 启动后调用：release 模式 + 开关 + 24h 间隔
  Future<void> showUpdateDialog({bool manual = false});
  Future<void> showUpdateSnackBar();  // 自动检查发现新版本时的非模态提示
}
```

- 依赖注入以便测试：构造参数可注入 `Dio`、`Future<String> Function()` 版本读取、`DateTime Function() now`、存储盒名；测试用 `MockHttpClientAdapter`（与现有集成测试同套路）。
- 所有网络异常、JSON 异常、校验失败均转成用户可读提示并 `debugPrint` 写入运行日志（`AppLogService` 已接管 `debugPrint`）。

### 6.4 检测实现要点

- 独立 `Dio` 实例，不经过 `lib/api/request/request.dart` 的签名拦截器；超时：连接 10s、接收 15s；`followRedirects: true`。
- 版本解析与比较：`Version.parse(raw.startsWith('v') ? raw.substring(1) : raw)`；捕获 `FormatException` 并视为无效版本。
- 清单 schema 校验：`schema == 1`、`version` 合法、`assets` 为 Map；字段缺失/类型不符按解析失败处理并回退 API。
- 回退 API 的请求带 `Accept: application/vnd.github+json` 与 `X-GitHub-Api-Version: 2022-11-28`；`403` 且响应头 `x-ratelimit-remaining: 0` 时提示「GitHub 接口访问受限，请稍后重试或前往发布页」。
- 自动检查静默处理错误；手动检查在弹窗中显示错误态与「打开 Release 页」按钮。
- 中国网络环境下 GitHub 下载可能缓慢/失败：下载保持可取消，失败兜底跳转发布页；后续可增加可配置镜像前缀（不硬编码第三方镜像）。

### 6.5 下载与校验（Windows / macOS）

1. 暂存根目录：`getApplicationSupportDirectory()/updates/<version>/`；下载到 `<asset.name>.part`，完成后重命名为 `<asset.name>`。
2. 校验：文件大小等于 `asset.size` 且流式 SHA-256（`crypto`）等于 `asset.sha256`；任一不符删除文件并报错，绝不进入安装步骤。
3. 解压：
   - Windows：`archive` 包 `ZipDecoder` 解压到 `updates/<version>/staged/`，校验其中存在 `ku_gou_music.exe`（以 `Platform.resolvedExecutable` 文件名匹配为准）；
   - macOS：调用系统 `ditto -x -k <zip> <stagedDir>`（保留 `.app` 内符号链接与权限，Dart `archive` 解压 Flutter framework 可能破坏 symlink），确认存在唯一 `.app`。
4. 校验失败/解压失败清理暂存目录，保持原安装不变。

### 6.6 Windows 安装流程

- 触发「立即更新」后：启动 `powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File <script> -ParentPid <pid> -StagedDir <staged> -InstallDir <exe所在目录> -ExeName ku_gou_music.exe -ResultFile <updates/update_result.json>`，随后应用 `exit(0)`（确保托盘/歌词窗口等随主进程退出）。
- 助手脚本步骤：
  1. 等待 `ParentPid` 退出（最多 60s）；
  2. 写入备份：将 `InstallDir` 重命名为 `InstallDir.bak-<timestamp>`（同卷原子改名）；若目录/父目录不可写（如 `C:\Program Files` 下），通过 `Start-Process powershell -Verb RunAs` 以管理员重新拉起自身（触发 UAC；用户取消则重启旧版应用并写失败结果，原目录未动）；
  3. 将 `StagedDir` 移动到 `InstallDir`（`Move-Directory`：优先同卷 `Move-Item`，跨卷失败时回退为 `Copy-Item -Recurse` 复制后删除暂存）；任一步失败则删除半成品并恢复备份目录；
  4. `Start-Process <InstallDir>\<ExeName>` 重启应用；
  5. 成功后删除备份目录与暂存目录，将结果写入 `ResultFile`（`success` / `failed` + 原因）。
- 应用下次启动时 `consumeUpdateFailure()` 读取并清理 `update_result.json`：若上次更新失败（助手已回滚并重启旧版），启动 4 秒后弹出「更新未完成」提示，引导用户前往发布页手动下载。
- 备注：未做代码签名的 exe 被 PowerShell 替换时可能触发杀软/SmartScreen 提示，属分发签名问题，不阻塞方案落地；应用内更新文件由程序自己下载，不带 Mark-of-the-Web 时通常不会触发 SmartScreen 首次下载拦截，但仍可能被安全软件拦截，需在目标机器实测。

### 6.7 macOS 安装流程

- **方案 A（推荐，需用户确认）**：关闭 Release 沙箱（`macos/Runner/Release.entitlements` 将 `com.apple.security.app-sandbox` 设为 `false`；Debug 可同步调整或保留）。当前应用为 ad-hoc 签名、非 App Store 分发，沙箱对自动更新路径构成硬阻断，关闭后自替换可行。
  1. 应用内 `ditto` 解压到暂存目录，校验 `.app` 存在；
  2. 启动 `/bin/sh <assets/update/apply_update_macos.sh> <parentPid> <newAppPath> <currentAppPath> <resultFile>` 分离进程，随后 `exit(0)`；
  3. 脚本等待父进程退出（`kill -0` 轮询，最多 60s）；
  4. 备份当前 `.app` 为 `<app>.bak-<ts>`（同目录改名），将新 `.app` 移入原路径；若所在目录不可写（如 `/Applications` 且当前用户无权限），通过 `osascript -e 'do shell script "..." with administrator privileges'` 请求管理员授权；取消或失败则恢复备份并结束；
  5. `open <currentAppPath>` 重启；成功后删除备份；输出写入日志，并将 `success` / `failed` 写入结果文件（由下次启动的 `consumeUpdateFailure()` 读取并提示）。
  - 目标 `.app` 路径由 `Platform.resolvedExecutable`（`.../KugouMusic.app/Contents/MacOS/KugouMusic`）向上取 3 级得到，不依赖 `/Applications` 固定路径。
  - ad-hoc 签名的 `.app` 经应用内网络下载并解压不会被附加 `com.apple.quarantine`（浏览器下载才会有），替换后可正常启动；用户首次从浏览器安装仍受 Gatekeeper 限制，属现有分发策略，本方案不改变。
  - 应用数据位于 `~/Library/Application Support/com.example.kuGouMusic/`（受 Bundle ID 影响），替换 `.app` 不受影响；**不要随意修改 Bundle ID**，否则已有用户的设置/缓存目录会迁移丢失。
- **方案 B（保留沙箱的降级路径）**：不关闭沙箱，下载校验后解压到 `~/Downloads/KugouMusic-<version>/`，弹窗提示并在 Finder 中 `open -R` 展示，由用户手动退出并替换 `/Applications/KugouMusic.app`。体验较差，但无需改动权限模型。
- Intel Mac：当前 CI 仅产出 arm64，应用检测到非 arm64 时提示「当前设备架构暂无安装包」。

### 6.8 Android 安装流程（`ota_update`）

- 点击「立即更新」：
  ```dart
  OtaUpdate().execute(
    asset.url,
    destinationFilename: asset.name,
    sha256checksum: asset.sha256,
  ).listen((event) { ... }); // DOWNLOADING / INSTALLING / ERROR / CANCELED / ALREADY_RUNNING
  ```
- 事件映射到服务状态：`DOWNLOADING` → 进度（`event.value` 百分比）、`INSTALLING` → 提示用户在系统安装界面确认、`ERROR`/`CANCELED` → 错误态。
- 一次性配置（需实际编译校验）：
  - `AndroidManifest.xml` 增加 `<uses-permission android:name="android.permission.REQUEST_INSTALL_PACKAGES"/>`；
  - `android/app/build.gradle.kts` 的 `compileOptions` 开启 `isCoreLibraryDesugaringEnabled = true`，`dependencies` 增加 `coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:<最新2.x>")`；
  - 检查 manifest 合并后的 FileProvider（`filepaths.xml` 中 `ota_update/` 路径、authority 是否与现有插件冲突）；
  - 真机 Android 8–15 验证：首次安装会跳转「允许安装未知应用」，后续安装弹系统确认框。
- 前置校验：
  - ABI 非 `androidArm64` → 不提供应用内更新，只给发布页链接；Android 上「前往发布页」通过 `MainActivity` 的 `cn.tia.ku_gou_music/url` MethodChannel 以 `Intent.ACTION_VIEW` 打开系统浏览器（桌面端沿用 `Process.start`）；
  - 签名一致性无法在客户端直接判定，安装失败时把 `INSTALL_FAILED_UPDATE_INCOMPATIBLE` 类错误转成「请先卸载旧版本或前往发布页下载」提示。

### 6.9 UI 接入

- **设置项**（`settings_model.dart` 「系统」分组）：
  - `autoCheckUpdate`：`toggle`，默认 `on`，label「自动检查更新」，新可用性类型 `SettingAvailability.appUpdate`（Android / Windows / macOS 可见，iOS / Linux 隐藏；`SettingsController.isItemVisible` 与 `SettingAvailability` 枚举同步扩展）。
  - `checkUpdate`：`action`，label「检查更新」，值区文字「立即检查」；`_runAction` 新增 `case 'checkUpdate'` 调用 `showUpdateDialog(service: service, manual: true)`。
- **自动检查提示**（已确认：启动延迟检查并弹窗）：启动首帧后延迟 4 秒，`shouldAutoPrompt()` 依次判断 release 构建、平台支持、`autoCheckUpdate == on`、距上次检查 ≥ 24 小时、未被「忽略此版本」；命中新版本时直接弹出更新弹窗（`showUpdateDialog(manual: false)`），不打断播放的提示条方案不再采用。
- **底部版本号**：`settings.dart:356`、`:489` 的硬编码文案替换为真实版本（`KuGou Music · v<version> - <platform>`），版本号来自 `AppUpdateService.currentVersion`（主流程启动时加载一次）。
- **更新弹窗** `update_dialog.dart`（`Get.dialog` + `Obx`）：
  - `checking`：转圈 +「正在检查更新…」（禁止关闭或允许取消）；
  - `upToDate`：当前已是最新版本（vX）；
  - `available`：标题「发现新版本 vY」、当前 → 新版本、可滚动的更新说明（`SelectableText` 展示 `releaseNotes` 纯文本）、按钮「忽略此版本」「稍后」「立即更新」；「查看发布页」次要按钮；
  - `downloading` / `verifying`：进度条 + 百分比/字节 +「取消」；
  - `readyToInstall`：桌面端「下载校验完成，重启并应用更新？」按钮「立即重启更新」；Android 在 `downloading` 后直接进入系统安装流程；
  - `installing`：「正在安装，请在系统弹窗中确认；应用将自动退出并重启」；
  - `error`：按失败阶段（`UpdateFailureStage`）显示标题「检查更新失败 / 下载更新失败 / 安装更新失败」+ 错误信息 +「重试」「前往发布页」；下载/安装失败且已有可用资产时「重试」直接重新执行更新，否则重新检查更新；
  - 桌面端下载前/安装前通过 `WindowService` 保持不受「关闭时最小化到托盘」影响，安装阶段直接 `exit(0)`。
- **文案国际化**：所有新中文文案使用 `.tr`，并同步 `assets/i18n/zh_TW.json`、`en.json`（`dart run tool/i18n_extract.dart` → 翻译 → `dart run tool/i18n_check.dart`）。

### 6.10 启动接入（`lib/main.dart`）

- `GetStorage.init(AppUpdateService.boxName)` 后，在 `runApp` 之前 `Get.put(AppUpdateService())` 并 `await updateService.init()`（读取版本与平台能力）。
- 首帧回调节点（现有 `addPostFrameCallback` 内）调用 `_scheduleAutoUpdateCheck()`：延迟 4 秒先调用 `consumeUpdateFailure()` 处理上次桌面端更新结果（失败则提示并结束本次检查），再在无其它弹窗打开时执行 `shouldAutoPrompt()`（先判断弹窗状态再发请求，避免空耗当天节流），命中后 `showUpdateDialog(manual: false)`；仅在主引擎执行（子窗口在 `runApp` 前已提前返回）。
- 不阻塞应用启动；自动检查失败只写日志，不弹错误提示。

## 7. 分阶段实施计划与验收

| 阶段 | 内容 | 参考工作量 | 验收标准 |
| --- | --- | --- | --- |
| M0 发布基线 | tag 规范、`prepare` 版本注入、Release notes 生成、`latest.json` + `SHA256SUMS.txt`、更新 `docs/release.md` | 0.5–1 人日 | 推送 `v1.0.11` 后：Release 含 manifest/校验文件；APK `versionName=1.0.11`/`versionCode=1000011`，macOS `CFBundleShortVersionString=1.0.11`，Windows 版本资源一致；manifest 三项资产 hash 与文件一致 |
| M1 检测核心 | 依赖声明、模型、`AppUpdateService` 检测/比较/缓存/跳过版本/API 回退、单元测试 | 1–1.5 人日 | `flutter test test/services/app_update_service_test.dart` 全绿；Debug 手动检查对真实仓库返回「已是最新 v1.0.10」（本地版本按实际注入/回退）与错误分支正常 |
| M2 UI 与设置 | 设置项、更新弹窗、底部版本号、自动检查提示、i18n | 1 人日 | Widget 测试覆盖设置项显示与弹窗各状态；`flutter analyze` 无新增问题；切换语言文案正确 |
| M3 Android 安装 | `ota_update`、Gradle desugaring、安装权限、ABI/错误处理 | 1–1.5 人日 | 旧版本真机 → 新版本：点击更新 → 下载进度 → 系统安装确认 → 覆盖安装成功、数据保留；拒绝权限/签名不一致/非 arm64 有明确提示 |
| M4 Windows 落地 | 下载校验解压、`apply_update_windows.ps1`、回滚、结果日志 | 1.5–2 人日 | 便携目录安装的旧版 → 新版全程无手工：重启后版本号更新；模拟失败（校验失败/中断/无权限）原程序仍可启动；Program Files 路径 UAC 流程可用 |
| M5 macOS 落地 | 关闭 Release 沙箱（方案 A）、`ditto` 解压、`apply_update_macos.sh`、权限回退 | 1–2 人日 | `/Applications/KugouMusic.app` 旧版（或 `~/Applications`）升级成功并自动重启；Intel Mac 提示不支持；失败回滚 |
| M6 回归发布 | 三端人工矩阵、文档、正式 tag 演练 | 1 人日 | 下方 §8.3 清单全部通过；用 `v1.0.11 → v1.0.12` 实际走通全链路 |

> 工作量仅为实现参考，不含证书申请、代码签名/公证等外部流程。
> 若希望更快上线，可先交付 M0–M3 + Windows/macOS 的「检测 + 下载校验 + 打开安装包/目录」半自动版本（M4/M5 延后）。

## 8. 测试与验证

### 8.1 单元测试（`test/services/app_update_service_test.dart`）

- 版本解析与比较：`v` 前缀、多段位 `1.0.10 > 1.0.9`、`1.0.11 > 1.0.10`、非法 tag 被忽略、预发布版本过滤。
- 清单解析：正常、缺字段、`schema` 不符、资产缺失。
- 候选选择：平台 key 映射；manifest 缺当前平台资产时回退 API；最新 Release 无当前平台资产时命中更早的可用 Release；跳过 `draft`/`prerelease`。
- 网络异常：超时、403 限流、HTML 错误页导致 JSON 解析失败、清单 404 回退 API。
- 下载校验：SHA-256 正确通过；大小不符/哈希不符拒绝并清理 `.part`；`SHA256SUMS.txt` 回退解析。
- 检查策略：24h 间隔内不重复自动检查、手动检查不受限；`ignoredVersion` 抑制自动提示但手动仍显示；`autoCheckUpdate=off` 不检查。
- 测试注入 fake `Dio`（`MockHttpClientAdapter`）、固定时间函数、临时目录。

### 8.2 Widget 测试

- 设置页：支持平台显示「自动检查更新」「检查更新」，点击「检查更新」注册 fake service 并打开弹窗；iOS/Linux 隐藏。
- 更新弹窗：用 fake service 驱动各状态（checking / available / downloading 进度 / error / readyToInstall），断言按钮与文案；「忽略此版本」「稍后」「立即更新」回调正确。

### 8.3 人工验收清单

- 三端各做一次「安装旧版 → 发布新版 → 启动自动检查/手动检查 → 下载校验 → 安装 → 重启后版本号变为新版，设置/缓存/登录态保留」。
- 断网/慢网/取消下载：不破坏现有安装，可重试。
- 篡改或截断下载文件：校验失败并提示，不进入安装。
- 部分平台构建失败（模拟缺资产）：该平台回退到最近可用 Release 或提示暂无，不弹错版本。
- Windows：安装目录只读 / UAC 取消 / 旧版进程残留超时。
- macOS：无 `/Applications` 写权限时授权流程、审批取消、Intel Mac 提示。
- Android：未授权「安装未知应用」、签名不一致、非 arm64 设备（模拟器 x86_64）。
- 语言切换（简体/繁體/English）后更新弹窗文案正确；`flutter analyze` 与全量 `flutter test` 通过。

## 9. 风险与应对

| 风险 | 影响 | 应对 |
| --- | --- | --- |
| 历史版本号未注入（所有旧 tag 都是 1.0.0） | 无法比较/误报 | 首个带更新功能的版本起由 CI 严格注入版本；本地开发用 `APP_VERSION` 回退 package_info；发布首个版本时人工核对内嵌版本 |
| GitHub API 60 次/小时/IP 限流（共享出口 IP 更易触发） | 检测失败 | 主路径走 `latest.json` CDN；API 仅回退；失败给发布页链接；自动检查 24h 一次 |
| 国内访问 GitHub 慢/不稳定 | 下载失败 | 进度展示与可取消、重试、浏览器打开发布页兜底；预留可配置镜像前缀（不在客户端硬编码第三方代理） |
| Android 签名不一致 / versionCode 不递增 | 无法覆盖安装 | 固定 keystore Secrets；CI 注入递增 versionCode；失败文案引导卸载重装或跳转发布页 |
| macOS 沙箱与 ad-hoc 签名 | 自替换被系统阻止或更新后无法校验 | 关闭 Release 沙箱（推荐）或走方案 B 手动替换；不引入依赖正式签名的 Sparkle；保留备份与回滚 |
| Windows Program Files 权限 / 杀软拦截 | 替换失败 | 助手写权限检测 + UAC 提权 + 回滚 + 结果日志；文档说明便携目录最佳；长期可改安装器 + 签名 |
| 部分平台构建失败的半成品 Release | 拉不到本平台包 | manifest 只写实际资产；回退 API 扫描历史 Release；仍取不到则提示暂无 |
| 任意 tag 发版（如 `Delete`） | 版本解析异常 | workflow 触发收紧/校验 `^v\d+\.\d+\.\d+$` |
| 多窗口子进程重复检查/抢占替换 | 重复提示或退出不完整 | 仅主引擎注册与调度；安装时 `exit(0)` 结束全部窗口 |
| 替换安装目录误伤数据 | 用户数据丢失 | 替换范围仅限安装目录；配置/缓存/日志均在系统应用数据目录，不迁移；更新前不清理应用数据目录 |
| macOS Bundle ID 为占位 `com.example.kuGouMusic` | 未来更换 ID 会丢已有数据 | 一期保持不改；如需更换须做数据目录迁移后再切 |

## 10. 已确认决策与落地说明（2026-01-02）

1. **macOS**：允许关闭 Release App Sandbox（已同步修改 `Release.entitlements` 与 `DebugProfile.entitlements`），采用应用内 `ditto` 解压 + sh 助手替换 `.app`，无写权限时通过 `osascript` 请求管理员授权。
2. **Windows**：保持便携 ZIP + 自替换助手（`assets/update/apply_update_windows.ps1`），不引入安装器与 WinSparkle。
3. **Android**：release keystore Secrets 已配置并保持长期固定，启用 `ota_update` 应用内安装；版本号由 `prepare` job 注入递增 `versionCode`。
4. **启动策略**：启动延迟 4 秒自动检查并弹窗（命中新版本且未被忽略时）；设置页「系统」分组提供「自动检查更新」开关与「检查更新」手动入口，发现新版本弹窗内展示当前/新版本、更新内容与操作按钮。
5. **tag 与发布脚本**：发版 tag 收紧为 `vX.Y.Z`，`.github/workflows/release.yml` 已增加 `prepare` job 与版本注入、Release 更新内容、`latest.json` 与 `SHA256SUMS.txt` 生成；`workflow_dispatch` 调试路径沿用 pubspec 版本且不创建 Release。
6. **平台范围**：iOS 不提供更新功能，Linux 暂不支持（无发布产物/设备），两者均隐藏设置项且不参与自动检查。

对应代码位置：

- 发布侧：`.github/workflows/release.yml`（`prepare` / 三个构建 job / `release`）
- 客户端：`lib/services/app_update_service.dart`、`lib/models/update/update_manifest.dart`、`lib/views/settings/update_dialog.dart`、`lib/main.dart`、`lib/models/settings/settings_model.dart`、`lib/controllers/settings_controller.dart`、`lib/views/settings/settings.dart`
- 安装助手与原生配置：`assets/update/apply_update_windows.ps1`、`assets/update/apply_update_macos.sh`、`android/app/src/main/AndroidManifest.xml`、`android/app/src/main/res/xml/filepaths.xml`、`android/app/build.gradle.kts`、`macos/Runner/*.entitlements`
- 文档与词典：`docs/release.md`、`docs/auto-update.md`、`assets/i18n/{keys,zh_TW,en}.json`
