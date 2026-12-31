package com.expresshub.app

import android.os.Bundle
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import android.view.View
import kotlin.coroutines.resume
import kotlinx.coroutines.delay
import kotlinx.coroutines.suspendCancellableCoroutine
import com.expresshub.app.auth.*
import com.expresshub.app.data.*
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assume
import org.junit.Test
import org.junit.runner.RunWith

/**
 * Opt-in test for a personally signed-in source simulator. Never initiates login,
 * creates a parcel, edits an order or sends a shopping credential to the host.
 * The only optional secret supplied by the workstation is the record-service key.
 */
@RunWith(AndroidJUnit4::class)
class OrderSourceTest {
    private fun report(message: String) {
        InstrumentationRegistry.getInstrumentation().sendStatus(1, Bundle().apply {
            putString("stream", "ORDER_CHECK $message\n")
        })
    }

    @Test fun signedInSource() {
        val app = ApplicationProvider.getApplicationContext<ExpressApp>()
        val input = File(app.filesDir, "order-check")
        Assume.assumeTrue(InstrumentationRegistry.getArguments().getString("orders") == "confirmed" &&
            app.packageName == "com.expresshub.app.debug" && input.exists())
        val lines = try { input.readLines() } finally { check(input.delete()) }
        require(lines.size >= 3 && lines[0] in setOf("jd", "taobao"))
        val (channel, action, nonce) = lines
        require(nonce.matches(Regex("[a-f0-9]{32}")))
        require(action in setOf("status", "publish", "verify", "binding", "refresh", "probe", "alternative", "first", "second", "list"))
        val config = Connection()
        check(app.connection.value == config && app.vault.config() == config)
        runBlocking {
            withTimeout(100_000) {
                val initial = app.db.snapshot(config.scope)
                val local = initial.activeAccounts.filter {
                    it.channel == channel && it.platform_uid.isNotBlank() && it.bind_method == "web_auto" &&
                        app.vault.session(config.scope, it.client_account_id) != null
                }
                val ids = local.map { it.client_account_id }.toSet()
                fun active(h: Hub) = h.visible().filter {
                    it.source_type == "channel" && it.channel == channel && it.account_client_id in ids &&
                        it.status_category in setOf("pending", "transit") && it.tracking_no.length >= 6
                }
                fun counts(h: Hub) {
                    val parcels = active(h)
                    val bound = h.activeAccounts.filter { it.client_account_id in ids }
                    val categories = bound.mapNotNull { h.failure(it.client_account_id)?.reason }
                        .filter { it in setOf("captcha","verification","parse","login_required","cookie_expired","network","timeout","rate_limit","unsupported") }
                    report("local=$channel accounts=" + bound.size + " synced=" + bound.count { it.last_sync_at != null } +
                        " pending=" + parcels.count { it.status_category == "pending" } +
                        " transit=" + parcels.count { it.status_category == "transit" } +
                        " traces=" + parcels.count { h.history(it.client_pkg_id).isNotEmpty() } +
                        " queued=" + h.queued + " failure=" + categories.joinToString(",").ifEmpty { "none" })
                }
                counts(initial)
                if (action == "status") return@withTimeout
                check(local.isNotEmpty()) { "No locally verified login" }
                if (action in setOf("first","second","list")) {
                    inspect(app,config,local.single(),when(action) { "list" -> -1; "second" -> 1; else -> 0 })
                    return@withTimeout
                }
                if (action == "probe" || action == "alternative") {
                    probe(app, config, local.single(), action == "alternative")
                    return@withTimeout
                }
                if (action == "publish") {
                    require(lines.size == 4 && lines[3].length in 32..256)
                    val previous = app.vault.api(config)
                    check(previous.isEmpty() || previous == lines[3]) { "Refusing to replace an existing key" }
                    check(app.db.dao().row(config.scope, CLEAR, MARKER) == null)
                    com.expresshub.app.data.Remote(config,app.vault.device,lines[3],false).test()
                    // Do not consume a user-entered key from the device or write it to logs.
                    if (previous.isEmpty()) app.vault.configure(config, lines[3])
                    check(app.synchronize(config)) { "Server did not acknowledge the local queue" }
                    val state = app.db.snapshot(config.scope)
                    counts(state)
                    check(state.queued == 0)
                    report("queue=acknowledged")
                    return@withTimeout
                }
                if (action == "refresh") {
                    require(ids.size == 1 && lines.size == 3)
                    val refresh = app.refreshChannels(config,"manual",ids)
                    val latest = app.db.snapshot(config.scope)
                    counts(latest)
                    check(refresh != null && refresh.failed == 0)
                    check(active(latest).isNotEmpty()) { "No active parcel, not a successful order verification" }
                    return@withTimeout
                }
                val expected = lines.drop(3).toSet()
                check(expected.isNotEmpty() && expected.size == lines.size-3 &&
                    expected.all { it.matches(Regex("[a-f0-9]{64}")) })
                if (action == "binding") {
                    val bindings = local.map { a ->
                        val fields = listOf(a.platform_uid, a.client_account_id, a.channel, a.bind_method)
                        hash(nonce + fields.joinToString("") { it.toByteArray().size.toString() + ":" + it })
                    }
                    check(bindings.toSet().containsAll(expected))
                    report("matched=" + expected.size)
                    return@withTimeout
                }
                val actual = active(initial).mapNotNull { p ->
                    val a = initial.accounts.getValue(p.account_client_id)
                    if (a.status != "bound" || a.last_sync_at == null) return@mapNotNull null
                    orderProof(nonce, a, p)
                }
                check(initial.queued == 0 && actual.toSet().containsAll(expected))
                report("matched=" + expected.size)
            }
        }
    }


