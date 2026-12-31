import { Connection } from '../common/auth/Vault'
import { whenText } from '../common/data/Rules'
import { AppModel, problem } from '../common/ui/AppModel'
import { Action, BLUE, EditField, GREEN, Hint, INK, MUTED, PageHeader, RED } from '../common/ui/Elements'

@ComponentV2
export struct ConnectionPage {
  @Require @Param m: AppModel
  @Local address: string = ''
  @Local keyText: string = ''
  @Local owner: string = ''
  @Local status: string = ''
  @Local busy: boolean = false
  @Local failed: boolean = false
  aboutToAppear(): void {
    this.address = this.m.config.base
    this.owner = this.m.config.owner
  }
  aboutToDisappear(): void { this.keyText = '' }
  private go(mode: string): void {
    if (this.busy || this.m.syncing) { return }
    this.execute(mode)
  }
  private async execute(mode: string): Promise<void> {
    this.busy = true
    this.failed = false
    this.status = '正在检查连接…'
    try {
      const c = Connection.parse(this.address, this.owner)
      const key = this.keyText.trim() || this.m.key(c)
      if (!key) { this.failed = true; this.status = '请先填写本地址的 API 密钥'; return }
      const probe: Promise<void> = this.m.test(c, key)
      await probe
      if (mode === 'test') { this.status = '连接成功 · 数据库与鉴权正常'; return }
      this.m.configure(c, key)
      this.keyText = ''
      this.address = c.base
      this.owner = c.owner
      this.status = '已保存，正在同步业务记录…'
      const exchange: Promise<void> = this.m.sync(mode === 'restore', true)
      await exchange
      this.failed = !!this.m.serverError
      this.status = this.m.serverError || (mode === 'restore' ? '全量恢复完成，购物渠道需要在本机登录' : '已保存并同步')
    } catch (e) {
      this.failed = true
      this.status = problem(e)
    } finally { this.busy = false }
  }
  @Builder
  label(value: string) { Text(value).fontColor(INK).fontWeight(FontWeight.Bold).fontSize(14) }
  build() {
    Column() {
      PageHeader({ m: this.m, title: '数据同步与换机恢复' })
      Scroll() {
        Column({ space: 13 }) {
          Hint({ text: '请输入自己的 HTTPS 服务地址。仅本机空间与各服务器、同步键的记录相互独立，切换不会上传旧空间数据。换机需重新登录购物账号。' })
          this.label('API 地址')
          EditField({ hint: 'https://…/api/v1', tag: 'base-url', value: this.address,
            changed: (s: string) => { this.address = s; this.keyText = ''; this.status = '' } })
          this.label('API 密钥 · 本机安全存储')
          EditField({ hint: '留空沿用该地址已保存的密钥', tag: 'api-key', secret: true, value: this.keyText,
            changed: (s: string) => { this.keyText = s; this.status = '' } })
          this.label('同步键')
          EditField({ hint: 'default', tag: 'owner-key', value: this.owner,
            changed: (s: string) => { this.owner = s; this.status = '' } })
          Text('待上传 ' + this.m.hub.queued.toString() + ' 条 · 上次同步 ' + whenText(this.m.hub.local.get('lastSync') || ''))
            .fontSize(12).fontColor(MUTED)
          if (this.status || this.m.serverError) {
            Text(this.status || this.m.serverError).fontSize(13).fontColor(this.failed || !this.status ? RED : GREEN).id('sync-status')
          }
          if (this.busy || this.m.syncing) { LoadingProgress().width(22).height(22).color(BLUE) }
          Row({ space: 9 }) {
            Action({ title: '测试连接', tag: 'test-connection', secondary: true, disabled: this.busy || this.m.syncing,
              tap: () => this.go('test') }).layoutWeight(1)
            Action({ title: '保存并同步', tag: 'save-sync', disabled: this.busy || this.m.syncing,
              tap: () => this.go('save') }).layoutWeight(1)
          }.width('100%')
          Action({ title: '换机恢复 · 全量拉取', icon: $r('app.media.refresh'), secondary: true,
            tag: 'restore', disabled: this.busy || this.m.syncing, tap: () => this.go('restore') })
          if (this.m.config.base) {
            Action({ title: '返回仅本机空间', secondary: true, disabled: this.busy || this.m.syncing, tag: 'offline',
              tap: () => {
                try {
                  this.m.configure(new Connection(), '')
                  this.keyText = ''
                  this.m.back()
                } catch (e) { this.failed = true; this.status = problem(e) }
              } })
          }
          Action({ title: '移除本机 API 密钥', secondary: true, destructive: true, disabled: this.busy || this.m.syncing || !this.m.hasAPI,
            tag: 'remove-key', tap: () => this.m.ask('移除当前地址的本机密钥', '停止记录同步，保留本机包裹和其他地址的配置。', '移除', () => {
              this.m.configure(this.m.config, '')
              this.keyText = ''
              this.status = '已移除当前密钥'
              this.failed = false
            }, true) })
        }.width('100%').padding(16).alignItems(HorizontalAlign.Start)
      }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off)
    }.width('100%').height('100%')
  }
}
