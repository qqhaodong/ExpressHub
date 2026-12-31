import { common } from '@kit.AbilityKit'
import { notificationManager } from '@kit.NotificationKit'
import { workScheduler } from '@kit.BackgroundTasksKit'
import { connection } from '@kit.NetworkKit'
import { Account } from './Records'
import { Database } from './Database'
import { delay } from './Remote'
import { RefreshPlan } from './RefreshPlan'
import { Ledger, Failure, ImportResult } from './Ledger'
import { ChannelRead, names, Problem, Rules, Shipment } from './Rules'
import { Connection, Vault } from '../auth/Vault'
import { header, identity, Session, Site } from '../auth/Sites'
import { Logistics } from '../auth/Logistics'
import { OrderPage } from '../auth/OrderPage'

const waitForSlot: (ms: number) => Promise<void> = delay

export function wifi(): boolean {
  try {
    const active = connection.getDefaultNetSync()
    return connection.getNetCapabilitiesSync(active).bearerTypes.includes(connection.NetBearType.BEARER_WIFI)
  } catch (_) { return false }
}

export async function schedule(h: Ledger): Promise<void> {
  const job: workScheduler.WorkInfo = {
    workId: 2716, bundleName: 'com.expresshub.app', abilityName: 'RefreshWorker',
    networkType: h.on('wifi_only', false) ? workScheduler.NetworkType.NETWORK_TYPE_WIFI : workScheduler.NetworkType.NETWORK_TYPE_ANY,
    isRepeat: true, repeatCycleTime: 30 * 60 * 1000
  }
  try {
    const jobs = await workScheduler.obtainAllWorks()
    const existing = jobs.find((j: workScheduler.WorkInfo) => j.workId === job.workId)
    if (existing && h.on('bg_refresh_enabled', false) && existing.networkType === job.networkType) { return }
    if (existing) { workScheduler.stopWork(existing, true) }
    if (h.on('bg_refresh_enabled', false)) { workScheduler.startWork(job) }
  } catch (e) { throw new Problem('系统未能保存后台刷新任务，请检查后台运行权限') }
}
export async function notify(message: string): Promise<void> {
  try {
    if (!await notificationManager.isNotificationEnabled()) { return }
    await notificationManager.publish({
      id: Math.floor(Date.now() % 2000000000),
      content: { notificationContentType: notificationManager.ContentType.NOTIFICATION_CONTENT_BASIC_TEXT,
        normal: { title: '快递聚合助手', text: message } }
    })
  } catch (_) {
    // Notification permission never controls the data transaction.
  }
}

export class Refresh {
  private ctx: common.Context
  private vault: Vault
  private db: Database
  private c: Connection
  constructor(ctx: common.Context, vault: Vault, db: Database, c: Connection) {
    this.ctx = ctx
    this.vault = vault
    this.db = db
    this.c = c
  }
  async batch(list: Account[], sites: Record<string, Site>, trigger: string, page?: OrderPage,
    progress?: (index: number, status: string) => void, stopped?: () => boolean): Promise<number> {
    const plan = new RefreshPlan(list)
    let index = 0
    let success = 0
    const worker = async (): Promise<void> => {
      while (index < plan.order.length && !stopped?.()) {
        const i = plan.order[index++]
        const a = list[i]
        const wait = plan.slot(a.channel) - Date.now()
        if (wait > 0) { await waitForSlot(wait) }
        if (stopped?.()) { return }
        progress?.(i, 'running')
        const ok = await this.one(a, sites[a.channel], trigger, plan.budget(), page)
        if (ok) { success++ }
        progress?.(i, ok ? 'ok' : 'fail')
      }
    }
    const jobs: Promise<void>[] = []
    for (let n = 0; n < Math.min(6, list.length); n++) { jobs.push(worker()) }
    await Promise.all(jobs)
    return success
  }
  private async fetch(a: Account, site: Site, end: number, page?: OrderPage): Promise<ChannelRead> {
    const text = this.vault.session(this.c.scope, a.client_account_id)
    if (!text) { throw new Problem('本机尚未登录，请在官方网页登录', 'login_required') }
    const session = JSON.parse(text) as Session
    if (identity(site, a.channel, session.cookies) !== a.platform_uid) {
      throw new Problem('登录账号不一致，请重新登录', 'verification')
    }
    const timeout = new Problem('网络超时，请单独重试', 'timeout')
    if (Date.now() >= end) { throw timeout }
    try {
      const request: Promise<Shipment[]> = Logistics.fetch(session.target, header(site, session), end)
      const nativeRows = await request
      if (nativeRows.some((s: Shipment) => Rules.classify(s.status, s.traces.join('\n'), s.code) !== 'ignore')) {
        return new ChannelRead(nativeRows)
      }
    } catch (e) {
      if (!page || !(e instanceof Problem) || !['timeout', 'network'].includes(e.reason)) { throw e as Error }
    }
    if (!page) { throw new Problem('需在前台打开官方订单页读取', 'unsupported') }
    // The incognito store is process-wide. Other native reads continue in parallel.
    while (page.mode && Date.now() < end) { await waitForSlot(70) }
    if (Date.now() >= end) { throw timeout }
    return page.refresh(this.ctx, site, a, session, end)
  }
  private async one(a: Account, site: Site, trigger: string, budget: number, page?: OrderPage): Promise<boolean> {
    const start = Date.now()
    const id = a.client_account_id
    const scope = this.c.scope
    const before = this.db.snapshot(scope)
    const prior = before.error(id)
    let imported = new ImportResult()
    try {
      if (prior?.reason === 'cookie_expired') { throw new Problem('登录已过期，接口重试无效，请重新登录', 'cookie_expired') }
      const rows = await this.fetch(a, site, start + budget, page)
      this.db.edit(scope, (h: Ledger) => {
        if (h.account(id).platform_uid !== a.platform_uid) { throw new Problem('账号已变更', 'verification') }
        imported = h.acceptRead(id, rows)
        h.report(id, undefined, imported.count, Date.now() - start, trigger)
      })
    } catch (e) {
      const p = e instanceof Problem ? e : new Problem('无法识别物流，请进入官方详情确认', 'parse')
      const reason = ['timeout', 'network', 'captcha', 'cookie_expired', 'verification', 'unsupported',
        'login_required', 'rate_limit'].includes(p.reason) ? p.reason : 'parse'
      if (this.db.snapshot(scope).accounts.get(id)?.deleted) { return false }
      this.db.edit(scope, (h: Ledger) => h.report(id, new Failure(reason, p.message), 0, Date.now() - start, trigger))
      if (reason === 'cookie_expired' && prior?.reason !== reason && before.on('notify_on_expired')) {
        await notify(names[a.channel] + ' · ' + a.remark_name + ' 需要重新登录')
      }
      return false
    }
    for (let i = 0; i < imported.notices.length; i++) { await notify(imported.notices[i]) }
    return true
  }
}
