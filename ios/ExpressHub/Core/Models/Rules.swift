import Foundation
import CryptoKit

struct Problem: LocalizedError, Sendable {
    var message: String
    var reason: String
    var status: Int
    var code: Int
    var rejectedAccount: String?
    init(_ message: String, _ reason: String = "validation", status: Int = 0, code: Int = 0, rejectedAccount: String? = nil) {
        self.message = message
        self.reason = reason
        self.status = status
        self.code = code
        self.rejectedAccount = rejectedAccount
    }
    var errorDescription: String? { message }
}

func requireValid(_ condition: Bool, _ message: String) throws {
    if !condition { throw Problem(message) }
}
func digest(_ value: String) -> String {
    SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
}
func uuid() -> String { UUID().uuidString.lowercased() }
func stamp(_ date: Date = .now) -> String { date.ISO8601Format(.init(includingFractionalSeconds: true)) }
func instant(_ text: String?) -> Date? {
    guard let text, !text.isEmpty else { return nil }
    return (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text)) ??
        (try? Date.ISO8601FormatStyle().parse(text))
}
func whenText(_ value: String?) -> String {
    guard let time = instant(value) else { return "暂无" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "zh_CN")
    formatter.dateFormat = "MM-dd HH:mm"
    return formatter.string(from: time)
}
extension String {
    var clean: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var compact: String { filter { !$0.isWhitespace } }
    var nilIfEmpty: String? { isEmpty ? nil : self }
    func has(_ pattern: String) -> Bool { range(of: pattern, options: .regularExpression) != nil }
    func matching(_ pattern: String, group: Int = 1) -> String {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: self, range: NSRange(startIndex..., in: self)),
              m.numberOfRanges > group, let r = Range(m.range(at: group), in: self) else { return "" }
        return String(self[r])
    }
    var redacted: String {
        replacingOccurrences(of: #"(?<![0-9])1[3-9][0-9]{5}([0-9]{4})(?![0-9])|1[0-9]{2}\*{4}([0-9]{4})"#,
            with: "尾号$1$2", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)(cookie|authorization)\s*[:：].*|(?:pt_key|sid_tt|sessionid|_m_h5_tk|pddtoken|x-api-key|token|password)\s*=.*|[\w.-]+=[^ ;]+;\s*[\w.-]+=.*"#,
            with: "已隐藏", options: .regularExpression).replacingOccurrences(of: "\0", with: "").clean
    }
    func safe(_ limit: Int) -> String { String(String.UnicodeScalarView(redacted.unicodeScalars.prefix(limit))) }
    func validated(_ size: Int, _ name: String, required: Bool = false) throws -> String {
        try requireValid(!required || !clean.isEmpty, "请填写\(name)")
        try requireValid(clean.unicodeScalars.count <= size, "\(name)最多 \(size) 字")
        try requireValid(clean == redacted, "请移除完整手机号或登录凭证")
        return clean
    }
}

/// Only these sites may create an account, open a login or join a refresh.
/// A manual parcel can still name any supported marketplace independently.
let platforms = ["taobao","pdd","jd"]

enum ShoppingSource: String, CaseIterable, Identifiable, Sendable {
    case taobao = "淘宝"
    case pdd = "拼多多"
    case jd = "京东"
    case douyin = "抖音商城"
    case wholesale = "1688"
    case redbook = "小红书"
    case tmall = "天猫"
    case xianyu = "闲鱼"
    case kuaishou = "快手小店"
    case vip = "唯品会"
    case dewu = "得物"
    case weixin = "微信小店"
    case suning = "苏宁易购"
    case zhuanzhuan = "转转"
    case xiaomi = "小米商城"
    case huawei = "华为商城"
    case meituan = "美团闪购"
    case other = "其他平台"

    var id: String {
        switch self {
        case .wholesale: "1688"
        case .redbook: "xiaohongshu"
        default: String(describing:self)
        }
    }

    var logo: String {
        switch self {
        case .taobao, .pdd, .jd, .douyin, .wholesale: id
        default: "manual"
        }
    }
}

