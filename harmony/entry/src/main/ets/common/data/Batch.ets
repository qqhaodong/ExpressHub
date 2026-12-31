import { Ledger, Row, ACCOUNTS, PARCELS, PICKUPS, PHONES, SETTINGS, LOGS } from './Ledger'
import { Account, Parcel, Pickup, PhoneProfile, Preference, RunLog } from './Records'
import { Changes, Receipt } from './Remote'
import { check } from './Rules'

/** A resend can only acknowledge the exact revisions it sent. A parcel and its undo travel together. */
export class Batch {
  changes: Changes = new Changes()
  rows: Row[] = []
  constructor(hub: Ledger, blocked: Set<string> = new Set<string>()) {
    const pairs = new Set<string>()
    hub.rows.forEach((row: Row) => {
      if (!row.rev) { return }
      const id = row.id
      const c = this.changes
      if (row.table === PARCELS || row.table === PICKUPS) {
        if (blocked.has(hub.parcels.get(id)?.account_client_id ?? '')) { return }
        if (pairs.size >= 150 && !pairs.has(id)) { return }
        pairs.add(id)
      }
      switch (row.table) {
        case ACCOUNTS:
          if (blocked.has(id) || c.channel_accounts.length >= 100) { return }
          c.channel_accounts.push(Account.clean(JSON.parse(row.body) as Account))
          break
        case PARCELS:
          c.packages.push(Parcel.clean(JSON.parse(row.body) as Parcel))
          break
        case PICKUPS:
          c.pickup_records.push(Pickup.clean(JSON.parse(row.body) as Pickup))
          break
        case PHONES:
          if (c.phone_profiles.length >= 500) { return }
          c.phone_profiles.push(PhoneProfile.clean(JSON.parse(row.body) as PhoneProfile))
          break
        case SETTINGS:
          if (c.user_settings.length >= 50) { return }
          c.user_settings.push(Preference.clean(JSON.parse(row.body) as Preference))
          break
        case LOGS:
          if (c.sync_logs.length >= 150 || blocked.has(hub.logs.get(id)?.account_client_id ?? '')) { return }
          c.sync_logs.push(RunLog.clean(JSON.parse(row.body) as RunLog))
          break
        default: return
      }
      this.rows.push(row)
    })
  }
  acknowledge(hub: Ledger, receipt: Receipt): void {
    this.rows.forEach((row: Row) => {
      if (hub.rows.get(row.key())?.rev !== row.rev) { return }
      if (row.table === ACCOUNTS && hub.local.has('quota/' + row.id)) { hub.put('quota/' + row.id) }
      if (row.table === LOGS) {
        check(receipt.saved_counts[LOGS] === this.changes.sync_logs.length, '服务端未确认日志')
        hub.remove(LOGS, row.id)
      } else if (row.table === ACCOUNTS && receipt.account_aliases[row.id]) {
        hub.remove(ACCOUNTS, row.id)
      } else {
        check(receipt.saved_ids[row.table]?.includes(row.id) === true, '服务端未确认该变更，已保留本机记录')
        hub.save(row.table, row.id, row.body, false)
      }
    })
    Object.keys(receipt.account_aliases).forEach((from: string) => {
      const to = receipt.account_aliases[from]
      hub.parcels.forEach((p: Parcel, id: string) => {
        if (p.account_client_id === from) {
          const next = Parcel.clean(p)
          next.account_client_id = to
          hub.save(PARCELS, id, JSON.stringify(next), hub.dirty(PARCELS, id))
        }
      })
      hub.logs.forEach((log: RunLog, id: string) => {
        if (log.account_client_id === from) {
          const next = RunLog.clean(log)
          next.account_client_id = to
          hub.save(LOGS, id, JSON.stringify(next))
        }
      })
      hub.remove(ACCOUNTS, from)
      hub.put('quota/' + from)
      hub.put('error/' + from)
    })
  }
}
