# 快递聚合助手 · Docker API 接口设计文档

> **早期设计资料** · 公开文档中的 192.0.2.10 仅为示例。v1.0.0 的登录绑定仅支持淘宝、京东和拼多多。抖音商城支持截图导入，手动包裹的购物来源使用已有的 `shop` 字段。公开版不带服务地址，需自行配置受信任的 HTTPS 服务。请参阅[当前使用说明](../../README.md)。

| 项目 | 内容 |
| --- | --- |
| 版本 | v1.0 |
| 服务形态 | **独立 Docker 容器**（`express-hub-api:1.0`，容器名 `express-api`，FastAPI + Uvicorn） |
| 访问地址（无域名） | HTTP：`http://192.0.2.10:8080/api/v1` ｜ 可选自签 HTTPS：`https://192.0.2.10:8443/api/v1` |
| 在线调试台 | `/docs` 与 `/openapi.json` 都需要三个请求头。请使用能对指定 HTTPS 源附加请求头的调试工具，浏览器直接打开会返回 401。 |
| 职责边界 | **API 不抓取任何购物平台物流、不处理滑块验证码**（这些都在手机端做）；API 只负责记录存取、幂等归档、增量同步与统计查询 |

---

## 1. 通用约定

### 1.1 请求头（Header）

| Header 名 | 必填 | 示例值 | 说明 |
| --- | --- | --- | --- |
| `Content-Type` | 是（POST） | `application/json` | 固定 JSON 编码（UTF-8） |
| `X-Api-Key` | 是（`/health` 除外） | `ChangeMe_App_Api_Key_2026` | 预共享密钥，与 Docker 环境变量 `API_SECRET_KEY` 一致，不匹配返回 401 |
| `X-Device-Id` | 是（`/health` 除外） | `a1b2c3d4-e5f6-4789-8abc-1234567890ab` | 客户端首次启动生成并存入本地钥匙串的 UUID（标识是哪台手机写入） |
| `X-Owner-Key` | 是（`/health` 除外，客户端默认填 `default`） | `my-family-8821` | 个人/家庭数据隔离键；同一键下的多台手机共享记录。API 若配置了 `ALLOWED_OWNER_KEYS` 白名单则强校验 |

> 仅 `GET /api/v1/health` 免鉴权。其他请求必须各传一次以上三个身份头。设备标识和同步键均为 1 至 64 位字母、数字或 `_.:@-`。公网配置默认使用 8443 上的项目证书。请勿在公网明文连接中发送密钥。
>
> 手机只上传业务字段，收件人号码仅传 `phone_tail`。掩码留在本机。接口保留兼容字段 `phone_mask`。完整手机号、购物 Cookie、令牌与网页登录数据均不上传。单次 POST 的正文上限为 4 MiB。

### 1.2 统一响应体

```json
{
  "code": 0,
  "msg": "ok",
  "data": {},
  "server_time": "2026-12-30T22:30:00+08:00"
}
```
- `code = 0` 表示业务成功；非 0 表示业务错误（HTTP 状态码同步返回合适的 4xx/5xx）。
- `server_time` 为服务器当前时间（ISO8601 带东八区时区），仅作时间参考。下行进度只用 `/sync/pull` 中的 `next_cursor`。

### 1.3 业务错误码表

| HTTP 状态码 | `code` | 含义 | 客户端处理建议 |
| --- | --- | --- | --- |
| 200 | 0 | 成功 | 正常处理 `data` |
| 400 | 1001 | 参数校验失败（字段缺失/格式错误） | 读 `msg` 定位字段，本地修复后重发，不要盲目重试 |
| 401 | 1002 | 三项认证请求头中有缺失、重复或无效值 | 检查 API 密钥、设备标识和同步键 |
| 403 | 1003 | 违反业务规则：**该渠道绑定账号数超过 3 个上限**，或同步键不在白名单 | 提示用户先解绑一个账号；白名单错误提示检查同步键 |
| 404 | 2001 | 目标记录不存在（如删除一个早已不存在的记录 ID） | 视为幂等成功处理（本地直接清除即可） |
| 409 | 2002 | 游标非法或过大（客户端时间游标超前于服务器） | 清空本地 `cursor`，触发一次全量对齐拉取 |
| 413 | 1001 | 上行正文超过 4 MiB | 拆分批次，取件与撤回的关联记录保留在同一批 |
| 429 | 1029 | 触发接口限流 | 按 `Retry-After` 秒数延后重试 |
| 500 | 5000 | 服务内部异常 | 本地保留 `dirty=1`，下次自动重试 |
| 503 | 5001 | 数据库连接失败（MySQL 挂了或未启动） | Toast 提示“远端记录库暂时连不上，已存手机本地，稍后自动补传” |

