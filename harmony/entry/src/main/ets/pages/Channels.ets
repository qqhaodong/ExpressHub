import { Account } from '../common/data/Records'
import { names, platforms, whenText } from '../common/data/Rules'
import { AppModel, problem } from '../common/ui/AppModel'
import { OrderPage } from '../common/auth/OrderPage'
import { Action, BLUE, BORDER, EditField, GREEN, Hint, INK, logos, MUTED, PAGE, PALE, RED, SUB, Tag, WHITE } from '../common/ui/Elements'
import { T } from '../common/ui/Tokens'

@ComponentV2
export struct ChannelList {
  @Require @Param m: AppModel

  private list(key: string): Account[] {
    return this.m.hub.active.filter((a: Account) => a.channel === key)
  }
  private failed(key: string): number {
    return this.list(key).filter((a: Account) => !!this.m.hub.error(a.client_account_id) || a.status === 'expired').length
  }
  @Builder
  row(a: Account) {
    Column({ space: 8 }) {
      Row({ space: 7 }) {
        Text(a.remark_name).fontColor(INK).fontWeight(FontWeight.Bold).fontSize(15)
        Text(a.phone_tail ? '尾号 ' + a.phone_tail : a.masked_nick).fontColor(MUTED).fontSize(12).layoutWeight(1)
        if (this.m.hub.error(a.client_account_id) || a.status === 'expired') {
          Tag({ label: '需处理', fg: RED, bg: T.semanticDangerBg })
        } else { Tag({ label: '已登录', fg: GREEN, bg: T.semanticSuccessBg }) }
      }.width('100%')
      Text('上次物流更新 ' + whenText(a.last_sync_at)).fontSize(12).fontColor(MUTED)
      if (this.m.hub.local.has('order-note/' + a.client_account_id)) {
        Text(this.m.hub.local.get('order-note/' + a.client_account_id) || '').fontColor(BLUE).fontSize(12)
      }
      if (this.m.hub.error(a.client_account_id)) {
        Text(this.m.hub.error(a.client_account_id)?.detail || '').fontSize(12).fontColor(RED)
      }
      Row({ space: 16 }) {
        Text('改备注').fontColor(BLUE).fontSize(13).height(34).onClick(() => this.m.present('rename', a.client_account_id))
        Text('重新登录').fontColor(BLUE).fontSize(13).height(34).onClick(() => this.m.login(a.channel, a.client_account_id))
        if (a.status !== 'expired') {
          Text('查看订单').fontColor(BLUE).fontSize(13).height(34).onClick(() => this.m.login(a.channel, a.client_account_id, true))
        }
        Text('刷新').fontColor(BLUE).fontSize(13).height(34).onClick(() => this.m.retry(a.client_account_id))
        Blank()
        Text('解绑').fontColor(RED).fontSize(13).height(34).onClick(() => this.m.unbind(a))
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).padding({ left: 14, right: 14, top: 11, bottom: 6 })
    Divider().color(BORDER)
  }
  @Builder
  panel(key: string) {
    Column() {
      Row({ space: 8 }) {
        Image(logos[key]).width(26).height(26)
        Text(names[key]).fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
        Tag({ label: '已绑 ' + this.list(key).length.toString() + '/3',
          fg: this.list(key).length >= 3 ? T.goldDarkText : BLUE,
          bg: this.list(key).length >= 3 ? T.semanticWarningBg : T.brandPrimaryBg })
        Blank()
        Text(this.failed(key) ? this.failed(key).toString() + ' 个需处理' :
          this.list(key).length ? this.list(key).length.toString() + ' 个正常' : '未绑定')
          .fontColor(this.failed(key) ? RED : this.list(key).length ? GREEN : MUTED).fontSize(12)
      }.width('100%').padding(12).backgroundColor(T.neutralBgSubtle)
      ForEach(this.m.hub.waitingForSlot.filter((a: Account) => a.channel === key), (a: Account) => {
        Row({ space: 10 }) {
          Text(a.remark_name + ' 暂无名额，未启用。腾出名额后同步将自动重试。').fontSize(12).fontColor(T.goldDarkText).layoutWeight(1)
          Text('取消等待').fontSize(12).fontColor(RED).height(40).onClick(() => this.m.unbind(a))
        }.width('100%').padding(12).backgroundColor(T.semanticWarningBg)
      }, (a: Account) => a.client_account_id)
      ForEach(this.list(key), (a: Account) => {
        this.row(a)
      }, (a: Account) => JSON.stringify(a) + JSON.stringify(this.m.hub.error(a.client_account_id)))
      Row({ space: 5 }) {
        if (this.list(key).length < 3) { Image($r('app.media.plus')).width(14).height(14).colorFilter(BLUE) }
        Text(this.list(key).length >= 3 ? '已达 3 个账号上限，请先解绑' :
          '添加' + names[key] + '账号（还可再绑 ' + (3 - this.list(key).length).toString() + ' 个）')
          .fontColor(this.list(key).length >= 3 ? T.goldDarkText : BLUE).fontWeight(FontWeight.Medium).fontSize(13)
      }.width('100%').height(46).backgroundColor(this.list(key).length >= 3 ? T.semanticWarningBg : PALE)
      .justifyContent(FlexAlign.Center).onClick(() => this.m.login(key)).id('add-' + key)
    }.width('100%').backgroundColor(WHITE).borderRadius(16).clip(true)
  }
  build() {
    Scroll() {
      Column({ space: 11 }) {
        if (!this.m.hub.active.length) { Hint({ text: '每个渠道可添加 3 个账号。登录由官方网页处理，登录凭证仅存本机。' }) }
        ForEach(platforms, (key: string) => { this.panel(key) }, (key: string) => key)
        Action({ title: '抖音商城截图导入', secondary: true, tag: 'mall-from-image',
          tap: () => this.m.present('screenshot') })
        Hint({ text: '抖音商城、1688、小红书等平台可在添加快递时选择，无需网页登录。' })
      }.width('100%').padding(14)
    }.width('100%').height('100%').scrollBar(BarState.Off)
  }
}

@ComponentV2
export struct LoginPanel {
  @Require @Param m: AppModel
  @Require @Param page: OrderPage
  @Param top: number = 0
  @Param bottom: number = 0
  @Local nickname: string = ''
  @Local cookie: string = ''
  @Local advanced: boolean = false

