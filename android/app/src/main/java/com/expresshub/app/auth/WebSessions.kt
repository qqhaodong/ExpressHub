package com.expresshub.app.auth

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.net.http.SslError
import android.webkit.*
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.webkit.CookieManagerCompat
import androidx.webkit.WebStorageCompat
import androidx.webkit.WebViewFeature
import com.expresshub.app.R
import com.expresshub.app.data.*
import kotlinx.coroutines.*
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.jsonPrimitive
import java.io.IOException
import kotlin.coroutines.resume

/** All login, re-login and rendered reads share one cookie-cleaning critical section. */
object WebSessions {
    private val gate = Mutex()
    private suspend fun clean() {
        val manager = CookieManager.getInstance()
        suspendCancellableCoroutine { cont -> manager.removeAllCookies { if (cont.isActive) cont.resume(Unit) } }
        manager.flush()
        val storage = WebStorage.getInstance()
        storage.deleteAllData()
        if (WebViewFeature.isFeatureSupported(WebViewFeature.DELETE_BROWSING_DATA)) {
            suspendCancellableCoroutine { cont ->
                WebStorageCompat.deleteBrowsingData(storage) { if (cont.isActive) cont.resume(Unit) }
            }
        }
    }
    private suspend fun install(site: Site, session: Session) {
        val manager = CookieManager.getInstance()
        if (session.scoped.isNotEmpty()) {
            var count = 0
            for (item in session.scoped) {
                if (item.valid(site) == null) continue
                val accepted = suspendCancellableCoroutine { cont ->
                    manager.setCookie(item.origin, item.setting) { if (cont.isActive) cont.resume(it) }
                }
                if (accepted) count++
            }
            if (count == 0) expired()
            return
        }
        // Legacy/manual headers have no domain information. They remain host-only.
        for ((origin, header) in session.cookies) {
            if (!site.readable(origin) || site.origin(origin) != origin) continue
            require('\r' !in header && '\n' !in header) { "请仅粘贴 Cookie 请求头的值" }
            for (pair in header.split(';').map { it.trim() }.filter { it.indexOf('=') > 0 }) {
                val name = pair.substringBefore('=')
                if (name.lowercase() in setOf("domain","path","expires","max-age","secure","httponly","samesite")) continue
                val flags = if (name in listOf("_m_h5_tk", "_m_h5_tk_enc") || name in site.identity) "" else "; HttpOnly"
                suspendCancellableCoroutine { cont ->
                    manager.setCookie(origin, "$pair; Path=/; Secure$flags") { if (cont.isActive) cont.resume(Unit) }
                }
            }
        }
    }
    suspend fun <T> withPage(context: Context, site: Site, initial: Session? = null, action: suspend (OrderPage) -> T): T =
        withContext(Dispatchers.Main.immediate) {
            gate.withLock {
                withTimeout(3_000) { clean() }
                var page: OrderPage? = null
                try {
                    CookieManager.getInstance().setAcceptCookie(true)
                    if (initial != null) install(site, initial)
                    val active = OrderPage(context, site)
                    page = active
                    action(active)
                } finally {
                    withContext(NonCancellable) {
                        try { page?.destroy() } finally { withTimeout(2_000) { clean() } }
                    }
                }
            }
        }
    suspend fun refresh(context: Context, site: Site, session: Session, account: Account): ChannelRead =
        withPage(context, site, session) { page ->
            page.setViewport()
            page.load(session.target)
            while (!page.finished && page.failure == null) delay(120)
            if (page.failure != null) throw IOException("无法打开官方订单页")
            delay(850)
            val result = try {
                page.confirm(account.channel, false)
            } catch (e: ChannelProblem) {
                if (e.reason == "login_required") expired()
                throw e
            }
            result.session.validate(site, account.channel, account.platform_uid)
            if (result.rows.isNotEmpty()) ChannelRead(result.rows)
            else {
                val url = page.view.url
                val proof = page.route("evidence")
                if (proof != "orders" && proof != "empty") unreadable()
                delay(320)
                if (page.route("evidence") != proof || page.view.url != url) unreadable()
                page.assertIdentity(account.channel,account.platform_uid)
                ChannelRead(emptyList(),proof)
            }
        }
}