---

## 2. 接口总览表

| 序号 | 方法 | 路径（前缀 `/api/v1`） | 用途 | 调用时机 |
| --- | --- | --- | --- | --- |
| 1 | GET | `/health` | 服务与数据库健康检查 | 部署验收、App 测试连接按钮 |
| 2 | POST | `/devices/register` | 设备注册 / 心跳上报 | App 启动或切到前台时（节流 10 分钟一次） |
| 3 | POST | `/sync/push` | **统一批量上行**（账号元数据、包裹、已取件记录、尾号备注、设置、日志一次性推上去） | 本地产生脏数据（dirty=1）后自动异步调用 |
| 4 | POST | `/sync/pull` | **增量下行拉取**（按游标拉其他设备产生的变更） | 打开 App、下拉刷新远端记录、手动切分类页时 |
| 5 | POST | `/accounts/sync` | 单独同步渠道账号元数据（不含 Cookie，强校验每渠道 ≤3） | 绑定/解绑/改备注时（也可走 `/sync/push`） |
| 6 | GET | `/accounts` | 查询已绑渠道账号列表（不含 Cookie） | 换机恢复账号清单、调试查看 |
| 7 | GET | `/packages` | 分页查询包裹记录（可按分类/尾号/渠道过滤） | 网页/接口工具查看入库结果 |
| 8 | POST | `/pickup-records` | 上报单条或批量已取件记录（幂等） | 手动标记已取件后也可单独立即上报 |
| 9 | GET | `/pickup-records` | 查询已取件归档列表（默认最近 90 天） | 换机恢复已取件历史、统计查询 |
| 10 | POST | `/pickup-records/clear` | 清空指定同步键下的已取件记录（不影响在途/待取件） | 设置页点「清空已取件记录」二次确认后 |
| 11 | POST | `/sync-logs/batch` | 批量上报账号同步日志（成功/失败及原因） | 每次刷新结束后异步上报 |
| 12 | GET | `/sync-logs/failures` | 查询最近失败的账号列表（聚合最近一次失败原因） | 跨设备查看哪些账号最近老失败 |
| 13 | GET | `/stats/summary` | 汇总统计（各分类件数、已取件数、账号正常/异常数） | 设置页数据统计卡、远程快速核对 |

> 移动端日常使用核心就 **3 个接口**：`/devices/register`、`/sync/push`、`/sync/pull`。其余 REST 接口方便原子操作、排错与在浏览器 `/docs` 里直观验证数据库内容。

---

## 3. 核心同步接口（手机端主链路）

### 3.1 `POST /api/v1/sync/push` — 统一批量上行

把本地积攒的变更一次性推给 API，服务端在**同一个数据库事务**中按表幂等写入；若部分业务行校验失败（例如某渠道账号超 3 个），整体事务回滚并返回明确错误原因（简单可靠，避免半成功状态难以排查）。

**请求体示例**

