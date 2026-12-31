# iOS 技术方案与目录规划（早期单端规划参考）

> **早期设计资料** · 公开文档中的 192.0.2.10 仅为示例。v1.0.0 的登录绑定仅支持淘宝、京东和拼多多。抖音商城支持截图导入，手动包裹的购物来源使用已有的 `shop` 字段。公开版不带服务地址，需自行配置受信任的 HTTPS 服务。请参阅[当前使用说明](../../README.md)。

> **【文档索引说明】** 本文为早期 iOS 单端初步规划；最新多端总体架构（iOS 27 / Android 16 / 鸿蒙 7、记录上远端数据库、独立 Docker API）请以同目录 **`01-多端系统技术架构设计.md`** 及最终 **`../solution/快递聚合助手-解决方案说明书.docx`** 为准。


> 用途：说明后续写正式 iOS 代码时怎么分层、目录怎么对应、Cookie 怎么存、多账号怎么防顶号、基线规则怎么落地。
> 已并入拍板结论：**每渠道支持多账号，上限 3 个**。
> 当前阶段只落规划，不在 `ios/` 写未经决策验证的业务代码。

## 1. 技术选型
- **语言与界面**：Swift 5.9+、SwiftUI（声明式 UI，适合卡片 + 分组列表 + 分段 Tab）。
- **最低系统**：iOS 16.0（覆盖绝大多数在用 iPhone，原生支持 `NavigationStack`、SwiftData）。
- **本地存储**：
  - Cookie / 登录凭证 → **Keychain Services**（加密、安全，推荐设置 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`）。
  - 包裹、分组规则、手机号、同步日志 → **GRDB (SQLite)** 或 **SwiftData**（建议 GRDB，方便精确控制快照表与 `picked_packages` 迁移事务）。
- **网页登录**：`WKWebView` + 每个登录会话独立的 `WKWebsiteDataStore`（iOS 17+ 可用 `WKWebsiteDataStore(forIdentifier:)`；iOS 16 用独立 `nonPersistent()` 数据空间，登录抓到 Cookie 后立即写入 Keychain 再销毁临时网页环境），**严禁多账号共用 `WKWebsiteDataStore.default()`**（否则登 B 号顶掉 A 号）。
- **网络请求**：`URLSession`（`async/await` + `TaskGroup` 并发 5 渠道）；同时预留 **WKWebView 内 `fetch()` 执行 JS** 的发包通道，应对带复杂签名的接口。
- **后台任务**：`BackgroundTasks`（`BGAppRefreshTask`）+ `UserNotifications` 本地通知。

## 2. 目录与代码模块映射（对应 `ios/`）

```text
ios/
├── ExpressHub/
│   ├── App/
│   │   ├── ExpressHubApp.swift          # @main 入口；注入 SyncEngine；onAppear/scenePhase 触发冷启动刷新
│   │   └── RootTabView.swift            # 底部 3 Tab：快递 / 渠道 / 我的
│   ├── Core/
│   │   ├── Auth/
│   │   │   ├── CookieVault.swift        # Keychain 读写删 Cookie（key 为 cookie_{channelId}_{accountId}）
│   │   │   ├── WebLoginView.swift        # 带独立 WKWebsiteDataStore 的 WKWebView 容器（多账号互不污染）
│   │   │   └── CookieCaptureService.swift # 汇总 Cookie、校验并拿 platformUid 做防重复检测
│   │   ├── Models/
│   │   │   ├── Package.swift            # 包裹模型（channelId, trackingNo, status, location, pickupCode, phoneTail...）
│   │   │   ├── ChannelAccount.swift     # 已绑账号实例模型（accountId, channelId, remarkName, platformUid...）
│   │   │   ├── GroupRule.swift          # 分组规则枚举：locationThenPhone / phoneThenLocation / flat
│   │   │   └── SyncModels.swift         # 刷新结果、渠道错误类型
│   │   ├── Networking/
│   │   │   ├── ChannelAdapter.swift     # 协议：定义登录页URL、Cookie域名、拉包裹方法、状态映射
│   │   │   ├── HTTPClient.swift         # 独立 URLSessionConfiguration（httpShouldSetCookies=false）手动塞 Cookie，15s 超时
│   │   │   └── WebContextClient.swift   # 在 WKWebView 内执行 JS fetch（绕过部分前端签名限制）
│   │   │   └── Adapters/                # TaoBaoAdapter / JDAdapter / DouyinAdapter / PDDAdapter / Ali1688Adapter
│   │   ├── Storage/
│   │   │   ├── DatabaseManager.swift    # 建表、事务迁移（active -> picked）
│   │   │   └── PackageRepository.swift  # 查询三分类、按分组规则聚合、手动标记已取
│   │   └── Sync/
│   │       ├── SyncEngine.swift         # Actor 单例；按账号拉取：跨渠道并发、同渠道多账号错峰0.3~1s串行调度
│   │       ├── StatusClassifier.swift   # 原始物流文案 → 一级分类映射（含“驿站代收待取”纠偏）
│   │       └── BackgroundRefreshScheduler.swift # BGTaskScheduler 注册与提交
│   ├── Features/
│   │   ├── Home/                        # PackageHomeView（三段Tab）、GroupSectionView、PackageCardView、FilterSheet
│   │   ├── PackageDetail/               # PackageDetailView、PickupCodeBanner、OfficialAppLauncher（URL Schemes）
│   │   ├── Grouping/                    # GroupRuleSheet、GroupCodesSummarySheet（一键复制整组取件码）
│   │   ├── Channels/                    # ChannelListView、BindMethodSheet、ManualCookieSheet、WebLoginSheet
│   │   └── Settings/                    # SettingsHomeView、PhoneManageView、SyncSettingsView、PrivacyDataView
│   ├── Resources/                       # Assets.xcassets（5 渠道图标、AppIcon）、Info.plist（后台刷新权限、URL Schemes 白名单）
│   └── Utilities/                       # KeychainHelper、PhoneMasker、PasteboardHelper、Logger
├── ExpressHubTests/                     # 状态分类器单测、基线迁移规则单测、Cookie 解析单测
└── ExpressHubUITests/                   # 关键闭环 UI 测试：绑定→刷新→标记已取
```

## 3. Info.plist 关键预置项（正式编码时配置）
- `UIBackgroundModes` 包含 `fetch`。
- `BGTaskSchedulerPermittedIdentifiers`：如 `com.example.expresshub.refresh`。
- `LSApplicationQueriesSchemes`：声明 `taobao`、`pinduoduo`、`snssdk1128`（抖音）、`openapp.jdmobile`（京东）等，否则 iOS 上无法检测/唤起官方 App。

## 4. 多账号防顶号与绑定约束实现要点
1. **登录会话隔离**：新增账号时临时创建非共享 `WKWebsiteDataStore`，监听其 `httpCookieStore`；抓到 Cookie 并拿到 `platformUid` 后立即写入 Keychain（`cookie_{channelId}_{accountId}`），不需要为这个账号长期保留整个网页容器，节省内存。
2. **防重复与上限校验（数据库事务内执行）**：
   - 表 `channel_accounts` 对 `(channel_id, platform_uid)` 建 `UNIQUE` 索引：若插入冲突则触发「重复绑定」分支，改为 `UPDATE` 原行的 Cookie 引用与状态（保留用户原备注名或让用户选择是否改）。
   - 插入前在同一事务内 `SELECT COUNT(*) FROM channel_accounts WHERE channel_id = ?`，若 `>= 3` 直接抛 `ChannelLimitExceeded(3)`，由 UI 层弹出「已达 3 个上限」弹窗。
3. **拉包裹请求隔离**：`HTTPClient` 使用专属 `URLSessionConfiguration.ephemeral`，设 `httpShouldSetCookies = false`、`httpCookieStorage = nil`，每次请求只把该账号自己的 Cookie 放进 HTTP `Cookie` 头，确保 A 号绝不会带上 B 号 Cookie。
4. **错峰调度**：`SyncEngine` 把所有 `bound` 状态账号按 `channelId` 分组；不同 `channelId` 用 `TaskGroup` 并发；同一 `channelId` 内部用 `for account in group { ...; try? await Task.sleep(nanoseconds: 500_000_000) }` 间隔 0.3~1 秒错峰，降低滑块风控概率。

## 5. 核心算法伪代码：保证“已取件只记绑定后完成的”（多账号版）

```python
def on_account_first_bind_sync(account, remote_packages):
    # 对某一个具体账号（account.channel_id + account.account_id）建基线
    for p in remote_packages:
        if classify(p.raw_status) == Category.PICKED:
            continue  # 关键：绑定前已签收/已取件的历史包裹直接丢弃，绝不进库
        p.account_id = account.account_id
        db.upsert_active(p)  # 只进该账号的在途/待取件活跃表

