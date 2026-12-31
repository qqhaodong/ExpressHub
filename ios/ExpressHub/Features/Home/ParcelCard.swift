import SwiftUI

struct ParcelCard: View {
    let p: Parcel
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    private var badgeColor: Color { p.pending ? T.semanticPendingText : p.transit ? blue : green }
    private var badgeFill: Color { p.pending ? T.semanticPendingBg : p.transit ? T.brandPrimaryBg : T.semanticPickedBg }
    var body: some View {
        let h = model.hub
        Panel(padding:12,spacing:7) {
            Button { nav.path.append(.detail(p.id)) } label: {
                VStack(alignment:.leading,spacing:7) {
                    HStack(spacing:5) {
                        Logo(channel:p.logo)
                        Text(p.origin).font(.system(size:12,weight:.semibold)).lineLimit(1).fixedSize()
                        Chip(label:h.accountName(p),color:T.neutralTextSecondary,bg:T.neutralBgFill)
                        Text(p.courier).font(.system(size:11)).foregroundStyle(muted).lineLimit(1)
                        Spacer(minLength:2)
                        Chip(label:p.status_label.nilIfEmpty ?? categories[p.status_category] ?? "",color:badgeColor,bg:badgeFill)
                            .layoutPriority(1)
                    }
                    Text(p.title.nilIfEmpty ?? p.tracking_no).font(.system(size:15,weight:.bold)).lineLimit(2).multilineTextAlignment(.leading)
                    HStack(spacing:4) {
                        Icon(name:"ic_location",size:14,color:blue)
                        if p.transit { Text(p.location_name.isEmpty ? "预计" : "当前").font(.caption).foregroundStyle(blue) }
                        Text(p.location_name.nilIfEmpty ?? (p.transit ? p.eta_text.nilIfEmpty ?? "等待物流更新" : "地点待补充"))
                            .font(.system(size:12)).foregroundStyle(T.neutralTextSecondary).lineLimit(2).multilineTextAlignment(.leading)
                        Spacer(minLength:4)
                        Chip(label:p.phone_tail.isEmpty ? "尾号待确认" : "尾号 "+p.phone_tail,color:T.neutralTextSecondary,bg:T.neutralBgFill)
                            .layoutPriority(1)
                    }
                }.contentShape(.rect)
            }.buttonStyle(.plain).accessibilityIdentifier("parcel-"+p.tracking_no)
            if p.pending {
                if p.pickup_code.isEmpty {
                    HStack {
                        Text("取件码待补充").font(.caption).foregroundStyle(muted)
                        Spacer()
                        if !p.manual { Button { nav.official(p,model) } label: { Chip(label:"跳官方",icon:"link") } }
                        Button { nav.sheet = .code(p.id) } label: { Chip(label:"手动填码",color:.white,bg:blue) }
                    }.buttonStyle(.plain)
                } else {
                    HStack {
                        Button { model.copy(p.pickup_code,"取件码") } label: {
                            HStack(spacing:7) {
                                Text("取件码").font(.caption2).foregroundStyle(blue)
                                Text(p.pickup_code).font(.system(size:p.pickup_code.count>11 ? 16:21,weight:.heavy))
                                    .foregroundStyle(T.brandPrimaryDeep).monospacedDigit().minimumScaleFactor(0.8).lineLimit(2)
                            }.frame(maxWidth:.infinity,minHeight:36,alignment:.leading)
                                .padding(.horizontal,10).background(T.brandPrimaryBgSoft,in:.rect(cornerRadius:10))
                                .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(T.neutralBorderBlue) }
                        }.buttonStyle(.plain)
                        Action(title:"复制",compact:true,icon:"copy") { model.copy(p.pickup_code,"取件码") }
                    }
                }
            } else if p.transit {
                HStack {
                    Icon(name:"ic_truck",size:15,color:blue)
                    Text(p.eta_text.nilIfEmpty ?? "预计时间待更新").foregroundStyle(blue).font(.system(size:13,weight:.semibold))
                    Spacer()
                    if p.manual { Button { nav.sheet = .code(p.id) } label: { Chip(label:"到站补码",bg:.white) } }
                    else { Text("到站后显示取件码").font(.caption2).foregroundStyle(muted) }
                }.padding(9).background(T.brandPrimaryBgSoft,in:.rect(cornerRadius:9))
            } else {
                let r = h.archive(p.id)
                HStack {
                    Text(whenText(r?.picked_at)+"  "+p.pickup_code).foregroundStyle(muted).lineLimit(1)
                    Spacer()
                    Text(r?.picked_source == "manual" ? "手动标记":"自动识别").foregroundStyle(green)
                }.font(.caption).padding(9).background(T.neutralBgSubtle,in:.rect(cornerRadius:9))
            }
            if let a = h.accounts[p.account_client_id], p.status_category != "picked", a.deleted != 0 || h.hasStaleData(a.id) {
                Text((a.deleted == 1 ? "原账号已解绑 · " : "旧数据 · ")+whenText(a.last_sync_at)).font(.caption2).foregroundStyle(T.goldDarkText)
            }
        }
    }
}
