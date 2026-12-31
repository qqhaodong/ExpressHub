import { common } from '@kit.AbilityKit'
import { url } from '@kit.ArkTS'
import { webview } from '@kit.ArkWeb'
import { Account } from '../data/Records'
import { ChannelRead, check, decode, Problem, Shipment } from '../data/Rules'
import { delay } from '../data/Remote'
import { allowed, readable, cookieSnapshot, header, identity, manualSession, restore, Session, Site, target } from './Sites'
import { Logistics } from './Logistics'

const waitForPage: (ms: number) => Promise<void> = delay

interface Snapshot {
  verified: boolean
  rows: Shipment[]
  maskedNick: string
  boundTail: string
}
export interface Confirmed {
  session: Session
  uid: string
  rows: Shipment[]
  method: string
  maskedNick: string
  boundTail: string
}
function textResult(s: string): string {
  if (s.startsWith('"')) {
    try { return JSON.parse(s) as string } catch (_) { return '' }
  }
  return s
}

/** Exactly one incognito Web instance may own the app's ephemeral cookie context. */
@ObservedV2
export class OrderPage {
  @Trace mode: string = ''
  @Trace host: string = ''
  @Trace status: string = ''
  @Trace loading: boolean = false
  @Trace running: boolean = false
  controller: webview.WebviewController = new webview.WebviewController()
  channel: string = ''
  relogin: string = ''
  private site?: Site
  private ctx?: common.Context
  private active: number = 0
  private timeout: number = 0
  private restored?: Session
  private imported: boolean = false
  browsing: boolean = false
  private good: boolean = false
  private error?: Problem

