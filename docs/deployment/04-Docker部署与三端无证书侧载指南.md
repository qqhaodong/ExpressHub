# Docker 部署与三端无证书侧载指南

> **早期设计资料** · 公开文档中的 192.0.2.10 仅为示例。v1.0.0 的登录绑定仅支持淘宝、京东和拼多多。抖音商城支持截图导入，手动包裹的购物来源使用已有的 `shop` 字段。公开版不带服务地址，需自行配置受信任的 HTTPS 服务。请参阅[当前使用说明](../../README.md)。

| 项目 | 内容 |
| --- | --- |
| 适用版本 | 配套《01-多端系统技术架构设计.md》v1.0 |
| 目标平台 | iOS 27（无付费证书侧载）、Android 16（自签 APK 直装）、鸿蒙 7（免费调试证书侧载） |
| 服务器 | **`192.0.2.10`**（Linux，建议 Ubuntu 22.04/24.04 或 Debian 12） |
| 域名要求 | **不需要任何域名**，全部使用 IP + 端口直连 |

---

## 第一部分：服务器 Docker API 部署（独立容器）

### 1. 先搞懂部署结构（两种场景二选一）

- **场景 A（可选，已有宿主机 MySQL）**：
  - MySQL 8 装在 `192.0.2.10` 宿主机上（监听 `127.0.0.1:3306`）。
  - 只把 API 装进**一个独立 Docker 容器** `express-api`，用 `network_mode: host` 直接监听宿主机 `8080` 端口，通过 `127.0.0.1:3306` 读写数据库。
  - 使用文件：`backend/Dockerfile` + `backend/docker-compose.yml`。
- **场景 B（本次部署，两个独立容器）**：
  - `docker-compose.with-mysql.yml` 同时拉起两个独立容器：`express-mysql`（MySQL 8.0）和 `express-api`（FastAPI）。
  - `express-api` 对公网映射 8080 和 8443。`express-mysql` 只加入内部存储网络，不向宿主机发布 3306。
  - 自动挂载 `../docs/database/schema.sql` 初始化表结构。

### 2. 服务器准备

本次已在 `192.0.2.10` 部署。更新前核对机器、备份、SSH 主机指纹以及现有 Docker 容器。要求能通过 Docker Compose、Bash、OpenSSL 完成部署，公网保留 8080、8443 和授权管理入口，不发布 MySQL 端口。避免一键重置现有防火墙或覆盖其他项目目录。应用升级不自动迁移旧表结构。

### 3. 场景 A 使用已有宿主机数据库

仅限使用 Linux 宿主机 MySQL 的独立部署。保留 `/opt/express-hub/backend` 与 `/opt/express-hub/docs/database/schema.sql` 的相对位置，按 [数据库说明](../database/03-数据库设计与说明.md) 初始化空库并给 `express_app` 最小读写权限。在服务器 `backend/.env` 写入 `DB_PASSWORD` 和 `API_SECRET_KEY`，文件权限 600。数据库密码需适合拼入连接 URL。服务密钥使用至少 32 位随机字符。私密值不写进 Compose 或版本库。此模式不与场景 B 同机共用端口。

```bash
cd /opt/express-hub/backend
./deploy.sh --prepare
docker compose up -d --build --wait
curl -fsS http://127.0.0.1:8080/api/v1/health
```

### 4. 场景 B 使用项目自带的 MySQL 容器

在已配置目标主机 SSH 别名的部署电脑执行，工作目录为项目根目录。脚本核对项目管理标记并复用已有密钥和数据卷。前两条用于部署，最后一条可单独只读验收。

```bash
cd backend
./deploy-remote.sh my-server
python3 verify_live.py
```

服务器上用 `cd /opt/express-hub/backend && docker compose -f docker-compose.with-mysql.yml ps` 查看两容器健康状态。`./backup.sh` 执行手动备份。首次运行、持久卷、初始化和恢复注意事项见 [后端运行说明](../../backend/README.md)。

### 5. HTTPS 和证书

`deploy.sh` 用项目私有签发机构生成带 IP SAN 的服务证书。证书和服务私钥以只读目录挂载，签发机构私钥不进入 API 容器。服务器同时提供健康检查及经 8443 认证的业务请求。三端使用项目的公开信任材料。更换签发机构或公钥后需重新配置移动端并出包。`/docs`、`/openapi.json` 与业务路由均强制三项认证，普通浏览器无请求头时会收到 401。只有 `GET /api/v1/health` 允许匿名访问。

