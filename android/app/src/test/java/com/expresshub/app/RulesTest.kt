package com.expresshub.app

import com.expresshub.app.auth.Connection
import com.expresshub.app.data.*
import com.expresshub.app.ui.T
import kotlinx.serialization.json.*
import org.junit.Assert.*
import org.junit.Test

class RulesTest {
    private val shared = wire.parseToJsonElement(requireNotNull(javaClass.getResourceAsStream("/rules.json")).bufferedReader().readText()).jsonObject
    private val a = Account("account", "jd", "家人", "stable", phone_tail = "0022")
    private fun ledger() = Ledger("unit", listOf()).apply { bind(a) }
    private val sent = Shipment("JD000111", "派送中", title = "测试订单", location = "菜鸟驿站", phone = "138****0037")
    private val done = sent.copy(status = "本人已签收")
    private val waiting = sent.copy(status = "已签收", traces = listOf("驿站代收，请凭码取件"))
    private fun cases(name: String) = shared.getValue(name).jsonArray.map { test -> test.jsonArray.map { it.jsonPrimitive.content } }
    @Test fun onlyAuthenticatedOrderEvidenceCanClearAStaleErrorWithoutReplacingCachedShipments() {
        val book=ledger()
        book.ingest("account",listOf(sent))
        val visible=book.state().visible()
        val old=book.account("account").last_sync_at
        book.report("account",Failure("timeout","超时"),0,10,"manual")
        assertTrue(runCatching { ChannelRead(emptyList()) }.isFailure)
        for (proof in listOf("orders","empty")) {
            book.acceptRead("account",ChannelRead(emptyList(),proof))
            assertEquals(visible,book.state().visible())
            assertEquals(old,book.account("account").last_sync_at)
            assertNull(book.state().failure("account"))
            assertNotNull(book.state().local["order-note/account"])
        }
        book.acceptRead("account",ChannelRead(listOf(sent)))
        assertNull(book.state().local["order-note/account"])
    }
    @Test fun supportedAccountsAndManualMarketplaceSurviveSync() {
        assertEquals(listOf("taobao","pdd","jd"),bindableChannels)
        val ledger = Ledger("local", listOf())
        for (id in listOf("douyin","1688","xiaohongshu")) {
            assertTrue(runCatching { ledger.bind(Account(id,id,platform_uid="uid")) }.isFailure)
            ledger.save(Account(id,id,platform_uid="old"))
        }
        assertTrue(ledger.state().activeAccounts.isEmpty())
        assertEquals(18,shoppingSources.size)
        shoppingSources.entries.forEachIndexed { i, (id,title) ->
            val draft = Manual("SF89000$i",atStation=false,source=id)
            val parcel = ledger.manual(draft)
            val copy = wire.decodeFromString<Parcel>(wire.encodeToString(parcel))
            assertEquals("manual",copy.source_type)
            assertEquals("manual",copy.account_client_id)
            assertEquals("manual",copy.channel)
            assertEquals(title,copy.origin)
            assertEquals(title,copy.shop)
            assertTrue(Filter(channel=setOf(id)).matches(copy))
            assertTrue(Filter(channel=setOf("manual")).matches(copy))
            assertFalse(Filter(channel=setOf("bogus")).matches(copy))
            ledger.pick(copy.client_pkg_id)
            ledger.undo(copy.client_pkg_id)
            assertEquals(id,ledger.parcel(copy.client_pkg_id).sourceId)
            assertEquals("小红书",ledger.manual(draft.copy(source="xiaohongshu"),copy.client_pkg_id).shop)
        }
    }
    @Test fun screenshotDraftNeedsConfirmationAndRejectsAmbiguousOrDeliveredOrders() {
        val ledger = Ledger("local", listOf())
        val sample = MallScreenshot.parse(listOf("订单编号：938373738737","抖音商城","中通快递","运单号：772222223333",
            "已签收","驿站代收，请凭码取件","取件码：6-345 复制","取件地点：北门菜鸟驿站","收件人尾号：0246"))
        assertTrue(ledger.state().visible().isEmpty())
        assertTrue(sample.statusKnown && sample.draft.atStation)
        val parcel = ledger.manual(sample.draft)
        assertEquals("抖音商城",parcel.shop)
        assertEquals("手动",channels[parcel.channel])
        assertEquals("6-345",parcel.pickup_code)
        assertEquals("0246",parcel.phone_tail)
        assertEquals("北门菜鸟驿站",parcel.location_name)
        assertTrue(ledger.state().accounts.isEmpty())
        assertTrue(runCatching { ledger.manual(sample.draft) }.isFailure)
        assertTrue(runCatching { ledger.manual(sample.draft.copy(tracking="13912340000")) }.isFailure)
        val moving = MallScreenshot.parse(listOf("订单号:20261200021","收件人 139****0388","快递员：13811225566",
            "快递公司：顺丰速运","快递单号：SF 1234 5678 9012 复制","派送中","商品名称：折叠雨伞"))
        assertFalse(moving.draft.atStation)
        assertTrue(moving.statusKnown)
        assertEquals("SF123456789012",moving.draft.tracking)
        assertEquals("0388",moving.draft.phone)
        assertEquals("折叠雨伞",moving.draft.title)
        assertFalse(MallScreenshot.parse(listOf("运 单 号","ST1000999900")).statusKnown)
        assertEquals("YT1000999988", MallScreenshot.parse(listOf("圆通速递","YT1000999988","复制","快递员已取件")).draft.tracking)
        for (bad in listOf(listOf("订单号：938534560001"),listOf("运单号：13811225566"),listOf("支付单号：230012345600"),
            listOf("运单号：YT123450000","快递单号：SF88881111"),listOf("运单号：YT123450000","本人已签收","取件码：4-123"),
            listOf("运单号：YT123450000","交易关闭"),listOf("运单号：YT123450000","已签收","旧取件码：1-345"),
            listOf("运单号：1234****0000"),emptyList())) assertTrue(runCatching { MallScreenshot.parse(bad) }.isFailure)
    }
    @Test fun classification() = cases("status").forEach { (status, trace, code, expected) ->
        assertEquals("$status $trace $code", expected, Rules.classify(status, trace, code))
    }
    @Test fun lifecycle() = cases("flow").forEach { (old, new, expected) -> assertEquals(expected, Rules.transition(old, new)) }
    @Test fun carriers() = cases("carriers").forEach { (value, expected) -> assertEquals(expected, Rules.company(value)) }
    @Test fun extractRecipientOnly() = cases("recipient").forEach { (line, expected) ->
        assertEquals(line, expected, Rules.traceTail(line))
    }
    @Test fun tails() = cases("phone").forEach { (phone, expected, mask) ->
        if (expected == "null") assertTrue(runCatching { Rules.phone(phone) }.isFailure)
        else assertEquals(Tail(expected, mask), Rules.phone(phone))
    }
    @Test fun damping() = cases("pull").forEach { (distance, damped, triggered) ->
        val result = Rules.pull(distance.toFloat())
        assertEquals(damped.toFloat(), result, 0.01f)
        assertEquals(triggered.toBoolean(), result > T.motionRefreshThresholdPt)
    }
    @Test fun grouping() {
        val h = ledger().apply {
            ingest("account", listOf(sent))
            manual(Manual(" SF 111222", code = "C89", phone = "13812340037"))
        }.state()
        assertEquals("138****0037", h.local["mask/0037"])
        cases("groups").forEach { (mode, first, second) ->
            val groups = Rules.group(h.visible(), mode, h.phones)
            assertEquals("手动添加的单号", groups[0].title)
            assertEquals(first, groups[1].title)
            assertEquals(second, groups[1].children.firstOrNull()?.title.orEmpty())
        }
        val profile = h.phones.getValue("0037").copy(hidden = 1, remark = "家人")
        val hidden = h.copy(phones = mapOf("0037" to profile))
        assertTrue(hidden.tailOptions().isEmpty())
        assertEquals(2, hidden.visible().size)
        assertEquals("家人 0037", Rules.group(hidden.visible(), "phone_then_loc", hidden.phones).last().title)
        assertEquals(1, h.select("transit", Filter(setOf("jd"), setOf("account"), setOf("0037"), "111")).size)
        assertTrue(h.select("transit", Filter(setOf("jd"), setOf("other"))).isEmpty())
        assertTrue(Rules.codes(h.visible()).contains("缺码"))
    }
    @Test fun firstSyncDoesNotArchiveHistoryAndWillNotRevivePicked() {
        with(ledger()) {
            assertEquals(1, ingest("account", listOf(done)).baselineDropped)
            assertTrue(state().visible().isEmpty())
            ingest("account", listOf(waiting))
            val p = state().visible().single()
            assertEquals("pending", p.status_category)
            assertEquals(0, p.is_baseline)
            changeCode(p.client_pkg_id, "A-34")
            ingest("account", listOf(waiting.copy(code = "平台补录的码")))
            assertEquals("A-34", state().visible().single().pickup_code)
            val stamp = now()
            ingest("account", listOf(done.copy(pickedAt = stamp)))
            val record = state().pickups.values.single()
            assertEquals(stamp, record.picked_at)
            assertEquals("auto", record.picked_source)
            assertEquals("platform", record.time_source)
            ingest("account", listOf(sent))
            assertEquals("picked", state().visible().single().status_category)
            undo(p.client_pkg_id)
            assertEquals(1, state().pickups.values.single().deleted)
            assertEquals("pending", state().visible().single().status_category)
        }
    }
    @Test fun baselineAndFallback() {
        with(ledger()) {
            ingest("account", listOf(sent.copy(phone = "")))
            val p = state().visible().single()
            assertEquals(1, p.is_baseline)
            assertEquals("0022", p.phone_tail)
            correct(p.client_pkg_id, "0033")
            ingest("account", listOf(sent))
            assertEquals("0033", state().visible().single().phone_tail)
        }
    }
    @Test fun correctionSurvivesRefreshAndCanRestoreWaybill() {
        with(ledger()) {
            ingest("account", listOf(sent))
            val id = state().visible().single().client_pkg_id
            assertTrue(runCatching { correct(id, "888") }.isFailure)
            correct(id, "13812340099")
            assertEquals("138****0099", state().local["mask/0099"])
            ingest("account", listOf(waiting))
            assertEquals("0099", parcel(id).phone_tail)
            assertEquals("0037", state().local["original/$id"])
            correct(id, "0037")
            assertNull(state().local["correct/$id"])
            ingest("account", listOf(waiting.copy(phone="0102")))
            assertEquals("0102", parcel(id).phone_tail)
        }
    }
    @Test fun invalidManualInputUsesTheFormValidationPath() {
        for (input in listOf("187", "12345", "a123", "03812340037")) {
            assertThrows(IllegalArgumentException::class.java) { Rules.phone(input) }
        }
    }
    @Test fun privacyAndValidation() {
        val d = Manual("SF 112 2 44", phone = "13812340037", code = "F 5")
        with(ledger()) {
            val p = manual(d)
            // A timestamp may contain the same three digits as the phone prefix.
            val serialized = wire.encodeToString(p.copy(updated_at = "2026-12-30T18:59:25.138Z"))
            val fields = wire.parseToJsonElement(serialized) as kotlinx.serialization.json.JsonObject
            assertEquals("0037", p.phone_tail)
            assertEquals(listOf("phone_tail"), fields.keys.filter { it.contains("phone") })
            assertFalse(serialized.contains("1381234"))
            assertFalse(serialized.contains("138****"))
            assertFalse(Rules.share(p.copy(title = "联系人 13812340037")).contains("138"))
            assertEquals("SF112244", p.tracking_no)
            assertTrue(runCatching { manual(d) }.isFailure)
            for (bad in listOf("", " ", "A".repeat(21))) assertTrue(runCatching { changeCode(p.client_pkg_id, bad) }.isFailure)
            assertTrue(runCatching { Rules.manual(d.copy(tracking = "12 34")) }.isFailure)
            assertTrue(runCatching { Rules.manual(d.copy(code = "")) }.isFailure)
            assertEquals(20, Rules.code("a".repeat(20)).length)
            assertEquals("尾号0037", "138****0037".redacted)
            assertEquals("已隐藏", "pt_key=secret".redacted)
        }
    }
    @Test fun manualLifecycleAndClearing() {
        with(ledger()) {
            val id = manual(Manual("SF123456", atStation = false)).client_pkg_id
            pick(id)
            undo(id)
            assertEquals("pending", parcel(id).status_category)
            changeCode(id, "1-23")
            pick(id)
            manual(Manual("DB556677", atStation = false))
            clearArchive()
            assertEquals(1, state().visible().size)
            assertTrue(state().pickups.isEmpty())
            assertEquals(2, state().parcels.size)
            deleteManual(state().visible().single().client_pkg_id)
            assertTrue(state().visible().isEmpty())
        }
    }
    @Test fun duplicateLimitAndUnbind() {
        with(ledger()) {
            assertTrue(runCatching { bind(a.copy(client_account_id = "other")) }.isFailure)
            assertEquals("account", bind(a.copy(client_account_id = "other"), true).client_account_id)
            (2..3).forEach { bind(a.copy(client_account_id = "$it", platform_uid = "uid$it")) }
            assertTrue(runCatching { bind(a.copy(client_account_id = "4", platform_uid = "uid4")) }.isFailure)
            ingest("account", listOf(sent))
            pick(state().visible().single().client_pkg_id)
            unbind("account")
            assertEquals(2, state().activeAccounts.size)
            assertEquals(1, state().select("picked").size)
        }
    }
    @Test fun preservesCacheOnFailure() {
        with(ledger()) {
            ingest("account", listOf(sent))
            report("account", Failure("cookie_expired", "请重新登录"), 0, 100, "pull")
            assertEquals(1, state().visible().size)
            assertEquals("expired", account("account").status)
            assertNotNull(state().failure("account"))
            assertTrue(runCatching { ingest("account", emptyList()) }.isFailure)
            ingest("account", listOf(waiting))
            assertNull(state().failure("account"))
        }
    }
    @Test fun isolationAndWireWhitelist() {
        val row = wire.parseToJsonElement("""{"settings":{"password":"foreign"},"client_account_id":"restored","channel":"jd","created_at":"2026","other":"ignored"}""").jsonObject
        with(ledger()) {
            merge(ACCOUNTS, row)
            assertFalse(get(ACCOUNTS, "restored")!!.body.contains("foreign"))
            merge(ACCOUNTS, JsonObject(row + ("client_account_id" to JsonPrimitive("account"))))
            assertEquals("stable", account("account").platform_uid)
        }
        assertEquals("", Connection().base)
        assertEquals("https://example.org/api/v1", Connection.parse("https://example.org/", "").base)
        assertNotEquals(Connection().scope, Connection.parse("https://example.org", "other").scope)
        for (bad in listOf("http://example.net", "https://key@host.org", "http://untrusted.example.net:8080", "file:///etc")) {
            assertTrue(runCatching { Connection.parse(bad, "default") }.isFailure)
        }
    }
}
