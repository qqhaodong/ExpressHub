package com.expresshub.app

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.expresshub.app.auth.Connection
import com.expresshub.app.data.*
import kotlinx.coroutines.runBlocking
import org.junit.*
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class JourneyTest {
    @get:Rule val ui = createAndroidComposeRule<MainActivity>()
    private val app get() = ApplicationProvider.getApplicationContext<ExpressApp>()
    private val isolated = Connection("https://ui-test.invalid/api/v1",uid())
    private lateinit var old: Connection
    @Before fun start() {
        old = app.connection.value
        ui.runOnIdle { app.connection.value=isolated }
        ui.waitForIdle()
    }
    @After fun finish() {
        ui.runOnIdle { app.connection.value=old }
        runBlocking { app.db.edit(isolated.scope) { content.keys.toList().forEach { (kind,key) -> remove(kind,key) } } }
    }
    private fun text(s:String) = ui.onNodeWithText(s)
    private fun tag(s:String) = ui.onNodeWithTag(s)
    private fun see(s:String) {
        ui.waitUntil(8000) { ui.onAllNodesWithText(s).fetchSemanticsNodes().isNotEmpty() }
    }
    private fun submit() {
        ui.waitForIdle()
        // Saving must be possible without scrolling away from a focused field.
        ui.waitUntil(5000) { tag("manual-save").isDisplayed() }
        tag("manual-save").assertIsDisplayed().assertIsEnabled().performClick()
    }
    private fun add(no:String) {
        tag("menu").performClick()
        see("快递快捷菜单")
        ui.onAllNodesWithText("添加快递").onLast().performClick()
        see("手动添加快递单号")
        tag("manual-tracking").performTextInput(no)
        tag("manual-tracking").assertTextContains(no)
    }
    @Test fun onlyThreeLoginsAndNoReadingAnImageWithoutSelection() {
        tag("tab-1").performClick()
        ui.waitUntil(8000) { ui.onAllNodesWithTag("add-jd").fetchSemanticsNodes().isNotEmpty() }
        for (id in listOf("jd","taobao","pdd")) tag("add-$id").assertExists()
        for (id in listOf("1688","douyin")) tag("add-$id").assertDoesNotExist()
        tag("mall-from-image").performScrollTo().performClick()
        see("抖音商城截图导入")
        tag("mall-select-image").assertExists()
        tag("manual-save").assertDoesNotExist()
        tag("manual-tracking").assertDoesNotExist()
    }
    @Test fun aNewSourceIsStillAnEditableManualParcel() {
        add("SF888111")
        tag("source-picker").performScrollTo().performClick()
        tag("option-xiaohongshu").performScrollTo().performClick()
        tag("mode-screenshot").performScrollTo().performClick()
        tag("manual-save").assertDoesNotExist()
        tag("mode-manual").performScrollTo().performClick()
        tag("manual-tracking").assertTextContains("SF888111")
        tag("source-picker").assertTextContains("小红书",substring=true)
        text("还在路上").performScrollTo().performClick()
        submit()
        see("编辑手动单号")
        val parcel=runBlocking { app.db.snapshot(isolated.scope).visible().single() }
        Assert.assertEquals("小红书",parcel.shop)
        Assert.assertEquals("manual",parcel.source_type)
    }
    @Test fun publicSettingsHaveNoPreselectedApi() {
        ui.runOnIdle { app.connection.value=Connection() }
        ui.waitForIdle()
        tag("tab-2").performClick()
        text("数据同步与换机恢复").performScrollTo().performClick()
        ui.waitUntil(8000) { ui.onAllNodesWithTag("base-url").fetchSemanticsNodes().isNotEmpty() }
        tag("base-url").assert(hasText(""))
        tag("owner-key").assertTextContains("default")
        tag("base-url").performTextInput("http://untrusted.invalid")
        text("测试连接").performScrollTo().performClick()
        see("请填写有效的 HTTPS 地址")
    }
    @Test fun manualValidationArchiveUndoAndDelete() {
        add("SF 9081234")
        submit()
        see("请填写取件码")
        Assert.assertTrue(runBlocking { app.db.snapshot(isolated.scope).visible().isEmpty() })
        tag("manual-code").performScrollTo().performTextInput("F-2266")
        tag("manual-phone").performScrollTo().performTextInput("13812340037")
        submit()
        see("包裹详情")
        tag("detail-headline").assertTextEquals("F-2266")
        tag("pick").performClick()
        see("撤回到待取件")
        tag("undo").performClick()
        see("我已取件")
        tag("delete-manual").performScrollTo().performClick()
        see("再次点击确认删除")
        tag("delete-manual").performClick()
        see("暂无待取件包裹")
        Assert.assertTrue(runBlocking { app.db.snapshot(isolated.scope).visible().isEmpty() })
    }
    @Test fun invalidPhoneAndLongCodeNeverSaveOrCloseForm() {
        add("SF 001304")
        tag("manual-code").performScrollTo().performTextInput("1".repeat(21))
        submit()
        see("取件码最多 20 字")
        tag("manual-code").performScrollTo().performTextReplacement("K-903")
        tag("manual-phone").performScrollTo().performTextInput("123")
        submit()
        see("请输入 4 位尾号或 11 位手机号")
        Assert.assertTrue(runBlocking { app.db.snapshot(isolated.scope).visible().isEmpty() })
        tag("manual-phone").performScrollTo().performTextReplacement("0123")
        submit()
        see("包裹详情")
        tag("detail-headline").assertTextEquals("K-903")
        Assert.assertEquals("0123", runBlocking { app.db.snapshot(isolated.scope).visible().single().phone_tail })
    }
    @Test fun transitFillCodeFilterAndGroup() {
        add("JD003800")
        text("还在路上").performScrollTo().performClick()
        tag("manual-phone").performScrollTo().performTextInput("0088")
        submit()
        see("已到站，补填取件码")
        text("已到站，补填取件码").performClick()
        see("手动填写取件码")
        tag("prompt").performTextInput("Y-55")
        text("保存").performClick()
        see("修改取件码")
        text("‹ 返回").performClick()
        see("手动添加的单号")
        text("取件码清单").performClick()
        see("复制整组")
        text("复制整组").performScrollTo().performClick()
        ui.onNodeWithContentDescription("关闭").performClick()
        tag("menu").performClick()
        see("筛选快递")
        text("筛选快递").performClick()
        tag("keyword").performTextInput("nomatch")
        see("查看 0 件")
        text("查看 0 件").performScrollTo().performClick()
        see("没有匹配的包裹")
        ui.onAllNodesWithText("清除筛选").onFirst().performClick()
        see("手动添加的单号")
        tag("tab-2").performClick()
        text("手机号尾号与备注").performClick()
        see("0088")
        text("改备注").performClick()
        text("保存").performClick()
        see("备注不能为空")
        tag("prompt").performTextInput("test")
        text("保存").performClick()
        see("test")
        text("隐藏此尾号").performClick()
        see("查看已隐藏尾号")
        Assert.assertEquals(1,runBlocking { app.db.snapshot(isolated.scope).visible().size })
    }
    @Test fun pullRequiresThresholdAndRelease() {
        app.refresh.value=Refresh()
        tag("packages").performTouchInput { swipe(Offset(centerX,60f),Offset(centerX,135f),400) }
        ui.waitForIdle()
        Assert.assertNotEquals("pull",app.refresh.value.trigger)
        tag("packages").performTouchInput { swipe(Offset(centerX,60f),Offset(centerX,650f),600) }
        ui.waitUntil(5000) { app.refresh.value.trigger=="pull" && !app.refresh.value.active }
        Assert.assertFalse(app.refresh.value.active)
    }
}