    /** Safe diagnostics for first-party pages. Never returns DOM text, URLs,
     * identifiers, executable code, cookies, storage, or form values. */

    /** Check which supported presentation surface the detail uses. Export
     * categories and counts only. No response, frame URL, text or input value. */
    private suspend fun layout(page: OrderPage) {
        val script = """(function(){
          if(!document.body||document.querySelector('input[type=password]')) return 'form';
          const b=document.body, shown=b.innerText||'', els=Array.from(b.querySelectorAll('*')).slice(0,5000);
          const safe = els.filter(e=>e.getClientRects().length>0 && !e.closest('script,style,textarea,input,form,template,noscript,[hidden],[aria-hidden=true]')&&getComputedStyle(e).visibility==='visible');
          const label=safe.map(e=>e.getAttribute('aria-label')||'').join(' ');
          const text=safe.filter(e=>!e.childElementCount).map(e=>e.innerText||'').join(' ');
          const frames = Array.from(document.querySelectorAll('iframe')).slice(0,16);
          let same=0, commerce=0, logistics=0,station=0;
          for(const f of frames){
             try{ const u=new URL(f.src,location.href);
               if(u.origin===location.origin)same++;
               if(/(^|[.])(taobao|tmall|jd)[.]com$/.test(u.hostname))commerce++;
               if(/logis|express|tracking|wuliu|delivery|track|waybill/.test(u.pathname))logistics++;
               if(/cainiao[.]com$/.test(u.hostname))station++;
             }catch(e){}
          }
          const flags = s=>[/快递单号|物流单号|配送单号|运单号|快递编号|包裹单号/.test(s),/快递/.test(s),/物流/.test(s),
            /已签收|签收成功/.test(s),/已取件|完成取件|成功取件|已取走|取出/.test(s),/揽收|运输|派送|发货|在途/.test(s),/代收|凭码取件|待取件/.test(s),
            /安全验证|验证身份|访问过于频繁|滑块/.test(s),/登录|授权|手机号/.test(s),/加载|请稍后/.test(s),/重试|失败|异常|开小差|网络不给力/.test(s),
            /单号/.test(s),/包裹/.test(s),/快\s*递\s*单\s*号/.test(s)].map(Number).join('');
          return [Math.ceil(shown.length/50),els.length,safe.length,frames.length,same,commerce,logistics,station,
            document.querySelectorAll('canvas').length,els.filter(e=>e.shadowRoot!=null).length,
            document.querySelectorAll('svg').length,document.querySelectorAll('[aria-label]').length,
            flags(shown),flags(label),flags(text),flags(shown.replace(/[\s\u200b\u200c\u200d\ufeff]+/g,''))].join('_')
        })()"""
        val diag = suspendCancellableCoroutine { cont ->
            page.view.evaluateJavascript(script) { text ->
                if (cont.isActive) cont.resume(text.trim('"').takeIf { it.matches(Regex("form|[0-9_]{12,160}")) }?:"unavailable")
            }
        }
        report("layout=$diag")
    }

