import XCTest
import Security
import CryptoKit
@testable import ExpressHub

final class LiveSyncTests: XCTestCase, @unchecked Sendable {
    func testExchange() async throws {
        let input = URL.documentsDirectory.appending(path:"exchange")
        try XCTSkipUnless(FileManager.default.fileExists(atPath:input.path),"仅在专用模拟器注入测试配置后执行")
        let data = try String(contentsOf:input,encoding:.utf8).split(separator:"\n").map(String.init)
        try FileManager.default.removeItem(at:input)
        guard data.count == 4, data[0].has("^lab-[a-f0-9]{24}$") else { throw Problem("仅允许隔离联调空间") }
        let config = try Connection.parse(data[3],data[0])
        let vault = Vault("com.expresshub.tests.exchange")
        try vault.configure(config,data[1])
        defer { try? vault.configure(config,"") }
        let remote = try Remote(config,vault.device(),vault.api(config))
        defer { remote.finish() }
        var stage = "connection"
        do {
            try await remote.test()
            stage = "exchange"
            try await exchange(config,vault,data)
        } catch {
            let category: String
            switch error {
            case let problem as Problem:
                category = [problem.reason, String(problem.status), String(problem.code),
                    problem.reason == "validation" ? problem.message.redacted : "API"].joined(separator:" ")
            case DecodingError.typeMismatch(_,let context), DecodingError.valueNotFound(_,let context),
                 DecodingError.dataCorrupted(let context), DecodingError.keyNotFound(_,let context):
                category = "decode " + context.codingPath.map(\.stringValue).joined(separator:".")
            default: category = String(describing:type(of:error))
            }
            // Give XCTest a source location. Resolving a thrown error's async frames can
            // block the simulator on symbolication after the request has already failed.
            XCTFail("Sync diagnostic \(stage) \(category)")
        }
    }
    private func exchange(_ config: Connection, _ vault: Vault, _ data: [String]) async throws {
        let db = try Database()
        let service = SyncService(db,vault)
        if data[2] == "recover" { _ = try await db.change(config.scope) { $0.local("cursor","invalid-test-cursor") } }
        _ = try await service.run(config,reset:data[2] == "undo")
        let hub = try await db.snapshot(config.scope)
        if data[2] == "cleared" {
            XCTAssertTrue(hub.visible.isEmpty)
            XCTAssertEqual(hub.parcels.count,1)
            XCTAssertTrue(hub.pickups.isEmpty)
            return
        }
        let p = try XCTUnwrap(hub.visible.first { $0.tracking_no == "EH"+data[0].suffix(12).uppercased() })
        XCTAssertEqual(p.phone_tail,"0079")
        XCTAssertEqual(p.shoppingSource,.redbook)
        XCTAssertTrue(p.manual)
        switch data[2] {
        case "undo":
            XCTAssertEqual(p.status_category,"picked")
            XCTAssertEqual(hub.archive(p.id)?.picked_source,"manual")
            XCTAssertEqual(hub.archive(p.id)?.time_source,"device")
            _ = try await db.change(config.scope) { try $0.undo(p.id) }
        case "pick":
            XCTAssertTrue(p.pending)
            _ = try await db.change(config.scope) { try $0.pick(p.id) }
        case "read","recover":
            XCTAssertNotEqual(hub.local["cursor"],"invalid-test-cursor")
            XCTAssertEqual(p.status_category,"picked")
        case "tail":
            let profile = try XCTUnwrap(hub.phones["0079"])
            XCTAssertEqual(profile.remark,"联调")
            XCTAssertEqual(profile.hidden,1)
            _ = try await db.change(config.scope) { d in
                var changed = profile
                changed.remark = "回归"
                changed.hidden = 0
                changed.source = "manual"
                changed.updated_at = stamp()
                try d.store(changed)
            }
        default: throw Problem("未知操作")
        }
        _ = try await service.run(config)
        let final = try await db.snapshot(config.scope)
        XCTAssertTrue(final.dirty.isEmpty)
        XCTAssertEqual(final.visible.count,1)
        XCTAssertEqual(final.visible.first?.status_category,data[2] == "undo" ? "pending" : "picked")
    }
}

