import Foundation

enum Table: String, CaseIterable, Codable, Sendable {
    case accounts = "channel_accounts", packages, pickups = "pickup_records"
    case phones = "phone_profiles", settings = "user_settings", logs = "sync_logs", local, clear
}
struct RowKey: Hashable, Sendable { let table: Table; let id: String }
struct StorageRow: Sendable { let key: RowKey; let body: Data; var revision: String = "" }

protocol HubRecord: Identifiable, Codable, Sendable where ID == String {
    static var table: Table { get }
    static var field: WritableKeyPath<Hub, [String:Self]> { get }
}
extension Account: HubRecord {
    static let table = Table.accounts
    static var field: WritableKeyPath<Hub,[String:Self]> { \.accounts }
}
extension Parcel: HubRecord {
    static let table = Table.packages
    static var field: WritableKeyPath<Hub,[String:Self]> { \.parcels }
}
extension Pickup: HubRecord {
    var id: String { client_pkg_id }
    static let table = Table.pickups
    static var field: WritableKeyPath<Hub,[String:Self]> { \.pickups }
}
extension Preference: HubRecord {
    var id: String { setting_key }
    static let table = Table.settings
    static var field: WritableKeyPath<Hub,[String:Self]> { \.settings }
}
extension PhoneProfile: HubRecord {
    static let table = Table.phones
    static var field: WritableKeyPath<Hub,[String:Self]> { \.phones }
}
extension RunLog: HubRecord {
    var id: String { client_log_id }
    static let table = Table.logs
    static var field: WritableKeyPath<Hub,[String:Self]> { \.logs }
}
struct Failure: Codable, Sendable {
    let reason: String
    let detail: String
    var whenAt: String = stamp()
}
struct Notice: Sendable { let id: String; let text: String }
struct ImportResult: Sendable { var count = 0; var dropped = 0; var notices: [Notice] = [] }
let clearMarker = "picked_cleared_at"

struct Hub: Sendable {
    var accounts: [String:Account] = [:]
    var parcels: [String:Parcel] = [:]
    var pickups: [String:Pickup] = [:]
    var settings: [String:Preference] = [:]
    var phones: [String:PhoneProfile] = [:]
    var logs: [String:RunLog] = [:]
    var local: [String:String] = [:]
    var pendingClear: String?
    var dirty: [RowKey:String] = [:]
    var generation: UInt64 = 0
    var waitingForSlot: [Account] { accounts.values.filter { platforms.contains($0.channel) && $0.deleted == 0 && local["quota/"+$0.id] != nil } }
    var active: [Account] {
        accounts.values.filter { platforms.contains($0.channel) && $0.deleted == 0 && local["quota/"+$0.id] == nil }.sorted { $0.id < $1.id }
    }
    var tails: [PhoneProfile] { phones.values.filter { $0.hidden == 0 }.sorted { $0.id < $1.id } }
    func pref(_ key: String, _ fallback: String = "") -> String { settings[key]?.setting_value ?? fallback }
    func on(_ key: String, _ fallback: Bool = true) -> Bool { ["true", "1"].contains(pref(key,String(fallback))) }
    func mode(_ tab: String) -> String {
        let current = pref("group_rule_" + tab)
        return modes.contains(current) ? current : pref("group_rule","loc_then_phone")
    }
    func accountName(_ parcel: Parcel) -> String {
        if parcel.manual { return local["screenshot/"+parcel.id] == "douyin" ? "截图导入" : "手动添加" }
        if let r = pickups[parcel.id], r.deleted == 0, !r.account_remark.isEmpty { return r.account_remark }
        return accounts[parcel.account_client_id]?.remark_name ?? "已解绑"
    }
    func error(_ id: String) -> Failure? {
        guard let row = local["error/"+id] else { return nil }
        return try? JSONDecoder().decode(Failure.self, from: Data(row.utf8))
    }
    func detailNotice(_ id: String) -> String? { local["details/"+id] }
    func initialRead(_ id: String) -> String? { local["initial/"+id] }
    func hasStaleData(_ id: String) -> Bool { error(id) != nil || detailNotice(id) != nil }
    func history(_ id: String) -> [String] {
        guard let row = local["trace/"+id] else { return [] }
        return (try? JSONDecoder().decode([String].self, from: Data(row.utf8))) ?? []
    }
    var cutoff: Date {
        let days = Double(pref("keep_days","90")) ?? 90
        return max(instant(pref(clearMarker)) ?? .distantPast, .now.addingTimeInterval(-86400 * days))
    }
    func archive(_ id: String) -> Pickup? {
        guard let record = pickups[id], record.deleted == 0, let date = instant(record.picked_at), date > cutoff else { return nil }
        return record
    }
    var visible: [Parcel] {
        let cutoff = self.cutoff
        var result = parcels.filter { $0.value.deleted == 0 && $0.value.status_category != "picked" }
        for (id,r) in pickups where r.deleted == 0 && parcels[id]?.deleted != 1 {
            guard let time = instant(r.picked_at), time > cutoff else { continue }
            var item = parcels[id] ?? Parcel(client_pkg_id:id,tracking_no:r.tracking_no,title:r.title,location_name:r.location_name,
                phone_tail:r.phone_tail,pickup_code:r.pickup_code,channel:r.channel.nilIfEmpty ?? "manual",
                source_type:["manual",""].contains(r.channel) ? "manual" : "channel", courier:Rules.company(r.tracking_no))
            item.status_category = "picked"
            item.status_label = "已取件"
            item.updated_at = r.picked_at
            result[id] = item
        }
        var dated: [(parcel: Parcel, time: Date)] = result.values.map { ($0, $0.time) }
        dated.sort { left, right in
            if left.time == right.time { return left.parcel.id < right.parcel.id }
            return left.time > right.time
        }
        return dated.map { $0.parcel }
    }
    func selected(_ tab: String, _ filter: Filter = Filter()) -> [Parcel] {
        visible.filter { $0.status_category == tab && filter.matches($0) }
    }
}

