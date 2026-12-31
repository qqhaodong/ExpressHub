import XCTest
import SwiftUI
import WebKit
@testable import ExpressHub

@MainActor
final class ContractTests: XCTestCase {
    private let account = Account(client_account_id:"a",channel:"jd",remark_name:"家里",platform_uid:"stable",phone_tail:"0022")
    private func sample(_ file: String) throws -> Data {
        let uri = try XCTUnwrap(Bundle(for:Self.self).url(forResource:file,withExtension:"json"))
        return try Data(contentsOf:uri)
    }
    private func cases(_ key: String) throws -> [[String]] {
        let json = try JSONSerialization.jsonObject(with:sample("rules")) as? [String:[[Any]]]
        return try XCTUnwrap(json?[key]).map { $0.map { v in
            if v is NSNull { return "null" }
            return String(describing:v)
        } }
    }
    func testRefreshPlan() throws {
        let list = ["jd","taobao","pdd"].flatMap { channel in
            (0..<3).map { slot in Account(client_account_id:channel+String(slot),channel:channel) }
        }
        let now = ContinuousClock.now
        var plan = RefreshPlan(list,start:now)
        XCTAssertEqual(Set(plan.order.prefix(3).map(\.channel)).count,3)
        XCTAssertEqual(plan.order.count,9)
        XCTAssertEqual(plan.slot("jd",now:now),now)
        XCTAssertEqual(plan.slot("jd",now:now),now + .milliseconds(450))
        XCTAssertEqual(plan.slot("taobao",now:now),now)
        XCTAssertEqual(plan.timeout(from:now),.seconds(15))
        XCTAssertEqual(plan.timeout(from:now + .seconds(17)),.seconds(1))
        XCTAssertEqual(plan.timeout(from:now + .seconds(19)),.zero)
    }
    func testClassification() throws {
        for row in try cases("status") { XCTAssertEqual(Rules.classify(row[0],row[1],row[2]),row[3],row.joined()) }
        for row in try cases("flow") { XCTAssertEqual(Rules.transition(row[0],row[1]),row[2]) }
        for row in try cases("carriers") { XCTAssertEqual(Rules.company(row[0]),row[1]) }
        for row in try cases("pull") {
            let distance = Rules.pull(try XCTUnwrap(Double(row[0])))
            XCTAssertEqual(distance,try XCTUnwrap(Double(row[1])),accuracy:0.01)
            XCTAssertEqual(distance > Double(T.motionRefreshThresholdPt),["true","1"].contains(row[2]))
        }
    }
    func testExtractRecipientOnly() throws {
        for row in try cases("recipient") { XCTAssertEqual(Rules.traceTail(row[0]),row[1],row[0]) }
    }
    func testPhoneAndSecrets() throws {
        for row in try cases("phone") {
            if row[1] == "null" { XCTAssertThrowsError(try Rules.phone(row[0])) }
            else { XCTAssertEqual(try Rules.phone(row[0]),Tail(digits:row[1],mask:row[2])) }
        }
        XCTAssertEqual("13812340037 · 138****0037".redacted,"尾号0037 · 尾号0037")
        XCTAssertFalse("pt_key=secret".redacted.contains("secret"))
        XCTAssertThrowsError(try Rules.code(" "))
        XCTAssertThrowsError(try Rules.code(String(repeating:"1",count:21)))
        XCTAssertThrowsError(try Rules.tracking("12 34"))
        var p = try Rules.manual(Manual(tracking:" SF 123456 ",code:"A-8",phone:"13812340037"))
        XCTAssertEqual(p.tracking_no,"SF123456")
        // "138" can legitimately occur in a fractional timestamp. Inspect the actual recipient fields.
        p.updated_at = "2026-12-30T18:59:25.138Z"
        let encoded = try JSONEncoder().encode(p)
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with:encoded) as? [String:Any])
        XCTAssertEqual(fields["phone_tail"] as? String,"0037")
        XCTAssertEqual(fields.keys.filter { $0.contains("phone") },["phone_tail"])
        let body = String(decoding:encoded,as:UTF8.self)
        XCTAssertFalse(body.contains("1381234"))
        XCTAssertFalse(body.contains("138****"))
        p.title = "联系人 13812340037"
        XCTAssertFalse(p.shareText.contains("138"))
    }
    func testGroupAndFilter() throws {
        var db = Ledger()
        try db.bind(account)
        try db.ingest("a",[Shipment(tracking:"JD0013377",status:"已到驿站",location:"菜鸟驿站",phone:"0037")])
        try db.manual(Manual(tracking:"SF0013378",code:"F-33",phone:"13812340037"))
        let h = db.hub
        for row in try cases("groups") {
            let groups = Rules.group(h.visible,row[0],h.phones)
            XCTAssertEqual(groups.first?.title,"手动添加的单号")
            XCTAssertEqual(groups.last?.title,row[1])
            XCTAssertEqual(groups.last?.children.first?.title ?? "",row[2])
            XCTAssertTrue(try XCTUnwrap(groups.last).codes.contains("缺码"))
        }
        XCTAssertEqual(h.selected("pending",Filter(channel:["jd"],account:["a"],tail:["0037"],query:"133")).count,1)
        XCTAssertTrue(h.selected("pending",Filter(account:["b"])).isEmpty)
        try db.store(PhoneProfile(phone_tail:"0037",remark:"家人",hidden:1))
        XCTAssertTrue(db.hub.tails.isEmpty)
        XCTAssertEqual(db.hub.visible.count,2)
        XCTAssertEqual(Rules.group(db.hub.visible,"phone_then_loc",db.hub.phones).last?.title,"家人 0037")
    }
    func testFiveHundredCachedRows() throws {
        var h = Hub()
        for i in 0..<500 {
            let manual = i % 13 == 0
            var p = Parcel(client_pkg_id:String(i),tracking_no:"EH"+String(800000+i),
                           location_name:"地点"+String(i%11),phone_tail:String(1000+i%17))
            p.channel = manual ? "manual" : "jd"
            p.source_type = manual ? "manual" : "channel"
            p.status_category = "pending"
            p.updated_at = stamp(Date(timeIntervalSince1970:Double(1_800_000_000 + i*299%500)))
            h.parcels[p.id] = p
        }
        let order = ["loc_then_phone","phone_then_loc","flat"]
        var samples = [Double]()
        for step in 0..<24 {
            let start = DispatchTime.now().uptimeNanoseconds
            let groups = Rules.group(h.selected("pending"),order[step % 3],h.phones)
            let duration = DispatchTime.now().uptimeNanoseconds - start
            XCTAssertEqual(Set(groups.flatMap(\.items).map(\.id)).count,500)
            XCTAssertEqual(groups.first?.items.count,39)
            if step >= 3 { samples.append(Double(duration)/1e6) }
        }
        samples.sort()
        print("ExpressHubBench 500 parcels x 21 p50=\(samples[10]) p95=\(samples[19]) max=\(samples[20]) ms")
    }
    func testCorrectionSurvivesRefreshAndCanRestoreWaybill() throws {
        var db = Ledger()
        try db.bind(account)
        var shipment = Shipment(tracking:"JD1001223",status:"派送中",phone:"138****0037")
        try db.ingest("a",[shipment])
        let id = try XCTUnwrap(db.hub.visible.first?.id)
        XCTAssertThrowsError(try db.correct(id,"888"))
        try db.correct(id,"13812340099")
        XCTAssertEqual(db.hub.local["mask/0099"],"138****0099")
        try db.ingest("a",[shipment])
        XCTAssertEqual(try db.parcel(id).phone_tail,"0099")
        XCTAssertEqual(db.hub.local["original/"+id],"0037")
        try db.correct(id,"0037")
        XCTAssertNil(db.hub.local["correct/"+id])
        shipment.phone = "0102"
        try db.ingest("a",[shipment])
        XCTAssertEqual(try db.parcel(id).phone_tail,"0102")
    }
    func testNestedShipmentsAndRepeatedTraceRows() throws {
        let input = try sample("shipments")
        let rows = Logistics.parse(input)
        let items = Dictionary(uniqueKeysWithValues:rows.map { ($0.tracking,$0) })
        XCTAssertEqual(items.count,6)
        XCTAssertEqual(items["YT700001"]?.courier,"圆通速递")
        XCTAssertTrue(items["YT700001"]?.traces.first?.contains("驿站代收") == true)
        XCTAssertEqual(items["SF700002"]?.phone,"5678")
        XCTAssertEqual(items["SF700002"]?.title,"组合包裹乙")
        XCTAssertEqual(items["SF700002"]?.status,"派送中")
        XCTAssertEqual(items["JD700003"]?.traces.count,2)
        XCTAssertTrue(items["JD700003"]?.traces.first?.contains("本人已签收") == true)
        XCTAssertEqual(items["JD700004"]?.traces.count,1)
        XCTAssertEqual(items["ST700005"]?.code,"")
        XCTAssertEqual(items["ST700006"]?.code,"Z-9")
        XCTAssertFalse(String(describing:rows).has("13912345|13823450|NOT-A|OTHER|4070301"))
        var db = Ledger()
        try db.bind(account)
        XCTAssertEqual(try db.ingest("a",rows).dropped,1)
        XCTAssertEqual(db.hub.selected("pending").first { $0.tracking_no == "YT700001" }?.phone_tail,"9911")
        XCTAssertEqual(db.hub.selected("transit").count,3)
    }
    func testBaselineManualCodeAndArchive() throws {
        let rows = Logistics.parse(try sample("logistics"))
        XCTAssertEqual(rows.count,3)
        var db = Ledger()
        try db.bind(account)
        let result = try db.ingest("a",rows)
        XCTAssertEqual(result.dropped,1)
        XCTAssertEqual(db.hub.selected("picked").count,0)
        let p = try XCTUnwrap(db.hub.selected("pending").first)
        XCTAssertEqual(p.phone_tail,"0037")
        XCTAssertEqual(p.is_baseline,1)
        try db.code(p.id,"MY-001")
        try db.ingest("a",rows)
        XCTAssertEqual(try db.parcel(p.id).pickup_code,"MY-001")
        let receipt = stamp()
        try db.ingest("a",[Shipment(tracking:p.tracking_no,status:"本人已签收",pickedAt:receipt)])
        let archived = try XCTUnwrap(db.hub.archive(p.id))
        XCTAssertEqual(archived.picked_at,receipt)
        XCTAssertEqual(archived.time_source,"platform")
        XCTAssertEqual(archived.picked_source,"auto")
        try db.ingest("a",rows)
        XCTAssertEqual(db.hub.selected("picked").count,1)
        try db.undo(p.id)
        XCTAssertEqual(db.hub.pickups[p.id]?.deleted,1)
        XCTAssertTrue(try db.parcel(p.id).pending)
        try db.report("a",Failure(reason:"timeout",detail:"超时"),0,15000,"pull")
        XCTAssertEqual(db.hub.visible.count,2)
        XCTAssertNotNil(db.hub.error("a"))
        XCTAssertThrowsError(try db.ingest("a",[]))
        try db.ingest("a",rows)
        XCTAssertNil(db.hub.error("a"))
    }
    func testManualUndoAndAccountLimit() throws {
        var d = Ledger()
        try d.bind(account)
        XCTAssertThrowsError(try d.bind(account))
        for i in 2...3 { try d.bind(Account(client_account_id:String(i),channel:"jd",platform_uid:"uid\(i)")) }
        XCTAssertThrowsError(try d.bind(Account(client_account_id:"4",channel:"jd",platform_uid:"uid4")))
        try d.unbind("a")
        XCTAssertEqual(d.hub.active.count,2)
        let manual = Manual(tracking:"SF090002",atStation:false,phone:"0011")
        let p = try d.manual(manual)
        XCTAssertThrowsError(try d.manual(manual))
        try d.pick(p.id)
        try d.undo(p.id)
        XCTAssertTrue(try d.parcel(p.id).pending)
        try d.code(p.id,"C-888")
        try d.pick(p.id)
        try d.manual(Manual(tracking:"JD090001",atStation:false))
        try d.clearArchive()
        XCTAssertTrue(d.hub.pickups.isEmpty)
        XCTAssertEqual(d.hub.visible.count,1)
        XCTAssertEqual(d.hub.parcels.count,2)
    }
    func testHeartbeatRespectsThrottleAndClockReset() {
        let time = Date(timeIntervalSince1970:1_800_000_000)
        XCTAssertTrue(heartbeatDue(nil,at:time))
        XCTAssertTrue(heartbeatDue("1",at:time))
        XCTAssertTrue(heartbeatDue(stamp(time.addingTimeInterval(1)),at:time))
        XCTAssertFalse(heartbeatDue(stamp(time.addingTimeInterval(-599)),at:time))
        XCTAssertTrue(heartbeatDue(stamp(time.addingTimeInterval(-600)),at:time))
    }
    func testQuotaHoldsOnlyRejectedAccountAndPair() throws {
        var d = Ledger()
        try d.bind(account)
        try d.bind(Account(client_account_id:"b",channel:"jd",platform_uid:"another"))
        try d.ingest("a",[Shipment(tracking:"JD000333",status:"在途")])
        let id = try XCTUnwrap(d.hub.visible.first?.id)
        try d.pick(id)
        try d.report("a",nil,1,73,"manual")
        try d.report("b",nil,0,55,"manual")
        try d.manual(Manual(tracking:"SF008826",code:"12"))
        d.local("quota/a","1")
        XCTAssertEqual(d.hub.active.map(\.id),["b"])
        XCTAssertEqual(d.hub.waitingForSlot.map(\.id),["a"])
        let sent = Batch(d.hub,blocked:["a"]).changes
        XCTAssertEqual(sent.channel_accounts?.map(\.id),["b"])
        XCTAssertEqual(sent.sync_logs?.map(\.account_client_id),["b"])
        XCTAssertEqual(sent.packages?.map(\.tracking_no),["SF008826"])
        XCTAssertNil(sent.pickup_records)
        XCTAssertEqual(Batch(d.hub).changes.pickup_records?.map(\.id),[id])
        try d.unbind("a")
        XCTAssertTrue(d.hub.waitingForSlot.isEmpty)
        XCTAssertEqual(d.hub.selected("picked").count,1)
    }
    func testLateFailureUsesOriginalAccountAfterAlias() throws {
        var db = Ledger()
        try db.bind(account)
        let sent = Batch(db.hub)
        try db.report("a",Failure(reason:"timeout",detail:"超时"),0,15000,"pull")
        let receipt = Receipt(saved_ids:[:],saved_counts:[:],account_aliases:["a":"original"],reconciled:Changes())
        try db.acknowledge(sent,receipt)
        XCTAssertEqual(db.hub.logs.values.first?.account_client_id,"original")
        XCTAssertEqual(Batch(db.hub).changes.sync_logs?.count,1)
        XCTAssertNil(db.hub.accounts["a"])
    }
    func testRetainsConcurrentEditWhenPushReturns() throws {
        var db = Ledger()
        let p = try db.manual(Manual(tracking:"JD000879",code:"123"))
        let sent = Batch(db.hub)
        try db.code(p.id,"456")
        let response = Receipt(saved_ids:["packages":[p.id]],saved_counts:[:],account_aliases:[:],reconciled:Changes())
        try db.acknowledge(sent,response)
        _ = try db.apply(Changes(packages:[p]), credentials:[])
        XCTAssertEqual(db.hub.dirty.count,1)
        XCTAssertEqual(db.hub.parcels[p.id]?.pickup_code,"456")
    }
    func testSQLiteReopenAndRollback() async throws {
        let parent = URL.temporaryDirectory.appending(path:uuid(),directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:parent,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:parent) }
        let path = parent.appending(path:"records.sqlite")
        var db: Database? = try Database(override:path)
        let (_,id) = try await XCTUnwrap(db).change("A") { d in try d.manual(Manual(tracking:"JD001002",code:"A")).id }
        do {
            _ = try await XCTUnwrap(db).change("A") { d -> Void in
                try d.pick(id)
                throw Problem("rollback")
            }
            XCTFail("should rollback")
        } catch { XCTAssertEqual(error.localizedDescription,"rollback") }
        db = nil
        let reopened = try Database(override:path)
        let new = try await reopened.snapshot("B")
        XCTAssertTrue(new.visible.isEmpty)
        let original = try await reopened.snapshot("A")
        XCTAssertEqual(original.selected("pending").count,1)
        XCTAssertEqual(original.dirty.count,1)
    }
    func testBuildProfilesUseDifferentCredentialStores() throws {
        if Connection.bundled {
            XCTAssertTrue(Connection().base.hasPrefix("https://"))
            XCTAssertEqual(try Connection.parse(secureAPI, "default").base, secureAPI)
            XCTAssertEqual(Vault().service, "com.expresshub.app.credentials.v1")
            XCTAssertEqual(Connection().scope, digest("express-production|default"))
            for name in ["express_ca", "express_server"] {
                XCTAssertNotNil(Bundle.main.url(forResource:name,withExtension:"der"))
            }
        } else {
            XCTAssertTrue(Connection().base.isEmpty)
            XCTAssertNotEqual(Vault().service, "com.expresshub.app.credentials.v1")
            XCTAssertNil(Bundle.main.url(forResource:"LocalService",withExtension:"plist"))
            for name in ["express_ca", "express_server"] {
                XCTAssertNil(Bundle.main.url(forResource:name,withExtension:"der"))
            }
        }
    }
    func testKeychainAndOriginIsolation() throws {
        let vault = Vault("com.expresshub.tests."+uuid())
        defer { try? vault.session("s","1",nil) }
        try vault.session("s","1",Data("cookie-one".utf8))
        XCTAssertNil(try vault.session("s","2"))
        XCTAssertNil(try vault.session("other","1"))
        XCTAssertEqual(try vault.session("s","1"),Data("cookie-one".utf8))
        let site = try XCTUnwrap(Site.load()["jd"])
        let auth = try XCTUnwrap(Site.load()["taobao"])
        XCTAssertTrue(auth.allows(URL(string:"https://auth.alipay.com/")))
        XCTAssertFalse(auth.readable(URL(string:"https://auth.alipay.com/")))
        XCTAssertFalse(site.allows(URL(string:"https://jd.com.invalid/")))
        XCTAssertFalse(site.allows(URL(string:"http://wqs.jd.com/")))
        XCTAssertThrowsError(try Connection.parse("https://key@example.net", "default"))
        XCTAssertThrowsError(try Connection.parse("http://example.net", "default"))
        XCTAssertEqual(try Connection.parse("https://EXAMPLE.net:8443/","").base,"https://example.net:8443/api/v1")
        XCTAssertThrowsError(try Connection.parse("",""))
        XCTAssertThrowsError(try Connection.parse("https://example.net/?token=q",""))
        XCTAssertThrowsError(try Connection.parse("https://example.net:99999",""))
        XCTAssertNotEqual(try Connection.parse("https://example.net","").scope,Connection().scope)
    }
    func testWebKitDataStoresAndRenderedReader() async throws {
        let site = Site(orders:"https://shop.invalid/order/list",alternative:"https://shop.invalid/orders",
                        home:"https://shop.invalid/",domains:["shop.invalid"],identity:["profile"],pkg:"test",scheme:"test://")
        let first = OrderPage(site), second = OrderPage(site)
        defer { first.close(); second.close() }
        let c = StoredCookie("profile","test-one","shop.invalid")
        await first.setup(LoginSession(target:site.orders,cookies:[c]))
        let secondCookies = await second.view.configuration.websiteDataStore.httpCookieStore.allCookies()
        XCTAssertTrue(secondCookies.isEmpty)
        let html = """
        <html><head>
        <script>window.__INITIAL_STATE__ = {"waybillCode":"JD0013377","skuName":"同单摘要","statusName":"派送中"};</script>
        </head><body>物流详情<br>京东物流<br>运单号：JD0013377<br>驿站代收<br>取件码：8-123<br>尾号：0037</body></html>
        """
        first.view.loadHTMLString(html,baseURL:URL(string:site.orders))
        for _ in 0..<100 where !first.verifiedNavigation { try await Task.sleep(for:.milliseconds(80)) }
        let result = try await first.confirm("jd",imported:false)
        XCTAssertEqual(result.identity,digest("jd|test-one"))
        XCTAssertEqual(result.rows.count,1)
        XCTAssertEqual(result.rows.first?.title,"同单摘要")
        XCTAssertTrue(result.rows.first?.traces.contains("驿站代收") == true)
        XCTAssertEqual(result.rows.first?.code,"8-123")
        XCTAssertEqual(result.rows.first?.phone,"0037")
    }
}

