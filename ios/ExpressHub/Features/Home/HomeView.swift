import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @State private var pull = 0.0
    @State private var top = true
    @State private var eligible: Bool?
    @State private var position = ScrollPosition(edge:.top)
    private var failures: [Account] { model.hub.active.filter { model.hub.error($0.id) != nil } }
    private var subtitle: String {
        let h = model.hub
        if model.refresh.active { return model.refresh.trigger == "open" ? "正在自动更新 · 仍可浏览本机记录" : "正在刷新 · 列表可继续查看" }
        if nav.filter.active { return "已筛选 · 共 \(h.visible.filter(nav.filter.matches).count) 件包裹" }
        if !failures.isEmpty { return "\(h.active.count - failures.count) 个账号正常 · \(failures.count) 个需处理" }
        if nav.tab == "picked" { return "只记录绑定后完成的取件 · 保留 \(h.pref("keep_days","90")) 天" }
        if nav.tab == "transit" { return "在途包裹 \(h.selected("transit").count) 件 · 到站后自动归入待取件" }
        if h.active.isEmpty { return "把不同渠道的快递放在一起" }
        return "\(h.active.count) 个已绑定账号 · \(modeNames[h.mode(nav.tab)] ?? "")"
    }
    private var drag: some Gesture {
        DragGesture(minimumDistance:6,coordinateSpace:.global)
            .onChanged { value in
                if eligible == nil { eligible = top && model.hub.on("allow_pull_refresh") && !model.refresh.active }
                if eligible == true { pull = Rules.pull(value.translation.height) }
            }
            .onEnded { _ in
                let release = pull > Double(T.motionRefreshThresholdPt)
                eligible = nil
                pull = 0
                if release { Task { await model.refreshAll("pull") } }
            }
    }
    var body: some View {
        let h = model.hub
        let all = h.visible.filter(nav.filter.matches)
        let selected = all.filter { $0.status_category == nav.tab }
        let groups = Rules.group(selected,h.mode(nav.tab),h.phones)
        VStack(spacing:0) {
            Overview(subtitle:subtitle)
            if model.refresh.active && model.refresh.trigger == "open" {
                ProgressView(value:max(0.04,model.refresh.fraction)).tint(blue)
            }
            CategoryStrip(all:all)
            if pull > 0 {
                Text(pull > Double(T.motionRefreshThresholdPt) ? "松手刷新" : "下拉刷新")
                    .font(.system(size:13,weight:.semibold)).foregroundStyle(blue).frame(height:pull).clipped()
            }
            ScrollView {
                LazyVStack(alignment:.leading,spacing:10) {
                    if model.refresh.active && model.refresh.trigger != "open" {
                        ProgressPanel(job:model.refresh)
                    }
                    if !model.refresh.active { FailureList(failures:failures) }
                    HStack {
                        Button { nav.sheet = .group } label: {
                            Chip(label:(modeNames[h.mode(nav.tab)] ?? "分组")+"  ▾",icon:"sliders",size:12)
                        }
                        Spacer()
                        if nav.filter.active {
                            Button { nav.filter = Filter() } label: { Chip(label:"清除筛选",icon:"close") }
                        } else if h.on("allow_pull_refresh") {
                            Button { Task { await model.refreshAll("pull") } } label: { Chip(label:"下拉刷新",icon:"refresh",size:12) }
                        }
                    }.buttonStyle(.plain)
                    if nav.tab == "transit" {
                        Hint(text:"运输中、派送中与已揽收都在这里。包裹到站或入柜后转入待取件。",icon:"truck")
                    } else if nav.tab == "picked" {
                        Hint(text:"只显示绑定后完成取件的记录。误标的包裹可以在详情里撤回。")
                    }
                    if selected.isEmpty { EmptyResults() }
                    ForEach(groups) { group in GroupBlock(group:group) }
                }.padding(.horizontal,14).padding(.bottom,20)
            }
            .accessibilityIdentifier("parcel-list")
            .scrollPosition($position)
            .onScrollGeometryChange(for:Bool.self,of:{ g in g.contentOffset.y <= -g.contentInsets.top + 1 }) { _,new in top = new }
            .simultaneousGesture(drag)
            .onChange(of:nav.tab) { _,_ in position.scrollTo(edge:.top) }
            .onChange(of:nav.filter) { _,_ in position.scrollTo(edge:.top) }
            .onChange(of:model.refresh.active) { _,new in
                if new && model.refresh.trigger != "open" { position.scrollTo(edge:.top) }
            }
        }.background(T.neutralBgPage)
    }
}
private struct CategoryStrip: View {
    let all: [Parcel]
    @Environment(Router.self) private var nav
    var body: some View {
        HStack(spacing:2) {
            ForEach(tabs,id:\.self) { key in
                let active = key == nav.tab
                Button { nav.tab = key } label: {
                    HStack(spacing:5) {
                        Text(categories[key] ?? "").font(.system(size:14,weight:.semibold))
                        Text("\(all.filter { $0.status_category == key }.count)")
                            .font(.system(size:11,weight:.bold)).padding(.horizontal,6).padding(.vertical,1)
                            .background(active ? T.brandPrimaryBg : T.neutralBgFill,in:.capsule)
                    }.foregroundStyle(active ? blue : muted).frame(maxWidth:.infinity,minHeight:35)
                        .background(active ? .white : .clear,in:.rect(cornerRadius:10))
                        .contentShape(.rect)
                }.buttonStyle(.plain).accessibilityIdentifier("category-"+key)
                    .accessibilityAddTraits(active ? .isSelected : [])
            }
        }.padding(3).background(T.neutralBorderLight,in:.rect(cornerRadius:13)).padding(.horizontal,16).padding(.vertical,12)
    }
}
private struct EmptyResults: View {
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    var body: some View {
        let filtered = nav.filter.active
        let bind = model.hub.active.isEmpty && !filtered
        VStack(spacing:8) {
            Icon(name:bind ? "illus_bind_channel" : "illus_empty_packages",size:134)
            Text(filtered ? "没有匹配的包裹" : "暂无\(categories[nav.tab] ?? "")包裹")
                .font(.system(size:17,weight:.bold))
            Text(filtered ? "可以换个条件再试试" : bind ? "绑定购物渠道，或添加一个快递单号" : "刷新后可在这里查看最新进度")
                .font(.system(size:13)).foregroundStyle(muted)
            HStack(spacing:10) {
                if filtered {
                    Action(title:"清除筛选",compact:true) { nav.filter = Filter() }
                } else {
                    if bind { Action(title:"绑定渠道",compact:true) { nav.root = "channel" } }
                    Action(title:"添加快递",secondary:bind,compact:true,icon:"plus") { nav.sheet = .manual(nil) }
                        .accessibilityIdentifier("empty-add")
                }
            }.padding(.top,7)
        }.frame(maxWidth:.infinity).padding(.vertical,22).background(.white,in:.rect(cornerRadius:16))
    }
}

