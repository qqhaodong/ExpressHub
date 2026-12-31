import Foundation

func heartbeatDue(_ previous: String?, at now: Date = .now) -> Bool {
    guard let previous = instant(previous) else { return true }
    let elapsed = now.timeIntervalSince(previous)
    return elapsed < 0 || elapsed >= 600
}

struct Batch: Sendable {
    var changes = Changes()
    var revisions: [RowKey:String] = [:]
    init(_ hub: Hub, blocked: Set<String> = []) {
        var pairs: Set<String> = []
        for (key,revision) in hub.dirty.sorted(by: { $0.key.id < $1.key.id }) {
            switch key.table {
            case .accounts:
                guard !blocked.contains(key.id), let item = hub.accounts[key.id], (changes.channel_accounts?.count ?? 0) < 100 else { continue }
                if changes.channel_accounts == nil { changes.channel_accounts = [] }
                changes.channel_accounts?.append(item)
            case .packages, .pickups:
                if blocked.contains(hub.parcels[key.id]?.account_client_id ?? "") { continue }
                guard pairs.count < 150 || pairs.contains(key.id) else { continue }
                pairs.insert(key.id)
                if key.table == .packages, let p = hub.parcels[key.id] {
                    if changes.packages == nil { changes.packages = [] }
                    changes.packages?.append(p)
                }
                if key.table == .pickups, let r = hub.pickups[key.id] {
                    if changes.pickup_records == nil { changes.pickup_records = [] }
                    changes.pickup_records?.append(r)
                }
            case .settings:
                guard let item = hub.settings[key.id], key.id != clearMarker else { continue }
                if changes.user_settings == nil { changes.user_settings = [] }
                changes.user_settings?.append(item)
            case .phones:
                guard let item = hub.phones[key.id], (changes.phone_profiles?.count ?? 0) < 200 else { continue }
                if changes.phone_profiles == nil { changes.phone_profiles = [] }
                changes.phone_profiles?.append(item)
            case .logs:
                guard let item = hub.logs[key.id], !blocked.contains(item.account_client_id), (changes.sync_logs?.count ?? 0) < 150 else { continue }
                if changes.sync_logs == nil { changes.sync_logs = [] }
                changes.sync_logs?.append(item)
            case .clear, .local: continue
            }
            revisions[key] = revision
        }
    }
}

extension Ledger {
    mutating func apply(_ page: Changes, credentials: Set<String>) throws -> [String] {
        var removeCookies = [String]()
        func clean(_ table: Table,_ id: String) -> Bool { hub.dirty[RowKey(table:table,id:id)] == nil }
        for item in page.channel_accounts ?? [] where clean(.accounts,item.id) {
            try store(item,dirty:false)
            if item.deleted == 1 {
                removeCookies.append(item.id)
                local("error/"+item.id,nil)
                local("details/"+item.id,nil)
                local("initial/"+item.id,nil)
                local("summary/"+item.id,nil)
            } else if !credentials.contains(item.id) {
                try failure(item.id, Failure(reason:"login_required",detail:"本机尚未登录，请在官方网页登录"))
            }
        }
        for item in page.packages ?? [] where clean(.packages,item.id) { try store(item,dirty:false) }
        for item in page.pickup_records ?? [] where clean(.pickups,item.id) { try store(item,dirty:false) }
        for item in page.phone_profiles ?? [] where clean(.phones,item.id) { try store(item,dirty:false) }
        for item in page.user_settings ?? [] where clean(.settings,item.id) {
            if item.id == clearMarker && hub.pendingClear != nil { continue }
            try store(item,dirty:false)
            if item.id == clearMarker { purge(item.setting_value) }
        }
        return removeCookies
    }
    mutating func acknowledge(_ batch: Batch, _ receipt: Receipt) throws {
        func confirm<R: HubRecord>(_ values: [R]?) throws {
            for item in values ?? [] {
                let key = RowKey(table:R.table,id:item.id)
                guard let prior = batch.revisions[key], hub.dirty[key] == prior else { continue }
                if R.table == .accounts && hub.local["quota/"+item.id] != nil { local("quota/"+item.id,nil) }
                if R.table == .logs && receipt.saved_counts["sync_logs"] == values?.count {
                    remove(.logs,item.id)
                } else if R.table == .accounts && receipt.account_aliases[item.id] != nil {
                    remove(.accounts,item.id)
                } else {
                    try requireValid(receipt.saved_ids[R.table.rawValue]?.contains(item.id) == true,"服务端未确认该变更，已保留本机记录")
                    try store(item,dirty:false)
                }
            }
        }
        try confirm(batch.changes.channel_accounts)
        try confirm(batch.changes.packages)
        try confirm(batch.changes.pickup_records)
        try confirm(batch.changes.phone_profiles)
        try confirm(batch.changes.user_settings)
        try confirm(batch.changes.sync_logs)
        for (from,to) in receipt.account_aliases {
            for var parcel in hub.parcels.values where parcel.account_client_id == from {
                parcel.account_client_id = to
                let dirty = hub.dirty[RowKey(table:.packages,id:parcel.id)] != nil
                try store(parcel,dirty:dirty)
            }
            for var log in hub.logs.values where log.account_client_id == from {
                log.account_client_id = to
                try store(log)
            }
            remove(.accounts,from)
            local("quota/"+from,nil)
            for prefix in ["initial/","summary/","details/","error/"] {
                if let value = hub.local[prefix+from] { local(prefix+to,value) }
                local(prefix+from,nil)
            }
        }
    }
}

