import SwiftUI


#if DEBUG
/// Explicit Xcode device test. No URL scheme, network listener, identifier,
/// page text, form input, order data or credential is exposed to the Mac.
enum PairedRun {
    static var channel: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of:"-expressOpenAccount"), i+1 < args.count,
              platforms.contains(args[i+1]) else { return nil }
        return args[i+1]
    }
    static let file = URL.cachesDirectory.appending(path:"express-device-state")
    enum Stage: String {
        case starting, presented, inactive, loading, login, limited, challenge, list, verified, saved, failed, unavailable, changed, busy, detail, orders, apprequired, home, homepage, signin, identity, shopping, download
    }
    static func record(_ stage: Stage, _ n: Int = 0, _ hint: String = "") {
        guard let channel else { return }
        let value = [channel,stage.rawValue,String(n),hint].joined(separator:" ")
        try? Data(value.utf8).write(to:file,options:[.atomic,.completeFileProtection])
    }
}
#endif

struct RootView: View {
    #if DEBUG
    @State private var initialRoute = false
    #endif
    @State private var nav = Router()
    @Environment(AppModel.self) private var model
    var body: some View {
        NavigationStack(path:$nav.path) {
            VStack(spacing:0) {
                switch nav.root {
                case "channel": ChannelList()
                case "mine": MineView()
                default: HomeView()
                }
                TabStrip()
            }
            .toolbar(.hidden,for:.navigationBar)
            .navigationDestination(for:Route.self) { route in
                switch route {
                case .detail(let id): DetailView(id:id)
                case .login(let key,let id,let browse):
                    if platforms.contains(key), let site = model.sites[key] {
                        LoginView(channel:key,site:site,account:id.flatMap { model.hub.accounts[$0] },browse:browse)
                    }
                case .phones: PhonesPage()
                case .grouping: GroupSettings()
                case .refresh: RefreshSettings()
                case .sync: if !Connection.bundled { ConnectionPage() }
                }
            }
        }
        .environment(\.colorScheme,.light)
        .preferredColorScheme(nav.path.isEmpty ? .dark : .light)
        .tint(blue)
        .foregroundStyle(ink)
        .background(T.neutralBgPage)
        .sheet(item:$nav.sheet) { popup in
            PopupView(popup:popup)
                .preferredColorScheme(.light)
                .presentationBackground(T.neutralBgPage)
                .presentationDragIndicator(.visible)
        }
        .alert(nav.confirm?.title ?? "",isPresented:Binding(get:{nav.confirm != nil},set:{ if !$0 { nav.confirm = nil } }),presenting:nav.confirm) { value in
            Button(value.ok,role:value.destructive ? .destructive : nil) { value.action() }
            Button("取消",role:.cancel) {}
        } message: { Text($0.body) }
        .overlay(alignment:.bottom) { ToastView() }
        .environment(nav)
        #if DEBUG
        .task {
            guard !initialRoute else { return }
            initialRoute = true
            guard let channel = PairedRun.channel else {
                try? FileManager.default.removeItem(at:PairedRun.file)
                return
            }
            let matches = model.hub.active.filter { $0.channel == channel }
            guard matches.count < 2 else { PairedRun.record(.unavailable); return }
            if ReadProgress.channel == channel { ReadProgress.start() }
            PairedRun.record(.starting)
            nav.root = "channel"
            await Task.yield()
            nav.path = [.login(channel,matches.first?.id)]
        }
        #endif
    }
}
struct ToastView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if !model.toast.isEmpty {
            Text(model.toast).font(.system(size:13,weight:.semibold)).foregroundStyle(.white)
                .padding(12).background(T.navyBase.opacity(0.94),in:.rect(cornerRadius:15))
                .padding(.horizontal,16).padding(.bottom,80).allowsHitTesting(false)
        }
    }
}
private struct TabStrip: View {
    @Environment(Router.self) private var nav
    var body: some View {
        HStack(spacing:0) {
            ForEach(["express","channel","mine"],id:\.self) { key in
                let chosen = nav.root == key
                Button {
                    nav.root = key
                } label: {
                    VStack(spacing:4) {
                        Icon(name:"tab_\(key)_\(chosen ? "active":"normal")",size:22)
                        Text(["express":"快递","channel":"渠道","mine":"我的"][key] ?? "")
                            .font(.system(size:11,weight:chosen ? .bold : .regular)).foregroundStyle(chosen ? blue : muted)
                    }.frame(maxWidth:.infinity).padding(.vertical,9).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityIdentifier("tab-"+key)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }.background(.white)
    }
}