---

## 第二部分：三端 App 服务器连接配置（无域名必配）

三端进入「我的 → 数据同步与换机恢复」进行配置。
- **API 地址**默认 `https://192.0.2.10:8443/api/v1`，仅在明确允许的明文联调中使用 `http://192.0.2.10:8080/api/v1`。
- **API 密钥**从部署电脑的 `~/.config/expresshub/api-key` 私下读取，在手机输入并保存在设备安全存储。
- **同步键（X-Owner-Key）**：默认 `default`（多台手机填同一个自定义字符串就能共享记录）
- 页面提供「测试连接」按钮（调 `/health` 与一次鉴权测试），绿字显示“连接成功 · 数据库正常”或红字提示具体原因（连不上 IP / 密钥不对 / 同步键被拒）。

以下片段仅说明联调权限，不能覆盖工程中包含专用证书和公钥检查的完整文件。

- **iOS（`Info.plist`）**：使用纯 IP+HTTP 时必须放开 ATS（`NSExceptionDomains` 不支持写 IP）：
  ```xml
  <key>NSAppTransportSecurity</key>
  <dict>
    <key>NSAllowsArbitraryLoads</key>
    <true/>
  </dict>
  ```
  同时声明自定义 URL Scheme 白名单（用于跳官方 App）：`LSApplicationQueriesSchemes` 加 `taobao`、`pinduoduo`、`snssdk1128`、`openapp.jdmobile`。

- **Android 16（`res/xml/network_security_config.xml`）**：只对 `192.0.2.10` 放行明文 HTTP，不影响其他网络安全：
  ```xml
  <?xml version="1.0" encoding="utf-8"?>
  <network-security-config>
    <base-config cleartextTrafficPermitted="false" />
    <domain-config cleartextTrafficPermitted="true">
      <domain includeSubdomains="false">192.0.2.10</domain>
    </domain-config>
  </network-security-config>
  ```

- **鸿蒙 7（`resources/base/profile/network_config.json`）**：同理对指定 IP 放行，并在 `module.json5` 中声明 `ohos.permission.INTERNET` 权限和 `networkSecurityConfig` 引用。

---

## 第三部分：三端「无证书侧载」详细操作

### 先把实话讲清楚（重要）
- **iOS 27 和鸿蒙 7 系统本身强制校验签名**，不存在“完全不签名就能装”的 App。你要的“无证书侧载”= **不花苹果/华为官方开发者证书年费、不上架应用商店**，用下面免费的个人自签或调试签名方式装到你自己手机上。
- 侧载模式下**远程推送（苹果 APNs / 华为 Push Kit）不可用**，所以三端统一使用 **本地通知 + 打开 App/下拉刷新 + 系统允许的后台刷新任务**，不会因为没推送就漏取件（App 内失败账号提示、下拉刷新都是本地即时呈现）。
- 记录已存到 `192.0.2.10` 数据库，**侧载重装、换包、覆盖签名都不会丢已取件记录**，重装后只需重登购物账号拿 Cookie。

---

### 1. iOS 27：免费 Apple ID 自签 IPA 侧载（推荐 SideStore 自动 7 天续签）

#### 准备工具
- 一台电脑（Mac 最佳；Windows 也可配合 Sideloadly/AltStore 电脑版）。
- 一个 **免费 Apple ID**（自己平时用的即可，不需要 99 美元开发者会员）。
- iPhone 升级至 iOS 27，开启「设置 → 隐私与安全性 → 开发者模式」（开启后需重启手机确认）。

#### 步骤 A　构建 iOS 真机 IPA

在 `ios/` 中先执行 `./scripts/emulator-test.sh "$SIMULATOR_UDID"`，通过后运行 `./scripts/package.sh`，产出 `build/ExpressHub-1.0.0-unsigned.ipa`。此包为 iPhoneOS arm64，需要本人重签。也可打开 `ExpressHub.xcodeproj`，在 Signing & Capabilities 开启 Automatically manage signing，选择 Personal Team 和手机后 Run。详见 [iOS 工程](../../ios/README.md)。

