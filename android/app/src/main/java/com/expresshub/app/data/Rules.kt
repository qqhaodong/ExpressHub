package com.expresshub.app.data

import com.expresshub.app.ui.T
import kotlinx.serialization.Serializable
import java.security.MessageDigest
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.UUID

val bindableChannels = listOf("taobao", "pdd", "jd")
val shoppingSources = linkedMapOf(
    "taobao" to "淘宝", "pdd" to "拼多多", "jd" to "京东", "douyin" to "抖音商城",
    "1688" to "1688", "xiaohongshu" to "小红书", "tmall" to "天猫", "xianyu" to "闲鱼",
    "kuaishou" to "快手小店", "vip" to "唯品会", "dewu" to "得物", "weixin" to "微信小店",
    "suning" to "苏宁易购", "zhuanzhuan" to "转转", "xiaomi" to "小米商城", "huawei" to "华为商城",
    "meituan" to "美团闪购", "other" to "其他平台"
)
val channels = shoppingSources + ("manual" to "手动")
private val sourceIds = shoppingSources.entries.associate { it.value to it.key }
val Parcel.sourceId get() = if (source_type == "manual") sourceIds[shop] else null
val Parcel.shoppingChannel get() = sourceId ?: channel
val Parcel.origin get() = channels[shoppingChannel] ?: "渠道"
val Parcel.merchant get() = if (sourceId == null) shop else ""
val categories = linkedMapOf("pending" to "待取件", "transit" to "在途", "picked" to "已取件")
val groupModes = linkedMapOf("loc_then_phone" to "地点 › 手机号", "phone_then_loc" to "手机号 › 地点", "flat" to "平铺")
val carriers = linkedMapOf("SF" to "顺丰速运", "JD" to "京东物流", "VA" to "京东物流", "ZT" to "中通快递",
    "YT" to "圆通速递", "YD" to "韵达快递", "ST" to "申通快递", "JT" to "极兔速递", "DB" to "德邦快递",
    "EMS" to "中国邮政 EMS", "YTO" to "圆通速递", "ZTO" to "中通快递", "YZ" to "中国邮政")
fun now(): String = Instant.now().toString()
fun uid() = UUID.randomUUID().toString()
fun hash(text: String): String = MessageDigest.getInstance("SHA-256").digest(text.toByteArray()).joinToString("") { "%02x".format(it) }
fun epoch(text: String?) = runCatching { Instant.parse(text).toEpochMilli() }.getOrDefault(0L)
fun friendly(stamp: String?, pattern: String = "MM-dd HH:mm"): String = runCatching {
    DateTimeFormatter.ofPattern(pattern).withZone(ZoneId.systemDefault()).format(Instant.parse(stamp))
}.getOrDefault("暂无")
val String.compact: String get() = filterNot(Char::isWhitespace)
val String.redacted: String get() = replace(Regex("(?<![0-9])1[3-9][0-9]{9}(?![0-9])")) { "尾号" + it.value.takeLast(4) }
    .replace(Regex("1\\d{2}\\*{4}\\d{4}")) { "尾号" + it.value.takeLast(4) }
    .replace(Regex("(?i)(cookie|authorization)\\s*[:：].*|(?:pt_key|sid_tt|sessionid|_m_h5_tk|pddtoken|x-api-key|token|password)\\s*=.*|[\\w.-]+=[^ ;]+;\\s*[\\w.-]+=.*"), "已隐藏")
    .replace("\u0000", "").trim()
fun safe(text: String, size: Int) = text.redacted.run { substring(0, offsetByCodePoints(0, minOf(codePointCount(0, length), size))) }
fun validated(text: String, size: Int, name: String): String {
    val v = text.trim()
    require(v.codePointCount(0, v.length) <= size) { "${name}最多 $size 字" }
    require(v == v.redacted) { "请移除完整手机号或登录凭证" }
    return v
}

data class Tail(val digits: String, val mask: String = "")
data class Manual(
    val tracking: String, val company: String = "", val title: String = "", val atStation: Boolean = true,
    val code: String = "", val location: String = "", val phone: String = "",
    val source: String = "", val fromImage: Boolean = false,
)

@Serializable
data class Shipment(
    val tracking: String, val status: String, val code: String = "", val courier: String = "",
    val title: String = "", val shop: String = "", val location: String = "", val address: String = "",
    val phone: String = "", val eta: String = "", val pickedAt: String = "", val traces: List<String> = emptyList(),
)

/** No row is synthesized when the authenticated page only exposes the order list. */
data class ChannelRead(val rows: List<Shipment>, val evidence: String = "") {
    init { require(rows.isNotEmpty() || evidence == "orders" || evidence == "empty") { "未能核对官方订单" } }
}

