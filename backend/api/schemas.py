"""Closed wire types. No generic metadata or user-controlled settings keys."""

import re
from datetime import datetime
from typing import Annotated, Literal

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StrictBool,
    StringConstraints,
    field_validator,
    model_validator,
)

from .db import local_time

Channel = Literal["taobao", "jd", "pdd", "1688", "douyin"]
Category = Literal["pending", "transit", "picked"]
Id = Annotated[str, StringConstraints(pattern=r"^[A-Za-z0-9_.:@-]{1,64}$")]
Tail = Annotated[str, StringConstraints(pattern=r"^(?:[0-9]{4})?$")]
Mask = Annotated[str, StringConstraints(pattern=r"^(?:1[0-9]{2}\*{4}[0-9]{4})?$")]
Short = Annotated[str, StringConstraints(max_length=32)]
Medium = Annotated[str, StringConstraints(max_length=64)]
Long = Annotated[str, StringConstraints(max_length=255)]
Flag = Literal[0, 1]
Private = re.compile(
    r"(?<![0-9])1[3-9][0-9]{9}(?![0-9])|(?i:(?:cookie|authorization)\s*:|"
    r"(?:pt_key|sid_tt|sessionid|_m_h5_tk|pddtoken|x-api-key|token|password)\s*=|"
    r"[\w.-]+=[^ ;]+;\s*[\w.-]+=)"
)


class Input(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True, allow_inf_nan=False)

    @field_validator("*", mode="after")
    @classmethod
    def no_secrets(cls, value, info):
        if isinstance(value, str) and (
            "\x00" in value
            or (
                info.field_name
                not in {
                    "tracking_no",
                    "client_pkg_id",
                    "client_account_id",
                    "account_client_id",
                    "device_uuid",
                    "batch_id",
                    "client_log_id",
                }
                and Private.search(value)
            )
        ):
            raise ValueError("请移除登录凭证或完整手机号码")
        return local_time(value) if isinstance(value, datetime) else value

    @model_validator(mode="after")
    def consistent_tail(self):
        mask = getattr(self, "phone_mask", "")
        if mask and not mask.endswith(self.phone_tail):
            raise ValueError("手机号掩码与尾号不一致")
        return self


class Device(Input):
    device_uuid: Id
    platform: Literal["ios", "android", "harmony"]
    os_version: Short = ""
    app_version: Short = ""
    device_name: Medium = ""


class Change(Input):
    updated_at: datetime | None = None


class Account(Change):
    client_account_id: Id
    channel: Channel
    remark_name: str = Field(default="主号", min_length=1, max_length=8)
    platform_uid: Medium = ""
    masked_nick: Medium = ""
    phone_tail: Tail = ""
    bind_method: Literal["web_auto", "manual_cookie"] = "web_auto"
    status: Literal["bound", "expired"] = "bound"
    last_sync_at: datetime | None = None
    deleted: Flag = 0


class Snapshot(Change):
    client_pkg_id: Id
    tracking_no: Medium = ""
    title: Long = ""
    location_name: Long = ""
    phone_tail: Tail = ""
    pickup_code: str = Field(default="", max_length=20)
    deleted: Flag = 0

    @field_validator("tracking_no")
    @classmethod
    def tracking(cls, value):
        if re.search(r"[=;:\r\n]", value):
            raise ValueError("单号格式错误")
        return "".join(value.split())