private struct GroupBlock: View {
    let group: ParcelGroup
    var primary = true
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    var body: some View {
        let key = "fold/\(nav.tab)/\(group.id)"
        let folded = model.hub.local[key] != nil
        let phone = (model.hub.mode(nav.tab) == "phone_then_loc") == primary
        VStack(alignment:.leading,spacing:9) {
            if !group.title.isEmpty {
                HStack(spacing:6) {
                    Button { model.fold("\(nav.tab)/\(group.id)") } label: {
                        HStack(spacing:6) {
                            Icon(name:group.id == "manual" ? "ic_box" : (phone ? "ic_person" : "ic_location"),
                                 size:primary ? 18 : 14,color:phone ? green : blue)
                            Text(group.title).font(.system(size:primary ? 15 : 13,weight:.bold)).lineLimit(2)
                            Spacer()
                            Text("\(group.items.count) 件").font(.system(size:12,weight:.semibold)).foregroundStyle(muted)
                            Icon(name:folded ? "ic_chevron_right":"ic_chevron_down",size:13,color:muted)
                        }.contentShape(.rect)
                    }.buttonStyle(.plain)
                    if primary && nav.tab == "pending" {
                        Button { nav.sheet = .codes(group) } label: { Chip(label:"取件码清单",bg:.white) }.buttonStyle(.plain)
                    }
                }.padding(.horizontal,5).padding(.vertical,primary ? 6 : 2)
            }
            if !folded || group.title.isEmpty {
                if group.children.isEmpty {
                    ForEach(group.items) { p in ParcelCard(p:p) }
                } else {
                    ForEach(group.children) { child in GroupBlock(group:child,primary:false) }
                }
            }
        }.padding(primary && !group.title.isEmpty ? 7 : 0)
            .background(primary && !group.title.isEmpty ? T.neutralBorderLight.opacity(0.7) : .clear,in:.rect(cornerRadius:16))
    }
}