```json
{
  "batch_id": "batch_20261230_0001",
  "changes": {
    "channel_accounts": [
      {
        "client_account_id": "acc-uuid-001",
        "channel": "taobao",
        "remark_name": "主号",
        "platform_uid": "tb_uid_22103344",
        "masked_nick": "t***88",
        "status": "bound",
        "last_sync_at": "2026-12-30T21:08:00+08:00",
        "deleted": 0,
        "updated_at": "2026-12-30T21:08:05+08:00"
      }
    ],
    "packages": [
      {
        "client_pkg_id": "pkg-uuid-p1",
        "account_client_id": "acc-uuid-001",
        "channel": "taobao",
        "source_type": "channel",
        "tracking_no": "ZT7839201456721",
        "courier": "中通快递",
        "title": "景德镇手作陶瓷马克杯 350ml",
        "shop": "浮生器物生活馆",
        "status_category": "pending",
        "status_label": "待取件",
        "location_name": "菜鸟驿站（春熙路小区南门）",
        "location_addr": "锦江区春熙路小区南门东侧 12 号商铺",
        "pickup_code": "8-3-2106",
        "code_source": "platform",
        "phone_tail": "8821",
        "raw_status": "已到达驿站",
        "latest_trace": "包裹已到达菜鸟驿站，取件码 8-3-2106",
        "eta_text": "",
        "is_baseline": 1,
        "deleted": 0,
        "updated_at": "2026-12-30T21:08:10+08:00"
      },
      {
        "client_pkg_id": "pkg-uuid-k1",
        "account_client_id": "acc-uuid-001",
        "channel": "taobao",
        "source_type": "channel",
        "status_category": "picked",
        "tracking_no": "YT8821990012345",
        "title": "蓝月亮深层洁净洗衣液 3kg",
        "location_name": "菜鸟驿站（春熙路小区南门）",
        "pickup_code": "6-1-0932",
        "phone_tail": "8821",
        "updated_at": "2026-12-30T18:32:00+08:00"
      }
    ],
    "pickup_records": [
      {
        "client_pkg_id": "pkg-uuid-k1",
        "account_remark": "主号",
        "channel": "taobao",
        "title": "蓝月亮深层洁净洗衣液 3kg",
        "tracking_no": "YT8821990012345",
        "location_name": "菜鸟驿站（春熙路小区南门）",
        "phone_tail": "8821",
        "pickup_code": "6-1-0932",
        "picked_at": "2026-12-30T18:32:00+08:00",
        "picked_source": "auto",
        "time_source": "platform"
      }
    ],
    "phone_profiles": [
      {
        "phone_tail": "5566",
        "remark": "手动录入的号码",
        "source": "manual",
        "hidden": 0,
        "updated_at": "2026-12-30T21:09:00+08:00"
      }
    ],
    "user_settings": [
      { "setting_key": "group_rule", "setting_value": "loc_then_phone", "updated_at": "2026-12-30T21:09:00+08:00" }
    ]
  }
}
```

**事务和重试**

1. 对同一同步键加事务锁，先解绑再处理新增。按渠道和平台身份摘要查重，重复账号返回已有 ID 的映射。超过 3 个有效账号则整批回滚并返回 403/1003，`data.channel` 和 `data.client_account_id` 指明被拒项。其他账号可以在下一批提交。
2. 包裹按 `(owner_id, client_pkg_id)` 幂等写入。单条业务修改带设备时间 `updated_at`，服务端存入 `client_updated_at` 用于迟到写入判断。数据库的 `updated_at` 为服务端独立分配的微秒时间。每次真实内容变更才更新版本。
3. 只有绑定后从活跃列表转出的包裹或用户确认取件才有归档。示例的 k1 已在该账号绑定后跟踪并取走。重复报告同一有效归档时保留最早的 `picked_at` 和对应来源。取件和撤回均在同一批提交包裹和同 ID 归档。撤回发 `pending` 快照及 `deleted=1` 的归档。已有清空标记覆盖的旧归档不会恢复。
4. 尾号按 `(owner_id, phone_tail)` 更新。自动识别不覆盖用户备注和隐藏偏好。设置按 `(owner_id, setting_key)` 更新。
5. 日志单条带稳定的 `client_log_id`。批量上行无此 ID 时按 `batch_id` 和批内顺序去重，重试须保持顺序。每批最多 100 个账号、各 1000 条包裹、归档及尾号、50 条设置、200 条日志。

**响应体示例**：
```json
{
  "code": 0,
  "msg": "ok",
  "data": {
    "saved_counts": {
      "channel_accounts": 1,
      "packages": 2,
      "pickup_records": 1,
      "phone_profiles": 1,
      "user_settings": 1
    },
    "saved_ids": {
      "channel_accounts": ["acc-uuid-001"],
      "packages": ["pkg-uuid-p1", "pkg-uuid-k1"],
      "pickup_records": ["pkg-uuid-k1"],
      "phone_profiles": ["5566"],
      "user_settings": ["group_rule"]
    },
    "account_aliases": {},
    "reconciled": {},
    "next_cursor": "2026-12-30T21:10:02.000006+08:00"
  },
  "server_time": "2026-12-30T21:10:02.000010+08:00"
}
```
> **上行回执不推进下行游标。** 先把 `account_aliases` 的旧 ID 映射到已存在的账号并合并 `reconciled` 返回的服务端记录。按 `saved_ids` 确认且本机修订未变的记录才可清除待上传标记。请求发出后在本机改过的记录留待下一批。直接采用上行的 `next_cursor` 或 `server_time` 会跳过其他手机尚未拉取的变更。

