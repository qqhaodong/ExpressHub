import SwiftUI
import UserNotifications

private struct SettingLink: View {
    let icon: String
    let title: String
    var info = ""
    var color: Color = blue
    var tap: () -> Void
    var body: some View {
        Button(action:tap) {
            HStack(spacing:10) {
                Icon(name:"ic_"+icon,size:17,color:color).frame(width:34,height:34)
                    .background(color.opacity(0.09),in:.rect(cornerRadius:11))
                Text(title).font(.system(size:14,weight:.bold))
                Spacer()
                Text(info).font(.caption).foregroundStyle(muted).lineLimit(2)
                Icon(name:"ic_chevron_right",size:14,color:muted)
            }.padding(.horizontal,14).padding(.vertical,13).contentShape(.rect)
        }.buttonStyle(.plain)
    }
}

private struct SettingToggle: View {
    let key: String
    let title: String
    var initial = true
    @Environment(AppModel.self) private var model
    var body: some View {
        Toggle(title,isOn:Binding(get:{ model.hub.on(key,initial) },set:{ model.set(key,String($0)) }))
            .font(.system(size:14,weight:.semibold)).tint(green)
            .padding(.horizontal,14).padding(.vertical,9)
    }
}
struct MineView: View {
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    @State private var showingKey = false
    @State private var newKey = ""
    private var summary: String {
        if !model.hasAPI { return "记录保存在本机" }
        if model.syncStatus.hasPrefix("同步失败") { return "暂未同步，已保留本机记录" }
        if !model.hub.dirty.isEmpty { return "\(model.hub.dirty.count) 条变更待同步" }
        if let last = model.hub.local["lastSync"] { return "上次同步 " + whenText(last) }
        return "等待首次同步"
    }
    var body: some View {
        let h = model.hub
        VStack(spacing:0) {
            Banner(title:"我的",subtitle:"偏好与记录管理",menu:false) {
                HStack(spacing:10) {
                    Icon(name:"ic_shield",size:23,color:T.goldChampagne)
                    VStack(alignment:.leading,spacing:4) {
                        Text(summary).font(.system(size:14,weight:.bold))
                        Text("登录凭证和截图仅在本机处理")
                            .font(.system(size:11)).foregroundStyle(.white.opacity(0.82))
                    }
                    Spacer()
                }.padding(.horizontal,13).padding(.vertical,4)
            }
            ScrollView {
                VStack(spacing:12) {
                    Panel(padding:0,spacing:0) {
                        SettingLink(icon:"people",title:"手机号尾号与备注",info:"自动识别 \(h.phones.count) 个") { nav.path.append(.phones) }
                            .accessibilityIdentifier("phones")
                        Divider()
                        SettingLink(icon:"sliders",title:"分组上下级偏好",info:modeNames[h.mode(nav.tab)] ?? "",color:T.semanticPendingDot) { nav.path.append(.grouping) }
                        Divider()
                        SettingLink(icon:"refresh",title:"后台刷新与本地通知",color:green) { nav.path.append(.refresh) }
                        Divider()
                        if Connection.bundled {
                            SettingLink(icon:"shield",title:model.hasAPI ? "更新同步密钥" : "启用记录同步") { showingKey = true }
                                .accessibilityIdentifier("local-sync-key")
                                .alert("本机同步密钥",isPresented:$showingKey) {
                                    SecureField("API 密钥",text:$newKey)
                                    Button("取消",role:.cancel) { newKey = "" }
                                    Button("验证并启用") {
                                        let key = newKey.clean
                                        newKey = ""
                                        model.run {
                                            try requireValid(!key.isEmpty,"请填写同步密钥")
                                            try await model.test(model.config,key)
                                            try await model.configure(model.config,key)
                                        }
                                    }
                                } message: { Text("密钥仅存入本机钥匙串。验证通过后自动同步包裹。") }
                        } else {
                            SettingLink(icon:"shield",title:"数据同步与换机恢复",info:model.hasAPI ? "已配置" : "配置连接") { nav.path.append(.sync) }
                                .accessibilityIdentifier("sync")
                        }
                    }
                    Panel(padding:0,spacing:0) {
                        SettingToggle(key:"auto_refresh_on_open",title:"打开 App 立即自动刷新")
                        SettingToggle(key:"notify_on_pending",title:"新到取件本地通知提醒")
                        SettingToggle(key:"allow_pull_refresh",title:"允许下拉刷新")
                    }
                    Panel {
                        Text("已取件保留时间").font(.system(size:14,weight:.bold))
                        HStack {
                            ForEach(["30","90","180"],id:\.self) { days in
                                Choice(text:days+" 天",selected:h.pref("keep_days","90") == days) {
                                    if (Int(days) ?? 90) < (Int(h.pref("keep_days","90")) ?? 90) {
                                        nav.ask("缩短保留时间","超过 \(days) 天的取件记录将清理，待取件和在途单号不受影响。","确认",danger:true) {
                                            model.set("keep_days",days)
                                        }
                                    } else { model.set("keep_days",days) }
                                }
                            }
                        }
                    }
                    Action(title:"清空已取件记录（仅归档）",secondary:true,destructive:true,icon:"trash") {
                        nav.ask("清空已取件记录","将清空本同步空间的已取件历史，其他设备会在同步后更新。待取件和在途不受影响。","确认清空",danger:true) {
                            model.save("已清空归档") { try $0.clearArchive() }
                        }
                    }.accessibilityIdentifier("clear-archive")
                    Text("快递聚合助手 1.0.0 · 所有购物渠道由本机访问").font(.caption2).foregroundStyle(muted)
                }.padding(14)
            }
        }.background(T.neutralBgPage)
    }
}

