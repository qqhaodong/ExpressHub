package com.expresshub.app.auth

import android.content.Context
import com.expresshub.app.R
import com.expresshub.app.data.*
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.*
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import org.jsoup.Jsoup
import java.io.IOException
import java.net.URLDecoder
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.concurrent.TimeUnit

@Serializable
data class Site(val orders: String, val alternative: String, val home: String, val domains: List<String>,
    val identity: List<String>, val pkg: String, val scheme: String) {
    val entries get() = listOf(orders, alternative, home).distinct()
    fun allowed(raw: String): Boolean {
        val u = raw.toHttpUrlOrNull() ?: return false
        return u.isHttps && u.port == 443 && u.encodedUsername.isEmpty() && u.encodedPassword.isEmpty() &&
            domains.any { u.host == it || u.host.endsWith(".$it") }
    }
    // Sign-in may navigate through a payment provider. Its pages and cookies never enter an order session.
    fun readable(raw: String): Boolean = allowed(raw) && !raw.toHttpUrlOrNull()!!.host.endsWith("alipay.com")
    fun origin(url: String): String {
        require(allowed(url)) { "只能读取本渠道官方网页" }
        return "https://" + url.toHttpUrlOrNull()!!.host
    }
    fun identity(channel: String, snapshot: Map<String, String>): String {
        val cookies = snapshot.filterKeys(::readable).values.flatMap { it.split(';') }.map { it.trim() }
        for (name in identity) {
            val value = cookies.find { it.startsWith("$name=", true) }?.substringAfter('=')?.trim().orEmpty()
            if (value.isNotEmpty() && value != "0" && value != "null" && value.length < 512) {
                val decoded = runCatching { URLDecoder.decode(value, "UTF-8") }.getOrDefault(value)
                return hash("$channel|$decoded")
            }
        }
        throw ChannelProblem("verification", "未能确认平台身份，请在官方订单页完成登录")
    }
    fun cleanTarget(url: String): String {
        val u = url.toHttpUrlOrNull()
        val default = entries.firstOrNull { allowed(url) && origin(it) == origin(url) } ?: orders
        if (u == null || !readable(url) || blocked.containsMatchIn(u.pathSegments.joinToString("/"))) return default
        return if (reader.containsMatchIn(u.encodedPath) && u.query == null) u.newBuilder().fragment(null).build().toString() else default
    }
    fun sameOriginLink(from: String, link: String): Boolean {
        if (!readable(link) || !readable(from) || origin(from) != origin(link) || blocked.containsMatchIn(link)) return false
        val url = link.toHttpUrlOrNull() ?: return false
        val path = url.pathSegments.joinToString("/")
        return '%' !in path && !blocked.containsMatchIn(path) && !blocked.containsMatchIn(url.query.orEmpty()) &&
            url.queryParameterNames.none(privateArgument::containsMatchIn) && reader.containsMatchIn(path)
    }
    companion object {
        val blocked = Regex("login|passport|captcha|payment|cashier|verify|oauth|delete|remove|confirm|cancel|receive|submit|modify|refund|signorder|accept|create|update|buy|checkout|subscribe|logout", RegexOption.IGNORE_CASE)
        val privateArgument = Regex("token|cookie|session|authorization|callback|redirect|returnurl|targeturl|goto|password|secret|passport", RegexOption.IGNORE_CASE)
        val reader = Regex("logistic|express|waybill|track|delivery|shipment|order.*(list|detail)|item[.]action", RegexOption.IGNORE_CASE)
        fun load(context: Context): Map<String, Site> = wire.decodeFromString<Map<String, Site>>(context.resources.openRawResource(R.raw.channels).bufferedReader().use { it.readText() }).filterKeys { it in bindableChannels }
    }
}

@Serializable
class Session(val target: String, val cookies: Map<String, String>,
              val scoped: List<WebCookie> = emptyList()) {
    fun header(site: Site, url: String): String {
        require(site.readable(url))
        val u = requireNotNull(url.toHttpUrlOrNull())
        val value = if (scoped.isEmpty()) cookies[site.origin(url)].orEmpty()
            else scoped.mapNotNull { it.valid(site) }.filter { it.matches(u) }
                .sortedByDescending { it.path.length }.joinToString("; ") { it.name + "=" + it.value }
        return value.also {
        require('\n' !in it && '\r' !in it && it.length < 65536) { "登录信息格式无效，请重新登录" }
        }
    }
    fun validate(site: Site, channel: String, uid: String) {
        if (!site.readable(target) || cookies.keys.any { !site.readable(it) } || site.identity(channel, cookies) != uid) {
            throw ChannelProblem("verification", "当前网页身份与已绑定的账号不符，请换回原账号")
        }
    }
}

@Serializable
data class Page(val verified: Boolean = false, val rows: List<Shipment> = emptyList(),
    val maskedNick: String = "", val boundTail: String = "")