#### 步骤 B：用 SideStore 安装与自动续签（推荐）
1. 电脑安装 AltServer（SideStore 官方推荐通过 AltServer 首次安装 SideStore 到手机），手机连电脑数据线。
2. AltServer 菜单选择 **Install AltStore / SideStore** → 输入你的**免费 Apple ID 和密码**（密码只发给苹果官方验证接口，用于生成 7 天签名证书）→ 手机桌面出现 SideStore 图标。
3. 在 iPhone「设置 → 通用 → VPN与设备管理」里信任你的 Apple ID 证书（开发者 App 信任）。
4. 把 `ExpressHub-1.0.0-unsigned.ipa` 通过 AirDrop（隔空投送）或微信文件传到 iPhone → 分享/用 **SideStore 打开**（或在 SideStore 的 My Apps 右上角 `+` 选择该 IPA）。
5. SideStore 提示输入一次 Apple ID 登录后即可签名安装完成，桌面出现「快递聚合助手」图标。

#### 关于 7 天有效期怎么办（重点）
- 免费个人证书签名的 App **有效期只有 7 天**，到期不续签图标会打不开（手机数据不丢，续签即恢复）。
- **SideStore 自动续签**：在 SideStore 设置里开启 **Automatic App Refresh（自动刷新续签）**，并按引导配置好它自带的本地 **SideStore VPN**（这个 VPN 只是让手机以为连到了家里的电脑，所有流量不经过外网，只用于本地自签续签）。只要手机每 7 天内能正常开启本地 VPN 和后台刷新，SideStore 会自动在后台帮你续签，不需要电脑。
- **备选工具 Sideloadly / AltStore**：电脑上打开 Sideloadly → 连手机拖入 IPA → 输免费 Apple ID 安装，同样 7 天；AltStore 可通过同一 Wi-Fi 下的电脑 AltServer 自动无线续签（需电脑常开 AltServer）。
- **关于 TrollStore（巨魔商店）**：它能永久签，但依赖特定老版本 iOS 漏洞，**iOS 27 不可默认认为支持**，因此本方案不依赖 TrollStore，以 SideStore 免费签为主。

#### iOS 侧载注意事项汇总
- 一台手机免费 Apple ID 最多同时装 **3 个自签 App**（我们只占 1 个名额）。
- 通知只能发**本地通知**；iOS 后台任务 `BGAppRefreshTask` 由系统决定唤醒时机（可能几小时一次），日常靠「打开 App 立即刷 + 下拉刷新」。

---

### 2. 鸿蒙 7：免费调试证书侧载（DevEco Studio 自动签名 + `hdc` 安装）

#### 准备条件
- 华为账号（免费注册即可，不需要企业认证/上架）。
- 电脑安装 **DevEco Studio**（支持 HarmonyOS 7 对应 API 版本）。
- 鸿蒙 7 手机开启 **开发者模式**（设置 → 关于手机 → 连续点版本号 7 次）→ 开启 **USB 调试**（无线调试也可）。

#### 步骤 A：DevEco Studio 一键自动签名（最省事，推荐）
1. 在项目根目录执行 `python3 harmony/scripts/build.py --prepare-ide`，用 DevEco Studio 打开输出的英文路径，连接并授权要签名的真机。详见 [鸿蒙工程](../../harmony/README.md)。
2. 菜单 **File → Project Structure → Project → Signing Configs**，勾选 **Automatically generate signature（自动签名）/ 支持调试设备自动注册**。
3. 登录你的华为账号：DevEco Studio 会自动向华为申请**免费调试证书（`.cer`）**、**调试描述文件（`.p7b`，自动包含你当前这台手机的 UDID）** 并写好签名配置。
4. 点右上角 **Run（绿色三角）** 直接编译 `.hap` 并安装到手机启动；或在 Build 菜单 **Build Hap(s)/APP(s) → Build Hap(s)** 生成带签名的调试包（通常在 `entry/build/default/outputs/default/` 下，文件名形如 `entry-default-signed.hap`）。

