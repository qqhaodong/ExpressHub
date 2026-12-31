package com.expresshub.app.data

import android.os.Build
import com.expresshub.app.auth.Connection
import com.expresshub.app.auth.Vault
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.*
import okhttp3.CookieJar
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.EOFException
import java.io.IOException
import java.net.SocketTimeoutException
import java.util.concurrent.TimeUnit
import java.security.cert.CertificateException
import javax.net.ssl.SSLException
import javax.net.ssl.SSLHandshakeException
import javax.net.ssl.SSLPeerUnverifiedException

class ApiFailure(val status: Int, val number: Int, message: String, val retry: Int = 0,
    val rejectedAccount: String? = null) : Exception(message)
// Conscrypt reports a peer closing before the handshake completes as a handshake exception
// with an EOF cause. Never infer this from a message or retry verification and protocol failures.
private fun Throwable.interruptedHandshake() =
    this is SSLHandshakeException && cause is EOFException && cause?.cause == null

internal fun Throwable.retryableSyncFailure(): Boolean = when (this) {
    is SSLException -> interruptedHandshake()
    is IOException -> true
    is ApiFailure -> status == 429 || status in 500..599
    else -> false
}

fun Throwable.explanation() = when (this) {
    is SSLException -> when {
        interruptedHandshake() -> "安全连接中断，请检查网络后重试"
        this is SSLPeerUnverifiedException || cause is CertificateException -> "服务器证书校验失败"
        else -> "无法建立安全连接，请检查网络或服务器配置"
    }
    is SocketTimeoutException -> "记录服务连接超时"
    is IOException -> "无法连接记录服务，请检查网络"
    is ApiFailure, is IllegalArgumentException, is IllegalStateException -> message ?: "操作未完成"
    else -> "操作未完成，请检查连接后重试"
}

interface Api {
    suspend fun request(path: String, body: JsonObject? = null): JsonObject
}

class Remote(
    private val c: Connection, private val device: String, private val key: String,
    private val retries: Boolean = true,
) : Api {
    private val client = OkHttpClient.Builder()
        .cookieJar(CookieJar.NO_COOKIES).followRedirects(false).followSslRedirects(false)
        .callTimeout(10, TimeUnit.SECONDS).build()
    override suspend fun request(path: String, body: JsonObject?): JsonObject = withContext(Dispatchers.IO) {
        val request = Request.Builder().url("${c.base}/$path").apply {
            if (path != "health") {
                require(key.isNotBlank() && key.all { it.code in 33..126 }) { "请在我的 › 数据同步中填写有效 API 密钥" }
                header("X-Api-Key", key)
                header("X-Device-Id", device)
                header("X-Owner-Key", c.owner)
            }
            if (body != null) post(body.toString().toRequestBody("application/json".toMediaType()))
        }.build()
        val waits = if (retries) listOf(2, 5, 15, 15) else emptyList()
        for (attempt in 0..waits.size) {
            ensureActive()
            try {
                return@withContext client.newCall(request).execute().use { response ->
                    val result = try {
                        wire.parseToJsonElement(response.body?.string().orEmpty()).jsonObject
                    } catch (_: IllegalArgumentException) {
                        throw ApiFailure(response.code, -1, "记录服务返回格式异常 (HTTP ${response.code})")
                    }
                    val number = result["code"]?.jsonPrimitive?.intOrNull
                    if (!response.isSuccessful || number != 0) throw ApiFailure(
                        response.code, number ?: -1, result["msg"]?.jsonPrimitive?.content?.redacted ?: "同步失败",
                        response.header("Retry-After")?.toIntOrNull() ?: 0,
                        (result["data"] as? JsonObject)?.get("client_account_id")?.jsonPrimitive?.contentOrNull)
                    result.getValue("data").jsonObject
                }
            } catch (e: Exception) {
                if (attempt == waits.size || !e.retryableSyncFailure()) throw e
                delay(maxOf(waits[attempt], (e as? ApiFailure)?.retry ?: 0).coerceAtMost(60) * 1000L)
            }
        }
        error("同步失败")
    }
    suspend fun test() {
        require(request("health")["db"]?.jsonPrimitive?.content == "ok") { "数据库未就绪" }
        request("stats/summary")
    }
}

