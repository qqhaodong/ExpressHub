package com.expresshub.app

import android.app.Application
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Network
import android.os.SystemClock
import android.widget.Toast
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.expresshub.app.auth.*
import com.expresshub.app.data.*
import com.expresshub.app.worker.RefreshWorker
import kotlinx.coroutines.*
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.*
import kotlinx.coroutines.sync.Mutex
import java.io.IOException
import java.net.SocketTimeoutException

data class Refresh(val trigger: String = "", val names: Map<String, String> = emptyMap(),
    val result: Map<String, String> = emptyMap(), val active: Boolean = false) {
    val done get() = result.values.count { it != "running" && it != "idle" }
    val failed get() = result.values.count { it == "fail" }
    val current get() = names.filterKeys { result[it] == "running" }.values.firstOrNull().orEmpty()
    val fraction get() = if (names.isEmpty()) 0f else done.toFloat() / names.size
}

class ExpressApp : Application() {
    val db by lazy { HubDatabase.open(this) }
    val vault by lazy { Vault(this) }
    val channelClient by lazy { ChannelClient(this) }
    val sync by lazy { SyncEngine(db, vault) }
    val refresh = MutableStateFlow(Refresh())
    private val refreshGate = Mutex()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    val connection by lazy { MutableStateFlow(vault.config()) }
    val syncStatus = MutableStateFlow("")
    private val requests = Channel<Connection>(Channel.CONFLATED)
    private val syncGate = Mutex()

    override fun onCreate() {
        super.onCreate()
        scope.launch {
            for (c in requests) {
                delay(180)
                if (connection.value == c && (!db.snapshot(c.scope).on("wifi_only",false) || wifi())) synchronize(c)
            }
        }
        // Resend only durable pending records. A path change must never log in to a shop.
        val connectivity = getSystemService(ConnectivityManager::class.java)
        connectivity.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            private var usable: Pair<Network, Boolean>? = null
            override fun onLost(network: Network) {
                if (usable?.first == network) usable = null
            }
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) {
                if (!caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)) {
                    onLost(network)
                    return
                }
                val route = network to caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
                if (usable == route) return
                usable = route
                scope.launch {
                    val c = connection.value
                    if (c.base.isBlank() || vault.api(c).isBlank()) return@launch
                    val pending = db.snapshot(c.scope)
                    if (pending.queued > 0 && (route.second || !pending.on("wifi_only", false))) requestSync(c)
                }
            }
        })
        val system = getSystemService(NotificationManager::class.java)
        system.createNotificationChannel(NotificationChannel("packages", "取件与账号提醒", NotificationManager.IMPORTANCE_DEFAULT))
    }
    fun requestSync(c: Connection) { requests.trySend(c) }
    suspend fun synchronize(c: Connection, reset: Boolean = false): Boolean = withContext(Dispatchers.IO) {
        syncGate.lock()
        try {
            if (connection.value != c) return@withContext false
            if (c.base.isBlank() || vault.api(c).isBlank()) {
                syncStatus.value = "记录保存在本机，可在「我的」配置同步"
                return@withContext false
            }
            syncStatus.value = if (reset) "正在恢复记录…" else "正在同步…"
            val n = sync.sync(c, reset)
            val hub = db.snapshot(c.scope)
            if (connection.value == c) {
                RefreshWorker.schedule(this@ExpressApp, hub)
                syncStatus.value = if (reset) "恢复完成，已处理 $n 条变更。购物账号需在本机登录" else "已同步 · " + friendly(now(), "HH:mm:ss")
            }
            true
        } catch (e: CancellationException) { throw e }
        catch (e: Exception) {
            if (connection.value == c) syncStatus.value = "同步失败 · " + e.explanation()
            false
        } finally { syncGate.unlock() }
    }
    fun notifyLocal(notice: Notice) {
        val manager = getSystemService(NotificationManager::class.java)
        if (!manager.areNotificationsEnabled()) return
        val click = PendingIntent.getActivity(this, notice.id.hashCode(),
            Intent(this, MainActivity::class.java).setFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra("open",notice.id), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this,"packages").setSmallIcon(R.drawable.bell)
            .setContentTitle("快递聚合助手").setContentText(notice.text).setAutoCancel(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE).setContentIntent(click).build()
        try { manager.notify(notice.id.hashCode(), notification) } catch (_: SecurityException) { /* 权限刚被撤回 */ }
    }
    fun wifi(): Boolean {
        val service = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        return service.getNetworkCapabilities(service.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
    }
    private fun problem(e: Exception) = when (e) {
        is ChannelProblem -> Failure(e.reason, e.detail)
        is SocketTimeoutException, is TimeoutCancellationException -> Failure("timeout","网络超时，可单独重试")
        is IOException -> Failure("network", "网络连接失败，请检查网络后重试")
        else -> Failure("parse","未能解析有效物流，请打开官方物流页确认")
    }
    private suspend fun refreshOne(c: Connection, hub: Hub, account: Account, trigger: String, timeout: Long): Boolean {
        val id = account.client_account_id
        val start = SystemClock.elapsedRealtime()
        val local = c.scope
        try {
            val session = vault.session(local, id)
                ?: throw ChannelProblem("login_required", "本机尚未登录，请在官方网页登录")
            if (hub.failure(id)?.reason == "cookie_expired") expired()
            val items = withTimeout(timeout) {
                channelClient.read(account, wire.decodeFromString(session), trigger != "bg")
            }
            val summary = db.edit(local) {
                val result = acceptRead(id, items)
                report(id, null, result.activeCount, SystemClock.elapsedRealtime() - start, trigger)
                result
            }
            if (connection.value == c) summary.notices.forEach(::notifyLocal)
            return true
        } catch (e: Exception) {
            if (e is CancellationException && e !is TimeoutCancellationException) throw e
            val issue = problem(e)
            db.edit(local) {
                if (read<Account>(ACCOUNTS,id)?.deleted == 0)
                    report(id, issue, 0, SystemClock.elapsedRealtime() - start, trigger)
            }
            if (issue.reason == "cookie_expired" && hub.failure(id)?.reason != issue.reason && hub.on("notify_on_expired") && connection.value == c) {
                notifyLocal(Notice("account/$id", hub.label(account) + " · 登录已失效"))
            }
            return false
        }
    }
    suspend fun refreshChannels(c: Connection, trigger: String, ids: Set<String>? = null, queue: Boolean = false): Refresh? = withContext(Dispatchers.IO) {
        if (queue) refreshGate.lock() else if (!refreshGate.tryLock()) return@withContext null
        try {
            if (connection.value != c) return@withContext null
            val hub = db.snapshot(c.scope)
            val accounts = hub.activeAccounts.filter { ids == null || it.client_account_id in ids }
            val names = accounts.associate { it.client_account_id to hub.label(it) }
            refresh.value = Refresh(trigger, names, names.mapValues { "idle" }, true)
            scheduleRefresh(accounts) { account, budget ->
                if (connection.value != c) return@scheduleRefresh
                val id = account.client_account_id
                refresh.update { it.copy(result = it.result + (id to "running")) }
                val ok = refreshOne(c,hub,account,trigger,budget)
                refresh.update { it.copy(result = it.result + (id to if (ok) "ok" else "fail")) }
            }
            refresh.value.copy(active = false)
        } finally {
            refresh.update { it.copy(active = false) }
            refreshGate.unlock()
        }
    }
}

