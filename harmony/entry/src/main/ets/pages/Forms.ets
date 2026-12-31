import { Account, Parcel, PhoneProfile } from '../common/data/Records'
import { Ledger } from '../common/data/Ledger'
import { MallScreenshot } from '../common/data/MallScreenshot'
import { chooseOrder } from './ScreenshotPicker'
import { Filter, names, platforms, manualSource, shoppingChannel, shoppingSources, Manual, Problem, Rules } from '../common/data/Rules'
import { AppModel, problem } from '../common/ui/AppModel'
import { Action, BLUE, Choice, EditField, GREEN, INK, logos, MUTED, RED, SUB, Tag, WHITE } from '../common/ui/Elements'

@ComponentV2
export struct ManualForm {
  @Require @Param m: AppModel
  @Local tracking: string = ''
  @Local courier: string = ''
  @Local title: string = ''
  @Local station: boolean = true
  @Local code: string = ''
  @Local location: string = ''
  @Local phone: string = ''
  @Local errorText: string = ''
  @Local changeCarrier: boolean = false
  @Local source: string = ''
  @Local choosing: boolean = false
  @Local screenshot: boolean = false
  @Local reading: boolean = false
  @Local ready: boolean = false
  @Local unknown: boolean = false
  private typed: Manual = new Manual()
  private shown: boolean = false

