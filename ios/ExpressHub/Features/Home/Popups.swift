import SwiftUI

struct PopupView: View {
    let popup: Popup
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        Group {
            switch popup {
            case .menu: MenuPanel().presentationDetents([.height(430),.large])
            case .filter: FilterPanel(seed:nav.filter)
            case .group: GroupPanel(initial:model.hub.mode(nav.tab)).presentationDetents([.medium,.large])
            case .mallScreenshot: ManualPanel(parcel:nil,screenshot:true)
            case .manual(let id): ManualPanel(parcel:id.flatMap { model.hub.parcels[$0] })
            case .codes(let group): CodeList(group:group).presentationDetents([.medium,.large])
            case .code(let id): EditPanel(action:popup,seed:model.hub.parcels[id]?.pickup_code ?? "")
            case .correct(let id): EditPanel(action:popup,seed:model.hub.parcels[id]?.phone_tail ?? "")
            case .rename(let id): EditPanel(action:popup,seed:model.hub.accounts[id]?.remark_name ?? "")
            case .remark(let tail): EditPanel(action:popup,seed:model.hub.phones[tail]?.remark ?? "")
            }
        }.overlay(alignment:.bottom) { ToastView() }
    }
}
struct SheetBody<Content: View>: View {
    let title: String
    let subtitle: String
    var close = true
    @ViewBuilder var content: () -> Content
    @Environment(Router.self) private var nav
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    if !close { Spacer() }
                    Text(title).font(.system(size:18,weight:.bold))
                    Spacer()
                    if close {
                        Button { nav.sheet = nil } label: {
                            Icon(name:"ic_close",size:16,color:muted).padding(7).background(T.neutralBorderLight,in:.circle)
                        }.accessibilityLabel("关闭")
                    }
                }
                Text(subtitle).font(.system(size:12)).foregroundStyle(muted)
                    .frame(maxWidth:.infinity,alignment:close ? .leading : .center)
                content()
            }.padding(.horizontal,18).padding(.vertical,26).foregroundStyle(ink)
        }.scrollDismissesKeyboard(.interactively)
    }
}
private struct MenuPanel: View {
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    var body: some View {
        SheetBody(title:"快递快捷菜单",subtitle:"添加、筛选和刷新快递",close:false) {
            Panel(padding:0,spacing:0) {
                item("plus","添加快递","选择购物渠道、填写单号或识别抖音截图",blue) { nav.sheet = .manual(nil) }
                Divider()
                item("filter","筛选快递","按购物渠道、来源账号和手机号尾号筛选",T.semanticPendingDot) { nav.sheet = .filter }
                Divider()
                item("refresh","刷新快递","更新全部账号的物流和同步记录",green) {
                    nav.sheet = nil
                    nav.root = "express"
                    Task { await model.refreshAll("menu") }
                }
            }
            Action(title:"取消",secondary:true) { nav.sheet = nil }
        }
    }
    private func item(_ icon: String, _ title: String, _ subtitle: String, _ color: Color, _ tap: @escaping () -> Void) -> some View {
        Button(action:tap) {
            HStack(spacing:12) {
                Icon(name:"ic_"+icon,size:20,color:.white).frame(width:42,height:42).background(color,in:.rect(cornerRadius:13))
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:16,weight:.bold))
                    Text(subtitle).font(.system(size:12)).foregroundStyle(muted)
                }.multilineTextAlignment(.leading)
                Spacer()
                Icon(name:"ic_chevron_right",size:15,color:muted)
            }.padding(15).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityIdentifier("menu-"+icon)
    }
}

