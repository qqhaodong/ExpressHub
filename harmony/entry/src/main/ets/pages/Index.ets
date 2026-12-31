import { common } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'
import { AppModel } from '../common/ui/AppModel'
import { Action, BLUE, INK, NAVY, Overview, PAGE, RED, TabStrip, WHITE } from '../common/ui/Elements'
import { Detail } from './Detail'
import { Mine, Preferences } from './Settings'
import { ConnectionPage } from './ConnectionPage'
import { Sheets } from './Sheets'
import { Home } from './Home'
import { ChannelList, LoginPanel } from './Channels'

@Entry
@ComponentV2
struct Index {
  @Local m: AppModel = new AppModel()
  @Local top: number = 30
  @Local bottom: number = 12
  private win?: window.Window

  private ctx(): common.UIAbilityContext { return this.getUIContext().getHostContext() as common.UIAbilityContext }
  aboutToAppear(): void {
    this.m.start(this.ctx())
    this.attachWindow()
  }
  aboutToDisappear(): void { this.m.stop() }
  onPageShow(): void { this.m.foreground() }
  onBackPress(): boolean { return this.m.back() }
  private async attachWindow(): Promise<void> {
    try {
      this.win = await window.getLastWindow(this.ctx())
      await this.win.setWindowLayoutFullScreen(true)
      const system = this.win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
      const nav = this.win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
      this.top = this.getUIContext().px2vp(system.topRect.height)
      this.bottom = Math.max(8, this.getUIContext().px2vp(nav.bottomRect.height))
      this.statusBar()
    } catch (_) { return }
  }
  @Monitor('m.route', 'm.browser.mode')
  statusBar(): void {
    const light = !this.m.route && this.m.browser.mode !== 'login'
    this.win?.setWindowSystemBarProperties({ statusBarColor: '#00000000',
      statusBarContentColor: light ? WHITE : INK, navigationBarColor: '#00000000' }).catch(() => {})
  }
  @Builder
  confirmation() {
    Stack({ alignContent: Alignment.Center }) {
      Column().width('100%').height('100%').backgroundColor('#73081A40').onClick(() => this.m.accept(false))
      Column({ space: 14 }) {
        Text(this.m.decision).fontSize(18).fontWeight(FontWeight.Bold).fontColor(INK)
        Text(this.m.description).fontSize(14).lineHeight(22).fontColor(INK)
        Row({ space: 10 }) {
          Action({ title: '取消', secondary: true, tap: () => this.m.accept(false) }).layoutWeight(1)
          Action({ title: this.m.positive, tag: 'confirm-action', destructive: this.m.danger,
            tap: () => this.m.accept(true) }).layoutWeight(1)
        }.width('100%')
      }.width('85%').constraintSize({ maxWidth: 430 }).backgroundColor(WHITE).borderRadius(22).padding(20)
    }.width('100%').height('100%')
  }
  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      if (!this.m.ready) {
        Column({ space: 16 }) {
          Image($r('app.media.app_icon')).width(74).height(74).borderRadius(18)
          if (this.m.startupError) {
            Text(this.m.startupError).fontColor(RED)
            Action({ title: '重试', compact: true, tap: () => this.m.start(this.ctx()) })
          } else { LoadingProgress().color(BLUE).width(28).height(28) }
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
      } else {
        Column() {
          Overview({ m: this.m, top: this.top })
          if (this.m.root === 'channel') { ChannelList({ m: this.m }).layoutWeight(1) }
          else if (this.m.root === 'mine') { Mine({ m: this.m }).layoutWeight(1) }
          else { Home({ m: this.m }).layoutWeight(1) }
          TabStrip({ m: this.m, bottom: this.bottom })
        }.width('100%').height('100%').backgroundColor(PAGE)
        if (this.m.route) {
          Column() {
            if (this.m.route === 'detail') { Detail({ m: this.m }) }
            else if (this.m.route === 'sync') { ConnectionPage({ m: this.m }) }
            else { Preferences({ m: this.m }) }
          }.width('100%').height('100%').padding({ top: this.top, bottom: this.bottom }).backgroundColor(PAGE)
        }
        if (this.m.browser.mode === 'login') {
          LoginPanel({ m: this.m, page: this.m.browser, top: this.top, bottom: this.bottom })
        } else if (this.m.browser.mode === 'refresh') {
          LoginPanel({ m: this.m, page: this.m.browser }).width('100%').height('100%').opacity(0)
            .hitTestBehavior(HitTestMode.None).accessibilityLevel('no-hide-descendants')
        }
        if (this.m.sheet) {
          ForEach([this.m.sheet], (key: string) => {
            Sheets({ m: this.m, bottom: this.bottom })
          }, (key: string) => key)
        }
        if (this.m.decision) { this.confirmation() }
        if (this.m.toast) {
          Column() {
            Text(this.m.toast).fontColor(WHITE).fontSize(13).fontWeight(FontWeight.Medium)
              .padding(13).backgroundColor(NAVY).borderRadius(14).constraintSize({ maxWidth: '90%' })
          }.width('100%').height('100%').justifyContent(FlexAlign.End).padding({ bottom: this.bottom + 78 })
          .hitTestBehavior(HitTestMode.None)
        }
      }
    }.width('100%').height('100%').backgroundColor(PAGE)
  }
}
