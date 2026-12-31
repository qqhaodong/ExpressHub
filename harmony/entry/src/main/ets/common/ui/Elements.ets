import { T } from './Tokens'
import { AppModel } from './AppModel'
import { Account, Parcel } from '../data/Records'
import { names, tabs } from '../data/Rules'

export const BLUE = T.brandPrimary
export const NAVY = T.navyBase
export const GOLD = T.goldChampagne
export const INK = T.neutralTextPrimary
export const SUB = T.neutralTextSecondary
export const MUTED = T.neutralTextTertiary
export const BORDER = T.neutralBorderLight
export const PAGE = T.neutralBgPage
export const WHITE = T.neutralBgCard
export const PALE = T.brandPrimaryBgSoft
export const GREEN = T.semanticSuccessText
export const RED = T.semanticDangerText

export const logos: Record<string, Resource> = {
  'jd': $r('app.media.channel_jd'), 'taobao': $r('app.media.channel_taobao'),
  '1688': $r('app.media.channel_1688'), 'pdd': $r('app.media.channel_pdd'),
  'douyin': $r('app.media.channel_douyin'), 'manual': $r('app.media.channel_manual')
}
export const large: Record<string, Resource> = {
  'jd': $r('app.media.channel_jd_large'), 'taobao': $r('app.media.channel_taobao_large'),
  '1688': $r('app.media.channel_1688_large'), 'pdd': $r('app.media.channel_pdd_large'),
  'douyin': $r('app.media.channel_douyin_large'), 'manual': $r('app.media.channel_manual_large')
}
const tabTitles: string[] = ['快递', '渠道', '我的']
const tabKeys: string[] = ['express', 'channel', 'mine']
const active: Resource[] = [$r('app.media.tab_express_active'), $r('app.media.tab_channel_active'), $r('app.media.tab_mine_active')]
const inactive: Resource[] = [$r('app.media.tab_express_normal'), $r('app.media.tab_channel_normal'), $r('app.media.tab_mine_normal')]

@ComponentV2
export struct Action {
  @Param title: string = ''
  @Param secondary: boolean = false
  @Param destructive: boolean = false
  @Param compact: boolean = false
  @Param disabled: boolean = false
  @Param icon: Resource | undefined = undefined
  @Param tag: string = ''
  @Event tap: () => void = () => {}

  private fg(): string {
    return this.disabled ? MUTED : this.secondary ? (this.destructive ? RED : SUB) : WHITE
  }
  build() {
    Button({ type: ButtonType.Normal }) {
      Row({ space: 5 }) {
        if (this.icon) { Image(this.icon).width(16).height(16).colorFilter(this.fg()).objectFit(ImageFit.Contain) }
        Text(this.title).fontColor(this.fg()).fontSize(this.compact ? 12 : 15).fontWeight(FontWeight.Bold)
          .maxLines(2).minFontSize(10).maxFontSize(this.compact ? 12 : 15)
      }
    }.height(this.compact ? 36 : 48).width(this.compact ? 'auto' : '100%')
    .backgroundColor(this.disabled ? BORDER : this.secondary ? T.neutralBgFill : this.destructive ? RED : BLUE)
    .padding({ left: this.compact ? 10 : 14, right: this.compact ? 10 : 14 })
    .borderRadius(this.compact ? 10 : 13).enabled(!this.disabled).id(this.tag || this.title)
    .accessibilityText(this.title).onClick(() => this.tap())
  }
}

