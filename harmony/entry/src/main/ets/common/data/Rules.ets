import { util } from '@kit.ArkTS'
import { cryptoFramework } from '@kit.CryptoArchitectureKit'
import { Account, Parcel, PhoneProfile } from './Records'
import { StatusPatterns } from './StatusPatterns'
import { T } from '../ui/Tokens'

export const platforms: string[] = ['taobao', 'pdd', 'jd']
export const shoppingSources: string[] = ['taobao', 'pdd', 'jd', 'douyin', '1688', 'xiaohongshu', 'tmall',
  'xianyu', 'kuaishou', 'vip', 'dewu', 'weixin', 'suning', 'zhuanzhuan', 'xiaomi', 'huawei', 'meituan', 'other']
export const tabs: string[] = ['pending', 'transit', 'picked']
export const modes: string[] = ['loc_then_phone', 'phone_then_loc', 'flat']
export const names: Record<string, string> = {
  'taobao':'淘宝', 'pdd':'拼多多', 'jd':'京东', 'douyin':'抖音商城', '1688':'1688', 'xiaohongshu':'小红书',
  'tmall':'天猫', 'xianyu':'闲鱼', 'kuaishou':'快手小店', 'vip':'唯品会', 'dewu':'得物', 'weixin':'微信小店',
  'suning':'苏宁易购', 'zhuanzhuan':'转转', 'xiaomi':'小米商城', 'huawei':'华为商城', 'meituan':'美团闪购',
  'other':'其他平台', 'manual':'手动',
  'pending':'待取件', 'transit':'在途', 'picked':'已取件',
  'loc_then_phone':'地点 › 手机号', 'phone_then_loc':'手机号 › 地点', 'flat':'平铺', 'inherit':'跟随全局'
}
export function manualSource(p: Parcel): string {
  return p.source_type === 'manual' ? shoppingSources.find((id: string) => names[id] === p.shop) || '' : ''
}
export function shoppingChannel(p: Parcel): string { return manualSource(p) || p.channel }
export function sourceLogo(p: Parcel): string {
  const key = shoppingChannel(p)
  return platforms.includes(key) || key === 'douyin' || key === '1688' ? key : 'manual'
}
const carriers: Record<string, string> = {
  'SF':'顺丰速运', 'JD':'京东物流', 'VA':'京东物流', 'ZT':'中通快递', 'YT':'圆通速递',
  'YD':'韵达快递', 'ST':'申通快递', 'JT':'极兔速递', 'DB':'德邦快递', 'EMS':'中国邮政 EMS', 'YZ':'中国邮政'
}

export class Problem extends Error {
  reason: string
  status: number
  rejectedAccount: string
  constructor(msg: string, reason: string = 'validation', status: number = 0, rejected: string = '') {
    super(msg)
    this.reason = reason
    this.status = status
    this.rejectedAccount = rejected
  }
}

export function check(ok: boolean, msg: string): void {
  if (!ok) { throw new Problem(msg) }
}

