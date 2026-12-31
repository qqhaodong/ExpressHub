import { url } from '@kit.ArkTS'
import { common } from '@kit.AbilityKit'
import { webview } from '@kit.ArkWeb'
import { check, decode, digest, Problem } from '../data/Rules'

export interface Site {
  orders: string
  alternative: string
  home: string
  domains: string[]
  identity: string[]
  scheme: string
}
export interface Session {
  target: string
  cookies: StoredCookie[]
}

export class StoredCookie {
  name: string = ''
  value: string = ''
  domain: string = ''
  path: string = '/'
  httpOnly: boolean = true
  expires: number = 0
}
export function sites(ctx: common.Context): Record<string, Site> {
  try {
    return JSON.parse(decode(ctx.resourceManager.getRawFileContentSync('channels.json'))) as Record<string, Site>
  } catch (_) { throw new Problem('渠道配置无法读取，请重新安装应用') }
}
// Authorization can visit the payment identity provider. Order reads and persisted sessions cannot.
function trustedOrigin(site: Site, value: string, forOrders: boolean): boolean {
  try {
    const u = url.URL.parseURL(value)
    const host = u.hostname.toLowerCase()
    if (forOrders && (host === 'alipay.com' || host.endsWith('.alipay.com'))) { return false }
    return u.protocol === 'https:' && (!u.port || u.port === '443') && !u.username && !u.password &&
      site.domains.some((d: string) => d === host || host.endsWith('.' + d))
  } catch (_) { return false }
}
export function allowed(site: Site, value: string): boolean {
  return trustedOrigin(site, value, false)
}
export function readable(site: Site, value: string): boolean {
  return trustedOrigin(site, value, true)
}
function valid(site: Site, item: StoredCookie): boolean {
  const host = item.domain.replace(/^\./, '')
  return /^[a-z0-9.-]+$/i.test(host) && readable(site, 'https://' + host) &&
    !!item.name && !/[\s=;\r\n]/.test(item.name) && !/[;\r\n]/.test(item.value) && /^\/[^;\r\n]*$/.test(item.path) &&
    (!item.expires || item.expires > Date.now())
}
export function target(site: Site, value: string): string {
  if (!readable(site, value)) { return site.orders }
  try {
    const current = url.URL.parseURL(value)
    if (!current.search && /logistic|express|waybill|track|delivery|shipment|order.*(list|detail)|item[.]action/i.test(current.pathname)
      && !/login|passport|captcha|payment|verify|delete|remove|confirm|cancel|submit|receive|order.*sign|modify|create|update|refund/i.test(current.pathname)) {
      return current.origin + current.pathname
    }
    return [site.orders, site.alternative].find((s: string) => url.URL.parseURL(s).host === current.host) ?? site.orders
  } catch (e) { return site.orders }
}
export function identity(site: Site, channel: string, cookies: StoredCookie[]): string {
  for (let i = 0; i < site.identity.length; i++) {
    const name = site.identity[i].toLowerCase()
    const item = cookies.find((c: StoredCookie) => valid(site, c) && c.name.toLowerCase() === name)
    if (!item || ['', '0', 'null'].includes(item.value) || item.value.length > 512) { continue }
    let value = item.value
    try { value = decodeURIComponent(item.value.replace(/\+/g, ' ')) }
    catch (_) { value = item.value }
    return digest(channel + '|' + value)
  }
  throw new Problem('未能确认平台身份，请在官方订单页完成登录', 'verification')
}
export function header(site: Site, session: Session): string {
  check(readable(site, session.target), '仅允许读取本渠道官方订单页')
  let value = ''
  try {
    const u = url.URL.parseURL(session.target)
    value = session.cookies.filter((c: StoredCookie) => {
      const host = c.domain.replace(/^\./, '')
      const path = c.path.endsWith('/') ? c.path : c.path + '/'
      return valid(site, c) && (host === u.hostname || (c.domain.startsWith('.') && u.hostname.endsWith(c.domain))) &&
        (u.pathname === c.path || u.pathname.startsWith(path))
    }).sort((a: StoredCookie, b: StoredCookie) => b.path.length - a.path.length)
      .map((c: StoredCookie) => c.name + '=' + c.value).join('; ')
  } catch (e) { throw new Problem('官方地址或会话格式无效，请重新登录', 'verification') }
  if (!value) { throw new Problem('登录已过期，请重新登录', 'cookie_expired') }
  return value
}
export function manualSession(site: Site, value: string): Session {
  check(!/[\r\n]/.test(value), '请粘贴单行 Cookie 请求头的值')
  const cookies: StoredCookie[] = []
  value.split(';').forEach((s: string) => {
    const pos = s.indexOf('=')
    if (pos < 1) { return }
    const c = new StoredCookie()
    c.name = s.slice(0, pos).trim()
    c.value = s.slice(pos + 1).trim()
    c.domain = url.URL.parseURL(site.orders).hostname
    if (valid(site, c) && !['domain', 'path', 'expires', 'secure', 'httponly', 'samesite', 'max-age'].includes(c.name.toLowerCase())) {
      cookies.push(c)
    }
  })
  check(cookies.length > 0, '请粘贴有效 Cookie 请求头的值')
  return { target: site.orders, cookies: cookies }
}
export function cookieSnapshot(site: Site, cookies: webview.WebHttpCookie[]): StoredCookie[] {
  const out: StoredCookie[] = []
  cookies.forEach((c: webview.WebHttpCookie) => {
    const item = new StoredCookie()
    item.domain = c.domain.toLowerCase()
    item.path = c.path || '/'
    item.name = c.name
    item.value = c.value
    item.httpOnly = c.isHttpOnly
    const t = Date.parse(c.expiresDate)
    item.expires = !c.isSessionCookie && Number.isFinite(t) ? t : 0
    if (valid(site, item)) { out.push(item) }
  })
  return out
}
export function restore(site: Site, session: Session): void {
  session.cookies.forEach((c: StoredCookie) => {
    if (!valid(site, c)) { return }
    const domain = c.domain.startsWith('.') ? '; Domain=' + c.domain : ''
    webview.WebCookieManager.configCookieSync('https://' + c.domain.replace(/^\./, '') + c.path,
      c.name + '=' + c.value + '; Path=' + c.path + domain + '; Secure' + (c.httpOnly ? '; HttpOnly' : ''), true, true)
  })
}