/// Dedicated receiving simulator, opt-in. Uses an empty database, reads the
/// pinned record API, reopens the file and compares nonce-bound projections.
/// No order, user-entered field, or credential is printed to XCTest.
final class OrderReceiptTests: XCTestCase, @unchecked Sendable {
    func testSignedInRecords() async throws {
        #if targetEnvironment(simulator)
        let input = URL.documentsDirectory.appending(path:"order-check")
        let fs = FileManager.default
        try XCTSkipUnless(fs.fileExists(atPath:input.path),"仅在隔离模拟器核验已授权的渠道记录")
        defer { try? fs.removeItem(at:input) }
        let parts = try String(contentsOf:input,encoding:.utf8).split(separator:"\n").map(String.init)
        try fs.removeItem(at:input)
        guard parts.count >= 6, ["jd","taobao","pdd"].contains(parts[0]),
              ["binding","orders"].contains(parts[1]), parts[2].has("^[a-f0-9]{32}$"),
              (32...256).contains(parts[3].utf8.count), parts.dropFirst(5).allSatisfy({ $0.has("^[a-f0-9]{64}$") })
        else { XCTFail("核对参数无效"); return }
        let channel = parts[0], nonce = parts[2], expected = Set(parts.dropFirst(5))
        guard expected.count == parts.count - 5 else { XCTFail("核对记录重复"); return }
        let folder = URL.temporaryDirectory.appending(path:uuid(),directoryHint:.isDirectory)
        try fs.createDirectory(at:folder,withIntermediateDirectories:false)
        defer { try? fs.removeItem(at:folder) }
        let file = folder.appending(path:"receipt.sqlite")
        let config = try Connection.parse(parts[4],"default")
        let vault = Vault("com.expresshub.tests.orders")
        defer { try? vault.configure(config,"") }
        var stage = "prepare"
        do {
            try vault.configure(config,parts[3])
            let db = try Database(override:file)
            let initial = try await db.snapshot(config.scope)
            guard initial.dirty.isEmpty, initial.visible.isEmpty, initial.accounts.isEmpty, initial.pendingClear == nil
                else { XCTFail("接收库必须为空"); return }
            stage = "pull"
            _ = try await SyncService(db,vault).run(config,reset:true)
            stage = "reopen"
            let reopened = try Database(override:file)
            let hub = try await reopened.snapshot(config.scope)
            guard hub.dirty.isEmpty, hub.local["cursor"] != nil else { XCTFail("落库后游标或队列异常"); return }
            func proof(_ fields:[String]) -> String {
                digest(nonce + fields.map { String($0.utf8.count) + ":" + $0 }.joined())
            }
            var received = Set<String>()
            for a in hub.accounts.values where a.channel == channel && a.deleted == 0 &&
                a.bind_method == "web_auto" && !a.platform_uid.isEmpty {
                guard try vault.session(config.scope,a.client_account_id) == nil else {
                    XCTFail("接收模拟器不应持有购物会话"); return
                }
                if parts[1] == "binding" {
                    received.insert(proof([a.platform_uid,a.client_account_id,a.channel,a.bind_method]))
                    continue
                }
                guard a.status == "bound", a.last_sync_at != nil else { continue }
                for p in hub.visible where p.account_client_id == a.client_account_id && p.channel == channel &&
                    p.source_type == "channel" && ["pending","transit"].contains(p.status_category) {
                    received.insert(proof([a.platform_uid,p.client_pkg_id,p.account_client_id,p.channel,p.source_type,
                        p.tracking_no,p.status_category,p.status_label,p.phone_tail,p.pickup_code,p.code_source,p.courier,
                        p.title,p.shop,p.location_name,p.location_addr,p.eta_text,p.latest_trace]))
                }
            }
            XCTAssertTrue(!received.isEmpty && expected.isSubset(of:received),"未匹配指定的渠道记录")
        } catch {
            XCTFail("渠道同步核对失败 \(stage)")
        }
        #else
        throw XCTSkip("仅在专用模拟器运行")
        #endif
    }
}

