package com.expresshub.app.data

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonObject

val wire = Json { ignoreUnknownKeys = true; encodeDefaults = true; explicitNulls = false }
const val ACCOUNTS = "channel_accounts"
const val PARCELS = "packages"
const val PICKUPS = "pickup_records"
const val PHONES = "phone_profiles"
const val SETTINGS = "user_settings"
const val LOGS = "sync_logs"
const val LOCAL = "local"
const val CLEAR = "clear"
const val MARKER = "picked_cleared_at"
val remoteTables = listOf(ACCOUNTS, PARCELS, PICKUPS, PHONES, SETTINGS)

@Serializable
data class Failure(val reason: String, val detail: String, val whenAt: String = now())

data class Hub(
    val accounts: Map<String, Account> = emptyMap(), val parcels: Map<String, Parcel> = emptyMap(),
    val pickups: Map<String, Pickup> = emptyMap(), val phones: Map<String, PhoneProfile> = emptyMap(),
    val settings: Map<String, Preference> = emptyMap(), val local: Map<String, String> = emptyMap(),
    val queued: Int = 0,
) {
    private fun waiting(a: Account) = local.containsKey("quota/" + a.client_account_id)
    val waitingForSlot get() = accounts.values.filter { it.channel in bindableChannels && it.deleted == 0 && waiting(it) }
    val activeAccounts get() = accounts.values.filter { it.channel in bindableChannels && it.deleted == 0 && !waiting(it) }.sortedBy { it.client_account_id }
    fun pref(key: String, default: String = "") = settings[key]?.setting_value ?: default
    fun on(key: String, default: Boolean = true) = pref(key, default.toString()) in listOf("true", "1")
    fun mode(tab: String): String = pref("group_rule_$tab").takeIf { it in groupModes } ?: pref("group_rule", "loc_then_phone")
    fun label(a: Account) = "${channels[a.channel]} · ${a.remark_name}"
    fun accountName(p: Parcel): String = if (p.source_type == "manual") { if (local["screenshot/${p.client_pkg_id}"] == "1") "截图导入" else "手动添加" } else
        pickups[p.client_pkg_id]?.takeIf { it.deleted == 0 }?.account_remark?.takeIf(String::isNotBlank)
            ?: accounts[p.account_client_id]?.remark_name ?: "已解绑"
    fun failure(id: String) = local["error/$id"]?.let { wire.decodeFromString<Failure>(it) }
    fun history(id: String) = local["trace/$id"]?.let { wire.decodeFromString<List<String>>(it) }.orEmpty()
    fun archive(id: String): Pickup? {
        val keep = pref("keep_days", "90").toLongOrNull() ?: 90
        val cutoff = maxOf(epoch(pref(MARKER)), System.currentTimeMillis() - keep * 86_400_000L)
        return pickups[id]?.takeIf { it.deleted == 0 && epoch(it.picked_at) > cutoff }
    }
    fun visible(): List<Parcel> {
        val keep = pref("keep_days", "90").toLongOrNull() ?: 90
        val cutoff = maxOf(epoch(pref(MARKER)), System.currentTimeMillis() - keep * 86_400_000L)
        val list = parcels.filterValues { it.deleted == 0 && it.status_category != "picked" }.toMutableMap()
        for ((id, pickup) in pickups) {
            if (pickup.deleted == 1 || epoch(pickup.picked_at) <= cutoff || parcels[id]?.deleted == 1) continue
            // Archive-only sync is also supported. Never reconstruct an archive from a picked snapshot.
            val item = parcels[id] ?: Parcel(client_pkg_id = id, channel = pickup.channel.ifBlank { "manual" },
                source_type = if (pickup.channel == "manual" || pickup.channel.isEmpty()) "manual" else "channel",
                title = pickup.title, tracking_no = pickup.tracking_no, location_name = pickup.location_name,
                pickup_code = pickup.pickup_code, phone_tail = pickup.phone_tail, courier = Rules.company(pickup.tracking_no))
            list[id] = item.copy(status_category = "picked", status_label = "已取件", updated_at = pickup.picked_at)
        }
        // Parse each timestamp once. Stable tie-breaking matches Swift and ArkTS.
        return list.values.map { it to epoch(it.updated_at) }
            .sortedWith(compareByDescending<Pair<Parcel, Long>> { it.second }.thenBy { it.first.client_pkg_id })
            .map { it.first }
    }
    fun select(tab: String, filter: Filter = Filter()) = visible().filter { it.status_category == tab && filter.matches(it) }
    fun tailOptions() = phones.values.filter { it.hidden == 0 }.sortedBy { it.phone_tail }
}