extension ContractTests {
    func testAuthenticatedEmptyOrdersAreDistinctFromParseFailures() throws {
        XCTAssertTrue(OrderPage.emptyConfirmed("empty","metrics:1:0:11001110001"))
        for marker in ["metrics:1:0:01001110001","metrics:1:1:11001110001","metrics:1:0:11101110001",
                       "metrics:1:0:11001111001","metrics:1:0:11001110101","captcha","network"] {
            XCTAssertFalse(OrderPage.emptyConfirmed("empty",marker))
        }
        XCTAssertFalse(OrderPage.emptyConfirmed("loading","metrics:1:0:11001110001"))
        var db = Ledger()
        try db.bind(account)
        XCTAssertThrowsError(try db.applyRead(account,.shipments([])))
        let empty = try db.applyRead(account,.verifiedEmpty)
        XCTAssertEqual(empty.count,0)
        XCTAssertEqual(empty.dropped,0)
        XCTAssertTrue(db.hub.parcels.isEmpty && db.hub.pickups.isEmpty)
        XCTAssertNotNil(try db.account("a").last_sync_at)
        XCTAssertEqual(db.hub.local["summary/a"],"官方待收货列表为空")
        var other = account
        other.platform_uid = "other"
        XCTAssertThrowsError(try db.applyRead(other,.verifiedEmpty))
        let prior = Shipment(tracking:"JD1000555",status:"已揽收")
        _ = try db.applyRead(account,.shipments([prior]))
        let old = try db.account("a").last_sync_at
        XCTAssertThrowsError(try db.applyRead(account,.verifiedEmpty))
        XCTAssertEqual(try db.account("a").last_sync_at,old)
        XCTAssertEqual(db.hub.selected("transit").count,1)
        XCTAssertNil(db.hub.local["summary/a"])
        XCTAssertTrue(db.hub.pickups.isEmpty)
    }
}

