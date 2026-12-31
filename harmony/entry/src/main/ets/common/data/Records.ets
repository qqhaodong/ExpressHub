// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
export class Account {
  client_account_id: string = ""
  channel: string = ""
  remark_name: string = "主号"
  platform_uid: string = ""
  masked_nick: string = ""
  phone_tail: string = ""
  bind_method: string = "web_auto"
  status: string = "bound"
  last_sync_at: string | null = null
  deleted: number = 0
  updated_at: string | null = null

  static clean(row: Account): Account {
    const result = new Account()
    result.client_account_id = row.client_account_id ?? ""
    result.channel = row.channel ?? ""
    result.remark_name = row.remark_name ?? "主号"
    result.platform_uid = row.platform_uid ?? ""
    result.masked_nick = row.masked_nick ?? ""
    result.phone_tail = row.phone_tail ?? ""
    result.bind_method = row.bind_method ?? "web_auto"
    result.status = row.status ?? "bound"
    result.last_sync_at = row.last_sync_at ?? null
    result.deleted = row.deleted ?? 0
    result.updated_at = row.updated_at ?? null
    return result
  }
}

export class Parcel {
  client_pkg_id: string = ""
  tracking_no: string = ""
  title: string = ""
  location_name: string = ""
  phone_tail: string = ""
  pickup_code: string = ""
  deleted: number = 0
  channel: string = "manual"
  account_client_id: string = "manual"
  source_type: string = "manual"
  courier: string = ""
  shop: string = ""
  status_category: string = "transit"
  status_label: string = ""
  location_addr: string = ""
  code_source: string = "none"
  raw_status: string = ""
  latest_trace: string = ""
  eta_text: string = ""
  is_baseline: number = 0
  updated_at: string | null = null

  static clean(row: Parcel): Parcel {
    const result = new Parcel()
    result.client_pkg_id = row.client_pkg_id ?? ""
    result.tracking_no = row.tracking_no ?? ""
    result.title = row.title ?? ""
    result.location_name = row.location_name ?? ""
    result.phone_tail = row.phone_tail ?? ""
    result.pickup_code = row.pickup_code ?? ""
    result.deleted = row.deleted ?? 0
    result.channel = row.channel ?? "manual"
    result.account_client_id = row.account_client_id ?? "manual"
    result.source_type = row.source_type ?? "manual"
    result.courier = row.courier ?? ""
    result.shop = row.shop ?? ""
    result.status_category = row.status_category ?? "transit"
    result.status_label = row.status_label ?? ""
    result.location_addr = row.location_addr ?? ""
    result.code_source = row.code_source ?? "none"
    result.raw_status = row.raw_status ?? ""
    result.latest_trace = row.latest_trace ?? ""
    result.eta_text = row.eta_text ?? ""
    result.is_baseline = row.is_baseline ?? 0
    result.updated_at = row.updated_at ?? null
    return result
  }
}

export class Pickup {
  client_pkg_id: string = ""
  tracking_no: string = ""
  title: string = ""
  location_name: string = ""
  phone_tail: string = ""
  pickup_code: string = ""
  deleted: number = 0
  channel: string = ""
  account_remark: string = ""
  picked_at: string = ""
  picked_source: string = "manual"
  time_source: string = "device"
  updated_at: string | null = null

  static clean(row: Pickup): Pickup {
    const result = new Pickup()
    result.client_pkg_id = row.client_pkg_id ?? ""
    result.tracking_no = row.tracking_no ?? ""
    result.title = row.title ?? ""
    result.location_name = row.location_name ?? ""
    result.phone_tail = row.phone_tail ?? ""
    result.pickup_code = row.pickup_code ?? ""
    result.deleted = row.deleted ?? 0
    result.channel = row.channel ?? ""
    result.account_remark = row.account_remark ?? ""
    result.picked_at = row.picked_at ?? ""
    result.picked_source = row.picked_source ?? "manual"
    result.time_source = row.time_source ?? "device"
    result.updated_at = row.updated_at ?? null
    return result
  }
}

export class PhoneProfile {
  phone_tail: string = ""
  remark: string = ""
  source: string = "auto"
  hidden: number = 0
  updated_at: string | null = null

  static clean(row: PhoneProfile): PhoneProfile {
    const result = new PhoneProfile()
    result.phone_tail = row.phone_tail ?? ""
    result.remark = row.remark ?? ""
    result.source = row.source ?? "auto"
    result.hidden = row.hidden ?? 0
    result.updated_at = row.updated_at ?? null
    return result
  }
}

export class Preference {
  setting_key: string = ""
  setting_value: string = ""
  updated_at: string | null = null

  static clean(row: Preference): Preference {
    const result = new Preference()
    result.setting_key = row.setting_key ?? ""
    result.setting_value = row.setting_value ?? ""
    result.updated_at = row.updated_at ?? null
    return result
  }
}

export class RunLog {
  client_log_id: string = ""
  account_client_id: string = ""
  channel: string = ""
  trigger_type: string = "manual"
  result_status: string = "ok"
  fail_reason: string = ""
  fail_message: string = ""
  package_count: number = 0
  duration_ms: number = 0

  static clean(row: RunLog): RunLog {
    const result = new RunLog()
    result.client_log_id = row.client_log_id ?? ""
    result.account_client_id = row.account_client_id ?? ""
    result.channel = row.channel ?? ""
    result.trigger_type = row.trigger_type ?? "manual"
    result.result_status = row.result_status ?? "ok"
    result.fail_reason = row.fail_reason ?? ""
    result.fail_message = row.fail_message ?? ""
    result.package_count = row.package_count ?? 0
    result.duration_ms = row.duration_ms ?? 0
    return result
  }
}