    private suspend fun inspect(app: ExpressApp, config: Connection, a: Account, index: Int) {
        val site = app.channelClient.sites.getValue(a.channel)
        val session = wire.decodeFromString<Session>(app.vault.session(config.scope,a.client_account_id)!!)
        session.validate(site,a.channel,a.platform_uid)
        WebSessions.withPage(app,site,session) { page ->
            page.onChange = { if ("已阻止" in it) report("navigation=blocked") }
            val t = android.os.SystemClock.elapsedRealtime()
            fun log(stage: String, value: String) {
                report("ms=" + (android.os.SystemClock.elapsedRealtime()-t) + " " + stage + "=" + value.replace(':','_'))
            }
            page.setViewport()
            page.load(session.target)
            suspend fun settled(detail: Boolean=false, filter: Boolean=false) = kotlinx.coroutines.withTimeoutOrNull(20500) {
                page.waitForContent(detail, filter)
            } ?: page.route()
            try {
                var state = settled()
                log("start", state)
                val u = android.net.Uri.parse(page.view.url.orEmpty())
                val pathType = u.path.orEmpty().lowercase().split('/').map {
                    when {
                        it.matches(Regex("(?:app|mtb|awp|olist[.]htm|orderlist|order-list|order|list|center|index[.]html?|orderlist_merge[.]shtml|list[.]action|orderlist[.]action|order_list[.]action)")) -> it.replace('.','_')
                        it.contains("orderlist") -> "hasorderlist"
                        it.contains("olist.htm") -> "hasolist"
                        it.contains("order") -> "hasorder"
                        it.isBlank() -> ""
                        else -> "part"
                    }
                }.joinToString("_")
                log("page",pathType.take(98))
                if (!state.startsWith("list:")) {
                    val url = page.view.url.orEmpty()
                    log("origin",if (site.readable(url) && site.origin(url)==site.origin(site.orders)) "primary" else "other")
                    log("path",if (url.substringBefore('?').substringBefore('#') == site.orders) "exact" else "alternate")
                    return@withPage
                }
                page.assertIdentity(a.channel, a.platform_uid)
                if (state.startsWith("list:1:")) {
                    log("filter",page.pressOrder(true))
                    state = settled(filter=true)
                    log("list",state)
                }
                if (index < 0 || !state.startsWith("list:") || state.substringAfterLast(':').toInt() <= index) return@withPage
                page.assertIdentity(a.channel, a.platform_uid)
                log("open",page.pressOrder(false,index))
                var stage = ""
                for (step in 0 until 30) {
                    delay(500)
                    stage = page.route()
                    if (stage in setOf("captcha","login","network")) break
                    if (step in listOf(3,7,14,26) && page.finished) layout(page)
                    if (stage == "detail") { delay(500); layout(page); break }
                    if (step >= 4 && stage.startsWith("list:")) break
                }
                log("result",stage)
                val path = page.view.url?.substringBefore('?')?.substringBefore('#').orEmpty()
                log("target", when {
                    !site.readable(path) -> "other"
                    site.origin(path) == "https://pages-g.m.taobao.com" -> "taoinfo"
                    site.origin(path) == "https://h5.m.taobao.com" -> "taoh5"
                    a.channel == "jd" -> "jd"
                    else -> "official"
                })
                log("route",when {
                    site.readable(path) && Site.reader.containsMatchIn(path.substringAfter(".com/")) -> "logistic"
                    path.contains("wuliu",true) -> "wuliu"
                    path.contains("logis",true) -> "logis"
                    path.contains("package",true) -> "package"
                    path.contains("trace",true) -> "trace"
                    else -> "unknown"
                })
                if (stage.startsWith("list:")) return@withPage
                val got = page.confirm(a.channel,false)
                check(a.platform_uid == got.identity)
                val rows = got.rows.filter { it.tracking.isNotBlank() }
                val groups = rows.groupingBy { Rules.classify(it.status,it.traces.joinToString("\n"),it.code) }.eachCount()
                log("rows",rows.size.toString())
                report("details=" + rows.count { it.traces.isNotEmpty() } + " courier=" + rows.count { it.courier.isNotBlank() } +
                    " title=" + rows.count { it.title.isNotBlank() } + " tails=" + rows.count { it.phone.isNotEmpty() } +
                    " pending=" + (groups["pending"]?:0) + " transit=" + (groups["transit"]?:0) +
                    " picked=" + (groups["picked"]?:0) + " ignored=" + (groups["ignore"]?:0))
            } catch (e: ChannelProblem) { log("failed",e.reason); throw e }
        }
    }

