package com.expresshub.app

import com.expresshub.app.auth.Connection
import com.expresshub.app.data.*
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.*
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.*
import org.junit.Test
import java.io.EOFException
import java.security.cert.CertificateException
import javax.net.ssl.SSLHandshakeException
import javax.net.ssl.SSLPeerUnverifiedException
import javax.net.ssl.SSLProtocolException

class SyncTest {
    @Test fun earlyEofIsNotACertificateFailure() {
        val closed = SSLHandshakeException("connection closed").apply { initCause(EOFException()) }
        assertEquals("安全连接中断，请检查网络后重试", closed.explanation())
        val certificate = SSLHandshakeException("connection closed").apply { initCause(CertificateException()) }
        assertEquals("服务器证书校验失败", certificate.explanation())
        val wrongPeer = SSLPeerUnverifiedException("test")
        assertEquals("服务器证书校验失败", wrongPeer.explanation())
        assertTrue(closed.retryableSyncFailure())
        assertFalse(certificate.retryableSyncFailure())
        assertFalse(wrongPeer.retryableSyncFailure())
        assertFalse(SSLHandshakeException("connection closed").retryableSyncFailure())
        assertFalse(SSLProtocolException("test").retryableSyncFailure())
        assertFalse(ApiFailure(401, 1002, "test").retryableSyncFailure())
        assertTrue(ApiFailure(429, 1029, "test").retryableSyncFailure())
        assertTrue(ApiFailure(503, 5001, "test").retryableSyncFailure())
    }
    @Test fun heartbeatExpiresAfterTenMinutesAndRecoversFromClockSkew() {
        val now = 1_800_000_000_000L
        assertTrue(heartbeatDue(null, now))
        assertTrue(heartbeatDue("1", now))
        assertTrue(heartbeatDue((now + 1).toString(), now))
        assertFalse(heartbeatDue((now - 599_999).toString(), now))
        assertTrue(heartbeatDue((now - 600_000).toString(), now))
    }
    @Test fun rejectedAccountCannotSplitATransitionOrHoldOtherAccounts() {
        val db = Ledger("test", emptyList())
        db.bind(Account("full", "jd", platform_uid = "rejected"))
        db.bind(Account("ok", "jd", platform_uid = "allowed"))
        db.ingest("full", listOf(Shipment("JD000123", "派送中")))
        val id = db.state().visible().single().client_pkg_id
        db.pick(id)
        db.report("full",null,1,130,"manual")
        db.report("ok",null,0,150,"manual")
        db.manual(Manual("SF987665",code = "77"))
        db.local("quota/full", "1")
        assertEquals(listOf("ok"), db.state().activeAccounts.map { it.client_account_id })
        assertEquals("full", db.state().waitingForSlot.single().client_account_id)
        val sent = batch(db.content.values.toList(), setOf("full"))
        assertEquals(listOf("ok"), sent.filter { it.kind == ACCOUNTS }.map { it.id })
        assertEquals(1, sent.count { it.kind == LOGS })
        assertEquals(1, sent.count { it.kind == PARCELS })
        assertTrue(sent.none { it.id == id || it.body.contains("full") })
        assertTrue(batch(db.content.values.toList()).count { it.id == id } == 2)
        db.unbind("full")
        assertTrue(db.state().waitingForSlot.isEmpty())
        assertEquals(1, db.state().select("picked").size)
    }
    @Test fun concurrentEditSurvivesAcknowledgement() {
        val db = Ledger("a", emptyList())
        val p = db.manual(Manual("SF123456", code = "123"))
        val sent = batch(db.content.values.toList())
        db.changeCode(p.client_pkg_id, "456")
        db.acknowledge(sent, buildJsonObject { putJsonObject("saved_ids") { putJsonArray(PARCELS) { add(p.client_pkg_id) } } })
        assertEquals(1, db.state().queued)
        assertEquals("456", db.parcel(p.client_pkg_id).pickup_code)
        db.merge(PARCELS, wire.encodeToJsonElement(p).jsonObject)
        assertEquals("456", db.parcel(p.client_pkg_id).pickup_code)
    }
    @Test fun noLocalPayloadAndPairedUndo() {
        val db = Ledger("a", emptyList())
        for (i in 1..165) {
            val id = db.manual(Manual("SF000$i", atStation = false, phone = "13812340037")).client_pkg_id
            db.pick(id)
            db.undo(id)
        }
        val sent = batch(db.content.values.toList())
        assertEquals(301, sent.size)
        assertTrue(sent.none { it.kind == LOCAL || it.body.contains("138****0037") })
        assertEquals(sent.filter { it.kind == PARCELS }.map { it.id }, sent.filter { it.kind == PICKUPS }.map { it.id })
    }
    @Test fun duplicateUidRemappedToOriginal() {
        val db = Ledger("a", emptyList())
        db.bind(Account("a1", "jd", platform_uid = "st"))
        db.ingest("a1", listOf(Shipment("JD23456", "在途")))
        val id = db.state().visible().single().client_pkg_id
        val reply = buildJsonObject {
            putJsonObject("saved_ids") { putJsonArray(PARCELS) { add(id) } }
            putJsonObject("account_aliases") { put("a1", "remoteId") }
        }
        val sent = batch(db.content.values.toList())
        db.report("a1", Failure("timeout","超时"),0,15000,"pull")
        db.acknowledge(sent, reply)
        val queued = db.content.values.single { it.kind == LOGS }
        assertEquals("remoteId", wire.decodeFromString<RunLog>(queued.body).account_client_id)
        assertTrue(queued.revision.isNotBlank())
        assertEquals("remoteId", db.parcel(id).account_client_id)
        assertNull(db.get(ACCOUNTS, "a1"))
    }
    @Test fun authHeadersAndRedirectAreIsolated() = runBlocking {
        MockWebServer().use { origin ->
            val api = Remote(Connection(origin.url("/api/v1").toString(), "owner"), "device", "test-only", retries = false)
            origin.enqueue(MockResponse().setBody("""{"code":0,"data":{"db":"ok"}}"""))
            origin.enqueue(MockResponse().setBody("""{"code":0,"data":{}}"""))
            api.test()
            assertNull(origin.takeRequest().getHeader("X-Api-Key"))
            val request = origin.takeRequest()
            assertEquals("test-only", request.getHeader("X-Api-Key"))
            assertEquals("device", request.getHeader("X-Device-Id"))
            assertEquals("owner", request.getHeader("X-Owner-Key"))
            assertNull(request.getHeader("Cookie"))
            origin.enqueue(MockResponse().setResponseCode(302).setHeader("Location", origin.url("/leak")))
            val failure = runCatching { api.request("stats/summary") }.exceptionOrNull()
            assertTrue(failure is ApiFailure)
            assertEquals(3, origin.requestCount)
        }
    }
}