struct Ledger: Sendable {
    var hub = Hub()
    var updates: [RowKey:StorageRow] = [:]
    var removals: Set<RowKey> = []
    mutating func load(_ row: StorageRow) throws {
        let key = row.key
        let decoder = JSONDecoder()
        switch key.table {
        case .accounts: hub.accounts[key.id] = try decoder.decode(Account.self,from:row.body)
        case .packages: hub.parcels[key.id] = try decoder.decode(Parcel.self,from:row.body)
        case .pickups: hub.pickups[key.id] = try decoder.decode(Pickup.self,from:row.body)
        case .phones: hub.phones[key.id] = try decoder.decode(PhoneProfile.self,from:row.body)
        case .settings: hub.settings[key.id] = try decoder.decode(Preference.self,from:row.body)
        case .logs: hub.logs[key.id] = try decoder.decode(RunLog.self,from:row.body)
        case .local: hub.local[key.id] = String(decoding:row.body,as:UTF8.self)
        case .clear: hub.pendingClear = String(decoding:row.body,as:UTF8.self)
        }
        hub.dirty[key] = row.revision.nilIfEmpty
    }
    mutating func write(_ key: RowKey, _ data: Data, _ dirty: Bool) {
        let revision = dirty ? uuid() : ""
        hub.dirty[key] = revision.nilIfEmpty
        removals.remove(key)
        updates[key] = StorageRow(key:key,body:data,revision:revision)
    }
    mutating func store<R: HubRecord>(_ value: R, dirty: Bool = true) throws {
        let body = try JSONEncoder().encode(value)
        hub[keyPath:R.field][value.id] = value
        write(RowKey(table:R.table,id:value.id),body,dirty)
    }
    mutating func remove(_ table: Table, _ id: String) {
        let key = RowKey(table:table,id:id)
        removals.insert(key)
        updates[key] = nil
        hub.dirty[key] = nil
        switch table {
        case .accounts: hub.accounts[id] = nil
        case .packages: hub.parcels[id] = nil
        case .pickups: hub.pickups[id] = nil
        case .phones: hub.phones[id] = nil
        case .settings: hub.settings[id] = nil
        case .logs: hub.logs[id] = nil
        case .local: hub.local[id] = nil
        case .clear: hub.pendingClear = nil
        }
    }
    mutating func local(_ id: String, _ value: String?) {
        guard let value else { remove(.local,id); return }
        hub.local[id] = value
        write(RowKey(table:.local,id:id),Data(value.utf8),false)
    }
    mutating func pref(_ key: String, _ value: String) throws {
        try store(Preference(setting_key:key,setting_value:value,updated_at:stamp()))
    }
    func parcel(_ id: String) throws -> Parcel {
        guard let p = hub.parcels[id], p.deleted == 0 else { throw Problem("包裹不存在或已删除") }
        return p
    }
    func account(_ id: String) throws -> Account {
        guard let a = hub.accounts[id], a.deleted == 0 else { throw Problem("该账号已解绑") }
        return a
    }
    mutating func phone(_ tail: Tail, manual: Bool = false) throws {
        if tail.digits.isEmpty { return }
        if var profile = hub.phones[tail.digits] {
            if manual && profile.hidden != 0 {
                profile.hidden = 0
                profile.source = "manual"
                profile.updated_at = stamp()
                try store(profile)
            }
        } else {
            try store(PhoneProfile(phone_tail:tail.digits,source:manual ? "manual" : "auto",updated_at:stamp()))
        }
        if !tail.mask.isEmpty { local("mask/"+tail.digits,tail.mask) }
    }
    @discardableResult mutating func manual(_ draft: Manual, edit: String? = nil, fromScreenshot: Bool = false) throws -> Parcel {
        if let edit {
            let p = try parcel(edit)
            try requireValid(p.manual && p.status_category != "picked","该包裹无法编辑")
        }
        var p = try Rules.manual(draft,id:edit)
        let duplicate = hub.visible.contains { $0.id != edit && $0.tracking_no.uppercased() == p.tracking_no }
        try requireValid(!duplicate, "这个单号已经存在，请勿重复添加")
        if edit == nil && hub.parcels[p.id] != nil { p.client_pkg_id = uuid() }
        if fromScreenshot {
            if draft.source == nil { p.shop = ShoppingSource.douyin.rawValue }
            try requireValid(p.tracking_no.has("^[0-9A-Z_-]{6,40}$") && p.tracking_no.has("[0-9]") &&
                             !p.tracking_no.has("^1[3-9][0-9]{9}$"),"请核对快递单号，不能使用手机号码")
            if draft.title.clean.isEmpty { p.title = "截图单号 · "+p.tracking_no.suffix(6) }
        }
        try phone(Rules.phone(draft.phone),manual:true)
        try store(p)
        if fromScreenshot { local("screenshot/"+p.id,"douyin") }
        return p
    }
    mutating func code(_ id: String, _ text: String) throws {
        var p = try parcel(id)
        try requireValid(p.status_category != "picked","该包裹已归档")
        p.pickup_code = try Rules.code(text)
        p.code_source = "manual"
        p.status_category = "pending"
        p.status_label = "待取件"
        if p.manual && p.location_name == "暂无物流位置" { p.location_name = "取件地点待补充" }
        p.updated_at = stamp()
        try store(p)
    }
    mutating func correct(_ id: String, _ text: String) throws {
        let tail = try Rules.phone(text)
        var p = try parcel(id)
        try requireValid(!tail.digits.isEmpty && p.status_category != "picked","请选择有效尾号")
        try phone(tail,manual:true)
        if !p.manual {
            if hub.local["original/"+id] == nil && hub.local["fallback/"+id] != "1" && !p.phone_tail.isEmpty {
                local("original/"+id,p.phone_tail)
            }
            local("correct/"+id,hub.local["original/"+id] == tail.digits ? nil : tail.digits)
        }
        p.phone_tail = tail.digits
        p.updated_at = stamp()
        try store(p)
    }
    mutating func archive(_ source: Parcel, manual: Bool, time: String = "") throws {
        let now = stamp()
        var p = source
        p.status_category = "picked"
        p.status_label = "已取件"
        p.updated_at = now
        let platform = instant(time).map { $0 > Date(timeIntervalSince1970:0) && $0 <= .now.addingTimeInterval(60) } ?? false
        try store(p)
        try store(Pickup(client_pkg_id:p.id,tracking_no:p.tracking_no,title:p.title,location_name:p.location_name,
            phone_tail:p.phone_tail,pickup_code:p.pickup_code,channel:p.channel,account_remark:hub.accountName(p),
            picked_at:platform ? time : now,picked_source:manual ? "manual" : "auto",time_source:platform ? "platform" : "device",updated_at:now))
    }
    mutating func pick(_ id: String) throws {
        let p = try parcel(id)
        if p.status_category != "picked" { try archive(p,manual:true) }
    }
    mutating func undo(_ id: String) throws {
        guard var record = hub.archive(id) else { throw Problem("归档已清理") }
        var p = try parcel(id)
        let now = stamp()
        record.deleted = 1
        record.updated_at = now
        p.status_category = "pending"
        p.status_label = "待取件"
        p.updated_at = now
        try store(record)
        try store(p)
    }
    /// User-confirmed baseline correction. Keep a synced tombstone so the
    /// same waybill cannot be reimported by an old card on another device.
    mutating func excludePreBinding(_ id: String) throws {
        var p = try parcel(id)
        try requireValid(p.canExcludePreBinding && hub.pickups[id] == nil,"仅限首次同步时已在待取件中的渠道包裹")
        p.deleted = 1
        p.updated_at = stamp()
        try store(p)
    }
    mutating func deleteManual(_ id: String) throws {
        var p = try parcel(id)
        try requireValid(p.manual, "只能删除手动添加的单号")
        p.deleted = 1
        p.updated_at = stamp()
        try store(p)
        if var r = hub.pickups[id] { r.deleted = 1; r.updated_at = p.updated_at; try store(r) }
    }
    mutating func clearArchive() throws {
        let time = stamp()
        try store(Preference(setting_key:clearMarker,setting_value:time,updated_at:time),dirty:false)
        hub.pendingClear = time
        write(RowKey(table:.clear,id:clearMarker),Data(time.utf8),true)
        purge(time)
    }
    mutating func purge(_ through: String) {
        guard let cutoff = instant(through) else { return }
        for (id,row) in hub.pickups where (instant(row.picked_at) ?? .distantPast) <= cutoff { remove(.pickups,id) }
    }
    mutating func unbind(_ id: String) throws {
        var a = try account(id)
        a.deleted = 1
        a.updated_at = stamp()
        try store(a)
        local("error/"+id,nil)
        local("summary/"+id,nil)
        local("details/"+id,nil)
        local("initial/"+id,nil)
        local("quota/"+id,nil)
    }
    @discardableResult mutating func bind(_ a: Account, updating: Bool = false) throws -> Account {
        try requireValid(platforms.contains(a.channel),"此购物平台只支持手动添加快递")
        let candidates = hub.active.filter { $0.channel == a.channel }
        try requireValid(!hub.waitingForSlot.contains { $0.channel == a.channel && $0.platform_uid == a.platform_uid },
                         "该账号正在等待名额，请先处理渠道页提示")
        let match = candidates.first { $0.platform_uid == a.platform_uid }
        try requireValid(!a.platform_uid.isEmpty,"尚未确认平台身份")
        try requireValid(match == nil || updating,"该账号已绑定，可更新原 Cookie 或换号")
        try requireValid(match != nil || candidates.count < 3, "每个渠道最多绑定 3 个账号")
        var item = match ?? a
        item.status = "bound"
        item.bind_method = a.bind_method
        if !a.masked_nick.isEmpty { item.masked_nick = a.masked_nick }
        if !a.phone_tail.isEmpty { item.phone_tail = a.phone_tail }
        item.updated_at = stamp()
        try store(item)
        local("error/"+item.id,nil)
        local("summary/"+item.id,nil)
        local("details/"+item.id,nil)
        return item
    }
}
