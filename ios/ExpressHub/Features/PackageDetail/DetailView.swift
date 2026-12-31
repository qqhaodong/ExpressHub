import SwiftUI

struct DetailView: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @State private var deleting = false

    var body: some View {
        let item = model.hub.visible.first { $0.id == id }
        CanvasPage(title:"包裹详情") {
            if let item {
                let record = model.hub.archive(id)
                HStack(spacing:11) {
                    Logo(channel:item.logo,large:true)
                    VStack(alignment:.leading,spacing:5) {
                        Text(item.title).font(.system(size:16,weight:.bold))
                        Text([item.origin,model.hub.accountName(item),item.merchant].filter { !$0.isEmpty }.joined(separator:" · "))
                            .font(.caption).foregroundStyle(muted)
                    }
                }
                DetailHero(p:item,record:record)
                if record == nil && (item.pending || item.manual) {
                    HStack {
                        if item.pickup_code.isEmpty && !item.manual {
                            Action(title:"去官方确认",icon:"link") { nav.official(item,model) }
                        }
                        Action(title:item.transit ? "已到站，补填取件码" : item.pickup_code.isEmpty ? "手动填码" : "修改取件码",secondary:true) {
                            nav.sheet = .code(id)
                        }.accessibilityIdentifier("change-code")
                    }
                }
                InfoPanel(p:item,record:record)
                TracePanel(p:item,record:record)
                if item.manual {
                    if record == nil { Action(title:"编辑手动单号",secondary:true) { nav.sheet = .manual(id) } }
                    Action(title:deleting ? "再次点击确认删除":"删除此单号",secondary:true,destructive:true,icon:"trash") {
                        if deleting {
                            model.run {
                                try await model.edit { try $0.deleteManual(id) }
                                nav.close()
                                model.show("单号已删除")
                            }
                        } else { deleting = true }
                    }.task(id:deleting) {
                        if deleting {
                            try? await Task.sleep(for:.seconds(3))
                            if !Task.isCancelled { deleting = false }
                        }
                    }.accessibilityIdentifier("delete-manual")
                } else {
                    Action(title:"打开"+item.origin,secondary:true,icon:"link") { nav.official(item,model) }
                    if item.canExcludePreBinding && model.hub.pickups[id] == nil {
                        Button("绑定前已取走？从待取件移除") {
                            nav.ask("确认在绑定前已取走","仅移除这个包裹，后续刷新不再显示。不会加入已取件记录，也不会修改官方订单。","确认移除",danger:true) {
                                model.run {
                                    try await model.edit { try $0.excludePreBinding(id) }
                                    nav.close()
                                    model.show("已移除绑定前取走的包裹")
                                }
                            }
                        }.font(.caption).tint(muted).padding(.vertical,8)
                            .accessibilityIdentifier("exclude-prebinding")
                    }
                }
            } else { Hint(text:"本机暂无该记录，可能已删除或超过保留期限。") }
        }
        .safeAreaInset(edge:.bottom) {
            if let item {
                Group {
                    if item.status_category == "picked" {
                        Action(title:"撤回到待取件",secondary:true) {
                            model.run {
                                try await model.edit { try $0.undo(id) }
                                nav.tab = "pending"
                                model.show("已恢复至待取件")
                            }
                        }.accessibilityIdentifier("undo")
                    } else {
                        Action(title:"我已取件",icon:"check_circle") {
                            model.run {
                                try await model.edit { try $0.pick(id) }
                                nav.tab = "picked"
                                model.show("已归档，可在详情中撤回")
                            }
                        }.accessibilityIdentifier("pick")
                    }
                }.padding(.horizontal,16).padding(.vertical,10).background(.white)
            }
        }
        .toolbar { ToolbarItem(placement:.topBarTrailing) {
            if let item { ShareLink(item:item.shareText) { Text("分享").font(.system(size:14)) } }
        } }
    }
}
private struct DetailHero: View {
    let p: Parcel
    let record: Pickup?
    @Environment(AppModel.self) private var model
    private var main: String {
        if let r = record { return whenText(r.picked_at) }
        return p.transit ? (p.eta_text.nilIfEmpty ?? "等待物流更新") : p.pickup_code.nilIfEmpty ?? "暂无取件码"
    }
    private var secondary: String {
        if let r = record { return (r.picked_source == "manual" ? "手动标记" : "自动识别") + (r.time_source == "platform" ? " · 平台签收时间" : " · 本机记录时间") }
        if p.transit { return p.manual ? "到站后请手动补码" : "包裹入站后更新取件码" }
        if p.code_source == "manual" { return "用户手动填写 · 平台刷新保留此码" }
        return p.location_addr.nilIfEmpty ?? p.status_label
    }
    var body: some View {
        VStack(alignment:.leading,spacing:11) {
            HStack {
                Text(record != nil ? "取件时间" : (p.transit ? "预计送达" : "驿站取件码"))
                    .font(.system(size:13,weight:.bold)).foregroundStyle(p.pending ? T.goldLight : .white)
                Spacer()
                if !p.pickup_code.isEmpty {
                    Button { model.copy(p.pickup_code,"取件码") } label: {
                        Chip(label:"复制取件码",color:T.goldLight,bg:T.navyBase.opacity(0.43))
                    }.buttonStyle(.plain)
                }
            }
            Text(main).font(.system(size:main.count <= 9 && !p.transit ? 40:25,weight:.heavy))
                .monospacedDigit().lineLimit(2).minimumScaleFactor(0.75).accessibilityIdentifier("detail-headline")
            Text((p.location_name.nilIfEmpty ?? "地点待补充") + " · 尾号 "+(p.phone_tail.nilIfEmpty ?? "待确认"))
                .font(.system(size:15,weight:.bold))
            Text(secondary).font(.caption).foregroundStyle(.white.opacity(0.88))
        }
        .foregroundStyle(.white).frame(maxWidth:.infinity,alignment:.leading).padding(18)
        .background {
            if p.pending { Image("bg_finance_header").resizable().scaledToFill() }
            else if p.transit { blue } else { green }
        }.clipShape(.rect(cornerRadius:21)).shadow(color:T.navyBase.opacity(0.19),radius:12,y:7)
    }
}
private struct InfoPanel: View {
    let p: Parcel
    let record: Pickup?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        let h = model.hub
        let account = h.accounts[p.account_client_id]
        Panel {
            Text("包裹与账号归属").font(.system(size:15,weight:.bold))
            info("来源渠道账号",p.origin+" · "+h.accountName(p)+(account?.deleted == 1 ? "（已解绑）":""))
            Divider()
            info("快递单号",p.courier+" "+p.tracking_no,p.tracking_no)
            Divider()
            let corrected = h.local["correct/"+p.id] != nil
            info("收件手机尾号",(p.phone_tail.nilIfEmpty ?? "待确认")+(corrected ? "（手动纠正）" : h.local["fallback/"+p.id] == "1" ? "（账号尾号推断）":""))
            Divider()
            info(p.transit ? "当前 / 预计" : "取件地点",p.location_name,
                ["取件地点待补充","暂无物流位置"].contains(p.location_name) ? nil : p.location_name)
            if !p.location_addr.isEmpty { info("取件地址",p.location_addr,p.location_addr) }
            if record != nil && !p.pickup_code.isEmpty { info("取件码",p.pickup_code,p.pickup_code) }
            if let account, h.hasStaleData(account.id) { Text("旧数据 · "+whenText(account.last_sync_at)).font(.caption).foregroundStyle(T.goldDarkText) }
            if record == nil {
                Button("尾号有误？手动纠正") { nav.sheet = .correct(p.id) }.font(.caption).tint(muted)
                if corrected, let source = h.local["original/"+p.id] {
                    Button("恢复面单尾号 "+source) {
                        let id = p.id
                        model.run { try await model.edit { try $0.correct(id,source) } }
                    }.font(.caption)
                }
            }
        }
    }
    private func info(_ label: String,_ text: String,_ copy: String? = nil) -> some View {
        HStack(spacing:7) {
            Text(label).font(.system(size:13)).foregroundStyle(muted)
            Spacer(minLength:5)
            Text(text.nilIfEmpty ?? "暂无").font(.system(size:13,weight:.semibold)).multilineTextAlignment(.trailing)
            if let copy, !copy.isEmpty {
                Button { model.copy(copy,label) } label: { Chip(label:"复制") }.buttonStyle(.plain).accessibilityLabel("复制"+label)
            }
        }.padding(.vertical,4)
    }
}
private struct TracePanel: View {
    let p: Parcel
    let record: Pickup?
    @Environment(AppModel.self) private var model
    struct Event: Identifiable { let id: String; let text: String; let latest: Bool }
    private var traces: [Event] {
        var text = model.hub.history(p.id)
        if text.isEmpty && !p.latest_trace.isEmpty { text = [p.latest_trace] }
        if let record { text.insert(whenText(record.picked_at)+"  已取件",at:0) }
        if text.isEmpty { text = [p.manual ? "手动单号不自动查询物流。" : "官方页面尚未提供更多轨迹。"] }
        var seen = Set<String>()
        return text.filter { seen.insert($0).inserted }.map { Event(id:$0,text:$0,latest:$0 == text.first) }
    }
    var body: some View {
        Panel {
            Text("物流轨迹").font(.system(size:15,weight:.bold))
            ForEach(traces) { event in
                HStack(alignment:.top,spacing:10) {
                    Circle().fill(event.latest ? blue : T.neutralBorderBlue).frame(width:9,height:9).padding(.top,5)
                    Text(event.text).font(.system(size:13,weight:event.latest ? .semibold : .regular))
                        .foregroundStyle(event.latest ? ink : muted)
                }.padding(.vertical,4)
            }
        }
    }
}