@ComponentV2
export struct Tag {
  @Param label: string = ''
  @Param fg: string = BLUE
  @Param bg: string = PALE
  @Param textSize: number = 11
  @Param icon: Resource | undefined = undefined
  build() {
    Row({ space: 4 }) {
      if (this.icon) { Image(this.icon).width(this.textSize + 2).height(this.textSize + 2).colorFilter(this.fg) }
      Text(this.label).fontColor(this.fg).fontSize(this.textSize).fontWeight(FontWeight.Medium)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.padding({ left: 8, right: 8, top: 5, bottom: 5 }).backgroundColor(this.bg).borderRadius(8)
  }
}

@ComponentV2
export struct Choice {
  @Param title: string = ''
  @Param chosen: boolean = false
  @Param compact: boolean = false
  @Param tag: string = ''
  @Event tap: () => void = () => {}
  build() {
    Row({ space: 4 }) {
      if (this.chosen) { Image($r('app.media.check_circle')).width(14).height(14).colorFilter(BLUE) }
      Text(this.title).fontSize(13).fontWeight(FontWeight.Medium).fontColor(this.chosen ? BLUE : SUB)
        .maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
    }.width(this.compact ? 'auto' : '100%').constraintSize({ minHeight: this.compact ? 35 : 42 })
    .justifyContent(FlexAlign.Center).backgroundColor(this.chosen ? PALE : WHITE)
    .border({ width: 1, color: this.chosen ? BLUE : BORDER, radius: 10 })
    .padding({ left: 10, right: 10, top: 5, bottom: 5 }).onClick(() => this.tap())
    .id(this.tag || this.title).accessibilityText(this.title).accessibilityLevel('yes')
  }
}

@ComponentV2
export struct Hint {
  @Param text: string = ''
  @Param icon: Resource = $r('app.media.shield')
  @Param fg: string = T.brandPrimaryActive
  @Param bg: string = T.brandPrimaryBg
  build() {
    Row({ space: 8 }) {
      Image(this.icon).colorFilter(this.fg).width(16).height(16).margin({ top: 2 })
      Text(this.text).layoutWeight(1).fontColor(this.fg).fontSize(12).lineHeight(19)
    }.alignItems(VerticalAlign.Top).backgroundColor(this.bg).padding(12).borderRadius(13).width('100%')
  }
}

@ComponentV2
export struct EditField {
  @Param value: string = ''
  @Param hint: string = ''
  @Param tag: string = ''
  @Param secret: boolean = false
  @Param phone: boolean = false
  @Event changed: (v: string) => void = () => {}
  build() {
    TextInput({ text: this.value, placeholder: this.hint })
      .type(this.secret ? InputType.Password : this.phone ? InputType.PhoneNumber : InputType.Normal)
      .enableAutoFill(false).showPasswordIcon(false).height(48).width('100%').fontSize(14)
      .fontColor(INK).placeholderColor(T.neutralTextPlaceholder).backgroundColor(WHITE)
      .border({ width: 1, color: T.neutralBorderBlue, radius: 12 })
      .onChange((v: string) => this.changed(v)).id(this.tag || this.hint).accessibilityText(this.hint)
  }
}

@ComponentV2
export struct PageHeader {
  @Require @Param m: AppModel
  @Param title: string = ''
  @Param share: Parcel | undefined = undefined
  build() {
    Row() {
      Row() {
        Image($r('app.media.chevron_right')).rotate({ angle: 180 }).width(22).height(22).colorFilter(INK)
      }.height(46).width(54).justifyContent(FlexAlign.Center).onClick(() => this.m.back()).id('back').accessibilityText('返回')
      Text(this.title).layoutWeight(1).textAlign(TextAlign.Center).fontColor(INK).fontSize(17).fontWeight(FontWeight.Bold)
      if (this.share) {
        Text('分享').fontColor(BLUE).width(54).height(46).fontSize(14).id('share')
          .onClick(() => { if (this.share) { this.m.share(this.share) } })
      } else { Blank().width(54) }
    }.width('100%').backgroundColor(WHITE).height(52)
  }
}

@ComponentV2
export struct Overview {
  @Require @Param m: AppModel
  @Param top: number = 0
  private subtitle(): string {
    const h = this.m.hub
    if (this.m.root === 'mine') { return '数据安全与同步中心' }
    if (this.m.root === 'channel') { return h.active.length.toString() + ' 个已绑账号 · 每个账号独立存放登录凭证' }
    if (this.m.refreshing) { return this.m.trigger === 'open' ? '正在自动更新 · 仍可浏览本机记录' : '正在刷新 · 列表可继续查看' }
    if (this.m.filter.active) { return '已筛选 · 共 ' + h.visible().filter((p: Parcel) => this.m.filter.matches(p)).length.toString() + ' 件包裹' }
    const n = this.m.failures().length
    if (n) { return (h.active.length - n).toString() + ' 个账号正常 · ' + n.toString() + ' 个需处理' }
    if (this.m.tab === 'picked') { return '只记录绑定后完成的取件 · 保留 ' + h.pref('keep_days', '90') + ' 天' }
    if (this.m.tab === 'transit') { return '包裹到站后自动归入待取件' }
    return h.active.length ? h.active.length.toString() + ' 个已绑定账号 · ' + names[h.mode(this.m.tab)] : '把不同渠道的快递放在一起'
  }
  private stat(index: number): string {
    const h = this.m.hub
    if (index === 3) { return (h.active.length - this.m.failures().length).toString() + '/' + h.active.length.toString() }
    return h.visible().filter((p: Parcel) => p.status_category === tabs[index] &&
      (this.m.root !== 'express' || this.m.filter.matches(p))).length.toString()
  }
  build() {
    Column({ space: 14 }) {
      Row({ space: 10 }) {
        Column({ space: 5 }) {
          Text(this.m.root === 'channel' ? '渠道账号' : this.m.root === 'mine' ? '我的' : '快递聚合')
            .fontColor(WHITE).fontWeight(FontWeight.Bold).fontSize(24)
          Text(this.subtitle()).fontColor('#DAFFFFFF').fontSize(11).maxLines(2)
        }.alignItems(HorizontalAlign.Start).layoutWeight(1)
        if (this.m.root === 'express') {
          Row({ space: 6 }) {
            Image($r('app.media.menu')).colorFilter(T.goldLight).width(15).height(15)
            Text('菜单').fontSize(13).fontWeight(FontWeight.Bold).fontColor(WHITE)
          }.backgroundColor('#23FFFFFF').border({ width: 1, radius: 24, color: '#47FFFFFF' })
          .padding({ left: 14, right: 14, top: 9, bottom: 9 }).id('menu').accessibilityText('菜单')
          .onClick(() => this.m.present('menu'))
        }
      }.width('100%')
      if (this.m.root === 'mine') {
        Row({ space: 11 }) {
          Image($r('app.media.shield')).width(30).height(30).colorFilter(GOLD)
          Column({ space: 5 }) {
            Text('登录凭证仅存本机').fontWeight(FontWeight.Bold).fontColor(WHITE).fontSize(14)
            Text(this.m.hasAPI ? '仅同步业务记录 · 本机待同步 ' + this.m.hub.queued.toString() + ' 条' : '记录保存在本机，可按需配置同步')
              .fontColor('#DEFFFFFF').fontSize(12)
          }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        }.width('100%').padding(14).border({ width: 1, radius: 16, color: '#25FFFFFF' }).backgroundColor('#1AFFFFFF')
      } else {
        Row() {
          ForEach(['待取件', '在途', '绑定后已取', '正常账号'], (label: string, index: number) => {
            if (index !== 0) { Divider().vertical(true).height(34).color('#30FFFFFF') }
            Column({ space: 4 }) {
              Text(this.stat(index)).fontSize(23).fontWeight(FontWeight.Bold).fontColor(index === 0 ? GOLD : WHITE)
              Text(label).fontSize(11).fontColor('#DDFFFFFF')
            }.layoutWeight(1).onClick(() => {
              this.m.root = index < 3 ? 'express' : 'channel'
              if (index < 3) { this.m.tab = tabs[index] }
            })
          }, (title: string) => title)
        }.width('100%').padding({ top: 11, bottom: 11 }).border({ width: 1, radius: 16, color: '#25FFFFFF' })
        .backgroundColor('#1AFFFFFF')
      }
    }.width('100%').padding({ top: this.top + 13, bottom: 18, left: 17, right: 17 })
    .backgroundColor(NAVY).backgroundImage($r('app.media.bg_finance_header')).backgroundImageSize(ImageSize.Cover)
    .borderRadius({ bottomLeft: 24, bottomRight: 24 }).clip(true)
  }
}

@ComponentV2
export struct TabStrip {
  @Require @Param m: AppModel
  @Param bottom: number = 0
  build() {
    Row() {
      ForEach(tabKeys, (key: string, i: number) => {
        Column({ space: 4 }) {
          Image(this.m.root === key ? active[i] : inactive[i]).width(22).height(22)
          Text(tabTitles[i]).fontSize(11).fontWeight(this.m.root === key ? FontWeight.Bold : FontWeight.Regular)
            .fontColor(this.m.root === key ? BLUE : MUTED)
        }.layoutWeight(1).padding({ top: 9, bottom: 9 }).onClick(() => { this.m.root = key })
        .id('tab-' + key).accessibilityText(tabTitles[i])
      }, (key: string) => key)
    }.width('100%').padding({ bottom: this.bottom }).backgroundColor(WHITE)
  }
}
