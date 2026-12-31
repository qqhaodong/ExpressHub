import Foundation
import Observation
import UIKit

struct Refresh: Sendable {
    var trigger = ""
    var names: [String:String] = [:]
    var result: [String:String] = [:]
    var active = false
    var finished: Int { result.values.filter { ["ok","orders","fail"].contains($0) }.count }
    var ordersOnly: Int { result.values.filter { $0 == "orders" }.count }
    var failed: Int { result.values.filter { $0 == "fail" }.count }
    var current: String { names.keys.sorted().first { result[$0] == "running" || result[$0] == "details" }.flatMap { names[$0] } ?? "等待账号响应" }
    var fraction: Double { Double(finished) / Double(max(1,names.count)) }
}
struct RefreshPlan {
    let order: [Account]
    let deadline: ContinuousClock.Instant
    private var next: [String:ContinuousClock.Instant] = [:]
    init(_ accounts: [Account], start: ContinuousClock.Instant = .now) {
        let groups = Dictionary(grouping:accounts,by:\.channel)
        let keys = groups.keys.sorted()
        order = (0..<(groups.values.map(\.count).max() ?? 0)).flatMap { index in
            keys.compactMap { key in
                guard let list = groups[key], list.indices.contains(index) else { return nil as Account? }
                return list[index]
            }
        }
        deadline = start + .seconds(18)
    }
    mutating func slot(_ channel: String, now: ContinuousClock.Instant = .now) -> ContinuousClock.Instant {
        let start = min(deadline, max(next[channel] ?? now, now))
        next[channel] = start + .milliseconds(450)
        return start
    }
    func timeout(from start: ContinuousClock.Instant = .now) -> Duration {
        max(.zero, min(.seconds(15),start.duration(to:deadline)))
    }
}
private func fetchWithTimeout(_ site: Site, _ a: Account, _ data: Data, _ web: Bool,
                              _ budget: Duration, _ observation: OrderObservation? = nil,
                              _ fetch: @escaping ChannelFetcher = Logistics.fetch) async throws -> ChannelRead {
    guard budget > .zero else { throw Problem("网络超时，可单独重试","timeout") }
    return try await withThrowingTaskGroup(of:ChannelRead.self) { group in
        group.addTask { try await fetch(site,a,data,web,observation) }
        group.addTask {
            try await Task.sleep(for:budget)
            throw Problem("网络超时，可单独重试","timeout")
        }
        defer { group.cancelAll() }
        guard let first = try await group.next() else { throw Problem.unreadable }
        return first
    }
}

@MainActor @Observable
final class AppModel {
    let db: Database
    let vault: Vault
    let sites: [String:Site]
    let service: SyncService
    private let fetch: ChannelFetcher
    private var initialLists = Set<String>()
    let network = Connectivity()
    private(set) var config: Connection
    var hub = Hub()
    var refresh = Refresh()
    var recoveries: [String:String] = [:]
    var syncStatus = ""
    var toast = ""
    var hasAPI = false
    private var opened = Date.distantPast
    @ObservationIgnored private var toastTask: Task<Void,Never>?
    @ObservationIgnored private var uploadTask: Task<Void,Never>?

