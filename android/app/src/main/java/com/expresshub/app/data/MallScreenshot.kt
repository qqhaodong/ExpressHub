package com.expresshub.app.data

import java.text.Normalizer

/** Only a draft leaves the recognizer. The user must check and submit it. */
data class MallScreenshot(val draft: Manual, val statusKnown: Boolean) {
    companion object {
        private val carriers = listOf("中国邮政EMS","邮政快递包裹","顺丰速运","顺丰快递","中通快递","圆通速递",
            "圆通快递","韵达快递","申通快递","极兔速递","京东物流","京东快递","德邦快递","菜鸟速递","菜鸟直送",
            "中通速递","中国邮政","邮政快递","EMS")
        private val waybill = Regex("快递单号|快递编号|物流单号|物流编号|运单号(?:码)?|包裹单号|配送单号|货运单号")
        private val ignored = Regex("订单号|订单编号|交易号|商户单号|支付单号|售后|退款|退货|快递员|客服电话|验证码|身份证|联系电话")
        private val sensitive = Regex("手机号|收件人|收货人|电话|地址|验证码|快递员|订单号|[0-9]{7}|[*]{2}|https?://|账号|密码|token|cookie",RegexOption.IGNORE_CASE)
        private val codeLabel = Regex("取件码|取货码|提货码")
        private val stationLabel = Regex("^(?:取件地点|自提点|取件地址|驿站名称|取件点)")
        private val titleLabel = Regex("^(?:商品名称|商品名|商品标题)[:：]")
        private val copied = Regex("(复制单号|复制|查看物流|查物流)$")
        private val copy = Regex("复制(?:单号)?$")
        private val valid = Regex("[A-Z0-9][A-Z0-9_-]{5,39}")
        private val mobile = Regex("1[3-9][0-9]{9}")
        private fun number(raw: String): String? = raw.uppercase().replace(copied,"").takeIf {
            valid.matches(it) && Regex("[0-9]{5}").containsMatchIn(it) && !mobile.matches(it)
        }

        fun parse(observations: List<String>): MallScreenshot {
            val lines = observations.asSequence().flatMap { it.lineSequence() }.take(500)
                .map { Normalizer.normalize(it.take(340),Normalizer.Form.NFKC).compact }
                .filter { it.isNotEmpty() }.toList()
            require(lines.isNotEmpty()) { "没有识别到文字，请选择清晰的物流截图" }
            val numbers = mutableSetOf<String>()
            val companies = mutableSetOf<String>()
            val statuses = mutableListOf<String>()
            var code = ""
            var station = ""
            var tail = ""
            var title = ""
            for ((i,line) in lines.withIndex()) {
                fun field(pattern: Regex): String {
                    val end = pattern.find(line)?.range?.last ?: return ""
                    return line.substring(end+1).trimStart(':','：','|').ifEmpty { lines.getOrNull(i+1).orEmpty() }
                }
                if (!ignored.containsMatchIn(line)) {
                    val name = carriers.firstOrNull { line.contains(it) }
                    if (name != null) companies += name
                    if (waybill.containsMatchIn(line)) {
                        number(field(waybill))?.let { numbers += it }
                    } else if (name != null && line.startsWith(name)) {
                        val value = field(Regex("^$name[·-]?"))
                        val next = lines.getOrNull(i + if (line == name) 2 else 1).orEmpty()
                        if (copy.containsMatchIn(value) || copy.matches(next)) number(value)?.let { numbers += it }
                    }
                    if (Regex("收货人|收件人|收件手机|手机号尾号|收件尾号").containsMatchIn(line)) {
                        Rules.inferTail(line).takeIf { it.isNotEmpty() }?.let { tail=it }
                    }
                }
                if (codeLabel.containsMatchIn(line) && !Regex("验证码|密码|订单号").containsMatchIn(line)) {
                    val v = field(codeLabel).removeSuffix("复制")
                    if (v.matches(Regex("[0-9a-zA-Z_-]{1,20}")) && v.any(Char::isDigit) && !Regex("[0-9]{8}").containsMatchIn(v)) code=v
                }
                if (stationLabel.containsMatchIn(line)) {
                    val v = field(stationLabel)
                    if (v.length in 2..72 && !sensitive.containsMatchIn(v) && Regex("站|点|柜|丰巢|菜鸟|中心|便利店").containsMatchIn(v)) station=v
                }
                if (titleLabel.containsMatchIn(line)) {
                    val v=field(titleLabel)
                    if (v.length in 2..100 && !sensitive.containsMatchIn(v)) title=v
                } else if (!Regex("订单号|商品名称|商品标题|商品名|售后规则").containsMatchIn(line)) statuses+=line
            }
            require(numbers.size <= 1) { "截图中有多个运单，请裁剪到一个包裹" }
            require(numbers.isNotEmpty()) { "未读到明确的快递单号。订单号不能代替运单号，请截取「查看物流」页面。" }
            val text = statuses.joinToString("\n")
            val delivered = StatusPatterns.proof.containsMatchIn(text) || statuses.any {
                StatusPatterns.collected.containsMatchIn(it) && !StatusPatterns.courierPick.containsMatchIn(it)
            }
            val atSite = StatusPatterns.station.containsMatchIn(text)
            val signed = StatusPatterns.signed.containsMatchIn(text) || Regex("交易成功|已完成取件").containsMatchIn(text)
            require(!delivered && !(signed && !atSite)) { "截图显示已签收或已取走，未导入。请核对最新物流。" }
            require(!Regex("交易关闭|订单已取消|已退回寄件人").containsMatchIn(text)) { "订单已关闭、取消或退回，无法导入" }
            val pending = atSite || code.isNotEmpty()
            val moving = StatusPatterns.moving.containsMatchIn(text) || text.contains("正在配送")
            return MallScreenshot(Manual(numbers.single(), companies.singleOrNull().orEmpty(), title,
                pending, code, station, tail, "douyin", true), pending || moving)
        }
    }
}