let channels = Dictionary(uniqueKeysWithValues:ShoppingSource.allCases.map { ($0.id,$0.rawValue) } + [("manual","手动")])
let tabs = ["pending","transit","picked"]
let categories = ["pending":"待取件","transit":"在途","picked":"已取件"]
let modes = ["loc_then_phone","phone_then_loc","flat"]
let modeNames = ["loc_then_phone":"地点 › 手机号","phone_then_loc":"手机号 › 地点","flat":"平铺","inherit":"跟随全局"]
let carriers = ["SF":"顺丰速运","JD":"京东物流","VA":"京东物流","ZT":"中通快递","YT":"圆通速递","YD":"韵达快递",
                "ST":"申通快递","JT":"极兔速递","DB":"德邦快递","EMS":"中国邮政 EMS","YZ":"中国邮政"]

extension Parcel: Identifiable {
    var id: String { client_pkg_id }
    var manual: Bool { source_type == "manual" }
    var pending: Bool { status_category == "pending" }
    var canExcludePreBinding: Bool { source_type == "channel" && is_baseline == 1 && pending && deleted == 0 }
    var transit: Bool { status_category == "transit" }
    // The record API reserves channel, source_type and account_client_id
    // for real account associations. Manual entries keep the marketplace
    // name in their otherwise unused shop field, including after a restore.
    var shoppingSource: ShoppingSource? { manual ? ShoppingSource(rawValue:shop) : nil }
    var shoppingChannel: String { shoppingSource?.id ?? channel }
    var logo: String { shoppingSource?.logo ?? channel }
    var origin: String { channels[shoppingChannel] ?? "渠道" }
    var merchant: String { shoppingSource == nil ? shop : "" }
    var time: Date { instant(updated_at) ?? .distantPast }
    var shareText: String {
        [title, "\(courier) \(tracking_no)",location_name,location_addr,
         phone_tail.isEmpty ? "" : "尾号 \(phone_tail.suffix(4))",pickup_code.isEmpty ? eta_text : "取件码 \(pickup_code)"]
            .filter { !$0.isEmpty }.joined(separator:"\n").redacted
    }
}
extension Account: Identifiable {
    var id: String { client_account_id }
    var label: String { "\(channels[channel] ?? channel) · \(remark_name)" }
}
extension PhoneProfile: Identifiable { var id: String { phone_tail } }
struct Tail: Equatable, Sendable { var digits: String; var mask = "" }
struct Manual: Equatable, Sendable {
    var tracking = "", company = "", title = ""
    var atStation = true
    var code = "", location = "", phone = ""
    var source: ShoppingSource?
}
struct Shipment: Codable, Sendable {
    var tracking: String
    var status: String
    var code = "", courier = "", title = "", shop = "", location = "", address = "", phone = "", eta = "", pickedAt = ""
    var traces: [String] = []
}
struct Filter: Equatable, Sendable {
    var channel: Set<String> = []
    var account: Set<String> = []
    var tail: Set<String> = []
    var query = ""
    var active: Bool { !channel.isEmpty || !account.isEmpty || !tail.isEmpty || !query.clean.isEmpty }
    func matches(_ p: Parcel) -> Bool {
        (channel.isEmpty || channel.contains(p.shoppingChannel) || (p.manual && channel.contains("manual")))
        && (account.isEmpty || account.contains(p.account_client_id))
        && (tail.isEmpty || tail.contains(p.phone_tail))
        && (query.clean.isEmpty || [p.tracking_no,p.title,p.pickup_code,p.location_name,p.shop,p.location_addr,p.courier,p.phone_tail,p.origin]
            .contains { $0.localizedCaseInsensitiveContains(query.clean) })
    }
}
struct ParcelGroup: Identifiable, Sendable {
    let id: String
    let title: String
    let items: [Parcel]
    var children: [ParcelGroup] = []
    var codes: String {
        items.map { p in
            let code = p.pickup_code.nilIfEmpty ?? "缺码，请到\(p.origin)确认"
            return "\(p.courier) · \(p.tracking_no.suffix(4))  \(p.phone_tail.nilIfEmpty ?? "尾号未知")  \(code)"
        }.joined(separator:"\n").redacted
    }
}

