import { common } from '@kit.AbilityKit'
import { connection } from '@kit.NetworkKit'
import { pasteboard } from '@kit.BasicServicesKit'
import { notificationManager } from '@kit.NotificationKit'
import { systemShare } from '@kit.ShareKit'
import { Connection, Vault } from '../auth/Vault'
import { OrderPage, Confirmed } from '../auth/OrderPage'
import { sites, Site, Session, identity } from '../auth/Sites'
import { Database } from '../data/Database'
import { Ledger, Failure, ImportResult } from '../data/Ledger'
import { Account, Parcel } from '../data/Records'
import { check, Filter, names, platforms, ParcelGroup, Problem, redact, validated, uuid } from '../data/Rules'
import { SyncService, heartbeatDue } from '../data/SyncService'
import { Remote } from '../data/Remote'
import { Refresh, schedule, wifi } from '../data/Refresh'

export function problem(e: Object): string {
  return e instanceof Problem ? e.message : '操作未完成，请检查网络、系统权限和本机存储'
}

export class TaskState {
  id: string
  label: string
  state: string = 'idle'
  constructor(a: Account) {
    this.id = a.client_account_id
    this.label = names[a.channel] + ' · ' + a.remark_name
  }
}

@ObservedV2
export class AppModel {
  @Trace ready: boolean = false
  @Trace startupError: string = ''
  @Trace hub: Ledger = new Ledger()
  @Trace config: Connection = new Connection()
  @Trace hasAPI: boolean = false
  @Trace syncing: boolean = false
  @Trace serverError: string = ''
  @Trace toast: string = ''
  @Trace root: string = 'express'
  @Trace tab: string = 'pending'
  @Trace route: string = ''
  @Trace selected: string = ''
  @Trace sheet: string = ''
  @Trace target: string = ''
  @Trace group: ParcelGroup = new ParcelGroup('', '', [])
  @Trace filter: Filter = new Filter()
  @Trace refreshing: boolean = false
  @Trace trigger: string = ''
  @Trace steps: TaskState[] = []
  @Trace recovered: string[] = []
  @Trace decision: string = ''
  @Trace description: string = ''
  @Trace positive: string = ''
  @Trace danger: boolean = false
  private execute: () => void = () => {}
  @Trace browser: OrderPage = new OrderPage()
  private vault: Vault = new Vault()
  private ctx?: common.UIAbilityContext
  private db?: Database
  private service?: SyncService
  private channels: Record<string, Site> = {}
  private lastOpen: number = 0
  private toastTimer: number = 0
  private sendTimer: number = 0
  private again: boolean = false
  private monitor?: connection.NetConnection
  private networkRoute: string = ''

  // A reconnect only drains the local record queue. Website login stays user-initiated.
  private observeNetwork(): void {
    if (this.monitor) { return }
    try {
      const watch = connection.createNetConnection()
      this.monitor = watch
      watch.register((error) => {
        if (error && this.monitor === watch) {
          this.monitor = undefined
          this.serverError = '未能监听网络变化，请恢复网络后手动同步'
        }
      })
      watch.on('netLost', () => { if (this.monitor === watch) { this.networkRoute = '' } })
      watch.on('netCapabilitiesChange', (data: connection.NetCapabilityInfo) => {
        if (this.monitor !== watch) { return }
        if (!data.netCap.networkCap?.includes(connection.NetCap.NET_CAPABILITY_VALIDATED)) {
          this.networkRoute = ''
          return
        }
        const networkRoute = data.netHandle.netId.toString() + '/' + data.netCap.bearerTypes.join(',')
        if (networkRoute === this.networkRoute) { return }
        this.networkRoute = networkRoute
        if (this.ready && this.hasAPI && this.hub.queued > 0) { this.queue() }
      })
    } catch (_) {
      this.stopNetwork()
      this.serverError = '未能监听网络变化，请恢复网络后手动同步'
    }
  }
  private stopNetwork(): void {
    const watch = this.monitor
    this.monitor = undefined
    this.networkRoute = ''
    try { watch?.unregister(() => {}) }
    catch (_) { /* 已注销的监听无需再处理 */ }
  }