data class Filter(val channel: Set<String> = emptySet(), val account: Set<String> = emptySet(),
    val tail: Set<String> = emptySet(), val query: String = "") {
    fun matches(p: Parcel): Boolean = (channel.isEmpty() || p.shoppingChannel in channel || (p.source_type=="manual" && "manual" in channel)) &&
        (account.isEmpty() || p.account_client_id in account) && (tail.isEmpty() || p.phone_tail in tail) &&
        (query.isBlank() || listOf(p.tracking_no, p.title, p.pickup_code, p.location_name, p.shop, p.location_addr, p.courier, p.phone_tail, p.origin)
            .any { it.contains(query.trim(), true) })
    val active get() = channel.isNotEmpty() || account.isNotEmpty() || tail.isNotEmpty() || query.isNotBlank()
}

data class Section(val key: String, val title: String, val items: List<Parcel>, val children: List<Section> = emptyList())
object Rules {
    fun classify(status: String, trace: String = "", code: String = ""): String = with(StatusPatterns) {
        if (skip.containsMatchIn(status)) return "ignore"
        val top = "$status ${trace.substringBefore('\n')}"
        val courier = courierPick.containsMatchIn(top)
        if (proof.containsMatchIn(top) || (!courier && collected.containsMatchIn(top))) return "picked"
        val text = "$status $trace"
        if (code.isNotBlank() || station.containsMatchIn(text) ||
            ("已入库" in top && !warehouse.containsMatchIn(top))) return "pending"
        if (signed.containsMatchIn(top) || signedLabel.matches(status.trim())) return "picked"
        if (courier || moving.containsMatchIn(text) || warehouse.containsMatchIn(top)) "transit" else "ignore"
    }
    fun transition(old: String?, category: String) = when {
        old == "picked" || category == "ignore" -> "ignore"
        category == "picked" -> if (old == "pending" || old == "transit") "archive" else "ignore"
        old.isNullOrEmpty() -> "add"
        else -> "update"
    }
    fun company(no: String): String {
        val id = no.compact.uppercase()
        if (Regex("[A-Z]{2}[0-9]{9}CN").matches(id)) return "中国邮政 EMS"
        return carriers.entries.firstOrNull { id.startsWith(it.key) }?.value ?: "其他快递"
    }
    fun phone(input: String): Tail {
        val s = input.compact
        return when {
            s.isEmpty() || s.matches(Regex("[0-9]{4}")) -> Tail(s)
            s.matches(Regex("1[0-9]{10}")) -> Tail(s.takeLast(4), s.take(3) + "****" + s.takeLast(4))
            else -> throw IllegalArgumentException("请输入 4 位尾号或 11 位手机号")
        }
    }
    fun inferTail(text: String): String {
        val match = Regex("(?<![0-9])(?:1[0-9]{2}(?:\\*{4}|[0-9]{4})|尾号[：:为\\s]*)([0-9]{4})(?![0-9])").find(text)
        return match?.groupValues?.get(1) ?: text.takeIf { it.matches(Regex("[0-9]{4}")) }.orEmpty()
    }
    /** A delivery agent's phone in a trace is not the consignee's phone. */
    fun traceTail(text: String): String {
        StatusPatterns.recipient.find(text)?.let { return it.groupValues[1] }
        for (fragment in text.split('，', ',', '。', ';', '；', '\n')) {
            if (StatusPatterns.otherContact.containsMatchIn(fragment)) continue
            StatusPatterns.tailLabel.find(fragment)?.let { return it.groupValues[1] }
        }
        return ""
    }
    fun recipient(s: Shipment): String = inferTail(s.phone).ifEmpty { traceTail(s.traces.joinToString("\n")) }
    fun code(input: String) = validated(input, 20, "取件码").also { require(it.isNotEmpty()) { "请填写取件码" } }
    fun tracking(input: String): String {
        val tr = input.compact.uppercase()
        require(tr.length in 6..64 && tr.none { it in "=;:" || it.isISOControl() }) { "请输入 6 至 64 位有效单号" }
        return tr
    }
    fun manual(d: Manual, previous: Parcel? = null, id: String? = null): Parcel {
        val no = tracking(d.tracking)
        require(d.source.isEmpty() || d.source in shoppingSources) { "请选择有效购物渠道" }
        if (d.fromImage) require(no.matches(Regex("[A-Z0-9_-]{6,40}")) && no.any(Char::isDigit) &&
            !no.matches(Regex("1[3-9][0-9]{9}"))) { "请核对快递单号，不能使用手机号码" }
        val code = if (d.atStation) code(d.code) else ""
        return Parcel(client_pkg_id = previous?.client_pkg_id ?: id ?: "m-" + hash(no).take(60),
            shop = shoppingSources[d.source].orEmpty(), tracking_no = no, courier = validated(d.company, 32, "快递公司").ifEmpty { company(no) },
            title = validated(d.title, 255, "商品名").ifEmpty { "手动单号 · " + no.takeLast(6) },
            location_name = validated(d.location, 255, "地点").ifEmpty { if (d.atStation) "取件地点待补充" else "暂无物流位置" },
            phone_tail = phone(d.phone).digits, pickup_code = code,
            code_source = if (d.atStation) "manual" else "none",
            status_category = if (d.atStation) "pending" else "transit",
            status_label = if (d.atStation) "待取件" else "运输中", updated_at = now())
    }
    fun imported(a: Account, s: Shipment, previous: Parcel?, id: String, category: String): Parcel {
        val no = tracking(s.tracking)
        val trace = s.traces.firstOrNull().orEmpty()
        val tail = recipient(s).ifEmpty { previous?.phone_tail.orEmpty() }.ifEmpty { a.phone_tail }
        val manual = previous?.code_source == "manual"
        val code = if (manual) previous!!.pickup_code else safe(s.code, 20).ifEmpty { previous?.pickup_code.orEmpty() }
        val state = if (code.isNotEmpty() && category == "transit") "pending" else category
        return Parcel(client_pkg_id = id, tracking_no = no, channel = a.channel, account_client_id = a.client_account_id,
            source_type = "channel", courier = safe(s.courier, 32).ifEmpty { previous?.courier ?: company(no) },
            shop = safe(s.shop, 128).ifEmpty { previous?.shop.orEmpty() },
            title = safe(s.title, 255).ifEmpty { previous?.title ?: "包裹 · " + no.takeLast(6) },
            location_name = safe(s.location, 255).ifEmpty { previous?.location_name.orEmpty() },
            location_addr = safe(s.address, 255).ifEmpty { previous?.location_addr.orEmpty() },
            phone_tail = tail, pickup_code = code, code_source = if (manual) "manual" else if (code.isBlank()) "none" else "platform",
            status_category = state, status_label = when {
                state == "pending" -> "待取件"
                state == "picked" -> "已取件"
                s.status.contains("派送") -> "派送中"
                s.status.contains("揽") -> "已揽收"
                else -> "运输中"
            }, raw_status = safe(s.status, 128), latest_trace = safe(trace, 500), eta_text = safe(s.eta, 64),
            is_baseline = previous?.is_baseline ?: if (a.last_sync_at == null) 1 else 0, updated_at = now())
    }
    fun group(packages: List<Parcel>, mode: String, phones: Map<String, PhoneProfile>): List<Section> {
        fun location(p: Parcel) = p.location_name.ifEmpty { "地点待补充" }
        fun phone(p: Parcel): String {
            val tail = p.phone_tail
            return if (tail.isBlank()) "尾号待确认" else (phones[tail]?.remark?.ifBlank { null } ?: "手机") + " " + tail
        }
        val (manual, others) = packages.partition { it.source_type == "manual" }
        val sections = mutableListOf<Section>()
        if (manual.isNotEmpty()) sections += Section("manual", "手动添加的单号", manual)
        if (mode == "flat") return sections + if (others.isEmpty()) emptyList() else listOf(Section("all", "", others))
        val byPhone = mode == "phone_then_loc"
        val ids = mutableMapOf<String,String>()
        fun groupId(value: String): String = ids.getOrPut(value) { hash(value) }
        fun id(p: Parcel, tel: Boolean) = if (tel) p.phone_tail else location(p)
        fun title(p: Parcel, tel: Boolean) = if (tel) phone(p) else location(p)
        for ((primary, list) in others.groupBy { id(it, byPhone) }) {
            val key = "$mode/${groupId(primary)}"
            sections += Section(key, title(list.first(), byPhone), list, list.groupBy { id(it, !byPhone) }.map { (other, group) ->
                Section("$key/${groupId(other)}", title(group.first(), !byPhone), group)
            })
        }
        return sections
    }
    fun pull(raw: Float) = (raw * T.motionRefreshDamping).coerceIn(0f, 86f)
    fun codes(list: List<Parcel>) = list.joinToString("\n") {
        "${it.courier} · ${it.tracking_no.takeLast(4)}  ${it.phone_tail.ifEmpty { "尾号未知" }}  " +
            it.pickup_code.ifEmpty { "缺码，请到${it.origin}确认" }
    }.redacted
    fun share(p: Parcel) = listOf(p.title, "${p.courier} ${p.tracking_no}", p.location_name, p.location_addr,
        p.phone_tail.takeIf { it.isNotBlank() }?.let { "尾号 $it" }.orEmpty(),
        p.pickup_code.takeIf { it.isNotBlank() }?.let { "取件码 $it" } ?: p.eta_text)
        .filter { it.isNotBlank() }.joinToString("\n").redacted
}