private struct FilterPanel: View {
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    @State private var filter: Filter
    init(seed: Filter) { _filter = State(initialValue:seed) }
    var body: some View {
        let h = model.hub
        let rows = h.visible
        let result = rows.filter(filter.matches)
        let accounts = h.accounts.values.filter { a in (a.deleted == 0 && platforms.contains(a.channel)) || rows.contains { $0.account_client_id == a.id } }
        let sources = ShoppingSource.allCases.map(\.id).filter { id in
            platforms.contains(id) || filter.channel.contains(id) || rows.contains { $0.shoppingChannel == id }
        }
        let tails = h.tails.map(\.id) + (rows.contains { $0.phone_tail.isEmpty } ? [""] : [])
        SheetBody(title:"筛选快递 · \(result.count) 件",subtitle:"同类条件可多选，不同类别同时生效。当前分类 \(result.filter { $0.status_category == nav.tab }.count) 件") {
            Field(placeholder:"搜索商品、单号、取件码或地点",value:$filter.query).accessibilityIdentifier("keyword")
            options("购物渠道",sources+["manual"],$filter.channel) { $0 == "manual" ? "全部手动单" : channels[$0] ?? $0 }
            options("来源账号",accounts.map(\.id).sorted()+["manual"],$filter.account) { h.accounts[$0]?.label ?? "手动添加" }
            options("手机号尾号",tails,$filter.tail) { tail in
                tail.isEmpty ? "尾号未知" : ((h.phones[tail]?.remark ?? "")+" "+tail).clean
            }
            HStack {
                Action(title:"重置",secondary:true) { filter = Filter() }
                Action(title:"查看 \(result.count) 件") {
                    nav.filter = filter
                    if let first = result.first, !result.contains(where:{ $0.status_category == nav.tab }) { nav.tab = first.status_category }
                    nav.root = "express"
                    nav.sheet = nil
                }.accessibilityIdentifier("apply-filter")
            }
        }
    }
    @ViewBuilder private func options(_ title: String, _ keys: [String], _ selection: Binding<Set<String>>, _ name: @escaping (String) -> String) -> some View {
        Text(title).font(.system(size:14,weight:.bold))
        if keys.isEmpty { Text("添加或同步包裹后自动识别").font(.caption).foregroundStyle(muted) }
        LazyVGrid(columns:[GridItem(.adaptive(minimum:100))]) {
            ForEach(keys,id:\.self) { key in
                let chosen = selection.wrappedValue.contains(key)
                Choice(text:name(key),selected:chosen) {
                    if chosen { selection.wrappedValue.remove(key) }
                    else { selection.wrappedValue.insert(key) }
                }
            }
        }
    }
}
private struct GroupPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @State private var mode: String
    @State private var global = false
    init(initial: String) { _mode = State(initialValue:initial) }
    var body: some View {
        SheetBody(title:"切换分组",subtitle:"只改当前分类，或同时更新所有分类") {
            ForEach(modes,id:\.self) { key in
                Choice(text:modeNames[key] ?? key,selected:mode == key) { mode = key }
            }
            Toggle("应用到待取件、在途和已取件",isOn:$global).font(.subheadline).tint(green)
            Action(title:"确认分组") {
                let value = mode, all = global, tab = nav.tab
                model.save { ledger in
                    if all {
                        try ledger.pref("group_rule",value)
                        for t in tabs { try ledger.pref("group_rule_"+t,"inherit") }
                    } else { try ledger.pref("group_rule_"+tab,value) }
                }
                nav.sheet = nil
            }
        }
    }
}
private struct CodeList: View {
    let group: ParcelGroup
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        let ids = Set(group.items.map(\.id))
        let items = model.hub.selected("pending",nav.filter).filter { ids.contains($0.id) }
        SheetBody(title:"取件码清单 · \(items.count) 件",subtitle:group.title+" · 缺码包裹附带说明") {
            ForEach(items) { p in
                Panel {
                    HStack {
                        Logo(channel:p.logo)
                        Text(p.courier+" · "+(p.phone_tail.nilIfEmpty ?? "未知尾号")).font(.system(size:13,weight:.bold))
                        Spacer()
                        if !p.pickup_code.isEmpty {
                            Button { model.copy(p.pickup_code,"取件码") } label: { Chip(label:p.pickup_code,size:15) }
                        } else { Text("缺码，请核对").foregroundStyle(T.goldDarkText).font(.caption) }
                    }
                    Text(p.title).font(.caption).foregroundStyle(muted).lineLimit(1)
                }
            }
            Action(title:"复制整组",icon:"copy") {
                model.copy(ParcelGroup(id:group.id,title:group.title,items:items).codes,"整组取件码")
            }.disabled(items.isEmpty)
        }
    }
}
private struct ManualPanel: View {
    let parcel: Parcel?
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @State private var draft: Manual
    @State private var editCourier = false
    @State private var saving = false
    @State private var errorText = ""
    @State private var screenshot: Bool
    @State private var manualDraft = Manual()
    @State private var showSources = false
    @State private var imageReady = false
    @State private var needsStatus = false
    @State private var scanning = false
    init(parcel: Parcel?,screenshot: Bool = false) {
        self.parcel = parcel
        _screenshot = State(initialValue:screenshot)
        _draft = State(initialValue:Manual(tracking:parcel?.tracking_no ?? "",company:parcel?.courier ?? "",
            title:parcel?.title ?? "",atStation:parcel?.pending ?? true,code:parcel?.pickup_code ?? "",
            location:parcel?.location_name ?? "",phone:parcel?.phone_tail ?? "",source:parcel?.shoppingSource))
    }
    var body: some View {
        SheetBody(title:screenshot ? "抖音商城截图导入" : parcel == nil ? "手动添加快递单号" : "编辑手动快递",
                  subtitle:screenshot ? "只在本机识别，图片不上传。确认后仅同步包裹字段。" : "可输入 4 位尾号或 11 位手机号，仅尾号同步到服务器") {
            if parcel == nil {
                HStack {
                    Choice(text:"手动填写",selected:!screenshot) {
                        if screenshot {
                            draft = manualDraft
                            needsStatus = false
                            imageReady = false
                            screenshot = false
                            showSources = false
                        }
                    }.accessibilityIdentifier("mode-manual")
                    Choice(text:"抖音截图识别",selected:screenshot) {
                        if !screenshot {
                            manualDraft = draft
                            screenshot = true
                            showSources = false
                            editCourier = false
                        }
                    }.accessibilityIdentifier("mode-screenshot")
                }.disabled(scanning || saving)
            }
            if screenshot {
                ScreenshotPicker(draft:$draft,ready:$imageReady,needsStatus:$needsStatus,busy:$scanning)
                    .disabled(saving)
            }
            if !screenshot || imageReady { editor }
        }
        .onChange(of:draft) { _,_ in errorText = "" }
    }
    @ViewBuilder private var editor: some View {
            Button { showSources.toggle() } label: {
                HStack {
                    Text("购物渠道").font(.system(size:14,weight:.bold)).foregroundStyle(ink)
                    Spacer()
                    Text(draft.source?.rawValue ?? "请选择（选填）").font(.system(size:14,weight:.semibold)).foregroundStyle(blue)
                    Icon(name:"ic_chevron_right",size:15,color:muted).rotationEffect(.degrees(showSources ? 90 : 0))
                }.padding(.horizontal,14).frame(minHeight:44).background(T.brandPrimaryBgSoft,in:.rect(cornerRadius:12))
            }.buttonStyle(.plain).accessibilityIdentifier("source-picker")
            if showSources {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:92))],spacing:8) {
                    ForEach(ShoppingSource.allCases) { source in
                        Choice(text:source.rawValue,selected:draft.source == source) {
                            draft.source = source
                            showSources = false
                        }.accessibilityIdentifier("source-"+source.id)
                    }
                    if !screenshot {
                        Choice(text:"不指定",selected:draft.source == nil) {
                            draft.source = nil
                            showSources = false
                        }.accessibilityIdentifier("source-none")
                    }
                }
            }
            Text("快递单号 *").font(.system(size:13,weight:.bold))
            Field(placeholder:"请输入至少 6 位单号",value:$draft.tracking,keyboard:.asciiCapable).accessibilityIdentifier("manual-tracking")
            HStack {
                Text(draft.company.isEmpty ? "自动识别 · "+Rules.company(draft.tracking) : "快递公司 · "+draft.company)
                    .font(.caption).foregroundStyle(green)
                Spacer()
                Button { editCourier.toggle() } label: { Chip(label:editCourier ? "收起" : "修改快递公司") }
            }
            if editCourier {
                Field(placeholder:"快递公司",value:$draft.company)
                LazyVGrid(columns:[GridItem(.adaptive(minimum:96))]) {
                    ForEach(Set(carriers.values).sorted(),id:\.self) { name in
                        Choice(text:name,selected:draft.company == name) { draft.company = name; editCourier = false }
                    }
                }
            }
            Text(needsStatus ? "未能确认物流状态，请选择" : "当前状态").font(.system(size:13,weight:.bold))
            HStack {
                Choice(text:"已到驿站",selected:!needsStatus && draft.atStation) { draft.atStation = true; needsStatus = false }
                Choice(text:"还在路上",selected:!needsStatus && !draft.atStation) { draft.atStation = false; needsStatus = false }
            }
            HStack {
                if draft.atStation {
                    Field(placeholder:"取件码 *",value:$draft.code).accessibilityIdentifier("manual-code")
                }
                Field(placeholder:draft.atStation ? "取件地点" : "当前 / 预计地点",value:$draft.location)
                    .accessibilityIdentifier("manual-location")
            }
            Field(placeholder:"商品名称或备注（选填）",value:$draft.title).accessibilityIdentifier("manual-title")
            Text("收件手机号尾号").font(.system(size:13,weight:.bold))
            let tail = try? Rules.phone(draft.phone)
            if !model.hub.tails.isEmpty {
                LazyVGrid(columns:[GridItem(.adaptive(minimum:91))]) {
                    ForEach(model.hub.tails) { t in
                        Choice(text:(t.remark+" "+t.id).clean,selected:tail?.digits == t.id) { draft.phone = t.id }
                    }
                }
            }
            Field(placeholder:"4 位尾号或 11 位手机号（选填）",value:$draft.phone,keyboard:.numberPad)
                .accessibilityIdentifier("manual-phone")
            if let tail, !tail.digits.isEmpty {
                Text("已提取尾号 "+tail.digits+(tail.mask.isEmpty ? "" : " · \(tail.mask) 只保存在本机"))
                    .font(.caption).foregroundStyle(green)
            } else if tail == nil { Text("请填 4 位尾号或 11 位手机号").font(.caption).foregroundStyle(T.goldDarkText) }
            if !errorText.isEmpty { Text(errorText).font(.subheadline).foregroundStyle(danger) }
            Action(title:screenshot ? "核对无误，保存包裹" : "保存并查看这个包裹") { save() }
                .disabled(saving || scanning || needsStatus).accessibilityIdentifier("manual-save")
    }
    private func save() {
        let input = draft, id = parcel?.id, fromScreenshot = screenshot
        saving = true
        Task {
            defer { saving = false }
            do {
                let p = try await model.edit { try $0.manual(input,edit:id,fromScreenshot:fromScreenshot) }
                nav.filter = Filter()
                nav.tab = p.status_category
                nav.root = "express"
                nav.sheet = nil
                nav.path = [.detail(p.id)]
            } catch {
                if draft == input { errorText = error.localizedDescription }
            }
        }
    }
}
private struct EditPanel: View {
    let action: Popup
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    @State private var value: String
    @State private var errorText = ""
    init(action: Popup, seed: String) { self.action = action; _value = State(initialValue:seed) }
    private var info: (String,String) {
        switch action {
        case .code: ("填写取件码","限 1 至 20 字，保存后归入待取件。")
        case .correct: ("纠正包裹尾号","只纠正这一件，可填 4 位尾号或 11 位手机号。")
        case .remark: ("修改尾号备注","保存后联动首页分组标题，最多 32 字。")
        default: ("修改账号备注","用于区分来源账号，最多 8 字。")
        }
    }
    var body: some View {
        SheetBody(title:info.0,subtitle:info.1) {
            Field(placeholder:info.0,value:$value).accessibilityIdentifier("edit-field")
            if !errorText.isEmpty { Text(errorText).font(.caption).foregroundStyle(danger) }
            Action(title:"保存") { save() }.accessibilityIdentifier("edit-save")
        }
        .onChange(of:value) { _,_ in errorText = "" }
        .presentationDetents([.height(285),.medium])
    }
    private func save() {
        let text = value
        Task {
            do {
                switch action {
                case .code(let id): try await model.edit { try $0.code(id,text) }; nav.tab = "pending"
                case .correct(let id):
                    try await model.edit { try $0.correct(id,text) }
                case .remark(let tail):
                    try await model.edit { d in
                        guard var profile = d.hub.phones[tail] else { throw Problem("尾号不存在") }
                        profile.remark = try text.validated(32,"备注",required:true)
                        profile.source = "manual"
                        profile.updated_at = stamp()
                        try d.store(profile)
                    }
                case .rename(let id):
                    try await model.edit { d in
                        var a = try d.account(id)
                        a.remark_name = try text.validated(8,"备注",required:true)
                        a.updated_at = stamp()
                        try d.store(a)
                    }
                default: return
                }
                nav.sheet = nil
                model.show("已保存")
            } catch {
                if text == value { errorText = error.localizedDescription }
            }
        }
    }
}