/// An explicitly requested, paired-device setup. Only the native test target
/// contains this endpoint. No secret is accepted via launch arguments, logs,
/// the clipboard, URL schemes, the app bundle, or a plaintext transfer file.
final class HandsetSyncTests: XCTestCase, @unchecked Sendable {
    func testAuthorizedPhone() async throws {
        #if DEBUG && !targetEnvironment(simulator)
        let dir = URL.cachesDirectory
        let input = dir.appending(path:"express-setup.request")
        let fs = FileManager.default
        try XCTSkipUnless(fs.fileExists(atPath:input.path),"仅供已配对且明确发起联调的 iPhone")
        defer { try? fs.removeItem(at:input) }
        let claims = try String(contentsOf:input,encoding:.utf8).split(separator:"\n").map(String.init)
        try fs.removeItem(at:input)
        guard claims.count > 2, claims[0].has("^[a-f0-9]{32}$"), claims[1].has("^[0-9]{10}$"),
              let time = TimeInterval(claims[1]), abs(Date().timeIntervalSince1970-time)<300,
              claims.dropFirst(2).allSatisfy({ $0.has("^[a-f0-9]{64}$") }) else {
            XCTFail("真机联调请求无效或过期"); return
        }
        let nonce = claims[0]
        let pub = dir.appending(path:"express-"+nonce+".der")
        let box = dir.appending(path:"express-"+nonce+".sealed")
        defer { try? fs.removeItem(at:pub); try? fs.removeItem(at:box) }
        var stage = "handshake"
        do {
            let config = Connection()
            let vault = Vault()
            guard try vault.config() == config else { XCTFail("保留手机当前的同步空间"); return }
            let secret = try await receiveKey(nonce, pub, box)
            let previous = try vault.api(config)
            guard previous.isEmpty || previous == secret else { XCTFail("保留手机现有的服务密钥"); return }
            stage = "connect"
            let remote = try Remote(config, vault.device(), secret)
            defer { remote.finish() }
            try await remote.test()
            stage = "protect"
            let db = try Database()
            let initial = try await db.snapshot(config.scope)
            guard initial.dirty.isEmpty && initial.pendingClear == nil else {
                XCTFail("本机有尚未发送的操作，停止初始化"); return
            }
            if previous.isEmpty { try vault.configure(config,secret) }
            guard try Vault().api(config) == secret else { XCTFail("钥匙串重开检查未通过"); return }
            stage = "pull"
            _ = try await SyncService(db,vault).run(config)
            stage = "persist"
            let reopened = try Database()
            let hub = try await reopened.snapshot(config.scope)
            guard hub.dirty.isEmpty && hub.local["cursor"] != nil else {
                XCTFail("同步后队列或游标异常"); return
            }
            func proof(_ values:[String]) -> String {
                digest(nonce + values.map { String($0.utf8.count) + ":" + $0 }.joined())
            }
            var actual = Set<String>()
            for a in hub.accounts.values where a.deleted == 0 && a.bind_method == "web_auto" &&
                !a.platform_uid.isEmpty && platforms.contains(a.channel) {
                actual.insert(proof([a.platform_uid,a.client_account_id,a.channel,a.bind_method]))
                guard a.status == "bound", a.last_sync_at != nil else { continue }
                for p in hub.visible where p.account_client_id == a.client_account_id && p.channel == a.channel &&
                    p.source_type == "channel" && ["pending","transit"].contains(p.status_category) {
                    actual.insert(proof([a.platform_uid,p.client_pkg_id,p.account_client_id,p.channel,p.source_type,
                        p.tracking_no,p.status_category,p.status_label,p.phone_tail,p.pickup_code,p.code_source,p.courier,
                        p.title,p.shop,p.location_name,p.location_addr,p.eta_text,p.latest_trace]))
                }
            }
            XCTAssertTrue(Set(claims.dropFirst(2)).isSubset(of:actual),"真机落库结果与服务端不一致")
        } catch {
            let kind = (error as? Problem)?.reason ?? "system"
            XCTFail("真机检查 \(stage) \(kind)")
        }
        #else
        throw XCTSkip("仅在本项目的已配对调试真机上运行")
        #endif
    }