actor SyncService {
    private let database: Database
    private let vault: Vault
    private var busy = false
    private var waiting: [CheckedContinuation<Void,Never>] = []
    init(_ db: Database, _ vault: Vault) { database = db; self.vault = vault }
    private func acquire() async {
        if !busy { busy = true; return }
        await withCheckedContinuation { waiting.append($0) }
    }
    private func release() {
        if waiting.isEmpty { busy = false } else { waiting.removeFirst().resume() }
    }
    private func merge(_ page: Changes, _ scope: String, _ next: String? = nil, _ sent: Batch? = nil,
                       _ receipt: Receipt? = nil) async throws {
        let aliases = receipt?.account_aliases ?? [:]
        for (from,to) in aliases {
            if let data = try vault.session(scope,from) { try vault.session(scope,to,data) }
        }
        let localIDs = try Set((page.channel_accounts ?? []).filter { try vault.session(scope,$0.id) != nil }.map(\.id))
        let (_,deleted) = try await database.change(scope) { ledger in
            if let sent, let receipt { try ledger.acknowledge(sent,receipt) }
            let ids = try ledger.apply(page,credentials:localIDs)
            if let next {
                ledger.local("cursor",next)
                ledger.local("lastSync",stamp())
            }
            return ids
        }
        for id in deleted + Array(aliases.keys) { try vault.session(scope,id,nil) }
    }
    func run(_ config: Connection, reset: Bool = false) async throws -> Int {
        await acquire()
        defer { release() }
        try Task.checkCancellation()
        let remote = try Remote(config,vault.device(),vault.api(config))
        defer { remote.finish() }
        let scope = config.scope
        let initial = try await database.snapshot(scope)
        if reset || heartbeatDue(initial.local["registered"]) {
            let device = Device(device_uuid:remote.device,os_version:String(ProcessInfo.processInfo.operatingSystemVersionString.prefix(32)))
            let _: Empty = try await remote.request("devices/register",body:device)
            _ = try await database.change(scope) { $0.local("registered",stamp()) }
        }
        if let cutoff = initial.pendingClear {
            let _: Empty = try await remote.request("pickup-records/clear",body:ClearRequest(through:cutoff))
            _ = try await database.change(scope) { if $0.hub.pendingClear == cutoff { $0.remove(.clear,clearMarker) } }
        }
        var count = 0
        var cap: Problem?
        var blocked = Set<String>()
        while true {
            let pending = Batch(try await database.snapshot(scope), blocked:blocked)
            guard pending.changes.count > 0 else { break }
            do {
                let receipt: Receipt = try await remote.request("sync/push",body:Push(batch_id:uuid(),changes:pending.changes))
                try await merge(receipt.reconciled,scope,nil,pending,receipt)
                count += pending.changes.count
            } catch let error as Problem where error.status == 403 && error.code == 1003 {
                guard let id = error.rejectedAccount, blocked.insert(id).inserted,
                      let account = pending.changes.channel_accounts?.first(where: { $0.id == id }) else { throw error }
                let key = RowKey(table:.accounts,id:id)
                _ = try await database.change(scope) { ledger in
                    if ledger.hub.dirty[key] == pending.revisions[key] { ledger.local("quota/"+id,"1") }
                }
                cap = Problem(account.label+" 暂无名额，请到渠道页处理","api",status:403,code:1003)
            }
        }
        var cursor = reset ? nil : initial.local["cursor"]
        var recoveredCursor = false
        while true {
            let page: PullReply
            do {
                page = try await remote.request("sync/pull",body:Pull(cursor:cursor))
            } catch let error as Problem where error.code == 2002 && !recoveredCursor && cursor != nil {
                cursor = nil
                recoveredCursor = true
                continue
            }
            try requireValid(!page.has_more || page.next_cursor != cursor, "同步游标未前进，请全量恢复")
            try await merge(page.changes,scope,page.next_cursor)
            count += page.changes.count
            cursor = page.next_cursor
            if !page.has_more { break }
        }
        if let cap { throw cap }
        return count
    }
}
