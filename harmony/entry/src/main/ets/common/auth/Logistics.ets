import { http } from '@kit.NetworkKit'
import { LogisticsFields as Fields } from '../data/LogisticsFields'
import { BusinessError } from '@kit.BasicServicesKit'
import { Rules, safe, Problem, Shipment, stamp } from '../data/Rules'

function textOf(obj: Object | undefined): string {
  return typeof obj === 'string' || typeof obj === 'number' ? String(obj).trim().slice(0, 500) : ''
}
function find(obj: Record<string, Object>, names: string[]): string {
  for (let i = 0; i < names.length; i++) {
    const value = textOf(obj[names[i]])
    if (value) { return value }
  }
  return ''
}
function canonical(obj: Record<string, Object>): Record<string, Object> {
  const out: Record<string, Object> = {}
  Object.keys(obj).forEach((k: string) => {
    const key = k.toLowerCase().replace(/_/g, '')
    if (key && key !== 'constructor' && key !== 'prototype') { out[key] = obj[k] }
  })
  return out
}
function latest(events: string[]): string[] {
  const list = Array.from(new Set<string>(events))
  if (list.every((line: string) => /^\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d/.test(line))) {
    list.sort((a: string, b: string) => b.slice(0, 19).replace('T', ' ').localeCompare(a.slice(0, 19).replace('T', ' ')))
  }
  return list.slice(0, 100)
}
function tracesOf(obj: Record<string, Object>): string[] {
  for (let i = 0; i < Fields.traceKeys.length; i++) {
    let values = obj[Fields.traceKeys[i]]
    if (!values || typeof values !== 'object') { continue }
    if (!Array.isArray(values)) { values = canonical(values as Record<string, Object>)['transitstepinfo'] }
    if (!Array.isArray(values)) { continue }
    const out: string[] = []
    const array = values as Object[]
    for (let j = 0; j < Math.min(100, array.length); j++) {
      const v = array[j]
      let desc = textOf(v)
      if (!desc && v && typeof v === 'object') {
        const t = canonical(v as Record<string, Object>)
        desc = find(t, Fields.traceText)
        if (desc) { desc = (find(t, Fields.traceTime) + ' ' + desc).trim() }
      }
      if (desc) { out.push(safe(desc, 500)) }
    }
    if (out.length) { return latest(out) }
  }
  const detail = find(obj, ['operemark', 'opetitle'])
  return detail ? [(textOf(obj['opetime']) + ' ' + detail).trim()] : []
}

function shipment(raw: Record<string, Object>): Shipment | undefined {
  const obj = canonical(raw)
  const sections: Record<string, Object>[] = [obj]
  Fields.parts.forEach((key: string) => {
    if (obj[key] && typeof obj[key] === 'object' && !Array.isArray(obj[key])) {
      sections.push(canonical(obj[key] as Record<string, Object>))
    }
  })
  const ids = new Set<string>()
  sections.forEach((part: Record<string, Object>) => {
    Fields.tracking.forEach((key: string) => {
      const no = textOf(part[key]).replace(/\s/g, '').toUpperCase()
      if (/^[A-Z0-9][0-9A-Z_-]{5,63}$/.test(no) && /[0-9]/.test(no)) { ids.add(no) }
    })
  })
  if (ids.size !== 1) { return undefined }
  sections.slice(1).forEach((section: Record<string, Object>) => {
    Object.keys(section).forEach((k: string) => { if (!obj[k]) { obj[k] = section[k] } })
  })
  const s = new Shipment()
  s.tracking = Array.from(ids)[0]
  s.status = find(obj, Fields.status)
  s.code = find(obj, Fields.code)
  s.courier = find(obj, Fields.courier)
  s.title = find(obj, Fields.title)
  s.shop = find(obj, Fields.shop)
  s.location = find(obj, Fields.location)
  s.address = find(obj, Fields.address)
  s.phone = find(obj, Fields.phone)
  s.eta = find(obj, Fields.eta)
  s.pickedAt = find(obj, Fields.pickedAt)
  s.traces = tracesOf(obj)
  if (/^\d*$/.test(s.status) && !s.traces.length && !s.code) { return undefined }
  return Logistics.normalize(s)
}

export class Logistics {
  private seen: Map<string, Shipment> = new Map<string, Shipment>()
  private rows: Shipment[] = []
  private visited: number = 0

