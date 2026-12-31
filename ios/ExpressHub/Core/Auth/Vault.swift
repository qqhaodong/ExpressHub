import Foundation
import Security

/// The public build contains no service profile. The optional local profile
/// is added only to the private unsigned payload, never to the Xcode target.
let secureAPI: String = {
    guard let url = Bundle.main.url(forResource:"LocalService",withExtension:"plist"),
          let data = try? Data(contentsOf:url),
          let settings = try? PropertyListDecoder().decode([String:String].self,from:data),
          let base = settings["endpoint"], let components = URLComponents(string:base),
          components.scheme == "https", components.host != nil, components.user == nil,
          components.password == nil, components.query == nil, components.fragment == nil,
          components.path.hasSuffix("/api/v1") else { return "" }
    return base
}()

struct Connection: Codable, Equatable, Sendable {
    var base = secureAPI
    var owner = "default"
    static var bundled: Bool { !secureAPI.isEmpty }
    var scope: String { digest((Self.bundled && base == secureAPI ? "express-production" : base) + "|" + owner) }

    static func parse(_ raw: String, _ owner: String) throws -> Self {
        guard var parts = URLComponents(string:raw.clean),
              let host = parts.host?.lowercased(), !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.scheme == "https", (1...65535).contains(parts.port ?? 443),
              !host.contains("%"), !host.contains(" "), !raw.clean.contains("\\"),
              !parts.path.split(separator:"/").contains(where:{ $0 == "." || $0 == ".." })
        else { throw Problem("请填写有效的 HTTPS 地址，不含账号、参数或片段") }
        let id = owner.clean.nilIfEmpty ?? "default"
        try requireValid(id.has(#"^[A-Za-z0-9_.:@-]{1,64}$"#), "同步键限 1 至 64 位英文、数字或 _ . : @ -")
        parts.host = host
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        if !parts.path.hasSuffix("/api/v1") { parts.path += "/api/v1" }
        guard let url = parts.url else { throw Problem("API 地址无效") }
        return Connection(base:url.absoluteString, owner:id)
    }
}

struct Vault: Sendable {
    let service: String
    // The private build keeps its original account vault across upgrades. A public
    // install with the same app identifier never inherits a private endpoint or key.
    init(_ service: String? = nil) {
        self.service = service ?? (Connection.bundled ? "com.expresshub.app.credentials.v1" :
                                   "com.expresshub.app.credentials.public.v1")
    }
    private func query(_ name: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword, kSecAttrAccount as String:digest(name),
         kSecAttrService as String:service, kSecAttrSynchronizable as String:false]
    }
    func value(_ name: String) throws -> Data? {
        var search = query(name)
        search[kSecReturnData as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(search as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw Problem("无法访问本机钥匙串，请先解锁手机") }
        return data
    }
    func put(_ name: String, _ data: Data?) throws {
        let ref = query(name)
        guard let data else {
            let s = SecItemDelete(ref as CFDictionary)
            try requireValid(s == errSecSuccess || s == errSecItemNotFound, "无法删除本机凭证")
            return
        }
        let attrs: [String:Any] = [kSecAttrAccessible as String:kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
                                   kSecValueData as String:data]
        var status = SecItemUpdate(ref as CFDictionary,attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(ref.merging(attrs,uniquingKeysWith:{ _,new in new }) as CFDictionary, nil)
        }
        try requireValid(status == errSecSuccess,"本机钥匙串写入失败")
    }
    func device() throws -> String {
        if let data = try value("device") { return String(decoding:data,as:UTF8.self) }
        let id = uuid()
        try put("device",Data(id.utf8))
        return id
    }
    func config() throws -> Connection {
        guard let data = try value("connection") else { return Connection() }
        let saved = try JSONDecoder().decode(Connection.self,from:data)
        if Connection.bundled && saved.base != secureAPI { return Connection() }
        return saved
    }
    func api(_ c: Connection) throws -> String {
        guard let data = try value("api/"+c.base) else { return "" }
        return String(decoding:data,as:UTF8.self)
    }
    func configure(_ c: Connection, _ key: String?) throws {
        if let key { try put("api/"+c.base,key.isEmpty ? nil : Data(key.utf8)) }
        try put("connection",JSONEncoder().encode(c))
    }
    func session(_ scope: String,_ id: String) throws -> Data? { try value("session/\(scope)/\(id)") }
    func session(_ scope: String,_ id: String,_ data: Data?) throws { try put("session/\(scope)/\(id)", data) }

    /// Only the same sign-in can refresh itself. A login, unbind or account
    /// switch while WebKit was loading takes precedence over the old response.
    @MainActor
    @discardableResult
    func renew(_ scope:String, _ account:Account, _ site:Site, expected:Data, cookies:[StoredCookie]) throws -> Bool {
        guard try session(scope,account.id) == expected else { return false }
        let original = try JSONDecoder().decode(LoginSession.self,from:expected)
        try original.verify(site,account)
        guard let target = URL(string:original.target),site.readable(target),
              !cookies.isEmpty,cookies.allSatisfy({ $0.valid && site.readable(URL(string:"https://"+$0.host)) })
              else { throw Problem.unreadable }
        let updated = LoginSession(target:original.target,cookies:cookies)
        try updated.verify(site,account)
        _ = try updated.header(target,site)
        guard Set(original.cookies) != Set(cookies) else { return false }
        try session(scope,account.id,JSONEncoder().encode(updated))
        return true
    }
}