  aboutToAppear(): void {
    this.nickname = this.m.hub.accounts.get(this.page.relogin)?.remark_name ?? ''
  }
  private reset(value: string): void {
    try {
      this.page.reset(value)
      this.nickname = this.page.relogin ? this.nickname : ''
      this.advanced = false
    } catch (e) { this.m.show(problem(e)) }
    this.cookie = ''
  }
  build() {
    Column({ space: 8 }) {
      if (this.page.mode === 'login') {
        Row({ space: 8 }) {
          Image(logos[this.page.channel]).width(25).height(25)
          Text(names[this.page.channel] + (this.page.browsing ? '官方订单' : '官网登录')).fontSize(16).fontWeight(FontWeight.Bold).fontColor(INK)
          Blank()
          Text('换号').fontSize(13).fontColor(BLUE).height(42).onClick(() => this.reset(''))
          Text('关闭').fontSize(13).fontColor(SUB).height(42).width(44).id('close-login').onClick(() => this.page.close())
        }.width('100%')
        Row({ space: 7 }) {
          Image($r('app.media.lock')).width(16).height(16).colorFilter(GREEN)
          Text(this.page.host || '独立隐私会话').fontSize(12).fontColor(GREEN).layoutWeight(1).maxLines(1)
          Text('订单页').fontSize(12).fontColor(BLUE).height(30).onClick(() => this.page.go(false))
          Text('备用入口').fontSize(12).fontColor(BLUE).height(30).onClick(() => this.page.go(true))
        }.padding({ left: 10, right: 10 }).width('100%').borderRadius(10).backgroundColor(WHITE)
        if (this.page.loading) { Progress({ value: 20, type: ProgressType.Linear }).color(BLUE).height(3) }
      }
      Web({ src: 'about:blank', controller: this.page.controller, incognitoMode: true })
        .javaScriptAccess(true).domStorageAccess(true).fileAccess(false).geolocationAccess(false)
        .mixedMode(MixedMode.None).multiWindowAccess(false).allowWindowOpenMethod(false)
        .onControllerAttached(() => this.page.attached())
        .onLoadIntercept((e: OnLoadInterceptEvent) => e.data.isMainFrame() && !this.page.permits(e.data.getRequestUrl()))
        .onPageBegin((e: OnPageBeginEvent) => this.page.begin(e.url))
        .onPageEnd((e: OnPageEndEvent) => this.page.end(e.url))
        .onErrorReceive((e: OnErrorReceiveEvent) => {
          if (e.request.isMainFrame() && e.error.getErrorCode() !== -3) {
            this.page.fail('官方网页连接失败（' + e.error.getErrorCode().toString() + '），请检查网络或尝试备用入口')
          }
        }).width('100%').layoutWeight(1).borderRadius(14).clip(true).id('official-web')
      if (this.page.mode === 'login') {
        Text(this.page.status).width('100%').fontSize(12).fontColor(SUB).maxLines(3).id('login-status')
        if (!this.page.relogin) {
          EditField({ value: this.nickname, hint: '账号备注（选填，最多 8 字）', changed: (v: string) => { this.nickname = v } })
        }
        if (this.advanced) {
          Row({ space: 6 }) {
            EditField({ secret: true, value: this.cookie, hint: '仅粘贴本人官方 Cookie 值', changed: (v: string) => { this.cookie = v } })
              .layoutWeight(1)
            Action({ title: '载入', compact: true, tap: () => this.reset(this.cookie) })
          }
        }
        Action({ title: this.page.running ? '正在读取物流…' : '确认读取', disabled: this.page.running || this.page.loading,
          tag: 'confirm-login', tap: () => this.m.confirmLogin(this.nickname) })
        Row() {
          Text('凭证只存本机 Asset Store').fontSize(11).fontColor(GREEN)
          Blank()
          Text(this.advanced ? '收起' : '手动导入 Cookie').fontSize(12).fontColor(MUTED).height(28)
            .onClick(() => { this.advanced = !this.advanced; this.cookie = '' })
        }.width('100%')
      }
    }.width('100%').height('100%').backgroundColor(PAGE)
    .padding({ left: 12, right: 12, top: this.top + 4, bottom: this.bottom + 4 })
  }
}