extension ContractTests {
    private func loadDocument(_ page:OrderPage, _ base:String, _ content:String) async throws {
        page.view.loadHTMLString("<html><head><meta charset=utf-8></head><body>"+content+"</body></html>",baseURL:try XCTUnwrap(URL(string:base)))
        for _ in 0..<120 where !page.verifiedNavigation { try await Task.sleep(for:.milliseconds(40)) }
        XCTAssertTrue(page.verifiedNavigation)
    }

    func testMobileOrderTabsAndSafeNavigation() async throws {
        let site = try XCTUnwrap(Site.load()["jd"])
        let page = OrderPage(site)
        defer { page.close() }
        let entry = "https://o.m.jd.com/list"
        XCTAssertEqual(site.target(try XCTUnwrap(URL(string:entry+"?source=test"))),entry)
        try await loadDocument(page,entry,"""
            <div>全部</div><div>待付款</div>
            <div role="button" aria-label="待收货" onclick="this.setAttribute('aria-selected','true'); document.getElementById('details').textContent='没有相关订单'">
            <span aria-hidden="true">待收货</span></div>
            <div id="details">已完成</div>
            <div id="old-list"><button aria-label="确认收货">查看物流</button>
            <a href="https://o.m.jd.com/track/confirm">查看物流</a>
            <button disabled>查看物流</button></div>
            <div aria-hidden="true">待收货</div>
            """)
        let list = try await page.surface()
        let blocked = try await page.surface("detail")
        let tab = try await page.surface("filter")
        let state = try await page.surface()
        let summary = try await page.surface("summary")
        XCTAssertEqual(list,"list:1:0")
        XCTAssertEqual(blocked,"blocked")
        XCTAssertEqual(tab,"filtered")
        XCTAssertEqual(state,"empty")
        XCTAssertFalse(OrderPage.emptyConfirmed(state,summary),"旧列表尚未清空，不能把矛盾信号判为无订单")
        _ = try await page.view.evaluateJavaScript("document.getElementById('old-list').remove()")
        let settled = try await page.surface()
        let settledSummary = try await page.surface("summary")
        XCTAssertTrue(OrderPage.emptyConfirmed(settled,settledSummary),"\(settled) \(settledSummary)")
        for link in ["https://o.m.jd.com/track?op=receive","https://o.m.jd.com/track?redirect=other",
                     "https://example.invalid/track","https://o.m.jd.com/payment/track","https://o.m.jd.com/track/confirm",
                     "https://pages-g.m.taobao.com/logistics","http://o.m.jd.com/track"] {
            XCTAssertFalse(site.logisticsDetail(try XCTUnwrap(URL(string:link))))
        }
    }
}

