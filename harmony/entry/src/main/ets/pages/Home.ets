import { Account, Parcel } from '../common/data/Records'
import { Filter, names, ParcelGroup, Rules, tabs, whenText } from '../common/data/Rules'
import { Failure } from '../common/data/Ledger'
import { T } from '../common/ui/Tokens'
import { AppModel, TaskState } from '../common/ui/AppModel'
import { Action, BLUE, BORDER, GREEN, Hint, INK, logos, MUTED, NAVY, PALE, RED, SUB, Tag, WHITE } from '../common/ui/Elements'
import { ParcelCard } from './ParcelCard'

@ComponentV2
struct RefreshPanel {
  @Require @Param m: AppModel
  private done(): number { return this.m.steps.filter((s: TaskState) => s.state === 'ok' || s.state === 'fail').length }
  private current(): string { return this.m.steps.find((s: TaskState) => s.state === 'running')?.label || '正在同步业务记录' }
  build() {
    Column({ space: 10 }) {
      Row({ space: 8 }) {
        LoadingProgress().color(BLUE).width(23).height(23)
        Text('刷新快递').fontWeight(FontWeight.Bold).fontColor(INK).fontSize(15)
        Blank()
        Text(this.done().toString() + '/' + this.m.steps.length.toString()).fontColor(BLUE).fontSize(15).fontWeight(FontWeight.Bold)
      }.width('100%')
      Progress({ value: this.done(), total: Math.max(1, this.m.steps.length), type: ProgressType.Linear })
        .color(BLUE).backgroundColor(BORDER).style({ strokeWidth: 5 })
      Text(this.current()).fontSize(12).fontColor(SUB)
      Flex({ wrap: FlexWrap.Wrap }) {
        ForEach(this.m.steps, (step: TaskState) => {
          Tag({ label: step.label, fg: step.state === 'fail' ? RED : step.state === 'ok' ? GREEN : step.state === 'idle' ? MUTED : BLUE,
            bg: step.state === 'fail' ? T.semanticDangerBg : step.state === 'ok' ? T.semanticSuccessBg : PALE })
            .margin({ right: 6, bottom: 5 })
        }, (s: TaskState) => s.id + s.state)
      }.width('100%')
    }.width('100%').alignItems(HorizontalAlign.Start).backgroundColor(WHITE).padding(14).borderRadius(16)
  }
}
@ComponentV2
struct Outcome {
  @Require @Param m: AppModel
  @Require @Param a: Account
  private issue(): Failure | undefined { return this.m.hub.error(this.a.client_account_id) }
  private browse(): boolean { return ['parse','unsupported'].includes(this.issue()?.reason || '') }
  build() {
    Column({ space: 6 }) {
      Row({ space: 6 }) {
        Image(logos[this.a.channel]).width(22).height(22)
        Text(names[this.a.channel] + ' · ' + this.a.remark_name).fontSize(14).fontWeight(FontWeight.Bold)
          .fontColor(INK).layoutWeight(1)
        if (this.issue()) {
          Action({ title: this.browse() ? '去官方页读取' : Failure.login(this.issue()) ? '去重登' : '重试', compact: true, disabled: this.m.refreshing,
            tap: () => {
              if (Failure.login(this.issue())) { this.m.login(this.a.channel, this.a.client_account_id, this.browse()) }
              else { this.m.retry(this.a.client_account_id) }
            } })
        } else { Tag({ label: '已恢复', fg: GREEN, bg: WHITE, icon: $r('app.media.check_circle') }) }
      }.width('100%')
      if (this.issue()) {
        Text(this.issue()?.detail || '请单独重试').fontColor(RED).fontSize(13)
        Row({ space: 7 }) {
          Text('旧数据 · ' + whenText(this.a.last_sync_at)).fontSize(11).fontColor(MUTED).layoutWeight(1)
          if (Failure.login(this.issue())) {
            Text('仅重试接口').fontSize(12).fontColor(BLUE).height(27).onClick(() => this.m.retry(this.a.client_account_id))
          }
        }.width('100%')
      }
    }.width('100%').padding(12).alignItems(HorizontalAlign.Start)
    .backgroundColor(this.issue() ? T.semanticDangerBg : T.semanticSuccessBg).borderRadius(14)
  }
}

@ComponentV2
export struct Home {
  @Require @Param m: AppModel
  @Local pull: number = 0
  private scroll: Scroller = new Scroller()
  private eligible: boolean = false
  private beginY: number = 0