export function encode(text: string): Uint8Array {
  return new util.TextEncoder().encodeInto(text)
}
export function decode(bytes: Uint8Array): string {
  return util.TextDecoder.create('utf-8').decodeToString(bytes)
}
export function digest(text: string): string {
  if (canIUse('SystemCapability.Security.CryptoFramework.MessageDigest')) {
    try {
      const hasher = cryptoFramework.createMd('SHA256')
      hasher.updateSync({ data: encode(text) })
      const bytes = hasher.digestSync().data
      let hex = ''
      for (let i = 0; i < bytes.length; i++) { hex += bytes[i].toString(16).padStart(2, '0') }
      return hex
    } catch (_) { throw new Problem('无法生成本机标识，请稍后重试') }
  }
  throw new Problem('设备缺少安全摘要能力，不能生成账号标识')
}
export function uuid(): string { return util.generateRandomUUID().toLowerCase() }
export function stamp(millis: number = Date.now()): string { return new Date(millis).toISOString() }
export function epoch(s: string | null): number {
  if (!s) { return 0 }
  const n = Date.parse(s)
  return Number.isFinite(n) ? n : 0
}
export function whenText(s: string | null): string {
  const t = epoch(s)
  if (!t) { return '暂无' }
  const d = new Date(t)
  return [d.getMonth() + 1, d.getDate(), d.getHours(), d.getMinutes()].map((n: number) =>
    n.toString().padStart(2, '0')).join(' ').replace(' ', '-').replace(/ (\d\d)$/, ':$1')
}
export function redact(text: string): string {
  return text.replace(/(?<![0-9])1[3-9][0-9]{5}([0-9]{4})(?![0-9])|1[0-9]{2}\*{4}([0-9]{4})/g, '尾号$1$2')
    .replace(/(cookie|authorization)\s*[:：].*|(?:pt_key|sid_tt|sessionid|_m_h5_tk|pddtoken|x-api-key|token|password)\s*=.*|[\w.-]+=[^ ;]+;\s*[\w.-]+=.*/gi, '已隐藏')
    .replace(/\0/g, '').trim()
}
export function safe(s: string, size: number): string {
  return Array.from(redact(s)).slice(0, size).join('')
}
export function validated(text: string, size: number, name: string, required: boolean = false): string {
  const t = text.trim()
  check(!required || t !== '', '请填写' + name)
  check(Array.from(t).length <= size, name + '最多 ' + size + ' 字')
  check(redact(t) === t, '请移除完整手机号或登录凭证')
  return t
}

export class Manual {
  source: string = ''
  fromImage: boolean = false
  tracking: string = ''
  company: string = ''
  title: string = ''
  atStation: boolean = true
  code: string = ''
  location: string = ''
  phone: string = ''
}
export class Shipment {
  tracking: string = ''
  status: string = ''
  code: string = ''
  courier: string = ''
  title: string = ''
  shop: string = ''
  location: string = ''
  address: string = ''
  phone: string = ''
  eta: string = ''
  pickedAt: string = ''
  traces: string[] = []
}
export class Tail {
  digits: string
  mask: string
  constructor(digits: string, mask: string = '') {
    this.digits = digits
    this.mask = mask
  }
}
export class ChannelRead {
  rows: Shipment[]
  evidence: string
  constructor(rows: Shipment[], evidence: string = '') {
    check(rows.length > 0 || evidence === 'orders' || evidence === 'empty', '未能核对官方订单')
    this.rows = rows
    this.evidence = evidence
  }
}

export class Filter {
  channel: string[] = []
  account: string[] = []
  tail: string[] = []
  query: string = ''
  get active(): boolean {
    return this.channel.length + this.account.length + this.tail.length > 0 || this.query.trim() !== ''
  }
  matches(p: Parcel): boolean {
    const term = this.query.trim().toLowerCase()
    return (this.channel.length === 0 || this.channel.includes(shoppingChannel(p)) ||
      (p.source_type === 'manual' && this.channel.includes('manual'))) &&
      (this.account.length === 0 || this.account.includes(p.account_client_id)) &&
      (this.tail.length === 0 || this.tail.includes(p.phone_tail)) &&
      (term === '' || [p.tracking_no, p.title, p.courier, p.pickup_code, p.location_name,
        p.location_addr, p.shop, p.phone_tail, names[shoppingChannel(p)] || ''].some((v: string) => v.toLowerCase().includes(term)))
  }
  copy(): Filter {
    const f = new Filter()
    f.channel = this.channel.slice()
    f.account = this.account.slice()
    f.tail = this.tail.slice()
    f.query = this.query
    return f
  }
}
export class ParcelGroup {
  id: string
  title: string
  items: Parcel[]
  children: ParcelGroup[] = []
  constructor(id: string, title: string, items: Parcel[]) {
    this.id = id
    this.title = title
    this.items = items
  }
  codes(): string {
    return redact(this.items.map((p: Parcel) => p.courier + ' · ' + p.tracking_no.slice(-4) + '  ' +
      (p.phone_tail || '尾号未知') + '  ' + (p.pickup_code || '缺码，请到' + names[shoppingChannel(p)] + '确认')).join('\n'))
  }
}