/// Measure each complete tag first. Neither the account count nor a change
/// in the status glyph should squeeze an account name onto a second line.
struct RefreshTagFlow: Layout {
    var spacing: CGFloat = 6

    struct Placement {
        var frames: [CGRect] = []
        var size: CGSize = .zero
    }

    func arrangement(_ sizes: [CGSize], width: CGFloat?) -> Placement {
        let limit = max(0, width ?? .infinity)
        var result = Placement()
        var x: CGFloat = 0
        var y: CGFloat = 0
        for size in sizes {
            let width = min(limit, ceil(size.width))
            if x > 0 && x + width > limit {
                x = 0
                y = result.size.height + spacing
            }
            let frame = CGRect(x:x,y:y,width:width,height:ceil(size.height))
            result.frames.append(frame)
            result.size.width = max(result.size.width,frame.maxX)
            result.size.height = max(result.size.height,frame.maxY)
            x = frame.maxX + spacing
        }
        return result
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrangement(subviews.map { $0.sizeThatFits(.unspecified) },width:proposal.width).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let plan = arrangement(subviews.map { $0.sizeThatFits(.unspecified) },width:bounds.width)
        for (view,frame) in zip(subviews,plan.frames) {
            view.place(at:CGPoint(x:bounds.minX+frame.minX,y:bounds.minY+frame.minY),
                       anchor:.topLeading,proposal:ProposedViewSize(frame.size))
        }
    }
}

struct RefreshAccountTag: View {
    let name: String
    let status: String
    @ScaledMetric(relativeTo:.caption) private var fontSize = CGFloat(T.typeCaptionSize)

    private var style: (text:String, tint:Color) {
        switch status {
        case "ok": ("成功",green)
        case "orders": ("已读",green)
        case "details": ("核对",blue)
        case "fail": ("失败",danger)
        case "running": ("更新",blue)
        default: ("等待",muted)
        }
    }

    var body: some View {
        let title = name.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        let marker = style
        HStack(spacing:4) {
            // Reserve the same two-character status width for the checkmark.
            Text(marker.text).opacity(status == "ok" ? 0 : 1)
                .overlay { if status == "ok" { Text("✓") } }
                .fixedSize(horizontal:true,vertical:false)
            Text(verbatim:title)
        }
        .font(.system(size:fontSize,weight:.semibold))
        .lineLimit(1)
        .foregroundStyle(marker.tint)
        .padding(.horizontal,8).padding(.vertical,5)
        .background(marker.tint.opacity(0.1),in:.rect(cornerRadius:7))
        .accessibilityElement(children:.ignore)
        .accessibilityLabel(Text(verbatim:"\(marker.text) \(title)"))
    }
}

private struct RefreshRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    var body: some View {
        Circle().fill(T.brandPrimaryBg).frame(width:42,height:42)
            .overlay {
                Circle().stroke(blue.opacity(0.24),lineWidth:3)
                    .overlay {
                        Circle().trim(from:0,to:0.26)
                            .stroke(blue,style:StrokeStyle(lineWidth:3,lineCap:.round))
                            .rotationEffect(.degrees(reduceMotion ? -126 : (spinning ? 234 : -126)))
                    }
                    .padding(10.5)
            }
            .animation(reduceMotion ? nil : .linear(duration:0.95).repeatForever(autoreverses:false),
                       value:spinning)
            .onAppear { spinning = true }
            .accessibilityHidden(true)
    }
}

private struct RefreshBar: View {
    let fraction: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(T.neutralBgFill)
                .overlay(alignment:.leading) {
                    Capsule()
                        .fill(LinearGradient(colors:[blue,T.brandPrimaryHover],startPoint:.leading,endPoint:.trailing))
                        .frame(width:proxy.size.width*min(1,max(0,fraction)))
                }
                .animation(reduceMotion ? nil : .easeOut(duration:Double(T.motionNormalMs)/1000),value:fraction)
        }
        .frame(height:5)
        .accessibilityHidden(true)
    }
}