@OptIn(ExperimentalCoroutinesApi::class)
class HubModel(application: Application) : AndroidViewModel(application) {
    val app = application as ExpressApp
    val connection = app.connection
    val progress = app.refresh
    val syncStatus = app.syncStatus
    val hub = connection.flatMapLatest { app.db.watch(it.scope) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, Hub())
    private var opened = -31_000L
    val lastRecoveries = MutableStateFlow<Map<String, String>>(emptyMap())
    fun toast(text: String) = Toast.makeText(app, text, Toast.LENGTH_SHORT).show()
    fun launch(block: suspend () -> Unit) = viewModelScope.launch {
        try { block() } catch (e: CancellationException) { throw e }
        catch (e: Exception) { toast(if (e is ChannelProblem) e.detail else e.explanation()) }
    }
    suspend fun <V> edit(block: Ledger.() -> V): V {
        val c = connection.value
        val result = app.db.edit(c.scope, block)
        app.requestSync(c)
        return result
    }
    fun save(text: String = "", change: Ledger.() -> Unit) = launch {
        edit(change)
        if (text.isNotEmpty()) toast(text)
    }
    fun fold(id: String) = launch {
        app.db.edit(connection.value.scope) {
            val key = "fold/$id"
            local(key, if (get(LOCAL,key) == null) "1" else null)
        }
    }
    fun prefer(key: String, text: String) = launch {
        val c = connection.value
        edit { pref(key, text) }
        if (key == "bg_refresh_enabled" || key == "wifi_only") RefreshWorker.schedule(app, app.db.snapshot(c.scope))
    }
    fun foreground() {
        val t = SystemClock.elapsedRealtime()
        if (t - opened < 30_000) return
        opened = t
        launch {
            val c = connection.value
            val h = app.db.snapshot(c.scope)
            if (h.on("auto_refresh_on_open") && (!h.on("wifi_only",false) || app.wifi())) refresh("open")
            else if ((h.queued > 0 || heartbeatDue(h.local["registered"])) &&
                (!h.on("wifi_only",false) || app.wifi()) && app.vault.api(c).isNotBlank()) app.requestSync(c)
        }
    }
    fun refresh(trigger: String, ids: Set<String>? = null) = launch {
        val c = connection.value
        if (progress.value.active) {
            if (trigger != "open") toast("正在刷新，请稍候")
            return@launch
        }
        val before = app.db.snapshot(c.scope)
        if (before.on("wifi_only",false) && !app.wifi()) {
            if (trigger != "open") toast("已设置仅 Wi-Fi 刷新")
            return@launch
        }
        if (ids == null) lastRecoveries.value = emptyMap()
        val result = app.refreshChannels(c, trigger, ids) ?: return@launch
        if (ids != null) {
            val recovered = result.result.keys.filter { result.result[it] == "ok" && before.failure(it) != null }
            lastRecoveries.update { it + recovered.associateWith { id -> result.names.getValue(id) } }
        }
        if (trigger != "open" && result.names.isNotEmpty()) {
            val detail = if (result.failed == 0) "已更新 ${result.done} 个账号"
            else "${result.done - result.failed} 个成功，${result.failed} 个失败，请查看原因"
            toast(detail)
        }
        if (result.names.isEmpty() && trigger != "open") {
            app.synchronize(c)
            toast("没有已绑定的渠道账号 · " + syncStatus.value)
        } else app.requestSync(c)
    }
    suspend fun bind(channel: String, remark: String, result: LoginResult, update: Boolean, target: Account?): Account {
        val c = connection.value
        require(channel in bindableChannels) { "该平台仅支持手动添加" }
        val a = Account(uid(),channel,validated(remark,8,"账号备注").ifEmpty { "主号" },
            result.identity, masked_nick = result.maskedNick, phone_tail = result.boundTail, bind_method = result.method)
        if (target != null) require(target.platform_uid == a.platform_uid && target.channel == channel) {
            "登录的账号与原账号不同，请换回原账号"
        }
        val (saved, imported) = withContext(Dispatchers.IO) {
            var bound: String? = null
            var previous: String? = null
            try {
                app.db.edit(c.scope) {
                    if (target != null) account(target.client_account_id)
                    val active = bind(a,update || target != null)
                    val id = active.client_account_id
                    val summary = if (result.rows.isNotEmpty()) ingest(id,result.rows) else null
                    previous = app.vault.session(c.scope,id)
                    bound = id
                    app.vault.session(c.scope,id,wire.encodeToString(result.session))
                    active to summary
                }
            } catch (e: Exception) {
                bound?.let { app.vault.session(c.scope,it,previous) }
                throw e
            }
        }
        app.requestSync(c)
        val id = saved.client_account_id
        val read = imported?.let { "已处理 ${it.activeCount} 条物流，忽略绑定前历史 ${it.baselineDropped} 条" } ?: "账号已登录"
        toast("$read，正在刷新该账号")
        launch {
            val before = app.db.snapshot(c.scope)
            if (before.on("wifi_only",false) && !app.wifi()) {
                toast("已设置仅 Wi-Fi 刷新，请连接后刷新该账号")
                return@launch
            }
            app.refreshChannels(c,"manual",setOf(id),queue=true)
            app.requestSync(c)
        }
        return saved
    }
    fun unbind(id: String) = launch {
        val c = connection.value
        edit { unbind(id) }
        withContext(Dispatchers.IO) { app.vault.session(c.scope,id,null) }
        toast("已解绑该账号，保留原包裹和取件记录")
    }
    suspend fun test(c: Connection, key: String) = withContext(Dispatchers.IO) {
        Remote(c, app.vault.device, key.ifBlank { app.vault.api(c) }, retries = false).test()
    }
    suspend fun configure(c: Connection, key: String, restore: Boolean) {
        require(!progress.value.active) { "请等待当前刷新完成后再切换同步空间" }
        withContext(Dispatchers.IO) {
            app.vault.configure(c,key.trim().ifBlank { null })
            connection.value = c
            lastRecoveries.value = emptyMap()
            syncStatus.value = ""
        }
        if (restore) { app.synchronize(c,true); toast(syncStatus.value) }
        else { app.requestSync(c); toast("同步配置已保存在本机") }
    }
}
