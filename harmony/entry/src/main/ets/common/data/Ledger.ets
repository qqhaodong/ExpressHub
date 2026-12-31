import { Account, Parcel, Pickup, PhoneProfile, Preference, RunLog } from './Records'
import { ChannelRead, check, digest, epoch, Manual, modes, names, platforms, Problem, Rules, safe, Shipment, stamp, Tail, uuid, validated } from './Rules'

export const CLEAR = 'picked_cleared_at'
export const ACCOUNTS = 'channel_accounts'
export const PARCELS = 'packages'
export const PICKUPS = 'pickup_records'
export const PHONES = 'phone_profiles'
export const SETTINGS = 'user_settings'
export const LOGS = 'sync_logs'
export class Row {
  table: string
  id: string
  body: string
  rev: string
  constructor(table: string, id: string, body: string, rev: string = '') {
    this.table = table
    this.id = id
    this.body = body
    this.rev = rev
  }
  key(): string { return this.table + '/' + this.id }
}
export class Failure {
  reason: string
  detail: string
  whenAt: string = stamp()
  constructor(reason: string, detail: string) {
    this.reason = reason
    this.detail = detail
  }
  static login(f: Failure | undefined): boolean {
    return !!f && ['cookie_expired', 'login_required', 'captcha', 'verification', 'parse', 'unsupported'].includes(f.reason)
  }
}
export class ImportResult {
  count: number = 0
  dropped: number = 0
  notices: string[] = []
}

/** Each transaction edits a fresh view. Only its touched keys are persisted together. */
export class Ledger {
  rows: Map<string, Row> = new Map()
  touched: Set<string> = new Set()
  accounts: Map<string, Account> = new Map()
  parcels: Map<string, Parcel> = new Map()
  pickups: Map<string, Pickup> = new Map()
  phones: Map<string, PhoneProfile> = new Map()
  settings: Map<string, Preference> = new Map()
  logs: Map<string, RunLog> = new Map()
  local: Map<string, string> = new Map()

