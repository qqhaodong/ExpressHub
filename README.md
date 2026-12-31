<p align="center">
  <img src="design/slices/ios/Assets.xcassets/AppIcon.appiconset/icon_1024x1_1024.png" width="104" alt="快递聚合助手应用图标">
</p>
<h1 align="center">快递聚合助手 · ExpressHub</h1>
<p align="center">按取件地点和手机尾号整理包裹，把同一站点的取件码一次带走。</p>
<p align="center">
  <a href="https://github.com/qqhaodong/ExpressHub/releases/latest">下载安装包</a> ·
  <a href="#从哪里开始">使用说明</a> ·
  <a href="https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md">部署同步服务</a> ·
  <a href="#代码与设计资料">源码与设计</a>
</p>

<p align="center">
  <img width="29%" src="design/exports/01-home-pending.png" alt="待取件地点分组设计稿">
  <img width="29%" src="design/exports/07-detail-pending.png" alt="取件码与物流详情设计稿">
  <img width="29%" src="design/exports/08-home-transit.png" alt="在途列表设计稿">
</p>

上图为早期视觉稿。当前版本可绑定 **淘宝、京东、拼多多**，每个渠道最多 3 个账号。抖音商城支持截图导入，1688 和小红书等平台可在添加快递时选择来源。

## 从哪里开始

| 平台 | [最新发布](https://github.com/qqhaodong/ExpressHub/releases/latest)中的文件 | 安装方式 |
| --- | --- | --- |
| Android 16 | 已签名 APK | 下载到手机后打开安装，核对来源和摘要 |
| iOS 27 | 未签名 IPA | 在 SideStore 等工具中用自己的 Apple ID 签名侧载，按签名有效期续签 |
| HarmonyOS 7 | ARM64 未签名 HAP | 使用自己的开发者证书与设备授权文件签名后侧载，或按[鸿蒙构建说明](https://github.com/qqhaodong/ExpressHub/blob/harmony/harmony/README.md)从源码安装 |

**首次打开可以直接使用。** 公开版的 API 地址和密钥为空。需要多机共享时，建议先配置同步，再添加账号与包裹。

1. 在「渠道」里打开购物平台的官方页面，由本人完成登录。绑定后会自动读取该账号。遇到验证码、风控或凭证过期时，按平台要求操作。读到订单后可能仍需加载物流详情，页面没有可验证内容时会说明原因。
2. 在「快递 → 菜单 → 添加快递」录入单号。购物渠道可选淘宝、拼多多、京东、抖音商城、1688、小红书、天猫、闲鱼、快手小店、唯品会、得物、微信小店、苏宁易购、转转、小米商城、华为商城、美团闪购或其他平台。来源标签会随手动单保存，选择标签不会绑定购物账号。
3. 导入抖音商城截图时，选择一张含**快递运单号**的物流详情图。核对快递公司、状态、尾号和取件码后再保存。只有订单号、快递单号不明确或多个包裹时，请重新截图或手动填写。
4. 首页按待取件、在途、已取件分类。可按地点或尾号分组、复制整组取件码、标记已取和撤回。派送中归在途，驿站代收后仍需取件的包裹归待取件。初次同步跳过已完成的历史包裹。

### 多台设备共享

在「我的 → 数据同步与换机恢复」填写你信任的 **HTTPS 服务地址、API 密钥、同步键**，测试连接后保存。服务地址支持以 `/api/v1` 结尾。使用系统信任的证书，密钥由[自建服务](https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md)的管理员提供。本项目不提供公用同步服务器。

- 同一服务、同一同步键共享记录。同步键默认 `default`，属于记录分组标识。只与可信使用者共享 API 密钥。
- 本机空间、不同服务器、不同同步键的记录相互隔离。切换空间不会把旧空间的数据自动传到新地址。可选择「返回仅本机空间」查看原记录。
- 换机使用「换机恢复」拉取记录，购物账号需要重新登录。登录会话、原始截图、识别全文留在本机。开启同步后会上传账号标识、包裹、取件码、地点、尾号、归档及相关业务记录，请妥善保护服务和备份。
- 已取件默认保留 90 天，可选 30、90 或 180 天。清空已取件会影响同一同步空间，待取件和在途保留。

## 代码与设计资料

`main` 保存文档、设计和交互原型。选择下面的分支即可单独构建对应工程。各移动端分支都带有自己的共享规则与测试向量。

| 分支 | 内容 | 构建入口 |
| --- | --- | --- |
| [android](https://github.com/qqhaodong/ExpressHub/tree/android) | Kotlin、Jetpack Compose、Room、Android Keystore | [Android README](https://github.com/qqhaodong/ExpressHub/blob/android/android/README.md) |
| [ios](https://github.com/qqhaodong/ExpressHub/tree/ios) | Swift 6、SwiftUI、WebKit、SQLite、Keychain | [iOS README](https://github.com/qqhaodong/ExpressHub/blob/ios/ios/README.md) |
| [harmony](https://github.com/qqhaodong/ExpressHub/tree/harmony) | ArkTS、ArkUI、ArkWeb、ArkData、Asset Store | [HarmonyOS README](https://github.com/qqhaodong/ExpressHub/blob/harmony/harmony/README.md) |
| [backend](https://github.com/qqhaodong/ExpressHub/tree/backend) | FastAPI、SQLAlchemy、MySQL 8.0、Docker Compose | [后端 README](https://github.com/qqhaodong/ExpressHub/blob/backend/backend/README.md) |

```bash
git clone --single-branch --branch android https://github.com/qqhaodong/ExpressHub.git
cd ExpressHub/android
./gradlew :app:testDebugUnitTest :app:lintDebug :app:assembleDebug
```

- [版本验证记录](docs/dev-progress/2026-12-31.md) · [方案说明书](docs/solution/快递聚合助手-解决方案说明书.docx) · [演示文稿](presentation/快递聚合助手-方案汇报/快递聚合助手-方案汇报.pptx)
- [架构](docs/architecture/01-多端系统技术架构设计.md) · [API 契约](docs/api/02-API接口设计文档.md) · [数据库初始化脚本](docs/database/schema.sql)
- [视觉规范](docs/ui/05-UI视觉设计规范.md) · [设计稿](design/exports) · [三端切图](design/slices) · [交互原型](prototype/index.html)

下载仓库后用浏览器打开 `design/boards/index.html` 或 `prototype/index.html`。原始方案、原型、早期 PRD 与设计稿保留了产品演进过程，其中五渠道绑定、示例服务器和早期存储方式已变更。请以本页、各工程 README 及对应版本发布说明为准。

本项目与所列购物平台没有隶属关系。官方页面和登录流程可能变化，真实取件信息以官方订单及站点为准。请仅使用本人有权访问的账号。提交问题时请先遮盖姓名、地址、手机号、运单号、取件码和登录信息。