@SuppressLint("SetJavaScriptEnabled")
class OrderPage(context: Context, private val site: Site) {
    val view = WebView(context)
    var finished = false
    var failure: String? = null
    var onChange: (String) -> Unit = {}
    private val timer = Handler(Looper.getMainLooper())
    private var navigation = 0
    private var closed = false
    private fun beginNavigation() {
        val task = ++navigation
        timer.removeCallbacksAndMessages(null)
        finished = false
        failure = null
        timer.postDelayed({
            if (!closed && task == navigation && !finished && failure == null) {
                failure = "官方页面加载超时，请检查网络或尝试备用入口"
                view.stopLoading()
                onChange(failure!!)
            }
        }, 25_000)
    }
    private fun checkDocument(url: String) {
        if (closed || failure != null || finished || !site.allowed(url)) return
        val task = navigation
        val origin = site.origin(url)
        // A slow, unrelated subresource must not prevent confirmation of an
        // interactive document. Do not read a form value or page text here.
        view.evaluateJavascript("document.readyState !== 'loading' && !!document.body && (document.body.childElementCount > 0 || document.body.innerText.trim().length > 0)") { result ->
            if (closed || task != navigation || failure != null || finished) return@evaluateJavascript
            val target = view.url ?: return@evaluateJavascript
            if (!site.allowed(target) || origin != site.origin(target)) return@evaluateJavascript
            if (result != "true") {
                timer.postDelayed({ if (!closed && task == navigation) checkDocument(url) }, 350)
                return@evaluateJavascript
            }
            finished = true
            timer.removeCallbacksAndMessages(null)
            val login = Regex("login|passport|auth", RegexOption.IGNORE_CASE).containsMatchIn(target.substringBefore('?'))
            onChange(if (login) "请在官方网页完成登录，进入订单或物流详情" else "在官方订单或物流详情页点「确认读取」")
        }
    }
    private val reader = context.resources.openRawResource(R.raw.reader).bufferedReader().use { it.readText() }
    private val result = context.resources.openRawResource(R.raw.result).bufferedReader().use { it.readText() }
    init {
        with(view.settings) {
            javaScriptEnabled = true
            domStorageEnabled = true
            allowContentAccess = false
            allowFileAccess = false
            mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
            javaScriptCanOpenWindowsAutomatically = false
            setSupportMultipleWindows(false)
            cacheMode = WebSettings.LOAD_NO_CACHE
            safeBrowsingEnabled = true
        }
        CookieManager.getInstance().setAcceptThirdPartyCookies(view, false)
        view.webViewClient = object : WebViewClient() {
            override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                if (!request.isForMainFrame) return request.url.scheme != "https"
                if (!site.allowed(request.url.toString())) {
                    onChange("已阻止跳转到非本渠道页面")
                    return true
                }
                return false
            }
            override fun onPageStarted(view: WebView, url: String, favicon: Bitmap?) {
                beginNavigation()
                if (!site.allowed(url)) {
                    view.stopLoading()
                    failure = "仅允许本渠道官方网页"
                }
                onChange(failure ?: "正在打开官方网页…")
            }
            override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                if (request.isForMainFrame) {
                    failure = "官方页面加载失败（${error.errorCode}），请检查网络或切换备用入口"
                    onChange(failure!!)
                }
            }
            override fun onReceivedHttpError(view: WebView, request: WebResourceRequest, response: WebResourceResponse) {
                if (request.isForMainFrame && response.statusCode >= 400) {
                    failure = "官方页面返回 ${response.statusCode}，请尝试备用入口"
                    onChange(failure!!)
                }
            }
            override fun onReceivedSslError(view: WebView, handler: SslErrorHandler, error: SslError) {
                handler.cancel()
                failure = "官方站点证书验证失败，未读取登录信息"
                onChange(failure!!)
            }
            override fun onPageCommitVisible(view: WebView, url: String) = checkDocument(url)
            override fun onPageFinished(view: WebView, url: String) = checkDocument(url)
        }
    }
    fun setViewport() {
        val metrics = view.resources.displayMetrics
        view.measure(View.MeasureSpec.makeMeasureSpec(metrics.widthPixels, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(metrics.heightPixels, View.MeasureSpec.EXACTLY))
        view.layout(0, 0, metrics.widthPixels, metrics.heightPixels)
    }
    fun load(url: String) {
        require(site.allowed(url)) { "请使用官方入口" }
        beginNavigation()
        onChange("连接官方网页中…")
        view.loadUrl(url)
    }
    private suspend fun evaluate(script: String): String = suspendCancellableCoroutine { cont ->
        view.evaluateJavascript(script) { value ->
            if (cont.isActive) cont.resume(runCatching { wire.parseToJsonElement(value).jsonPrimitive.content }.getOrDefault(""))
        }
    }

    private val routes = context.resources.openRawResource(R.raw.route).bufferedReader().use { it.readText() }

    /** Await the actual rendered data. DOM readiness alone can precede the
     * order list by several seconds on both mobile shopping sites. */
    suspend fun route(action: String = "state", index: Int = 0): String {
        require(action in setOf("state","evidence","filter","detail","tabPoint","waybillPoint") && index in 0 until 24)
        if (failure != null) throw ChannelProblem("network",failure!!)
        val url = view.url.orEmpty()
        if (!finished || !site.readable(url)) return "loading"
        val response = evaluate("$routes('$action',$index)")
        return when {
            response in listOf("orders","network","captcha","login","loading","outside","detail","empty","opened","filtered","blocked","scrolled") -> response
            response.matches(Regex("point:[0-9]{1,4}:[0-9]{1,4}")) -> response
            response.matches(Regex("list:[0-9]{1,4}:[0-9]{1,4}")) -> response
            else -> "loading"
        }
    }


    /** WebView's mobile order lists use native touch on some versions. Never
     * use physical screen coordinates, a neighbouring action or a stale layout.
     * Two independent hit-tests must agree on the exact control in this view. */
    suspend fun pressOrder(filter: Boolean, index: Int = 0): String {
        val action = if (filter) "tabPoint" else "waybillPoint"
        val original = view.url
        var previous = ""
        repeat(5) {
            val point = route(action,index)
            if (view.url != original || !finished) return "changed"
            if (point.startsWith("point:") && point == previous) {
                val values = point.split(':')
                val px = values[1].toInt()
                val py = values[2].toInt()
                if (px !in 5..9995 || py !in 5..9995 || view.width < 100 || view.height < 100) return "blocked"
                val x = px * view.width / 10000f
                val y = py * view.height / 10000f
                val down = android.os.SystemClock.uptimeMillis()
                fun touch(which: Int): Boolean {
                    val motion = android.view.MotionEvent.obtain(down,android.os.SystemClock.uptimeMillis(),which,x,y,0)
                    motion.source = android.view.InputDevice.SOURCE_TOUCHSCREEN
                    try { return view.dispatchTouchEvent(motion) }
                    finally { motion.recycle() }
                }
                if (!touch(android.view.MotionEvent.ACTION_DOWN)) return "unhandled"
                try {
                    delay(64)
                    val check = route(action,index)
                    if (view.url != original || point != check) {
                        touch(android.view.MotionEvent.ACTION_CANCEL)
                        return "changed"
                    }
                    touch(android.view.MotionEvent.ACTION_UP)
                } catch (e: Exception) {
                    touch(android.view.MotionEvent.ACTION_CANCEL)
                    throw e
                }
                return if(filter) "filtered" else "opened"
            }
            if (point != "scrolled" && !point.startsWith("point:")) return point
            previous = point
            delay(100)
        }
        return "unstable"
    }

    fun assertIdentity(channel: String, uid: String) {
        val manager = CookieManager.getInstance()
        val origins = (site.entries + view.url.orEmpty()).distinct().filter(site::readable)
        val headers = origins.associate { site.origin(it) to manager.getCookie(it).orEmpty() }
        if (site.identity(channel, headers) != uid) throw ChannelProblem("verification","官方网页与已绑定的账号不一致")
    }

    suspend fun waitForContent(detail: Boolean = false, afterFilter: Boolean = false): String {
        val start = android.os.SystemClock.elapsedRealtime()
        var previous = ""
        var repeats = 0
        while (true) {
            delay(180)
            val s = route()
            if (s == previous) repeats++ else repeats = 0
            previous = s
            val elapsed = android.os.SystemClock.elapsedRealtime() - start
            when (s) {
                "captcha" -> challenge()
                "login" -> if (repeats >= 3) expired()
                "network" -> if (repeats >= 2) throw IOException("官方网页暂时不可用")
                "outside" -> throw ChannelProblem("verification","请进入官方订单或物流详情")
                "detail" -> if (repeats >= 1) return s
                "empty" -> if (!detail && repeats >= 3 && elapsed >= 1000) return s
                else -> if (!detail && s.startsWith("list:") && repeats >= 1 &&
                    (!afterFilter || elapsed >= 850) && (s.substringAfterLast(':') != "0" ||
                    repeats >= 7)) return s
            }
        }
    }

    suspend fun confirm(channel: String, manual: Boolean): LoginResult {
        val url = view.url.orEmpty()
        require(finished && site.allowed(url) && failure == null) { failure ?: "请等待官方页面加载完成" }
        require(site.readable(url)) { "请返回本渠道的订单或物流详情页" }
        when (evaluate(reader)) {
            "captcha" -> challenge()
            "login_required" -> throw ChannelProblem("login_required", "请先在官方网页完成登录")
            "reading" -> Unit
            "unrecognized" -> throw ChannelProblem("verification", "尚未确认订单页，请进入我的订单或物流详情再读取")
            else -> throw ChannelProblem("parse", "官方网页内容读取失败，请等页面加载完成后重试")
        }
        val snapshot = withTimeout(10_000) {
            var text = ""
            while (text.isBlank()) {
                delay(150)
                require(view.url == url && failure == null) { "页面已切换，请重新读取" }
                text = evaluate(result)
            }
            when (text) {
                "network" -> throw ChannelProblem("network", "官方订单页复核失败，请检查网络后重试")
                "login_required" -> throw ChannelProblem("login_required", "请先在官方网页完成登录")
                "captcha" -> challenge()
            }
            require(text.length <= 3_000_000) { "当前页面数据过大，请进入单个物流详情" }
            wire.decodeFromString<Page>(text)
        }
        require(snapshot.verified && view.url == url) { "无法确认官方订单页" }
        val manager = CookieManager.getInstance()
        val origins = (site.entries + url).distinct().filter(site::readable)
        val cookies = origins.associate { site.origin(it) to manager.getCookie(it).orEmpty() }.filterValues { it.isNotBlank() }
        val identity = site.identity(channel, cookies)
        val target = site.cleanTarget(url)
        require(!cookies[site.origin(target)].isNullOrBlank()) { "缺少该订单页的登录状态，请回订单中心登录" }
        val nickname = snapshot.maskedNick.takeIf { it.length in 4..5 && it.substring(1,4) == "***" }.orEmpty()
        val tail = snapshot.boundTail.takeIf { it.matches(Regex("[0-9]{4}")) }.orEmpty()
        val scoped = if (WebViewFeature.isFeatureSupported(WebViewFeature.GET_COOKIE_INFO)) {
            origins.flatMap { source ->
                CookieManagerCompat.getCookieInfo(manager, source).mapNotNull { WebCookie.capture(site, source, it) }
            }.distinctBy {
                val parsed = it.valid(site)
                listOf(parsed?.domain, parsed?.path, parsed?.name)
            }
        } else emptyList()
        val session = Session(target, cookies, scoped)
        if (scoped.isNotEmpty()) {
            require(session.header(site, target).isNotBlank()) { "订单页会话不完整，请在订单列表重新核验" }
        }
        return LoginResult(session, identity, snapshot.rows.take(200).map { it.normalized() },
            if (manual) "manual_cookie" else "web_auto", nickname, tail)
    }
    fun destroy() {
        closed = true
        timer.removeCallbacksAndMessages(null)
        onChange = {}
        view.stopLoading()
        (view.parent as? android.view.ViewGroup)?.removeView(view)
        view.clearHistory()
        view.clearCache(true)
        view.webViewClient = WebViewClient()
        view.destroy()
    }
}
