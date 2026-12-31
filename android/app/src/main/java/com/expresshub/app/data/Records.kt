// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
package com.expresshub.app.data

import kotlinx.serialization.Serializable

@Serializable
data class Account(
    val client_account_id: String = "",
    val channel: String = "",
    val remark_name: String = "主号",
    val platform_uid: String = "",
    val masked_nick: String = "",
    val phone_tail: String = "",
    val bind_method: String = "web_auto",
    val status: String = "bound",
    val last_sync_at: String? = null,
    val deleted: Int = 0,
    val updated_at: String? = null,
)

@Serializable
data class Parcel(
    val client_pkg_id: String = "",
    val tracking_no: String = "",
    val title: String = "",
    val location_name: String = "",
    val phone_tail: String = "",
    val pickup_code: String = "",
    val deleted: Int = 0,
    val channel: String = "manual",
    val account_client_id: String = "manual",
    val source_type: String = "manual",
    val courier: String = "",
    val shop: String = "",
    val status_category: String = "transit",
    val status_label: String = "",
    val location_addr: String = "",
    val code_source: String = "none",
    val raw_status: String = "",
    val latest_trace: String = "",
    val eta_text: String = "",
    val is_baseline: Int = 0,
    val updated_at: String? = null,
)

@Serializable
data class Pickup(
    val client_pkg_id: String = "",
    val tracking_no: String = "",
    val title: String = "",
    val location_name: String = "",
    val phone_tail: String = "",
    val pickup_code: String = "",
    val deleted: Int = 0,
    val channel: String = "",
    val account_remark: String = "",
    val picked_at: String = "",
    val picked_source: String = "manual",
    val time_source: String = "device",
    val updated_at: String? = null,
)

@Serializable
data class PhoneProfile(
    val phone_tail: String = "",
    val remark: String = "",
    val source: String = "auto",
    val hidden: Int = 0,
    val updated_at: String? = null,
)

@Serializable
data class Preference(
    val setting_key: String = "",
    val setting_value: String = "",
    val updated_at: String? = null,
)

@Serializable
data class RunLog(
    val client_log_id: String = "",
    val account_client_id: String = "",
    val channel: String = "",
    val trigger_type: String = "manual",
    val result_status: String = "ok",
    val fail_reason: String = "",
    val fail_message: String = "",
    val package_count: Int = 0,
    val duration_ms: Int = 0,
)