#### 步骤 B：用 `hdc` 命令行安装已签好的 HAP（适合发给自己另一台手机装）
1. 在 DevEco Studio 的 Terminal 或系统终端确认 `hdc` 可用（DevEco 自带 `sdk/.../toolchains/hdc`）。
2. 手机连电脑（或同一局域网开无线调试 `hdc tconn 手机IP:端口`），执行：
   ```bash
   # 查看已连接设备，确认设备在线
   hdc list targets
   # 安装已签名的调试 HAP 包（-r 表示覆盖安装，保留应用数据）
   hdc -t "$DEVICE" install -r entry/build/default/outputs/default/entry-default-signed.hap
   ```

   请将 `DEVICE` 设为上一步核对的设备标识。签名校验失败时，先检查开发者授权、目标 UDID、签名和应用标识 `com.expresshub.app`。重新签名应使用同一身份。不要直接卸载，未同步数据和本机凭据可能丢失。

#### 鸿蒙侧载有效期与限制
- 免费调试证书有效期通常 **1 年**（以华为当时规则为准），到期前在 DevEco Studio 里重新跑一次「自动签名 → Run」就能无缝续上，比 iOS 每 7 天续签省心很多。
- 只能装到**调试 Profile 里登记过 UDID 的设备**上，发给别人没登记 UDID 的手机装不上（这是华为系统安全限制，不是软件问题）。
- 不能用华为 Push Kit 商业推送，统一走**本地通知**。

---

### 3. Android 16：自签 APK 直接安装（最简单）

#### 使用项目签名脚本

在 `android/` 中运行。`QA_SERIAL` 选独立的测试模拟器，`DEVICE` 为本人授权安装设备，两者分别指定。安装命令只在已经确认目标设备后执行。

```bash
./scripts/emulator-test.sh "$QA_SERIAL"
./scripts/package-release.sh
adb -s "$DEVICE" install -r app/build/outputs/apk/release/ExpressHub-1.0.0.apk
```

也可通过数据线将签名 APK 复制到手机，在文件管理器打开并按提示安装。签名脚本首次生成项目专用密钥，后续复用。备份 `~/.config/expresshub/android/express-release.keystore` 和同目录 `store-password` 两个文件。不要将密码写入命令行、Gradle 配置或项目目录。包已通过签名和 16 KiB 对齐检查，详见 [Android 工程](../../android/README.md)。

#### Android 16 侧载注意点
- **签名证书必须前后一致**：以后升级 APK 必须用同一个 `express-release.keystore` 签名，否则覆盖安装报 `INSTALL_FAILED_UPDATE_INCOMPATIBLE`。万一换了证书，先卸载旧版再装新版（**卸载前先确保记录已同步到远端 MySQL**，重装后输入 ApiKey 一键拉回记录）。
- Android 16 要求 `targetSdkVersion` 符合平台下限（我们目标 API 36 完全满足）。
- 想要 Android 后台定时刷新更积极：在系统设置里给 App 开启「自启动」、电池策略设为「不限制」、允许通知权限（Android 16 首次弹窗请求通知权限时要允许）。

---

## 第四部分：首次联调验收清单（照勾即可）

部署完服务器 + 三端侧载安装后，按下面顺序走一遍：

- [ ] 浏览器打开 `http://192.0.2.10:8080/api/v1/health` 返回 `db: ok`。
- [ ] 三端任意一端 App 设置页填好服务器地址、ApiKey、同步键，点「测试连接」显示绿字成功。
- [ ] 在 App 内绑定一个购物账号（如淘宝），填备注「主号」→ 完成首次同步 → 数据库 `channel_accounts` 表能查到这 1 行记录，且表中**没有任何 Cookie 字段**。
- [ ] 首页刷新出包裹 → 查数据库 `packages` 表有对应行，`phone_tail` 正确。
- [ ] 手动点一个包裹「我已取件」→ 数据库 `pickup_records` 表新增 1 行；再重复同步一次确认**不会多出第 2 行**。
- [ ] 在「菜单 → 添加快递」手动加一个新单号 + 新手机号尾号 `5566` → 数据库 `packages`（`source_type='manual'`）与 `phone_profiles`（`5566`）都有新记录。
- [ ] 用第二台手机（不同平台也行）用**同一个 ApiKey 与同步键**安装侧载 → 打开 App 后拉取记录 → 能看到第一台手机同步上来的包裹与已取件记录。
- [ ] 第一台手机重新侧载覆盖安装 → 重新填 ApiKey 同步键 → 已取件记录与手机号备注完整恢复。
