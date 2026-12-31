import { it, expect, describe } from '@ohos/hypium'
import { fileIo } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'
import { relationalStore } from '@kit.ArkData'
import { Database } from '../../../main/ets/common/data/Database'
import { Ledger } from '../../../main/ets/common/data/Ledger'
import { Parcel } from '../../../main/ets/common/data/Records'
import { digest, encode, uuid, shoppingChannel } from '../../../main/ets/common/data/Rules'
import { Remote } from '../../../main/ets/common/data/Remote'
import { SyncService } from '../../../main/ets/common/data/SyncService'
import { Vault, Connection } from '../../../main/ets/common/auth/Vault'

/** Enabled only by a disposable private exchange file on a dedicated simulator. */
export function liveExchange(main: common.Context, file: string): void {
  describe('LiveSync', () => {
    it('exchange', 0, async () => {
      const config = fileIo.readTextSync(file).trim().split('\n')
      fileIo.unlinkSync(file)
      if (config.length !== 4 || !/^lab-[a-f0-9]{24}$/.test(config[0]) || !['read', 'undo', 'pick', 'recover', 'tail', 'cleared'].includes(config[2])) {
        throw new Error('仅允许隔离联调空间')
      }
      const c = Connection.parse(config[3], config[0])
      const vault = new Vault('expresshub.test.exchange')
      const name = 'exchange.db'
      const db = await Database.open(main, name)
      try {
        vault.configure(c, config[1])
        const remote = new Remote(main, c, vault.device(), vault.api(c))
        await remote.test()
        const sync = new SyncService(main, db, vault)
        if (config[2] === 'recover') { db.edit(c.scope, (h: Ledger) => h.put('cursor', 'invalid-test-cursor')) }
        await sync.run(c, config[2] !== 'recover')
        const hub = db.snapshot(c.scope)
        expect(hub.local.get('cursor') !== 'invalid-test-cursor').assertTrue()
        if (config[2] === 'cleared') {
          expect(hub.visible().length).assertEqual(0)
          expect(hub.parcels.size).assertEqual(1)
          expect(hub.pickups.size).assertEqual(0)
          return
        }
        if (config[2] === 'tail') {
          expect(hub.phones.get('0079')?.remark).assertEqual('回归')
          expect(hub.phones.get('0079')?.hidden).assertEqual(0)
        }
        expect(hub.visible().length).assertEqual(1)
        const p = hub.visible()[0]
        expect(p.tracking_no === 'EH' + c.owner.slice(-12).toUpperCase()).assertTrue()
        expect(p.phone_tail).assertEqual('0079')
        expect(shoppingChannel(p)).assertEqual('xiaohongshu')
        expect(p.source_type).assertEqual('manual')
        if (config[2] === 'pick') {
          expect(p.status_category).assertEqual('pending')
          db.edit(c.scope, (h: Ledger) => h.pick(p.client_pkg_id))
        } else {
          expect(p.status_category).assertEqual('picked')
          expect(hub.archived(p.client_pkg_id)?.picked_source).assertEqual('manual')
          expect(hub.archived(p.client_pkg_id)?.time_source).assertEqual('device')
          if (config[2] === 'undo') { db.edit(c.scope, (h: Ledger) => h.undo(p.client_pkg_id)) }
        }
        await sync.run(c)
        const after = db.snapshot(c.scope)
        expect(after.queued).assertEqual(0)
        expect(after.visible().length).assertEqual(1)
        expect(after.visible()[0].status_category).assertEqual(config[2] === 'undo' ? 'pending' : 'picked')
      } finally {
        vault.configure(new Connection(), '')
        await db.close()
        await relationalStore.deleteRdbStore(main, name)
      }
    })
  })
}

function orderProof(nonce: string, fields: string[]): string {
  return digest(nonce + fields.map((s: string) => encode(s).byteLength.toString() + ':' + s).join(''))
}

/** Empty, test-only receiving store. Compare after closing and reopening the
 * encrypted database. No claims, marketplace identifiers or secrets in logs. */
export function orderReceipt(main: common.Context, file: string): void {
  describe('OrderReceipt', () => {
    it('receipt', 0, async () => {
      let lines: string[] = []
      try { lines = fileIo.readTextSync(file).trim().split('\n') }
      finally { fileIo.unlinkSync(file) }
      const expected = lines.slice(5)
      if (lines.length < 6 || !['jd', 'taobao', 'pdd'].includes(lines[0]) || !['binding', 'orders'].includes(lines[1]) ||
        !/^[a-f0-9]{32}$/.test(lines[2]) || !/^[!-~]{32,256}$/.test(lines[3]) ||
        new Set<string>(expected).size !== expected.length || !expected.every((s: string) => /^[a-f0-9]{64}$/.test(s))) {
        throw new Error('核对参数无效')
      }
      const c = Connection.parse(lines[4], 'default')
      const vault = new Vault('expresshub.test.orders')
      const name = 'order-' + uuid() + '.db'
      let db = await Database.open(main, name)
      let stage = 'prepare'
      try {
        vault.configure(c, lines[3])
        const initial = db.snapshot(c.scope)
        if (initial.queued !== 0 || initial.rows.size !== 0) { throw new Error('接收库必须为空') }
        stage = 'pull'
        const sync = new SyncService(main, db, vault)
        await sync.run(c, true)
        stage = 'reopen'
        await db.close()
        db = await Database.open(main, name)
        const hub = db.snapshot(c.scope)
        if (hub.queued !== 0 || !hub.local.has('cursor')) { throw new Error('落库后游标或队列异常') }
        const received = new Set<string>()
        stage = 'check'
        for (const a of hub.accounts.values()) {
          if (a.channel !== lines[0] || a.deleted !== 0 || a.bind_method !== 'web_auto' || !a.platform_uid) { continue }
          if (vault.hasSession(c.scope, a.client_account_id)) { throw new Error('接收端不能持有购物会话') }
          if (lines[1] === 'binding') {
            received.add(orderProof(lines[2], [a.platform_uid, a.client_account_id, a.channel, a.bind_method]))
            continue
          }
          if (a.status !== 'bound' || !a.last_sync_at) { continue }
          for (const p of hub.visible()) {
            if (p.account_client_id !== a.client_account_id || p.channel !== lines[0] || p.source_type !== 'channel' ||
              !['pending', 'transit'].includes(p.status_category)) { continue }
            received.add(orderProof(lines[2], [a.platform_uid, p.client_pkg_id, p.account_client_id, p.channel,
              p.source_type, p.tracking_no, p.status_category, p.status_label, p.phone_tail, p.pickup_code,
              p.code_source, p.courier, p.title, p.shop, p.location_name, p.location_addr, p.eta_text, p.latest_trace]))
          }
        }
        expect(expected.length > 0 && expected.every((p: string) => received.has(p))).assertTrue()
      } catch (_) {
        throw new Error('渠道同步核对失败 ' + stage)
      } finally {
        try { vault.configure(new Connection(), '') } finally {
          await db.close()
          await relationalStore.deleteRdbStore(main, name)
        }
      }
    })
  })
}