    init(db: Database, vault: Vault, fetch: @escaping ChannelFetcher = Logistics.fetch) throws {
        self.fetch = fetch
        self.db = db
        self.vault = vault
        config = try vault.config()
        sites = try Site.load()
        service = SyncService(db,vault)
        hasAPI = try !config.base.isEmpty && !vault.api(config).isEmpty
        network.onAvailable = { [weak self] in
            guard let self else { return }
            self.scheduleInitialReads()
            guard self.hasAPI, !self.hub.dirty.isEmpty || self.hub.pendingClear != nil else { return }
            self.requestSync()
        }
    }
    func show(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(for:.seconds(2.6))
            if !Task.isCancelled { self?.toast = "" }
        }
    }
    func run(_ operation: @escaping @MainActor () async throws -> Void) {
        Task {
            do { try await operation() }
            catch is CancellationError { }
            catch { show(error.localizedDescription) }
        }
    }
    func take(_ value: Hub, scope: String) {
        if scope == config.scope && value.generation >= hub.generation { hub = value }
    }
    func load() async throws {
        let scope = config.scope
        take(try await db.snapshot(scope),scope:scope)
    }
    @discardableResult
    func edit<V: Sendable>(_ block: @Sendable @escaping (inout Ledger) throws -> V) async throws -> V {
        let c = config
        let (next,result) = try await db.change(c.scope,block)
        take(next,scope:c.scope)
        if c == config { requestSync() }
        return result
    }
    func save(_ message: String = "", _ block: @Sendable @escaping (inout Ledger) throws -> Void) {
        run {
            try await self.edit(block)
            if !message.isEmpty { self.show(message) }
        }
    }
    func fold(_ id: String) {
        let scope = config.scope
        run {
            let (value,_) = try await self.db.change(scope) { ledger in
                let key = "fold/"+id
                ledger.local(key, ledger.hub.local[key] == nil ? "1" : nil)
            }
            self.take(value,scope:scope)
        }
    }
    func set(_ key: String, _ value: String) {
        run {
            if key.hasPrefix("notify_") && value == "true" {
                guard await Alerts.allow() else { throw Problem("请在系统设置中允许本机通知") }
            }
            try await self.edit { try $0.pref(key,value) }
            if key == "bg_refresh_enabled" {
                do { try await Alerts.schedule(self.hub) } catch { self.show("系统暂未安排后台刷新，仍可手动刷新") }
            }
        }
    }
    func test(_ c: Connection, _ key: String) async throws {
        let api = try Remote(c,vault.device(),key.clean.nilIfEmpty ?? vault.api(c))
        defer { api.finish() }
        try await api.test()
    }
    func configure(_ c: Connection, _ key: String?, restore: Bool = false) async throws {
        try requireValid(!refresh.active,"请等本轮刷新结束再切换同步空间")
        if restore { try await test(c,key ?? "") }
        uploadTask?.cancel()
        try vault.configure(c,key)
        let switched = c.scope != config.scope
        if switched { hub = Hub(); refresh = Refresh(); recoveries = [:]; initialLists = [] }
        config = c
        hasAPI = try !c.base.isEmpty && !vault.api(c).isEmpty
        syncStatus = ""
        try await load()
        if restore { await synchronize(reset:true); show(syncStatus) }
        else { requestSync(); show("本机配置已保存") }
    }
    func requestSync() {
        guard hasAPI else { syncStatus = "记录保存在本机"; return }
        uploadTask?.cancel()
        if hub.on("wifi_only",false) && !network.wifi {
            syncStatus = "等待连接 Wi-Fi 后同步"
            return
        }
        uploadTask = Task { [weak self] in
            try? await Task.sleep(for:.milliseconds(200))
            if Task.isCancelled { return }
            self?.uploadTask = nil
            await self?.synchronize()
        }
    }
    func synchronize(reset: Bool = false) async {
        let c = config
        guard hasAPI else { syncStatus = "记录保存在本机"; return }
        syncStatus = reset ? "正在恢复记录…" : "正在同步…"
        do {
            let count = try await service.run(c,reset:reset)
            if c == config {
                try await load()
                syncStatus = reset ? "恢复完成，已处理 \(count) 条变更。购物账号需本机登录" : "已同步 · " + whenText(hub.local["lastSync"])
                try? await Alerts.schedule(hub)
            }
        } catch {
            if c == config {
                try? await load()
                syncStatus = "同步失败 · " + error.localizedDescription
            }
        }
    }
    func foreground() async {
        #if DEBUG
        if PairedRun.channel != nil { return }
        if let channel = ReadProgress.channel {
            guard opened == .distantPast else { return }
            opened = .now
            ReadProgress.start()
            let candidates = hub.active.filter { $0.channel == channel }
            guard candidates.count == 1,let a = candidates.first else { ReadProgress.event("done","ambiguous"); return }
            ReadProgress.event("account", (try? vault.session(config.scope,a.id)) == nil ? "unbound" : "local")
            guard !refresh.active, !hub.on("wifi_only",false) || network.wifi else { ReadProgress.event("done","deferred"); return }
            if ProcessInfo.processInfo.arguments.contains("-expressInspect"), let site = sites[channel] {
                do {
                    guard let data = try vault.session(config.scope,a.id) else { throw Problem.expired }
                    let preview = try await fetchWithTimeout(site,a,data,true,.seconds(24))
                    switch preview.records {
                    case .shipments(let list): ReadProgress.event("done","preview "+String(list.count))
                    case .verifiedEmpty: ReadProgress.event("done","verifiedempty")
                    }
                } catch {
                    ReadProgress.event("done","preview "+((error as? Problem)?.reason ?? "interrupted"))
                }
                return
            }
            await refreshAll("manual",ids:[a.id])
            guard ["ok","orders","fail"].contains(refresh.result[a.id] ?? "") else { ReadProgress.event("done","incomplete"); return }
            await synchronize()
            let rows = hub.visible.filter { $0.account_client_id == a.id && $0.source_type == "channel" }
            let counts = ["pending","transit","picked"].map { kind in String(rows.filter { $0.status_category == kind }.count) }
            let status = hub.error(a.id)?.reason ?? refresh.result[a.id] ?? "incomplete"
            ReadProgress.event("done",status+" "+counts.joined(separator:":")+" queue:"+String(hub.dirty.count))
            return
        }
        try? FileManager.default.removeItem(at:ReadProgress.file)
        #endif
        guard Date().timeIntervalSince(opened) >= 30 else { scheduleInitialReads(); return }
        opened = .now
        if hub.on("wifi_only",false) && !network.wifi { return }
        if hub.on("auto_refresh_on_open") { await refreshAll("open") }
        else if !queuedBindings.isEmpty { scheduleInitialReads() }
        else if hasAPI && (!hub.dirty.isEmpty || hub.pendingClear != nil || heartbeatDue(hub.local["registered"])) { requestSync() }
    }
    func background() async {
        try? await load()
        guard hub.on("bg_refresh_enabled",false) else { return }
        try? await Alerts.schedule(hub)
        if hub.on("wifi_only",false) && !network.wifi { return }
        await refreshAll("bg")
    }
    /// Created in the same SQLite transaction as the binding. A foreground
    /// refresh that is already in flight cannot consume a newer sign-in.
    var queuedBindings: [Account] {
        hub.active.filter { hub.initialRead($0.id) != nil && sites[$0.channel] != nil }
    }
    var waitingForWiFi: Bool { hub.on("wifi_only",false) && !network.wifi }
    func reading(_ id: String) -> Bool {
        refresh.active && ["idle","running","details"].contains(refresh.result[id] ?? "")
    }
    func readingText(_ id: String) -> String? {
        if reading(id) {
            switch refresh.result[id] {
            case "details": return "订单读取成功，正在核对物流"
            case "running": return "正在读取官方订单…"
            default: return "等待刷新"
            }
        }
        guard hub.initialRead(id) != nil else { return nil }
        return waitingForWiFi ? "连接 Wi-Fi 后自动刷新" : "等待自动刷新"
    }
    private func scheduleInitialReads(excluding attempted: Set<String> = []) {
        guard !refresh.active, !waitingForWiFi, !queuedBindings.isEmpty else { return }
        let scope = config.scope
        Task { [weak self] in
            guard let self, self.config.scope == scope, !self.refresh.active, !self.waitingForWiFi else { return }
            let ids = self.queuedBindings.compactMap { a -> String? in
                guard let token = self.hub.initialRead(a.id), !attempted.contains(token) else { return nil }
                return a.id
            }
            if !ids.isEmpty { await self.refreshAll("manual",ids:Set(ids)) }
        }
    }
    func refreshAll(_ trigger: String, ids: Set<String>? = nil) async {
        guard !refresh.active else { return }
        if hub.on("wifi_only",false) && !network.wifi {
            if trigger != "open" && trigger != "bg" { show("已设置仅 Wi-Fi 刷新") }
            return
        }
        let c = config
        let accounts = hub.active.filter { (ids?.contains($0.id) ?? true) && (trigger != "bg" || hub.initialRead($0.id) == nil) }
        let tickets = Dictionary(uniqueKeysWithValues:accounts.compactMap { a in hub.initialRead(a.id).map { (a.id,$0) } })
        #if DEBUG
        if !tickets.isEmpty { ReadProgress.event("autostart","accounts:"+String(accounts.count)) }
        #endif
        let names = Dictionary(uniqueKeysWithValues:accounts.map { ($0.id,$0.label) })
        refresh = Refresh(trigger:trigger,names:names,result:names.mapValues { _ in "idle" },active:true)
        if ids == nil { recoveries = [:] }
        var plan = RefreshPlan(accounts)
        await withTaskGroup(of:Void.self) { group in
            for (index,account) in plan.order.enumerated() {
                if index >= 6 { await group.next() }
                if Task.isCancelled { group.cancelAll(); break }
                let slot = plan.slot(account.channel)
                let snapshot = plan
                group.addTask { [weak self] in
                    do { try await Task.sleep(until:slot,clock:.continuous) } catch { return }
                    guard !Task.isCancelled else { return }
                    let budget = snapshot.timeout()
                    await self?.refreshAccount(c,account,trigger,budget,tickets[account.id])
                }
            }
        }
        refresh.active = false
        guard c == config else { return }
        #if DEBUG
        if let channel = PairedRun.channel, ReadProgress.channel == channel, let a = accounts.first(where:{ $0.channel == channel }) {
            let rows = hub.visible.filter { $0.account_client_id == a.id && $0.source_type == "channel" }
            let counts = ["pending","transit","picked"].map { kind in String(rows.filter { $0.status_category == kind }.count) }
            let verifiedTitles = rows.filter { !$0.title.hasPrefix("包裹 · ") }.count
            ReadProgress.event("association","titles:"+String(verifiedTitles)+" tails:"+String(rows.filter { !$0.phone_tail.isEmpty }.count))
            ReadProgress.event("done",(refresh.result[a.id] ?? "incomplete")+" "+counts.joined(separator:":"))
        }
        #endif
        // Re-check the persisted queue, including accounts added mid-refresh.
        // Don't retry the same token in a loop after cancellation / disk error.
        scheduleInitialReads(excluding:Set(tickets.values))
        if trigger == "bg" || accounts.isEmpty { await synchronize() }
        else { requestSync() }
        if !["bg","open"].contains(trigger), queuedBindings.isEmpty {
            if accounts.isEmpty { show("没有已绑定账号 · \(syncStatus)") }
            else if refresh.finished == 0 { return }
            else if refresh.failed > 0 {
                if accounts.count == 1, let account = accounts.first, let failure = hub.error(account.id) {
                    show(account.label+" · "+failure.detail)
                } else {
                    show("\(refresh.finished-refresh.failed) 个账号读取成功，\(refresh.failed) 个需处理")
                }
            } else if refresh.ordersOnly > 0 {
                if accounts.count == 1, let account = accounts.first, let info = hub.detailNotice(account.id) {
                    show(account.label+" · 订单读取成功，"+info)
                } else { show("订单读取成功 · \(refresh.ordersOnly) 个账号待补物流") }
            } else if accounts.count == 1, let a = accounts.first {
                let summary = hub.local["summary/"+a.id] ?? "物流已更新"
                show(a.label+" · 订单读取成功，"+summary)
            } else { show("已更新 \(refresh.finished) 个账号") }
        }
    }
    private func refreshAccount(_ c: Connection,_ a: Account,_ trigger: String,_ budget: Duration,_ ticket: String?) async {
        guard c == config, let site = sites[a.channel] else { return }
        let id = a.id
        let started = Date()
        let prior = hub.hasStaleData(id)
        guard hub.initialRead(id) == ticket, hub.accounts[id]?.deleted == 0 else { refresh.result[id] = "skipped"; return }
        let observation = OrderObservation { [weak self] in
            guard let self, self.config == c, self.hub.initialRead(id) == ticket else { return }
            self.refresh.result[id] = "details"
        }
        var signIn: Data?
        refresh.result[id] = "running"
        if let ticket, initialLists.remove(ticket) != nil { observation.receivedList() }
        let expired = hub.error(id)?.reason == "cookie_expired"
        do {
            guard let data = try vault.session(c.scope,id) else { throw Problem("本机尚未登录，请在官方网页登录","login_required") }
            signIn = data
            if expired { throw Problem.expired }
            let response = try await fetchWithTimeout(site,a,data,trigger != "bg",budget,observation,fetch)
            try Task.checkCancellation()
            guard c == config, hub.initialRead(id) == ticket, try vault.session(c.scope,id) == data else {
                refresh.result[id] = "skipped"
                return
            }
            let outcome = response.records
            let elapsed = Int(Date().timeIntervalSince(started)*1000)
            let (next,result) = try await db.change(c.scope) { ledger in
                guard ledger.hub.initialRead(id) == ticket else { throw CancellationError() }
                let imported = try ledger.applyRead(a,outcome)
                try ledger.report(id,nil,imported.count,elapsed,trigger)
                return imported
            }
            take(next,scope:c.scope)
            if c == config, let cookies = response.renewed, hub.accounts[id]?.deleted == 0 {
                do {
                    if try vault.renew(c.scope,a,site,expected:data,cookies:cookies) {
                        ReadProgress.event("session","updated")
                    }
                } catch {
                    // Do not roll back already verified business records. Keep
                    // the previous Keychain value and make the issue visible.
                    ReadProgress.event("session","retained")
                    show(a.label+" 已核对物流，登录状态未能更新，请稍后重试")
                }
            }
            refresh.result[id] = "ok"
            if prior { recoveries[id] = a.label }
            ReadProgress.event("ingest","active:\(result.count) history:\(result.dropped)")
            for notice in result.notices { await Alerts.send(notice) }
        } catch {
            guard !(error is CancellationError), !Task.isCancelled, c == config, hub.accounts[id]?.deleted == 0,
                  hub.initialRead(id) == ticket, signIn == (try? vault.session(c.scope,id)) else {
                refresh.result[id] = "skipped"
                return
            }
            let info: Failure
            if let issue = error as? Problem, issue.reason != "validation" {
                info = Failure(reason:issue.reason,detail:issue.message)
            } else if let network = error as? URLError {
                info = network.code == .timedOut ? Failure(reason:"timeout",detail:"网络超时，可单独重试")
                    : Failure(reason:"network",detail:"网络连接失败，请检查网络后重试")
            } else { info = Failure(reason:"parse",detail:"官方页面未返回完整物流，请打开详情确认") }
            let elapsed = Int(Date().timeIntervalSince(started)*1000)
            let ordersOnly = observation.verified && info.isDetailIssue
            do {
                let (next,_) = try await db.change(c.scope) { ledger in
                    guard ledger.hub.initialRead(id) == ticket else { throw CancellationError() }
                    try ledger.report(id,info,0,elapsed,trigger,ordersRead:ordersOnly)
                }
                take(next,scope:c.scope)
            } catch {
                refresh.result[id] = "skipped"
                if !(error is CancellationError) { show(a.label+" · 本机记录未能保存，稍后请重新刷新") }
                return
            }
            ReadProgress.event(ordersOnly ? "details" : "failure",info.reason)
            refresh.result[id] = ordersOnly ? "orders" : "fail"
            if info.reason == "cookie_expired" && !expired && hub.on("notify_on_expired") {
                await Alerts.send(Notice(id:"account/"+id,text:a.label+" · 登录已失效"))
            }
        }
    }
    func bind(_ channel: String, _ remark: String, _ result: LoginResult, _ replace: Bool, _ target: Account?) async throws {
        try requireValid(platforms.contains(channel) && sites[channel] != nil,"此购物平台只支持手动添加快递")
        let scope = config.scope
        let chosen = try remark.validated(8,"账号备注").nilIfEmpty ?? "主号"
        if let target { try requireValid(target.platform_uid == result.identity && target.channel == channel,"账号与原绑定不同，请换回原号") }
        let a = Account(client_account_id:uuid(),channel:channel,remark_name:chosen,platform_uid:result.identity,
                        masked_nick:result.maskedNick,phone_tail:result.boundTail,bind_method:result.method)
        let existing = hub.active.first { $0.channel == channel && $0.platform_uid == result.identity }
        try requireValid(existing == nil || replace || target != nil, "该账号已绑定，请选择更新原 Cookie 或换号")
        let id = existing?.id ?? a.id
        let previous = try vault.session(scope,id)
        try vault.session(scope,id,JSONEncoder().encode(result.session))
        do {
            let ticket = uuid()
            let bound = try await edit { ledger in
                if let target { _ = try ledger.account(target.id) }
                let saved = try ledger.bind(a,updating:replace || target != nil)
                try requireValid(saved.id == id,"绑定记录已变化，请重新确认")
                // A login page can contain only a fragment of an order.
                // Keep valid immediate reads, but never skip the dedicated refresh.
                if !result.rows.isEmpty {
                    var snapshot = ledger
                    if (try? snapshot.ingest(saved.id,result.rows)) != nil { ledger = snapshot }
                }
                ledger.local("initial/"+saved.id,ticket)
                return saved
            }
            if result.orderList { initialLists.insert(ticket) }
            recoveries[id] = nil
            let title = bound.label + (existing == nil ? " 添加成功" : " 登录已更新")
            let next = waitingForWiFi ? "连接 Wi-Fi 后自动刷新" : refresh.active ? "已安排自动刷新" :
                result.orderList ? "订单读取成功，正在核对物流" : "正在读取订单"
            show(title+" · "+next)
            scheduleInitialReads()
        } catch {
            try vault.session(scope,id,previous)
            throw error
        }
    }
    func unbind(_ id: String) {
        let scope = config.scope
        run {
            try await self.edit { try $0.unbind(id) }
            try self.vault.session(scope,id,nil)
            self.show("该账号已解绑，保留包裹和取件记录")
        }
    }
    func copy(_ text: String, _ kind: String) {
        UIPasteboard.general.setItems([["public.utf8-plain-text":text]],options:[.localOnly:true])
        show("已复制"+kind)
    }
    func openOfficial(_ channel: String) {
        guard let site = sites[channel], let page = URL(string:site.orders) else { return }
        Task {
            if let url = URL(string:site.scheme), await UIApplication.shared.open(url) { return }
            if !(await UIApplication.shared.open(page)) { show("无法打开官方网页") }
        }
    }
}