data class Notice(val id: String, val text: String)
data class ImportSummary(val activeCount: Int, val baselineDropped: Int, val notices: List<Notice>)

/** One copy per database transaction. Values are immutable and only changed rows are written. */
class Ledger(val scope: String, rows: List<Row>) {
    val content = rows.associateBy { it.kind to it.id }.toMutableMap()
    val updates = mutableMapOf<Pair<String, String>, Row>()
    val removals = mutableSetOf<Pair<String, String>>()
    private fun records(kind: String) = content.values.asSequence().filter { it.kind == kind }
    private inline fun <reified V> map(kind: String): Map<String, V> = records(kind).associate { it.id to wire.decodeFromString<V>(it.body) }
    fun state() = Hub(map(ACCOUNTS), map(PARCELS), map(PICKUPS), map(PHONES), map(SETTINGS),
        records(LOCAL).associate { it.id to it.body }, content.values.count { it.revision.isNotEmpty() })
    fun get(kind: String, id: String) = content[kind to id]
    inline fun <reified V> read(kind: String, id: String): V? = get(kind, id)?.let { wire.decodeFromString<V>(it.body) }
    fun put(row: Row) {
        val key = row.kind to row.id
        check(row.scope == scope)
        if (content[key] == row) return
        removals.remove(key)
        content[key] = row
        updates[key] = row
    }
    fun remove(kind: String, id: String) {
        val key = kind to id
        content.remove(key)
        updates.remove(key)
        removals.add(key)
    }
    fun local(id: String, value: String?) {
        if (value == null) remove(LOCAL, id) else put(Row(scope, LOCAL, id, value))
    }
    inline fun <reified V> save(kind: String, id: String, value: V, dirty: Boolean = true) =
        put(Row(scope, kind, id, wire.encodeToString(value), if (dirty) uid() else ""))
    fun save(p: Parcel) = save(PARCELS, p.client_pkg_id, p)
    fun save(a: Account) = save(ACCOUNTS, a.client_account_id, a)
    fun save(r: Pickup) = save(PICKUPS, r.client_pkg_id, r)
    fun save(phone: PhoneProfile) = save(PHONES, phone.phone_tail, phone)
    fun pref(key: String, v: String) = save(SETTINGS, key, Preference(key, v, now()))
    fun parcel(id: String) = read<Parcel>(PARCELS, id)?.takeIf { it.deleted == 0 } ?: error("包裹不存在或已删除")
    fun account(id: String) = read<Account>(ACCOUNTS, id)?.takeIf { it.deleted == 0 } ?: error("账号已解绑")
    fun phone(tail: Tail, manual: Boolean = false) {
        if (tail.digits.isEmpty()) return
        val old = read<PhoneProfile>(PHONES, tail.digits)
        if (old == null || (manual && old.hidden != 0)) {
            save(old?.copy(hidden = 0, source = "manual", updated_at = now()) ?: PhoneProfile(tail.digits, source = if (manual) "manual" else "auto", updated_at = now()))
        }
        if (tail.mask.isNotEmpty()) local("mask/${tail.digits}", tail.mask)
    }
    fun manual(draft: Manual, edit: String? = null): Parcel {
        val old = edit?.let { parcel(it) }
        require(old == null || (old.source_type == "manual" && old.status_category != "picked")) { "该包裹无法编辑" }
        var value = Rules.manual(draft, old)
        require(state().parcels.values.none { it.deleted == 0 && it.client_pkg_id != edit &&
            it.tracking_no.equals(value.tracking_no, true) && (it.status_category != "picked" || state().archive(it.client_pkg_id) != null) }) {
            "这个单号已存在，请勿重复添加"
        }
        if (edit == null && get(PARCELS, value.client_pkg_id) != null) value = value.copy(client_pkg_id = uid())
        if (draft.fromImage) local("screenshot/${value.client_pkg_id}", "1")
        phone(Rules.phone(draft.phone), true)
        save(value)
        return value
    }
    fun changeCode(id: String, text: String) {
        val p = parcel(id)
        require(p.status_category != "picked") { "包裹已经归档" }
        save(p.copy(status_category = "pending", status_label = "待取件", pickup_code = Rules.code(text),
            location_name = if (p.source_type == "manual" && p.location_name == "暂无物流位置") "取件地点待补充" else p.location_name,
            code_source = "manual", updated_at = now()))
    }
    fun correct(id: String, digits: String) {
        val p = parcel(id)
        val tail = Rules.phone(digits)
        require(tail.digits.isNotEmpty() && p.status_category != "picked") { "请选择有效尾号" }
        if (p.source_type == "channel") {
            if (get(LOCAL,"original/$id") == null && get(LOCAL,"fallback/$id")?.body != "1" && p.phone_tail.isNotEmpty())
                local("original/$id",p.phone_tail)
            local("correct/$id", tail.digits.takeUnless { it == get(LOCAL,"original/$id")?.body })
        }
        save(p.copy(phone_tail = tail.digits, updated_at = now()))
        phone(tail, true)
    }
    private fun archive(p: Parcel, source: String, pickedTime: String = "") {
        val id = p.client_pkg_id
        val instant = now()
        val platform = epoch(pickedTime) in 1..(System.currentTimeMillis() + 60_000)
        val remark = read<Account>(ACCOUNTS, p.account_client_id)?.remark_name ?: "手动添加"
        save(p.copy(status_category = "picked", status_label = "已取件", updated_at = instant))
        save(Pickup(id, p.tracking_no, p.title, p.location_name, p.phone_tail, p.pickup_code,
            channel = p.channel, account_remark = remark, picked_at = if (platform) pickedTime else instant,
            picked_source = source, time_source = if (platform) "platform" else "device", updated_at = instant))
    }
    fun pick(id: String) {
        val p = parcel(id)
        if (p.status_category != "picked") archive(p, "manual")
    }
    fun undo(id: String) {
        val archived = state().archive(id) ?: error("归档已清理")
        val p = parcel(id)
        val stamp = now()
        save(archived.copy(deleted = 1, updated_at = stamp))
        save(p.copy(status_category = "pending", status_label = "待取件", updated_at = stamp))
    }
    fun deleteManual(id: String) {
        val p = parcel(id)
        require(p.source_type == "manual") { "只能删除手动添加的单号" }
        val stamp = now()
        save(p.copy(deleted = 1, updated_at = stamp))
        read<Pickup>(PICKUPS, id)?.let { save(it.copy(deleted = 1, updated_at = stamp)) }
    }
    fun clearArchive() {
        val stamp = now()
        save(SETTINGS, MARKER, Preference(MARKER, stamp, stamp), dirty = false)
        put(Row(scope, CLEAR, MARKER, stamp, uid()))
        purge(stamp)
    }
    fun purge(through: String) {
        val cutoff = epoch(through)
        for ((key, row) in map<Pickup>(PICKUPS)) if (epoch(row.picked_at) <= cutoff) remove(PICKUPS, key)
    }
    fun unbind(id: String) {
        save(account(id).copy(deleted = 1, updated_at = now()))
        local("quota/$id", null)
        local("error/$id", null)
    }
    fun bind(a: Account, update: Boolean = false): Account {
        require(a.channel in bindableChannels) { "该平台仅支持手动添加" }
        val hub = state()
        val candidates = hub.activeAccounts.filter { it.channel == a.channel }
        require(hub.waitingForSlot.none { it.channel == a.channel && it.platform_uid == a.platform_uid }) {
            "该账号正在等待名额，请先处理渠道页提示"
        }
        val existing = candidates.find { it.platform_uid == a.platform_uid }
        require(a.platform_uid.isNotEmpty()) { "尚未确认平台身份" }
        require(existing == null || update) { "该账号已经绑定，可更新原 Cookie 或换号" }
        require(existing != null || candidates.size < 3) { "每个渠道最多绑定 3 个账号" }
        val item = (existing ?: a).copy(bind_method = a.bind_method, status = "bound", updated_at = now(),
            masked_nick = a.masked_nick.ifBlank { existing?.masked_nick.orEmpty() },
            phone_tail = a.phone_tail.ifBlank { existing?.phone_tail.orEmpty() })
        save(item)
        local("error/${item.client_account_id}", null)
        return item
    }
    fun acceptRead(id: String, read: ChannelRead): ImportSummary {
        if (read.rows.isNotEmpty()) return ingest(id, read.rows)
        val note = if (read.evidence == "empty") "已核对，当前订单列表为空" else "订单已读，暂未取得运单详情"
        val account = account(id)
        // A list alone cannot advance delivery state or the timestamp of cached logistics.
        save(account.copy(status="bound",updated_at=now()))
        local("error/$id",null)
        local("order-note/$id",note)
        return ImportSummary(0,0,emptyList())
    }
    fun ingest(id: String, items: List<Shipment>): ImportSummary {
        require(items.isNotEmpty()) { "平台未返回可识别的物流记录" }
        val a = account(id)
        val hub = state()
        var dropped = 0
        var count = 0
        val notifications = mutableListOf<Notice>()
        for (s in items.distinctBy { it.tracking.compact.uppercase() }) {
            val no = Rules.tracking(s.tracking)
            val key = "c-" + hash("${a.channel}|${a.platform_uid}|$no").take(60)
            val old = hub.parcels[key] ?: hub.parcels.values.find {
                it.account_client_id == id && it.tracking_no.equals(no, true)
            }
            if (old?.deleted == 1) continue
            val category = Rules.classify(s.status, s.traces.joinToString("\n"), s.code)
            val action = Rules.transition(old?.status_category, category)
            if (action == "ignore") {
                if (category == "picked" && old == null) dropped++
                continue
            }
            val pkgId = old?.client_pkg_id ?: key
            val original = Rules.imported(a, s, old, pkgId, category)
            val p = original.copy(phone_tail = hub.local["correct/$pkgId"] ?: original.phone_tail)
            phone(Tail(p.phone_tail))
            if (s.traces.isNotEmpty()) local("trace/$pkgId", wire.encodeToString(s.traces.take(100).map { safe(it, 500) }))
            val inferred = Rules.recipient(s)
            if (inferred.isNotEmpty()) local("original/$pkgId",inferred)
            if (inferred.isNotEmpty() || old == null) local("fallback/$pkgId",
                if (inferred.isEmpty() && a.phone_tail.isNotEmpty()) "1" else null)
            if (action == "archive") archive(p, "auto", s.pickedAt)
            else if (old?.copy(updated_at = null) != p.copy(updated_at = null)) save(p)
            if (p.status_category == "pending") {
                val title = when {
                    old?.status_category != "pending" && hub.on("notify_on_pending") -> "有新包裹待取件"
                    old?.pickup_code != p.pickup_code && p.pickup_code.isNotEmpty() && hub.on("notify_on_code", false) -> "取件码已更新"
                    p.latest_trace.contains("收费") && p.latest_trace != old?.latest_trace && hub.on("notify_on_fee", false) -> "请留意包裹保管期限"
                    else -> ""
                }
                if (title.isNotEmpty()) notifications += Notice(pkgId, "${hub.label(a)} · $title")
            }
            count++
        }
        require(count + dropped > 0 || items.any { Rules.classify(it.status, it.traces.joinToString("\n"), it.code) != "ignore" }) {
            "未识别物流状态，请打开官方页面确认"
        }
        val stamp = now()
        save(a.copy(last_sync_at = stamp, status = "bound", updated_at = stamp))
        local("error/$id", null)
        local("order-note/$id",null)
        return ImportSummary(count, dropped, notifications)
    }
    fun report(id: String, failure: Failure?, count: Int, elapsed: Long, trigger: String) {
        val a = account(id)
        if (failure != null) {
            local("order-note/$id",null)
            if (failure.reason == "cookie_expired") save(a.copy(status = "expired", updated_at = now()))
            local("error/$id", wire.encodeToString(failure))
        }
        val log = RunLog(uid(), id, a.channel, trigger, if (failure == null) "ok" else "fail",
            failure?.reason.orEmpty(), failure?.detail.orEmpty(), count, elapsed.coerceIn(0, 86_400_000L).toInt())
        save(LOGS, log.client_log_id, log)
    }
    fun merge(kind: String, item: JsonObject): Account? {
        fun <V> accept(id: String, value: V, encode: (V) -> String): Boolean {
            if (!get(kind, id)?.revision.isNullOrBlank()) return false
            put(Row(scope, kind, id, encode(value)))
            return true
        }
        when (kind) {
            ACCOUNTS -> wire.decodeFromJsonElement<Account>(item).let { a ->
                if (accept(a.client_account_id, a) { wire.encodeToString(it) }) return a
            }
            PARCELS -> wire.decodeFromJsonElement<Parcel>(item).let { p -> accept(p.client_pkg_id, p) { wire.encodeToString(it) } }
            PICKUPS -> wire.decodeFromJsonElement<Pickup>(item).let { p -> accept(p.client_pkg_id, p) { wire.encodeToString(it) } }
            PHONES -> wire.decodeFromJsonElement<PhoneProfile>(item).let { p -> accept(p.phone_tail, p) { wire.encodeToString(it) } }
            SETTINGS -> wire.decodeFromJsonElement<Preference>(item).let { p ->
                if (p.setting_key == MARKER && get(CLEAR, MARKER) != null) return null
                if (accept(p.setting_key, p) { wire.encodeToString(it) } && p.setting_key == MARKER) purge(p.setting_value)
            }
        }
        return null
    }
}