  @Computed
  get filtered(): Parcel[] { return this.m.hub.visible().filter((v: Parcel) => this.m.filter.matches(v)) }
  @Computed
  get groups(): ParcelGroup[] {
    return Rules.group(this.filtered.filter((p: Parcel) => p.status_category === this.m.tab),
      this.m.hub.mode(this.m.tab), this.m.hub.phones)
  }
  private count(tab: string): string {
    return this.filtered.filter((p: Parcel) => p.status_category === tab).length.toString()
  }
  private foldKey(g: ParcelGroup): string { return this.m.tab + '/' + g.id }
  private folded(g: ParcelGroup): boolean { return this.m.hub.local.has('fold/' + this.foldKey(g)) }

  @Monitor('m.tab')
  changed(): void { this.scroll.scrollEdge(Edge.Top) }
  @Monitor('m.refreshing')
  revealProgress(): void {
    if (this.m.refreshing && this.m.trigger !== 'open') { this.scroll.scrollEdge(Edge.Top) }
  }

  private touch(e: TouchEvent): void {
    if (e.type === TouchType.Down && e.touches.length) {
      this.beginY = e.touches[0].windowY
      this.eligible = this.m.hub.on('allow_pull_refresh') && !this.m.refreshing && this.scroll.currentOffset().yOffset <= 0
    } else if (e.type === TouchType.Move && this.eligible && e.touches.length) {
      const dy = e.touches[0].windowY - this.beginY
      if (dy < -5) { this.eligible = false }
      this.pull = Rules.pull(dy)
    } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
      const fire = e.type === TouchType.Up && this.eligible && this.pull > T.motionRefreshThresholdPt
      this.eligible = false
      this.pull = 0
      if (fire) { this.m.refresh('pull') }
    }
  }
  @Builder
  categories() {
    Row() {
      ForEach(tabs, (key: string) => {
        Row({ space: 6 }) {
          Text(names[key]).fontColor(key === this.m.tab ? BLUE : MUTED).fontSize(14).fontWeight(FontWeight.Bold)
          Text(this.count(key)).fontColor(key === this.m.tab ? BLUE : MUTED).fontSize(11).fontWeight(FontWeight.Bold)
            .padding({ left: 6, right: 6, top: 2, bottom: 2 }).borderRadius(10)
            .backgroundColor(key === this.m.tab ? T.brandPrimaryBg : T.neutralBgFill)
        }.layoutWeight(1).height(36).justifyContent(FlexAlign.Center).borderRadius(10)
        .backgroundColor(key === this.m.tab ? WHITE : Color.Transparent).id('category-' + key)
        .onClick(() => { this.m.tab = key })
      }, (key: string) => key)
    }.width('100%').padding(3).borderRadius(13).backgroundColor(BORDER)
  }
  @Builder
  empty() {
    Column({ space: 10 }) {
      Image($r('app.media.illus_empty_packages')).objectFit(ImageFit.Contain).width(152).height(122)
      Text(this.m.filter.active ? '没有匹配的包裹' : '暂无' + names[this.m.tab] + '包裹')
        .fontSize(17).fontColor(INK).fontWeight(FontWeight.Bold).id('empty')
      Text(this.m.filter.active ? '可以换个条件再试试' :
        this.m.hub.active.length ? '刷新后可在这里查看最新进度' : '绑定购物渠道，或添加一个快递单号')
        .fontColor(MUTED).fontSize(13)
      Row({ space: 10 }) {
        if (this.m.filter.active) {
          Action({ title: '清除筛选', compact: true, tap: () => { this.m.filter = new Filter() } })
        } else {
          if (this.m.hub.active.length === 0) {
            Action({ title: '绑定渠道', compact: true, tap: () => { this.m.root = 'channel' } })
          }
          Action({ title: '添加快递', icon: $r('app.media.plus'), secondary: true, compact: true,
            tap: () => this.m.present('manual') })
        }
      }.margin({ top: 6 })
    }.width('100%').padding({ top: 22, bottom: 24 }).backgroundColor(WHITE).borderRadius(16)
  }
  @Builder
  cards(items: Parcel[]) {
    ForEach(items, (p: Parcel) => {
      ParcelCard({ m: this.m, p: p })
    }, (p: Parcel) => JSON.stringify(p))
  }
  @Builder
  groupHeader(group: ParcelGroup, primary: boolean) {
    Row({ space: 4 }) {
      Row({ space: 4 }) {
        Image($r('app.media.chevron_down')).colorFilter(primary ? NAVY : SUB).width(14).height(14)
          .rotate({ angle: this.folded(group) ? -90 : 0 })
        Text(group.title).fontSize(primary ? 15 : 13).fontColor(primary ? NAVY : SUB).fontWeight(FontWeight.Bold)
          .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).constraintSize({ maxWidth: '72%' })
        Text(group.items.length.toString() + ' 件').fontSize(11).fontColor(MUTED)
      }.layoutWeight(1).height(39).onClick(() => this.m.fold(this.foldKey(group))).id('collapse-' + group.id)
      if (primary && this.m.tab === 'pending') {
        Tag({ label: '取件码清单', bg: WHITE }).id('codes-' + group.id)
          .onClick(() => { this.m.group = group; this.m.present('codes') })
      }
    }.width('100%').padding({ left: 4, right: 4 })
  }
  @Builder
  groupView(g: ParcelGroup) {
    Column({ space: 7 }) {
      if (g.title) { this.groupHeader(g, true) }
      if (!this.folded(g)) {
        if (g.children.length) {
          ForEach(g.children, (child: ParcelGroup) => {
            this.groupHeader(child, false)
            if (!this.folded(child)) { this.cards(child.items) }
          }, (child: ParcelGroup) => JSON.stringify(child))
        } else { this.cards(g.items) }
      }
    }.width('100%').padding(g.title ? 7 : 0).backgroundColor(g.title ? '#B3EAECF0' : Color.Transparent).borderRadius(16)
  }
  @Builder
  failures() {
    if (this.m.failures().length) {
      Row() {
        Text(this.m.failures().length.toString() + ' 个账号未更新').fontSize(14).fontColor(RED).fontWeight(FontWeight.Bold)
        Blank()
        Action({ title: '一键重试', secondary: true, compact: true, disabled: this.m.refreshing, tap: () => this.m.retry() })
      }.width('100%')
    }
    ForEach(this.m.hub.active.filter((a: Account) =>
      !!this.m.hub.error(a.client_account_id) || this.m.recovered.includes(a.client_account_id)), (a: Account) => {
      Outcome({ a: a, m: this.m })
    }, (a: Account) => JSON.stringify(a) + JSON.stringify(this.m.hub.error(a.client_account_id)))
  }
  build() {
    Column() {
      if (this.m.refreshing && this.m.trigger === 'open') {
        Progress({ type: ProgressType.Linear, value: Math.max(0.06, this.m.steps.filter((s: TaskState) =>
          ['ok', 'fail'].includes(s.state)).length), total: Math.max(1, this.m.steps.length) }).color(BLUE).height(3)
      }
      Column() { this.categories() }.width('100%').padding({ left: 16, right: 16, top: 12, bottom: 10 })
      if (this.pull > 0) {
        Text(this.pull > T.motionRefreshThresholdPt ? '松手刷新' : '下拉刷新').fontSize(13).fontColor(BLUE).height(this.pull).clip(true)
      }
      Scroll(this.scroll) {
        Column({ space: 10 }) {
          if (this.m.refreshing && this.m.trigger !== 'open') { RefreshPanel({ m: this.m }) }
          Row({ space: 6 }) {
            Tag({ label: names[this.m.hub.mode(this.m.tab)] + '  ▾', icon: $r('app.media.sliders'), textSize: 12 })
              .onClick(() => this.m.present('group')).id('group-rule')
            if (this.m.filter.active) {
              Tag({ label: '清除筛选', icon: $r('app.media.close') }).onClick(() => { this.m.filter = new Filter() })
            }
            Blank()
            Tag({ label: '下拉刷新', icon: $r('app.media.refresh'), fg: BLUE, bg: WHITE, textSize: 12 })
              .onClick(() => this.m.refresh('menu'))
          }.width('100%').height(34)
          if (this.m.serverError) {
            Hint({ text: '记录同步 · ' + this.m.serverError, icon: $r('app.media.alert'), fg: T.semanticWarningText,
              bg: T.semanticWarningBg }).onClick(() => { this.m.route = 'sync' })
          }
          this.failures()
          if (this.m.tab === 'picked') { Hint({ text: '只显示绑定后完成取件的记录。误标的包裹可以在详情里撤回。' }) }
          if (!this.groups.length) { this.empty() }
          ForEach(this.groups, (g: ParcelGroup) => { this.groupView(g) }, (g: ParcelGroup) => JSON.stringify(g))
        }.width('100%').padding({ left: 14, right: 14, bottom: 22 })
      }.layoutWeight(1).width('100%').align(Alignment.Top).scrollBar(BarState.Off).edgeEffect(EdgeEffect.None)
      .onTouch((e: TouchEvent) => this.touch(e)).id('parcel-list')
    }.width('100%').height('100%')
  }
}
