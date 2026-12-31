# iOS 27 · 快递聚合助手

[获取未签名 IPA](https://github.com/qqhaodong/ExpressHub/releases/latest) · [使用说明](../README.md) · [自建记录服务](https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md)

Swift 6、SwiftUI、WebKit、Vision、SQLite 与 Keychain。面向 iPhone，最低系统版本为 iOS 27.0。仓库已含 Xcode 工程与共享 Scheme，日常开发无需重新生成工程。

## 模拟器验证与出包

使用带 iOS 27 模拟器及 iPhoneOS SDK 的 Xcode、Python 3 和 Bash。以下命令在 `ios` 目录执行。

```bash
xcrun simctl list devices available
# 用专用 iOS 27 模拟器的 UDID 设置 SIMULATOR_UDID
bash scripts/emulator-test.sh "$SIMULATOR_UDID"
bash scripts/package.sh public
```

测试包含 ContractTests 与 JourneyTests。界面测试使用隔离库，真实购物账号与外部同步测试需要单独启用。结果在 `build/DerivedData/Logs/Test/*.xcresult`。发布脚本为真实 iPhoneOS 的 arm64 目标构建 Release，检查架构、平台、Info.plist 和 ZIP 完整性。

`build/ExpressHub-1.0.0-unsigned.ipa` 为公开版，不包含服务地址、项目证书、密钥或调试测试模块。首次使用时可以在「我的 → 数据同步与换机恢复」填写自己的 HTTPS 服务、密钥和同步键。

## 侧载

使用 SideStore 等工具导入未签名 IPA，选择个人 Apple ID 签名并安装，按签名有效期续签。也可在 Xcode 打开 `ExpressHub.xcodeproj`，选择自己的 Team、可用 Bundle ID 和已配对设备，开启自动签名后运行。设备若要求信任开发者，请在「设置 → 通用 → VPN 与设备管理」中核对开发者身份，按系统提示启用开发者模式。

更换签名身份、Team 或 Bundle ID 可能使原应用的钥匙串和数据无法继续访问。请先确认业务记录已同步，不要为处理覆盖失败而直接删除个人应用。

## 私有部署可选配置

`bash scripts/package.sh local` 使用仓库外的 `$EXPRESS_IOS_PROFILE`，默认目录为 `~/.config/expresshub/ios`。其中 `LocalService.plist` 仅允许一个名为 `endpoint` 的 HTTPS 字符串，路径以 `/api/v1` 结尾。另备 `express_ca.der` 和 `express_server.der` 两份 DER 格式的公开证书。请使用同一部署环境的受信根证书与服务证书。

本机版将配置加入临时 IPA 目录，保留钥匙串密钥输入，隐藏服务器地址编辑页。密钥不会打进应用。公开版与本机版使用独立的钥匙串命名空间。请勿上传本机版安装包、签名文件或私有部署配置。

## 功能边界

- 可绑定淘宝、京东、拼多多。每次网页登录在独立的非持久化 WKWebsiteDataStore 中完成，原生请求使用独立 URLSession 并手动选取登录会话。新增账号后只刷新当前账号。
- 使用系统照片选择器和 Vision 在本机提取运单信息。只在用户核对并保存后写入手动包裹，抖音商城与 1688 均不再提供网页登录绑定。
- 通知采用本地通知。后台唤醒受系统调度影响，打开应用或下拉刷新可主动更新。
