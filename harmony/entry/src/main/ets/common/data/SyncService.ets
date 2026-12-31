import { common } from '@kit.AbilityKit'
import { Connection, Vault } from '../auth/Vault'
import { Batch } from './Batch'
import { Database } from './Database'
import { Ledger, Failure, ACCOUNTS, PARCELS, PHONES, PICKUPS, SETTINGS, CLEAR } from './Ledger'
import { Account, Parcel, PhoneProfile, Pickup, Preference } from './Records'
import { check, names, Problem, stamp, uuid } from './Rules'
import { Changes, PullReply, Receipt, Remote } from './Remote'

interface Register {
  device_uuid: string
  platform: string
  os_version: string
  app_version: string
}
interface Clear {
  confirm: boolean
  through: string
}
interface Push {
  batch_id: string
  changes: Changes
}
interface Pull {
  cursor: string | null
  limit: number
}

export function heartbeatDue(previous: string | undefined, now: number = Date.now()): boolean {
  const last = Number(previous)
  return !Number.isFinite(last) || last <= 1 || last > now || now - last >= 600000
}

export class SyncService {
  private ctx: common.Context
  private db: Database
  private vault: Vault
  private tail: Promise<void> = Promise.resolve()
  constructor(ctx: common.Context, db: Database, vault: Vault) {
    this.ctx = ctx
    this.db = db
    this.vault = vault
  }

  private merge(page: Changes, scope: string, next: string = '', sent?: Batch, receipt?: Receipt): number {
    const removed: string[] = []
    if (receipt) {
      Object.keys(receipt.account_aliases).forEach((from: string) => {
        const value = this.vault.session(scope, from)
        if (value) { this.vault.setSession(scope, receipt.account_aliases[from], value) }
        removed.push(from)
      })
    }
    let count = 0
    this.db.edit(scope, (hub: Ledger) => {
      if (sent && receipt) { sent.acknowledge(hub, receipt) }
      page.channel_accounts?.forEach((a: Account) => {
        const id = a.client_account_id
        if (hub.dirty(ACCOUNTS, id)) { return }
        hub.save(ACCOUNTS, id, JSON.stringify(Account.clean(a)), false)
        count++
        if (a.deleted) {
          removed.push(id)
          hub.put('error/' + id)
        } else if (!this.vault.hasSession(scope, id)) {
          hub.put('error/' + id, JSON.stringify(new Failure('login_required', '本机尚未登录，请在官方网页登录')))
        }
      })
      page.packages?.forEach((p: Parcel) => {
        if (!hub.dirty(PARCELS, p.client_pkg_id)) {
          hub.save(PARCELS, p.client_pkg_id, JSON.stringify(Parcel.clean(p)), false)
          count++
        }
      })
      page.pickup_records?.forEach((p: Pickup) => {
        if (!hub.dirty(PICKUPS, p.client_pkg_id)) {
          hub.save(PICKUPS, p.client_pkg_id, JSON.stringify(Pickup.clean(p)), false)
          count++
        }
      })
      page.phone_profiles?.forEach((p: PhoneProfile) => {
        if (!hub.dirty(PHONES, p.phone_tail)) {
          hub.save(PHONES, p.phone_tail, JSON.stringify(PhoneProfile.clean(p)), false)
          count++
        }
      })
      page.user_settings?.forEach((s: Preference) => {
        if (hub.dirty(SETTINGS, s.setting_key) || (s.setting_key === CLEAR && hub.local.has('clear'))) { return }
        hub.save(SETTINGS, s.setting_key, JSON.stringify(Preference.clean(s)), false)
        if (s.setting_key === CLEAR) { hub.purge(s.setting_value) }
        count++
      })
      if (next) {
        hub.put('cursor', next)
        hub.put('lastSync', stamp())
      }
    })
    removed.forEach((id: string) => { this.vault.setSession(scope, id) })
    return count
  }
  run(c: Connection, reset: boolean = false): Promise<number> {
    const task = this.tail.then(() => this.exchange(c, reset))
    this.tail = task.then((): void => {}, (): void => {})
    return task
  }
  private post(remote: Remote, path: string, body: Object): Promise<Object> {
    return remote.request(path, JSON.stringify(body))
  }
  private async exchange(c: Connection, reset: boolean): Promise<number> {
    const device = this.vault.device()
    const remote = new Remote(this.ctx, c, device, this.vault.api(c))
    const scope = c.scope
    const start = this.db.snapshot(scope)
    if (reset || heartbeatDue(start.local.get('registered'))) {
      const register: Register = { device_uuid: device, platform: 'harmony', os_version: 'HarmonyOS 7', app_version: '1.0.0' }
      await this.post(remote, 'devices/register', register)
      this.db.edit(scope, (h: Ledger) => h.put('registered', Date.now().toString()))
    }
    const cutoff = start.local.get('clear')
    if (cutoff) {
      const request: Clear = { confirm: true, through: cutoff }
      await this.post(remote, 'pickup-records/clear', request)
      this.db.edit(scope, (h: Ledger) => {
        if (h.local.get('clear') === cutoff) { h.put('clear') }
      })
    }
    let count = 0
    let cap: Problem | undefined = undefined
    const blocked = new Set<string>()
    while (true) {
      const batch = new Batch(this.db.snapshot(scope), blocked)
      if (batch.rows.length === 0) { break }
      const push: Push = { batch_id: uuid(), changes: batch.changes }
      try {
        const result = await this.post(remote, 'sync/push', push) as Receipt
        this.merge(result.reconciled, scope, '', batch, result)
        count += batch.rows.length
      } catch (err) {
        if (!(err instanceof Problem) || err.status !== 1003 || !err.rejectedAccount) { throw err as Error }
        const id = err.rejectedAccount
        const refused = batch.changes.channel_accounts.find((a: Account) => a.client_account_id === id)
        if (!refused || blocked.has(id)) { throw err }
        blocked.add(id)
        this.db.edit(scope, (h: Ledger) => {
          const key = ACCOUNTS + '/' + id
          if (batch.rows.some(row => row.key() === key && row.rev === h.rows.get(key)?.rev)) {
            h.put('quota/' + id, '1')
          }
        })
        cap = new Problem(names[refused.channel] + ' · ' + refused.remark_name + ' 暂无名额，请到渠道页处理', 'api', 1003)
      }
    }
    // A push receipt is not a pull cursor. Other devices may have written before this push.
    let cursor: string | null = reset ? null : start.local.get('cursor') ?? null
    let recoveredCursor = false
    while (true) {
      const pull: Pull = { cursor: cursor, limit: 500 }
      let page: PullReply
      try {
        page = await this.post(remote, 'sync/pull', pull) as PullReply
      } catch (e) {
        if (!(e instanceof Problem) || e.status !== 2002 || recoveredCursor || cursor === null) { throw e as Error }
        cursor = null
        recoveredCursor = true
        continue
      }
      check(!!page.next_cursor && (!page.has_more || page.next_cursor !== cursor), '同步游标未前进，请全量恢复')
      count += this.merge(page, scope, page.next_cursor)
      cursor = page.next_cursor
      if (!page.has_more) { break }
    }
    if (cap) { throw cap }
    return count
  }
}