extension ContractTests {
    func testMobileWaybillLabelsAndBaseline() async throws {
        let site = try XCTUnwrap(Site.load()["taobao"])
        let entry = "https://pages-g.m.taobao.com/logistics/detail"
        let cookie = StoredCookie("unb","unit-user",".taobao.com")
        let testAccount = Account(client_account_id:"tb",channel:"taobao",platform_uid:digest("taobao|unit-user"))
        var db = Ledger()
        try db.bind(testAccount)
        let data = [
            ("快递单号：TBX000011","已签收","您已在驿站完成取件","驿站代收","picked"),
            ("申通快递，单号：TBX000022","已签收","驿站代收，请凭码取件","派送中","pending"),
            ("顺丰速运 单号 SF000033","派送中","快递员正在派送","已揽收","transit")
        ]
        for (label,status,newest,older,kind) in data {
            let page = OrderPage(site)
            defer { page.close() }
            await page.setup(LoginSession(target:entry,cookies:[cookie]))
            try await loadDocument(page,entry,"""
                <div>物流详情</div><div aria-label="\(label)">复制</div><div aria-label="复制快递单号">复制</div>
                <div aria-label="\(status)">\(status)</div><div aria-label="\(newest)">\(newest)</div>
                <div aria-label="\(older)">\(older)</div><div aria-hidden="true" aria-label="快递单号：HIDDEN003">隐藏</div>
                <div aria-label="京东物流 订单号：ORD000022">其它编号</div>
                <div aria-label="验证码012345 快递单号：HIDDEN009">无关内容</div>
                """)
            let surface = try await page.surface()
            XCTAssertEqual(surface,"detail")
            let result = try await page.confirm("taobao",imported:false)
            XCTAssertEqual(result.identity,testAccount.platform_uid)
            XCTAssertEqual(result.rows.count,1)
            let row = try XCTUnwrap(result.rows.first)
            XCTAssertTrue(label.contains(row.tracking))
            XCTAssertEqual(Rules.classify(row.status,row.traces.joined(separator:"\n"),row.code),kind)
            let imported = try db.applyRead(testAccount,.shipments(result.rows))
            XCTAssertEqual(imported.dropped,kind == "picked" ? 1 : 0)
        }
        XCTAssertEqual(db.hub.selected("transit").count,1)
        XCTAssertEqual(db.hub.selected("pending").count,1)
        XCTAssertTrue(db.hub.pickups.isEmpty)
    }
}

