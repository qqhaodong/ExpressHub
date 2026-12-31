package com.expresshub.app

import com.expresshub.app.auth.*
import com.expresshub.app.data.*
import org.junit.Assert.*
import org.junit.Test

class ChannelTest {
    private val site = Site("https://wqs.jd.com/order/list","https://order.jd.com/center/list.action",
        "https://m.jd.com/", listOf("jd.com"), listOf("pt_pin"), "jd", "jd://")
    @Test fun exactOriginIsolation() {
        val auth = site.copy(domains=listOf("taobao.com","alipay.com"))
        assertTrue(auth.allowed("https://auth.alipay.com/"))
        assertFalse(auth.readable("https://auth.alipay.com/"))
        val headers = mapOf("https://wqs.jd.com" to "pt_pin=abc")
        val session = Session(site.orders, headers)
        assertEquals("", session.header(site, site.alternative))
        assertEquals(hash("jd|abc"),site.identity("jd", headers))
        assertTrue(runCatching { session.validate(site,"jd","other") }.isFailure)
        for (bad in listOf("http://wqs.jd.com/","https://jd.com.example.org/","https://badjd.com/",
            "https://wqs.jd.com:999/","https://user@jd.com/","javascript:void(0)")) assertFalse(site.allowed(bad))
        assertFalse(site.sameOriginLink(site.orders,"https://wqs.jd.com/logistics/delete"))
        assertFalse(site.sameOriginLink(site.orders,"https://m.jd.com/logistics/list"))
        assertTrue(site.sameOriginLink(site.orders,"https://wqs.jd.com/logistics/detail"))
        for (path in listOf("track/%64elete", "track/detail?returnUrl=bad", "track/detail?token=x",
            "track/detail?buy=1", "track/detail?operation=confirm")) {
            assertFalse(site.sameOriginLink(site.orders,"https://wqs.jd.com/$path"))
        }
    }
    @Test fun scopeNeverWidensLegacyCookies() {
        val host = "https://wqs.jd.com"
        val local = requireNotNull(WebCookie.capture(site,site.orders,"k=one; Domain=wqs.jd.com; Path=/order; HttpOnly; Secure"))
        assertTrue(local.valid(site)!!.hostOnly)
        assertTrue(local.valid(site)!!.httpOnly)
        val scoped = Session(site.orders,mapOf(host to "k=one"), listOf(local))
        assertEquals("k=one",scoped.header(site,site.orders))
        assertEquals("",scoped.header(site,site.home))
        assertEquals("",scoped.header(site,host + "/ordering"))
        assertEquals("",scoped.header(site,"https://sub.wqs.jd.com/order"))
        assertNull(WebCookie.capture(site,site.orders,"a=b; Domain=invalid.example"))
        assertNull(WebCookie.capture(site,site.orders,"a=b; Max-Age=0"))
        assertNull(WebCookie.capture(site,site.orders,"a=b; Partitioned"))
        assertNull(WebCookie.capture(site,site.orders,"a=b\r\nInjected: x"))
        val expired = WebCookie(host,"v=1; Secure",1L)
        assertEquals("",Session(site.orders, mapOf(host to "v=1"),listOf(expired)).header(site,site.orders))
    }
    @Test fun groupedEventsDoNotLeakSiblingCodes() {
        val raw = requireNotNull(javaClass.getResourceAsStream("/shipments.json")).bufferedReader().readText()
        val items = Logistics.parse(raw).associateBy { it.tracking }
        assertEquals(6, items.size)
        assertEquals("圆通速递", items.getValue("YT700001").courier)
        assertTrue("驿站代收" in items.getValue("YT700001").traces.first())
        assertEquals("5678", items.getValue("SF700002").phone)
        assertEquals("组合包裹乙", items.getValue("SF700002").title)
        assertEquals("派送中", items.getValue("SF700002").status)
        assertEquals(2, items.getValue("JD700003").traces.size)
        assertTrue("本人已签收" in items.getValue("JD700003").traces.first())
        assertEquals(1, items.getValue("JD700004").traces.size)
        assertEquals("", items.getValue("ST700005").code)
        assertEquals("Z-9", items.getValue("ST700006").code)
        assertFalse(Regex("13912345|13823450|NOT-A|OTHER|4070301").containsMatchIn(items.toString()))
        val db = Ledger("test",emptyList())
        db.bind(Account("a", "jd", platform_uid = "one"))
        assertEquals(1, db.ingest("a",items.values.toList()).baselineDropped)
        assertEquals("9911", db.state().select("pending").first { it.tracking_no=="YT700001" }.phone_tail)
        assertEquals(3, db.state().select("transit").size)
    }
    @Test fun typedParserDoesNotUseAnOrderIdAsTracking() {
        val raw = requireNotNull(javaClass.getResourceAsStream("/logistics.json")).bufferedReader().readText()
        val items = Logistics.parse(raw)
        assertEquals(3,items.size)
        val h = Ledger("test", emptyList())
        h.bind(Account("a","jd", platform_uid = "uid"))
        val report = h.ingest("a",items)
        assertEquals(1,report.baselineDropped)
        assertEquals("0037", h.state().select("pending").single().phone_tail)
        assertEquals("8-123", h.state().select("pending").single().pickup_code)
        assertEquals("YT0013378", h.state().select("transit").single().tracking_no)
        assertTrue(h.content.values.none { it.body.contains("1381234") || it.body.contains("IGNORED") })
        assertTrue(Logistics.parse("""{"orderId":"12345678","status":"已签收"}""").isEmpty())
        assertTrue(Logistics.parse("<html>login</html>").isEmpty())
    }
}