struct ProgressPanel: View {
    let job: Refresh
    var body: some View {
        Panel {
            HStack(spacing:12) {
                RefreshRing()
                VStack(alignment:.leading,spacing:4) {
                    Text("正在刷新快递…").font(.system(size:15,weight:.bold)).foregroundStyle(ink)
                    Text(job.names.isEmpty ? "正在同步记录" : "正在同步 · "+job.current).font(.caption).foregroundStyle(muted)
                }
                Spacer()
                HStack(alignment:.firstTextBaseline,spacing:1) {
                    Text("\(job.finished)").font(.system(size:19,weight:.bold)).foregroundStyle(blue)
                    Text("/\(job.names.count)").font(.system(size:13,weight:.bold)).foregroundStyle(muted)
                }
                .monospacedDigit().fixedSize()
                .accessibilityElement(children:.ignore)
                .accessibilityLabel("已核对 \(job.finished) 个账号，共 \(job.names.count) 个")
            }
            RefreshBar(fraction:job.fraction)
            if !job.names.isEmpty {
                RefreshTagFlow {
                    ForEach(job.names.keys.sorted(),id:\.self) { id in
                        RefreshAccountTag(name:job.names[id] ?? "",status:job.result[id] ?? "idle")
                    }
                }
                .frame(maxWidth:.infinity,alignment:.leading)
            }
        }.overlay { RoundedRectangle(cornerRadius:16).strokeBorder(T.neutralBorderBlue) }
    }
}
private struct FailureList: View {
    let failures: [Account]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        VStack(spacing:9) {
            if !failures.isEmpty {
                Hint(text:"\(failures.count) 个账号未更新，旧包裹已保留。其他账号可正常使用。",
                     icon:"alert",color:T.goldDarkText,bg:T.semanticWarningBg)
            }
            ForEach(failures) { a in
                let f = model.hub.error(a.id)
                let login = ["verification","parse","login_required","cookie_expired","captcha"].contains(f?.reason ?? "")
                Panel {
                    HStack {
                        Logo(channel:a.channel)
                        Text(a.label).font(.system(size:15,weight:.bold))
                        Spacer()
                        Chip(label:a.status == "expired" ? "Cookie 失效" : "未更新",color:danger,bg:T.semanticDangerBg)
                    }
                    Text(f?.detail ?? "更新失败").font(.system(size:13)).foregroundStyle(muted)
                    if a.last_sync_at != nil { Text("旧数据 · "+whenText(a.last_sync_at)).font(.caption).foregroundStyle(muted) }
                    HStack {
                        Action(title:login ? "只重试接口" : "单独重试「\(a.label)」",secondary:login) {
                            Task { await model.refreshAll("manual",ids:[a.id]) }
                        }
                        if login {
                            Action(title:f?.reason == "parse" ? "去官方页读取" : "去重登"+a.remark_name) {
                                nav.path.append(.login(a.channel,a.id,browse:f?.reason == "parse"))
                            }
                        }
                    }
                }.overlay { RoundedRectangle(cornerRadius:16).strokeBorder(login ? T.semanticDangerBgBorder : T.semanticWarningBgBorder) }
            }
            if failures.count > 1 {
                Action(title:"一键重试全部失败账号",secondary:true) {
                    Task { await model.refreshAll("manual",ids:Set(failures.map(\.id))) }
                }
            }
            ForEach(model.hub.active.filter { model.hub.detailNotice($0.id) != nil }) { a in
                HStack(spacing:10) {
                    Logo(channel:a.channel)
                    VStack(alignment:.leading,spacing:3) {
                        Text(a.label+" · 订单读取成功").font(.system(size:13,weight:.semibold)).foregroundStyle(green)
                        Text(model.hub.detailNotice(a.id) ?? "").font(.caption).foregroundStyle(muted)
                    }
                    Spacer(minLength:0)
                    Button { Task { await model.refreshAll("manual",ids:[a.id]) } } label: {
                        Chip(label:"重试物流").fixedSize()
                    }
                }.padding(12).background(.white,in:.rect(cornerRadius:13))
            }
            ForEach(model.recoveries.keys.sorted(),id:\.self) { id in
                if model.hub.accounts[id]?.deleted == 0 && !model.hub.hasStaleData(id) {
                    Hint(text:(model.recoveries[id] ?? "")+" · 重试成功，已更新",icon:"check_circle",color:green,bg:T.semanticPickedBg)
                }
            }
        }
    }
}