  aboutToAppear(): void {
    this.shown = true
    this.screenshot = this.m.sheet === 'screenshot'
    const p = this.m.hub.parcels.get(this.m.target)
    if (!p) { return }
    this.source = manualSource(p)
    this.tracking = p.tracking_no
    this.courier = p.courier
    this.title = p.title
    this.station = p.status_category === 'pending'
    this.location = ['暂无物流位置', '取件地点待补充'].includes(p.location_name) ? '' : p.location_name
    this.phone = p.phone_tail
    this.code = p.pickup_code
    this.changeCarrier = p.courier !== Rules.company(p.tracking_no)
  }
  aboutToDisappear(): void { this.shown = false }
  private fields(): Manual {
    const d = new Manual()
    d.tracking = this.tracking
    d.company = this.changeCarrier ? this.courier : ''
    d.atStation = this.station
    d.title = this.title
    d.code = this.code
    d.location = this.location
    d.phone = this.phone
    d.source = this.source
    d.fromImage = this.screenshot
    return d
  }
  private load(d: Manual): void {
    this.tracking = d.tracking
    this.courier = d.company
    this.changeCarrier = !!d.company
    this.station = d.atStation
    this.title = d.title
    this.code = d.code
    this.location = d.location
    this.phone = d.phone
    this.source = d.source
    this.choosing = false
    this.errorText = ''
  }
  private mode(image: boolean): void {
    if (this.reading || this.screenshot === image) { return }
    if (image) { this.typed = this.fields() }
    else { this.load(this.typed) }
    this.screenshot = image
    this.ready = false
    this.unknown = false
    this.errorText = ''
    this.choosing = false
  }
  private async selectImage(): Promise<void> {
    if (this.reading) { return }
    this.reading = true
    this.errorText = ''
    try {
      const ctx = this.getUIContext().getHostContext()
      if (!ctx) { throw new Problem('请返回当前页面再选择截图') }
      const result: MallScreenshot | undefined = await chooseOrder(ctx)
      if (!result || !this.shown) { return }
      this.load(result.draft)
      this.ready = true
      this.unknown = !result.statusKnown
    } catch (e) {
      this.ready = false
      this.errorText = e instanceof Problem ? e.message : '无法在本机读取图片，请选择清晰的物流截图或手动填写。'
    } finally { this.reading = false }
  }
  private save(): void {
    if (this.reading || this.unknown || (this.screenshot && !this.ready)) { return }
    try {
      const d = this.fields()
      let id = ''
      this.m.change((h: Ledger) => { id = h.manual(d, this.m.target).client_pkg_id })
      this.m.tab = this.station ? 'pending' : 'transit'
      this.m.filter = new Filter()
      this.m.root = 'express'
      this.m.detail(id)
      this.m.show('已保存手动单号')
    } catch (e) { this.errorText = problem(e) }
  }
  @Builder
  label(s: string) { Text(s).fontSize(13).fontWeight(FontWeight.Bold).fontColor(INK) }
  build() {
    Column({ space: 11 }) {
      if (!this.m.target) {
        Row({ space: 9 }) {
          Choice({ title: '手动填写', tag: 'mode-manual', chosen: !this.screenshot, tap: () => this.mode(false) }).layoutWeight(1)
          Choice({ title: '抖音截图识别', tag: 'mode-screenshot', chosen: this.screenshot, tap: () => this.mode(true) }).layoutWeight(1)
        }.width('100%')
      }
      if (this.screenshot) {
        Text('从抖音商城「订单详情 → 查看物流」选择含运单号的截图。图片只在本机识别，核对后以手动单保存。')
          .fontColor(MUTED).fontSize(12).lineHeight(18)
        Action({ title: this.reading ? '正在本机识别…' : '选择订单或物流截图', tag: 'mall-select-image',
          disabled: this.reading, tap: () => { this.selectImage() } })
      } else {
        Text('可输入 4 位尾号或 11 位手机号，仅尾号同步到服务器').fontColor(MUTED).fontSize(12).lineHeight(18)
      }
      if (!this.screenshot || this.ready) { this.editor() }
      if (this.errorText) { Text(this.errorText).fontColor(RED).fontSize(13).id('manual-error') }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  @Builder
  editor() {
      Choice({ title: '购物渠道  ' + (names[this.source] || '请选择（选填）'), tag: 'source-picker', chosen: this.choosing,
        tap: () => { this.choosing = !this.choosing } })
      if (this.choosing) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(shoppingSources, (key: string) => {
            Choice({ title: names[key], compact: true, tag: 'source-' + key, chosen: this.source === key,
              tap: () => { this.source = key; this.choosing = false } }).margin({ right: 7, bottom: 7 })
          }, (key: string) => key)
          if (!this.screenshot) {
            Choice({ title: '不指定', compact: true, tag: 'source-none', chosen: !this.source,
              tap: () => { this.source = ''; this.choosing = false } })
          }
        }.width('100%')
      }
      this.label('快递单号 *')
      EditField({ value: this.tracking, hint: '请输入至少 6 位单号', tag: 'manual-tracking',
        changed: (s: string) => { this.tracking = s; this.errorText = '' } })
      Row() {
        Text('自动识别 · ' + Rules.company(this.tracking)).fontColor(GREEN).fontSize(12)
        Blank()
        Tag({ label: this.changeCarrier ? '恢复自动识别' : '修改快递公司' }).onClick(() => {
          this.changeCarrier = !this.changeCarrier
          this.courier = this.changeCarrier ? Rules.company(this.tracking) : ''
        })
      }.width('100%')
      if (this.changeCarrier) {
        EditField({ value: this.courier, hint: '输入快递公司', tag: 'manual-company', changed: (s: string) => { this.courier = s } })
      }
      this.label(this.unknown ? '未能确认物流状态，请选择' : '当前状态')
      Row({ space: 10 }) {
        Choice({ title: '已到驿站', tag: 'station', chosen: !this.unknown && this.station,
          tap: () => { this.unknown = false; this.station = true; this.errorText = '' } }).layoutWeight(1)
        Choice({ title: '还在路上', tag: 'transit', chosen: !this.unknown && !this.station,
          tap: () => { this.unknown = false; this.station = false; this.errorText = '' } }).layoutWeight(1)
      }.width('100%')
      Row({ space: 10 }) {
        if (this.station) {
          EditField({ value: this.code, hint: '取件码 *', tag: 'manual-code',
            changed: (s: string) => { this.code = s; this.errorText = '' } }).layoutWeight(1)
        }
        EditField({ value: this.location, hint: this.station ? '取件地点' : '当前或预计地点（选填）',
          tag: 'manual-location', changed: (s: string) => { this.location = s } }).layoutWeight(1)
      }.width('100%')
      EditField({ value: this.title, hint: '商品名称或备注（选填）', tag: 'manual-title', changed: (s: string) => { this.title = s } })
      this.label('收件手机号尾号')
      if (this.m.hub.tails().length) {
        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(this.m.hub.tails(), (t: PhoneProfile) => {
            Choice({ title: ((t.remark || '') + ' ' + t.phone_tail).trim(), compact: true, chosen: this.phone === t.phone_tail,
              tap: () => { this.phone = t.phone_tail; this.errorText = '' } }).margin({ right: 7, bottom: 6 })
          }, (t: PhoneProfile) => JSON.stringify(t))
        }.width('100%')
      }
      EditField({ value: this.phone, hint: '4 位尾号或 11 位手机号（选填）', tag: 'manual-phone', phone: true,
        changed: (s: string) => { this.phone = s; this.errorText = '' } })
      Action({ title: this.screenshot ? '核对无误，保存包裹' : '保存并查看这个包裹', tag: 'manual-save',
        disabled: this.reading || this.unknown, tap: () => this.save() })
  }
}