  open(ctx: common.Context, channel: string, site: Site, id: string = '', session?: Session, browse: boolean = false, manual: boolean = false): void {
    check(!this.mode, '另一个账号正在使用官方网页，请稍后再试')
    this.active++
    this.ctx = ctx
    this.channel = channel
    this.site = site
    this.relogin = id
    this.imported = manual
    this.browsing = browse
    this.good = false
    this.error = undefined
    this.host = ''
    this.status = '正在准备独立会话…'
    this.loading = true
    this.running = false
    this.controller = new webview.WebviewController()
    this.restored = session
    this.mode = session && !browse ? 'refresh' : 'login'
  }
  private clean(): void {
    try {
      webview.WebCookieManager.clearAllCookiesSync(true)
      webview.WebStorage.deleteAllData(true)
      this.controller.removeCache(true)
    } catch (e) { throw new Problem('未能清理网页会话，已阻止登录，请关闭页面后重试') }
  }
  attached(): void {
    const site = this.site
    if (!site) { return }
    try {
      this.clean()
      if (this.restored) { restore(site, this.restored) }
      const token = this.active
      setTimeout(() => {
        if (token !== this.active || !this.mode) { return }
        try { this.load(this.restored?.target ?? site.orders) }
        catch (_) { this.fail('无法打开官方订单页，请尝试备用入口') }
      }, 100)
    } catch (_) { this.fail('无法初始化独立网页会话，请关闭后重试') }
  }
  close(): void {
    if (!this.mode) { return }
    this.active++
    clearTimeout(this.timeout)
    try { this.controller.stop() } catch (_) {}
    try { this.clean() } catch (_) { this.status = '会话已关闭，下次登录将重新清理' }
    this.mode = ''
    this.loading = false
    this.running = false
    this.site = undefined
    this.restored = undefined
    this.ctx = undefined
    this.good = false
  }
  reset(value: string = ''): void {
    const site = this.site
    if (!site || this.running) { return }
    try {
      this.controller.stop()
      this.clean()
    } catch (e) { throw new Problem('旧会话未能清理，已阻止切换账号，请关闭页面后重试') }
    this.imported = !!value
    this.restored = undefined
    if (value) { restore(site, manualSession(site, value)) }
    this.load(site.orders)
  }
  go(alt: boolean): void {
    if (this.site) { this.load(alt ? this.site.alternative : this.site.orders) }
  }
  permits(uri: string): boolean {
    return uri === 'about:blank' || (!!this.site && allowed(this.site, uri))
  }
  load(uri: string): void {
    check(this.permits(uri), '仅允许访问本渠道官方入口')
    this.begin(uri)
    try { this.controller.loadUrl(uri) }
    catch (_) { this.fail('无法加载官方页面，请尝试备用入口') }
  }
  begin(uri: string): void {
    if (uri === 'about:blank' || !this.permits(uri)) { return }
    this.good = false
    this.error = undefined
    this.loading = true
    try { this.host = url.URL.parseURL(uri).hostname }
    catch (_) { this.fail('官方地址格式异常，已停止加载'); return }
    this.status = '正在连接官方网页…'
    clearTimeout(this.timeout)
    this.timeout = setTimeout(() => {
      if (!this.loading) { return }
      this.fail('官方网页加载超时，请检查网络或尝试备用入口')
      try { this.controller.stop() } catch (_) {}
    }, 25000)
  }
  end(uri: string): void {
    if (uri === 'about:blank' || !this.permits(uri) || this.error) { return }
    try { this.host = url.URL.parseURL(uri).hostname }
    catch (_) { this.fail('官方地址格式异常，已停止加载'); return }
    clearTimeout(this.timeout)
    this.good = true
    this.loading = false
    this.status = /login|passport|auth/.test(this.host) ? '请登录后进入订单或物流详情' : '在订单或物流详情页点「确认读取」'
  }
  fail(msg: string): void {
    clearTimeout(this.timeout)
    this.status = msg
    this.good = false
    this.loading = false
    this.error = new Problem(msg, 'network')
  }
  private async evaluate(script: string): Promise<string> {
    try {
      if (!this.ctx || !this.good || !this.site || !allowed(this.site, this.controller.getUrl())) {
        throw new Problem('请等待官方页面载入', 'verification')
      }
      const source = decode(this.ctx.resourceManager.getRawFileContentSync(script + '.js'))
      return textResult(await this.controller.runJavaScript(script === 'route' ? source + "('evidence',0)" : source))
    } catch (e) { if (e instanceof Problem) { throw e }; throw new Problem('官方网页无法读取，请重新加载后再试', 'parse') }
  }
  async read(): Promise<Confirmed> {
    const site = this.site
    const token = this.active
    if (this.error) { throw this.error }
    if (!site || this.running || this.loading || !this.good) { throw new Problem('请等待官方页面加载完成') }
    this.running = true
    try {
      const current = this.controller.getUrl()
      check(readable(site, current), '请返回本渠道的订单或物流详情页')
      const state = await this.evaluate('reader')
      if (state === 'captcha') { throw new Problem('请在官方网页完成安全验证', 'captcha') }
      if (state === 'login_required') { throw new Problem('请在官方网页重新登录', 'cookie_expired') }
      if (state !== 'reading') { throw new Problem('请进入「我的订单」或物流详情再读取', 'verification') }
      let raw = ''
      for (let i = 0; i < 64; i++) {
        await waitForPage(150)
        check(this.active === token && current === this.controller.getUrl(), '网页已切换，请重新确认')
        raw = await this.evaluate('result')
        if (raw) { break }
      }
      if (raw === 'network') { throw new Problem('官方订单页复核失败，请检查网络后重试', 'network') }
      if (raw === 'login_required') { throw new Problem('登录已失效，请重新登录', 'cookie_expired') }
      if (raw === 'captcha') { throw new Problem('请在官方页面完成安全验证', 'captcha') }
      if (!raw || raw.length > 3000000) { throw new Problem('官方物流读取超时或内容过大', 'timeout') }
      const snapshot = JSON.parse(raw) as Snapshot
      if (!snapshot.verified || !Array.isArray(snapshot.rows)) { throw new Problem('未能识别订单页', 'parse') }
      const cookies = cookieSnapshot(site, await webview.WebCookieManager.fetchAllCookies(true))
      check(this.active === token && current === this.controller.getUrl(), '网页已切换，请重新确认')
      const uid = identity(site, this.channel, cookies)
      const session: Session = { target: target(site, current), cookies: cookies }
      header(site, session)
      const rows = snapshot.rows.slice(0, 200).map((s: Shipment) => Logistics.normalize(s))
      const nick = snapshot.maskedNick || ''
      return { session: session, uid: uid, rows: rows, method: this.imported ? 'manual_cookie' : 'web_auto',
        maskedNick: nick.includes('***') && nick.length >= 4 && nick.length <= 5 ? nick : '',
        boundTail: /^[0-9]{4}$/.test(snapshot.boundTail) ? snapshot.boundTail : '' }
    } catch (e) {
      if (e instanceof Problem) { throw e }
      throw new Problem('无法识别本页物流，请在官方订单详情重试', 'parse')
    } finally {
      if (this.active === token) { this.running = false }
    }
  }
  async refresh(ctx: common.Context, site: Site, account: Account, session: Session, end: number): Promise<ChannelRead> {
    this.open(ctx, account.channel, site, account.client_account_id, session)
    const token = this.active
    let timer = 0
    const stop = new Promise<ChannelRead>((_, reject) => {
      timer = setTimeout(() => reject(new Problem('网络超时，请单独重试', 'timeout')), Math.max(1, end - Date.now()))
    })
    try {
      return await Promise.race([this.readFor(account, token), stop])
    } finally {
      clearTimeout(timer)
      if (this.active === token) { this.close() }
      await waitForPage(150)
    }
  }
  private async readFor(account: Account, token: number): Promise<ChannelRead> {
      for (let i = 0; i < 100 && this.active === token && this.loading; i++) { await waitForPage(120) }
      if (this.error) { throw this.error }
      if (this.loading) { throw new Problem('官方页面超时', 'timeout') }
      await waitForPage(850)
      check(this.active === token, '刷新已取消')
      const result = await this.read()
      if (result.uid !== account.platform_uid) { throw new Problem('网页身份与绑定账号不一致', 'verification') }
      if (result.rows.length) { return new ChannelRead(result.rows) }
      const url = this.controller.getUrl()
      const proof = await this.evaluate('route')
      if (proof !== 'orders' && proof !== 'empty') { throw new Problem('未核对到订单，请进入物流详情', 'parse') }
      await waitForPage(320)
      const repeated = await this.evaluate('route')
      check(this.active === token && repeated === proof && this.controller.getUrl() === url, '订单页已切换，请重新核对')
      const site = this.site
      if (!site || identity(site, account.channel, cookieSnapshot(site, await webview.WebCookieManager.fetchAllCookies(true))) !== account.platform_uid) {
        throw new Problem('网页身份与绑定账号不一致', 'verification')
      }
      return new ChannelRead([], proof)
  }
}
