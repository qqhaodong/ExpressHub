import Foundation
import Vision

/// A screenshot is user input, never a platform login, active order feed or
/// pickup event. Only editable manual fields leave this local reader.
struct MallScreenshot: Sendable {
    let draft: Manual
    let statusKnown: Bool

    static func recognize(_ data: Data) async throws -> Self {
        try requireValid(!data.isEmpty && data.count <= 32 * 1024 * 1024,"图片为空或过大，请裁剪到一张包裹的物流详情")
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = [Locale.Language(identifier:"zh-Hans"),Locale.Language(identifier:"en-US")]
        request.usesLanguageCorrection = false
        request.minimumTextHeightFraction = 0.005
        let result = try await request.perform(on:data)
        try Task.checkCancellation()
        // Vision can split the label and identifier into separate observations.
        // Keep reading order and combine adjacent fragments on a single row.
        struct Fragment {
            let rect: CGRect
            let text: String
        }
        var fragments = [Fragment]()
        for line in result.prefix(500) {
            guard let best = line.topCandidates(1).first, best.confidence >= 0.3 else { continue }
            fragments.append(Fragment(rect:line.boundingBox.cgRect,text:best.string))
        }
        var rows = [[Fragment]]()
        for piece in fragments.sorted(by:{ $0.rect.midY > $1.rect.midY }) {
            if let last = rows.last?.first,
               abs(last.rect.midY-piece.rect.midY) <= min(last.rect.height,piece.rect.height) * 0.46 {
                rows[rows.count-1].append(piece)
            } else { rows.append([piece]) }
        }
        return try parse(rows.map { $0.sorted(by:{ $0.rect.minX < $1.rect.minX }).map(\.text).joined(separator:" ") })
    }

    static func parse(_ observations: [String]) throws -> Self {
        let lines = observations.prefix(500).flatMap { $0.components(separatedBy:.newlines) }
            .map { String($0.prefix(340)).precomposedStringWithCompatibilityMapping.clean }
            .filter { !$0.isEmpty }
        try requireValid(!lines.isEmpty,"没有识别到文字，请选取清晰的订单或物流详情截图")
        let names = ["中国邮政EMS","邮政快递包裹","顺丰速运","顺丰快递","中通快递","圆通速递","圆通快递","韵达快递",
                     "申通快递","极兔速递","京东物流","京东快递","德邦快递","菜鸟速递","菜鸟直送","中通速递","中国邮政","邮政快递","EMS"]
        let label = #"(?:快递单号|快递编号|物流单号|物流编号|运单号(?:码)?|包裹单号|配送单号|货运单号)"#
        let privateLabel = #"订单号|订单编号|交易号|商户单号|支付单号|售后|退款|退货|快递员|客服电话|验证码|身份证|联系电话"#
        let secret = #"手机号|收件人|收货人|电话|地址|验证码|快递员|订单号|[0-9]{7}|[*]{2}|https?://|账号|密码|[Tt]oken|[Cc]ookie"#
        let normalized = lines.map { $0.compact }
        var candidates = Set<String>()
        var candidateCarriers = Set<String>()
        var code = "", station = "", tail = "", title = ""
        var statuses = [String]()
        var orderNumberSeen = false

        func field(_ pattern: String, _ i: Int) -> String {
            let text = normalized[i]
            let found = text.matching(pattern+#"[:：|]?(.*)$"#)
            if !found.isEmpty { return found }
            guard text.has(pattern+#"[:：|]?$"#), i+1 < normalized.count else { return "" }
            return normalized[i+1]
        }
        func waybill(_ raw: String) -> String? {
            let text = raw.uppercased().replacingOccurrences(of:#"(复制单号|复制|查看物流|查物流)$"#,with:"",options:.regularExpression)
            guard text.has(#"^[A-Z0-9][A-Z0-9_-]{5,39}$"#), text.has("[0-9]{5}"),
                  !text.has(#"^1[3-9][0-9]{9}$"#) else { return nil }
            return text
        }
        for (i,s) in normalized.enumerated() {
            if s.has("订单号|订单编号") { orderNumberSeen = true }
            let carrier = names.first { s.contains($0) }
            if let carrier, !s.has(privateLabel) { candidateCarriers.insert(carrier) }
            if s.has(label), !s.has(privateLabel) {
                if let no = waybill(field(label,i)) { candidates.insert(no) }
            } else if let carrier, s.has("^"+carrier+"[:：|·-]?"), !s.has(privateLabel) {
                // A prominent carrier followed directly by a waybill and a
                // copy control is also accepted. Never scan bare numbers.
                let value = field("^"+carrier+#"[·-]?"#,i)
                let next = i + (s == carrier ? 2 : 1)
                let copy = value.has("复制(?:单号)?$") || (next < normalized.count && normalized[next].has("^复制(?:单号)?$"))
                if copy, let no = waybill(value) { candidates.insert(no) }
            }
            if s.has("取件码|取货码|提货码"), !s.has("验证码|密码|订单号") {
                let v = field("(?:取件码|取货码|提货码)",i)
                    .replacingOccurrences(of:"复制$",with:"",options:.regularExpression)
                if v.has(#"^[0-9A-Za-z_-]{1,20}$"#), v.has("[0-9]"), !v.has("[0-9]{8}") { code = v }
            }
            if s.has("^取件地点|^自提点|^取件地址|^驿站名称|^取件点") {
                let v = field("^(?:取件地点|自提点|取件地址|驿站名称|取件点)",i)
                if (2...72).contains(v.count), !v.has(secret), v.has("站|点|柜|丰巢|菜鸟|中心|便利店") { station = v }
            }
            if s.has("收货人|收件人|收件手机|手机号尾号|收件尾号"), !s.has(privateLabel) {
                let v = Rules.infer(s)
                if !v.isEmpty { tail = v }
            }
            if s.has("^(商品名称|商品名|商品标题)[:：]") {
                let v = field("^(?:商品名称|商品名|商品标题)",i)
                if (2...100).contains(v.count), !v.has(secret) { title = v }
            } else if !s.has("订单号|商品名称|商品标题|商品名|售后规则") { statuses.append(s) }
        }
        try requireValid(candidates.count <= 1,"截图里有多个运单，请裁剪到一个包裹后再导入")
        guard let no = candidates.first else {
            throw Problem(orderNumberSeen ? "只识别到订单号，不能代替快递单号。请点「查看物流」，截取有运单号的页面。" :
                          "没有读到明确的快递单号，请选择显示快递公司和运单号的物流详情截图。")
        }
        let text = statuses.joined(separator:"\n")
        let delivered = text.has(StatusPatterns.proof) || statuses.contains {
            $0.has(StatusPatterns.collected) && !$0.has(StatusPatterns.courierPick)
        }
        let stationEvidence = text.has(StatusPatterns.station)
        let signed = text.has(StatusPatterns.signed) || text.has("交易成功|已完成取件")
        try requireValid(!delivered && !(signed && !stationEvidence),"截图显示已签收或已取走，未加入待取件或已取件。请核对最新物流。")
        try requireValid(!text.has("交易关闭|订单已取消|已退回寄件人"),"订单已经关闭、取消或退回，不能作为活跃包裹导入")
        let pending = stationEvidence || !code.isEmpty
        let moving = text.has(StatusPatterns.moving) || text.has("已发货|待收货|正在配送")
        let carrier = candidateCarriers.count == 1 ? (candidateCarriers.first ?? "") : ""
        return Self(draft:Manual(tracking:no,company:carrier,title:title,atStation:pending,code:code,
                                location:station,phone:tail,source:.douyin),statusKnown:pending || moving)
    }
}