    private func receiveKey(_ nonce:String, _ pub:URL, _ box:URL) async throws -> String {
        let params:[String:Any] = [kSecAttrKeyType as String:kSecAttrKeyTypeRSA,
                                   kSecAttrKeySizeInBits as String:3072,
                                   kSecAttrIsPermanent as String:false]
        guard let privateKey = SecKeyCreateRandomKey(params as CFDictionary,nil),
              let publicKey = SecKeyCopyPublicKey(privateKey),
              let exported = SecKeyCopyExternalRepresentation(publicKey,nil) as Data?,
              SecKeyIsAlgorithmSupported(privateKey,.decrypt,.rsaEncryptionOAEPSHA256) else {
            throw Problem("无法在本机创建一次性密钥")
        }
        try exported.write(to:pub,options:[.atomic,.completeFileProtection])
        for _ in 0..<240 {
            try await Task.sleep(for:.milliseconds(300))
            guard let wrapped = try? Data(contentsOf:box), wrapped.count == SecKeyGetBlockSize(privateKey) else { continue }
            try FileManager.default.removeItem(at:box)
            guard let clear = SecKeyCreateDecryptedData(privateKey,.rsaEncryptionOAEPSHA256,wrapped as CFData,nil) as Data?,
                  let text = String(data:clear,encoding:.utf8), text.hasPrefix(nonce + "\n") else {
                throw Problem("核对请求不匹配")
            }
            let secret = String(text.dropFirst(nonce.count+1))
            guard secret.has("^[!-~]{32,256}$") else { throw Problem("服务密钥无效") }
            return secret
        }
        throw Problem("等待配对电脑超时")
    }
}

