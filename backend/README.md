# 快递聚合助手记录服务

FastAPI 入口为 `api.main:app`。API 只接收已由手机处理好的业务记录和同步日志。它没有购物站点请求器，没有 Cookie 字段，不能替手机完成登录。SQLAlchemy Core 运行时反射数据库，建库建表唯一来源是 [schema.sql](../docs/database/schema.sql)。

## 实测

2026-12-31 通过独立 Docker Compose 测试环境运行 `bash test.sh`，MySQL 8.0 从唯一的建表脚本创建 7 张表，48 项 pytest 通过，临时库与容器已清理。覆盖缺失鉴权、并发账号上限、重复上报、最早取件时间、清空归档、游标分页和购物来源，另验证服务端拒绝新建抖音与 1688 的绑定。

部署后复核了两个容器的健康状态。HTTP 与 HTTPS 的 `/api/v1/health` 都返回 HTTP 200、业务码 0、数据库正常。未携带密钥访问账号接口返回 HTTP 401、业务码 1002，带三项请求头访问统计接口返回 HTTP 200。三个专用移动模拟器用独立空间通过 27 步联调，测试记录已清理。

## 部署与验证

从本目录执行。需要 Docker Compose、OpenSSL 和 Bash。远程脚本还需要 Python 3、curl、SSH 与 tar。首次运行会生成独立随机密钥、数据库密码、本项目签发机构和 IP 服务证书。保留 `.env`、`pki/`、`ssl/` 和数据库卷。不要上传这些私密文件。仅公开签发机构证书和服务证书可分发给应用。

```bash
# 本机联调，避免占用其他项目的 8080
HTTP_PORT=18081 HTTPS_PORT=18443 ./deploy.sh
curl -fsS http://127.0.0.1:18081/api/v1/health
curl -fsS --cacert pki/ca.crt https://127.0.0.1:18443/api/v1/health
# 新建隔离库测试，清理只作用于随机命名的测试 Compose 项目
./test.sh
# 首次远程部署或更新，使用已经验证主机指纹、可管理 Docker 的 SSH 配置
./deploy-remote.sh "$EXPRESS_SSH_HOST"
EXPRESS_QA_HOST="$SERVER_IPV4" python3 -B verify_live.py
```

远端脚本将允许清单内的文件传入 `/opt/express-hub/`，无工作站密钥。将 `EXPRESS_SSH_HOST` 设为已验证的 SSH 别名或用户名加 IP，`SERVER_IPV4` 设为该服务器的 IPv4。若 SSH 配置的 HostName 是域名，部署时显式设置 `TLS_IP="$SERVER_IPV4"`。若已有同名目录且不含本项目管理标记则停止。复用原有密钥和数据卷。服务器已有宿主 MySQL 时，先以管理员身份导入同一份建表脚本、给专用用户授予四种 DML 权限，在本目录创建仅本人可读的 `.env`（DB_PASSWORD 为 URL 安全密码，API_SECRET_KEY 至少 32 位随机 ASCII 字符），运行 `./deploy.sh --prepare && docker compose up -d --build --wait`。两种模式不能同时占用同一个主机端口。

首次建表需空库。若曾按旧设计文档自行建库，先备份并核对微秒时间戳、active_uid、client_updated_at、归档删除位和日志幂等键，旧卷不会自动迁移。重新部署不会删除数据卷。重建库前必须单独评估已有记录。

## 手机连接

- 手机使用系统信任的 HTTPS 地址。建议将可信域名的 HTTPS 入口代理到本机 `127.0.0.1:8080`，保留 `/api/v1` 前缀和三项鉴权头。示例地址 `https://api.example.com/api/v1` 需要替换为你的地址。
- 本机脚本默认绑定回环。远端脚本默认向主机接口映射 8080 和 8443，请按部署网络限制入口访问。8080 是明文端口，只在受保护的内部网络使用。部署脚本生成的 8443 证书由项目私有 CA 签发，`verify_live.py` 会校验该证书。公开安装包不内置该 CA，请为手机配置受系统信任的 HTTPS 入口。
- 部署电脑上的 `~/.config/expresshub/api-key` 只保存手机要填的密钥，权限 600。用户名和密码不进入代码。若要更换 API 密钥，在服务器更新 `backend/.env` 后重新运行 `./deploy.sh`，应用端也需更新。
- 同步键默认填 `default`。自定义键允许 1 至 64 位字母、数字和 `_.:@-`，区分大小写。服务端可用 `ALLOWED_OWNER_KEYS` 设逗号分隔白名单，默认为空以支持自行设置。同步键用于隔离不同记录空间，所有知道同一 API 密钥的人应属于可信家庭。
- 除 GET `/api/v1/health`，所有路由都要显式传 `X-Api-Key`、`X-Device-Id` 和 `X-Owner-Key`。访问 `/docs` 时也需要为该准确信任的源附上三头，包括对 `/openapi.json` 的请求。接口清单见 [API 契约](../docs/api/02-API接口设计文档.md)。每 IP 每秒 10、每分钟 300 个请求，429 遵从 Retry-After。POST 使用 application/json，最大 4 MiB。

## 同步约定

v1.0.0 新建账号仅允许 `taobao`、`pdd`、`jd`。历史记录保留。手动录入和截图导入维持 `source_type=manual`、`channel=manual`、`account_client_id=manual`，可选的购物来源存入手动单已有的 `shop` 字段。渠道自动获取的商品店铺仍沿用原含义。

1. 一次 push 只提交同 owner 的变更，一行一个业务键。只有服务端确认的 saved_ids 才能清脏。account_aliases 给出重复平台身份的原账号 ID。reconciled 给出过期写入的权威行。日志用 client_log_id 或 batch_id 与索引去重。账号别名同时作用于包裹和失败日志。多设备并发新增触发名额上限时，事务回滚，返回 HTTP 403、code 1003，`data.channel` 和 `data.client_account_id` 指明须暂缓的账号。客户端保留其他未确认变更，排除该账号及其关联记录后重新提交。已解绑的旧 ID 永远不会自动恢复。
2. 按 owner 锁定 user_settings 的内部 _clock 行，避免在空账号表上并发抢绑。updated_at 为序列化写入的服务器微秒游标，client_updated_at 用于比较客户端操作先后。所有设备时间按带时区 ISO 8601 传输。客户端只在成功合并**下行**页后推进本地游标，防止上行时跨过其他设备尚未读取的修改。
3. 归档按 client_pkg_id 取最早 picked_at，保留对应来源。撤回同时回推待取件包裹和 deleted=1 的原归档。清空时发送 confirm=true，可另带 through 指定离线操作的截止时间，服务端在 user_settings 发布 picked_cleared_at。客户端须以有效归档为准展示已取件，不从遗留 picked 快照重建归档。
4. 服务器每天北京时间 03:20 执行保留策略，按每个同步键的 30、90、180 天清理归档，清理 30 天前日志。运行 `./backup.sh` 以只读事务导出压缩备份，附带 gzip 校验，默认保存到 `/opt/express-backup` 并清理 14 天前本项目备份。此次已验证手工备份，未改宿主机计划任务。
5. 签发机构私钥留在 `backend/pki/`，不挂载给运行容器。若服务证书剩余不足 30 天，重新运行部署程序会沿用密钥续签。替换私有签发机构或服务密钥后，请同步更新自用部署的信任材料。`verify_live.py` 对照本机最新的公开证书复验。