class Package(Snapshot):
    channel: Channel | Literal["manual"] = "manual"
    account_client_id: Id = "manual"
    source_type: Literal["channel", "manual"] = "manual"
    courier: Short = ""
    shop: str = Field(default="", max_length=128)
    status_category: Category
    status_label: Short = ""
    location_addr: Long = ""
    code_source: Literal["platform", "manual", "none"] = "none"
    phone_mask: Mask = ""
    raw_status: str = Field(default="", max_length=128)
    latest_trace: str = Field(default="", max_length=500)
    eta_text: Medium = ""
    is_baseline: Flag = 0
    version: int | None = Field(default=None, ge=1)

    @model_validator(mode="after")
    def validate_package(self):
        if "source_type" not in self.model_fields_set and self.channel != "manual":
            self.source_type = "channel"
        if (self.source_type == "manual") != (self.channel == "manual"):
            raise ValueError("渠道与来源不一致")
        if self.deleted:
            return self
        if self.source_type == "manual":
            if len(self.tracking_no) < 6 or self.account_client_id != "manual":
                raise ValueError("手动单号至少 6 位，来源账号须为 manual")
            if self.status_category == "transit" and self.pickup_code:
                raise ValueError("在途包裹不能填写取件码")
            # Missing codes on pending manual rows are validated with the undo
            # tombstone in Store.merge, in the same transaction as both writes.
        elif self.account_client_id == "manual":
            raise ValueError("缺少来源账号")
        if not self.pickup_code:
            self.code_source = "none"
        elif self.source_type == "manual":
            self.code_source = "manual"
        elif self.code_source == "none":
            self.code_source = "platform"
        return self


class Pickup(Snapshot):
    channel: Channel | Literal["manual", ""] = ""
    account_remark: Short = ""
    picked_at: datetime
    picked_source: Literal["auto", "manual"]
    time_source: Literal["device", "platform"] = "platform"


class Phone(Change):
    phone_tail: str = Field(pattern=r"^[0-9]{4}$")
    remark: Short = ""
    phone_mask: Mask = ""
    source: Literal["auto", "manual"] = "auto"
    hidden: Flag = 0


class Setting(Change):
    setting_key: Literal[
        "group_rule",
        "group_rule_pending",
        "group_rule_transit",
        "group_rule_picked",
        "keep_days",
        "auto_refresh_on_open",
        "bg_refresh_enabled",
        "notify_on_pending",
        "notify_on_expired",
        "notify_on_code",
        "notify_on_fee",
        "allow_pull_refresh",
        "wifi_only",
    ]
    setting_value: Medium

    @model_validator(mode="after")
    def check(self):
        if self.setting_key.startswith("group_rule"):
            allowed = ("loc_then_phone", "phone_then_loc", "flat")
            if self.setting_key != "group_rule":
                allowed += ("inherit",)
        elif self.setting_key == "keep_days":
            allowed = ("30", "90", "180")
        else:
            allowed = ("true", "false", "0", "1")
        if self.setting_value not in allowed:
            raise ValueError("设置参数超出范围")
        return self


class Log(Input):
    account_client_id: Id
    channel: Channel
    trigger_type: Literal["open", "pull", "menu", "bg", "manual"] = "manual"
    result_status: Literal["ok", "fail"]
    fail_reason: Literal[
        "",
        "cookie_expired",
        "timeout",
        "captcha",
        "network",
        "parse",
        "unsupported",
        "verification",
        "login_required",
        "rate_limit",
    ] = ""
    fail_message: Long = ""
    package_count: int = Field(default=0, ge=0, le=1000000)
    duration_ms: int = Field(default=0, ge=0, le=86400000)
    client_log_id: Id | None = None


class Changes(Input):
    channel_accounts: list[Account] = Field(default_factory=list, max_length=100)
    packages: list[Package] = Field(default_factory=list, max_length=1000)
    pickup_records: list[Pickup] = Field(default_factory=list, max_length=1000)
    phone_profiles: list[Phone] = Field(default_factory=list, max_length=1000)
    user_settings: list[Setting] = Field(default_factory=list, max_length=50)
    sync_logs: list[Log] = Field(default_factory=list, max_length=200)


class Push(Input):
    batch_id: Id | None = None
    changes: Changes


class Pull(Input):
    cursor: str | None = Field(default=None, max_length=64)
    limit: int = Field(default=500, ge=1, le=1000)


class Accounts(Input):
    accounts: list[Account] = Field(min_length=1, max_length=100)


class Records(Input):
    records: list[Pickup] = Field(min_length=1, max_length=1000)


class Logs(Input):
    logs: list[Log] = Field(min_length=1, max_length=200)


class Clear(Input):
    confirm: StrictBool
    # Offline clients may send a cutoff so a delayed retry cannot erase new pickups.
    through: datetime | None = None
