window.NAV_FOLDERS = [
  {
    "id": "grp-home",
    "title": "一、快递首页与列表",
    "icon": "box",
    "default_page": "home-pending-loc",
    "iconChar": "▣"
  },
  {
    "id": "grp-detail",
    "title": "二、包裹详情与取件操作",
    "icon": "list",
    "default_page": "detail-pending",
    "iconChar": "▤"
  },
  {
    "id": "grp-channel",
    "title": "三、渠道账号与 Cookie 配置",
    "icon": "link",
    "default_page": "channels",
    "iconChar": "◈"
  },
  {
    "id": "grp-sync",
    "title": "四、刷新与同步中心",
    "icon": "refresh",
    "default_page": "modal-refresh-progress",
    "iconChar": "↻"
  },
  {
    "id": "grp-settings",
    "title": "五、我的与系统设置",
    "icon": "person",
    "default_page": "settings",
    "iconChar": "⚙"
  }
];
window.NAV_PAGES = [
  {
    "id": "home-pending-loc",
    "title": "待取件（地点 › 手机号·默认）",
    "file": "01-home-pending-loc.html",
    "parent": "grp-home",
    "kind": "页面 / Tab",
    "prd": "6.1 快递首页与列表 / D5 分组",
    "summary": "默认首页。上方按「待取件 / 在途 / 已取件」切换，本页展示待取件，并按「先取件地点、后手机号尾号」两级分组。",
    "entry": "打开 App 默认进入；底部 Tab「快递」；左侧导航点击。",
    "rules": [
      "顶部打开 App 即自动刷新，可点「刷新」手动触发（打开刷新进度弹窗）。",
      "分组头可点击折叠/展开；每组右侧「取件码」按钮打开本组取件码汇总弹窗。",
      "「分组：地点›手机号」按钮打开分组规则弹窗，可切换上下级或平铺。",
      "无取件码包裹（隐私号）直接显示「去抖音查看」兜底按钮。",
      "每张卡渠道标旁有账号来源小标签（如 主号 / 小号 / 妈妈号），多账号一眼分清包裹属于哪个号。",
      "右上角只保留一个「菜单」按钮，点开里面有「添加快递、筛选快递、刷新快递」三项，不再并排摆三个按钮。"
    ],
    "related": [
      [
        "home-pending-phone",
        "切换：手机号 › 地点"
      ],
      [
        "home-pending-flat",
        "切换：平铺不分组"
      ],
      [
        "modal-group-rule",
        "弹窗：分组规则"
      ],
      [
        "modal-filter",
        "弹窗：筛选"
      ],
      [
        "modal-group-codes",
        "弹窗：本组取件码清单"
      ],
      [
        "home-transit",
        "Tab：在途"
      ],
      [
        "home-picked",
        "Tab：已取件"
      ],
      [
        "home-pending-empty",
        "状态：空列表"
      ],
      [
        "home-action-menu",
        "统一菜单：添加/筛选/刷新"
      ],
      [
        "home-pull-refreshing",
        "下拉刷新 Loading"
      ],
      [
        "home-refresh-fail-result",
        "失败账号提示"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true
  },
  {
    "id": "home-pending-flat",
    "title": "平铺模式（不分组）",
    "file": "01-home-pending-flat.html",
    "parent": "home-pending-loc",
    "kind": "Tab 视图",
    "prd": "6.1 / D5 分组",
    "summary": "不分组时，待取件按入库紧急程度平铺为卡片列表（如丰巢超时提醒置顶）。",
    "entry": "在「分组规则弹窗」中选择「不分组（平铺）」并确认。",
    "rules": [
      "显示当前生效的分组模式标签，可一键改回「地点›手机号」。",
      "卡片点击进详情、复制按钮直接复制取件码。"
    ],
    "related": [
      [
        "home-pending-loc",
        "恢复：地点 › 手机号"
      ],
      [
        "modal-group-rule",
        "打开分组规则弹窗"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true,
    "group_mode": "flat"
  },
  {
    "id": "modal-group-rule",
    "title": "弹窗：分组上下级配置",
    "file": "01-modal-group-rule.html",
    "parent": "home-pending-loc",
    "kind": "弹窗",
    "prd": "6.1 / D5 分组",
    "summary": "配置当前列表内部的二级、三级分组上下级关系。",
    "entry": "首页点击「分组方式」按钮；「我的」→「分组偏好」。",
    "rules": [
      "支持 3 种：取件地点›手机号（默认）、手机号›取件地点、不分组平铺。",
      "点选卡片只是勾选；点「应用并查看效果」跳到对应模式的列表页（以「待取件」演示效果，其余 Tab 规则一致）。",
      "选择「记住为全局默认」开关可控制是否同步应用到在途/已取件。"
    ],
    "related": [
      [
        "home-pending-loc",
        "应用：地点 › 手机号"
      ],
      [
        "home-pending-phone",
        "应用：手机号 › 地点"
      ],
      [
        "home-pending-flat",
        "应用：不分组平铺"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "modal-filter",
    "title": "弹窗：渠道与尾号筛选",
    "file": "01-modal-filter.html",
    "parent": "home-pending-loc",
    "kind": "弹窗",
    "prd": "6.1 通用交互规则",
    "summary": "按购物渠道（多选）和收件手机号尾号（多选）缩小列表范围。",
    "entry": "首页右上角「菜单」→ 选「筛选快递」（或搜索页「筛选」按钮）。",
    "rules": [
      "点击标签本地勾选/取消，底部实时计算「查看结果（N 件）」。",
      "点「重置」清空筛选；点「查看结果」进入搜索/筛选结果视图。"
    ],
    "related": [
      [
        "home-search",
        "查看筛选结果演示"
      ],
      [
        "home-pending-loc",
        "关闭并返回待取件"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "modal-group-codes",
    "title": "弹窗：本组取件码汇总",
    "file": "01-modal-group-codes.html",
    "parent": "home-pending-loc",
    "kind": "弹窗",
    "prd": "D5 分组交互 / 6.1",
    "summary": "把「菜鸟驿站（春熙路小区南门）」下 4 个包裹的取件码集中展示，方便一次性报码取件或发给家人。",
    "entry": "首页任一级分组头右侧点击「取件码清单」。",
    "rules": [
      "按手机号尾号归拢展示取件码、渠道与商品短名。",
      "「复制全部取件码」生成易读文本一键复制；「去官方 App 核对」处理缺码包裹。"
    ],
    "related": [
      [
        "modal-open-official",
        "缺码兜底：去官方 App"
      ],
      [
        "detail-pending",
        "查看其中一件详情"
      ],
      [
        "home-pending-loc",
        "关闭返回列表"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "home-action-menu",
    "title": "弹窗：统一快捷菜单（添加/筛选/刷新）",
    "file": "01-home-action-menu.html",
    "parent": "home-pending-loc",
    "kind": "弹窗",
    "prd": "6.1 统一菜单入口（新拍板）",
    "summary": "把「添加快递、筛选快递、刷新快递」三个功能合并到一个菜单里：首页右上角只保留一个「菜单」按钮，点开底部弹出这三项，点哪项进哪个原功能弹窗。",
    "entry": "点击首页右上角蓝色「菜单」按钮，或左侧本节点。",
    "rules": [
      "菜单内三项分别为：添加快递（→ 手动添加单号弹窗）、筛选快递（→ 筛选弹窗）、刷新快递（→ 下拉刷新 Loading 态）。",
      "点「添加快递」「筛选快递」进对应弹窗；点「刷新快递」直接触发下拉刷新并进入 Loading 态。",
      "点「取消」或点击半透明背景遮罩返回首页。"
    ],
    "related": [
      [
        "modal-add-tracking",
        "菜单项①：添加快递"
      ],
      [
        "modal-filter",
        "菜单项②：筛选快递"
      ],
      [
        "home-pull-refreshing",
        "菜单项③：刷新快递（下拉Loading）"
      ],
      [
        "modal-refresh-progress",
        "附：弹窗式进度明细"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "modal-add-tracking",
    "title": "弹窗：手动添加自己的单号",
    "file": "01-modal-add-tracking.html",
    "parent": "home-pending-loc",
    "kind": "弹窗",
    "prd": "6.7 手动添加单号模块（P0）",
    "summary": "手动输入自己的快递单号添加包裹：自动识别快递公司，可选「已到驿站（填取件码和地点）」或「在途」，选手机号尾号与备注后保存。",
    "entry": "首页右上角「菜单」→ 选「添加快递」；空列表页「手动添加单号」按钮；或左侧本节点。",
    "rules": [
      "输入单号实时猜快递公司（SF→顺丰、ZT→中通、YT→圆通、JD→京东等），也可下拉手动改。",
      "切换「已到驿站 / 在途」会显示或收起取件码与取件地点输入框（行内联动）。",
      "收件手机尾号支持「快捷尾号小标签一键填入」或直接输入新号码（4 位尾号或 11 位完整手机号，自动提取后四位脱敏保存）；新尾号会写入尾号列表并出现在下次的快捷标签里。",
      "保存后真实写入本地会话存储：跳到手动单号详情页，且回到对应首页 Tab 顶部的「手动单号」组能看到它，角标数量同步 +1。"
    ],
    "related": [
      [
        "home-pending-loc",
        "回待取件看顶部「手动单号」组"
      ],
      [
        "home-transit",
        "看在途列表"
      ],
      [
        "home-pending-loc",
        "取消返回"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "home-pending-empty",
    "title": "状态：空列表（无包裹/筛选无结果）",
    "file": "01-home-pending-empty.html",
    "parent": "home-pending-loc",
    "kind": "状态视图",
    "prd": "6.1 首页状态",
    "summary": "当「待取件」分类下没有包裹，或筛选条件过严没有命中时的空状态展示。",
    "entry": "所有待取件被取完并归档，或筛选条件无匹配时。",
    "rules": [
      "明确提示「已取件只记录绑定后完成的包裹」，解释为何看不到更早的历史记录。",
      "提供「清除筛选」「手动添加自己的快递单号」「去绑定更多渠道」三个明确出口。"
    ],
    "related": [
      [
        "home-pending-loc",
        "恢复有数据列表"
      ],
      [
        "channels",
        "去绑定渠道"
      ],
      [
        "home-picked",
        "去已取件看看"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true
  },
  {
    "id": "home-pending-phone",
    "title": "待取件（手机号 › 地点）",
    "file": "01-home-pending-phone.html",
    "parent": "grp-home",
    "kind": "页面 / Tab",
    "prd": "6.1 / D5 分组",
    "summary": "上下级对调：先按收件手机号尾号（8821 / 3609 / 1274）分组，每组内再按取件地点细分。适合帮家人按人分货。",
    "entry": "分组规则弹窗选择「手机号 › 取件地点」；左侧导航直接点击。",
    "rules": [
      "件数与「地点›手机号」完全一致（同为 8 件），只是归类顺序不同。",
      "同样支持组头折叠与本组取件码汇总。"
    ],
    "related": [
      [
        "home-pending-loc",
        "换回：地点 › 手机号"
      ],
      [
        "home-transit",
        "Tab：在途"
      ],
      [
        "modal-group-rule",
        "修改分组规则"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true,
    "group_mode": "phone_then_loc"
  },
  {
    "id": "home-transit",
    "title": "在途快递（Tab）",
    "file": "01-home-transit.html",
    "parent": "grp-home",
    "kind": "Tab",
    "prd": "D3 / D4 在途口径",
    "summary": "展示已发货但尚未进入驿站/柜子的包裹（含已揽收、运输中、派送中），按取件/预计地点与手机号分组。",
    "entry": "首页顶部切换到「在途 (5)」。",
    "rules": [
      "在途暂无取件码，卡片取件码区改为「预计送达 + 最新物流动态」。",
      "地点栏标注「当前/预计位置」，避免误以为已到驿站。",
      "状态标签区分「运输中 / 派送中 / 已揽收」。"
    ],
    "related": [
      [
        "detail-transit",
        "查看在途详情与轨迹"
      ],
      [
        "home-pending-loc",
        "Tab：待取件"
      ],
      [
        "home-picked",
        "Tab：已取件"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "transit",
    "seg_counts": true,
    "group_mode": "loc_then_phone"
  },
  {
    "id": "home-picked",
    "title": "已取件（仅绑定后记录）",
    "file": "01-home-picked.html",
    "parent": "grp-home",
    "kind": "Tab",
    "prd": "D2 已取件基线口径 / 6.1",
    "summary": "只展示「本机安装 App 并绑定成功之后」完成取件的包裹；默认按取件地点与手机号分组。",
    "entry": "首页顶部切换到「已取件 (4)」；手动标记已取后自动跳到此页。",
    "rules": [
      "顶部固定蓝色说明条：已取件从绑定成功起算，历史已签收不记录，默认保留 90 天。",
      "每条展示取件时间来源与方式（App 自动识别 / 手动标记）。",
      "演示包含刚才从详情页手动标记新增的小米/陶瓷杯记录提示。"
    ],
    "related": [
      [
        "detail-picked",
        "查看已取件详情"
      ],
      [
        "home-pending-loc",
        "Tab：待取件"
      ],
      [
        "privacy-data",
        "设置记录保留时长"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "picked",
    "seg_counts": true,
    "group_mode": "loc_then_phone"
  },
  {
    "id": "home-search",
    "title": "搜索 / 筛选结果视图",
    "file": "01-home-search.html",
    "parent": "grp-home",
    "kind": "状态视图",
    "prd": "6.1 通用交互规则",
    "summary": "展示搜索关键词（如「丰巢」或「奶」）或筛选标签命中的包裹，跨分类汇总显示。",
    "entry": "首页搜索框输入关键词、或筛选弹窗点击「查看结果」。",
    "rules": [
      "顶部可编辑搜索词并显示当前生效的渠道/尾号筛选胶囊。",
      "结果卡片额外显示所属分类（待取件/在途），跨状态查找也能直达详情。"
    ],
    "related": [
      [
        "home-pending-loc",
        "清除并返回首页"
      ],
      [
        "detail-pending",
        "打开搜索结果详情"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": null,
    "seg_counts": true
  },
  {
    "id": "home-refreshing",
    "title": "状态：打开 App 自动刷新中",
    "file": "01-home-refreshing.html",
    "parent": "grp-home",
    "kind": "状态视图",
    "prd": "D6 刷新机制 / 6.5",
    "summary": "打开 App 立即触发刷新时的界面：本地缓存列表立即可见可点，顶部出现细进度条与「正在自动同步 5 个渠道…」提示。",
    "entry": "冷启动打开 App 自动进入（30 秒内重复进出不重复刷）。",
    "rules": [
      "强调「不转全屏菊花」：旧列表保持可读，网络回来后无感更新。",
      "点击顶部提示条可查看各渠道实时刷新进度。"
    ],
    "related": [
      [
        "modal-refresh-progress",
        "查看各渠道实时进度"
      ],
      [
        "home-pending-loc",
        "模拟刷新完成"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true
  },
  {
    "id": "home-pull-refreshing",
    "title": "下拉刷新 · Loading 进行中",
    "file": "01-home-pull-refreshing.html",
    "parent": "grp-home",
    "kind": "状态视图",
    "prd": "6.5 下拉刷新与 Loading 规范",
    "summary": "下拉刷新专属的 Loading 动效页：顶部展开蓝色 Loading 面板（旋转环、进度条、0/8 计数、当前同步账号名、8 个账号小胶囊逐个变绿/变红），下方包裹列表不被遮挡。页面加载即自动演示一遍约 2.8 秒的刷新过程。",
    "entry": "首页按住列表向下拉超过阈值松手、点击工具栏「↓ 下拉刷新」按钮、或菜单点「刷新快递」。",
    "rules": [
      "Loading 期间明确显示已完成几个账号（如 5/8）和当前正在同步哪个账号，8 个小胶囊实时反馈状态。",
      "跑完后原地变成黄色结果摘要卡：「6 个成功 · 2 个账号失败」，点名失败的是「拼多多·小号A（Cookie 失效）」「淘宝·小号（网络超时）」。",
      "可点「知道了」收起提示，或点「查看失败账号并重试 ›」进入失败账号处理视图。"
    ],
    "related": [
      [
        "home-refresh-fail-result",
        "查看失败账号详情与重试"
      ],
      [
        "modal-refresh-progress",
        "附：弹窗式多账号进度"
      ],
      [
        "home-pending-loc",
        "返回正常首页"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true
  },
  {
    "id": "home-refresh-fail-result",
    "title": "刷新结果 · 哪些账号失败",
    "file": "01-home-refresh-fail-result.html",
    "parent": "grp-home",
    "kind": "状态视图",
    "prd": "6.5 失败账号提示与重试",
    "summary": "专门展示「这次刷新到底哪几个账号失败了、为什么失败、怎么补救」的页面：列出失败账号卡片（拼多多·小号A 登录失效、淘宝·小号 网络超时），下方成功账号的包裹照常展示。",
    "entry": "下拉刷新 Loading 结束点「查看失败账号并重试」；或刷新结果汇总页点「返回首页（查看失败账号）」；或左侧直接点击。",
    "rules": [
      "按失败原因区分按钮：Cookie 失效只能「去重登」（点「只重试接口」会提示仍需重登，符合真实逻辑）；网络超时可「单独重试」。",
      "点「淘宝·小号」的「单独重试」→ 转圈约 1 秒 → 卡片变绿显示「重试成功」，顶部失败数从 2 变成 1！",
      "「一键重试所有失败项」：网络超时的恢复成功，Cookie 失效的诚实提示仍需重登，不会假装全部成功。",
      "下方「全部 8 个账号同步明细」可展开查看 8 个号各自的成败明细。"
    ],
    "related": [
      [
        "webview-login?channel=pdd",
        "去重登失败的「小号A」"
      ],
      [
        "home-pull-refreshing",
        "再看一次下拉 Loading"
      ],
      [
        "home-pending-loc",
        "回正常首页"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true
  },
  {
    "id": "home-refresh-warning",
    "title": "状态：单个账号异常提示",
    "file": "01-home-refresh-warning.html",
    "parent": "grp-home",
    "kind": "状态视图",
    "prd": "D6 部分失败不阻塞 / 多账号",
    "summary": "某一个账号（如拼多多·小号A）Cookie 失效时，首页顶部黄色警示条只点名该账号，其余 7 个账号的数据照常刷新展示。",
    "entry": "后台或手动刷新后存在个别账号 Cookie 失效时。",
    "rules": [
      "警示条写明具体失效账号「拼多多·小号A」，并安抚「拼多多主号、妈妈号已正常刷新」。",
      "点击直达单账号失效弹窗，重登只覆盖该账号的 Cookie。"
    ],
    "related": [
      [
        "modal-cookie-expired",
        "查看单账号失效弹窗"
      ],
      [
        "webview-login?channel=pdd",
        "直接重登该账号"
      ],
      [
        "home-pending-loc",
        "忽略，正常浏览"
      ]
    ],
    "bottom_tab": "express",
    "seg_tab": "pending",
    "seg_counts": true,
    "warning": true
  },
  {
    "id": "detail-pending",
    "title": "包裹详情（待取件·含取件码）",
    "file": "02-detail-pending.html",
    "parent": "grp-detail",
    "kind": "页面",
    "prd": "6.2 包裹详情",
    "summary": "展示待取件包裹完整信息：大号取件码卡、取件地点与尾号、商品与物流单号、物流轨迹时间线，以及标记已取/分享/跳官方 App 操作。",
    "entry": "首页点击待取件包裹卡片（如「陶瓷马克杯」）。",
    "rules": [
      "取件码大号展示 + 一键复制；地址支持复制。",
      "底部主按钮「我已取件」弹确认框，确认后归入已取件并跳转「已取件列表」。",
      "「分享取件信息」弹窗生成可直接发给家人的文本；「去淘宝查看」走官方 App 跳转确认。"
    ],
    "related": [
      [
        "modal-mark-picked",
        "操作：标记已取确认"
      ],
      [
        "modal-share",
        "弹窗：分享取件信息"
      ],
      [
        "modal-open-official",
        "弹窗：跳转官方 App"
      ],
      [
        "modal-edit-code",
        "手动修正取件码"
      ],
      [
        "home-pending-loc",
        "返回首页"
      ]
    ],
    "nav_bar": "包裹详情",
    "back_to": "home-pending-loc"
  },
  {
    "id": "modal-mark-picked",
    "title": "弹窗：确认标记已取",
    "file": "02-modal-mark-picked.html",
    "parent": "detail-pending",
    "kind": "弹窗",
    "prd": "D2 手动标记 / 6.2",
    "summary": "当驿站已取走但平台物流未更新时，用户手动确认完成取件。",
    "entry": "待取件详情页底部点击「我已取件」。",
    "rules": [
      "弹窗明确告知：确认后将记入「已取件」，取件方式标为「手动标记」，时间为当前本机时间。",
      "确认后跳转「已取件」Tab，可在列表首条看到刚确认的包裹。"
    ],
    "related": [
      [
        "home-picked",
        "确认并查看已取件列表"
      ],
      [
        "detail-pending",
        "取消，再核对一下"
      ]
    ],
    "modal": true,
    "close_to": "detail-pending",
    "bg_page": "detail-pending"
  },
  {
    "id": "modal-share",
    "title": "弹窗：分享取件信息",
    "file": "02-modal-share.html",
    "parent": "detail-pending",
    "kind": "弹窗",
    "prd": "6.2 操作闭环",
    "summary": "把取件要点整理成一段干净的文字（地点+尾号+取件码），方便微信发给家人帮忙取。",
    "entry": "待取件详情点击「分享」或「分享取件信息」。",
    "rules": [
      "文本预览框实时展示排版效果，不夹带内部隐私完整手机号（只有脱敏尾号）。",
      "「复制分享文本」一键复制，提示去微信粘贴。"
    ],
    "related": [
      [
        "detail-pending",
        "关闭返回详情"
      ],
      [
        "modal-group-codes",
        "分享整组取件码清单"
      ]
    ],
    "modal": true,
    "close_to": "detail-pending",
    "bg_page": "detail-pending"
  },
  {
    "id": "detail-pending-nocode",
    "title": "包裹详情（待取件·隐私号缺码）",
    "file": "02-detail-pending-nocode.html",
    "parent": "grp-detail",
    "kind": "页面",
    "prd": "D7 取件码缺失兜底",
    "summary": "演示拼多多/抖音等平台因「号码保护」抓不到明文取件码时的详情页：清楚告知原因，并给跳转官方 App、手动填写两个解法。",
    "entry": "首页点击「316 不锈钢保温杯」（无取件码卡片）或「取件码清单」中缺码项。",
    "rules": [
      "用醒目的橙色卡片替代空白取件码，说明是平台隐私保护导致，不是 App 漏抓。",
      "主按钮「去抖音查看取件码」，次按钮「手动填写取件码」（填过一次本地记住，下次直接展示）。"
    ],
    "related": [
      [
        "modal-open-official",
        "弹窗：去抖音查看"
      ],
      [
        "modal-edit-code",
        "弹窗：手动填写取件码"
      ],
      [
        "home-pending-loc",
        "返回首页"
      ]
    ],
    "nav_bar": "包裹详情",
    "back_to": "home-pending-loc"
  },
  {
    "id": "modal-edit-code",
    "title": "弹窗：手动填写取件码",
    "file": "02-modal-edit-code.html",
    "parent": "detail-pending-nocode",
    "kind": "弹窗",
    "prd": "D7 手动填码记忆",
    "summary": "用户从短信或官方 App 看到取件码后手动填入，保存后在本 App 内长期展示并参与复制/汇总。",
    "entry": "缺码详情页点击「手动填写取件码」，或正常详情页点击「修正取件码」。",
    "rules": [
      "输入框预填格式示例；保存后返回缺码详情并展示已填写的取件码（演示自动显示填入结果）。",
      "提示「手动填写的取件码仅保存在本机」。"
    ],
    "related": [
      [
        "detail-pending-nocode",
        "保存并返回查看"
      ],
      [
        "detail-pending",
        "返回标准详情"
      ]
    ],
    "modal": true,
    "close_to": "detail-pending-nocode",
    "bg_page": "detail-pending-nocode"
  },
  {
    "id": "detail-transit",
    "title": "包裹详情（在途·物流轨迹）",
    "file": "02-detail-transit.html",
    "parent": "grp-detail",
    "kind": "页面",
    "prd": "6.2 / D4 在途展示",
    "summary": "在途包裹详情：顶部显示当前状态与预计送达时间，取件码区域替换为「到驿站后自动更新取件码」说明，下方完整物流轨迹。",
    "entry": "「在途」Tab 点击包裹卡片（如「罗技无线鼠标」）。",
    "rules": [
      "展示快递公司、单号复制、收件尾号与目的地信息。",
      "主按钮为「去京东官方查看」，不提供「标记已取」（还未到取件点）。"
    ],
    "related": [
      [
        "modal-open-official",
        "去京东 App 查看"
      ],
      [
        "detail-pending",
        "对比：到驿站后的详情"
      ],
      [
        "home-transit",
        "返回在途列表"
      ]
    ],
    "nav_bar": "包裹详情",
    "back_to": "home-transit"
  },
  {
    "id": "detail-picked",
    "title": "包裹详情（已取件记录）",
    "file": "02-detail-picked.html",
    "parent": "grp-detail",
    "kind": "页面",
    "prd": "D2 / 6.2 已取件详情",
    "summary": "已取件归档详情：突出展示取件时间、取件方式（自动识别/手动标记）、取件地点与尾号，取件码灰显归档备查。",
    "entry": "「已取件」Tab 点击包裹卡片。",
    "rules": [
      "明确标注本条记录属于「绑定后新增记录」，解释归档时间口径（平台签收时间 or 本机标记时间）。",
      "提供「去官方 App 核对」入口，不提供重复标记已取。"
    ],
    "related": [
      [
        "modal-open-official",
        "去官方 App 核对"
      ],
      [
        "home-picked",
        "返回已取件列表"
      ],
      [
        "home-pending-loc",
        "回待取件"
      ]
    ],
    "nav_bar": "取件记录详情",
    "back_to": "home-picked"
  },
  {
    "id": "detail-manual",
    "title": "包裹详情（手动添加的单号）",
    "file": "02-detail-manual.html",
    "parent": "grp-detail",
    "kind": "页面",
    "prd": "6.7 / 6.2 手动单号详情",
    "summary": "手动添加的包裹详情页：展示单号、快递公司、取件码/地点与尾号；支持行内修改取件信息、「我已取件」归入已取件、撤回已取与防误删。",
    "entry": "在手动添加单号弹窗保存后自动跳入；或点击首页「手动单号」组里的卡片（带 ?mid= 参数定位具体单号）。",
    "rules": [
      "直接点左侧本节点时会展示一条示例手动单号；添加保存后跳转则展示你刚填的那一单。",
      "取件码与取件地点可直接在页面下半部分的编辑框修改保存，上方橙色大卡立即刷新。",
      "点「我已取件」后该条从原列表移除并出现在「已取件」Tab 顶部「手动单号」组里；已取件详情可点「撤回」恢复。",
      "删除按钮采用点两次确认（第一次变黄/红提示，第二次才真正删），不弹未注册的确认框。"
    ],
    "related": [
      [
        "home-pending-loc",
        "回待取件列表"
      ],
      [
        "home-picked",
        "去已取件列表"
      ],
      [
        "modal-add-tracking",
        "再手动加一个单号"
      ]
    ],
    "nav_bar": "包裹详情",
    "back_to": "home-pending-loc"
  },
  {
    "id": "modal-open-official",
    "title": "弹窗：跳转官方 App 确认",
    "file": "02-modal-open-official.html",
    "parent": "grp-detail",
    "kind": "弹窗",
    "prd": "D7 官方 App 兜底",
    "summary": "在尝试唤起抖音/淘宝等官方 App 前给用户明确提示（iOS 会弹系统确认框）。",
    "entry": "详情页点击「去官方 App 查看」、缺码卡片点击「去抖音查看」、取件码汇总弹窗缺码项。",
    "rules": [
      "显示目标 App 名称、要核对的快递单号与手机尾号，提示若未安装官方 App 将尝试打开网页版。",
      "「立即打开」模拟唤起并 Toast 提示；「取消」关闭。"
    ],
    "related": [
      [
        "detail-pending-nocode",
        "模拟打开后返回（保持页面）"
      ],
      [
        "home-pending-loc",
        "去首页"
      ],
      [
        "channels",
        "渠道配置"
      ]
    ],
    "modal": true,
    "close_to": "detail-pending-nocode",
    "bg_page": "detail-pending-nocode"
  },
  {
    "id": "channels",
    "title": "渠道与多账号列表（混合状态）",
    "file": "03-channels.html",
    "parent": "grp-channel",
    "kind": "Tab",
    "prd": "6.3 渠道与多账号管理 / D8",
    "summary": "底部 Tab「渠道」首页。5 个渠道各自成组，每组下挂多个账号（每渠道最多 3 个）。演示共 8 个已绑账号：淘宝 2 个、拼多多 3 个（满）、抖音 1 个、京东 1 个、1688 1 个。",
    "entry": "底部 Tab 点击「渠道」。",
    "rules": [
      "每个渠道组头部显示「已绑 X/3」，下方挂各个账号的备注名（主号/小号/妈妈号等）与独立状态。",
      "「拼多多·小号A」演示 Cookie 失效，但同渠道「主号」「妈妈号」仍正常，互不连坐。",
      "点组底部「+ 添加账号」进登录方式弹窗；拼多多已满 3 个，点「已达 3 个上限」会弹出上限提示弹窗。",
      "解绑只针对单个账号，解绑确认弹窗会写明不影响同渠道其他号。"
    ],
    "related": [
      [
        "modal-bind-method",
        "弹窗：添加账号登录方式"
      ],
      [
        "modal-account-limit",
        "弹窗：已达3个上限"
      ],
      [
        "modal-unbind",
        "弹窗：单账号解绑确认"
      ],
      [
        "modal-manual-cookie",
        "弹窗：手动 Cookie"
      ],
      [
        "webview-login",
        "网页登录（独立环境）"
      ],
      [
        "channels-all-bound",
        "预览：8个账号全正常"
      ]
    ],
    "bottom_tab": "channel"
  },
  {
    "id": "modal-bind-method",
    "title": "弹窗：添加账号登录方式",
    "file": "03-modal-bind-method.html",
    "parent": "channels",
    "kind": "弹窗",
    "prd": "6.3 / D8 多账号绑定",
    "summary": "在某渠道点击「+ 添加账号」后，选择用内置网页登录新号还是手动粘贴新号的 Cookie，并说明当前渠道已绑名额。",
    "entry": "渠道列表任一未满渠道点击底部「+ 添加xx账号」（默认演示淘宝 2/3 → 还能再绑 1 个）。",
    "rules": [
      "明确提示「新账号在独立网页环境登录，不影响已绑账号在线」。",
      "若传入渠道参数已满 3 个，会自动跳到「已达上限」弹窗（防呆保护）。"
    ],
    "related": [
      [
        "webview-login?channel=taobao",
        "方式一：独立网页登录新号"
      ],
      [
        "modal-manual-cookie",
        "方式二：手动粘贴新号 Cookie"
      ],
      [
        "channels",
        "取消返回渠道列表"
      ]
    ],
    "modal": true,
    "close_to": "channels",
    "bg_page": "channels"
  },
  {
    "id": "modal-account-limit",
    "title": "弹窗：已达 3 个账号上限",
    "file": "03-modal-account-limit.html",
    "parent": "channels",
    "kind": "弹窗",
    "prd": "D8 上限规则 / 6.3",
    "summary": "某渠道已绑满 3 个账号时，提示不能再加第 4 个号，并解释设置上限是为了防止高频并发触发平台风控。",
    "entry": "渠道列表已满渠道点击「已达 3 个账号上限」条（演示为拼多多 3/3）。",
    "rules": [
      "说明每个渠道上限为 3 个。",
      "提供「去管理/解绑腾出位置」闭环按钮，可直接点「演示：解绑一个不用的号」打开单账号解绑确认弹窗。"
    ],
    "related": [
      [
        "modal-unbind",
        "去解绑一个号腾位置"
      ],
      [
        "channels",
        "知道了，返回渠道列表"
      ]
    ],
    "modal": true,
    "close_to": "channels",
    "bg_page": "channels"
  },
  {
    "id": "modal-manual-cookie",
    "title": "弹窗：手动填写 Cookie",
    "file": "03-modal-manual-cookie.html",
    "parent": "channels",
    "kind": "弹窗",
    "prd": "6.4 手动填写 Cookie",
    "summary": "高级方式：粘贴某个账号的 Cookie 字符串，App 验证后按「渠道+账号ID」独立存入钥匙串。",
    "entry": "添加账号方式弹窗选「手动填写 Cookie」。",
    "rules": [
      "点「从剪贴板粘贴示例」模拟填入 Cookie 文本；不合法时红字提示。",
      "点「保存并验证」进入 Cookie 识别成功弹窗（带备注名输入）。"
    ],
    "related": [
      [
        "modal-cookie-success",
        "模拟验证通过→起备注名"
      ],
      [
        "channels",
        "取消返回"
      ]
    ],
    "modal": true,
    "close_to": "channels",
    "bg_page": "channels"
  },
  {
    "id": "modal-unbind",
    "title": "弹窗：单账号解绑确认",
    "file": "03-modal-unbind.html",
    "parent": "channels",
    "kind": "弹窗",
    "prd": "6.3 多账号解绑规则",
    "summary": "解绑某一个账号（演示「拼多多·小号A」）的确认弹窗：只删这个号的 Cookie、腾 1 个名额，同渠道其他号照常使用。",
    "entry": "渠道列表某账号行点击「解绑」，或「已达上限」弹窗点击去解绑。",
    "rules": [
      "按 URL 参数展示要解绑的渠道与账号备注名（默认 拼多多·小号A）。",
      "强调同渠道其他账号完全不受影响、已取件历史保留。"
    ],
    "related": [
      [
        "channels",
        "确认解绑/取消返回渠道列表"
      ],
      [
        "modal-account-limit",
        "返回上限说明"
      ]
    ],
    "modal": true,
    "close_to": "channels",
    "bg_page": "channels"
  },
  {
    "id": "webview-login",
    "title": "内置网页登录（独立环境抓 Cookie）",
    "file": "03-webview-login.html",
    "parent": "grp-channel",
    "kind": "页面",
    "prd": "6.4 多账号网页登录容器",
    "summary": "用独立隔离的 WKWebView 数据空间打开官方登录页，让用户登录第 N 个账号而绝不顶掉同渠道旧账号。",
    "entry": "添加账号弹窗选「内置网页登录」或某账号点「重登」（可用 ?channel=taobao/pdd 指定渠道）。",
    "rules": [
      "页面顶部明确提示「独立隔离网页环境，不会把已绑定账号顶下线」。",
      "支持 ?channel= 参数切换渠道登录页外观（默认淘宝）。",
      "底部演示台可一键预览：抓 Cookie 成功、滑块验证、登录异常、重复绑定同一账号。"
    ],
    "related": [
      [
        "modal-cookie-success",
        "模拟登录完成→抓 Cookie"
      ],
      [
        "modal-duplicate-account",
        "弹窗：重复绑定已有账号"
      ],
      [
        "modal-captcha",
        "弹窗：滑块验证"
      ],
      [
        "modal-cookie-expired",
        "弹窗：Cookie 失效"
      ],
      [
        "channels",
        "关闭网页返回"
      ]
    ],
    "nav_bar_web": true
  },
  {
    "id": "modal-cookie-success",
    "title": "弹窗：Cookie 成功与账号备注",
    "file": "03-modal-cookie-success.html",
    "parent": "webview-login",
    "kind": "弹窗",
    "prd": "6.4 Cookie 成功与备注名",
    "summary": "自动识别刚登录账号的平台昵称，让用户填备注名（如「小号」），保存到独立钥匙串空间并立即同步。",
    "entry": "网页登录成功自动抓取 Cookie 并识别账号昵称后弹出。",
    "rules": [
      "展示识别到的平台昵称与脱敏 Cookie 预览，避免绑错号。",
      "备注名可编辑（用于包裹卡上的账号小标签），保存后进入多账号刷新进度。"
    ],
    "related": [
      [
        "modal-refresh-progress",
        "保存备注并立即同步"
      ],
      [
        "webview-login",
        "返回网页检查"
      ]
    ],
    "modal": true,
    "close_to": "webview-login",
    "bg_page": "webview-login"
  },
  {
    "id": "modal-duplicate-account",
    "title": "弹窗：重复绑定同一账号提示",
    "file": "03-modal-duplicate-account.html",
    "parent": "webview-login",
    "kind": "弹窗",
    "prd": "D8 防重复绑定 / 6.4",
    "summary": "登录完成后发现平台账号已经在该渠道绑过（如又登了一遍 t***88 主号），提示用户选择更新 Cookie 而非重复建卡。",
    "entry": "网页登录抓取 Cookie 后，检测到平台用户标识已存在时弹出。",
    "rules": [
      "展示已存在的备注名（如「主号」），防止账号列表里出现两个一样的号。",
      "「更新原账号 Cookie」→ 跳到 Cookie 成功确认；「取消重登别的号」→ 回登录页。"
    ],
    "related": [
      [
        "modal-cookie-success?channel=taobao&update=1",
        "更新原账号 Cookie"
      ],
      [
        "webview-login",
        "取消，换个号登录"
      ]
    ],
    "modal": true,
    "close_to": "webview-login",
    "bg_page": "webview-login"
  },
  {
    "id": "modal-captcha",
    "title": "弹窗：滑块/人机验证提示",
    "file": "03-modal-captcha.html",
    "parent": "webview-login",
    "kind": "弹窗",
    "prd": "6.4 滑块验证提示",
    "summary": "平台弹出滑块或图形验证码时给用户提示：在独立网页里手动完成即可，App 不做自动破解。",
    "entry": "网页登录过程中检测到风控验证弹窗。",
    "rules": [
      "说明 App 不会替用户破解验证码（也不安全）。",
      "「返回网页去滑」回到登录页，完成后进入 Cookie 成功弹窗。"
    ],
    "related": [
      [
        "webview-login",
        "去网页手动完成验证"
      ],
      [
        "modal-cookie-success",
        "验证已通过→抓取成功"
      ]
    ],
    "modal": true,
    "close_to": "webview-login",
    "bg_page": "webview-login"
  },
  {
    "id": "modal-cookie-expired",
    "title": "弹窗：单账号 Cookie 失效提示",
    "file": "03-modal-cookie-expired.html",
    "parent": "webview-login",
    "kind": "弹窗",
    "prd": "6.4 单账号失效处理",
    "summary": "某个账号（演示「拼多多·小号A」）Cookie 过期时弹出，明确只影响这一个号，同渠道主号、妈妈号照常使用。",
    "entry": "首页黄条点击「处理」、渠道页失效账号点「查看原因」、同步结果页点「去重登」前预览。",
    "rules": [
      "强调「只影响小号A这 1 个账号」，消除多账号用户担心全家桶掉线的顾虑。",
      "点「重登小号A」进入独立环境登录页。"
    ],
    "related": [
      [
        "webview-login?channel=pdd",
        "立即重登该账号"
      ],
      [
        "channels",
        "稍后处理，回渠道页"
      ]
    ],
    "modal": true,
    "close_to": "channels",
    "bg_page": "channels"
  },
  {
    "id": "channels-all-bound",
    "title": "渠道列表（8 个账号全部正常）",
    "file": "03-channels-all-bound.html",
    "parent": "grp-channel",
    "kind": "状态视图",
    "prd": "6.3 渠道多账号列表",
    "summary": "所有已绑账号（8 个）全部在线无失效时的渠道管理页状态。",
    "entry": "失效账号重登成功、所有账号同步均通过后。",
    "rules": [
      "所有账号显示绿色「正常」，各渠道组头部显示「X 个正常」。",
      "拼多多 3/3 仍保持上限提示；未满渠道可继续加号。"
    ],
    "related": [
      [
        "modal-refresh-progress",
        "全部 8 个账号刷新"
      ],
      [
        "modal-unbind",
        "解绑其中一个试试"
      ],
      [
        "channels",
        "返回含失效混合态"
      ]
    ],
    "bottom_tab": "channel",
    "all_bound": true
  },
  {
    "id": "modal-refresh-progress",
    "title": "弹窗：多账号刷新进度",
    "file": "04-modal-refresh-progress.html",
    "parent": "grp-sync",
    "kind": "弹窗",
    "prd": "6.5 多账号刷新进度弹窗",
    "summary": "按已绑账号维度并发拉取（不同渠道并发、同渠道多账号自动错开 0.3 秒防风控）。演示 8 个账号中仅「拼多多·小号A」Cookie 失效。",
    "entry": "首页「刷新」、渠道页账号「同步」或「全部刷新」、绑定成功后自动同步。",
    "rules": [
      "8 个账号行各自实时转圈→完成，无需手动点；同渠道账号明显错峰执行。",
      "跑完后点击「查看本次同步结果」；也可点某行「去重登」直达失效账号处理。"
    ],
    "related": [
      [
        "refresh-result",
        "查看本次同步结果汇总"
      ],
      [
        "webview-login?channel=pdd",
        "单独重登失效账号"
      ]
    ],
    "modal": true,
    "close_to": "home-pending-loc",
    "bg_page": "home-pending-loc"
  },
  {
    "id": "refresh-result",
    "title": "刷新结果汇总页",
    "file": "04-refresh-result.html",
    "parent": "modal-refresh-progress",
    "kind": "页面",
    "prd": "6.5 刷新结果汇总页",
    "summary": "8 个账号的刷新成绩单：四宫格统计 + 每个账号的成败明细，重点展示「同渠道小号失效不影响主号」的结果。",
    "entry": "多账号刷新进度弹窗点击「查看本次同步结果」。",
    "rules": [
      "统计项：新增包裹、状态更新、移入已取件、异常账号（按账号粒度统计）。",
      "「拼多多·主号」「妈妈号」明确标注未受「小号A」失效影响。",
      "失效账号行给「去重登」直达处理。"
    ],
    "related": [
      [
        "webview-login?channel=pdd",
        "重登失效账号"
      ],
      [
        "home-refresh-warning",
        "回首页看单账号异常条"
      ],
      [
        "home-pending-loc",
        "回正常首页"
      ],
      [
        "sync-settings",
        "后台刷新设置"
      ]
    ],
    "nav_bar": "同步结果",
    "back_to": "home-pending-loc"
  },
  {
    "id": "sync-settings",
    "title": "后台刷新与自动同步设置",
    "file": "04-sync-settings.html",
    "parent": "grp-sync",
    "kind": "页面",
    "prd": "D6 刷新机制 / 6.5",
    "summary": "配置「打开 App 立即刷新」「允许 iOS 后台 App 刷新」「仅 Wi-Fi 后台刷新」等开关，并用大白话解释 iOS 后台限制。",
    "entry": "刷新结果汇总页进入；或「我的」→「后台刷新设置」。",
    "rules": [
      "iOS 说明卡明确告知：iPhone 后台刷新由系统择机唤醒，锁屏后无法保证每分钟实时刷新，重要取件建议打开 App 刷一下。",
      "底部大按钮「立即执行一次全部刷新」随时手动触发。"
    ],
    "related": [
      [
        "modal-refresh-progress",
        "立即执行一次全部刷新"
      ],
      [
        "notification-settings",
        "去开启新到件通知"
      ],
      [
        "settings",
        "返回我的"
      ]
    ],
    "nav_bar": "后台刷新设置",
    "back_to": "settings"
  },
  {
    "id": "settings",
    "title": "我的（设置首页）",
    "file": "05-settings.html",
    "parent": "grp-settings",
    "kind": "Tab",
    "prd": "6.6 我的与设置模块",
    "summary": "底部 Tab「我的」。集中管理手机号尾号、分组偏好、后台刷新、通知、本地数据与隐私、帮助说明。",
    "entry": "底部 Tab 点击「我的」。",
    "rules": [
      "顶部蓝色卡片强调「纯本地存储 · Cookie 不上云」。",
      "分组偏好直接打开分组规则弹窗；统计信息展示已绑定渠道数与已取件记录数。"
    ],
    "related": [
      [
        "phones",
        "手机号尾号与备注（自动识别）"
      ],
      [
        "modal-group-rule",
        "分组偏好设置"
      ],
      [
        "sync-settings",
        "后台刷新设置"
      ],
      [
        "notification-settings",
        "消息通知设置"
      ],
      [
        "privacy-data",
        "本地数据与隐私"
      ],
      [
        "about-help",
        "关于与常见问题"
      ]
    ],
    "bottom_tab": "mine"
  },
  {
    "id": "phones",
    "title": "手机号尾号与备注（自动识别为主）",
    "file": "05-phones.html",
    "parent": "grp-settings",
    "kind": "页面",
    "prd": "6.6 尾号自动识别与备注",
    "summary": "包裹上的手机尾号 App 会自动从物流面单里读出来用于展示和分组，用户不需要先在这里配置！本页只用来查看识别来源、给尾号加备注名（如 3609=爱人）、隐藏陌生尾号。",
    "entry": "「我的」点击「手机号尾号与备注（自动识别）」。",
    "rules": [
      "顶部绿条明确告知「无需手动配置」，每张卡展示识别来源（来自几个包裹物流 / 账号绑定手机）与关联包裹数。",
      "点「改备注」直接在卡片里改名字并保存 → 再回首页切「手机号 › 地点」，对应分组标题真的变成新备注（跨页联动）。",
      "下方演示了自动识别到的陌生尾号 5590（疑似帮朋友代买），可点「隐藏」让它不再单独出现在尾号筛选标签里（不删包裹）。",
      "底部是弱化次要按钮「手动补充 / 纠正尾号」，只给隐私虚拟号带偏尾号的场景用。"
    ],
    "related": [
      [
        "modal-add-phone",
        "弹窗：手动补充/纠正尾号"
      ],
      [
        "home-pending-phone",
        "回首页看分组与备注联动"
      ],
      [
        "settings",
        "返回我的"
      ]
    ],
    "nav_bar": "尾号与备注",
    "back_to": "settings"
  },
  {
    "id": "modal-add-phone",
    "title": "弹窗：手动补充/纠正尾号",
    "file": "05-modal-add-phone.html",
    "parent": "phones",
    "kind": "弹窗",
    "prd": "6.6 尾号纠偏兜底弹窗",
    "summary": "非必经步骤！仅在隐私号虚拟号把包裹尾号带偏、或想提前预存家人尾号时手动输入 4 位尾号（或 11 位手机号）补充。",
    "entry": "「手机号尾号与备注」页底部点击弱化的「手动补充 / 纠正尾号」次要按钮。",
    "rules": [
      "支持直接输 4 位尾号或 11 位手机号（自动提取后四位），格式不符红字提示。",
      "保存后作为「手动补充」来源显示在列表中，明确不覆盖自动识别到的包裹尾号。"
    ],
    "related": [
      [
        "phones",
        "保存并返回尾号列表"
      ],
      [
        "phones",
        "取消"
      ]
    ],
    "modal": true,
    "close_to": "phones",
    "bg_page": "phones"
  },
  {
    "id": "notification-settings",
    "title": "消息通知设置",
    "file": "05-notification-settings.html",
    "parent": "grp-settings",
    "kind": "页面",
    "prd": "6.6 消息通知设置",
    "summary": "控制哪些本地通知可以推送（新到待取件、丰巢超时费、取件码更新、Cookie 失效提醒）。",
    "entry": "「我的」点击「消息通知设置」；或「后台刷新设置」页进入。",
    "rules": [
      "说明通知为「本地通知」，当 App 在后台任务或前台运行时触发，不需要服务器。",
      "开关点击即时切换视觉状态。"
    ],
    "related": [
      [
        "sync-settings",
        "搭配：后台刷新设置"
      ],
      [
        "settings",
        "返回我的"
      ]
    ],
    "nav_bar": "消息通知设置",
    "back_to": "settings"
  },
  {
    "id": "privacy-data",
    "title": "本地数据与隐私",
    "file": "05-privacy-data.html",
    "parent": "grp-settings",
    "kind": "页面",
    "prd": "6.6 本地数据与隐私",
    "summary": "说明本机存了哪些数据、保留多久，并提供清空已取件记录、清除 Cookie 等数据管理能力。",
    "entry": "「我的」点击「本地数据与隐私」。",
    "rules": [
      "已取件记录保留时长单选：30 天 / 90 天（默认）/ 180 天。",
      "危险区「清空已取件记录」打开二次确认弹窗，明确不影响在途/待取件。"
    ],
    "related": [
      [
        "modal-clear-data",
        "弹窗：清空已取件确认"
      ],
      [
        "modal-unbind",
        "提示：单个渠道解绑请去渠道页"
      ],
      [
        "settings",
        "返回我的"
      ]
    ],
    "nav_bar": "本地数据与隐私",
    "back_to": "settings"
  },
  {
    "id": "modal-clear-data",
    "title": "弹窗：清空已取件确认",
    "file": "05-modal-clear-data.html",
    "parent": "privacy-data",
    "kind": "弹窗",
    "prd": "6.6 清空已取件弹窗",
    "summary": "清空本地已取件历史归档前的最终确认，明确范围防止误删。",
    "entry": "本地数据与隐私页点击「清空已取件记录」。",
    "rules": [
      "红字强调「只清空已取件归档，不影响当前待取件、在途包裹与登录 Cookie」。",
      "确认后返回「本地数据与隐私」并提示已清空（演示）。"
    ],
    "related": [
      [
        "privacy-data",
        "确认清空（仅已取件记录）"
      ],
      [
        "privacy-data",
        "取消，保留记录"
      ]
    ],
    "modal": true,
    "close_to": "privacy-data",
    "bg_page": "privacy-data"
  },
  {
    "id": "about-help",
    "title": "关于与常见问题帮助",
    "file": "05-about-help.html",
    "parent": "grp-settings",
    "kind": "页面",
    "prd": "6.6 关于与帮助",
    "summary": "版本信息与面向小白的 FAQ：Cookie 是什么、为什么会过期、为什么有的没取件码、后台刷新准不准。",
    "entry": "「我的」点击「关于与常见问题帮助」。",
    "rules": [
      "FAQ 条目点击即可展开/收起白话解答（全部支持本地交互）。",
      "提供「打开渠道管理去检查登录状态」快捷入口。"
    ],
    "related": [
      [
        "channels",
        "检查我的渠道登录状态"
      ],
      [
        "webview-login",
        "看看内置网页登录长什么样"
      ],
      [
        "settings",
        "返回我的"
      ]
    ],
    "nav_bar": "关于与帮助",
    "back_to": "settings"
  }
];
window.NAV_PAGE_MAP = {};
window.NAV_PAGES.forEach(function(p){ window.NAV_PAGE_MAP[p.id] = p; });