    private suspend fun probe(app: ExpressApp, config: Connection, account: Account, alt: Boolean) {
        val site = app.channelClient.sites.getValue(account.channel)
        val session = wire.decodeFromString<Session>(app.vault.session(config.scope,account.client_account_id)!!)
        session.validate(site, account.channel, account.platform_uid)
        val target = if (alt) site.alternative else session.target
        WebSessions.withPage(app,site,session) { page ->
            val view = page.view
            val manager = android.webkit.CookieManager.getInstance()
            val current = site.entries.associate { site.origin(it) to manager.getCookie(it).orEmpty() }
            val matched = runCatching { site.identity(account.channel,current) == account.platform_uid }.getOrDefault(false)
            report("session=" + (if (matched) "same" else "unknown") + " scoped=" + session.scoped.size +
                " shared=" + session.scoped.count { it.valid(site)?.hostOnly == false } +
                " target=" + (if(target == site.orders) "primary" else "secondary"))
            val metrics = app.resources.displayMetrics
            view.measure(View.MeasureSpec.makeMeasureSpec(metrics.widthPixels, View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(metrics.heightPixels, View.MeasureSpec.EXACTLY))
            view.layout(0, 0, metrics.widthPixels, metrics.heightPixels)
            val start = android.os.SystemClock.elapsedRealtime()
            page.load(target)
            var prev = ""
            var stable = 0
            repeat(48) {
                delay(500)
                val url = view.url.orEmpty()
                val host = if (site.allowed(url)) site.origin(url).removePrefix("https://") else ""
                val category = when {
                    !site.readable(url) -> "other"
                    "login" in host || "passport" in host -> "login"
                    host == "h5.m.taobao.com" -> "taoh5"
                    host == "pages-g.m.taobao.com" -> "taoinfo"
                    host == "buyertrade.taobao.com" -> "taopc"
                    host == "o.m.jd.com" -> "jdm"
                    host == "wqs.jd.com" -> "jdweb"
                    host == "order.jd.com" -> "jdpc"
                    else -> "official"
                }
                val flags = if (category in listOf("other","login") || page.failure != null) "" else
                    suspendCancellableCoroutine { cont ->
                        view.evaluateJavascript("""(function(){
                          if(!document.body || document.querySelector('input[type=password]'))return 'form';
                          const b=document.body.innerText||'';
                          const t=/待收货|已买到的宝贝|我的订单|订单中心|全部订单/.test(b);
                          const d=/快递单号|运单号|物流单号|已签收/.test(b);
                          const buttons=t?Array.from(document.body.querySelectorAll('a,button,span,div,p,li')).filter(n=>/^(查看物流|查物流|跟踪包裹|订单跟踪|查看物流详情|物流跟踪)$/.test((n.innerText||'').trim())&&n.getBoundingClientRect().height>0):[];
                          let s=[t,d,/安全验证|验证身份|安全中心|滑块验证|访问过于频繁|请重试|访问受限/.test(b),/请先登录|账号密码登录|登录已失效|手机号登录|扫码登录|需要登录|登录后继续|去登录/.test(b),/待收货/.test(b),/已发货|运输中|派送中|已出库|等待收货|待签收/.test(b),/已完成|订单取消|已取消/.test(b),/没有相关订单|暂无订单|没有订单|还没有订单|暂无相关订单/.test(b),/订单详情/.test(b),/确认收货/.test(b),/加载中/.test(b),/网络异常|系统异常|网络开小差/.test(b),document.visibilityState==='visible',window.innerWidth>0,document.body.clientHeight>0].map(Number).join('');
                          return s+' controls='+buttons.length+' anchors='+buttons.filter(n=>n.closest('a[href]')).length+' frames='+document.querySelectorAll('iframe').length+' text='+Math.ceil(b.length/100)+' listpath='+Number(/orderlist|olist[.]htm|list[.]action|order[\/]list/i.test(location.pathname))+' wait='+document.querySelectorAll('[aria-busy=true]').length;
                        })()""") { text ->
                            if (cont.isActive) cont.resume(text.trim('"').takeIf { it.matches(Regex("form|[01]{15} controls=[0-9]+ anchors=[0-9]+ frames=[0-9]+ text=[0-9]+ listpath=[01] wait=[0-9]+")) } ?: "unavailable")
                        }
                    }
                val mode = if (page.finished && page.failure == null && category !in listOf("other","login")) page.route().replace(':','_') else "wait"
                val state = "mode=$mode canonical=" + (if (url.substringBefore('?').substringBefore('#') == target) 1 else 0) + " host=$category loaded=" + (if(page.finished) 1 else 0) +
                    " error=" + (if(page.failure!=null) 1 else 0) + " flags=" + flags
                if (state != prev) {
                    prev = state
                    report("ms=" + (android.os.SystemClock.elapsedRealtime()-start) + " " + state)
                    stable = 0
                } else stable++
                if (page.failure != null || stable >= 8 && (category=="login" || flags=="form" || flags.startsWith("1") || flags.startsWith("01"))) return@withPage
            }
        }
    }

    private fun orderProof(nonce: String, account: Account, p: Parcel): String {
        val fields = listOf(account.platform_uid, p.client_pkg_id, p.account_client_id,
            p.channel, p.source_type, p.tracking_no, p.status_category, p.status_label,
            p.phone_tail, p.pickup_code, p.code_source, p.courier, p.title, p.shop,
            p.location_name, p.location_addr, p.eta_text, p.latest_trace)
        return hash(nonce + fields.joinToString("") { it.toByteArray().size.toString() + ":" + it })
    }
}