extension ContractTests {
    func testWebSessionRefreshRespectsSignInAndAccountBoundaries() throws {
        let site = try XCTUnwrap(Site.load()["taobao"])
        let target = "https://h5.m.taobao.com/awp/mtb/olist.htm"
        let account = Account(client_account_id:"client",channel:"taobao",platform_uid:digest("taobao|sample-1"))
        let original = StoredCookie("unb","sample-1",".taobao.com")
        let extra = StoredCookie("state","refreshed","h5.m.taobao.com")
        let wrong = StoredCookie("unb","sample-2",".taobao.com")
        let anotherSite = StoredCookie("other","sample","mobile.invalid")
        let initial = try JSONEncoder().encode(LoginSession(target:target,cookies:[original]))
        let vault = Vault("com.expresshub.tests.cookies."+uuid())
        defer { try? vault.session("test",account.id,nil) }
        try vault.session("test",account.id,initial)
        XCTAssertThrowsError(try vault.renew("test",account,site,expected:initial,cookies:[wrong]))
        XCTAssertThrowsError(try vault.renew("test",account,site,expected:initial,cookies:[original,anotherSite]))
        XCTAssertTrue(try vault.session("test",account.id) == initial)
        XCTAssertTrue(try vault.renew("test",account,site,expected:initial,cookies:[original,extra]))
        let saved = try XCTUnwrap(vault.session("test",account.id))
        let fresh = try JSONDecoder().decode(LoginSession.self,from:saved)
        XCTAssertTrue(fresh.cookies.contains(extra))
        XCTAssertEqual(fresh.target,target)
        XCTAssertFalse(try vault.renew("test",account,site,expected:initial,cookies:[original]))
        XCTAssertFalse(try vault.renew("test",account,site,expected:saved,cookies:[extra,original]))
        XCTAssertTrue(try vault.session("test",account.id) == saved)
        XCTAssertNil(try vault.session("other",account.id))
        XCTAssertNil(try vault.session("test","second"))
        let sibling = try XCTUnwrap(URL(string:"https://pages-g.m.taobao.com/logistics"))
        XCTAssertTrue(original.matches(sibling))
        XCTAssertFalse(extra.matches(sibling))
        try vault.session("test",account.id,nil)
        XCTAssertFalse(try vault.renew("test",account,site,expected:saved,cookies:[original]))
        XCTAssertNil(try vault.session("test",account.id))
    }
}

extension ContractTests {
    func testRefreshTagsKeepNamesTogetherOnPhone() throws {
        let names = ["淘宝 · 主号","京东 · 主号","拼多多 · 家里常用收货账号","1688 · 工作室",
                     "抖音 · 主号","淘宝 · 备用","京东 · 公司","拼多多 · 备用"]
        let states = ["running","ok","running","idle","fail","idle","idle","ok"]
        let flow = RefreshTagFlow()
        let sizes: [CGSize] = try names.enumerated().map { i, name in
            let normal = ImageRenderer(content:RefreshAccountTag(name:name,status:states[i]))
            let running = ImageRenderer(content:RefreshAccountTag(name:name,status:"running"))
            let dimensions = try XCTUnwrap(normal.uiImage?.size)
            let other = try XCTUnwrap(running.uiImage?.size)
            XCTAssertEqual(dimensions.height,other.height)
            XCTAssertEqual(dimensions.width,other.width,accuracy:1)
            return dimensions
        }
        let single = try XCTUnwrap(sizes.first)
        let two = Array(sizes.prefix(2))
        let exact = two[0].width + flow.spacing + two[1].width
        XCTAssertEqual(flow.arrangement(two,width:exact).size.height,single.height)
        XCTAssertGreaterThan(flow.arrangement(two,width:exact-1).size.height,single.height)
        XCTAssertEqual(flow.arrangement([],width:280).size,.zero)
        for screen in [320,375,390,402,430] {
            let width = CGFloat(screen) - 56
            let plan = flow.arrangement(sizes,width:width)
            XCTAssertEqual(plan.frames.count,names.count)
            XCTAssertEqual(plan.frames[0].minY,plan.frames[1].minY)
            XCTAssertGreaterThan(plan.frames.last!.minY,0)
            for (i,box) in plan.frames.enumerated() {
                XCTAssertGreaterThanOrEqual(box.width,sizes[i].width)
                XCTAssertLessThanOrEqual(box.maxX,width)
                XCTAssertEqual(box.height,single.height)
                for previous in plan.frames.prefix(i) { XCTAssertFalse(box.intersects(previous)) }
            }
            let row = RefreshTagFlow {
                ForEach(names.indices,id:\.self) { i in RefreshAccountTag(name:names[i],status:states[i]) }
            }.frame(width:width,alignment:.leading)
            let actual = try XCTUnwrap(ImageRenderer(content:row).uiImage)
            XCTAssertEqual(actual.size.height,plan.size.height,accuracy:1)
        }
        let screenshot = ImageRenderer(content:VStack(alignment:.leading,spacing:18) {
            ForEach([2,8],id:\.self) { count in
                let ids = Array(0..<count).map(String.init)
                let job = Refresh(trigger:"pull",names:Dictionary(uniqueKeysWithValues:zip(ids,names)),
                                  result:Dictionary(uniqueKeysWithValues:zip(ids,states)),active:true)
                ProgressPanel(job:job)
            }
        }.padding(14).frame(width:390).background(T.neutralBgPage).environment(\.colorScheme,.light))
        screenshot.scale = 3
        let proof = XCTAttachment(image:try XCTUnwrap(screenshot.uiImage))
        proof.name = "Account tags 390pt"
        proof.lifetime = .keepAlways
        add(proof)
    }
}

extension ContractTests {
    func testSuccessfulOrdersDoNotOverwriteCachedShipmentsOnDetailTimeout() throws {
        var store = Ledger()
        _ = try store.bind(account)
        let initial = Shipment(tracking:"JD0123456",status:"运输中")
        _ = try store.applyRead(account,.shipments([initial]))
        let before = store.hub.parcels
        let stamp = try store.account(account.id).last_sync_at
        let timeout = Failure(reason:"timeout",detail:"网络超时")
        try store.report(account.id,timeout,0,15000,"manual")
        XCTAssertEqual(store.hub.error(account.id)?.reason,"timeout")
        try store.report(account.id,timeout,0,15000,"manual",ordersRead:true)
        XCTAssertNil(store.hub.error(account.id))
        XCTAssertEqual(store.hub.detailNotice(account.id),"物流详情加载超时")
        XCTAssertTrue(store.hub.hasStaleData(account.id))
        XCTAssertEqual(store.hub.parcels,before)
        XCTAssertEqual(try store.account(account.id).last_sync_at,stamp)
        XCTAssertEqual(try store.account(account.id).status,"bound")
        XCTAssertTrue(store.hub.logs.values.contains { $0.fail_message.contains("订单读取成功") && $0.result_status == "fail" })
        _ = try store.applyRead(account,.shipments([initial]))
        XCTAssertFalse(store.hub.hasStaleData(account.id))
        try store.report(account.id,Failure(reason:"cookie_expired",detail:"请重新登录"),0,250,"manual",ordersRead:true)
        XCTAssertEqual(store.hub.error(account.id)?.reason,"cookie_expired")
        XCTAssertEqual(try store.account(account.id).status,"expired")
        XCTAssertNil(store.hub.detailNotice(account.id))
        XCTAssertEqual(store.hub.pickups.count,0)
    }

