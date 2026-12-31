import SwiftUI
import WebKit

struct ChannelList: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        let accounts = model.hub.active
        VStack(spacing:0) {
            Overview(subtitle:"\(accounts.count) 个已绑账号 · 每个账号独立存放登录凭证")
            ScrollView {
                LazyVStack(spacing:11) {
                    if accounts.isEmpty { Hint(text:"每个渠道可添加 3 个账号。登录由官方网页处理，登录凭证仅存本机。") }
                    ForEach(platforms,id:\.self) { key in
                        ChannelPanel(channel:key,accounts:accounts.filter { $0.channel == key })
                    }
                    Button { nav.sheet = .mallScreenshot } label: {
                        Panel {
                            HStack(spacing:12) {
                                Logo(channel:"douyin")
                                VStack(alignment:.leading,spacing:4) {
                                    Text("抖音商城截图导入").font(.system(size:15,weight:.bold))
                                    Text("识别快递单号，核对后手动保存").font(.caption).foregroundStyle(muted)
                                }
                                Spacer()
                                Icon(name:"ic_chevron_right",size:15,color:muted)
                            }
                        }
                    }.buttonStyle(.plain).accessibilityIdentifier("mall-from-image")
                }.padding(14)
            }
        }.background(T.neutralBgPage)
    }
}

private struct ChannelPanel: View {
    let channel: String
    let accounts: [Account]
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    private var name: String { channels[channel] ?? channel }
    var body: some View {
        let full = accounts.count >= 3
        let failed = accounts.filter { model.readingText($0.id) == nil && (model.hub.error($0.id) != nil || $0.status == "expired") }.count
        let updating = accounts.filter { model.readingText($0.id) != nil }.count
        Panel(padding:0,spacing:0) {
            HStack(spacing:8) {
                Logo(channel:channel)
                Text(name).font(.system(size:16,weight:.bold))
                Chip(label:"已绑 \(accounts.count)/3",color:full ? T.goldDarkText : blue,bg:full ? T.semanticWarningBg : T.brandPrimaryBg)
                Spacer()
                Text(failed > 0 ? "\(failed) 个需处理" : (updating > 0 ? "\(updating) 个刷新中" : accounts.isEmpty ? "未绑定" : "\(accounts.count) 个正常"))
                    .font(.caption).foregroundStyle(failed > 0 ? danger : (accounts.isEmpty ? muted : green))
            }.padding(12).background(T.neutralBgSubtle)
            ForEach(model.hub.waitingForSlot.filter { $0.channel == channel }) { a in
                HStack {
                    Text(a.remark_name+" 暂无名额，未启用。腾出名额后同步将自动重试。")
                        .foregroundStyle(T.goldDarkText)
                    Spacer()
                    Button("取消等待") {
                        nav.ask("取消等待","只删除本机这个账号的登录状态，已有包裹和归档保留。","确认取消",danger:true) {
                            model.unbind(a.id)
                        }
                    }.fixedSize()
                }.font(.caption).padding(12).background(T.semanticWarningBg)
            }
            ForEach(accounts) { a in accountRow(a) }
            Button {
                if full {
                    nav.ask("已达 3 个账号上限","失效账号也占用名额，请先在本渠道账号行解绑一个账号。","查看账号") {}
                } else {
                    nav.ask("选择登录方式","内置官方网页仅在本机读取物流。已有本人 Cookie 可在网页底部选择手动导入。","内置网页登录") { nav.path.append(.login(channel,nil)) }
                }
            } label: {
                Text(full ? "已达 3 个账号上限，请先解绑" : "＋ 添加\(name)账号（还可再绑 \(3-accounts.count) 个）")
                    .font(.system(size:13,weight:.semibold)).foregroundStyle(full ? T.goldDarkText : blue)
                    .frame(maxWidth:.infinity,minHeight:44).background(full ? T.semanticWarningBg : T.brandPrimaryBgSoft)
            }.buttonStyle(.plain).accessibilityIdentifier("add-"+channel)
        }.clipShape(.rect(cornerRadius:16))
    }
    private func accountRow(_ a: Account) -> some View {
        let reading = model.readingText(a.id)
        let error = model.hub.error(a.id)
        let detail = model.hub.detailNotice(a.id)
        let fail = reading == nil && (error != nil || a.status == "expired")
        let chip = reading != nil ? (model.reading(a.id) ? "刷新中" : "待刷新") :
            a.status == "expired" ? "Cookie 失效" : fail ? "需处理" : detail != nil ? "订单已读" : "正常"
        let updated = a.last_sync_at.map { "上次核对 "+whenText($0) } ?? ""
        return VStack(alignment:.leading,spacing:8) {
            HStack(spacing:9) {
                Text(a.remark_name).font(.system(size:15,weight:.bold)).lineLimit(1)
                Chip(label:chip,color:reading != nil ? blue : fail ? danger : green,
                     bg:reading != nil ? T.brandPrimaryBg : fail ? T.semanticDangerBg : T.semanticPickedBg).fixedSize()
                Spacer()
                Button("备注") { nav.sheet = .rename(a.id) }
                Button("重登") { nav.path.append(.login(channel,a.id)) }
                Button("解绑") {
                    nav.ask("解绑"+a.label,"仅删除该号 Cookie、停止该号同步，不影响同渠道其他账号，已取件记录保留。","确认解绑",danger:true) {
                        model.unbind(a.id)
                    }
                }.tint(muted)
            }.font(.system(size:12,weight:.semibold))
            Text([a.masked_nick, a.phone_tail.isEmpty ? "" : "尾号 "+a.phone_tail,
                  updated, reading ?? error?.detail ?? detail ?? model.hub.local["summary/"+a.id] ?? ""].filter { !$0.isEmpty }.joined(separator:" · "))
                .font(.caption).foregroundStyle(fail ? T.goldDarkText : muted)
            HStack {
                if a.status != "expired" {
                    Button { nav.path.append(.login(channel,a.id,browse:true)) } label: { Chip(label:"查看官方订单") }
                }
                if reading != nil && model.reading(a.id) {
                    ProgressView().controlSize(.small).tint(blue)
                } else {
                    Button { Task { await model.refreshAll("manual",ids:[a.id]) } } label: {
                        Chip(label:detail != nil ? "重试物流" : "刷新该账号")
                    }.disabled(model.refresh.active)
                }
            }
            Divider()
        }.padding(.horizontal,13).padding(.top,10)
    }
}