class LoginResult(val session: Session, val identity: String, val rows: List<Shipment>, val method: String,
    val maskedNick: String = "", val boundTail: String = "")
class ChannelProblem(val reason: String, val detail: String) : Exception(detail)
fun expired(): Nothing = throw ChannelProblem("cookie_expired", "登录已失效，只重试无法恢复，请重新登录")
fun unreadable(): Nothing = throw ChannelProblem("parse", "网页未提供可识别的物流单号和状态，请打开官方物流详情再读取")
fun challenge(): Nothing = throw ChannelProblem("captcha", "平台要求安全验证，请到官方网页完成验证")
fun Shipment.normalized() = copy(tracking = tracking.compact.uppercase(), pickedAt = normalizeTime(pickedAt),
    phone = Rules.inferTail(phone), traces = traces.take(100).map { safe(it, 500) })
fun normalizeTime(raw: String): String = runCatching {
    when {
        raw.matches(Regex("[0-9]{10}")) -> Instant.ofEpochSecond(raw.toLong())
        raw.matches(Regex("[0-9]{13}")) -> Instant.ofEpochMilli(raw.toLong())
        raw.matches(Regex("\\d{4}-\\d\\d-\\d\\d \\d\\d:\\d\\d:\\d\\d")) -> LocalDateTime.parse(raw,
            DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss")).atZone(ZoneId.of("Asia/Shanghai")).toInstant()
        else -> Instant.parse(raw)
    }.toString()
}.getOrDefault("")

/** Parse recognised logistics objects only. Order identifiers alone are never tracking numbers. */
object Logistics {
    private val timed = Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}:[0-9]{2}")
    private val valid = Regex("[A-Z0-9][A-Z0-9_-]{5,63}")
    private fun JsonElement?.text() = (this as? JsonPrimitive)?.contentOrNull.orEmpty().trim().take(500)
    private fun JsonObject.canonical() = mapKeys { it.key.lowercase().replace("_", "") }
    private fun Map<String,JsonElement>.first(keys: List<String>) =
        keys.firstNotNullOfOrNull { get(it).text().takeIf(String::isNotBlank) }.orEmpty()
    private fun latest(events: List<String>): List<String> {
        val list = events.distinct()
        return (if (list.all { timed.containsMatchIn(it) }) list.sortedByDescending { it.take(19).replace('T',' ') } else list).take(100)
    }
    private fun traces(row: Map<String, JsonElement>): List<String> = with(LogisticsFields) {
        for (name in traceKeys) {
            val entries = when (val obj = row[name]) {
                is JsonArray -> obj
                is JsonObject -> obj.canonical()["transitstepinfo"] as? JsonArray
                else -> null
            } ?: continue
            val lines = entries.take(100).mapNotNull {
                if (it is JsonObject) {
                    val event = it.canonical()
                    val detail = event.first(traceText)
                    if (detail.isBlank()) null else (event.first(traceTime) + " " + detail).trim()
                } else it.text().takeIf(String::isNotBlank)
            }
            if (lines.isNotEmpty()) return latest(lines)
        }
        val detail = row.first(listOf("operemark","opetitle"))
        if (detail.isBlank()) emptyList() else listOf((row["opetime"].text()+" "+detail).trim())
    }
    /** Merge only named fragments with exactly one waybill. Never propagate an order-level code across a split. */
    private fun shipment(node: JsonObject): Shipment? = with(LogisticsFields) {
        val row = node.canonical().toMutableMap()
        val sections = listOf(row) + parts.mapNotNull { (row[it] as? JsonObject)?.canonical() }
        val ids = sections.flatMap { part -> tracking.mapNotNull { k ->
            part[k]?.text()?.compact?.uppercase()?.takeIf { valid.matches(it) && it.any(Char::isDigit) }
        } }.distinct()
        val no = ids.singleOrNull() ?: return null
        for (section in sections.drop(1)) for ((key,value) in section) {
            if (row[key] == null || row[key] == JsonNull || row[key]?.jsonEmptyString() == true) row[key] = value
        }
        val events = traces(row)
        val state = row.first(status)
        val pickup = row.first(code)
        if (state.all(Char::isDigit) && events.isEmpty() && pickup.isBlank()) return null
        Shipment(no, state, pickup, row.first(courier), row.first(title), row.first(shop), row.first(location),
            row.first(address), row.first(phone), row.first(eta), row.first(pickedAt), events).normalized()
    }
    private fun JsonElement.jsonEmptyString() = this is JsonPrimitive && content.isBlank()
    fun parse(json: String): List<Shipment> {
        val root = try { wire.parseToJsonElement(json) } catch (_: IllegalArgumentException) { return emptyList() }
        val result = linkedMapOf<String,Shipment>()
        var visited = 0
        fun visit(node: JsonElement, depth: Int) {
            if (depth > 15 || ++visited > 10_000 || result.size >= 200) return
            if (node is JsonObject) {
                shipment(node)?.let { item ->
                    val old = result[item.tracking]
                    result[item.tracking] = if (old == null) item else old.copy(
                        status = old.status.ifBlank { item.status }, code = old.code.ifBlank { item.code },
                        courier = old.courier.ifBlank { item.courier }, title = old.title.ifBlank { item.title },
                        shop = old.shop.ifBlank { item.shop }, location = old.location.ifBlank { item.location },
                        address = old.address.ifBlank { item.address }, phone = old.phone.ifBlank { item.phone },
                        eta = old.eta.ifBlank { item.eta }, pickedAt = old.pickedAt.ifBlank { item.pickedAt },
                        traces = latest(old.traces + item.traces))
                }
                node.values.forEach { if (it is JsonObject || it is JsonArray) visit(it, depth + 1) }
            } else if (node is JsonArray) node.forEach { visit(it, depth + 1) }
        }
        visit(root, 0)
        return result.values.toList()
    }
}