struct RefreshSettings: View {
    @Environment(\.scenePhase) private var phase
    @State private var allowed = false
    var body: some View {
        CanvasPage(title:"后台刷新与本地通知") {
            Panel(padding:0,spacing:0) {
                SettingToggle(key:"bg_refresh_enabled",title:"后台定期刷新",initial:false)
                SettingToggle(key:"wifi_only",title:"仅 Wi-Fi 自动刷新",initial:false)
                SettingToggle(key:"auto_refresh_on_open",title:"打开时自动刷新")
                SettingToggle(key:"allow_pull_refresh",title:"允许下拉刷新")
            }
            Hint(text:"系统决定后台运行时间，最早约 30 分钟后申请执行。需要网页登录或验证时请在前台刷新。")
            Panel(padding:0,spacing:0) {
                SettingToggle(key:"notify_on_pending",title:"新到站提醒")
                SettingToggle(key:"notify_on_expired",title:"账号失效提醒")
                SettingToggle(key:"notify_on_code",title:"取件码更新提醒",initial:false)
                SettingToggle(key:"notify_on_fee",title:"轨迹出现收费提示",initial:false)
                SettingLink(icon:"bell",title:"系统通知权限",info:allowed ? "已允许" : "开启权限") {
                    Task {
                        let accepted = await Alerts.allow()
                        allowed = accepted
                        if !accepted, let url = URL(string:UIApplication.openNotificationSettingsURLString) { await UIApplication.shared.open(url) }
                    }
                }
            }
            Text("只使用本机通知，不上传购物凭证。").font(.caption).foregroundStyle(muted)
        }.task(id:phase) {
            let s = await UNUserNotificationCenter.current().notificationSettings()
            allowed = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        }
    }
}

struct ConnectionPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var address = ""
    @State private var owner = ""
    @State private var key = ""
    @State private var progress = false
    @State private var status = ""
    @State private var remove = false
    @State private var operation = ""
    var body: some View {
        CanvasPage(title:"数据同步与换机恢复") {
            Hint(text:"请输入自己的 HTTPS 服务地址。仅本机空间与各服务器、同步键的记录相互独立，切换不会上传旧空间数据。换机需重新登录购物账号。")
            Panel {
                Text("API 地址").font(.system(size:14,weight:.semibold))
                Field(placeholder:"https://…/api/v1",value:$address,keyboard:.URL).accessibilityIdentifier("base-url")
                    .onChange(of:address) { _,_ in key = "" }
                Text("API 密钥").font(.system(size:14,weight:.semibold))
                Field(placeholder:"留空沿用该地址已保存的密钥",value:$key,secret:true).accessibilityIdentifier("api-key")
                Text("同步键").font(.system(size:14,weight:.semibold))
                Field(placeholder:"default",value:$owner,keyboard:.asciiCapable).accessibilityIdentifier("owner-key")
                Text("API 密钥存入本机钥匙串，更换地址需重新录入。").font(.caption).foregroundStyle(muted)
            }
            if !model.syncStatus.isEmpty { Text(model.syncStatus).font(.caption).foregroundStyle(muted) }
            if !status.isEmpty { Text(status).font(.system(size:14,weight:.semibold)).foregroundStyle(status.contains("成功") ? green : T.goldDarkText) }
            VStack(spacing:12) {
                HStack {
                    Action(title:"测试连接",secondary:true) { go("test") }
                    Action(title:"保存并同步") { go("save") }
                }
                Action(title:"换机恢复 · 全量拉取",secondary:true,icon:"refresh") { go("restore") }
                if !model.config.base.isEmpty {
                    Action(title:"返回仅本机空间",secondary:true) {
                        model.run { try await model.configure(Connection(),nil) }
                    }
                    if model.hasAPI { Action(title:"移除本机 API 密钥",secondary:true,destructive:true) { remove = true } }
                }
            }.disabled(progress)
        }
        .onAppear { address = model.config.base; owner = model.config.owner }
        .onChange(of:phase) { _,next in if next == .background { key = "" } }
        .alert("移除本机密钥",isPresented:$remove) {
            Button("移除",role:.destructive) { key = ""; model.run { try await model.configure(model.config,"") } }
            Button("取消",role:.cancel) {}
        } message: { Text("停止该地址的记录同步，保留本地包裹。") }
    }
    private func go(_ mode: String) {
        operation = mode
        execute()
    }
    private func execute() {
        progress = true
        status = "正在检查连接…"
        let method = operation
        Task {
            defer { progress = false }
            do {
                let config = try Connection.parse(address,owner)
                if method == "test" {
                    try await model.test(config,key)
                    status = "连接成功 · 数据库与鉴权正常"
                } else {
                    if method == "save" { try await model.test(config,key) }
                    let credential = key.clean.nilIfEmpty
                    key = ""
                    try await model.configure(config,credential,restore:method == "restore")
                    status = method == "restore" ? model.syncStatus : "已保存"
                }
            } catch { status = error.localizedDescription }
        }
    }
}