  async start(ctx: common.UIAbilityContext): Promise<void> {
    try {
      this.ctx = ctx
      this.startupError = ''
      this.channels = sites(ctx)
      const opening: Promise<Database> = Database.open(ctx)
      this.db = await opening
      this.service = new SyncService(ctx, this.db, this.vault)
      this.config = this.vault.config()
      this.hasAPI = !!this.vault.api(this.config)
      this.hub = this.db.snapshot(this.config.scope)
      this.ready = true
      this.observeNetwork()
      this.foreground()
    } catch (e) { this.startupError = problem(e) }
  }
  foreground(): void {
    if (!this.ready || this.browser.mode || this.refreshing || this.syncing || Date.now() - this.lastOpen < 30000) { return }
    this.lastOpen = Date.now()
    if (this.db) { this.hub = this.db.snapshot(this.config.scope) }
    if (this.hub.on('wifi_only', false) && !wifi()) { return }
    if (this.hub.on('auto_refresh_on_open')) { this.refresh('open') }
    else if (this.hub.queued || heartbeatDue(this.hub.local.get('registered'))) { this.queue() }
  }
  stop(): void {
    this.stopNetwork()
    clearTimeout(this.toastTimer)
    clearTimeout(this.sendTimer)
    this.browser.close()
  }
  show(s: string): void {
    this.toast = s
    clearTimeout(this.toastTimer)
    this.toastTimer = setTimeout(() => { this.toast = '' }, 2700)
  }
  ask(title: string, description: string, positive: string, action: () => void, danger: boolean = false): void {
    this.execute = action
    this.description = description
    this.positive = positive
    this.danger = danger
    this.decision = title
  }
  accept(ok: boolean): void {
    const action = this.execute
    this.execute = () => {}
    this.decision = ''
    if (ok) {
      try { action() } catch (e) { this.show(problem(e)) }
    }
  }
  back(): boolean {
    if (this.decision) { this.accept(false) }
    else if (this.sheet) { this.sheet = '' }
    else if (this.browser.mode === 'login') {
      try {
        if (this.browser.controller.accessBackward()) { this.browser.controller.backward() }
        else { this.browser.close() }
      } catch (e) { this.browser.close(); this.show('页面已关闭，请重新登录') }
    } else if (this.route) { this.route = '' }
    else if (this.root !== 'express') { this.root = 'express' }
    else { return false }
    return true
  }
  present(name: string, id: string = ''): void {
    this.target = id
    this.sheet = name
  }
  detail(id: string): void {
    this.selected = id
    this.sheet = ''
    this.route = 'detail'
  }
  change(mutate: (h: Ledger) => void, upload: boolean = true): void {
    if (!this.db) { throw new Problem('请等待数据库就绪') }
    this.hub = this.db.edit(this.config.scope, mutate)
    if (upload) { this.queue() }
  }
  edit(mutate: (h: Ledger) => void, msg: string = '', upload: boolean = true): boolean {
    try {
      this.change(mutate, upload)
      if (msg) { this.show(msg) }
      return true
    } catch (e) {
      this.show(problem(e))
      return false
    }
  }
  fold(key: string): void {
    this.edit((h: Ledger) => h.put('fold/' + key, h.local.has('fold/' + key) ? undefined : '1'), '', false)
  }
  async setting(key: string, value: string): Promise<void> {
    try {
      if (key.startsWith('notify_') && value === 'true' && this.ctx && !await notificationManager.isNotificationEnabled()) {
        await notificationManager.requestEnableNotification(this.ctx)
      }
      this.change((h: Ledger) => h.setPref(key, value))
      if (['bg_refresh_enabled', 'wifi_only'].includes(key)) {
        const registration: Promise<void> = schedule(this.hub)
        await registration
      }
    } catch (_) {
      this.show(key.startsWith('notify_') ? '请先在系统设置里允许通知' : '未能注册后台刷新，请检查系统限制')
    }
  }
  private queue(): void {
    clearTimeout(this.sendTimer)
    if (!this.hasAPI) { return }
    if (this.hub.on('wifi_only', false) && !wifi()) { this.serverError = '等待连接 Wi-Fi 后同步'; return }
    this.sendTimer = setTimeout(() => { this.sync() }, 800)
  }
  key(c: Connection): string { return this.vault.api(c) }
  async test(c: Connection, key: string): Promise<void> {
    if (!this.ctx) { throw new Problem('请等待应用就绪') }
    return new Remote(this.ctx, c, this.vault.device(), key).test()
  }
  configure(c: Connection, key: string): void {
    check(!this.syncing && !this.refreshing && !this.browser.mode, '请等待当前刷新或同步结束')
    if (!this.db) { throw new Problem('本机库尚未打开') }
    const snapshot = this.db.snapshot(c.scope)
    this.vault.configure(c, key)
    if (this.config.scope !== c.scope) {
      this.filter = new Filter()
      this.steps = []
      this.recovered = []
      this.tab = 'pending'
    }
    this.config = c
    this.hub = snapshot
    this.serverError = ''
    this.hasAPI = !!key
    clearTimeout(this.sendTimer)
    schedule(this.hub).catch(() => this.show('请在设置中检查后台刷新权限'))
  }
  async sync(reset: boolean = false, manual: boolean = false): Promise<void> {
    if (!this.service || !this.db || !this.hasAPI) {
      if (manual) { this.show('请先填写 API 密钥') }
      return
    }
    if (this.syncing) {
      if (!manual) { this.again = true }
      else { this.show('当前同步尚未结束') }
      return
    }
    clearTimeout(this.sendTimer)
    this.syncing = true
    this.serverError = ''
    try {
      const exchange: Promise<number> = this.service.run(this.config, reset)
      const count = await exchange
      this.hub = this.db.snapshot(this.config.scope)
      if (manual) { this.show((reset ? '恢复完成' : '同步完成') + ' · 处理 ' + count.toString() + ' 条变更') }
    } catch (e) {
      this.hub = this.db.snapshot(this.config.scope)
      this.serverError = problem(e)
      if (manual) { this.show(this.serverError) }
    } finally {
      this.syncing = false
      if (this.again) { this.again = false; this.queue() }
    }
  }
  failures(): Account[] {
    return this.hub.active.filter((a: Account) => !!this.hub.error(a.client_account_id))
  }
  retry(id: string = ''): void {
    const ids = id ? [id] : this.failures().map((a: Account) => a.client_account_id)
    if (ids.length) { this.refresh('manual', ids) }
  }
  step(index: number, status: string): void {
    const list = this.steps.slice()
    list[index].state = status
    this.steps = list
  }
  async refresh(trigger: string, ids: string[] = []): Promise<void> {
    if (this.refreshing || this.browser.mode || !this.ctx || !this.db) { return }
    if (this.hub.on('wifi_only', false) && !wifi()) { this.show('已设置仅 Wi-Fi 刷新'); return }
    this.refreshing = true
    this.trigger = trigger
    const before = this.failures().map((a: Account) => a.client_account_id)
    const list = this.hub.active.filter((a: Account) => !ids.length || ids.includes(a.client_account_id))
    this.steps = list.map((a: Account) => new TaskState(a))
    if (!ids.length) { this.recovered = [] }
    let count = 0
    const job = new Refresh(this.ctx, this.vault, this.db, this.config)
    try {
      const refresh: Promise<number> = job.batch(list, this.channels, trigger, this.browser, (i: number, state: string) => {
        const id = list[i].client_account_id
        this.step(i, state)
        if (state === 'running') { return }
        if (this.db) { this.hub = this.db.snapshot(this.config.scope) }
        if (state === 'ok') {
          if (before.includes(id) && !this.recovered.includes(id)) { this.recovered = this.recovered.concat([id]) }
        } else { this.recovered = this.recovered.filter((v: string) => v !== id) }
      })
      count = await refresh
      if (this.hasAPI && list.length > 0) { this.queue() }
      else if (this.hasAPI) { await this.sync() }
      if (trigger !== 'open') {
        if (list.length) { this.show('刷新成功 ' + count.toString() + ' 个，失败 ' + (list.length - count).toString() + ' 个') }
        else { this.show(this.serverError || (this.hasAPI ? '记录已同步，暂无绑定账号' : '暂无绑定账号，手动单号不会自动查询')) }
      }
    } catch (e) { this.show(problem(e)) }
    finally { this.refreshing = false }
  }
  login(channel: string, id: string = '', browse: boolean = false): void {
    if (!platforms.includes(channel)) { this.show('该平台仅支持手动添加'); return }
    if (this.refreshing || this.browser.mode || !this.ctx) { this.show('请等待本次刷新结束'); return }
    if (!id && this.hub.active.filter((a: Account) => a.channel === channel).length >= 3) {
      this.ask('已达 3 个账号上限', '失效账号也占用名额。请先在本渠道账号行解绑一个账号。', '查看账号', () => {})
      return
    }
    if (!id) {
      this.ask('选择登录方式', '内置官方网页仅在本机读取物流。已有本人 Cookie 可在网页底部选择手动导入。',
        '内置网页登录', () => this.openPage(channel, id, false))
    } else { this.openPage(channel, id, browse) }
  }
  private openPage(channel: string, id: string, browse: boolean): void {
    if (!this.ctx || this.refreshing || this.browser.mode) { this.show('请等待当前任务结束'); return }
    try {
      const site = this.channels[channel]
      const account = this.hub.accounts.get(id)
      const data = browse && account ? this.vault.session(this.config.scope, id) : undefined
      const session = data ? JSON.parse(data) as Session : undefined
      if (session && identity(site, channel, session.cookies) !== account?.platform_uid) {
        throw new Problem('本机登录与当前账号不符，请重新登录')
      }
      this.browser.open(this.ctx, channel, site, id, session, browse, !!session && account?.bind_method === 'manual_cookie')
    } catch (e) { this.show(problem(e)) }
  }
  async confirmLogin(label: string): Promise<void> {
    const channel = this.browser.channel
    const original = this.browser.relogin
    try {
      const remark = validated(label, 8, '账号备注') || '主号'
      const confirmation: Promise<Confirmed> = this.browser.read()
      const result = await confirmation
      const match = this.hub.active.find((a: Account) => a.channel === channel && a.platform_uid === result.uid)
      if (original) { check(original === match?.client_account_id, '账号与原绑定不一致，请换回原号') }
      if (match && !original) {
        this.ask('该账号已绑定', names[channel] + ' · ' + match.remark_name + ' 已存在。取消后可以换号登录。', '更新原 Cookie',
          () => this.bind(channel, remark, result, match.client_account_id))
      } else if (!original) {
        const summary = result.rows.length ? '待核对 ' + result.rows.length.toString() + ' 条物流' : '暂未读到物流，保存后将重试'
        this.ask('确认绑定「' + remark + '」', (result.maskedNick || '已核验平台身份') + '\n' + summary + '。取消可修改备注或换号。',
          '保存账号', () => this.bind(channel, remark, result, original))
      } else if (this.browser.browsing && !result.rows.length) {
        this.show('尚未读取物流，请进入官方物流详情确认')
      } else { this.bind(channel, remark, result, original) }
    } catch (e) { this.browser.status = problem(e); this.show(problem(e)) }
  }
  private bind(channel: string, label: string, result: Confirmed, replace: string): void {
    const a = new Account()
    a.client_account_id = replace || uuid()
    a.channel = channel
    a.platform_uid = result.uid
    a.remark_name = label
    a.bind_method = result.method
    a.masked_nick = result.maskedNick
    a.phone_tail = result.boundTail
    const id = a.client_account_id
    const scope = this.config.scope
    const old = this.vault.session(scope, id)
    this.vault.setSession(scope, id, JSON.stringify(result.session))
    let imported = new ImportResult()
    try {
      this.change((h: Ledger) => {
        if (replace) { check(h.account(id).platform_uid === a.platform_uid, '账号已发生变化') }
        check(h.bind(a, !!replace).client_account_id === id, '请重新确认账号')
        if (result.rows.length) { imported = h.ingest(id, result.rows) }
      })
    } catch (e) {
      this.vault.setSession(scope, id, old)
      throw e as Error
    }
    this.browser.close()
    const info = result.rows.length ? '已处理 ' + imported.count.toString() + ' 条物流，忽略绑定前历史 ' +
      imported.dropped.toString() + ' 条' : '账号已登录'
    this.show(info + '，正在刷新该账号')
    setTimeout(() => {
      if (this.config.scope === scope && !this.hub.accounts.get(id)?.deleted) { this.refresh('manual', [id]) }
    }, 220)
  }
  unbind(a: Account): void {
    const id = a.client_account_id
    this.ask('解绑' + names[a.channel] + ' · ' + a.remark_name, '只清除该号的登录凭证，保留包裹和取件记录。', '确认解绑', () => {
      if (this.refreshing) { this.show('请等待本次刷新结束'); return }
      this.change((h: Ledger) => h.unbind(id))
      this.vault.setSession(this.config.scope, id)
      this.show('该账号已解绑')
    }, true)
  }
  async copy(text: string, name: string): Promise<void> {
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text)
      const property = data.getProperty()
      property.shareOption = pasteboard.ShareOption.LOCALDEVICE
      data.setProperty(property)
      await pasteboard.getSystemPasteboard().setData(data)
      this.show('已复制' + name)
    } catch (_) { this.show('未能访问本机剪贴板') }
  }
  async share(p: Parcel): Promise<void> {
    if (!this.ctx) { return }
    const body = redact([p.title, p.courier + ' · ' + p.tracking_no, p.location_name,
      p.phone_tail ? '尾号 ' + p.phone_tail : '', p.pickup_code ? '取件码 ' + p.pickup_code : p.status_label].filter((v: string) => !!v).join('\n'))
    try {
      const data = new systemShare.SharedData({ utd: 'general.plain-text', content: body, title: '快递信息' })
      await new systemShare.ShareController(data).show(this.ctx, {})
    } catch (_) { this.show('分享已取消或不可用') }
  }
  official(channel: string): void {
    const site = this.channels[channel]
    if (!site) { return }
    this.ask('打开' + names[channel] + '确认', '将离开快递聚合助手，到官方应用核对物流。未安装时会打开官方网页。', '打开官方应用',
      () => { this.openOfficial(site) })
  }
  private async openOfficial(site: Site): Promise<void> {
    if (!this.ctx) { return }
    try { await this.ctx.startAbility({ action: 'ohos.want.action.viewData', uri: site.scheme }) }
    catch (_) {
      try { await this.ctx.openLink(site.orders, { appLinkingOnly: false }) }
      catch (_) { this.show('无法打开官方应用或网页，请检查是否已安装') }
    }
  }
}