/// Two independent installations' data stores on one physical phone. Only an
/// explicit paired request may run this test, never the user's owner or data.
extension HandsetSyncTests {
    func testIsolatedArchiveRoundTrip() async throws {
        #if DEBUG && !targetEnvironment(simulator)
        let fs = FileManager.default
        let request = URL.cachesDirectory.appending(path:"express-qa.request")
        try XCTSkipUnless(fs.fileExists(atPath:request.path),"需由配对电脑申请一次性测试空间")
        let input = try String(contentsOf:request,encoding:.utf8).split(separator:"\n").map(String.init)
        try fs.removeItem(at:request)
        guard input.count == 2, input[0].has("^lab-[0-9a-f]{24}$"), let created = TimeInterval(input[1]),
              abs(Date().timeIntervalSince1970-created) < 120 else { XCTFail("无效或过期的联调请求"); return }
        let owner = input[0]
        let c = Connection(base:secureAPI,owner:owner)
        let scope = c.scope
        let personal = Vault()
        guard try personal.config() == Connection(), scope != Connection().scope else { XCTFail("不使用个人空间测试"); return }
        let key = try personal.api(Connection())
        guard !key.isEmpty else { XCTFail("设备尚未配置服务"); return }
        let directory = URL.temporaryDirectory.appending(path:uuid(),directoryHint:.isDirectory)
        try fs.createDirectory(at:directory,withIntermediateDirectories:false)
        let left = Vault("com.expresshub.tests.archive.left")
        let right = Vault("com.expresshub.tests.archive.right")
        defer {
            for vault in [left,right] {
                try? vault.put("api/"+c.base,nil)
                try? vault.put("connection",nil)
            }
            try? fs.removeItem(at:directory)
        }
        try left.configure(c,key)
        try right.configure(c,key)
        guard try left.device() != right.device(),try left.device() != personal.device(),
              try right.device() != personal.device() else { XCTFail("联调实例未隔离"); return }
        let fileA = directory.appending(path:"a.sqlite")
        let fileB = directory.appending(path:"b.sqlite")
        let a = try Database(override:fileA), b = try Database(override:fileB)
        let sender = SyncService(a,left), receiver = SyncService(b,right)
        var stage = "empty"
        do {
            let count = try await sender.run(c)
            guard count == 0 else { XCTFail("必须使用全新的隔离测试空间"); return }
            stage = "create"
            let draft = Manual(tracking:"EH"+owner.suffix(12).uppercased(),title:"隔离联调",code:"QA-0818",phone:"0079")
            let (_,parcel) = try await a.change(scope) { try $0.manual(draft) }
            let id = parcel.id
            _ = try await sender.run(c)
            _ = try await receiver.run(c)
            let initial = try await b.snapshot(scope)
            XCTAssertEqual(initial.visible.count,1)
            XCTAssertEqual(initial.parcels[id]?.status_category,"pending")
            XCTAssertEqual(initial.parcels[id]?.phone_tail,"0079")
            XCTAssertEqual(initial.parcels[id]?.pickup_code,draft.code)
            stage = "pick"
            _ = try await a.change(scope) { try $0.pick(id); try $0.pick(id) }
            _ = try await sender.run(c)
            _ = try await receiver.run(c)
            let persisted = try await Database(override:fileB).snapshot(scope)
            XCTAssertEqual(persisted.pickups.count,1)
            XCTAssertEqual(persisted.parcels[id]?.status_category,"picked")
            XCTAssertEqual(persisted.archive(id)?.picked_source,"manual")
            XCTAssertEqual(persisted.archive(id)?.time_source,"device")
            stage = "undo"
            _ = try await b.change(scope) { try $0.undo(id) }
            _ = try await receiver.run(c)
            _ = try await sender.run(c)
            let restored = try await a.snapshot(scope)
            XCTAssertNil(restored.archive(id))
            XCTAssertEqual(restored.parcels[id]?.status_category,"pending")
            stage = "repick"
            _ = try await a.change(scope) { try $0.pick(id) }
            _ = try await sender.run(c)
            _ = try await receiver.run(c)
            let pickedAgain = try await b.snapshot(scope)
            XCTAssertNotNil(pickedAgain.archive(id))
            XCTAssertEqual(pickedAgain.pickups.count,1)
            stage = "clear"
            _ = try await b.change(scope) { try $0.clearArchive() }
            _ = try await receiver.run(c)
            _ = try await sender.run(c)
            let unchanged = try await sender.run(c)
            XCTAssertEqual(unchanged,0)
            for file in [fileA,fileB] {
                let next = try await Database(override:file).snapshot(scope)
                XCTAssertEqual(next.parcels.count,1)
                XCTAssertEqual(next.parcels[id]?.status_category,"picked")
                XCTAssertTrue(next.pickups.isEmpty && next.visible.isEmpty && next.dirty.isEmpty)
                XCTAssertNil(next.pendingClear)
                XCTAssertNotNil(next.local["cursor"])
            }
        } catch {
            let reason = (error as? Problem)?.reason ?? "transport"
            XCTFail("隔离同步 \(stage) \(reason)")
        }
        #else
        throw XCTSkip("只在配对的 iPhone 上运行")
        #endif
    }
}

