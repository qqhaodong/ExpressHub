# Android 16 · 快递聚合助手

[获取已签名 APK](https://github.com/qqhaodong/ExpressHub/releases/latest) · [使用说明](../README.md) · [自建记录服务](https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md)

Kotlin、Jetpack Compose、Room 和 WorkManager。目标 API 36，最低 API 30。正式应用 ID 为 `com.expresshub.app`，调试版追加 `.debug`。两者的数据和凭证彼此独立。

## 构建与安装

使用 JDK 17、Android SDK Platform 36、Build Tools 36.0.0、platform-tools、Python 3、Bash 和 OpenSSL。设置 `ANDROID_HOME` 和 `JAVA_HOME` 后，从本目录执行。仓库已含 Gradle Wrapper。

```bash
./gradlew :app:assembleDebug :app:testDebugUnitTest :app:lintDebug
adb devices
# 使用专用 Android 16 模拟器的编号
bash scripts/emulator-test.sh emulator-5554
bash scripts/package-release.sh
adb -s "$ANDROID_SERIAL" install -r app/build/outputs/apk/release/ExpressHub-1.0.0.apk
```

- `emulator-test.sh` 校验模拟器与系统版本，安装 Debug 和测试 APK，运行 DeviceTest 与 JourneyTest。会清理此调试应用的 WebView 临时状态。请使用空白模拟器。
- JVM 报告在 `app/build/reports/tests/testDebugUnitTest/index.html`，Lint 在 `app/build/reports/lint-results-debug.html`，设备测试输出在 `app/build/reports/emulator-test.txt`。
- 发布脚本执行 JVM 测试、Lint 和 R8，完成对齐、签名与验签。首次使用会生成 `~/.config/expresshub/android/express-release.keystore` 和对应的 `store-password`，后续复用。请在私有位置备份二者。不同签名不能直接覆盖安装。
- 公开版首次运行不带 API 地址或密钥。在「我的 → 数据同步与换机恢复」中填写受信任的 HTTPS 服务地址，测试通过后保存或恢复。禁止明文网络流量。

## 数据与识别

- 仅开启淘宝、京东、拼多多的绑定。网页会话串行执行，在进入与退出时清理 Cookie 和 WebStorage。Android Keystore 保护加密密钥，密文按服务、同步键和账号隔离。OkHttp 禁止自动保存 Cookie，原生请求只带选定账号的凭证。
- 通过系统照片选择器读取用户选择的一张图片。ML Kit 中文文字识别模型随应用打包，可离线识别。手动填写与截图识别均支持修改购物来源。保存前请核对运单号和状态。
- 2026-12-31 验证通过 32 项 JVM 测试、15 项模拟器测试和 Lint。另在未登录的专用网络测试中验证三个官方入口可加载。测试图片和 JSON 只在测试源集中使用，公开页面检查不验证本人账号物流。

共享规则、字段和设计变量位于 `../scripts/mobile-contract` 与 `../design/tokens`。从仓库根目录执行 `python3 -B scripts/mobile-contract/generate.py` 可以更新当前分支的生成文件。
