import Foundation
import Security

/// The project CA is trusted only for the configured server. Redirects never forward request headers.
final class Transport: NSObject, URLSessionDelegate, URLSessionTaskDelegate, Sendable {
    private let pinned: Bool
    init(pinned: Bool) { self.pinned = pinned }
    static func ephemeral(pinning: Bool, timeout: TimeInterval) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        return URLSession(configuration:config,delegate:Transport(pinned:pinning),delegateQueue:nil)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
    private func certificate(_ name: String) -> SecCertificate? {
        guard let url = Bundle.main.url(forResource:name,withExtension:"der"), let data = try? Data(contentsOf:url) else { return nil }
        return SecCertificateCreateWithData(nil, data as CFData)
    }
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let protection = challenge.protectionSpace
        guard pinned, Connection.bundled, protection.host == URL(string:secureAPI)?.host, protection.authenticationMethod == NSURLAuthenticationMethodServerTrust else {
            completionHandler(.performDefaultHandling,nil)
            return
        }
        guard let trust = protection.serverTrust, let anchor = certificate("express_ca"),
              let reference = certificate("express_server"), let expected = SecCertificateCopyKey(reference),
              SecTrustSetAnchorCertificates(trust,[anchor] as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust,true) == errSecSuccess,
              SecTrustSetPolicies(trust,SecPolicyCreateSSL(true,protection.host as CFString)) == errSecSuccess,
              SecTrustEvaluateWithError(trust,nil), let actual = SecTrustCopyKey(trust),
              let bytes = SecKeyCopyExternalRepresentation(actual,nil) as Data?,
              let pinnedBytes = SecKeyCopyExternalRepresentation(expected,nil) as Data?,
              bytes == pinnedBytes else {
            completionHandler(.cancelAuthenticationChallenge,nil)
            return
        }
        completionHandler(.useCredential,URLCredential(trust:trust))
    }
}

struct Changes: Codable, Sendable {
    var channel_accounts: [Account]?
    var packages: [Parcel]?
    var pickup_records: [Pickup]?
    var phone_profiles: [PhoneProfile]?
    var user_settings: [Preference]?
    var sync_logs: [RunLog]?
    var count: Int {
        let main = (channel_accounts?.count ?? 0) + (packages?.count ?? 0) + (pickup_records?.count ?? 0)
        return main + (phone_profiles?.count ?? 0) + (user_settings?.count ?? 0) + (sync_logs?.count ?? 0)
    }
}
struct Push: Encodable { let batch_id: String; let changes: Changes }
struct Pull: Encodable { let cursor: String?; var limit = 500 }
struct PullReply: Decodable, Sendable {
    let changes: Changes
    let has_more: Bool
    let next_cursor: String
    enum CodingKeys: CodingKey { case has_more, next_cursor }
    init(from decoder: Decoder) throws {
        changes = try Changes(from:decoder)
        let c = try decoder.container(keyedBy:CodingKeys.self)
        has_more = try c.decode(Bool.self,forKey:.has_more)
        next_cursor = try c.decode(String.self,forKey:.next_cursor)
    }
}
struct Receipt: Decodable, Sendable {
    let saved_ids: [String:[String]]
    let saved_counts: [String:Int]
    let account_aliases: [String:String]
    let reconciled: Changes
}
struct Device: Encodable { let device_uuid: String; let platform = "ios"; let os_version: String; let app_version = "1.0.0" }
struct ClearRequest: Encodable { let confirm = true; let through: String }
struct Empty: Decodable, Sendable {}
private struct QuotaReply: Decodable { let client_account_id: String? }
private struct Status: Decodable { let code: Int; let msg: String }
private struct Envelope<T: Decodable>: Decodable { let data: T }
private struct Health: Decodable { let db: String }

struct Remote: Sendable {
    let config: Connection
    let device: String
    private let secret: String
    private let session: URLSession
    init(_ config: Connection, _ device: String, _ secret: String) {
        self.config = config
        self.device = device
        self.secret = secret
        session = Transport.ephemeral(pinning:Connection.bundled && config.base == secureAPI,timeout:10)
    }
    func finish() { session.finishTasksAndInvalidate() }
    func test() async throws {
        let result: Health = try await request("health", retry:false)
        try requireValid(result.db == "ok","记录数据库未就绪")
        let _: Empty = try await request("stats/summary",retry:false)
    }
    func request<T: Decodable & Sendable>(_ path: String, body: (any Encodable & Sendable)? = nil, retry: Bool = true) async throws -> T {
        guard !config.base.isEmpty, let url = URL(string:config.base+"/"+path), url.scheme == "https", url.host != nil else { throw Problem("API 地址无效") }
        var req = URLRequest(url:url)
        if path != "health" {
            try requireValid(!secret.isEmpty && secret.utf8.allSatisfy { (33...126).contains($0) },"同步授权不可用，本机记录已保留")
            req.setValue(secret,forHTTPHeaderField:"X-Api-Key")
            req.setValue(config.owner,forHTTPHeaderField:"X-Owner-Key")
            req.setValue(device,forHTTPHeaderField:"X-Device-Id")
        }
        if let body {
            req.httpMethod = "POST"
            req.httpBody = try JSONEncoder().encode(body)
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        }
        let waits = retry ? [2,5,15,15] : []
        for attempt in 0...waits.count {
            try Task.checkCancellation()
            do {
                let (data,response) = try await session.data(for:req)
                guard let http = response as? HTTPURLResponse else { throw Problem("服务器响应无效") }
                if (http.statusCode == 429 || http.statusCode >= 500) && attempt < waits.count {
                    let seconds = Int(http.value(forHTTPHeaderField:"Retry-After") ?? "") ?? 0
                    try await Task.sleep(for:.seconds(min(60,max(seconds,waits[attempt]))))
                    continue
                }
                let decoder = JSONDecoder()
                guard let status = try? decoder.decode(Status.self,from:data) else {
                    throw Problem("记录服务响应异常（HTTP \(http.statusCode)）")
                }
                guard status.code == 0 && http.statusCode == 200 else {
                    let failed = try? decoder.decode(Envelope<QuotaReply>.self,from:data)
                    throw Problem(status.msg.redacted,"api",status:http.statusCode,code:status.code,
                                  rejectedAccount:failed?.data.client_account_id)
                }
                return try decoder.decode(Envelope<T>.self,from:data).data
            } catch let error as URLError {
                switch error.code {
                case .cancelled: throw CancellationError()
                case .serverCertificateUntrusted, .serverCertificateHasBadDate, .secureConnectionFailed,
                     .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot:
                    throw Problem("服务器证书校验失败")
                default:
                    if attempt == waits.count { throw Problem(error.code == .timedOut ? "连接超时" : "无法连接记录服务，请检查网络") }
                    try await Task.sleep(for:.seconds(waits[attempt]))
                }
            }
        }
        throw Problem("同步未完成")
    }
}