class ChannelClient(private val context: Context) {
    val sites = Site.load(context)
    private val native = OkHttpClient.Builder().cookieJar(CookieJar.NO_COOKIES).followRedirects(false)
        .followSslRedirects(false).connectTimeout(4, TimeUnit.SECONDS).callTimeout(6, TimeUnit.SECONDS).build()
    private suspend fun request(session: Session, site: Site, url: String): String {
        val header = session.header(site, url)
        if (header.isBlank()) return ""
        val req = Request.Builder().url(url).header("Cookie", header).get().build()
        return suspendCancellableCoroutine { waiting ->
            val call = native.newCall(req)
            waiting.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (waiting.isActive) waiting.resumeWith(Result.failure(e))
                }
                override fun onResponse(call: Call, response: Response) {
                    val result = runCatching { response.use(::bodyOf) }
                    if (waiting.isActive) waiting.resumeWith(result)
                }
            })
        }
    }
    private fun bodyOf(res: Response): String {
        when {
            res.code == 401 -> expired()
            res.code == 429 -> throw ChannelProblem("rate_limit", "平台访问过于频繁，请稍后再试")
            res.code == 403 -> challenge()
            res.isRedirect && Regex("login|passport", RegexOption.IGNORE_CASE).containsMatchIn(res.header("Location").orEmpty()) -> expired()
            !res.isSuccessful -> return ""
        }
        val source = res.body?.source() ?: return ""
        if (source.request(3_000_001)) return ""
        val body = source.readString(res.body?.contentType()?.charset(Charsets.UTF_8) ?: Charsets.UTF_8)
        if (body.contains("FAIL_SYS_SESSION_EXPIRED") || body.contains("请先登录后查看")) expired()
        if (body.contains("请完成安全验证") || body.contains("FAIL_SYS_USER_VALIDATE")) challenge()
        return body
    }
    private fun extract(text: String, base: String): List<Shipment> {
        if (!text.trimStart().startsWith("<")) return Logistics.parse(text)
        val doc = Jsoup.parse(text, base)
        return doc.select("script[type=application/json],script#__NEXT_DATA__").take(30)
            .flatMap { Logistics.parse(it.data()) }
    }
    private suspend fun nativeRead(site: Site, session: Session): List<Shipment> = withContext(Dispatchers.IO) {
        val url = session.target
        val text = request(session, site, url)
        val result = extract(text, url).toMutableList()
        if (text.trimStart().startsWith("<")) {
            val links = Jsoup.parse(text, url).select("a[href]").filter { Regex("查看物流|查物流|物流详情|跟踪包裹|物流跟踪|订单跟踪").containsMatchIn(it.text()) }
                .map { it.absUrl("href") }.filter { site.sameOriginLink(url, it) }.distinct().take(12)
            for (link in links) {
                ensureActive()
                result += extract(request(session, site, link), link)
            }
        }
        result.distinctBy { it.tracking }
    }
    suspend fun read(a: Account, session: Session, allowWeb: Boolean): ChannelRead {
        val site = sites.getValue(a.channel)
        session.validate(site, a.channel, a.platform_uid)
        // These mobile order lists are client-rendered. A bare HTTP GET often
        // yields a bootstrap document or redirect even for an authenticated user.
        if (allowWeb && a.channel in bindableChannels) {
            return WebSessions.refresh(context, site, session, a)
        }
        val result = try { nativeRead(site, session) } catch (e: IOException) {
            currentCoroutineContext().ensureActive()
            if (!allowWeb) throw e
            emptyList()
        }
        if (result.any { Rules.classify(it.status,it.traces.joinToString("\n"),it.code) != "ignore" }) return ChannelRead(result)
        if (!allowWeb) unreadable()
        return WebSessions.refresh(context, site, session, a)
    }
}