  static normalize(source: Shipment): Shipment {
    const s = new Shipment()
    s.tracking = Rules.tracking(textOf(source.tracking))
    s.status = textOf(source.status)
    s.courier = textOf(source.courier)
    s.code = textOf(source.code)
    s.title = textOf(source.title)
    s.shop = textOf(source.shop)
    s.location = textOf(source.location)
    s.address = textOf(source.address)
    s.phone = Rules.infer(textOf(source.phone))
    s.eta = textOf(source.eta)
    s.pickedAt = textOf(source.pickedAt)
    if (Array.isArray(source.traces)) {
      s.traces = source.traces.slice(0, 100).map((v: string) => safe(textOf(v), 500))
    }
    if (/^\d{10}(\d{3})?$/.test(s.pickedAt)) {
      s.pickedAt = stamp(Number(s.pickedAt) * (s.pickedAt.length === 10 ? 1000 : 1))
    } else if (/^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$/.test(s.pickedAt)) {
      s.pickedAt = s.pickedAt.replace(' ', 'T') + '+08:00'
    }
    return s
  }
  private visit(node: Object, depth: number): void {
    if (!node || typeof node !== 'object' || depth > 15 || ++this.visited > 10000 || this.rows.length >= 200) { return }
    if (Array.isArray(node)) {
      const list = node as Object[]
      for (let i = 0; i < list.length && this.visited <= 10000; i++) { this.visit(list[i], depth + 1) }
      return
    }
    const obj = node as Record<string, Object>
    const row = shipment(obj)
    if (row) {
      const old = this.seen.get(row.tracking)
      if (!old) {
        this.seen.set(row.tracking, row)
        this.rows.push(row)
      } else {
        old.status = old.status || row.status
        old.code = old.code || row.code
        old.courier = old.courier || row.courier
        old.title = old.title || row.title
        old.shop = old.shop || row.shop
        old.location = old.location || row.location
        old.address = old.address || row.address
        old.phone = old.phone || row.phone
        old.eta = old.eta || row.eta
        old.pickedAt = old.pickedAt || row.pickedAt
        old.traces = latest(old.traces.concat(row.traces))
      }
    }
    Object.keys(obj).forEach((k: string) => {
      if (obj[k] && typeof obj[k] === 'object') { this.visit(obj[k], depth + 1) }
    })
  }
  private parse(text: string): void {
    try { this.visit(JSON.parse(text) as Object, 0) } catch (_) { return }
  }
  static extract(text: string): Shipment[] {
    const parser = new Logistics()
    if (text.trim().startsWith('<')) {
      const tags = /<script[^>]*(?:application\/json|__NEXT_DATA__)[^>]*>([\s\S]*?)<\/script>/gi
      for (let i = 0; i < 30; i++) {
        const match = tags.exec(text)
        if (!match) { break }
        parser.parse(match[1])
      }
    } else { parser.parse(text) }
    return parser.rows
  }
  static async fetch(target: string, cookie: string, end: number): Promise<Shipment[]> {
    const headers: Record<string, string> = { 'Cookie': cookie, 'Accept': 'application/json, text/html' }
    const client = http.createHttp()
    let response: http.HttpResponse
    let timedOut = false
    const timer = setTimeout(() => {
      timedOut = true
      try { client.destroy() } catch (_) {}
    }, Math.max(1, Math.min(6000, end - Date.now())))
    try {
      response = await client.request(target, {
        method: http.RequestMethod.GET, header: headers, usingCache: false, maxRedirects: 0, maxLimit: 3000000,
        readTimeout: 6000, connectTimeout: 6000, expectDataType: http.HttpDataType.STRING
      })
    } catch (err) {
      const code = (err as BusinessError).code
      if (code === 2300047) { return [] }
      if (timedOut || code === 2300028) { throw new Problem('网络超时，请单独重试', 'timeout') }
      throw new Problem('无法连接官方页面，请检查网络', 'network')
    } finally {
      clearTimeout(timer)
      if (!timedOut) { client.destroy() }
    }
    if (response.responseCode === 401) { throw new Problem('登录已失效，请重新登录', 'cookie_expired') }
    if (response.responseCode === 403) { throw new Problem('请在官方网页完成安全验证', 'captcha') }
    if (response.responseCode === 429) { throw new Problem('平台访问过于频繁，请稍后重试', 'rate_limit') }
    if (response.responseCode !== 200) { return [] }
    const text = response.result as string
    if (/FAIL_SYS_SESSION_EXPIRED/.test(text)) { throw new Problem('登录已失效，请重新登录', 'cookie_expired') }
    if (/FAIL_SYS_USER_VALIDATE|请完成安全验证/.test(text)) { throw new Problem('请在官方网页完成安全验证', 'captcha') }
    return Logistics.extract(text)
  }
}
