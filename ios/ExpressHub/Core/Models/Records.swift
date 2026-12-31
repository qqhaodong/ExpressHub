// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
import Foundation

struct Account: Codable, Equatable, Sendable {
    var client_account_id: String = ""
    var channel: String = ""
    var remark_name: String = "主号"
    var platform_uid: String = ""
    var masked_nick: String = ""
    var phone_tail: String = ""
    var bind_method: String = "web_auto"
    var status: String = "bound"
    var last_sync_at: String?
    var deleted: Int = 0
    var updated_at: String?
}

struct Parcel: Codable, Equatable, Sendable {
    var client_pkg_id: String = ""
    var tracking_no: String = ""
    var title: String = ""
    var location_name: String = ""
    var phone_tail: String = ""
    var pickup_code: String = ""
    var deleted: Int = 0
    var channel: String = "manual"
    var account_client_id: String = "manual"
    var source_type: String = "manual"
    var courier: String = ""
    var shop: String = ""
    var status_category: String = "transit"
    var status_label: String = ""
    var location_addr: String = ""
    var code_source: String = "none"
    var raw_status: String = ""
    var latest_trace: String = ""
    var eta_text: String = ""
    var is_baseline: Int = 0
    var updated_at: String?
}

struct Pickup: Codable, Equatable, Sendable {
    var client_pkg_id: String = ""
    var tracking_no: String = ""
    var title: String = ""
    var location_name: String = ""
    var phone_tail: String = ""
    var pickup_code: String = ""
    var deleted: Int = 0
    var channel: String = ""
    var account_remark: String = ""
    var picked_at: String = ""
    var picked_source: String = "manual"
    var time_source: String = "device"
    var updated_at: String?
}

struct PhoneProfile: Codable, Equatable, Sendable {
    var phone_tail: String = ""
    var remark: String = ""
    var source: String = "auto"
    var hidden: Int = 0
    var updated_at: String?
}

struct Preference: Codable, Equatable, Sendable {
    var setting_key: String = ""
    var setting_value: String = ""
    var updated_at: String?
}

struct RunLog: Codable, Equatable, Sendable {
    var client_log_id: String = ""
    var account_client_id: String = ""
    var channel: String = ""
    var trigger_type: String = "manual"
    var result_status: String = "ok"
    var fail_reason: String = ""
    var fail_message: String = ""
    var package_count: Int = 0
    var duration_ms: Int = 0
}