### 3.2 `POST /api/v1/sync/pull` — 增量下行拉取

**请求体示例**

```json
{
  "cursor": null,
  "limit": 500
}
```
- 首次同步或换机恢复时传 `"cursor": null`（或 `"1970-01-01T00:00:00+08:00"`），服务端分页返回全部未清理数据。
- 服务端取 `updated_at > cursor` 的记录（包括 `deleted = 1` 的墓碑记录，客户端收到后删除或隐藏本地对应项），按 `updated_at ASC` 排序，最多返回 `limit`（默认 500，最大 1000）条；仅存在下一条时才返回 `has_more = true`。整页和本地游标在同一事务中提交，完整保留 `next_cursor` 中的微秒和时区。连续拉取到 `has_more = false`。409/2002 时保留待传队列和缓存，清空游标后全量恢复一次。

**另一增量页的响应节选，省略部分业务字段**

```json
{
  "code": 0,
  "msg": "ok",
  "data": {
    "channel_accounts": [],
    "packages": [
      {
        "client_pkg_id": "pkg-uuid-k1",
        "channel": "taobao",
        "status_category": "picked",
        "title": "蓝月亮深层洁净洗衣液 3kg",
        "location_name": "菜鸟驿站（春熙路小区南门）",
        "pickup_code": "6-1-0932",
        "phone_tail": "8821",
        "updated_at": "2026-12-30T18:32:10+08:00",
        "deleted": 0
      }
    ],
    "pickup_records": [
      {
        "client_pkg_id": "pkg-uuid-k1",
        "picked_at": "2026-12-30T18:32:00+08:00",
        "picked_source": "auto",
        "time_source": "platform",
        "updated_at": "2026-12-30T18:32:11.000001+08:00",
        "deleted": 0,
        "location_name": "菜鸟驿站（春熙路小区南门）",
        "phone_tail": "8821",
        "pickup_code": "6-1-0932",
        "channel": "taobao",
        "title": "蓝月亮深层洁净洗衣液 3kg"
      }
    ],
    "phone_profiles": [],
    "user_settings": [],
    "has_more": false,
    "next_cursor": "2026-12-30T18:32:11.000001+08:00"
  },
  "server_time": "2026-12-30T21:11:00+08:00"
}
```

---

## 4. 其余接口明细

### 4.1 `GET /health` — 健康检查（无需 ApiKey）
- **响应 `data`**：`{"status": "up", "db": "ok", "version": "1.0.0"}`。若数据库连不上返回 HTTP 503、`db: "error"`。

### 4.2 `POST /devices/register` — 设备注册/心跳
- 设备的 `device_uuid` 需与 `X-Device-Id` 相同。
  ```json
  { "device_uuid": "a1b2c3d4-e5f6-4789-8abc-1234567890ab", "platform": "ios", "os_version": "27.0", "app_version": "1.0.0", "device_name": "我的iPhone" }
  ```
- **响应 `data`**：`{"registered": true, "platform": "ios"}`（按 `device_uuid` UPSERT 并更新 `last_seen_at`）。

### 4.3 `POST /accounts/sync` — 同步渠道账号元数据
- **请求体**：`{"accounts": [ ChannelAccountChange ]}`（字段同 3.1 中 `channel_accounts` 元素）。
- 规则与 `/sync/push` 中的账号部分完全一致（含每 owner+channel 最多 3 个校验），方便在 `/docs` 单独测试账号上限逻辑。

### 4.4 `GET /accounts?include_deleted=false`
- **Query 参数**：`include_deleted`（bool，默认 false）。
- **响应 `data`**：`{"list": [ ChannelAccountRow, ... ]}`，返回的每行带数据库 `updated_at` 字段，**不含任何 Cookie 字段**。

### 4.5 `GET /packages?status_category=pending&phone_tail=8821&limit=100&offset=0`
- **Query 参数**：`status_category`（可选：`pending` / `transit` / `picked`）、`phone_tail`（可选）、`channel`（五个渠道或 `manual`）、`keyword`（可选，模糊匹配单号或商品名）、`limit`（默认 100，上限 500）、`offset`（默认 0）。
- **响应 `data`**：`{"total": 8, "list": [ ... ]}`。