def on_account_routine_sync(account, remote_packages):
    for p in remote_packages:
        cat = classify(p.raw_status)  # 注意纠偏：驿站代收待取 != 已取走
        existing = db.find_active(account.account_id, p.tracking_no)
        if cat == Category.PICKED:
            if existing is not None:
                # 只有本地活跃表（基线或后续新增）里存在的包裹，流转为已取件才记录
                db.move_active_to_picked(existing, picked_source="auto_detect",
                                         picked_at=p.platform_sign_time or now())
            # 若活跃表里没有（比如首次同步就是已签收），忽略，不补记
        else:
            db.upsert_active(p)

def on_manual_mark_picked(package_id):
    existing = db.get_active(package_id)
    db.move_active_to_picked(existing, picked_source="manual", picked_at=now())
```

## 6. 为什么建议加一条“WKWebView 内发请求”备选通道
- 淘宝、抖音、拼多多等 App 接口常带 `sign`、`_m_h5_tk`（mtop 令牌）等动态签名 Cookie。
- 如果只用原生 `URLSession` 拿 Cookie 直接拼请求，遇到签名参数可能返回拦截页。
- 解决办法：把该账号自己的 Cookie 注入**专属于该账号的独立 `WKWebsiteDataStore`** 的隐藏 WKWebView 中，然后用 JS `fetch(url, {credentials: 'include'})` 在网页环境里请求，签名 Cookie 自动带上。注意：**这个隐藏 WebView 也必须按 `account_id` 隔离**，不能共用同一个 `default()` dataStore，否则请求 B 号前会覆盖 A 号 Cookie。`Core/Networking/WebContextClient.swift` 即为此预留（内部维护 `accountId -> WebContextSession` 字典）。