export class Rules {
  static classify(status: string, trace: string = '', code: string = ''): string {
    if (StatusPatterns.skip.test(status)) { return 'ignore' }
    const top = status + ' ' + trace.split('\n')[0]
    const courier = StatusPatterns.courierPick.test(top)
    if (StatusPatterns.proof.test(top) || (!courier && StatusPatterns.collected.test(top))) { return 'picked' }
    const text = status + ' ' + trace
    if (code.trim() || StatusPatterns.station.test(text) ||
      (top.includes('已入库') && !StatusPatterns.warehouse.test(top))) { return 'pending' }
    if (StatusPatterns.signed.test(top) || StatusPatterns.signedLabel.test(status.trim())) { return 'picked' }
    return courier || StatusPatterns.moving.test(text) || StatusPatterns.warehouse.test(top) ? 'transit' : 'ignore'
  }
  static transition(old: string, category: string): string {
    if (old === 'picked' || category === 'ignore') { return 'ignore' }
    if (category === 'picked') { return old === 'pending' || old === 'transit' ? 'archive' : 'ignore' }
    return old === '' ? 'add' : 'update'
  }
  static company(text: string): string {
    const n = text.replace(/\s/g, '').toUpperCase()
    if (/^[A-Z]{2}\d{9}CN$/.test(n)) { return '中国邮政 EMS' }
    const prefix = Object.keys(carriers).find((k: string) => n.startsWith(k))
    return prefix ? carriers[prefix] : '其他快递'
  }
  static phone(text: string): Tail {
    const n = text.replace(/\s/g, '')
    if (n === '' || /^\d{4}$/.test(n)) { return new Tail(n) }
    check(/^1\d{10}$/.test(n), '请输入 4 位尾号或 11 位手机号')
    return new Tail(n.slice(-4), n.slice(0, 3) + '****' + n.slice(-4))
  }
  static infer(text: string): string {
    if (/^\d{4}$/.test(text)) { return text }
    const match = text.match(/(?<![0-9])(?:1[0-9]{2}(?:\*{4}|[0-9]{4})|尾号[：:为\s]*)([0-9]{4})(?![0-9])/)
    return match ? match[1] : ''
  }
  static traceTail(text: string): string {
    const known = text.match(StatusPatterns.recipient)
    if (known) { return known[1] }
    const parts = text.split(/[，,。;；\n]/)
    for (let i = 0; i < parts.length; i++) {
      if (StatusPatterns.otherContact.test(parts[i])) { continue }
      const number = parts[i].match(StatusPatterns.tailLabel)
      if (number) { return number[1] }
    }
    return ''
  }
  static recipient(s: Shipment): string {
    return Rules.infer(s.phone) || Rules.traceTail(s.traces.join('\n'))
  }
  static tracking(text: string): string {
    const n = text.replace(/\s/g, '').toUpperCase()
    check(n.length >= 6 && n.length <= 64 && !/[=;:\x00-\x1f\x7f]/.test(n), '请输入 6 至 64 位有效单号')
    return n
  }
  static manual(d: Manual, id: string = ''): Parcel {
    const n = Rules.tracking(d.tracking)
    check(!d.source || shoppingSources.includes(d.source), '请选择有效购物渠道')
    if (d.fromImage) {
      check(/^[0-9A-Z_-]{6,40}$/.test(n) && /[0-9]/.test(n) && !/^1[3-9][0-9]{9}$/.test(n), '请核对快递单号，不能使用手机号码')
    }
    const p = new Parcel()
    p.shop = d.source ? names[d.source] : ''
    p.client_pkg_id = id || 'm-' + digest(n).slice(0, 60)
    p.tracking_no = n
    p.pickup_code = d.atStation ? validated(d.code, 20, '取件码', true) : ''
    p.title = validated(d.title, 255, '商品名') || '手动单号 · ' + n.slice(-6)
    p.location_name = validated(d.location, 255, '地点') || (d.atStation ? '取件地点待补充' : '暂无物流位置')
    p.phone_tail = Rules.phone(d.phone).digits
    p.courier = validated(d.company, 32, '快递公司') || Rules.company(n)
    p.status_category = d.atStation ? 'pending' : 'transit'
    p.status_label = d.atStation ? '待取件' : '运输中'
    p.code_source = d.atStation ? 'manual' : 'none'
    p.updated_at = stamp()
    return p
  }
  static imported(a: Account, s: Shipment, old: Parcel | undefined, id: string, category: string): Parcel {
    const n = Rules.tracking(s.tracking)
    const trace = s.traces[0] ?? ''
    const p = new Parcel()
    p.client_pkg_id = id
    p.tracking_no = n
    p.channel = a.channel
    p.account_client_id = a.client_account_id
    p.source_type = 'channel'
    p.phone_tail = Rules.recipient(s) || old?.phone_tail || a.phone_tail
    p.title = safe(s.title, 255) || old?.title || '包裹 · ' + n.slice(-6)
    p.courier = safe(s.courier, 32) || old?.courier || Rules.company(n)
    p.shop = safe(s.shop, 128) || old?.shop || ''
    p.location_name = safe(s.location, 255) || old?.location_name || ''
    p.location_addr = safe(s.address, 255) || old?.location_addr || ''
    const manualCode = old?.code_source === 'manual'
    p.pickup_code = manualCode ? old?.pickup_code ?? '' : safe(s.code, 20) || old?.pickup_code || ''
    p.code_source = manualCode ? 'manual' : p.pickup_code ? 'platform' : 'none'
    p.status_category = p.pickup_code && category === 'transit' ? 'pending' : category
    p.status_label = p.status_category === 'transit' ? (s.status.includes('派送') ? '派送中' :
      s.status.includes('揽') ? '已揽收' : '运输中') : names[p.status_category]
    p.raw_status = safe(s.status, 128)
    p.latest_trace = safe(trace, 500)
    p.eta_text = safe(s.eta, 64)
    p.is_baseline = old?.is_baseline ?? (a.last_sync_at === null ? 1 : 0)
    p.updated_at = stamp()
    return p
  }
  static buckets(rows: Parcel[], phones: Map<string, PhoneProfile>, phone: boolean, prefix: string, first: boolean,
    ids: Map<string, string>): ParcelGroup[] {
    const groups = new Map<string, Parcel[]>()
    rows.forEach((p: Parcel) => {
      const key = phone ? p.phone_tail : (p.location_name || '地点待补充')
      const bucket = groups.get(key) ?? new Array<Parcel>()
      bucket.push(p)
      groups.set(key, bucket)
    })
    const out: ParcelGroup[] = []
    groups.forEach((items: Parcel[], key: string) => {
      const label = phones.get(key)?.remark || '手机'
      const suffix = ids.get(key) ?? digest(key)
      ids.set(key, suffix)
      const group = new ParcelGroup(prefix + '/' + suffix, phone ? (key ? label + ' ' + key : '尾号待确认') : key, items)
      if (first) { group.children = Rules.buckets(items, phones, !phone, group.id, false, ids) }
      out.push(group)
    })
    return out
  }
  static group(rows: Parcel[], mode: string, phones: Map<string, PhoneProfile>): ParcelGroup[] {
    const out: ParcelGroup[] = []
    const manual = rows.filter((p: Parcel) => p.source_type === 'manual')
    const other = rows.filter((p: Parcel) => p.source_type !== 'manual')
    if (manual.length) { out.push(new ParcelGroup('manual', '手动添加的单号', manual)) }
    if (mode === 'flat') {
      if (other.length) { out.push(new ParcelGroup('all', '', other)) }
      return out
    }
    return out.concat(Rules.buckets(other, phones, mode === 'phone_then_loc', mode, true, new Map<string, string>()))
  }
  static pull(raw: number): number { return Math.max(0, Math.min(86, raw * T.motionRefreshDamping)) }
}