    func testPDDCarrierAndStationFromVisibleOfficialCard() async throws {
        let site = try XCTUnwrap(Site.load()["pdd"])
        let page = OrderPage(site)
        defer { page.close() }
        let cookie = StoredCookie("pdd_user_id","unit-test","mobile.pinduoduo.com")
        await page.setup(LoginSession(target:site.orders,cookies:[cookie]))
        let detail = "https://mobile.pinduoduo.com/goods_express.html"
        XCTAssertTrue(site.logisticsDetail(try XCTUnwrap(URL(string:detail))))
        try await loadDocument(page,detail,"""
            物流详情<br>取件码：7-001<br>复制<br>测试站菜鸟驿站<br>圆通快递<br>｜<br>YT2391112233<br>复制<br>
            收货地址<br>复制<br>已签收<br>驿站代收<br>快递员电话：13900002222
            """)
        let surface = try await page.surface()
        XCTAssertEqual(surface,"detail")
        let result = try await page.confirm("pdd",imported:false)
        let row = try XCTUnwrap(result.rows.first)
        XCTAssertEqual(result.rows.count,1)
        XCTAssertEqual(row.tracking,"YT2391112233")
        XCTAssertEqual(row.code,"7-001")
        XCTAssertEqual(row.courier,"圆通快递")
        XCTAssertEqual(row.location,"测试站菜鸟驿站")
        XCTAssertEqual(Rules.recipient(row),"")
        XCTAssertEqual(Rules.classify(row.status,row.traces.joined(separator:"\n"),row.code),"pending")
        XCTAssertFalse(result.orderList)
    }
}

@MainActor private final class ReadRecorder {
    var seen: [String] = []
    var held = false
    var markRead = true
    var delayDetails = false
    var problem: Problem?
    func fetch(_ account: Account, _ observation: OrderObservation?) async throws -> ChannelRead {
        seen.append(account.id)
        while held { try await Task.sleep(for:.milliseconds(10)) }
        if markRead { observation?.receivedList() }
        while delayDetails { try await Task.sleep(for:.milliseconds(10)) }
        if let problem { throw problem }
        return ChannelRead(.shipments([Shipment(tracking:"TEST1000002",status:"运输中")]))
    }
}

extension ContractTests {
    private func eventually(_ predicate: @MainActor () -> Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<240 {
            if predicate() { return }
            try await Task.sleep(for:.milliseconds(15))
        }
        XCTAssertTrue(predicate(),file:file,line:line)
    }
    private func testLogin(_ rows:[Shipment] = [],orders:Bool = true) -> LoginResult {
        let session = LoginSession(target:"https://mobile.pinduoduo.com/orders.html",
                                   cookies:[StoredCookie("pdd_user_id","unit-person","mobile.pinduoduo.com")])
        return LoginResult(session:session,identity:digest("pdd|unit-person"),rows:rows,method:"web_auto",orderList:orders)
    }
    func testBindingAlwaysRefreshesOnlyNewAccountEvenWithInitialRows() async throws {
        let db = try Database(memory:true)
        let vault = Vault("com.expresshub.tests.queue."+uuid())
        let spy = ReadRecorder()
        spy.delayDetails = true
        let model = try AppModel(db:db,vault:vault) { _,a,_,_,obs in try await spy.fetch(a,obs) }
        let other = account
        _ = try await model.edit { try $0.bind(other) }
        try await model.bind("pdd","家用",testLogin([Shipment(tracking:"TEST1000001",status:"待取件")]),false,nil)
        let id = try XCTUnwrap(model.hub.active.first { $0.channel == "pdd" }?.id)
        defer { try? vault.session(model.config.scope,id,nil) }
        XCTAssertNotNil(model.hub.initialRead(id))
        XCTAssertTrue(model.toast.contains("添加成功"))
        XCTAssertFalse(model.toast.contains("失败"))
        try await eventually { spy.seen == [id] && model.refresh.result[id] == "details" }
        XCTAssertNil(model.hub.error(id))
        XCTAssertTrue(model.readingText(id)?.contains("订单读取成功") == true)
        spy.delayDetails = false
        try await eventually { !model.refresh.active && model.queuedBindings.isEmpty }
        XCTAssertEqual(model.refresh.result[id],"ok")
        XCTAssertEqual(spy.seen,[id])
        XCTAssertEqual(model.hub.parcels.count,2)
        XCTAssertNil(model.hub.error(other.id))
    }
    func testBindingWhileRefreshingDrainsAfterCurrentAccountAndRetriesDetails() async throws {
        let db = try Database(memory:true)
        let vault = Vault("com.expresshub.tests.busy."+uuid())
        let spy = ReadRecorder()
        spy.held = true
        let model = try AppModel(db:db,vault:vault) { _,a,_,_,obs in try await spy.fetch(a,obs) }
        let other = account
        _ = try await model.edit { try $0.bind(other) }
        try vault.session(model.config.scope,other.id,Data("test-injected".utf8))
        defer { try? vault.session(model.config.scope,other.id,nil) }
        let initial = Task { await model.refreshAll("open") }
        try await eventually { spy.seen == [other.id] }
        try await model.bind("pdd","家用",testLogin(orders:false),false,nil)
        let id = try XCTUnwrap(model.queuedBindings.first?.id)
        defer { try? vault.session(model.config.scope,id,nil) }
        XCTAssertEqual(model.readingText(id),"等待自动刷新")
        XCTAssertNil(model.hub.error(id))
        spy.problem = Problem("超时","timeout")
        spy.held = false
        await initial.value
        try await eventually { !model.refresh.active && model.queuedBindings.isEmpty }
        XCTAssertEqual(spy.seen,[other.id,id])
        XCTAssertEqual(model.refresh.result[id],"orders")
        XCTAssertEqual(model.refresh.failed,0)
        XCTAssertEqual(model.refresh.ordersOnly,1)
        XCTAssertNil(model.hub.error(id))
        XCTAssertNil(model.hub.accounts[id]?.last_sync_at)
        XCTAssertEqual(model.hub.detailNotice(id),"物流详情加载超时")
        XCTAssertFalse(model.toast.contains("失败"))
        XCTAssertTrue(model.hub.parcels.isEmpty)
        spy.markRead = false
        await model.refreshAll("manual",ids:[id])
        XCTAssertEqual(model.refresh.failed,1)
        XCTAssertEqual(model.hub.error(id)?.reason,"timeout","上次读到订单不能替代本次验证")
        XCTAssertNil(model.hub.detailNotice(id))
        spy.problem = nil
        spy.markRead = true
        await model.refreshAll("manual",ids:[id])
        XCTAssertEqual(model.refresh.result[id],"ok")
        XCTAssertEqual(model.refresh.failed,0)
        XCTAssertNil(model.hub.error(id))
        XCTAssertEqual(model.hub.selected("transit").count,1)
    }
    func testOnlyCorrectAnonymousPhonesWhenSameTraceProvesSource() throws {
        var db = Ledger()
        let user = Account(client_account_id:"p",channel:"pdd",platform_uid:"unit-id")
        try db.bind(user)
        let old = Shipment(tracking:"YT99887766",status:"运输中",traces:["运输中，电话尾号6666"])
        try db.ingest(user.id,[old])
        let original = try XCTUnwrap(db.hub.parcels.values.first)
        XCTAssertEqual(original.phone_tail,"6666")
        var newer = old
        newer.traces = ["运输中，电话（电话已隐藏）"]
        var correction = db
        try correction.correct(original.id,"1122")
        try correction.ingest(user.id,[newer])
        XCTAssertEqual(correction.hub.parcels[original.id]?.phone_tail,"1122")
        var unrelated = db
        try unrelated.ingest(user.id,[Shipment(tracking:old.tracking,status:"派送中")])
        XCTAssertEqual(unrelated.hub.parcels[original.id]?.phone_tail,"6666")
        try db.ingest(user.id,[newer])
        XCTAssertEqual(db.hub.parcels[original.id]?.phone_tail,"")
        XCTAssertEqual(db.hub.phones["6666"]?.hidden,1)
    }
}