enum Rules {
    static func classify(_ status: String, _ trace: String = "", _ code: String = "") -> String {
        if status.has(StatusPatterns.skip) { return "ignore" }
        let top = status + " " + trace.prefix(while: { $0 != "\n" })
        let courier = top.has(StatusPatterns.courierPick)
        if top.has(StatusPatterns.proof) || (!courier && top.has(StatusPatterns.collected)) { return "picked" }
        let text = status + " " + trace
        if !code.clean.isEmpty || text.has(StatusPatterns.station) ||
            (top.contains("已入库") && !top.has(StatusPatterns.warehouse)) { return "pending" }
        if top.has(StatusPatterns.signed) || status.clean.has(StatusPatterns.signedLabel) { return "picked" }
        return courier || text.has(StatusPatterns.moving) || top.has(StatusPatterns.warehouse) ? "transit" : "ignore"
    }
    /// Pinduoduo keeps the old copyable station code even after signing.
    /// On first sight of an already signed shipment, a code alone is not
    /// evidence of current custody. Keep explicit station and locker events.
    /// Never apply this exclusion to an active parcel or turn it into pickup.
    static func signedBeforeFirstRead(_ item: Shipment, channel: String) -> Bool {
        guard channel == "pdd", item.status.has(StatusPatterns.signed) || item.status.clean.has(StatusPatterns.signedLabel) else { return false }
        let events = ([item.status] + item.traces).joined(separator:"\n")
        return !events.has(StatusPatterns.station) && !events.has("等待领取|待领取|可取件|待取货|等待取货|请.{0,8}取货")
    }
    static func transition(_ old: String?, _ category: String) -> String {
        if old == "picked" || category == "ignore" { return "ignore" }
        if category == "picked" { return old == "pending" || old == "transit" ? "archive" : "ignore" }
        return old?.nilIfEmpty == nil ? "add" : "update"
    }
    static func company(_ value: String) -> String {
        let n = value.compact.uppercased()
        if n.has("^[A-Z]{2}[0-9]{9}CN$") { return "中国邮政 EMS" }
        return carriers.first { n.hasPrefix($0.key) }?.value ?? "其他快递"
    }
    static func phone(_ input: String) throws -> Tail {
        let value = input.compact
        if value.isEmpty || value.has("^[0-9]{4}$") { return Tail(digits:value) }
        try requireValid(value.has("^1[0-9]{10}$"),"请输入 4 位尾号或 11 位手机号")
        return Tail(digits:String(value.suffix(4)),mask:"\(value.prefix(3))****\(value.suffix(4))")
    }
    static func infer(_ input: String) -> String {
        if input.has("^[0-9]{4}$") { return input }
        return input.matching(#"(?<![0-9])(?:1[0-9]{2}(?:\*{4}|[0-9]{4})|尾号[：:为\s]*)([0-9]{4})(?![0-9])"#)
    }
    static func traceTail(_ text: String) -> String {
        if let known = text.matching(StatusPatterns.recipient).nilIfEmpty { return known }
        for fragment in text.components(separatedBy:CharacterSet(charactersIn:"，,。;；\n")) {
            if fragment.has(StatusPatterns.otherContact) { continue }
            if let tail = fragment.matching(StatusPatterns.tailLabel).nilIfEmpty { return tail }
        }
        return ""
    }
    static func recipient(_ s: Shipment) -> String {
        infer(s.phone).nilIfEmpty ?? traceTail(s.traces.joined(separator:"\n"))
    }
    static func tracking(_ input: String) throws -> String {
        let no = input.compact.uppercased()
        try requireValid((6...64).contains(no.unicodeScalars.count) && !no.has(#"[=;:\p{Cc}]"#),"请输入 6 至 64 位有效单号")
        return no
    }
    static func code(_ input: String) throws -> String { try input.validated(20,"取件码",required:true) }
    static func manual(_ d: Manual, id: String? = nil) throws -> Parcel {
        let no = try tracking(d.tracking)
        let value = d.atStation ? try code(d.code) : ""
        let name = try d.title.validated(255,"商品名").nilIfEmpty ?? "手动单号 · \(no.suffix(6))"
        let location = try d.location.validated(255,"地点").nilIfEmpty ?? (d.atStation ? "取件地点待补充" : "暂无物流位置")
        return Parcel(client_pkg_id:id ?? "m-" + String(digest(no).prefix(60)), tracking_no:no,
            title:name, location_name:location, phone_tail:try phone(d.phone).digits, pickup_code:value,
            courier:try d.company.validated(32,"快递公司").nilIfEmpty ?? company(no),
            shop:d.source?.rawValue ?? "", status_category:d.atStation ? "pending" : "transit", status_label:d.atStation ? "待取件" : "运输中",
            code_source:d.atStation ? "manual" : "none", updated_at:stamp())
    }
    static func imported(_ a: Account, _ s: Shipment, _ previous: Parcel?, _ id: String, _ category: String) throws -> Parcel {
        let no = try tracking(s.tracking)
        let trace = s.traces.first ?? ""
        let tail = recipient(s).nilIfEmpty ?? previous?.phone_tail.nilIfEmpty ?? a.phone_tail
        let manualCode = previous?.code_source == "manual"
        let oldCode = previous?.pickup_code ?? ""
        let pickup = manualCode ? oldCode : (s.code.safe(20).nilIfEmpty ?? oldCode)
        let state = !pickup.isEmpty && category == "transit" ? "pending" : category
        var p = Parcel(client_pkg_id:id, tracking_no:no, phone_tail:tail, pickup_code:pickup,
                       channel:a.channel, account_client_id:a.id, source_type:"channel")
        p.title = s.title.safe(255).nilIfEmpty ?? previous?.title ?? "包裹 · \(no.suffix(6))"
        p.courier = s.courier.safe(32).nilIfEmpty ?? previous?.courier ?? company(no)
        p.shop = s.shop.safe(128).nilIfEmpty ?? previous?.shop ?? ""
        p.location_name = s.location.safe(255).nilIfEmpty ?? previous?.location_name ?? ""
        p.location_addr = s.address.safe(255).nilIfEmpty ?? previous?.location_addr ?? ""
        p.code_source = manualCode ? "manual" : (pickup.isEmpty ? "none" : "platform")
        p.status_category = state
        p.status_label = state == "transit" ? (s.status.contains("派送") ? "派送中" : s.status.contains("揽") ? "已揽收" : "运输中") : categories[state] ?? ""
        p.raw_status = s.status.safe(128)
        p.latest_trace = trace.safe(500)
        p.eta_text = s.eta.safe(64)
        p.is_baseline = previous?.is_baseline ?? (a.last_sync_at == nil ? 1 : 0)
        p.updated_at = stamp()
        return p
    }
    static func group(_ parcels: [Parcel], _ mode: String, _ phones: [String: PhoneProfile]) -> [ParcelGroup] {
        var out: [ParcelGroup] = []
        let manual = parcels.filter(\.manual)
        let others = parcels.filter { !$0.manual }
        if !manual.isEmpty { out.append(ParcelGroup(id:"manual",title:"手动添加的单号",items:manual)) }
        if mode == "flat" {
            if !others.isEmpty { out.append(ParcelGroup(id:"all",title:"",items:others)) }
            return out
        }
        var ids = [String:String]()
        func groups(_ list: [Parcel], _ phone: Bool, _ prefix: String, _ first: Bool) -> [ParcelGroup] {
            var order = [String](), buckets = [String:[Parcel]]()
            for p in list {
                let key = phone ? p.phone_tail : (p.location_name.nilIfEmpty ?? "地点待补充")
                if buckets[key] == nil { order.append(key) }
                buckets[key, default: []].append(p)
            }
            return order.map { key in
                let label = phones[key]?.remark.nilIfEmpty ?? "手机"
                let name = phone ? (key.isEmpty ? "尾号待确认" : "\(label) \(key)") : key
                let suffix = ids[key] ?? digest(key)
                ids[key] = suffix
                let id = prefix + "/" + suffix
                let rows = buckets[key] ?? []
                return ParcelGroup(id:id, title:name, items:rows, children:first ? groups(rows,!phone,id,false) : [])
            }
        }
        return out + groups(others, mode == "phone_then_loc", mode, true)
    }
    static func pull(_ raw: Double) -> Double { min(86, max(0, raw * T.motionRefreshDamping)) }
}