### 4.6 `POST /pickup-records` — 上报已取件记录（单条或批量）
- **请求体**：`{"records": [ PickupRecordItem ]}`（字段同 3.1 `pickup_records` 元素；为了兼容单条提交，`records` 传 1 个元素即可）。
- **响应 `data`**：`{"inserted_or_updated": 1, "client_pkg_ids": ["pkg-uuid-k1"], "reconciled": {}}`。重复上报同一 `client_pkg_id` 幂等返回成功。

### 4.7 `GET /pickup-records?days=90&limit=200`
- 按 `picked_at DESC` 返回最近 `days` 天内的已取件记录（默认 90 天，支持 `days=30/90/180`）。

### 4.8 `POST /pickup-records/clear` — 清空已取件记录
- **说明**：统一用 POST 而非 DELETE 带 body，避免部分反向代理/网络环境丢失 DELETE 请求体。
- **请求体**：
  ```json
  { "confirm": true }
  ```
- 若 `confirm != true` 返回 400 参数错误拒绝执行（防误清库）。
- 可选 `through` 传入带时区的清理截止时间。离线设备重试同一次清空时必须保留原截止时间。服务端只删除本同步键下 `picked_at` 不晚于截止时间的归档，截止上限为服务器当前时间。在 `user_settings` 写入单调递增的 `picked_cleared_at`，下行时用它清理本地对应归档。保留 `packages`，已清空的归档不能由历史快照重建。

- **响应 `data`**：`{"cleared": 4}`（返回清理条数）。

### 4.9 `POST /sync-logs/batch` — 批量上报同步日志
- **请求体**：
  ```json
  {
    "logs": [
      { "client_log_id": "log-1", "account_client_id": "acc-uuid-001", "channel": "taobao", "trigger_type": "pull", "result_status": "ok", "package_count": 4, "duration_ms": 820 },
      { "client_log_id": "log-2", "account_client_id": "acc-pdd-exp", "channel": "pdd", "trigger_type": "pull", "result_status": "fail", "fail_reason": "cookie_expired", "fail_message": "接口返回登录跳转", "package_count": 0, "duration_ms": 310 }
    ]
  }
  ```
- **响应 `data`**：`{"saved": 2}`。

### 4.10 `GET /sync-logs/failures?hours=24`
- 查询最近 `hours` 小时内每个账号**最新一次同步结果为 fail** 的列表（在时间窗口内按账号取最后插入的日志 ID 后筛选）。
- **响应 `data` 示例**：
  ```json
  {
    "list": [
      { "account_client_id": "acc-pdd-exp", "channel": "pdd", "remark_name": "小号A", "fail_reason": "cookie_expired", "last_fail_at": "2026-12-30T21:08:00+08:00" }
    ]
  }
  ```

### 4.11 `GET /stats/summary`
- **响应 `data` 示例**：
  ```json
  {
    "pending_count": 8,
    "transit_count": 5,
    "picked_count": 4,
    "account_total": 8,
    "account_normal": 7,
    "account_expired": 1
  }
  ```

---

## 5. 与数据库表的对应关系

业务键和字段见 [唯一数据库脚本](../database/schema.sql)。读取时可返回包裹 `version`。`id`、`owner_id`、`active_uid` 和 `client_updated_at` 留在数据库。服务端排除内部分配时钟 `_clock`。写入仅用 [请求模型](../../backend/api/schemas.py) 允许的字段，禁止上传本地凭据。

![数据库 ER 图](../architecture/diagrams/07-er-diagram.png)

---

## 6. 部署与验收

1. 在已部署的 `/opt/express-hub/backend` 执行 `docker compose -f docker-compose.with-mysql.yml ps` 查看两容器健康状态。`http://192.0.2.10:8080/api/v1/health` 可公开检查 `db` 是否为 `ok`，无需填写密钥。
2. 在部署电脑项目根目录运行 `python3 backend/verify_live.py`，核对 HTTP 健康、专用证书 HTTPS 健康、鉴权失败及认证统计。不要将密钥粘贴到浏览器地址、聊天或命令行。
3. 在本机执行 `cd backend && ./test.sh -k documented_roundtrip`。测试容器只读挂载本文，在独立 MySQL 库执行注册、重复推送、增量拉取、日志和清空示例，结束时清理临时库。示例仅供测试，不要发往个人同步空间。
