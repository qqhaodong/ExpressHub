import { notificationManager } from '@kit.NotificationKit'
import { common } from '@kit.AbilityKit'
import { Ledger } from '../common/data/Ledger'
import { PhoneProfile } from '../common/data/Records'
import { modes, names, tabs, whenText } from '../common/data/Rules'
import { AppModel, problem } from '../common/ui/AppModel'
import { T } from '../common/ui/Tokens'
import { Action, BLUE, BORDER, Choice, EditField, GREEN, Hint, INK, MUTED, NAVY, PageHeader, PALE, RED, SUB, Tag, WHITE } from '../common/ui/Elements'

@ComponentV2
struct SwitchRow {
  @Require @Param m: AppModel
  @Param name: string = ''
  @Param title: string = ''
  @Param fallback: boolean = true
  build() {
    Row({ space: 8 }) {
      Text(this.title).fontSize(14).fontColor(INK).layoutWeight(1)
      Toggle({ type: ToggleType.Switch, isOn: this.m.hub.on(this.name, this.fallback) })
        .selectedColor(BLUE).onChange((value: boolean) => { this.m.setting(this.name, String(value)) }).id(this.name)
    }.width('100%').constraintSize({ minHeight: 50 })
  }
}

@ComponentV2
export struct Mine {
  @Require @Param m: AppModel
  @Builder
  link(icon: Resource, label: string, route: string, value: string = '', fg: string = BLUE) {
    Row({ space: 10 }) {
      Row() {
        Image(icon).width(17).height(17).colorFilter(fg)
      }.width(34).height(34).justifyContent(FlexAlign.Center).backgroundColor(PALE).borderRadius(11)
      Text(label).fontSize(14).fontWeight(FontWeight.Bold).fontColor(INK).layoutWeight(1)
      if (value) { Text(value).fontSize(12).fontColor(MUTED).maxLines(2).constraintSize({ maxWidth: '37%' }) }
      Image($r('app.media.chevron_right')).width(14).height(14).colorFilter(MUTED)
    }.width('100%').padding({ top: 13, bottom: 13, left: 14, right: 14 })
    .id(route).onClick(() => { this.m.route = route })
  }
  build() {
    Scroll() {
      Column({ space: 13 }) {
        Column() {
          this.link($r('app.media.people'), '手机号尾号与备注', 'phones', '自动识别 ' + this.m.hub.phones.size.toString() + ' 个')
          Divider().color(BORDER)
          this.link($r('app.media.sliders'), '分组上下级偏好', 'grouping', names[this.m.hub.mode(this.m.tab)], T.semanticPendingText)
          Divider().color(BORDER)
          this.link($r('app.media.refresh'), '后台刷新与本地通知', 'refresh', '', GREEN)
          Divider().color(BORDER)
          this.link($r('app.media.shield'), '数据同步与换机恢复', 'sync',
            this.m.syncing ? '同步中' : this.m.hasAPI ? whenText(this.m.hub.local.get('lastSync') ?? '') : '配置连接')
        }.width('100%').backgroundColor(WHITE).borderRadius(16)
        Column() {
          SwitchRow({ m: this.m, name: 'auto_refresh_on_open', title: '打开 App 立即自动刷新' })
          SwitchRow({ m: this.m, name: 'notify_on_pending', title: '新到取件本地通知提醒' })
          SwitchRow({ m: this.m, name: 'allow_pull_refresh', title: '允许下拉刷新' })
        }.width('100%').padding({ left: 14, right: 14, top: 5, bottom: 5 }).backgroundColor(WHITE).borderRadius(16)
        Column({ space: 9 }) {
          Text('已取件保留期限').fontSize(15).fontColor(INK).fontWeight(FontWeight.Bold)
          Row({ space: 8 }) {
            ForEach(['30', '90', '180'], (d: string) => {
              Choice({ title: d + ' 天', chosen: this.m.hub.pref('keep_days', '90') === d, tag: 'keep-' + d,
                tap: () => this.m.setting('keep_days', d) }).layoutWeight(1)
            }, (d: string) => d)
          }.width('100%')
          Text('仅处理已取件归档，不影响待取件或在途包裹。').fontSize(12).fontColor(MUTED)
        }.width('100%').padding(14).alignItems(HorizontalAlign.Start).backgroundColor(WHITE).borderRadius(16)
        Action({ title: '清空已取件记录（仅归档）', tag: 'clear-archive', secondary: true,
          destructive: true, icon: $r('app.media.trash'), tap: () => {
            this.m.ask('清空已取件记录', '清空将同步到同一同步键的所有设备，无法恢复。在途和待取件保持不变。', '清空归档',
              () => { this.m.edit((h: Ledger) => h.clearArchive(), '已清空归档') }, true)
          } })
      }.padding(14).width('100%')
    }.width('100%').height('100%').scrollBar(BarState.Off).align(Alignment.Top)
  }
}

