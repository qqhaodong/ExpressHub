import { AppModel } from '../common/ui/AppModel'
import { Ledger } from '../common/data/Ledger'
import { Parcel, Pickup } from '../common/data/Records'
import { names, manualSource, platforms, shoppingChannel, sourceLogo, whenText } from '../common/data/Rules'
import { Action, BLUE, BORDER, GOLD, Hint, INK, large, MUTED, NAVY, PageHeader, SUB, Tag, WHITE } from '../common/ui/Elements'

@ComponentV2
export struct Detail {
  @Require @Param m: AppModel
  @Local deleting: boolean = false
  private timeout: number = 0
  @Computed
  get parcel(): Parcel | undefined { return this.m.hub.visible().find((p: Parcel) => p.client_pkg_id === this.m.selected) }
  @Computed
  get record(): Pickup | undefined { return this.m.hub.archived(this.m.selected) }
  aboutToDisappear(): void { clearTimeout(this.timeout) }

  private remove(): void {
    if (!this.deleting) {
      this.deleting = true
      this.timeout = setTimeout(() => { this.deleting = false }, 3500)
    } else {
      clearTimeout(this.timeout)
      if (this.m.edit((h: Ledger) => h.deleteManual(this.m.selected), '单号已删除')) { this.m.route = '' }
    }
  }
  private mark(): void {
    const undo = !!this.record
    if (this.m.edit((h: Ledger) => {
      if (undo) { h.undo(this.m.selected) } else { h.pick(this.m.selected) }
    }, undo ? '已恢复至待取件' : '已归档，可在详情中撤回')) {
      this.m.tab = undo ? 'pending' : 'picked'
    }
  }
  @Builder
  line(label: string, text: string, copy: string = '') {
    Row({ space: 6 }) {
      Text(label).fontColor(MUTED).fontSize(13)
      Text(text || '待补充').fontSize(13).fontWeight(FontWeight.Medium).fontColor(INK).textAlign(TextAlign.End).layoutWeight(1)
      if (copy) { Tag({ label: '复制' }).onClick(() => this.m.copy(copy, label)).id('copy-' + label) }
    }.width('100%').constraintSize({ minHeight: 34 })
  }
  @Builder
  hero(p: Parcel) {
    Column({ space: 10 }) {
      Row() {
        Text(this.record ? '取件时间' : p.status_category === 'transit' ? '预计到达' : '驿站取件码').fontSize(13)
          .fontColor(GOLD).fontWeight(FontWeight.Bold)
        Blank()
        if (p.pickup_code) {
          Tag({ label: '复制取件码', fg: GOLD, bg: '#24FFFFFF' }).onClick(() => this.m.copy(p.pickup_code, '取件码')).id('copy-code')
        }
      }.width('100%')
      Text(this.record ? whenText(this.record.picked_at) : p.status_category === 'transit' ? p.eta_text || '等待物流更新' : p.pickup_code || '暂无取件码')
        .fontColor(WHITE).fontSize(40).minFontSize(20).maxFontSize(40).fontWeight(FontWeight.Bolder).maxLines(2)
        .width('100%').id('detail-headline')
      Text((p.location_name || '地点待确认') + ' · ' + (p.phone_tail ? '尾号 ' + p.phone_tail : '尾号待确认'))
        .fontSize(15).fontColor(WHITE).fontWeight(FontWeight.Bold)
      Text(this.record ? (this.record.picked_source === 'manual' ? '手动标记' : '自动识别') +
        (this.record.time_source === 'device' ? ' · 本机记录时间' : ' · 平台签收时间') :
        p.code_source === 'manual' ? '用户手动填写 · 平台刷新保留此码' : p.location_addr || p.status_label)
        .fontSize(12).fontColor('#D8FFFFFF')
    }.width('100%').alignItems(HorizontalAlign.Start).padding(18).backgroundColor(NAVY)
    .backgroundImage($r('app.media.bg_finance_header')).backgroundImageSize(ImageSize.Cover).borderRadius(20).clip(true)
    .shadow({ color: '#260B1F4B', radius: 14, offsetY: 7 })
  }
  private history(p: Parcel): string[] {
    const values = this.m.hub.history(p.client_pkg_id).slice()
    if (!values.length && p.latest_trace) { values.push(p.latest_trace) }
    if (!values.length) { values.push(p.source_type === 'manual' ? '手动单号不自动查询物流。' : '平台尚未返回完整轨迹') }
    if (this.record) { values.unshift(whenText(this.record.picked_at) + '  已取件') }
    return values
  }
  @Builder
  trace(p: Parcel) {
    Column({ space: 12 }) {
      Text('物流轨迹').fontColor(INK).fontSize(15).fontWeight(FontWeight.Bold)
      ForEach(this.history(p), (v: string, i: number) => {
        Row({ space: 10 }) {
          Row().width(9).height(9).borderRadius(5).backgroundColor(i === 0 ? BLUE : BORDER).margin({ top: 5 })
          Text(v).layoutWeight(1).fontSize(13).fontColor(i === 0 ? INK : MUTED).lineHeight(20)
        }.width('100%').alignItems(VerticalAlign.Top)
      }, (v: string, i: number) => i.toString() + v)
    }.width('100%').backgroundColor(WHITE).padding(14).borderRadius(16).alignItems(HorizontalAlign.Start)
  }
  @Builder
  bodyView(p: Parcel) {
    Column({ space: 14 }) {
      Row({ space: 11 }) {
        Image(large[sourceLogo(p)]).width(46).height(46)
        Column({ space: 5 }) {
          Text(p.title || p.tracking_no).fontSize(16).fontColor(INK).fontWeight(FontWeight.Bold).maxLines(3)
          Text([names[shoppingChannel(p)], this.m.hub.owner(p), manualSource(p) ? '' : p.shop].filter((s: string) => !!s).join(' · ')).fontColor(MUTED).fontSize(12)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      }.width('100%')
      this.hero(p)
      if (!this.record && (p.status_category === 'pending' || p.source_type === 'manual')) {
        Row({ space: 9 }) {
          if (!p.pickup_code && platforms.includes(p.channel)) {
            Action({ title: '去官方确认', icon: $r('app.media.link'), tap: () => this.m.official(p.channel) }).layoutWeight(1)
          }
          Action({ title: p.status_category === 'transit' ? '已到站，补填取件码' : p.pickup_code ? '修改取件码' : '手动填码',
            tag: 'change-code', secondary: true, tap: () => this.m.present('code', p.client_pkg_id) }).layoutWeight(1)
        }.width('100%')
      }
      Column({ space: 6 }) {
        Text('包裹与账号归属').fontSize(15).fontColor(INK).fontWeight(FontWeight.Bold)
        this.line('来源渠道及账号', names[shoppingChannel(p)] + ' · ' + this.m.hub.owner(p))
        Divider().color(BORDER)
        this.line('快递单号', p.courier + ' ' + p.tracking_no, p.tracking_no)
        this.line('收件手机号尾号', (p.phone_tail || '待确认') +
          (this.m.hub.local.has('correct/' + p.client_pkg_id) ? '（手动纠正）' :
          this.m.hub.local.has('fallback/' + p.client_pkg_id) ? '（账号尾号推断）' : ''))
        this.line(p.status_category === 'transit' ? '当前 / 预计' : '取件地点', p.location_name, p.location_name && !['取件地点待补充', '暂无物流位置'].includes(p.location_name) ? p.location_name : '')
        if (p.location_addr) { this.line('详细地址', p.location_addr, p.location_addr) }
        if (!this.record) {
          Text('尾号有误？ 手动纠正').fontSize(12).fontColor(SUB).height(36).id('correct-tail')
            .onClick(() => this.m.present('correct', p.client_pkg_id))
          if (this.m.hub.local.has('correct/' + p.client_pkg_id) && this.m.hub.local.has('original/' + p.client_pkg_id)) {
            Text('恢复面单尾号 ' + this.m.hub.local.get('original/' + p.client_pkg_id)).fontSize(12).fontColor(BLUE).height(32)
              .onClick(() => this.m.edit((h: Ledger) => h.correct(p.client_pkg_id, h.local.get('original/' + p.client_pkg_id) || '')))
          }
        }
      }.width('100%').backgroundColor(WHITE).borderRadius(16).padding(14).alignItems(HorizontalAlign.Start)
      this.trace(p)
      if (p.source_type === 'manual') {
        if (!this.record) {
          Action({ title: '编辑手动单号', secondary: true, tag: 'edit-manual', tap: () => this.m.present('manual', p.client_pkg_id) })
        }
        Action({ title: this.deleting ? '再次点击确认删除' : '删除此单号', icon: $r('app.media.trash'),
          secondary: true, destructive: true, tag: 'delete-manual', tap: () => this.remove() })
      } else if (platforms.includes(p.channel)) {
        Action({ title: '打开' + names[p.channel], secondary: true, icon: $r('app.media.link'), tap: () => this.m.official(p.channel) })
      }
    }.width('100%').alignItems(HorizontalAlign.Start).padding(16)
  }
  build() {
    Column() {
      PageHeader({ m: this.m, title: '包裹详情', share: this.parcel })
      if (this.parcel) {
        Scroll() {
          // @Builder arguments passed by value capture the original object. Recreate only
          // this record's body when a database commit changes its visible values.
          Column() {
            ForEach([this.parcel], (p: Parcel) => {
              this.bodyView(p)
            }, (p: Parcel) => JSON.stringify(p))
          }.width('100%')
        }.width('100%').layoutWeight(1).scrollBar(BarState.Off).align(Alignment.Top)
        Column() {
          Action({ title: this.record ? '撤回到待取件' : '我已取件', secondary: !!this.record,
            tag: this.record ? 'undo' : 'pick', icon: $r('app.media.check_circle'), tap: () => this.mark() })
        }.width('100%').padding({ left: 16, right: 16, top: 9, bottom: 9 }).backgroundColor(WHITE)
      } else { Hint({ text: '本机暂无该记录，可能已删除或超过保留期限。' }).margin(16) }
    }.width('100%').height('100%')
  }
}