@ComponentV2
export struct FilterForm {
  @Require @Param m: AppModel
  @Local filter: Filter = new Filter()

  aboutToAppear(): void { this.filter = this.m.filter.copy() }
  private sources(): string[] {
    const shown: string[] = this.m.hub.visible().map((p: Parcel) => shoppingChannel(p))
    return shoppingSources.filter((id: string) => platforms.includes(id) || this.filter.channel.includes(id) || shown.includes(id)).concat(['manual'])
  }
  private toggle(kind: string, value: string): void {
    const next = this.filter.copy()
    const list = kind === 'channel' ? next.channel : kind === 'account' ? next.account : next.tail
    const index = list.indexOf(value)
    if (index >= 0) { list.splice(index, 1) }
    else { list.push(value) }
    this.filter = next
  }
  private options(): string[] {
    const ids = new Set<string>()
    this.m.hub.active.forEach((a: Account) => ids.add(a.client_account_id))
    this.m.hub.visible().forEach((p: Parcel) => ids.add(p.account_client_id))
    return Array.from(ids)
  }
  private accountName(id: string): string {
    if (id === 'manual') { return '手动添加' }
    const a = this.m.hub.accounts.get(id)
    return a ? names[a.channel] + ' · ' + a.remark_name : '已解绑 · ' + id.slice(-4)
  }
  private tails(): string[] {
    const visible = this.m.hub.tails().map((p: PhoneProfile) => p.phone_tail)
    if (this.m.hub.visible().some((p: Parcel) => !p.phone_tail)) { visible.push('') }
    return visible
  }
  private matches(): number {
    return this.m.hub.visible().filter((p: Parcel) => this.filter.matches(p)).length
  }
  build() {
    Column({ space: 12 }) {
      Text('已匹配 ' + this.matches().toString() + ' 件包裹').fontSize(14).fontColor(BLUE).fontWeight(FontWeight.Bold).id('matches')
      EditField({ value: this.filter.query, hint: '搜索商品、单号、取件码或地点', tag: 'keyword', changed: (v: string) => {
        const next = this.filter.copy()
        next.query = v
        this.filter = next
      } })
      Text('渠道 · 可多选').fontColor(INK).fontSize(14).fontWeight(FontWeight.Bold)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.sources(), (key: string) => {
          Choice({ title: key === 'manual' ? '全部手动单' : names[key], compact: true, chosen: this.filter.channel.includes(key), tag: 'filter-' + key,
            tap: () => this.toggle('channel', key) }).margin({ right: 7, bottom: 7 })
        }, (key: string) => key)
      }.width('100%')
      Text('来源账号 · 可多选').fontColor(INK).fontSize(14).fontWeight(FontWeight.Bold)
      if (!this.options().length) { Text('暂无来源账号').fontSize(12).fontColor(MUTED) }
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.options(), (id: string) => {
          Choice({ title: this.accountName(id), compact: true, chosen: this.filter.account.includes(id),
            tap: () => this.toggle('account', id) }).margin({ right: 7, bottom: 7 })
        }, (id: string) => id)
      }.width('100%')
      Text('手机尾号 · 可多选').fontColor(INK).fontSize(14).fontWeight(FontWeight.Bold)
      if (!this.tails().length) { Text('暂无尾号').fontSize(12).fontColor(MUTED) }
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.tails(), (tail: string) => {
          Choice({ title: tail ? ((this.m.hub.phones.get(tail)?.remark || '') + ' ' + tail).trim() : '待确认', compact: true, chosen: this.filter.tail.includes(tail), tag: 'filter-tail-' + tail,
            tap: () => this.toggle('tail', tail) }).margin({ right: 7, bottom: 7 })
        }, (tail: string) => tail)
      }.width('100%')
      Row({ space: 9 }) {
        Action({ title: '重置', secondary: true, tap: () => { this.filter = new Filter() } }).layoutWeight(1)
        Action({ title: '查看 ' + this.matches().toString() + ' 件', tag: 'apply-filter', tap: () => {
          this.m.filter = this.filter.copy()
          this.m.sheet = ''
        } }).layoutWeight(2)
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
}
