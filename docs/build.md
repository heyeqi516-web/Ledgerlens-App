# 构建 Ledgerlens

使用 Flutter 3.50.4、JDK 17、Android SDK 36、NDK 28.2.13676358 和 Python 3.12。首次构建需联网下载依赖。先配置好 Flutter 的 Android 工具链。

```sh
cd app
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter build apk --release --no-pub --target-platform android-arm64
cd ..
pwsh -NoProfile -File app/mobile.ps1 schedule -Offline
pwsh -NoProfile -File app/mobile.ps1 lint -Offline
python -B tools/test_ledger_mcp.py
python -B tools/test_ledger_phone.py
```

首次构建后可运行上面的 Android Release Lint。若依赖尚未缓存，去掉 `-Offline`。Windows 上脚本只对 Flutter 生成的 SDK 路径转义盘符冒号，不屏蔽检查项。

正式应用 ID 为 `com.ledgerlens.app`。不带构建标记时使用测试签名；`LEDGER_PUBLISH=true` 使用正式发布密钥，仍保持同一应用 ID。`LEDGER_G=true` 和 `LEDGER_PROBE=true` 分别追加 `.g`、`.probe` 后缀，供并存的演播室与检测版本使用。标准构建产物为 `app/build/app/outputs/flutter-apk/app-release.apk`，CI 上传的 `Ledgerlens-build` 只是临时调试签名包。

## 旧账兼容

在仓库根目录运行 `python -B tools/check_legacy_books.py`。需要 Python 3.12、Dart SDK、本地标签 v1.0.0、v1.0.1、v1.1.0、v1.1.1 和 1.0.2 的基准提交 `9281016`。脚本使用各版示例账本的原始导出代码，再由当前版本导入、保存、冷启动并重新导出，比较余额、账户标识、流水方向、金额、周期及所有导出字段。仅在信任本地历史代码时运行。

## 页面检查

在 `app` 目录运行 `flutter test --no-pub tool/layout_review.dart`。默认使用内存中的示例账本，按 360 × 780 深色、390 × 844 浅色依次打开主要页面和帮助面板。无需接手机或配置 API。

要保存截图，指定有权在本机使用的中文字体。以下命令中的路径请替换为本机文件。

```sh
flutter test --no-pub --concurrency=1 --dart-define=LEDGER_REVIEW_ALL=true --dart-define=LEDGER_REVIEW_FONT=/path/to/font.ttf tool/layout_review.dart
```

- `LEDGER_REVIEW_REDMI=true` 改用 1280 × 2772、520 dpi、标准字号的深浅色两组布局。配合本地字体可导出原尺寸界面图。可用 `--plain-name "使用引导"` 逐步检查引导。
- `LEDGER_REVIEW_ALL=true` 运行 8 种屏幕与字号组合，覆盖 320 dp 窄屏、200% 字号和 600 dp 宽屏。
- `LEDGER_REVIEW_HIDDEN=true` 隐藏金额，`LEDGER_REVIEW_ENGLISH=true` 切换英文。可用 `--plain-name "全部设置"` 限定入口。
- 截图保存在 `app/build/layout-review/`。仅供检查布局和阅读顺序。系统权限、真实键盘及动效需另做设备验证。

## 截图识别

Android 从 Maven Central 获取 ONNX Runtime 1.24.3。PP-OCRv6 tiny 的检测和识别模型已放在 [assets/ocr](../app/android/app/src/main/assets/ocr)，无需另行下载。模型来源和许可见[第三方声明](../NOTICE.md)。更新模型时同步核对来源、许可与 [prepare_source.py](../tools/prepare_source.py) 中的 SHA-256。打包源码时会分别校验 Git 提交和 APK 中的模型、各架构原生库与许可文件。

## 离线语音

构建 APK 时，[prepare_voice.py](../tools/prepare_voice.py) 只取固定版本的 sherpa-onnx 运行库并校验 SHA-256。旧版构建缓存中的语音模型不会进入安装包。正式版只发 ARM64，原生库在 APK 中压缩存放，安装时由 Android 解压。

语音识别包独立发布。以下命令在仓库根目录运行。从上游获取并验证四个模型文件后重新打包。缓存位于 `app/android/.gradle/ledger-speech`，已有完整缓存可加 `--offline`。

```powershell
python -B tools/prepare_voice.py --pack app/build/Ledger-voice-xasr-v1.zip
pwsh -NoProfile -File app/mobile.ps1 schedule -Offline -SpeechPack (Resolve-Path app/build/Ledger-voice-xasr-v1.zip).Path
```

