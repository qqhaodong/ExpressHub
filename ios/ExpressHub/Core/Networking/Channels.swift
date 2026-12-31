import Foundation

struct Site: Codable, Sendable {
    let orders: String
    let alternative: String
    let home: String
    let domains: [String]
    let identity: [String]
    let pkg: String
    let scheme: String

    static func load() throws -> [String:Site] {
        guard let url = Bundle.main.url(forResource:"channels",withExtension:"json") else { throw Problem("渠道配置缺失") }
        let decoded = try JSONDecoder().decode([String:Site].self,from:Data(contentsOf:url))
        return decoded.filter { platforms.contains($0.key) }
    }
    func allows(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", (url.port ?? 443) == 443, let host = url.host?.lowercased(),
              url.user == nil && url.password == nil else { return false }
        return domains.contains { host == $0 || host.hasSuffix("."+$0) }
    }
    func readable(_ url: URL?) -> Bool {
        allows(url) && url?.host?.lowercased().hasSuffix("alipay.com") == false
    }
    func isPurchaseOrigin(_ url: URL) -> Bool {
        readable(url) && !((url.host ?? "") + url.path).has("(?i)login|signin|passport|oauth|captcha|cashier|checkout")
    }
    func logisticsDetail(_ url: URL) -> Bool {
        guard readable(url), let host = url.host,
              ["pages-g.m.taobao.com","h5.m.taobao.com","market.m.taobao.com","o.m.jd.com","wqs.jd.com","wq.jd.com","trade.m.jd.com","order.jd.com",
               "mobile.pinduoduo.com","mobile.yangkeduo.com"].contains(host),
              url.path.has("(?i)logistic|express|waybill|track|delivery|shipment|wuliu|logisdetail|packageinfo|ordertrace"),
              !url.path.contains("%"), !url.path.has("(?i)login|passport|captcha|payment|cashier|verify|delete|remove|confirm|cancel|submit|receive|signorder|modify|create|update|refund|logout|checkout|subscribe|accept|redirect"),
              !(url.query?.removingPercentEncoding ?? "").has("(?i)(^|&)(?:action|op|operation)=(?:remove|delete|cancel|submit|modify|create|update|confirm|sign|receive|refund|accept|pay)|(?:^|&)(?:redirect|returnurl|targeturl|goto|password|cookie|authorization)=")
            else { return false }
        return true
    }
    func target(_ current: URL) -> String {
        guard readable(current) else { return orders }
        // Reopen the actual mobile list directly. Strip all transient query
        // parameters, account-specific links and order IDs.
        if current.host == "o.m.jd.com", current.path == "/list" { return "https://o.m.jd.com/list" }
        if current.host == "h5.m.taobao.com", current.path.has("^/[a-zA-Z0-9_-]{1,24}/olist[.]html$") {
            return "https://h5.m.taobao.com"+current.path
        }
        if current.query == nil, current.path.has("(?i)logistic|express|waybill|track|delivery|shipment|order.*(list|detail)|item[.]action"),
           !current.path.has("(?i)login|passport|captcha|payment|verify|delete|remove|confirm|cancel|submit|receive|order.*sign|modify|create|update|refund") {
            var parts = URLComponents(url:current,resolvingAgainstBaseURL:false)
            parts?.fragment = nil
            return parts?.url?.absoluteString ?? orders
        }
        return [orders,alternative].first { URL(string:$0)?.host == current.host } ?? orders
    }
    func identify(_ channel: String, _ cookies: [StoredCookie]) throws -> String {
        for key in identity {
            if let value = cookies.first(where:{ item in
                item.valid && item.name.caseInsensitiveCompare(key) == .orderedSame && readable(URL(string:"https://"+item.host))
            })?.value, !["","0","null"].contains(value), value.count < 512 {
                let decoded = value.replacingOccurrences(of:"+",with:" ").removingPercentEncoding ?? value
                return digest(channel+"|"+decoded)
            }
        }
        throw Problem("未能确认平台身份，请在官方订单页完成登录","verification")
    }
}