  load(row: Row): void {
    this.rows.set(row.key(), row)
    switch (row.table) {
      case ACCOUNTS: this.accounts.set(row.id, Account.clean(JSON.parse(row.body) as Account)); break
      case PARCELS: this.parcels.set(row.id, Parcel.clean(JSON.parse(row.body) as Parcel)); break
      case PICKUPS: this.pickups.set(row.id, Pickup.clean(JSON.parse(row.body) as Pickup)); break
      case PHONES: this.phones.set(row.id, PhoneProfile.clean(JSON.parse(row.body) as PhoneProfile)); break
      case SETTINGS: this.settings.set(row.id, Preference.clean(JSON.parse(row.body) as Preference)); break
      case LOGS: this.logs.set(row.id, RunLog.clean(JSON.parse(row.body) as RunLog)); break
      case 'local': this.local.set(row.id, row.body); break
      default: throw new Problem('本机记录版本不受支持')
    }
  }
  save(table: string, id: string, body: string, dirty: boolean = true): void {
    const row = new Row(table, id, body, dirty ? uuid() : '')
    this.load(row)
    this.touched.add(row.key())
  }
  remove(table: string, id: string): void {
    const key = table + '/' + id
    this.rows.delete(key)
    this.touched.add(key)
    switch (table) {
      case ACCOUNTS: this.accounts.delete(id); break
      case PARCELS: this.parcels.delete(id); break
      case PICKUPS: this.pickups.delete(id); break
      case PHONES: this.phones.delete(id); break
      case SETTINGS: this.settings.delete(id); break
      case LOGS: this.logs.delete(id); break
      case 'local': this.local.delete(id); break
    }
  }
  put(id: string, value?: string): void {
    if (value === undefined) { this.remove('local', id) }
    else { this.save('local', id, value, false) }
  }
  dirty(table: string, id: string): boolean { return !!this.rows.get(table + '/' + id)?.rev }
  get queued(): number {
    let n = this.local.has('clear') ? 1 : 0
    this.rows.forEach((row: Row) => { if (row.rev) { n++ } })
    return n
  }
  get waitingForSlot(): Account[] {
    return Array.from(this.accounts.values()).filter((a: Account) => platforms.includes(a.channel) && !a.deleted && this.local.has('quota/' + a.client_account_id))
  }
  get active(): Account[] {
    return Array.from(this.accounts.values()).filter((a: Account) => platforms.includes(a.channel) && !a.deleted && !this.local.has('quota/' + a.client_account_id))
      .sort((a: Account, b: Account) => a.client_account_id.localeCompare(b.client_account_id))
  }
  tails(hidden: boolean = false): PhoneProfile[] {
    return Array.from(this.phones.values()).filter((p: PhoneProfile) => Boolean(p.hidden) === hidden)
      .sort((a: PhoneProfile, b: PhoneProfile) => a.phone_tail.localeCompare(b.phone_tail))
  }
  pref(key: string, fallback: string = ''): string { return this.settings.get(key)?.setting_value ?? fallback }
  on(key: string, fallback: boolean = true): boolean { return ['true', '1'].includes(this.pref(key, String(fallback))) }
  mode(tab: string): string {
    const override = this.pref('group_rule_' + tab)
    return modes.includes(override) ? override : this.pref('group_rule', modes[0])
  }
  setPref(key: string, value: string): void {
    const v = new Preference()
    v.setting_key = key
    v.setting_value = value
    v.updated_at = stamp()
    this.save(SETTINGS, key, JSON.stringify(v), key !== CLEAR)
  }
  get cutoff(): number {
    return Math.max(epoch(this.pref(CLEAR)), Date.now() - Number(this.pref('keep_days', '90')) * 86400000)
  }
  archived(id: string): Pickup | undefined {
    const record = this.pickups.get(id)
    return record && !record.deleted && epoch(record.picked_at) > this.cutoff ? record : undefined
  }
  visible(): Parcel[] {
    const records = new Map<string, Parcel>()
    const through = this.cutoff
    this.parcels.forEach((p: Parcel, id: string) => {
      if (!p.deleted && p.status_category !== 'picked') { records.set(id, p) }
    })
    this.pickups.forEach((r: Pickup, id: string) => {
      const old = this.parcels.get(id)
      if (r.deleted || old?.deleted || epoch(r.picked_at) <= through) { return }
      const p = old ? Parcel.clean(old) : new Parcel()
      if (!old) {
        p.client_pkg_id = id
        p.tracking_no = r.tracking_no
        p.title = r.title
        p.location_name = r.location_name
        p.phone_tail = r.phone_tail
        p.pickup_code = r.pickup_code
        p.channel = r.channel || 'manual'
        p.source_type = p.channel === 'manual' ? 'manual' : 'channel'
        p.courier = Rules.company(r.tracking_no)
      }
      p.status_category = 'picked'
      p.status_label = '已取件'
      p.updated_at = r.picked_at
      records.set(id, p)
    })
    return Array.from(records.values()).sort((a: Parcel, b: Parcel) =>
      epoch(b.updated_at) - epoch(a.updated_at) || a.client_pkg_id.localeCompare(b.client_pkg_id))
  }
  owner(p: Parcel): string {
    if (p.source_type === 'manual') { return this.local.has('screenshot/' + p.client_pkg_id) ? '截图导入' : '手动添加' }
    return this.archived(p.client_pkg_id)?.account_remark || this.accounts.get(p.account_client_id)?.remark_name || '已解绑'
  }
  parcel(id: string): Parcel {
    const p = this.parcels.get(id)
    if (!p || p.deleted) { throw new Problem('包裹不存在或已删除') }
    return Parcel.clean(p)
  }
  account(id: string): Account {
    const a = this.accounts.get(id)
    if (!a || a.deleted) { throw new Problem('该账号已解绑') }
    return Account.clean(a)
  }
  error(id: string): Failure | undefined {
    const s = this.local.get('error/' + id)
    return s ? JSON.parse(s) as Failure : undefined
  }
  history(id: string): string[] {
    const s = this.local.get('trace/' + id)
    return s ? JSON.parse(s) as string[] : []
  }
  phone(tail: Tail, manual: boolean = false): void {
    if (!tail.digits) { return }
    const current = this.phones.get(tail.digits)
    if (!current || (current.hidden && manual)) {
      const p = current ? PhoneProfile.clean(current) : new PhoneProfile()
      p.phone_tail = tail.digits
      p.source = manual ? 'manual' : 'auto'
      p.hidden = 0
      p.updated_at = stamp()
      this.save(PHONES, tail.digits, JSON.stringify(p))
    }
    if (tail.mask) { this.put('mask/' + tail.digits, tail.mask) }
  }
  editPhone(tail: string, remark: string, hidden: boolean): void {
    const p = this.phones.get(tail)
    if (!p) { throw new Problem('找不到尾号') }
    const next = PhoneProfile.clean(p)
    next.remark = validated(remark, 32, '备注')
    next.hidden = hidden ? 1 : 0
    next.source = 'manual'
    next.updated_at = stamp()
    this.save(PHONES, tail, JSON.stringify(next))
  }
  manual(draft: Manual, edit: string = ''): Parcel {
    if (edit) {
      const old = this.parcel(edit)
      check(old.source_type === 'manual' && old.status_category !== 'picked', '该包裹无法编辑')
    }
    const p = Rules.manual(draft, edit)
    check(!this.visible().some((v: Parcel) => v.client_pkg_id !== edit && v.tracking_no.toUpperCase() === p.tracking_no),
      '这个单号已经存在，请勿重复添加')
    if (!edit && this.parcels.has(p.client_pkg_id)) { p.client_pkg_id = uuid() }
    if (draft.fromImage) { this.put('screenshot/' + p.client_pkg_id, '1') }
    this.phone(Rules.phone(draft.phone), true)
    this.save(PARCELS, p.client_pkg_id, JSON.stringify(p))
    return p
  }
  code(id: string, text: string): void {
    const p = this.parcel(id)
    check(p.status_category !== 'picked', '该包裹已归档')
    p.pickup_code = validated(text, 20, '取件码', true)
    p.code_source = 'manual'
    p.status_category = 'pending'
    p.status_label = '待取件'
    if (p.source_type === 'manual' && p.location_name === '暂无物流位置') { p.location_name = '取件地点待补充' }
    p.updated_at = stamp()
    this.save(PARCELS, id, JSON.stringify(p))
  }
  correct(id: string, value: string): void {
    const tail = Rules.phone(value)
    const p = this.parcel(id)
    check(tail.digits !== '' && p.status_category !== 'picked', '请选择有效尾号')
    this.phone(tail, true)
    if (p.source_type === 'channel') {
      if (!this.local.has('original/' + id) && !this.local.has('fallback/' + id) && p.phone_tail) {
        this.put('original/' + id, p.phone_tail)
      }
      this.put('correct/' + id, this.local.get('original/' + id) === tail.digits ? undefined : tail.digits)
    }
    p.phone_tail = tail.digits
    p.updated_at = stamp()
    this.save(PARCELS, id, JSON.stringify(p))
  }
  archive(p: Parcel, manual: boolean, time: string = ''): void {
    const now = stamp()
    const platform = epoch(time) > 0 && epoch(time) <= Date.now() + 60000
    p.status_category = 'picked'
    p.status_label = '已取件'
    p.updated_at = now
    this.save(PARCELS, p.client_pkg_id, JSON.stringify(p))
    const r = new Pickup()
    r.client_pkg_id = p.client_pkg_id
    r.tracking_no = p.tracking_no
    r.title = p.title
    r.location_name = p.location_name
    r.phone_tail = p.phone_tail
    r.pickup_code = p.pickup_code
    r.channel = p.channel
    r.account_remark = this.owner(p)
    r.picked_at = platform ? stamp(epoch(time)) : now
    r.picked_source = manual ? 'manual' : 'auto'
    r.time_source = platform ? 'platform' : 'device'
    r.updated_at = now
    this.save(PICKUPS, p.client_pkg_id, JSON.stringify(r))
  }
  pick(id: string): void {
    const p = this.parcel(id)
    if (p.status_category !== 'picked') { this.archive(p, true) }
  }
  undo(id: string): void {
    const old = this.archived(id)
    if (!old) { throw new Problem('归档已清理') }
    const p = this.parcel(id)
    const r = Pickup.clean(old)
    r.deleted = 1
    r.updated_at = stamp()
    p.status_category = 'pending'
    p.status_label = '待取件'
    p.updated_at = r.updated_at
    this.save(PICKUPS, id, JSON.stringify(r))
    this.save(PARCELS, id, JSON.stringify(p))
  }
  deleteManual(id: string): void {
    const p = this.parcel(id)
    check(p.source_type === 'manual', '只能删除手动添加的单号')
    p.deleted = 1
    p.updated_at = stamp()
    this.save(PARCELS, id, JSON.stringify(p))
    const old = this.pickups.get(id)
    if (old) {
      const r = Pickup.clean(old)
      r.deleted = 1
      r.updated_at = p.updated_at
      this.save(PICKUPS, id, JSON.stringify(r))
    }
  }
  purge(through: string): void {
    const cutoff = epoch(through)
    this.pickups.forEach((r: Pickup, id: string) => {
      if (epoch(r.picked_at) <= cutoff) { this.remove(PICKUPS, id) }
    })
  }
  clearArchive(): void {
    const now = stamp()
    this.setPref(CLEAR, now)
    this.put('clear', now)
    this.purge(now)
  }
  bind(candidate: Account, updating: boolean): Account {
    check(platforms.includes(candidate.channel), '该平台仅支持手动添加')
    const active = this.active.filter((a: Account) => a.channel === candidate.channel)
    check(!this.waitingForSlot.some((a: Account) => a.channel === candidate.channel && a.platform_uid === candidate.platform_uid),
      '该账号正在等待名额，请先处理渠道页提示')
    const match = active.find((a: Account) => a.platform_uid === candidate.platform_uid)
    check(candidate.platform_uid !== '', '尚未确认平台身份')
    check(!match || updating, '该账号已绑定，可更新原 Cookie 或换号')
    check(!!match || active.length < 3, '每个渠道最多绑定 3 个账号')
    const account = Account.clean(match ?? candidate)
    account.status = 'bound'
    account.updated_at = stamp()
    account.bind_method = candidate.bind_method
    if (candidate.masked_nick) { account.masked_nick = candidate.masked_nick }
    if (candidate.phone_tail) { account.phone_tail = candidate.phone_tail }
    this.save(ACCOUNTS, account.client_account_id, JSON.stringify(account))
    this.put('error/' + account.client_account_id)
    return account
  }
  rename(id: string, remark: string): void {
    const account = this.account(id)
    account.remark_name = validated(remark, 8, '账号备注', true)
    account.updated_at = stamp()
    this.save(ACCOUNTS, id, JSON.stringify(account))
  }
  unbind(id: string): void {
    const account = this.account(id)
    account.deleted = 1
    account.updated_at = stamp()
    this.save(ACCOUNTS, id, JSON.stringify(account))
    this.put('error/' + id)
    this.put('quota/' + id)
  }
  acceptRead(id: string, read: ChannelRead): ImportResult {
    if (read.rows.length) { return this.ingest(id, read.rows) }
    const a = this.account(id)
    a.status = 'bound'
    a.updated_at = stamp()
    this.save(ACCOUNTS, id, JSON.stringify(a))
    this.put('error/' + id)
    this.put('order-note/' + id, read.evidence === 'empty' ? '已核对，当前订单列表为空' : '订单已读，暂未取得运单详情')
    return new ImportResult()
  }
  ingest(id: string, items: Shipment[]): ImportResult {
    check(items.length > 0, '官方页面未提供可识别的物流')
    const a = this.account(id)
    const result = new ImportResult()
    const seen = new Set<string>()
    let recognized = false
    const byNo = new Map<string, Parcel>()
    this.parcels.forEach((p: Parcel) => {
      if (p.account_client_id === id) { byNo.set(p.tracking_no.toUpperCase(), p) }
    })
    for (let i = 0; i < items.length; i++) {
      const item = items[i]
      const no = Rules.tracking(item.tracking)
      if (seen.has(no)) { continue }
      seen.add(no)
      const key = 'c-' + digest(a.channel + '|' + a.platform_uid + '|' + no).slice(0, 60)
      const old = this.parcels.get(key) ?? byNo.get(no)
      if (old?.deleted) { continue }
      const state = Rules.classify(item.status, item.traces.join('\n'), item.code)
      const action = Rules.transition(old?.status_category ?? '', state)
      if (state !== 'ignore') { recognized = true }
      if (action === 'ignore') {
        if (!old && state === 'picked') { result.dropped++ }
        continue
      }
      const p = Rules.imported(a, item, old, old?.client_pkg_id ?? key, state)
      const pid = p.client_pkg_id
      p.phone_tail = this.local.get('correct/' + pid) ?? p.phone_tail
      this.phone(new Tail(p.phone_tail))
      if (item.traces.length) { this.put('trace/' + pid, JSON.stringify(item.traces.slice(0, 100).map((s: string) => safe(s, 500)))) }
      const inferred = Rules.recipient(item)
      if (inferred) { this.put('original/' + pid, inferred) }
      if (inferred || !old) { this.put('fallback/' + pid, !inferred && a.phone_tail ? '1' : undefined) }
      if (action === 'archive') { this.archive(p, false, item.pickedAt) }
      else {
        const previous = old ? Parcel.clean(old) : undefined
        if (previous) { previous.updated_at = p.updated_at }
        if (JSON.stringify(previous) !== JSON.stringify(p)) { this.save(PARCELS, pid, JSON.stringify(p)) }
      }
      if (p.status_category === 'pending') {
        let message = ''
        if (old?.status_category !== 'pending' && this.on('notify_on_pending')) { message = '有新包裹待取件' }
        else if (p.pickup_code && p.pickup_code !== old?.pickup_code && this.on('notify_on_code', false)) { message = '取件码已更新' }
        else if (p.latest_trace.includes('收费') && p.latest_trace !== old?.latest_trace && this.on('notify_on_fee', false)) { message = '请留意包裹保管期限' }
        if (message) { result.notices.push(names[a.channel] + ' · ' + a.remark_name + ' · ' + message) }
      }
      result.count++
    }
    check(recognized, '未识别物流状态，请进入官方物流详情核对')
    a.status = 'bound'
    a.last_sync_at = stamp()
    a.updated_at = a.last_sync_at
    this.save(ACCOUNTS, id, JSON.stringify(a))
    this.put('error/' + id)
    this.put('order-note/' + id)
    return result
  }
  report(id: string, issue: Failure | undefined, count: number, duration: number, trigger: string): void {
    const a = this.account(id)
    if (issue) {
      this.put('order-note/' + id)
      this.put('error/' + id, JSON.stringify(issue))
      if (issue.reason === 'cookie_expired') {
        a.status = 'expired'
        a.updated_at = stamp()
        this.save(ACCOUNTS, id, JSON.stringify(a))
      }
    }
    const run = new RunLog()
    run.client_log_id = uuid()
    run.account_client_id = id
    run.channel = a.channel
    run.trigger_type = trigger
    run.result_status = issue ? 'fail' : 'ok'
    run.fail_reason = issue?.reason ?? ''
    run.fail_message = issue?.detail ?? ''
    run.package_count = count
    run.duration_ms = Math.max(0, Math.min(duration, 86400000))
    this.save(LOGS, run.client_log_id, JSON.stringify(run))
  }
}
