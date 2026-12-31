import { image } from '@kit.ImageKit'
import { hilog } from '@kit.PerformanceAnalysisKit'
import { describe, it, expect } from '@ohos/hypium'
import { relationalStore } from '@kit.ArkData'
import { fileIo } from '@kit.CoreFileKit'
import { liveExchange, orderReceipt } from './Live.test'
import { common } from '@kit.AbilityKit'
import { Account, Parcel, PhoneProfile } from '../../../main/ets/common/data/Records'
import { recognizeOrder } from '../../../main/ets/pages/ScreenshotPicker'
import { MallScreenshot } from '../../../main/ets/common/data/MallScreenshot'
import { ChannelRead, Rules, Manual, Shipment, ParcelGroup, Filter, decode, digest, uuid, redact, names, shoppingChannel, shoppingSources } from '../../../main/ets/common/data/Rules'
import { Ledger, PARCELS, PICKUPS, Failure } from '../../../main/ets/common/data/Ledger'
import { Database } from '../../../main/ets/common/data/Database'
import { RefreshPlan } from '../../../main/ets/common/data/RefreshPlan'
import { Batch } from '../../../main/ets/common/data/Batch'
import { Remote, Receipt, Changes } from '../../../main/ets/common/data/Remote'
import { SyncService, heartbeatDue } from '../../../main/ets/common/data/SyncService'
import { Connection, Vault } from '../../../main/ets/common/auth/Vault'
import { allowed, readable, header, identity, manualSession, sites } from '../../../main/ets/common/auth/Sites'
import { Logistics } from '../../../main/ets/common/auth/Logistics'

interface Examples {
  status: string[][]
  flow: string[][]
  recipient: string[][]
  carriers: string[][]
  phone: string[][]
  groups: string[][]
  pull: (number | boolean)[][]
}
function account(uid: string): Account {
  const a = new Account()
  a.channel = 'jd'
  a.client_account_id = uuid()
  a.platform_uid = digest('jd|' + uid)
  return a
}
function mustFail(work: () => void): void {
  let raised = false
  try { work() } catch (_) { raised = true }
  expect(raised).assertTrue()
}
function manual(no: string): Manual {
  const d = new Manual()
  d.tracking = no
  d.atStation = true
  d.code = 'QA-1'
  d.phone = '0037'
  return d
}

