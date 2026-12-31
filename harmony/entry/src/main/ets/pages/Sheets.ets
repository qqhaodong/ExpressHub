import { Ledger } from '../common/data/Ledger'
import { Parcel } from '../common/data/Records'
import { modes, names, shoppingChannel, validated } from '../common/data/Rules'
import { AppModel, problem } from '../common/ui/AppModel'
import { Action, BLUE, BORDER, Choice, EditField, GREEN, Hint, INK, MUTED, NAVY, PAGE, PALE, RED, SUB, Tag, WHITE } from '../common/ui/Elements'
import { ManualForm, FilterForm } from './Forms'

const titles: Record<string, string> = {
  'menu': '快递菜单', 'group': '分组方式', 'manual': '手动添加快递单号', 'screenshot': '抖音商城截图导入', 'filter': '筛选快递',
  'codes': '取件码清单', 'remark': '修改尾号备注', 'rename': '修改账号备注', 'code': '填写取件码', 'correct': '纠正收件尾号'
}

@ComponentV2
export struct Sheets {
  @Require @Param m: AppModel
  @Param bottom: number = 0
  @Local value: string = ''
  @Local errorText: string = ''
  aboutToAppear(): void {
    const h = this.m.hub
    const id = this.m.target
    switch (this.m.sheet) {
      case 'code': this.value = h.parcels.get(id)?.pickup_code || ''; break
      case 'rename': this.value = h.accounts.get(id)?.remark_name || ''; break
      case 'remark': this.value = h.phones.get(id)?.remark || ''; break
      case 'correct': this.value = h.parcels.get(id)?.phone_tail || ''; break
    }
  }
  private titleText(): string {
    if (this.m.sheet === 'manual' && this.m.target) { return '编辑手动快递' }
    if (this.m.sheet === 'codes') { return '取件码清单 · ' + this.m.group.items.length.toString() + ' 件' }
    return titles[this.m.sheet] || ''
  }
  private save(): void {
    const id = this.m.target
    try {
      this.m.change((h: Ledger) => {
        switch (this.m.sheet) {
          case 'rename': h.rename(id, this.value); break
          case 'remark': h.editPhone(id, validated(this.value, 32, '备注', true), !!h.phones.get(id)?.hidden); break
          case 'code': h.code(id, this.value); break
          case 'correct': h.correct(id, this.value); break
        }
      })
      if (this.m.sheet === 'code') { this.m.tab = 'pending' }
      this.m.sheet = ''
      this.m.show('已保存')
    } catch (e) { this.errorText = problem(e) }
  }
  @Builder
  item(key: string, icon: Resource, name: string, desc: string, color: string) {
    Row({ space: 12 }) {
      Row() {
        Image(icon).width(21).height(21).colorFilter(color)
      }.width(43).height(43).borderRadius(13).backgroundColor(PALE).justifyContent(FlexAlign.Center)
      Column({ space: 5 }) {
        Text(name).fontColor(INK).fontSize(16).fontWeight(FontWeight.Bold)
        Text(desc).fontSize(12).fontColor(MUTED).maxLines(2)
      }.layoutWeight(1).alignItems(HorizontalAlign.Start)
      Image($r('app.media.chevron_right')).width(16).height(16).colorFilter(MUTED)
    }.width('100%').backgroundColor(WHITE).borderRadius(16).padding(14).id('menu-' + key)
    .onClick(() => {
      if (key === 'refresh') { this.m.sheet = ''; this.m.refresh('menu') }
      else { this.m.present(key) }
    })
  }
  @Builder
  editInput() {
    if (this.m.sheet === 'code') {
      Hint({ text: '请输入 1 至 20 个字符。手动填写的码在平台刷新时会保留。' })
    } else if (this.m.sheet === 'correct') {
      Hint({ text: '仅纠正这个包裹的收件尾号。可填 4 位尾号或 11 位手机号。' })
    } else if (this.m.sheet === 'remark') {
      Hint({ text: '尾号 ' + this.m.target + ' · 备注不能为空，保存后联动分组标题。' })
    }
    EditField({ value: this.value, tag: 'edit-field', hint: this.m.sheet === 'code' ? '请输入取件码' :
      this.m.sheet === 'correct' ? '请输入正确的收件尾号' : this.m.sheet === 'remark' ? '尾号备注，最多 32 字' : '备注名，最多 8 字',
      phone: this.m.sheet === 'correct', changed: (s: string) => { this.value = s; this.errorText = '' } })
    if (this.errorText) { Text(this.errorText).fontColor(RED).fontSize(13) }
    Action({ title: '保存', tag: 'edit-save', tap: () => this.save() })
  }
  @Builder
  codes() {
    Text(this.m.group.title + ' · 缺码包裹附带说明').fontColor(MUTED).fontSize(12)
    Action({ title: '复制整组', icon: $r('app.media.copy'), tag: 'copy-group',
      tap: () => this.m.copy(this.m.group.codes(), '整组取件码') })
    ForEach(this.m.group.items, (p: Parcel) => {
      Row({ space: 8 }) {
        Column({ space: 6 }) {
          Text(p.courier + ' · ' + p.tracking_no.slice(-4) + ' · ' + (p.phone_tail || '尾号未知'))
            .fontColor(SUB).fontSize(12)
          Text(p.pickup_code || '缺码，请到' + names[shoppingChannel(p)] + '确认').fontColor(p.pickup_code ? NAVY : MUTED)
            .fontSize(p.pickup_code ? 21 : 14).fontWeight(FontWeight.Bold)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (p.pickup_code) {
          Action({ title: '复制', compact: true, secondary: true, tap: () => this.m.copy(p.pickup_code, '取件码') })
        } else { Tag({ label: '去填码' }).onClick(() => this.m.present('code', p.client_pkg_id)) }
      }.backgroundColor(WHITE).borderRadius(14).padding(13).width('100%')
    }, (p: Parcel) => p.client_pkg_id)
  }
  @Builder
  content() {
    Column({ space: 11 }) {
      if (this.m.sheet === 'menu') {
        this.item('manual', $r('app.media.plus'), '添加快递', '选择购物渠道、填写单号或识别抖音截图', BLUE)
        this.item('filter', $r('app.media.filter'), '筛选快递', '按渠道、来源账号和手机号尾号多选', NAVY)
        this.item('refresh', $r('app.media.refresh'), '刷新快递', '更新全部账号的物流和同步记录', GREEN)
      } else if (this.m.sheet === 'manual' || this.m.sheet === 'screenshot') { ManualForm({ m: this.m }) }
      else if (this.m.sheet === 'filter') { FilterForm({ m: this.m }) }
      else if (this.m.sheet === 'codes') { this.codes() }
      else if (this.m.sheet === 'group') {
        Text('仅修改「' + names[this.m.tab] + '」分类。全局默认可在我的页面调整。').fontColor(MUTED).fontSize(12)
        ForEach(modes.concat(['inherit']), (key: string) => {
          Choice({ title: names[key], chosen: this.m.hub.pref('group_rule_' + this.m.tab, 'inherit') === key,
            tag: 'mode-' + key, tap: () => {
              this.m.setting('group_rule_' + this.m.tab, key)
              this.m.sheet = ''
            } })
        }, (key: string) => key)
      } else { this.editInput() }
    }.width('100%').alignItems(HorizontalAlign.Start)
  }
  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column().width('100%').height('100%').backgroundColor('#73081A40').onClick(() => { this.m.sheet = '' })
      Column({ space: 9 }) {
        Row().width(42).height(4).borderRadius(8).backgroundColor('#C6CDD8')
        Row() {
          Text(this.titleText()).layoutWeight(1).fontSize(19).fontWeight(FontWeight.Bold).fontColor(INK)
          Row() { Image($r('app.media.close')).width(16).height(16).colorFilter(MUTED) }
            .width(34).height(34).borderRadius(20).backgroundColor(BORDER).justifyContent(FlexAlign.Center)
            .accessibilityText('关闭').id('close-sheet').onClick(() => { this.m.sheet = '' })
        }.width('100%')
        Scroll() {
          this.content()
        }.width('100%').constraintSize({ maxHeight: '86%' }).scrollBar(BarState.Off).align(Alignment.Top)
      }.width('100%').constraintSize({ maxHeight: '93%' }).backgroundColor(PAGE)
      .padding({ top: 10, left: 18, right: 18, bottom: this.bottom + 16 })
      .borderRadius({ topLeft: 26, topRight: 26 }).onClick(() => {})
    }.width('100%').height('100%')
  }
}
