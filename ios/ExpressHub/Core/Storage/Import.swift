import Foundation

extension Ledger {
    mutating func applyRead(_ source: Account, _ read: ShipmentRead) throws -> ImportResult {
        let id = source.id
        var current = try account(id)
        try requireValid(current.channel == source.channel && current.platform_uid == source.platform_uid,
                         "账号已切换，请重新刷新")
        switch read {
        case .shipments(let rows):
            return try ingest(id,rows)
        case .verifiedEmpty:
            guard !hub.parcels.values.contains(where: { p in
                p.account_client_id == id && p.deleted == 0 && !p.manual && p.status_category != "picked"
            }) else {
                // An item disappearing from the order list cannot prove pickup.
                throw Problem("官方待收货列表为空，原有包裹未能核实，保留旧数据","parse")
            }
            current.status = "bound"
            current.last_sync_at = stamp()
            current.updated_at = current.last_sync_at
            try store(current)
            local("error/"+id,nil)
            local("details/"+id,nil)
            local("summary/"+id,"官方待收货列表为空")
            return ImportResult()
        }
    }

    @discardableResult mutating func ingest(_ id: String, _ items: [Shipment]) throws -> ImportResult {
        try requireValid(!items.isEmpty,"官方页面未提供可识别的物流")
        var a = try account(id)
        var result = ImportResult()
        var seen = Set<String>()
        var recognized = false
        var contactOnly = Set<String>()
        for item in items {
            let no = try Rules.tracking(item.tracking)
            if !seen.insert(no).inserted { continue }
            let key = "c-" + digest("\(a.channel)|\(a.platform_uid)|\(no)").prefix(60)
            let old = hub.parcels[key] ?? hub.parcels.values.first { $0.account_client_id == id && $0.tracking_no.uppercased() == no }
            if old?.deleted == 1 {
                if old?.is_baseline == 1 { recognized = true; result.dropped += 1 }
                continue
            }
            if old == nil && Rules.signedBeforeFirstRead(item,channel:a.channel) {
                recognized = true
                result.dropped += 1
                continue
            }
            let category = Rules.classify(item.status,item.traces.joined(separator:"\n"),item.code)
            let action = Rules.transition(old?.status_category,category)
            if category != "ignore" { recognized = true }
            if action == "ignore" {
                if old == nil && category == "picked" { result.dropped += 1 }
                continue
            }
            var p = try Rules.imported(a,item,old,old?.id ?? key,category)
            // Older readers labelled a phone in a scan as “尾号” before
            // determining its role. Correct it only when the very same scan
            // is now recognised as a non-recipient contact. Manual overrides
            // and previous verified tails survive missing fields.
            let inferred = Rules.recipient(item)
            if let old, a.channel == "pdd", inferred.isEmpty, !old.phone_tail.isEmpty,
               hub.local["correct/"+p.id] == nil, hub.local["original/"+p.id] == old.phone_tail,
               hub.history(p.id).contains(where: { previous in
                   guard previous.contains("尾号"+old.phone_tail), !previous.has(StatusPatterns.recipient) else { return false }
                   let masked = previous.replacingOccurrences(of:"尾号[0-9]{4}",with:"（电话已隐藏）",options:.regularExpression)
                   return item.traces.contains(masked)
               }) {
                contactOnly.insert(old.phone_tail)
                p.phone_tail = a.phone_tail
                local("original/"+p.id,nil)
                local("fallback/"+p.id,a.phone_tail.isEmpty ? nil : "1")
            }
            if let corrected = hub.local["correct/"+p.id] { p.phone_tail = corrected }
            try phone(Tail(digits:p.phone_tail))
            if !item.traces.isEmpty {
                let traces = item.traces.prefix(100).map { $0.safe(500) }
                local("trace/"+p.id,String(decoding:try JSONEncoder().encode(traces),as:UTF8.self))
            }
            if !inferred.isEmpty { local("original/"+p.id,inferred) }
            if !inferred.isEmpty || old == nil { local("fallback/"+p.id, inferred.isEmpty && !a.phone_tail.isEmpty ? "1" : nil) }
            if action == "archive" {
                try archive(p,manual:false,time:item.pickedAt)
            } else {
                var compare = old
                compare?.updated_at = p.updated_at
                if compare != p { try store(p) }
            }
            if p.pending {
                var text = ""
                if old?.pending != true && hub.on("notify_on_pending") { text = "有新包裹待取件" }
                else if !p.pickup_code.isEmpty && old?.pickup_code != p.pickup_code && hub.on("notify_on_code",false) { text = "取件码已更新" }
                else if p.latest_trace.contains("收费") && p.latest_trace != old?.latest_trace && hub.on("notify_on_fee",false) { text = "请留意包裹保管期限" }
                if !text.isEmpty { result.notices.append(Notice(id:p.id,text:"\(a.label) · \(text)")) }
            }
            result.count += 1
        }
        try requireValid(recognized,"未识别物流状态，请进入官方物流详情核对")
        for digits in contactOnly {
            guard var profile = hub.phones[digits], profile.source == "auto", profile.hidden == 0,
                  profile.remark.isEmpty, hub.local["mask/"+digits] == nil,
                  !hub.parcels.values.contains(where:{ $0.phone_tail == digits }),
                  !hub.pickups.values.contains(where:{ $0.phone_tail == digits }),
                  !hub.accounts.values.contains(where:{ $0.phone_tail == digits }) else { continue }
            profile.hidden = 1
            profile.updated_at = stamp()
            try store(profile)
        }
        a.status = "bound"
        a.last_sync_at = stamp()
        a.updated_at = a.last_sync_at
        try store(a)
        local("error/"+id,nil)
        local("details/"+id,nil)
        local("summary/"+id,result.dropped > 0 ? "更新 \(result.count) 条，排除 \(result.dropped) 条已取历史" : nil)
        return result
    }
    mutating func failure(_ id: String, _ failure: Failure) throws {
        local("details/"+id,nil)
        local("error/"+id,String(decoding:try JSONEncoder().encode(failure),as:UTF8.self))
    }
    /// The account and order-list stages succeeded. A shipment failure is
    /// still a failed logistics attempt in the API log (never an empty sync).
    mutating func report(_ id: String, _ issue: Failure?, _ count: Int, _ duration: Int, _ trigger: String,
                         ordersRead: Bool = false) throws {
        var a = try account(id)
        local("initial/"+id,nil)
        var logMessage = issue?.detail ?? ""
        if let issue {
            if ordersRead && issue.isDetailIssue {
                local("error/"+id,nil)
                local("summary/"+id,nil)
                local("details/"+id,issue.detailNotice)
                logMessage = "订单读取成功，"+issue.detailNotice
            } else {
                if issue.reason == "cookie_expired" {
                    a.status = "expired"
                    a.updated_at = stamp()
                    try store(a)
                }
                try failure(id,issue)
            }
        } else {
            local("details/"+id,nil)
            local("error/"+id,nil)
        }
        try store(RunLog(client_log_id:uuid(),account_client_id:id,channel:a.channel,trigger_type:trigger,result_status:issue == nil ? "ok":"fail",
            fail_reason:issue?.reason ?? "",fail_message:logMessage,package_count:count,duration_ms:max(0,min(86_400_000,duration))))
    }
}

extension Failure {
    var isDetailIssue: Bool { ["timeout","network","parse","rate_limit"].contains(reason) }
    var detailNotice: String {
        switch reason {
        case "timeout": "物流详情加载超时"
        case "network": "物流详情暂时无法连接"
        case "rate_limit": "物流查询频繁，请稍后重试"
        default: detail.contains("保留旧数据") ? detail : "部分物流详情待核对"
        }
    }
}