private fun JsonObject.items(key: String) = this[key]?.jsonArray.orEmpty()
private fun JsonObject.field(key: String) = getValue(key).jsonPrimitive.content

fun heartbeatDue(stamp: String?, current: Long = System.currentTimeMillis()): Boolean {
    val last = stamp?.toLongOrNull() ?: return true
    return last <= 1 || last > current || current - last >= 600_000L
}

/** Choose connected rows together, so an undo cannot arrive without its matching tombstone. */
fun batch(rows: List<Row>, blocked: Set<String> = emptySet()): List<Row> {
    val withheld = if (blocked.isEmpty()) emptySet() else rows.filter {
        it.kind == PARCELS && wire.decodeFromString<Parcel>(it.body).account_client_id in blocked
    }.mapTo(mutableSetOf()) { it.id }
    val changed = rows.filter {
        when (it.kind) {
            ACCOUNTS -> it.id !in blocked
            LOGS -> blocked.isEmpty() || wire.decodeFromString<RunLog>(it.body).account_client_id !in blocked
            PARCELS, PICKUPS -> it.id !in withheld
            else -> it.kind in remoteTables
        }
    }
    val grouped = changed.filter { it.kind in listOf(PARCELS, PICKUPS) }.groupBy { it.id }
    return changed.filter { it.kind == ACCOUNTS }.take(100) +
        changed.filter { it.kind == SETTINGS }.take(50) +
        changed.filter { it.kind == LOGS }.take(150) +
        changed.filter { it.kind == PHONES }.take(200) +
        grouped.values.take(150).flatten()
}
fun Ledger.acknowledge(sent: List<Row>, response: JsonObject) {
    val saved = response.getValue("saved_ids").jsonObject
    val aliases = response["account_aliases"]?.jsonObject.orEmpty().mapValues { it.value.jsonPrimitive.content }
    val logs = response["saved_counts"]?.jsonObject?.get(LOGS)?.jsonPrimitive?.intOrNull ?: 0
    val logCount = sent.count { it.kind == LOGS }
    for (row in sent) {
        if (get(row.kind, row.id)?.revision != row.revision) continue
        if (row.kind == ACCOUNTS && get(LOCAL, "quota/${row.id}") != null) local("quota/${row.id}", null)
        when {
            row.kind == LOGS && logs == logCount -> remove(LOGS, row.id)
            row.kind == ACCOUNTS && row.id in aliases -> remove(ACCOUNTS, row.id)
            saved.items(row.kind).any { it.jsonPrimitive.content == row.id } -> put(row.copy(revision = ""))
            else -> error("服务器未确认保存，记录已保留")
        }
    }
    for ((from, to) in aliases) {
        for (p in state().parcels.values.filter { it.account_client_id == from }) {
            val old = get(PARCELS, p.client_pkg_id)!!
            put(old.copy(body = wire.encodeToString(p.copy(account_client_id = to))))
        }
        for (row in content.values.filter { it.kind == LOGS }) {
            val log = wire.decodeFromString<RunLog>(row.body)
            if (log.account_client_id == from) save(LOGS, row.id, log.copy(account_client_id = to))
        }
        remove(ACCOUNTS, from)
        local("quota/$from", null)
        local("error/$from", null)
    }
}

