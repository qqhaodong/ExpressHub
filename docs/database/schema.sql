-- =============================================================
-- 快递聚合助手 · MySQL 8.0 数据库初始化脚本（记录归档库）
-- 数据库服务器：192.0.2.10:3306（仅内网/本机回环开放）
-- 数据库名：express_hub    字符集：utf8mb4
-- 说明：本库只存业务记录（包裹、已取件记录、尾号备注、账号元数据、同步日志），
--       默认不存 Cookie 明文；Cookie 保存在各手机本地安全存储中。
-- 执行：mysql -h 127.0.0.1 -u root -p < schema.sql
-- =============================================================

CREATE DATABASE IF NOT EXISTS express_hub
  DEFAULT CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE express_hub;

-- API 写入均用东八区。updated_at 是服务器在 owner 事务锁下分配的微秒游标，
-- client_updated_at 只比较设备提交的业务版本，避免时钟偏差污染下行游标。
-- user_settings 的 _clock 是内部行锁和最后游标，不下发给设备。
SET time_zone = '+08:00';

-- 1. 设备表：记录每一台接入的手机（iOS 27 / Android 16 / 鸿蒙 7）
CREATE TABLE IF NOT EXISTS devices (
  id            BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  device_uuid   VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL COMMENT '客户端首次启动生成的UUID',
  platform      VARCHAR(16)  NOT NULL COMMENT 'ios / android / harmony',
  os_version    VARCHAR(32)  NOT NULL DEFAULT '' COMMENT '系统版本，如 27.0 / 16 / 7.0',
  app_version   VARCHAR(32)  NOT NULL DEFAULT '' COMMENT 'App版本号',
  device_name   VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '设备名称（如 老王的iPhone）',
  last_seen_at  DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '最近心跳时间',
  created_at    DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '注册时间',
  PRIMARY KEY (id),
  UNIQUE KEY uk_device_uuid (device_uuid)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='接入设备表';

-- 2. 渠道账号元数据表（一行=一个已绑账号，不含Cookie明文；每owner+channel最多3个由API事务校验）
CREATE TABLE IF NOT EXISTS channel_accounts (
  id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  owner_id          VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default' COMMENT '个人/家庭同步键，默认 default',
  client_account_id VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL COMMENT '客户端账号UUID（多端幂等键）',
  channel           VARCHAR(16)  NOT NULL COMMENT 'taobao/pdd/douyin/jd/1688',
  remark_name       VARCHAR(32)  NOT NULL DEFAULT '主号' COMMENT '用户备注名（主号/小号等）',
  platform_uid      VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT '' COMMENT '平台用户唯一标识（防重复绑定）',
  masked_nick       VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '脱敏昵称，如 t***88',
  status            VARCHAR(16)  NOT NULL DEFAULT 'bound' COMMENT 'bound / expired',
  phone_tail        VARCHAR(4) NOT NULL DEFAULT '' COMMENT '账号绑定手机后四位',
  bind_method       VARCHAR(16) NOT NULL DEFAULT 'web_auto',
  active_uid        VARCHAR(64) COLLATE utf8mb4_bin GENERATED ALWAYS AS
                   (CASE WHEN deleted = 0 THEN NULLIF(platform_uid, '') ELSE NULL END) STORED,
  last_sync_at      DATETIME     NULL COMMENT '最近一次同步成功时间',
  deleted          TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '软删除：0正常 1解绑删除',
  created_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  client_updated_at DATETIME(6) NULL,
  updated_at        DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (id),
  UNIQUE KEY uk_owner_client_acct (owner_id, client_account_id),
  UNIQUE KEY uk_active_uid (owner_id, channel, active_uid),
  KEY idx_owner_channel_alive (owner_id, channel, deleted),
  KEY idx_updated_at (owner_id, updated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='渠道账号元数据（不存Cookie）';

-- 3. 包裹当前状态与跟踪快照表
CREATE TABLE IF NOT EXISTS packages (
  id                 BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  owner_id           VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default' COMMENT '归属同步键',
  client_pkg_id      VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL COMMENT '客户端生成的包裹UUID（幂等主键）',
  account_client_id  VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT '' COMMENT '所属渠道账号UUID；手动单号为 manual',
  channel            VARCHAR(16)  NOT NULL DEFAULT 'manual' COMMENT '渠道标识，手动单号可为 manual',
  source_type        VARCHAR(16)  NOT NULL DEFAULT 'channel' COMMENT 'channel 渠道同步 / manual 手动添加',
  tracking_no        VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '快递单号',
  courier            VARCHAR(32)  NOT NULL DEFAULT '' COMMENT '快递公司名称',
  title              VARCHAR(255) NOT NULL DEFAULT '' COMMENT '商品标题或包裹备注',
  shop               VARCHAR(128) NOT NULL DEFAULT '' COMMENT '店铺名称',
  status_category    VARCHAR(16)  NOT NULL COMMENT 'pending 待取件 / transit 在途 / picked 已取件',
  status_label       VARCHAR(32)  NOT NULL DEFAULT '' COMMENT '卡片状态标签：待取件/运输中/派送中等',
  location_name      VARCHAR(255) NOT NULL DEFAULT '' COMMENT '取件地点或当前网点',
  location_addr      VARCHAR(255) NOT NULL DEFAULT '' COMMENT '详细地址',
  pickup_code        VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '取件码',
  code_source        VARCHAR(16)  NOT NULL DEFAULT 'platform' COMMENT 'platform平台/manual手动/none无',
  phone_tail         VARCHAR(8)   NOT NULL DEFAULT '' COMMENT '收件手机号后四位',
  phone_mask         VARCHAR(20)  NOT NULL DEFAULT '' COMMENT '脱敏号码，如 138****8821',
  raw_status         VARCHAR(128) NOT NULL DEFAULT '' COMMENT '平台原始状态文案',
  latest_trace       VARCHAR(500) NOT NULL DEFAULT '' COMMENT '最新一条物流描述',
  eta_text           VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '预计送达文案（在途）',
  is_baseline        TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '是否首同步基线成员：1是 0否',
  deleted            TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '软删除标记',
  version            BIGINT       NOT NULL DEFAULT 1 COMMENT '版本号（每次更新+1，供增量同步）',
  created_at         DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  client_updated_at DATETIME(6) NULL,
  updated_at         DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (id),
  UNIQUE KEY uk_owner_client_pkg (owner_id, client_pkg_id),
  KEY idx_owner_cat_deleted (owner_id, status_category, deleted),
  KEY idx_owner_tail (owner_id, phone_tail),
  KEY idx_owner_tracking (owner_id, source_type, tracking_no),
  KEY idx_owner_location (owner_id, location_name),
  KEY idx_updated_at (owner_id, updated_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='包裹跟踪快照表';

-- 4. 已取件记录表（只记录绑定后完成取件的包裹；核心归档表）
CREATE TABLE IF NOT EXISTS pickup_records (
  id              BIGINT UNSIGNED NOT NULL AUTO_INCREMENT COMMENT '主键',
  owner_id        VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default' COMMENT '归属同步键',
  client_pkg_id   VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL COMMENT '对应包裹客户端UUID（幂等键，防重复记录）',
  account_remark  VARCHAR(32)  NOT NULL DEFAULT '' COMMENT '取件时所属账号备注快照',
  channel         VARCHAR(16)  NOT NULL DEFAULT '' COMMENT '渠道标识',
  title           VARCHAR(255) NOT NULL DEFAULT '' COMMENT '商品标题/备注',
  tracking_no     VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '快递单号',
  location_name   VARCHAR(255) NOT NULL DEFAULT '' COMMENT '取件地点',
  phone_tail      VARCHAR(8)   NOT NULL DEFAULT '' COMMENT '手机尾号后四位',
  pickup_code     VARCHAR(64)  NOT NULL DEFAULT '' COMMENT '归档时的取件码',
  picked_at       DATETIME(6)     NOT NULL COMMENT '完成取件时间',
  picked_source   VARCHAR(16)  NOT NULL COMMENT 'auto 自动识别 / manual 手动标记',
  time_source     VARCHAR(16)  NOT NULL DEFAULT 'platform' COMMENT 'platform 平台签收时间 / device 本机时间',
  created_at      DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP COMMENT '记录入库时间',
  PRIMARY KEY (id),
  deleted         TINYINT(1) NOT NULL DEFAULT 0 COMMENT '撤回或清理的同步标记',
  client_updated_at DATETIME(6) NULL,
  updated_at      DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  KEY idx_updated_at (owner_id, updated_at),
  UNIQUE KEY uk_owner_pkg_picked (owner_id, client_pkg_id),
  KEY idx_owner_picked_at (owner_id, picked_at),
  KEY idx_picked_at (picked_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='绑定后已取件记录归档表';

-- 5. 手机号尾号与备注表（自动识别汇总 + 手动补充/备注）
CREATE TABLE IF NOT EXISTS phone_profiles (
  id           BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  owner_id     VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default',
  phone_tail   VARCHAR(4)   NOT NULL COMMENT '尾号后四位',
  remark       VARCHAR(32)  NOT NULL DEFAULT '' COMMENT '备注名（爱人/妈妈等）',
  phone_mask   VARCHAR(20)  NOT NULL DEFAULT '' COMMENT '脱敏全号，仅存掩码',
  source       VARCHAR(16)  NOT NULL DEFAULT 'auto' COMMENT 'auto 自动识别 / manual 手动补录',
  hidden       TINYINT(1)   NOT NULL DEFAULT 0 COMMENT '是否隐藏（仅影响尾号筛选标签）',
  client_updated_at DATETIME(6) NULL,
  updated_at   DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  PRIMARY KEY (id),
  KEY idx_updated_at (owner_id, updated_at),
  UNIQUE KEY uk_owner_tail (owner_id, phone_tail)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='手机号尾号与备注配置表';

-- 6. 同步日志表（记录每次同步哪个账号成功、哪个账号失败与原因）
CREATE TABLE IF NOT EXISTS sync_logs (
  id                BIGINT UNSIGNED NOT NULL AUTO_INCREMENT,
  owner_id          VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default',
  device_uuid       VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT '' COMMENT '哪台手机发起的同步',
  account_client_id VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT '' COMMENT '被同步的账号UUID',
  channel           VARCHAR(16)  NOT NULL DEFAULT '',
  trigger_type      VARCHAR(16)  NOT NULL DEFAULT 'manual' COMMENT 'open/pull/menu/bg/manual',
  result_status     VARCHAR(16)  NOT NULL COMMENT 'ok / fail',
  fail_reason       VARCHAR(32)  NOT NULL DEFAULT '' COMMENT 'cookie_expired/timeout/captcha/network',
  fail_message      VARCHAR(255) NOT NULL DEFAULT '',
  package_count     INT          NOT NULL DEFAULT 0,
  duration_ms       INT          NOT NULL DEFAULT 0,
  created_at        DATETIME     NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY (id),
  client_log_id     VARCHAR(80) COLLATE utf8mb4_bin NULL COMMENT '重试幂等标识',
  UNIQUE KEY uk_log (owner_id, device_uuid, client_log_id),
  KEY idx_owner_time (owner_id, created_at),
  KEY idx_account_time (account_client_id, created_at)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='账号同步与失败原因日志表';

-- 7. 用户设置 KV 表（分组上下级偏好、保留天数等）
CREATE TABLE IF NOT EXISTS user_settings (
  owner_id      VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL DEFAULT 'default',
  setting_key   VARCHAR(64) COLLATE utf8mb4_bin  NOT NULL COMMENT '如 group_rule、keep_days',
  setting_value TEXT         NULL,
  client_updated_at DATETIME(6) NULL,
  updated_at    DATETIME(6) NOT NULL DEFAULT CURRENT_TIMESTAMP(6) ON UPDATE CURRENT_TIMESTAMP(6),
  KEY idx_updated_at (owner_id, updated_at),
  PRIMARY KEY (owner_id, setting_key)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COMMENT='用户偏好设置表';

-- =============================================================
-- 附：常用运维查询与定时清理参考
-- 1) 查询某同步键最近已取件记录（默认只查最近90天）
-- SELECT * FROM pickup_records WHERE owner_id='default'
--   AND picked_at >= DATE_SUB(NOW(), INTERVAL 90 DAY)
-- ORDER BY picked_at DESC LIMIT 100;
--
-- 2) 查询最近 24 小时失败的账号同步日志（用于排查哪些账号常失败）
-- SELECT account_client_id, channel, fail_reason, COUNT(*) cnt
-- FROM sync_logs WHERE result_status='fail' AND created_at >= DATE_SUB(NOW(), INTERVAL 1 DAY)
-- GROUP BY account_client_id, channel, fail_reason ORDER BY cnt DESC;
--
-- 3) 定时清理由 api.maintenance 按各 owner 的 keep_days 执行，并下发归档删除标记。