struct StoredCookie: Codable, Sendable, Hashable {
    let name: String
    let value: String
    let domain: String
    let path: String
    let httpOnly: Bool
    let expires: Date?
    var host: String { domain.hasPrefix(".") ? String(domain.dropFirst()) : domain }
    var valid: Bool { (expires ?? .distantFuture) > Date() && !value.has(#"[\r\n;]"#) && !name.has(#"[=\r\n;]"#) }
    init(_ item: HTTPCookie) {
        name = item.name
        value = item.value
        domain = item.domain
        path = item.path
        httpOnly = item.isHTTPOnly
        expires = item.expiresDate
    }
    init(_ key: String, _ value: String, _ host: String) {
        name = key
        self.value = value
        domain = host
        path = "/"
        httpOnly = true
        expires = nil
    }
    var restored: HTTPCookie? {
        guard valid else { return nil }
        var props: [HTTPCookiePropertyKey:Any] = [.name:name,.value:value,.domain:domain,.path:path,.secure:"TRUE"]
        if let expires { props[.expires] = expires }
        if httpOnly { props[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        return HTTPCookie(properties:props)
    }
    func matches(_ url: URL) -> Bool {
        guard valid, let server = url.host else { return false }
        let path = self.path.hasSuffix("/") ? self.path : self.path+"/"
        return (server == host || domain.hasPrefix(".") && server.hasSuffix(domain))
            && (url.path == self.path || url.path.hasPrefix(path))
    }
}

struct LoginSession: Codable, Sendable {
    var target: String
    var cookies: [StoredCookie]
    func header(_ url: URL, _ site: Site) throws -> String {
        try requireValid(site.readable(url),"只允许读取本渠道官方订单页")
        let value = cookies.filter { $0.matches(url) }.sorted { $0.path.count > $1.path.count }
            .map { "\($0.name)=\($0.value)" }.joined(separator:"; ")
        if value.isEmpty { throw Problem.expired }
        return value
    }
    func verify(_ site: Site, _ user: Account) throws {
        guard let endpoint = URL(string:target), site.isPurchaseOrigin(endpoint),
              try site.identify(user.channel,cookies) == user.platform_uid else {
            throw Problem("网页身份与原账号不符，请换回原账号","verification")
        }
    }
}

struct LoginResult: Sendable {
    let session: LoginSession
    let identity: String
    let rows: [Shipment]
    let method: String
    var maskedNick = ""
    var boundTail = ""
    var orderList = false
}
extension Problem {
    static let expired = Problem("登录已失效，只重试无法恢复，请重新登录","cookie_expired")
    static let unreadable = Problem("未找到可识别的单号和状态，请进入官方物流详情读取","parse")
    static let challenge = Problem("平台需要安全验证，请在官方网页完成","captcha")
}

extension Shipment {
    func normalized() -> Self {
        var item = self
        item.tracking = tracking.compact.uppercased()
        item.traces = traces.prefix(100).map { $0.safe(500) }
        item.phone = Rules.infer(phone)
        if pickedAt.has(#"^\d{10}(\d{3})?$"#), let number = Double(pickedAt) {
            item.pickedAt = stamp(Date(timeIntervalSince1970:number / (pickedAt.count == 13 ? 1000 : 1)))
        } else if pickedAt.has(#"^\d{4}-\d\d-\d\d \d\d:\d\d:\d\d$"#) {
            item.pickedAt = pickedAt.replacingOccurrences(of:" ",with:"T") + "+08:00"
        }
        return item
    }
}

/// A pageload with no parsable rows is an error. An explicit empty inbox
/// needs a separate authenticated, stable, selected-filter observation.
enum ShipmentRead: Sendable {
    case verifiedEmpty
    case shipments([Shipment])
}


/// Stays in the phone's refresh task. Only 'records' can reach Ledger.
/// Intentionally not Encodable and never part of a sync payload.
struct ChannelRead: Sendable {
    let records: ShipmentRead
    let renewed: [StoredCookie]?
    init(_ records:ShipmentRead, renewed:[StoredCookie]? = nil) {
        self.records = records
        self.renewed = renewed
    }
}

/// Local to one request. Never inferred from a previously cached list, a
/// cookie alone or a placeholder page.
@MainActor final class OrderObservation {
    private(set) var verified = false
    private let onList: @MainActor () -> Void
    init(onList: @escaping @MainActor () -> Void = {}) { self.onList = onList }
    func receivedList() {
        if !verified { verified = true; onList() }
    }
}

typealias ChannelFetcher = @Sendable (Site, Account, Data, Bool, OrderObservation?) async throws -> ChannelRead

enum Logistics {
    private typealias Fields = LogisticsFields
    private typealias Object = [String:Any]

    private static func text(_ value: Any?) -> String {
        String(((value as? String) ?? (value as? NSNumber)?.stringValue ?? "").clean.prefix(500))
    }
    private static func canonical(_ obj: Object) -> Object {
        var result = Object()
        for (k,v) in obj { result[k.lowercased().replacingOccurrences(of:"_",with:"")] = v }
        return result
    }
    private static func find(_ row: Object, _ keys: [String]) -> String {
        for key in keys {
            if let value = text(row[key]).nilIfEmpty { return value }
        }
        return ""
    }
    private static func latest(_ lines: [String]) -> [String] {
        var seen = Set<String>()
        var list = lines.filter { seen.insert($0).inserted }
        if list.allSatisfy({ $0.has(#"^\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d"#) }) {
            func timestamp(_ s: String) -> String { s.prefix(19).replacingOccurrences(of:"T",with:" ") }
            list.sort { timestamp($0) > timestamp($1) }
        }
        return Array(list.prefix(100))
    }
    private static func traces(_ row: Object) -> [String] {
        for key in Fields.traceKeys {
            var entries = row[key] as? [Any]
            if let container = row[key] as? Object { entries = canonical(container)["transitstepinfo"] as? [Any] }
            guard let entries else { continue }
            let lines = entries.prefix(100).compactMap { event -> String? in
                guard let item = event as? Object else { return text(event).nilIfEmpty }
                let t = canonical(item)
                guard let detail = find(t,Fields.traceText).nilIfEmpty else { return nil }
                return (find(t,Fields.traceTime) + " " + detail).clean
            }
            if !lines.isEmpty { return latest(lines) }
        }
        let op = find(row,["operemark","opetitle"])
        return op.isEmpty ? [] : [(text(row["opetime"])+" "+op).clean]
    }
    private static func shipment(_ raw: Object) -> Shipment? {
        var obj = canonical(raw)
        let parts = Fields.parts.compactMap { obj[$0] as? Object }.map(canonical)
        var ids = Set<String>()
        for part in [obj] + parts {
            for field in Fields.tracking where part[field] != nil {
                let no = text(part[field]).compact.uppercased()
                if no.has(#"^[A-Z0-9][0-9A-Z_-]{5,63}$"#) && no.has("[0-9]") { ids.insert(no) }
            }
        }
        // Do not attach shared status or code fields to an ambiguous, split order.
        guard ids.count == 1, let id = ids.first else { return nil }
        for part in parts {
            for (k,v) in part where obj[k] == nil || obj[k] is NSNull || (obj[k] as? String)?.isEmpty == true {
                obj[k] = v
            }
        }
        let state = find(obj,Fields.status), code = find(obj,Fields.code), events = traces(obj)
        guard !state.has("^[0-9]*$") || !events.isEmpty || !code.isEmpty else { return nil }
        return Shipment(tracking:id,status:state,code:code,courier:find(obj,Fields.courier),
                       title:find(obj,Fields.title),shop:find(obj,Fields.shop),location:find(obj,Fields.location),
                       address:find(obj,Fields.address),phone:find(obj,Fields.phone),eta:find(obj,Fields.eta),
                       pickedAt:find(obj,Fields.pickedAt),traces:events).normalized()
    }
    static func parse(_ data: Data) -> [Shipment] {
        guard let root = try? JSONSerialization.jsonObject(with:data) else { return [] }
        var result = [Shipment](), visited = 0, positions = [String:Int]()
        func visit(_ value: Any, depth: Int) {
            guard depth <= 15, visited < 10000, result.count < 200 else { return }
            visited += 1
            if let array = value as? [Any] { for v in array { visit(v,depth:depth+1) }; return }
            guard let node = value as? Object else { return }
            if let item = shipment(node) {
                if let position = positions[item.tracking] {
                    var existing = result[position]
                    for field in [\Shipment.status,\.code,\.courier,\.title,\.shop,\.location,\.address,\.phone,\.eta,\.pickedAt]
                        where existing[keyPath:field].isEmpty { existing[keyPath:field] = item[keyPath:field] }
                    existing.traces = latest(existing.traces + item.traces)
                    result[position] = existing
                } else {
                    positions[item.tracking] = result.count
                    result.append(item)
                }
            }
            for child in node.values where child is Object || child is [Any] { visit(child,depth:depth+1) }
        }
        visit(root,depth:0)
        return result
    }
    static func extract(_ data: Data) -> [Shipment] {
        let html = String(decoding:data,as:UTF8.self)
        if !html.clean.hasPrefix("<") { return parse(data) }
        guard let pattern = try? NSRegularExpression(pattern:#"(?is)<script[^>]*(?:application/json|__NEXT_DATA__)[^>]*>(.*?)</script>"#) else { return [] }
        return pattern.matches(in:html,range:NSRange(html.startIndex...,in:html)).prefix(30).flatMap { match -> [Shipment] in
            guard let r = Range(match.range(at:1),in:html) else { return [] }
            return parse(Data(html[r].utf8))
        }
    }
    static func native(_ site: Site, _ session: LoginSession) async throws -> [Shipment] {
        guard let url = URL(string:session.target), site.readable(url) else { throw Problem.unreadable }
        let client = Transport.ephemeral(pinning:false,timeout:6)
        defer { client.finishTasksAndInvalidate() }
        var request = URLRequest(url:url)
        request.setValue(try session.header(url,site),forHTTPHeaderField:"Cookie")
        let (data,response) = try await client.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw Problem.unreadable }
        switch http.statusCode {
        case 401: throw Problem.expired
        case 403: throw Problem.challenge
        case 429: throw Problem("平台访问过于频繁，请稍后重试","rate_limit")
        case 300...399:
            if http.value(forHTTPHeaderField:"Location")?.has("(?i)login|passport") == true { throw Problem.expired }
            return []
        case 200:
            guard data.count <= 3_000_000 else { return [] }
            let text = String(decoding:data,as:UTF8.self)
            if text.contains("FAIL_SYS_SESSION_EXPIRED") { throw Problem.expired }
            if text.contains("FAIL_SYS_USER_VALIDATE") || text.contains("请完成安全验证") { throw Problem.challenge }
            return extract(data)
        default: return []
        }
    }
    static func fetch(_ site: Site, _ a: Account, _ data: Data, _ web: Bool, _ observation: OrderObservation? = nil) async throws -> ChannelRead {
        try requireValid(platforms.contains(a.channel),"此购物平台不支持自动刷新")
        let session = try JSONDecoder().decode(LoginSession.self,from:data)
        try session.verify(site,a)
        if web {
            return try await OrderPage.refresh(site,session,a,observation)
        }
        do {
            let nativeRows = try await native(site,session)
            if nativeRows.contains(where:{ Rules.classify($0.status,$0.traces.joined(separator:"\n"),$0.code) != "ignore" }) {
                return ChannelRead(.shipments(nativeRows))
            }
        } catch is URLError where web { }
        guard web else { throw Problem.unreadable }
        try Task.checkCancellation()
        return try await OrderPage.refresh(site,session,a,observation)
    }
}