class SyncEngine(private val db: HubDatabase, private val vault: Vault) {
    private val mutex = Mutex()
    suspend fun sync(c: Connection, reset: Boolean = false): Int = withContext(Dispatchers.IO) {
        mutex.withLock {
            val api = Remote(c, vault.device, vault.api(c))
            val scope = c.scope
            if (reset || heartbeatDue(db.dao().row(scope, LOCAL, "registered")?.body)) {
                api.request("devices/register", buildJsonObject {
                    put("device_uuid", vault.device); put("platform", "android"); put("app_version", "1.0.0")
                    put("os_version", Build.VERSION.RELEASE.take(32)); put("device_name", Build.MODEL.redacted.take(64))
                })
                db.edit(scope) { local("registered", System.currentTimeMillis().toString()) }
            }
            val pendingClear = db.dao().row(scope, CLEAR, MARKER)
            if (pendingClear != null) {
                api.request("pickup-records/clear", buildJsonObject { put("confirm", true); put("through", pendingClear.body) })
                db.edit(scope) {
                    if (get(CLEAR, MARKER)?.revision == pendingClear.revision) remove(CLEAR, MARKER)
                }
            }
            var count = 0
            var cap: ApiFailure? = null
            val blocked = mutableSetOf<String>()
            while (true) {
                val sent = batch(db.dao().changes(scope), blocked)
                if (sent.isEmpty()) break
                val result = try {
                    api.request("sync/push", buildJsonObject {
                        put("batch_id", uid())
                        putJsonObject("changes") {
                            sent.groupBy { it.kind }.forEach { (kind, values) ->
                                put(kind, JsonArray(values.map { wire.parseToJsonElement(it.body) }))
                            }
                        }
                    })
                } catch (e: ApiFailure) {
                    val id = e.rejectedAccount ?: throw e
                    val rejected = sent.singleOrNull { it.kind == ACCOUNTS && it.id == id } ?: throw e
                    if (e.status != 403 || e.number != 1003 || !blocked.add(id)) throw e
                    val account = wire.decodeFromString<Account>(rejected.body)
                    db.edit(scope) {
                        if (get(ACCOUNTS,id)?.revision == rejected.revision) local("quota/$id","1")
                    }
                    cap = ApiFailure(403, 1003, "${channels[account.channel]} · ${account.remark_name} 暂无名额，请到渠道页处理")
                    continue
                }
                val aliases = result["account_aliases"]?.jsonObject.orEmpty()
                for ((from, id) in aliases) {
                    vault.session(scope, from)?.let { vault.session(scope, id.jsonPrimitive.content, it) }
                }
                val deleted = db.edit(scope) {
                    acknowledge(sent, result)
                    result["reconciled"]?.jsonObject?.let { applyPage(it) }.orEmpty()
                }
                (aliases.keys + deleted).forEach { vault.session(scope, it, null) }
                count += sent.size
            }
            var cursor = if (reset) null else db.dao().row(scope, LOCAL, "cursor")?.body
            var recoveredCursor = false
            while (true) {
                val page = try {
                    api.request("sync/pull", buildJsonObject {
                        cursor?.let { put("cursor", it) }
                        put("limit", 500)
                    })
                } catch (e: ApiFailure) {
                    if (e.number != 2002 || recoveredCursor || cursor == null) throw e
                    // Keep the old local data and dirty revisions until a new page commits.
                    cursor = null
                    recoveredCursor = true
                    continue
                }
                val next = page.field("next_cursor")
                val more = page.getValue("has_more").jsonPrimitive.boolean
                require(!more || cursor != next) { "同步游标未前进，请恢复数据" }
                val removed = db.edit(scope) {
                    val deleted = applyPage(page)
                    local("cursor", next)
                    local("lastSync", now())
                    deleted
                }
                removed.forEach { vault.session(scope, it, null) }
                cursor = next
                count += remoteTables.sumOf { page.items(it).size }
                if (!more) break
            }
            if (cap != null) throw cap
            count
        }
    }
    private fun Ledger.applyPage(page: JsonObject): List<String> = buildList {
        for (kind in remoteTables) for (item in page.items(kind)) {
            val a = merge(kind, item.jsonObject)
            if (a?.deleted == 1) {
                add(a.client_account_id)
                local("error/${a.client_account_id}", null)
            } else if (a != null && vault.session(scope, a.client_account_id).isNullOrEmpty()) {
                local("error/${a.client_account_id}", wire.encodeToString(Failure("login_required", "本机尚未登录，请重新登录")))
            }
        }
    }
}