@ComponentV2
export struct Preferences {
  @Require @Param m: AppModel
  @Local hidden: boolean = false
  @Local allowed: boolean = false
  aboutToAppear(): void {
    try { this.allowed = notificationManager.isNotificationEnabledSync() } catch (_) { this.allowed = false }
  }
  private async authorize(): Promise<void> {
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext
      await notificationManager.requestEnableNotification(ctx)
      this.allowed = await notificationManager.isNotificationEnabled()
    } catch (_) { this.m.show('请在系统设置里允许本地通知') }
  }
  private titleText(): string {
    return this.m.route === 'phones' ? '手机号尾号与备注' : this.m.route === 'grouping' ? '分组上下级偏好' : '后台刷新与本地通知'
  }
  @Builder
  phone(p: PhoneProfile) {
    Column({ space: 8 }) {
      Row({ space: 10 }) {
        Image($r('app.media.phone')).width(22).height(22).colorFilter(BLUE)
        Column({ space: 4 }) {
          Text(p.remark || '未设置备注').fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
          Text(this.m.hub.local.get('mask/' + p.phone_tail) || '尾号 ' + p.phone_tail).fontColor(SUB).fontSize(13)
        }.layoutWeight(1).alignItems(HorizontalAlign.Start)
        Tag({ label: p.source === 'manual' ? '手动维护' : '自动识别', fg: p.source === 'manual' ? BLUE : GREEN })
      }.width('100%')
      Row({ space: 12 }) {
        Text('修改备注').fontColor(BLUE).fontSize(13).height(36).id('remark-' + p.phone_tail)
          .onClick(() => this.m.present('remark', p.phone_tail))
        Blank()
        Text(p.hidden ? '恢复显示' : '隐藏此尾号').fontSize(13).fontColor(p.hidden ? BLUE : MUTED).height(36)
          .id('hide-' + p.phone_tail).onClick(() => {
            this.m.edit((h: Ledger) => h.editPhone(p.phone_tail, p.remark, !p.hidden), p.hidden ? '已恢复' : '已隐藏，包裹仍保留')
          })
      }.width('100%')
    }.backgroundColor(WHITE).padding(14).borderRadius(16).width('100%')
  }
  @Builder
  phones() {
    Hint({ text: '自动识别收件尾号，备注会显示在分组标题里。隐藏仅收起尾号标签，不删除包裹。个别包裹可在详情中纠正。' })
    ForEach(this.m.hub.tails(), (p: PhoneProfile) => { this.phone(p) }, (p: PhoneProfile) => JSON.stringify(p))
    if (this.m.hub.tails().length === 0) { Text('暂无可见尾号').fontColor(MUTED).fontSize(14).padding(16) }
    if (this.m.hub.tails(true).length) {
      Action({ title: this.hidden ? '收起已隐藏尾号' : '查看已隐藏尾号', tag: 'hidden-tails', secondary: true,
        tap: () => { this.hidden = !this.hidden } })
      if (this.hidden) {
        ForEach(this.m.hub.tails(true), (p: PhoneProfile) => { this.phone(p) }, (p: PhoneProfile) => JSON.stringify(p))
      }
    }
  }
  @Builder
  rule(title: string, name: string, inherit: boolean) {
    Column({ space: 10 }) {
      Text(title).fontColor(INK).fontSize(15).fontWeight(FontWeight.Bold)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(inherit ? modes.concat(['inherit']) : modes, (key: string) => {
          Choice({ title: names[key], compact: true, chosen: this.m.hub.pref(name, inherit ? 'inherit' : modes[0]) === key,
            tag: name + '-' + key, tap: () => this.m.setting(name, key) }).margin({ right: 7, bottom: 7 })
        }, (key: string) => key)
      }.width('100%')
    }.width('100%').padding(14).backgroundColor(WHITE).borderRadius(16).alignItems(HorizontalAlign.Start)
  }
  @Builder
  refresh() {
    Column() {
      SwitchRow({ m: this.m, name: 'bg_refresh_enabled', title: '后台定期刷新', fallback: false })
      SwitchRow({ m: this.m, name: 'wifi_only', title: '仅 Wi-Fi 自动刷新', fallback: false })
      SwitchRow({ m: this.m, name: 'auto_refresh_on_open', title: '打开时自动刷新' })
      SwitchRow({ m: this.m, name: 'allow_pull_refresh', title: '允许下拉刷新' })
    }.width('100%').padding(12).backgroundColor(WHITE).borderRadius(16)
    Hint({ text: '后台任务由系统择机执行。需要网页授权的账号，请在前台打开应用刷新。' })
    Column() {
      SwitchRow({ m: this.m, name: 'notify_on_pending', title: '新到站提醒' })
      SwitchRow({ m: this.m, name: 'notify_on_expired', title: '账号失效提醒' })
      SwitchRow({ m: this.m, name: 'notify_on_code', title: '取件码更新提醒', fallback: false })
      SwitchRow({ m: this.m, name: 'notify_on_fee', title: '轨迹出现收费提示', fallback: false })
      Action({ title: this.allowed ? '已允许本地通知' : '开启系统通知权限', secondary: true,
        icon: $r('app.media.bell'), disabled: this.allowed, tap: () => this.authorize() })
    }.width('100%').padding(12).backgroundColor(WHITE).borderRadius(16)
  }
  build() {
    Column() {
      PageHeader({ m: this.m, title: this.titleText() })
      Scroll() {
        Column({ space: 12 }) {
          if (this.m.route === 'phones') { this.phones() }
          else if (this.m.route === 'grouping') {
            this.rule('全局默认', 'group_rule', false)
            ForEach(tabs, (key: string) => { this.rule(names[key], 'group_rule_' + key, true) }, (key: string) => key)
          } else { this.refresh() }
        }.width('100%').padding(14)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }
}
