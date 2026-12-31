import { Parcel } from '../common/data/Records'
import { names, platforms, shoppingChannel, sourceLogo, whenText } from '../common/data/Rules'
import { AppModel } from '../common/ui/AppModel'
import { Action, BLUE, BORDER, GREEN, INK, logos, MUTED, PALE, RED, SUB, Tag, WHITE } from '../common/ui/Elements'
import { T } from '../common/ui/Tokens'

@ComponentV2
export struct ParcelCard {
  @Require @Param m: AppModel
  @Require @Param p: Parcel
  private status(): string {
    return this.p.status_category === 'pending' ? T.semanticPendingText : this.p.status_category === 'transit' ? BLUE : GREEN
  }
  private fill(): string {
    return this.p.status_category === 'pending' ? T.semanticPendingBg : this.p.status_category === 'transit' ? T.brandPrimaryBg : T.semanticPickedBg
  }
  @Builder
  pickup() {
    if (!this.p.pickup_code) {
      Row({ space: 8 }) {
        Text('取件码待补充').fontSize(12).fontColor(MUTED).layoutWeight(1)
        if (platforms.includes(this.p.channel)) {
          Tag({ label: '跳官方', icon: $r('app.media.link') }).onClick(() => this.m.official(this.p.channel))
        }
        Tag({ label: '手动填码', fg: WHITE, bg: BLUE }).onClick(() => this.m.present('code', this.p.client_pkg_id))
      }.width('100%').height(38)
    } else {
      Row({ space: 8 }) {
        Row({ space: 6 }) {
          Text('取件码').fontColor(BLUE).fontSize(11)
          Text(this.p.pickup_code).fontColor(T.brandPrimaryDeep).fontWeight(FontWeight.Bolder)
            .fontSize(this.p.pickup_code.length > 11 ? 16 : 21).layoutWeight(1).maxLines(2)
        }.layoutWeight(1).constraintSize({ minHeight: 38 }).backgroundColor(PALE)
        .border({ color: T.neutralBorderBlue, width: 1, radius: 10 }).padding({ left: 10, right: 6 })
        .onClick(() => this.m.copy(this.p.pickup_code, '取件码'))
        Action({ title: '复制', compact: true, icon: $r('app.media.copy'), tap: () => this.m.copy(this.p.pickup_code, '取件码') })
      }.width('100%')
    }
  }
  build() {
    Column({ space: 8 }) {
      Column({ space: 8 }) {
        Row({ space: 5 }) {
          Image(logos[sourceLogo(this.p)]).width(24).height(24)
          Text(names[shoppingChannel(this.p)] || this.p.channel).maxLines(1).fontWeight(FontWeight.Bold).fontSize(12).fontColor(INK)
          Tag({ label: this.m.hub.owner(this.p), fg: SUB, bg: T.neutralBgFill }).constraintSize({ maxWidth: '32%' })
          Text(this.p.courier).fontColor(MUTED).fontSize(11).layoutWeight(1).maxLines(2)
          Tag({ label: this.p.status_label || names[this.p.status_category], fg: this.status(), bg: this.fill() })
        }.width('100%')
        Text(this.p.title || this.p.tracking_no).fontSize(15).fontWeight(FontWeight.Bold).fontColor(INK).maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis }).width('100%')
        Row({ space: 4 }) {
          Image($r('app.media.location')).colorFilter(BLUE).width(14).height(14)
          if (this.p.status_category === 'transit') {
            Text(this.p.location_name ? '当前' : '预计').fontSize(12).fontColor(BLUE)
          }
          Text(this.p.location_name || (this.p.status_category === 'transit' ? this.p.eta_text || '等待物流更新' : '地点待补充'))
            .fontSize(12).fontColor(SUB).layoutWeight(1).maxLines(2)
          Tag({ label: this.p.phone_tail ? '尾号 ' + this.p.phone_tail : '尾号待确认', fg: SUB, bg: T.neutralBgFill })
        }.width('100%')
      }.width('100%').alignItems(HorizontalAlign.Start).onClick(() => this.m.detail(this.p.client_pkg_id))
      .id('parcel-' + this.p.tracking_no)
      if (this.p.status_category === 'pending') { this.pickup() }
      else if (this.p.status_category === 'transit') {
        Row({ space: 6 }) {
          Image($r('app.media.truck')).width(15).height(15).colorFilter(BLUE)
          Text(this.p.eta_text || '预计时间待更新').fontSize(13).fontColor(BLUE).fontWeight(FontWeight.Medium).layoutWeight(1)
          if (this.p.source_type === 'manual') {
            Tag({ label: '到站补码', bg: WHITE }).onClick(() => this.m.present('code', this.p.client_pkg_id))
          } else { Text('到站后显示取件码').fontSize(11).fontColor(MUTED) }
        }.width('100%').padding(9).backgroundColor(PALE).borderRadius(9)
      } else {
        Row() {
          Text(whenText(this.p.updated_at) + '  ' + this.p.pickup_code).fontSize(12).fontColor(MUTED).layoutWeight(1)
          Text(this.m.hub.archived(this.p.client_pkg_id)?.picked_source === 'manual' ? '手动标记' : '自动识别')
            .fontSize(12).fontColor(GREEN)
        }.width('100%').padding(9).backgroundColor(T.neutralBgSubtle).borderRadius(9)
      }
      if (this.m.hub.error(this.p.account_client_id) && this.p.status_category !== 'picked') {
        Text('旧数据 · ' + whenText(this.m.hub.accounts.get(this.p.account_client_id)?.last_sync_at ?? this.p.updated_at))
          .fontColor(T.semanticWarningText).fontSize(11)
      }
    }.width('100%').padding(12).backgroundColor(WHITE).borderRadius(T.radiusLg)
    .shadow({ color: '#0A101828', radius: 5, offsetY: 2 }).alignItems(HorizontalAlign.Start)
  }
}