/// Checks a one-time digest taken from a previously observed, explicitly
/// labelled official waybill. Never emits order fields or writes history.
extension HandsetSyncTests {
    func testOfficialWaybillMatchesRenderedDetail() async throws {
        #if DEBUG && !targetEnvironment(simulator)
        let fs = FileManager.default
        let request = URL.cachesDirectory.appending(path:"express-waybill.request")
        try XCTSkipUnless(fs.fileExists(atPath:request.path),"未由配对设备提供官方页面核对摘要")
        let payload = try Data(contentsOf:request)
        try fs.removeItem(at:request)
        let parts = String(decoding:payload.dropFirst(32),as:UTF8.self).split(separator:"\n").map(String.init)
        guard parts.count >= 3, platforms.contains(parts[0]), let time = TimeInterval(parts[1]),
              abs(Date().timeIntervalSince1970-time) < 120, parts.dropFirst(2).allSatisfy({ $0.has("^[0-9a-f]{64}$") })
        else { XCTFail("无效或过期的核对摘要"); return }
        let channel = parts[0], expected = Set(parts.dropFirst(2))
        let config = Connection()
        let vault = Vault()
        guard try vault.config() == config else { XCTFail("不改变手机所用服务"); return }
        let db = try Database()
        let hub = try await db.snapshot(config.scope)
        let candidates = hub.active.filter { $0.channel == channel && $0.bind_method == "web_auto" }
        guard candidates.count == 1,let a = candidates.first,let site = try Site.load()[channel],
              let session = try vault.session(config.scope,a.id) else { XCTFail("未确定唯一的网页登录账号"); return }
        do {
            let reading = try await Logistics.fetch(site,a,session,true)
            guard case let .shipments(rows) = reading.records, !rows.isEmpty else {
                XCTFail("未能从官方页面核对任何物流"); return
            }
            func ticket(_ value: String) -> String {
                SHA256.hash(data:Data(payload.prefix(32))+Data(value.uppercased().utf8))
                    .map { String(format:"%02x",$0) }.joined()
            }
            var tracked = Set<String>()
            var verified = Set<String>()
            var completed = 0
            var baseline = Ledger()
            try baseline.bind(a)
            for item in rows {
                guard !item.courier.isEmpty, !item.traces.isEmpty else { XCTFail("物流承运商或轨迹为空"); return }
                let digest = ticket(item.tracking)
                tracked.insert(digest)
                if expected.contains(digest) { verified.insert(digest) }
                if Rules.signedBeforeFirstRead(item,channel:channel) ||
                   Rules.classify(item.status,item.traces.joined(separator:"\n"),item.code) == "picked" {
                    completed += 1
                }
            }
            XCTAssertEqual(tracked.count,rows.count)
            XCTAssertTrue(expected.isSubset(of:verified),"本次官方详情与之前的运单摘要不匹配")
            let result = try baseline.applyRead(a,reading.records)
            XCTAssertEqual(result.dropped,completed)
            XCTAssertTrue(baseline.hub.pickups.isEmpty)
            let pending = baseline.hub.selected("pending").count
            let moving = baseline.hub.selected("transit").count
            XCTAssertEqual(pending + moving + result.dropped, tracked.count)
            // A second refresh cannot revive exclusions or emit a first-day archive.
            let second = try baseline.applyRead(a,reading.records)
            XCTAssertEqual(second.dropped,result.dropped)
            XCTAssertEqual(baseline.hub.selected("pending").count,pending)
            XCTAssertEqual(baseline.hub.selected("transit").count,moving)
            XCTAssertTrue(baseline.hub.pickups.isEmpty)
            // Also replay with the user's current corrections, in an in-memory
            // copy. Nothing from either ledger is written back to the database.
            var replay = Ledger(hub:hub)
            let excluded = hub.parcels.values.filter { $0.account_client_id == a.id && $0.deleted == 1 && $0.is_baseline == 1 }
            _ = try replay.applyRead(a,reading.records)
            let active = replay.hub.visible.filter { $0.account_client_id == a.id && $0.status_category != "picked" }
            XCTAssertTrue(excluded.allSatisfy { row in
                replay.hub.parcels[row.id]?.deleted == 1 && replay.hub.pickups[row.id] == hub.pickups[row.id]
            },"已确认的绑定前历史不允许在重新读取后出现")
            if channel == "pdd" {
                let current = Set(active.map { ticket($0.tracking_no) })
                XCTAssertTrue(current == expected,"当前页面与正式服务的活跃集合发生变化，请先核对新的物流状态")
            }
            let note = XCTAttachment(string:"已读取 \(tracked.count) 张独立真实运单，摘要核对一致 \(verified.count) 张，首次基线丢弃 \(result.dropped) 张，待取 \(pending) 张，在途 \(moving) 张。重复导入后无新增归档。原账本副本中排除 \(excluded.count) 张，活跃 \(active.count) 张。未改变个人包裹或归档。")
            note.name = "官方物流核对计数"
            note.lifetime = .keepAlways
            add(note)
        } catch {
            XCTFail("物流核对失败 \((error as? Problem)?.reason ?? "read")")
        }
        #else
        throw XCTSkip("仅用于已配对 iPhone")
        #endif
    }
}