extension ContractTests {
    func testPDDHistoricalCodeCannotReintroduceAlreadySignedOrders() throws {
        var ledger = Ledger()
        let user = Account(client_account_id:"pdd",channel:"pdd",platform_uid:"unit-id")
        try ledger.bind(user)
        let old = Shipment(tracking:"YT22335588",status:"已签收",code:"8-411",location:"测试驿站",traces:["您的包裹已签收","此前运输中"])
        var station = old
        station.tracking = "YT22335599"
        station.traces = ["包裹已由驿站代收，请凭码取件"]
        var locker = old
        locker.tracking = "YT22335600"
        locker.traces = ["已入柜，请取货"]
        let transit = Shipment(tracking:"YT22335500",status:"运输中")
        let batch = [old,station,locker,transit]
        let start = try ledger.ingest(user.id,batch)
        XCTAssertEqual(start.dropped,1)
        XCTAssertEqual(start.count,3)
        XCTAssertEqual(ledger.hub.selected("pending").count,2)
        XCTAssertTrue(ledger.hub.pickups.isEmpty)
        let first = try XCTUnwrap(ledger.hub.selected("pending").first { $0.tracking_no == station.tracking })
        let moving = try XCTUnwrap(ledger.hub.selected("transit").first)
        XCTAssertThrowsError(try ledger.excludePreBinding(moving.id))
        let manual = try ledger.manual(Manual(tracking:"SAFE328811",code:"2-1"))
        XCTAssertThrowsError(try ledger.excludePreBinding(manual.id))
        try ledger.excludePreBinding(first.id)
        XCTAssertEqual(ledger.hub.parcels[first.id]?.deleted,1)
        XCTAssertTrue(ledger.hub.pickups.isEmpty)
        XCTAssertEqual(try ledger.ingest(user.id,[station]).dropped,1,"列表只包含已排除单号仍然是有效的订单读取")
        _ = try ledger.ingest(user.id,batch)
        XCTAssertEqual(ledger.hub.selected("pending").filter{!$0.manual}.count,1)
        XCTAssertEqual(ledger.hub.selected("transit").count,1)
        XCTAssertFalse(ledger.hub.visible.contains { $0.id == first.id })
        XCTAssertTrue(ledger.hub.pickups.isEmpty)
        var peer = Ledger()
        _ = try peer.apply(Batch(ledger.hub).changes,credentials:[user.id])
        _ = try peer.ingest(user.id,batch)
        XCTAssertFalse(peer.hub.visible.contains { $0.id == first.id })
        XCTAssertTrue(peer.hub.pickups.isEmpty)
        var completed = transit
        completed.status = "已签收"
        completed.traces = ["收件人已签收"]
        try ledger.ingest(user.id,[completed])
        XCTAssertEqual(ledger.hub.pickups.count,1)
        XCTAssertEqual(ledger.hub.pickups[moving.id]?.picked_source,"auto")
    }
}

extension ContractTests {
    func testOfficialSignInDialogFitsWithoutShrinkingTwice() throws {
        let device = CGSize(width:420,height:635)
        let desktop = CGSize(width:1280,height:635)
        let login = CGSize(width:778,height:510)
        let page = OrderPage.fitScale(current:1,available:device,required:desktop)
        XCTAssertLessThanOrEqual(page*desktop.width,device.width)
        let factor = OrderPage.fitScale(current:1,available:device,required:login)
        XCTAssertGreaterThan(factor,page)
        XCTAssertLessThanOrEqual(login.width*factor,device.width)
        XCTAssertLessThanOrEqual(login.height*factor,device.height)
        let fit = CGSize(width:device.width/factor,height:device.height/factor)
        XCTAssertEqual(OrderPage.fitScale(current:factor,available:fit,required:fit),factor)
        let landscape = CGSize(width:767,height:265)
        let rotated = OrderPage.fitScale(current:1,available:landscape,required:login)
        XCTAssertLessThanOrEqual(rotated*login.height,landscape.height)
        XCTAssertEqual(OrderPage.fitScale(current:1,available:.zero,required:desktop),1)
        let web = OrderPage(try XCTUnwrap(Site.load()["jd"]))
        defer { web.close() }
        XCTAssertTrue(web.view.configuration.ignoresViewportScaleLimits)
        for _ in 0..<20 { web.zoom(by:-0.1) }
        XCTAssertEqual(web.zoomText,"30%")
        XCTAssertFalse(web.autoFit)
        for _ in 0..<20 { web.zoom(by:0.1) }
        XCTAssertEqual(web.zoomText,"100%")
        web.fitWindow()
        XCTAssertTrue(web.autoFit)
    }

    func testLoginPreviewReadsOnlyAuthenticatedVisibleList() async throws {
        let site = try XCTUnwrap(Site.load()["pdd"])
        let page = OrderPage(site)
        defer { page.close() }
        await page.setup(LoginSession(target:site.orders,cookies:[StoredCookie("pdd_user_id","unit-buyer","mobile.pinduoduo.com")]))
        try await loadDocument(page,site.orders,"""
          <div>全部订单</div><div>待付款</div><div>待发货</div>
          <button>待收货</button><button>查看物流</button>
          """)
        let result = try await page.confirm("pdd",imported:false,binding:true)
        XCTAssertTrue(result.orderList)
        XCTAssertTrue(result.rows.isEmpty)
        XCTAssertEqual(result.identity,digest("pdd|unit-buyer"))
        let other = OrderPage(site)
        defer { other.close() }
        try await loadDocument(other,"https://mobile.pinduoduo.com/orders.html?unit=1","<p>待付款</p><p>请先登录</p>")
        do {
            _ = try await other.confirm("pdd",imported:false,binding:true)
            XCTFail("未登录时不能确认")
        } catch let p as Problem {
            XCTAssertEqual(p.reason,"login_required")
        }
    }