private struct IsolatedBrowser: UIViewRepresentable {
    let page: OrderPage
    func makeUIView(context: Context) -> WKWebView { page.view }
    func updateUIView(_ host: WKWebView, context: Context) {}
}

struct LoginView: View {
    let channel: String
    let site: Site
    let account: Account?
    let browse: Bool
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @Environment(\.scenePhase) private var phase
    @State private var page: OrderPage?
    @State private var remark = ""
    @State private var imported = false
    @State private var input = ""
    @State private var manual = false
    @State private var message = ""
    @State private var busy = false
    @State private var compactPage = false
    @State private var duplicate: LoginResult?
    private var canConfirm: Bool {
        !busy && page?.verifiedNavigation == true && page?.loading == false
    }

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Icon(name:"ic_lock",size:14,color:T.goldDarkText)
                Text("https://"+(page?.host ?? "")).font(.caption).lineLimit(1)
                Spacer()
                if compactPage {
                    Button("确认读取") { confirm() }.font(.caption.bold()).disabled(!canConfirm)
                } else { Button { start() } label: { Chip(label:"换号") } }
                Button { page?.load(site.alternative) } label: { Chip(label:"备用入口") }
            }.padding(.horizontal,12).padding(.top,6)
            #if DEBUG
            if PairedRun.channel == channel && !browse {
                Text(account == nil ? "本机联调 · 登录并进入订单页后自动绑定，返回可停止" : "本机联调 · 登录后自动核对原账号，返回可停止").font(.caption2).foregroundStyle(muted)
            }
            #endif
            Text(message.nilIfEmpty ?? page?.status ?? "正在准备会话…")
                .font(.caption).foregroundStyle(message.isEmpty ? T.brandPrimaryActive : T.goldDarkText)
                .frame(maxWidth:.infinity,alignment:.leading).padding(12)
            if let page {
                GeometryReader { area in
                    let zoom = page.viewportScale
                    IsolatedBrowser(page:page).id(ObjectIdentifier(page))
                        .frame(width:max(1,area.size.width/zoom),height:max(1,area.size.height/zoom))
                        .scaleEffect(zoom,anchor:.topLeading)
                        .frame(width:area.size.width,height:area.size.height,alignment:.topLeading)
                        .clipped()
                        .overlay { if phase != .active { T.neutralBgPage } }
                        .onChange(of:area.size.width) { _,_ in if page.autoFit { page.fitWindow() } }
                }
                HStack(spacing:8) {
                    Button("缩小") { page.zoom(by:-0.1) }.disabled(page.viewportScale <= 0.3)
                    Text(page.zoomText).font(.subheadline.monospacedDigit()).foregroundStyle(ink).frame(minWidth:48)
                    Button("放大") { page.zoom(by:0.1) }.disabled(page.viewportScale >= 1)
                    Spacer(minLength:4)
                    Button("适应屏幕") { page.fitWindow() }
                    Button(compactPage ? "展开工具" : "收起工具") { compactPage.toggle() }
                }
                .font(.system(size:13,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.82)
                .frame(minHeight:40).padding(.horizontal,12).background(T.brandPrimaryBgSoft)
            } else { ProgressView().frame(maxWidth:.infinity,maxHeight:.infinity) }
            if !compactPage {
                VStack(spacing:8) {
                    if manual {
                        Field(placeholder:"Cookie 请求头的值，仅限本人会话",value:$input,secret:true)
                        Action(title:"在独立会话中验证") {
                            do {
                                guard let page else { return }
                                let snapshot = try page.manualSession(input.clean)
                                input = ""
                                manual = false
                                start(snapshot)
                            } catch { message = error.localizedDescription }
                        }.disabled(input.isEmpty)
                    } else {
                        HStack {
                            Field(placeholder:"账号备注（最多 8 字）",value:$remark)
                            Action(title:busy ? "正在核验…" : "确认读取") { confirm() }
                                .disabled(!canConfirm)
                                .accessibilityIdentifier("login-confirm")
                        }
                    }
                    HStack(spacing:5) {
                        Text("独立会话 · Cookie 仅存本机").font(.caption2).foregroundStyle(muted)
                        Spacer()
                        Button { page?.load(site.home) } label: { Chip(label:"官网") }
                        Button { page?.load(site.orders) } label: { Chip(label:"订单页") }
                        Button { manual.toggle(); input = "" } label: { Chip(label:manual ? "网页登录" : "手动导入") }
                    }
                }.padding(12).background(.white)
            }
        }
        .background(T.neutralBgPage)
        .navigationTitle((channels[channel] ?? channel)+(browse ? " 官方订单" : " 官方登录")).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement:.topBarTrailing) {
                Button("刷新") {
                    message = ""
                    page?.view.reload()
                }
                .disabled(busy || page?.loading == true)
            }
        }
        .onAppear {
            if page == nil {
                let n = model.hub.active.filter { $0.channel == channel }.count
                remark = account?.remark_name ?? (n == 0 ? "主号" : "账号\(n+1)")
                var resume = browse
                #if DEBUG
                if PairedRun.channel == channel, ProcessInfo.processInfo.arguments.contains("-expressUseLocalLogin") { resume = true }
                #endif
                if resume, let account, let data = try? model.vault.session(model.config.scope,account.id),
                   let saved = try? JSONDecoder().decode(LoginSession.self,from:data),
                   (try? saved.verify(site,account)) != nil {
                    start(saved)
                    imported = account.bind_method == "manual_cookie"
                } else { start() }
            }
        }
        #if DEBUG
        .task(id:phase) { await finishPairedLogin() }
        #endif
        .onDisappear { page?.close(); page = nil; input = ""; duplicate = nil }
        .alert("已绑定同一平台账号",isPresented:Binding(get:{duplicate != nil},set:{ if !$0 { duplicate = nil } }),presenting:duplicate) { result in
            Button("更新原 Cookie") { Task { await save(result,replace:true) } }
            Button("换号",role:.cancel) { start() }
        } message: { _ in Text("保留原账号备注和历史，只更新这台设备上的登录凭证。") }
    }

    #if DEBUG
    @MainActor private func finishPairedLogin() async {
        guard PairedRun.channel == channel, !browse else { return }
        guard phase == .active else { PairedRun.record(.inactive); return }
        PairedRun.record(.presented)
        var ready = 0
        while !Task.isCancelled {
            do { try await Task.sleep(for:.milliseconds(700)) } catch { return }
            guard phase == .active, let page, !manual, !imported else { continue }
            if busy { continue }
            let host = page.host.lowercased()
            if host.has("login|passport|auth") {
                PairedRun.record(.login,0,await page.signInPresentation())
                ready = 0
                continue
            }
            if page.loadError != nil { PairedRun.record(.unavailable); continue }
            if !page.verifiedNavigation || page.loading { PairedRun.record(.loading); ready = 0; continue }
            do {
                let state = try await page.surface()
                if state == "captcha" { PairedRun.record(.challenge); ready = 0; continue }
                if state == "login" { PairedRun.record(.login,0,page.diagnosticPath); ready = 0; continue }
                guard try await page.renderedList() else {
                    let kind: PairedRun.Stage = state == "detail" ? .detail : await page.pairedLanding()
                    PairedRun.record(kind,0,page.diagnosticPath)
                    ready = 0
                    continue
                }
                let count = Int(state.split(separator:":").last ?? "") ?? 0
                PairedRun.record(.list,count,page.diagnosticPath)
                ready += 1
                guard ready >= 3 else { continue }
                if let account,try await !page.sameSession(channel,account.platform_uid) {
                    PairedRun.record(.changed)
                    message = "当前账号与原绑定不同，请换回原账号"
                    return
                }
                guard await page.hasIdentity(channel) else { PairedRun.record(.identity,0,page.diagnosticPath); continue }
                guard !busy, self.page === page, !Task.isCancelled else { return }
                busy = true
                defer { busy = false }
                PairedRun.record(.verified,count,page.diagnosticPath)
                if ReadProgress.channel == channel { ReadProgress.start(); ReadProgress.event("binding","list") }
                let result = try await page.confirm(channel,imported:false,binding:true)
                guard self.page === page, phase == .active, !Task.isCancelled else { return }
                try await model.bind(channel,remark,result,false,account)
                PairedRun.record(.saved,result.rows.count,page.diagnosticPath)
                ReadProgress.event("binding","saved")
                nav.close()
                return
            } catch {
                if ready >= 3 {
                    PairedRun.record(.failed,0,page.diagnosticPath)
                    message = error.localizedDescription
                    return
                }
            }
        }
    }
    #endif

    private func start(_ snapshot: LoginSession? = nil) {
        page?.close()
        let next = OrderPage(site)
        page = next
        imported = snapshot != nil
        message = ""
        Task {
            if let snapshot { await next.setup(snapshot) }
            guard page === next else { return }
            var entry = snapshot?.target ?? site.orders
            #if DEBUG
            if PairedRun.channel == channel && snapshot == nil {
                let args = ProcessInfo.processInfo.arguments
                if args.contains("-expressAlternateOrder") { entry = site.alternative }
                if args.contains("-expressBuyerList") { entry = site.orders }
                if args.contains("-expressSiteHome") { entry = site.home }
            }
            #endif
            next.load(entry)
        }
    }
    private func confirm() {
        guard let page else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                let result = try await page.confirm(channel,imported:imported,binding:true)
                guard self.page === page else { return }
                if account == nil && model.hub.active.contains(where:{ $0.channel == channel && $0.platform_uid == result.identity }) {
                    duplicate = result
                } else if account == nil {
                    let label = result.maskedNick.nilIfEmpty ?? "已核验平台身份"
                    let summary = result.orderList ? "订单读取成功，保存后自动刷新该账号的物流" : "保存后自动读取该账号的订单和物流"
                    nav.ask("确认绑定「\(remark.clean.nilIfEmpty ?? "主号")」","\(label)\n\(summary)。取消可修改备注或换号。","保存账号") {
                        Task { await save(result,replace:false) }
                    }
                } else if browse && result.rows.isEmpty && !result.orderList { message = "请进入我的订单或物流详情后再读取" }
                else { await save(result,replace:false) }
            } catch { message = error.localizedDescription }
        }
    }
    private func save(_ result: LoginResult,replace: Bool) async {
        do {
            try await model.bind(channel,remark,result,replace,account)
            #if DEBUG
            if PairedRun.channel == channel { PairedRun.record(.saved,result.rows.count,page?.diagnosticPath ?? "") }
            #endif
            nav.close()
        } catch { message = error.localizedDescription }
    }
}
