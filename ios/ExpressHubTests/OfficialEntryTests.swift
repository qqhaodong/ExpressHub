import XCTest
import WebKit
import Network
@testable import ExpressHub

/// Public HTTPS navigation only, no login, order content or persistent website data.
@MainActor
final class OfficialEntryTests: XCTestCase {
    private func checkEntry(_ channel: String, alternate: Bool) async throws {
        let flag = URL.documentsDirectory.appending(path:"check-public-entry")
        try XCTSkipUnless(FileManager.default.fileExists(atPath:flag.path),"仅在专用模拟器显式启用")
        #if targetEnvironment(simulator)
        let network = (try? String(contentsOf:flag,encoding:.utf8))?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        let doh = network == "doh"
        if doh {
            let url = try XCTUnwrap(URL(string:"https://dns.google/dns-query"))
            NWParameters.PrivacyContext.default.requireEncryptedNameResolution(true,
                fallbackResolver:.https(url,serverAddresses:[.hostPort(host:"8.8.8.8",port:443)]))
        }
        defer { if doh { NWParameters.PrivacyContext.default.requireEncryptedNameResolution(false,fallbackResolver:nil) } }
        #endif
        let site = try XCTUnwrap(Site.load()[channel])
        let page = OrderPage(site)
        defer { page.close() }
        #if targetEnvironment(simulator)
        // Only a disposable, unauthenticated WebKit test instance can use this option.
        if let raw = UInt16(network), raw > 1024, let port = NWEndpoint.Port(rawValue:raw) {
            let endpoint = NWEndpoint.hostPort(host:"127.0.0.1",port:port)
            page.view.configuration.websiteDataStore.proxyConfigurations = [ProxyConfiguration(httpCONNECTProxy:endpoint,tlsOptions:nil)]
        }
        #endif
        page.load(alternate ? site.alternative : site.orders)
        // A committed document may immediately start a second navigation (SSO).
        // Require the final origin to remain ready for two seconds.
        var stable = 0
        var origin = ""
        for _ in 0..<250 {
            try await Task.sleep(for:.milliseconds(200))
            if page.loadError != nil { break }
            if !page.loading && page.verifiedNavigation && site.allows(page.view.url) {
                stable = origin == page.host ? stable + 1 : 1
                origin = page.host
                if stable >= 10 { break }
            } else { stable = 0 }
        }
        print("Public entry diagnostic",channel,page.host,page.failedOrigin,page.status)
        if let error = page.loadError { throw error }
        guard stable >= 10 && page.verifiedNavigation && site.allows(page.view.url) else { throw Problem("官方 HTTPS 页面未完成加载") }
        if let url = page.view.url,site.allows(url),let host = url.host {
            print("Official public entry",host)
            let evidence = XCTAttachment(string:"官方公开入口 · \(host) · 无授权操作")
            evidence.name = "页面域名"
            evidence.lifetime = .keepAlways
            add(evidence)
        }
    }
    func testJD() async throws { try await checkEntry("jd",alternate:false) }
    func testPDD() async throws { try await checkEntry("pdd",alternate:false) }
    func testTaobao() async throws { try await checkEntry("taobao",alternate:false) }
}