    func testOnlyEnabledSitesCanBindAndRefresh() throws {
        XCTAssertEqual(Set(try Site.load().keys),Set(["jd","pdd","taobao"]))
        var ledger = Ledger()
        for channel in ["douyin","1688","xiaohongshu","bogus"] {
            let old = Account(client_account_id:channel,channel:channel,platform_uid:"uid")
            XCTAssertThrowsError(try ledger.bind(old))
            try ledger.store(old)
        }
        XCTAssertEqual(ledger.hub.accounts.count,4)
        XCTAssertTrue(ledger.hub.active.isEmpty)
        XCTAssertTrue(ledger.hub.waitingForSlot.isEmpty)
    }

    func testMarketplaceSurvivesWireStorageEditsAndPickup() throws {
        var ledger = Ledger()
        XCTAssertEqual(ShoppingSource.allCases.count,18)
        XCTAssertEqual(Set(ShoppingSource.allCases.map(\.id)).count,18)
        for (index,source) in ShoppingSource.allCases.enumerated() {
            var draft = Manual(tracking:"JD14788\(index)",atStation:false,source:source)
            let p = try ledger.manual(draft)
            let wire = try JSONDecoder().decode(Parcel.self,from:JSONEncoder().encode(p))
            XCTAssertEqual(wire.shop,source.rawValue)
            XCTAssertEqual(wire.shoppingSource,source)
            XCTAssertEqual(wire.origin,source.rawValue)
            XCTAssertTrue(wire.manual)
            XCTAssertEqual(wire.account_client_id,"manual")
            XCTAssertEqual(wire.channel,"manual")
            XCTAssertTrue(Filter(channel:[source.id]).matches(wire))
            XCTAssertTrue(Filter(channel:["manual"]).matches(wire))
            XCTAssertFalse(Filter(channel:["none"]).matches(wire))
            try ledger.pick(p.id)
            try ledger.undo(p.id)
            XCTAssertEqual(try ledger.parcel(p.id).shoppingSource,source)
            draft.source = .redbook
            XCTAssertEqual(try ledger.manual(draft,edit:p.id).shop,"小红书")
        }
        XCTAssertTrue(ledger.hub.accounts.isEmpty)
    }
}

extension ContractTests {
    func testMallScreenshotFiltersOrderNumbersAndPhoneData() throws {
        let fields = try MallScreenshot.parse([
            "订单详情","订单编号：202612311234567890","支付单号：98765431001",
            "收件人 张某 139****0388","快递员：李某 联系电话 13988881234",
            "快递公司：顺丰速运","快递单号：SF 1234 5678 9012 复制","派送中",
            "商品名称：折叠雨伞","本次验证码 789052"
        ])
        XCTAssertTrue(fields.statusKnown)
        XCTAssertEqual(fields.draft,Manual(tracking:"SF123456789012",company:"顺丰速运",title:"折叠雨伞",atStation:false,phone:"0388",source:.douyin))
        let bare = try MallScreenshot.parse(["订单信息","圆通速递","YT1000999988","复制","快递员已取件"])
        XCTAssertEqual(bare.draft.tracking,"YT1000999988")
        XCTAssertFalse(bare.draft.atStation)
        let ongoing = try MallScreenshot.parse(["申通快递","运 单 号", "ST1000999900", "复制"])
        XCTAssertEqual(ongoing.draft.tracking,"ST1000999900")
        XCTAssertFalse(ongoing.statusKnown)
    }
    func testMallScreenshotRejectsStaleSplitSensitiveAndUnlabelledData() throws {
        for lines in [
            ["订单号：2026123110101010","复制","已发货"],["快递单号：13811225566"],
            ["支付单号：230012345600","物流信息"],["顺丰速运","订单号：888888888","复制"],
            ["快递单号：YT123450000","运单号：SF88881111"],["快递单号：YT123450000","本人已签收","取件码：4-123"],
            ["快递单号：YT123450000","交易关闭"],["快递单号：YT123450000","已签收","旧取件码：1-345"],
            ["收件人 18800003333","验证码 123456"],["运单号：1234****0000"],[""],[]
        ] { XCTAssertThrowsError(try MallScreenshot.parse(lines)) }
    }
    func testScreenshotConfirmedAsManualDeduplicatesAndArchivesOnlyAfterAction() throws {
        var ledger = Ledger()
        let image = try MallScreenshot.parse(["中通快递","运单号：772222223333","已签收","驿站代收，请凭码取件",
                                               "取件码：6-345 复制","取件地点：北门菜鸟驿站","收件人尾号：0246"])
        XCTAssertTrue(image.statusKnown)
        XCTAssertTrue(image.draft.atStation)
        XCTAssertEqual(image.draft.code,"6-345")
        XCTAssertEqual(image.draft.location,"北门菜鸟驿站")
        XCTAssertEqual(image.draft.phone,"0246")
        XCTAssertTrue(ledger.hub.visible.isEmpty)
        let p = try ledger.manual(image.draft,fromScreenshot:true)
        XCTAssertTrue(p.pending && p.manual)
        XCTAssertEqual(p.code_source,"manual")
        XCTAssertEqual(ledger.hub.accountName(p),"截图导入")
        XCTAssertTrue(ledger.hub.pickups.isEmpty)
        XCTAssertTrue(ledger.hub.accounts.isEmpty)
        XCTAssertThrowsError(try ledger.manual(image.draft,fromScreenshot:true))
        var incorrect = image.draft
        incorrect.tracking = "13912340000"
        XCTAssertThrowsError(try ledger.manual(incorrect,fromScreenshot:true))
        XCTAssertEqual(ledger.hub.visible.count,1)
    }
    func testVisionReadsRenderedChineseLogisticsImageLocally() async throws {
        let picture = ImageRenderer(content:VStack(alignment:.leading,spacing:24) {
            Text("订单详情").font(.system(size:30,weight:.bold))
            Text("订单号：202612301123456789")
            Text("快递公司：顺丰速运")
            Text("运单号：123456789012")
            Text("运输中")
            Text("收件人尾号：0326")
        }.font(.system(size:23)).padding(34).foregroundStyle(.black).background(.white))
        picture.scale = 3
        let data = try XCTUnwrap(picture.uiImage?.pngData())
        let sample = XCTAttachment(data:data,uniformTypeIdentifier:"public.png")
        sample.name = "order-ocr-unit"
        sample.lifetime = .keepAlways
        add(sample)
        let result = try await MallScreenshot.recognize(data)
        XCTAssertEqual(result.draft.tracking,"123456789012")
        XCTAssertEqual(result.draft.company,"顺丰速运")
        XCTAssertTrue(result.statusKnown)
        XCTAssertFalse(result.draft.atStation)
        XCTAssertEqual(result.draft.phone,"0326")
    }
}