export default function testSuite(main: common.Context, module: common.Context): void {
  const exchange = main.getApplicationContext().filesDir + '/exchange'
  let fixture: Examples
  try {
    const receipt = main.getApplicationContext().filesDir + '/order-check'
    if (fileIo.accessSync(receipt)) { orderReceipt(main, receipt); return }
    if (fileIo.accessSync(exchange)) { liveExchange(main, exchange) }
    fixture = JSON.parse(decode(module.resourceManager.getRawFileContentSync('rules.json'))) as Examples
  } catch (_) { throw new Error('无法读取隔离测试资源') }
  describe('ExpressContract', () => {
    it('failureAfterAlias', 0, () => {
      const h = new Ledger()
      const id = h.bind(account('initial'), false).client_account_id
      const sent = new Batch(h)
      h.report(id, new Failure('timeout', '超时'), 0, 15000, 'pull')
      const aliases: Record<string, string> = {}
      aliases[id] = 'original'
      const reply: Receipt = {
        saved_counts: {}, saved_ids: {}, account_aliases: aliases, reconciled: new Changes()
      }
      sent.acknowledge(h, reply)
      const follow = new Batch(h)
      expect(follow.changes.sync_logs.length).assertEqual(1)
      expect(follow.changes.sync_logs[0].account_client_id).assertEqual('original')
      expect(h.accounts.has(id)).assertFalse()
    })
    it('heartbeat', 0, () => {
      const now = 1800000000000
      expect(heartbeatDue(undefined, now)).assertTrue()
      expect(heartbeatDue('1', now)).assertTrue()
      expect(heartbeatDue((now + 1).toString(), now)).assertTrue()
      expect(heartbeatDue((now - 599999).toString(), now)).assertFalse()
      expect(heartbeatDue((now - 600000).toString(), now)).assertTrue()
    })
    it('quotaDoesNotSplitPairOrBlockOtherAccounts', 0, () => {
      const h = new Ledger()
      const id = h.bind(account('held'), false).client_account_id
      const ok = h.bind(account('ok'), false).client_account_id
      const parcel = new Shipment()
      parcel.tracking = 'JD1000882'
      parcel.status = '派送中'
      h.ingest(id, [parcel])
      const pid = h.visible()[0].client_pkg_id
      h.pick(pid)
      h.report(id, undefined, 1, 73, 'manual')
      h.report(ok, undefined, 0, 900, 'manual')
      h.manual(manual('SF097237'))
      h.put('quota/' + id, '1')
      expect(h.active.length).assertEqual(1)
      expect(h.waitingForSlot[0].client_account_id).assertEqual(id)
      const held = new Set<string>()
      held.add(id)
      const sent = new Batch(h, held).changes
      expect(sent.channel_accounts.length).assertEqual(1)
      expect(sent.channel_accounts[0].client_account_id).assertEqual(ok)
      expect(sent.sync_logs.length).assertEqual(1)
      expect(sent.packages.length).assertEqual(1)
      expect(sent.pickup_records.length).assertEqual(0)
      expect(new Batch(h).changes.pickup_records[0].client_pkg_id).assertEqual(pid)
      h.unbind(id)
      expect(h.waitingForSlot.length).assertEqual(0)
      expect(h.visible().length).assertEqual(2)
    })
    it('requireOrderEvidenceWithoutFakingPackages', 0, () => {
      const h = new Ledger()
      const a = h.bind(account('account'), false)
      const s = new Shipment()
      s.tracking = 'JD123456'
      s.status = '运输中'
      h.ingest(a.client_account_id, [s])
      const old = h.account(a.client_account_id).last_sync_at
      h.report(a.client_account_id, new Failure('timeout', '超时'), 0, 10, 'manual')
      mustFail(() => { new ChannelRead([]) })
      h.acceptRead(a.client_account_id, new ChannelRead([], 'orders'))
      expect(h.error(a.client_account_id) === undefined).assertTrue()
      expect(h.visible().length).assertEqual(1)
      expect(h.account(a.client_account_id).last_sync_at === old).assertTrue()
      expect(h.local.has('order-note/' + a.client_account_id)).assertTrue()
      h.acceptRead(a.client_account_id, new ChannelRead([s]))
      expect(h.local.has('order-note/' + a.client_account_id)).assertFalse()
    })
    it('marketplaceManualSource', 0, () => {
      const h = new Ledger()
      expect(Object.keys(sites(main)).sort().join(',')).assertEqual('jd,pdd,taobao')
      expect(shoppingSources.length).assertEqual(18)
      const blocked: string[] = ['douyin', '1688', 'xiaohongshu']
      blocked.forEach((channel: string) => {
        const old = account(channel)
        old.channel = channel
        mustFail(() => { h.bind(old, false) })
        h.save('channel_accounts', channel, JSON.stringify(old))
      })
      expect(h.active.length).assertEqual(0)
      shoppingSources.forEach((id: string, i: number) => {
        const d = manual('SF92003' + i.toString())
        d.source = id
        const p = h.manual(d)
        const initial = JSON.parse(JSON.stringify(p)) as Parcel
        const copy = Parcel.clean(initial)
        expect(copy.shop).assertEqual(names[id])
        expect(copy.source_type).assertEqual('manual')
        expect(copy.account_client_id).assertEqual('manual')
        expect(copy.channel).assertEqual('manual')
        expect(shoppingChannel(copy)).assertEqual(id)
        const f = new Filter()
        f.channel = [id]
        expect(f.matches(copy)).assertTrue()
        f.channel = ['manual']
        expect(f.matches(copy)).assertTrue()
        f.channel = ['bogus']
        expect(f.matches(copy)).assertFalse()
        h.pick(p.client_pkg_id)
        h.undo(p.client_pkg_id)
        expect(shoppingChannel(h.parcel(p.client_pkg_id))).assertEqual(id)
        d.source = 'xiaohongshu'
        expect(h.manual(d, p.client_pkg_id).shop).assertEqual('小红书')
      })
    })
    it('chineseTextRecognition', 0, async () => {
      // Synthetic XCTAttachment generated in testVisionReadsRenderedChineseLogisticsImageLocally.
      const png = module.resourceManager.getRawFileContentSync('order-ocr-unit.png')
      const src = image.createImageSource(png.buffer as ArrayBuffer)
      const pixels = await src.createPixelMap({ desiredPixelFormat: image.PixelMapFormat.RGBA_8888 })
      try {
        const result = await recognizeOrder(pixels, main)
        expect(result.draft.tracking).assertEqual('123456789012')
        expect(result.draft.company).assertEqual('顺丰速运')
        expect(result.statusKnown).assertTrue()
        expect(result.draft.atStation).assertFalse()
        expect(result.draft.phone).assertEqual('0326')
      } finally { await pixels.release(); await src.release() }
    })
    it('screenshotDraftAndPrivacy', 0, () => {
      const h = new Ledger()
      const sample = MallScreenshot.parse(['订单编号：938373738737', '抖音商城', '中通快递', '运单号：772222223333',
        '已签收', '驿站代收，请凭码取件', '取件码：6-345 复制', '取件地点：北门菜鸟驿站', '收件人尾号：0246'])
      expect(h.visible().length).assertEqual(0)
      expect(sample.statusKnown && sample.draft.atStation).assertTrue()
      const p = h.manual(sample.draft)
      expect(p.shop).assertEqual('抖音商城')
      expect(p.channel).assertEqual('manual')
      expect(p.pickup_code).assertEqual('6-345')
      expect(p.location_name).assertEqual('北门菜鸟驿站')
      expect(p.phone_tail).assertEqual('0246')
      expect(h.active.length).assertEqual(0)
      mustFail(() => { h.manual(sample.draft) })
      sample.draft.tracking = '13912340000'
      mustFail(() => { h.manual(sample.draft) })
      const moving = MallScreenshot.parse(['订单号:20261200021', '收件人 139****0388', '快递员：13811225566',
        '快递公司：顺丰速运', '快递单号：SF 1234 5678 9012 复制', '派送中', '商品名称：折叠雨伞'])
      expect(moving.draft.atStation).assertFalse()
      expect(moving.statusKnown).assertTrue()
      expect(moving.draft.tracking).assertEqual('SF123456789012')
      expect(moving.draft.phone).assertEqual('0388')
      expect(moving.draft.title).assertEqual('折叠雨伞')
      expect(MallScreenshot.parse(['运 单 号', 'ST1000999900']).statusKnown).assertFalse()
      expect(MallScreenshot.parse(['圆通速递', 'YT1000999988', '复制', '快递员已取件']).draft.tracking).assertEqual('YT1000999988')
      const bad: string[][] = [['订单号：938534560001'], ['运单号：13811225566'], ['支付单号：230012345600'],
        ['运单号：YT123450000', '快递单号：SF88881111'], ['运单号：YT123450000', '本人已签收', '取件码：4-123'],
        ['运单号：YT123450000', '交易关闭'], ['运单号：YT123450000', '已签收', '旧取件码：1-345'], ['运单号：1234****0000'], []]
      bad.forEach((lines: string[]) => { mustFail(() => { MallScreenshot.parse(lines) }) })
    })
    it('refreshBudget', 0, () => {
      const list: Account[] = []
      const channels = ['jd','taobao','pdd']
      channels.forEach((channel: string) => {
        for (let i = 0; i < 3; i++) {
          const a = account(channel + i.toString())
          a.channel = channel
          list.push(a)
        }
      })
      const plan = new RefreshPlan(list, 0)
      expect(plan.order.length).assertEqual(9)
      expect(plan.order.slice(0, 3).join(',')).assertEqual('0,3,6')
      expect(plan.slot('jd', 0)).assertEqual(0)
      expect(plan.slot('jd', 0)).assertEqual(450)
      expect(plan.slot('taobao', 0)).assertEqual(0)
      expect(plan.budget(0)).assertEqual(15000)
      expect(plan.budget(17000)).assertEqual(1000)
      expect(plan.budget(19000)).assertEqual(0)
    })
    it('category', 0, () => {
      fixture.status.forEach((v: string[]) => { expect(Rules.classify(v[0], v[1], v[2])).assertEqual(v[3]) })
    })
    it('baseline', 0, () => {
      fixture.flow.forEach((v: string[]) => { expect(Rules.transition(v[0], v[1])).assertEqual(v[2]) })
      const h = new Ledger()
      const a = h.bind(account('test-1'), false)
      const s = new Shipment()
      s.tracking = 'JD123456'
      s.status = '本人签收'
      expect(h.ingest(a.client_account_id, [s]).dropped).assertEqual(1)
      expect(h.visible().length).assertEqual(0)
      s.status = '派送中'
      h.ingest(a.client_account_id, [s])
      expect(h.visible()[0].status_category).assertEqual('transit')
      s.status = '已签收'
      s.traces = ['驿站代收，请凭码取件']
      h.ingest(a.client_account_id, [s])
      const id = h.visible()[0].client_pkg_id
      expect(h.visible()[0].status_category).assertEqual('pending')
      h.code(id, 'manual-8')
      s.code = '222'
      s.status = '本人已取件'
      h.ingest(a.client_account_id, [s])
      expect(h.archived(id)?.picked_source).assertEqual('auto')
      expect(h.archived(id)?.pickup_code).assertEqual('manual-8')
      h.unbind(a.client_account_id)
      expect(h.visible()[0].status_category).assertEqual('picked')
    })
    it('correctAndRestoreWaybill', 0, () => {
      const h = new Ledger()
      const a = h.bind(account('test-2'), false)
      const s = new Shipment()
      s.tracking = 'JD1001223'
      s.status = '派送中'
      s.phone = '138****0037'
      h.ingest(a.client_account_id, [s])
      const id = h.visible()[0].client_pkg_id
      mustFail(() => { h.correct(id, '888') })
      h.correct(id, '13812340099')
      expect(h.local.get('mask/0099')).assertEqual('138****0099')
      h.ingest(a.client_account_id, [s])
      expect(h.parcel(id).phone_tail).assertEqual('0099')
      expect(h.local.get('original/' + id)).assertEqual('0037')
      h.correct(id, '0037')
      expect(h.local.has('correct/' + id)).assertFalse()
      s.phone = '0102'
      h.ingest(a.client_account_id, [s])
      expect(h.parcel(id).phone_tail).assertEqual('0102')
    })
    it('recipientPhone', 0, () => {
      fixture.recipient.forEach((v: string[]) => { expect(Rules.traceTail(v[0])).assertEqual(v[1]) })
    })
    it('tailsAndCarriers', 0, () => {
      fixture.carriers.forEach((v: string[]) => { expect(Rules.company(v[0])).assertEqual(v[1]) })
      fixture.phone.forEach((v: string[]) => {
        if (v[1] === null) { mustFail(() => { Rules.phone(v[0]) }) }
        else {
          const t = Rules.phone(v[0])
          expect(t.digits).assertEqual(v[1])
          expect(t.mask).assertEqual(v[2])
        }
      })
      expect(redact('收件 13812340037')).assertEqual('收件 尾号0037')
    })
    it('groupFiveHundredCachedRows', 0, () => {
      const h = new Ledger()
      for (let i = 0; i < 500; i++) {
        const p = new Parcel()
        p.client_pkg_id = i.toString()
        p.tracking_no = 'EH' + (800000 + i).toString()
        p.source_type = i % 13 === 0 ? 'manual' : 'channel'
        p.channel = i % 13 === 0 ? 'manual' : 'jd'
        p.status_category = 'pending'
        p.location_name = '地点' + (i % 11).toString()
        p.phone_tail = (1000 + i % 17).toString()
        p.updated_at = new Date((1800000000 + i * 299 % 500) * 1000).toISOString()
        h.parcels.set(p.client_pkg_id, p)
      }
      const order = ['loc_then_phone', 'phone_then_loc', 'flat']
      const samples: number[] = []
      const filter = new Filter()
      for (let step = 0; step < 24; step++) {
        const start = Date.now()
        const list = h.visible().filter((p: Parcel) => p.status_category === 'pending' && filter.matches(p))
        const groups = Rules.group(list, order[step % 3], h.phones)
        const duration = Date.now() - start
        const all = new Set<string>()
        groups.forEach((g: ParcelGroup) => g.items.forEach((p: Parcel) => { all.add(p.client_pkg_id) }))
        expect(all.size).assertEqual(500)
        expect(groups[0].items.length).assertEqual(39)
        if (step >= 3) { samples.push(duration) }
      }
      samples.sort((a: number, b: number) => a - b)
      hilog.info(0x0001, 'ExpressHubBench', '500 parcels x 21 p50=%{public}d p95=%{public}d max=%{public}d ms',
        samples[10], samples[19], samples[20])
    })
    it('groupAndPull', 0, () => {
      const p = Rules.manual(manual('SF123456'))
      const q = Parcel.clean(p)
      q.source_type = 'channel'
      q.location_name = '菜鸟驿站'
      fixture.groups.forEach((v: string[]) => {
        const out = Rules.group([q, p], v[0], new Map<string, PhoneProfile>())
        expect(out[0].title).assertEqual('手动添加的单号')
        expect(out[1].title).assertEqual(v[1])
        expect(out[1].children[0]?.title ?? '').assertEqual(v[2])
      })
      fixture.pull.forEach((v: (number | boolean)[]) => {
        const n = Rules.pull(v[0] as number)
        expect(Math.abs(n - (v[1] as number)) < 0.001).assertTrue()
        expect(n > 58).assertEqual(v[2])
      })
    })
    it('manualFlow', 0, () => {
      const h = new Ledger()
      const d = manual('JD 123456')
      d.atStation = false
      d.phone = '13812340037'
      const p = h.manual(d)
      const id = p.client_pkg_id
      expect(p.phone_tail).assertEqual('0037')
      expect(h.local.get('mask/0037')).assertEqual('138****0037')
      expect(JSON.stringify(new Batch(h).changes).includes('1381234')).assertFalse()
      mustFail(() => { h.manual(d) })
      mustFail(() => h.code(id, '  '))
      mustFail(() => h.code(id, '1'.repeat(21)))
      h.code(id, '22-45')
      h.pick(id)
      h.pick(id)
      expect(h.pickups.size).assertEqual(1)
      h.undo(id)
      expect(h.parcel(id).status_category).assertEqual('pending')
      const pending = new Batch(h)
      expect(pending.changes.packages.length).assertEqual(1)
      expect(pending.changes.pickup_records[0].deleted).assertEqual(1)
      h.clearArchive()
      expect(h.visible().length).assertEqual(1)
      h.deleteManual(id)
      expect(h.visible().length).assertEqual(0)
    })
    it('identityAndOrigin', 0, () => {
      const auth = sites(main)['taobao']
      expect(allowed(auth, 'https://auth.alipay.com/')).assertTrue()
      expect(readable(auth, 'https://auth.alipay.com/')).assertFalse()
      expect(readable(auth, 'https://AUTH.AliPay.COM/')).assertFalse()
      expect(readable(auth, 'https://auth.alipay.com:bad/')).assertFalse()
      const payment = manualSession(auth, 'unb=isolated-qa')
      payment.cookies[0].domain = '.AUTH.AliPay.COM'
      mustFail(() => { identity(auth, 'taobao', payment.cookies) })
      const site = sites(main)['jd']
      const c = manualSession(site, 'pt_pin=qa%20id; qa=contract')
      expect(allowed(site, 'https://jd.com.invalid/')).assertFalse()
      expect(allowed(site, 'http://m.jd.com/')).assertFalse()
      expect(allowed(site, 'https://m.jd.com:8000/')).assertFalse()
      expect(identity(site, 'jd', c.cookies)).assertEqual(digest('jd|qa id'))
      expect(header(site, c).includes('pt_pin=')).assertTrue()
      c.target = 'https://not-jd.invalid'
      mustFail(() => { header(site, c) })
      const h = new Ledger()
      const a = h.bind(account('1'), false)
      h.bind(account('2'), false)
      h.bind(account('3'), false)
      mustFail(() => { h.bind(account('1'), false) })
      mustFail(() => { h.bind(account('4'), false) })
      expect(h.bind(account('1'), true).client_account_id).assertEqual(a.client_account_id)
    })
    it('nestedShipmentsAndRepeatedTraceRows', 0, () => {
      const raw = decode(module.resourceManager.getRawFileContentSync('shipments.json'))
      const rows = Logistics.extract(raw)
      const list = new Map<string, Shipment>()
      rows.forEach((r: Shipment) => { list.set(r.tracking, r) })
      expect(rows.length).assertEqual(6)
      expect(list.get('YT700001')?.courier).assertEqual('圆通速递')
      expect(list.get('YT700001')?.traces[0].includes('驿站代收')).assertTrue()
      expect(list.get('SF700002')?.phone).assertEqual('5678')
      expect(list.get('SF700002')?.title).assertEqual('组合包裹乙')
      expect(list.get('SF700002')?.status).assertEqual('派送中')
      expect(list.get('JD700003')?.traces.length).assertEqual(2)
      expect(list.get('JD700003')?.traces[0].includes('本人已签收')).assertTrue()
      expect(list.get('JD700004')?.traces.length).assertEqual(1)
      expect(list.get('ST700005')?.code).assertEqual('')
      expect(list.get('ST700006')?.code).assertEqual('Z-9')
      expect(/13912345|13823450|NOT-A|OTHER|4070301/.test(JSON.stringify(rows))).assertFalse()
      const h = new Ledger()
      const id = h.bind(account('split'), false).client_account_id
      expect(h.ingest(id, rows).dropped).assertEqual(1)
      expect(h.visible().find((p: Parcel) => p.tracking_no === 'YT700001')?.phone_tail).assertEqual('9911')
      expect(h.visible().filter((p: Parcel) => p.status_category === 'transit').length).assertEqual(3)
    })
    it('logisticsParser', 0, () => {
      const raw = decode(module.resourceManager.getRawFileContentSync('logistics.json'))
      const rows = Logistics.extract(raw)
      expect(rows.length).assertEqual(3)
      expect(rows[0].phone).assertEqual('0037')
      expect(rows[0].code).assertEqual('8-123')
      expect(rows[1].tracking).assertEqual('YT0013378')
      expect(rows[1].phone).assertEqual('1111')
      expect(rows[2].pickedAt.endsWith('+08:00')).assertTrue()
      expect(Logistics.extract('{"orders":[]}').length).assertEqual(0)
    })
    it('assetStoreIsolation', 0, () => {
      const vault = new Vault('qa-' + uuid())
      const a = new Connection()
      const b = Connection.parse('https://example.org/', 'separate')
      expect(a.base).assertEqual('')
      expect(b.base).assertEqual('https://example.org/api/v1')
      mustFail(() => { Connection.parse('', '') })
      mustFail(() => { Connection.parse('https://key@example.org/', '') })
      mustFail(() => { Connection.parse('http://invalid.example', 'default') })
      const longValue = '双字节及表情📦'.repeat(300)
      try {
        vault.setSession(a.scope, 'qa1', longValue)
        expect(vault.session(a.scope, 'qa1') === longValue).assertTrue()
        expect(vault.session(b.scope, 'qa1')).assertEqual('')
        vault.setSession(a.scope, 'qa1', 'next')
        expect(vault.session(a.scope, 'qa1')).assertEqual('next')
      } finally { vault.setSession(a.scope, 'qa1') }
      expect(vault.hasSession(a.scope, 'qa1')).assertFalse()
    })
    it('encryptedDatabase', 0, async () => {
      const name = 'contract.db'
      let db = await Database.open(main, name)
      const scope = uuid()
      try {
        db.edit(scope, (h: Ledger) => { h.manual(manual('QA123456')) })
        mustFail(() => {
          db.edit(scope, (h: Ledger) => {
            h.manual(manual('QA223456'))
            h.manual(manual('QA123456'))
          })
        })
        await db.close()
        db = await Database.open(main, name)
        expect(db.snapshot(scope).visible().length).assertEqual(1)
        expect(db.snapshot('other').visible().length).assertEqual(0)
      } finally {
        await db.close()
        await relationalStore.deleteRdbStore(main, name)
      }
    })
  })
}
