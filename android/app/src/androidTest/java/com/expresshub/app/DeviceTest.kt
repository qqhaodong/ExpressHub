package com.expresshub.app

import android.webkit.CookieManager
import androidx.room.Room
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.expresshub.app.auth.*
import com.expresshub.app.data.*
import kotlinx.coroutines.*
import java.net.InetAddress
import java.net.ServerSocket
import java.net.SocketTimeoutException
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class DeviceTest {
    private val app get() = ApplicationProvider.getApplicationContext<ExpressApp>()
    @Test fun recognizeChineseOnDeviceAndOnlyEnableThreeSites() = runBlocking {
        assertEquals(bindableChannels.toSet(), Site.load(app).keys)
        val bitmap = android.graphics.Bitmap.createBitmap(1200,720,android.graphics.Bitmap.Config.ARGB_8888)
        val canvas = android.graphics.Canvas(bitmap)
        canvas.drawColor(android.graphics.Color.WHITE)
        val paint = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            textSize=54f; color=android.graphics.Color.BLACK
        }
        listOf("订单详情","订单号：202612301123456789","快递公司：顺丰速运",
            "运单号：123456789012","运输中","收件人尾号：0326").forEachIndexed { i, text ->
            canvas.drawText(text,54f,90f+103*i,paint)
        }
        val result=withTimeout(60_000) { com.expresshub.app.ui.LocalOrderReader.recognize(bitmap) }
        assertEquals("123456789012",result.draft.tracking)
        assertEquals("顺丰速运",result.draft.company)
        assertTrue(result.statusKnown)
        assertFalse(result.draft.atStation)
        assertEquals("0326",result.draft.phone)
    }
    @Test fun syncReconnectsAfterAnInterruptedSecureHandshake() = runBlocking {
        // No credentials or user data: only the public health request is started.
        // A loopback peer closes before answering. It must see another secure connection.
        withContext(Dispatchers.IO) {
            ServerSocket(0, 2, InetAddress.getByName("127.0.0.1")).use { listener ->
                listener.soTimeout = 7_000
                val base = "https://127.0.0.1:${listener.localPort}/api/v1"
                val probe = async {
                    runCatching { Remote(Connection(base, "isolated"), "device", "").request("health") }
                }
                try {
                    repeat(2) {
                        listener.accept().use { peer ->
                            peer.soTimeout = 1_500
                            val stream = peer.getInputStream()
                            val bytes = ByteArray(8192)
                            assertTrue(stream.read(bytes) > 0)
                            assertEquals(22, bytes[0].toInt()) // TLS handshake, never cleartext HTTP
                            peer.soTimeout = 150
                            try {
                                while (stream.read(bytes) > 0) { /* drain without recording */ }
                            } catch (_: SocketTimeoutException) { /* client awaits the response */ }
                        }
                    }
                    assertFalse(probe.isCompleted)
                } finally { probe.cancelAndJoin() }
            }
        }
    }
    @Test fun twoSessionsUseDifferentCookiesAndLeaveNone() = runBlocking {
        withTimeout(30_000) {
            val base = "https://shop.invalid"
            val site = Site("$base/order/list","$base/orders","$base/", listOf("shop.invalid"),listOf("profile"),"test","test://")
            for (s in listOf("one","two")) {
                val identity = "profile=$s"
                WebSessions.withPage(app,site,Session(site.orders,mapOf(base to identity))) {
                    val header = CookieManager.getInstance().getCookie(site.orders)
                    assertEquals(identity,header)
                }
                withContext(Dispatchers.Main) { assertTrue(CookieManager.getInstance().getCookie(site.orders).isNullOrEmpty()) }
            }
        }
    }
    @Test fun scopedSessionKeepsDomainPathAndHttpOnlyThroughRealWebView() = runBlocking {
        val origin = "https://store.shop.invalid"
        val sibling = "https://api.shop.invalid/order/list"
        val site = Site("$origin/order/list", sibling, "$origin/", listOf("shop.invalid"), listOf("profile"),"test","test://")
        val session = withTimeout(20_000) {
            WebSessions.withPage(app, site) { page ->
                val jar = CookieManager.getInstance()
                for (line in listOf("profile=alpha; Domain=.shop.invalid; Path=/; HttpOnly; Secure; SameSite=Lax",
                    "thisHost=local; Secure; Path=/order", "short=ttl; Secure; Path=/; Max-Age=120")) {
                    val ok = CompletableDeferred<Boolean>()
                    jar.setCookie(site.orders, line) { ok.complete(it) }
                    assertTrue(ok.await())
                }
                page.view.settings.blockNetworkLoads = true
                page.view.loadDataWithBaseURL(site.orders,"<html><body><main>我的订单</main></body></html>","text/html","UTF-8",site.orders)
                while (!page.finished && page.failure == null) delay(80)
                page.confirm("jd",false).session
            }
        }
        val roundtrip = wire.decodeFromString<Session>(wire.encodeToString(Session.serializer(),session))
        assertEquals(3,roundtrip.scoped.size)
        assertEquals("profile=alpha",roundtrip.header(site,sibling))
        assertFalse(roundtrip.header(site,site.home).contains("thisHost"))
        assertTrue(roundtrip.header(site,site.orders).contains("thisHost=local"))
        assertTrue(roundtrip.scoped.any { it.valid(site)?.httpOnly == true })
        assertTrue(roundtrip.scoped.any { it.expiresAt < System.currentTimeMillis()+130000 })
        WebSessions.withPage(app, site, roundtrip) { page ->
            val jar = CookieManager.getInstance()
            assertEquals("profile=alpha",jar.getCookie(sibling))
            assertTrue(jar.getCookie(site.orders).contains("thisHost=local"))
            assertFalse(jar.getCookie(site.home).contains("thisHost"))
            assertFalse(page.view.settings.allowFileAccess)
        }
        withContext(Dispatchers.Main) { assertTrue(CookieManager.getInstance().getCookie(site.orders).isNullOrEmpty()) }
    }
    @Test fun onlyOpenReadOnlyControlsOnMobileLists() = runBlocking {
        val site = app.channelClient.sites.getValue("taobao")
        val doc = """<html><head><meta name="viewport" content="width=device-width,initial-scale=1"></head>
            <body>我的订单 待发货
            <button style="width:120px;height:50px" id="wait">待收货</button>
            <div style="height:120px">确认收货</div>
            <button id="track" style="width:120px;height:50px">查看物流</button>
            <button id="confirm" style="width:120px;height:50px">确认收货</button>
            <script>
              document.querySelector('#wait').addEventListener('touchend',()=>{document.title='filter'});
              document.querySelector('#track').addEventListener('touchend',()=>{document.title='detail'});
              document.querySelector('#confirm').addEventListener('click',()=>{document.title='WRONG'});
            </script></body></html>"""
        withTimeout(16000) {
            WebSessions.withPage(app,site) { page ->
                page.setViewport()
                page.view.settings.blockNetworkLoads = true
                page.view.loadDataWithBaseURL(site.orders,doc,"text/html","UTF-8",site.orders)
                while (!page.finished && page.failure == null) delay(50)
                assertEquals("list:1:1",page.route())
                assertEquals("orders",page.route("evidence"))
                assertEquals("filtered",page.pressOrder(true))
                delay(350)
                assertEquals("filter",page.view.title)
                assertEquals("opened",page.pressOrder(false,0))
                delay(350)
                assertEquals("detail",page.view.title)
                assertEquals("blocked",page.pressOrder(false,1))
                assertEquals("detail",page.view.title)
            }
        }
    }
    @Test fun readRenderedWaybillInIsolatedWebView() = runBlocking {
        val origin = "https://shop.invalid"
        val site = Site("$origin/track/detail", "$origin/orders", "$origin/", listOf("shop.invalid"),
            listOf("profile"), "test", "test://")
        val html = """<html><head>
            <script>window.__INITIAL_STATE__ = {"waybillCode":"JD0013377","skuName":"同单摘要","statusName":"派送中"};</script>
            </head><body>物流详情<br>京东物流<br>运单号：JD0013377<br>
            驿站代收<br>取件码：8-123<br>配送员电话：13812340123<br>收件人手机：138****0037</body></html>"""
        val login = withTimeout(25_000) {
            WebSessions.withPage(app, site, Session(site.orders, mapOf(origin to "profile=owner"))) { page ->
                page.view.settings.blockNetworkLoads = true
                page.view.loadDataWithBaseURL(site.orders, html, "text/html", "UTF-8", site.orders)
                for (attempt in 1..80) {
                    if (page.finished || page.failure != null) break
                    delay(90)
                }
                assertTrue("load=" + page.view.progress + " origin=" + page.view.url?.substringBefore('?') +
                    " failure=" + page.failure, page.finished)
                page.confirm("jd", false)
            }
        }
        assertEquals(hash("jd|owner"), login.identity)
        val row = login.rows.single()
        assertEquals("8-123", row.code)
        assertEquals("0037", row.phone)
        assertEquals("JD0013377", row.tracking)
        assertEquals("同单摘要",row.title)
        assertTrue(row.traces.any { it.contains("驿站代收") })
        assertFalse(row.traces.any { it.contains("1381234") })
    }
    @Test fun groupFiveHundredCachedRows() {
        val parcels = (0 until 500).associate { i ->
            val manual = i % 13 == 0
            i.toString() to Parcel(client_pkg_id=i.toString(), tracking_no="EH" + (800000 + i),
                source_type=if (manual) "manual" else "channel", channel=if (manual) "manual" else "jd",
                status_category="pending", phone_tail=(1000+i%17).toString(), location_name="地点" + (i%11),
                updated_at=java.time.Instant.ofEpochSecond(1_800_000_000L + i*299L%500L).toString())
        }
        val hub = Hub(parcels=parcels)
        val times = mutableListOf<Long>()
        val modes = groupModes.keys.toList()
        repeat(24) { step ->
            val start = System.nanoTime()
            val groups = Rules.group(hub.select("pending"), modes[step % 3], hub.phones)
            val duration = System.nanoTime()-start
            assertEquals(500, groups.flatMap { it.items }.map { it.client_pkg_id }.toSet().size)
            assertEquals(39,groups.first().items.size)
            if (step >= 3) times += duration
        }
        times.sort()
        android.util.Log.i("ExpressHubBench","500 parcels x 21 p50=" + times[10]/1e6 + " p95=" +
            times[19]/1e6 + " max=" + times.last()/1e6 + " ms")
    }
    @Test fun keystoreAndRoomTransactions() = runBlocking {
        val local = Room.inMemoryDatabaseBuilder(app, HubDatabase::class.java).build()
        val id = uid()
        val vault = app.vault
        try {
            vault.session("deviceTest",id,"session-$id")
            assertEquals("session-$id",Vault(app).session("deviceTest",id))
            assertNull(vault.session("other",id))
            val p = local.edit(id) { manual(Manual("SF123456",code = "1122",phone = "13812340037")) }
            assertEquals("0037",local.snapshot(id).visible().single().phone_tail)
            assertTrue(local.snapshot("other").visible().isEmpty())
            val failure = runCatching { local.edit(id) { pick(p.client_pkg_id); error("rollback") } }
            assertTrue(failure.isFailure)
            assertTrue(local.snapshot(id).pickups.isEmpty())
            local.edit(id) { pick(p.client_pkg_id) }
            assertEquals(1,local.snapshot(id).select("picked").size)
            local.edit(id) { undo(p.client_pkg_id) }
            assertEquals(1,local.snapshot(id).select("pending").size)
            assertEquals(3,local.snapshot(id).queued)
        } finally {
            local.close()
            vault.session("deviceTest",id,null)
        }
    }
}