先构建一次 APK，生成 JVM 测试依赖。要核对两条线路，在上面的 `schedule` 命令末尾加 `-ModelScopePack <原始.tar.bz2路径>`。魔搭提供 k2-fsa 的固定版本归档，GitHub 提供 Ledger ZIP，两个归档解出的模型和词表必须逐字节相同。

下载地址、包大小和归档摘要见 [SpeechSources.kt](../app/android/app/src/main/kotlin/dev/sierror/ledger/SpeechSources.kt)。如需升级模型，同时更新 [SpeechArchive.kt](../app/android/app/src/main/kotlin/dev/sierror/ledger/SpeechArchive.kt) 的固定文件清单、归档布局、识别配置及测试。保留此前发布的语音包。

### 可选端侧模型

Android 运行库使用 Google Maven 的 LiteRT-LM 0.20.1。文本模型不参与 APK 构建。从「设置」进入「语音整理」或「图片整理」，选择「端侧模型」可直接下载或从文件导入。两处共用同一份模型，各自决定是否使用。导入仅接受[指定的 Qwen3 0.6B INT4 非思考版](https://huggingface.co/litert-community/Qwen3-0.6B-int4/resolve/677c3daa175e7950962460ef052355a7f92e3049/qwen3_0.6b_nothink_q4_block32_ekv1280.litertlm)，347,251,840 字节，SHA-256 为 `2df6821ec12702dafd33915e7a1a1adc7c4b053f3672fd9555dfaf3a114c4139`。两种路径共用大小和摘要校验。变更模型时同时核对来源、许可、摘要、旧缓存命名、设备兼容、冷启动耗时和纠错样例。

## 自行签名

用自己的密钥库设置 `LEDGER_KEYSTORE`（绝对路径）、`LEDGER_STORE_PASSWORD`、`LEDGER_KEY_ALIAS`、`LEDGER_KEY_PASSWORD`，再运行下列命令。Ledgerlens 的发布仓库是 `app/lib/release_info.dart` 中的 `projectReleaseRepo`；若更换仓库或应用 ID，需要同步原生安装校验、`app/lib/connections.dart`、电脑助手源码链接和隐私说明。

```powershell
pwsh -NoProfile -File app/mobile.ps1 publish -Architecture android-arm64
python -B tools/prepare_source.py app/build/Ledger-1.1.3-android-arm64-signed.apk Ledgerlens-1.1.3-source.zip
```

`publish` 仅在本地签名。源码包从当前 Git 提交生成，构建前先提交并核对工作树。[GitHub Actions](../.github/workflows/ci.yml) 在推送、拉取请求和手动运行时验证测试与 ARM64 构建，不持有正式密钥，也不会自动发布。联网测试和需要本地图片样本的测试默认跳过。

## 发布 Ledgerlens 更新

公开仓库为 [heyeqi516-web/Ledgerlens-App](https://github.com/heyeqi516-web/Ledgerlens-App)。每个正式版本都要同时提高 `app/pubspec.yaml` 的语义版本号和构建号（例如 `1.1.3+41`），并让 `app/lib/connections.dart` 的 `appVersion` 与版本名一致，否则自动更新不会接受安装包。版本标签必须为 `v<版本名>`，正式资产名为 `Ledgerlens-<版本名>.apk`。

1. 将代码和标签推到公开仓库，等待该提交的 Android CI 测试与 ARM64 构建通过。
2. 下载 CI 的 `Ledgerlens-build` 临时包，用与上一正式版相同的发布密钥签名，并用 `apksigner verify --print-certs` 核对签名证书指纹。
3. 重新计算正式 APK 的 SHA-256、大小与版本号；发布 GitHub Release（非草稿、非预发布），上传正式命名且已签名的 APK，正文写更新记录。
4. 在已安装上一正式版的设备上运行一次应用内检查、下载与系统安装。未开启自动检查的安装不会被静默改动；测试必须保留已有账本，不能覆盖用户数据。

更新器只接受公开仓库 `heyeqi516-web/Ledgerlens-App` 的 `vMAJOR.MINOR.PATCH` 标签和 `Ledgerlens-<版本名>.apk`，包名必须为 `com.ledgerlens.app`，还必须验证更大版本名、更大构建号、SHA-256、文件大小与安装前后签名完全一致。任何一项不满足都不会触发安装。
