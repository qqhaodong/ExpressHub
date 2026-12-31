package com.expresshub.app.ui

import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.platform.testTag
import com.expresshub.app.R
import com.expresshub.app.HubModel
import com.expresshub.app.data.*

import android.app.Activity
import android.view.WindowManager
import androidx.compose.ui.viewinterop.AndroidView
import com.expresshub.app.auth.*
import kotlinx.coroutines.*

@Composable fun ChannelList() {
    val nav=LocalNav.current
    val h=LocalData.current
    val vm=nav.model
    Column(Modifier.fillMaxSize()) {
        Overview("${h.activeAccounts.size} 个已绑账号 · 每个账号独立存放登录凭证")
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(14.dp),verticalArrangement=Arrangement.spacedBy(11.dp)) {
            if (h.activeAccounts.isEmpty()) Hint("每个渠道可添加 3 个账号。登录由官方网页处理，凭证只保存在这台手机。")
            for ((key,name) in channels.filterKeys { it in bindableChannels }) {
                val accounts=h.activeAccounts.filter { it.channel==key }
                val failed=accounts.count { h.failure(it.client_account_id)!=null || it.status=="expired" }
                val full=accounts.size>=3
                Panel(space=0) {
                    Row(Modifier.fillMaxWidth().background(T.neutralBgSubtle).padding(12.dp),verticalAlignment=Alignment.CenterVertically) {
                        Picture(logo(key),27)
                        Gap(8)
                        Label(name,16,Ink,true); Gap(9)
                        Chip("已绑 ${accounts.size}/3",if(full) T.semanticWarningText else Blue,if(full) T.semanticWarningBg else T.brandPrimaryBg)
                        Spacer(Modifier.weight(1f))
                        Label(when { failed>0 -> "$failed 个需处理"; accounts.isEmpty() -> "未绑定"; else -> "${accounts.size} 个正常" },
                            12,if(failed>0) Red else if(accounts.isEmpty()) Muted else Green,true)
                    }
                    for (waiting in h.waitingForSlot.filter { it.channel == key }) {
                        Row(Modifier.fillMaxWidth().background(T.semanticWarningBg).padding(12.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Label("${waiting.remark_name} 暂无名额，未启用。腾出名额后同步将自动重试。",12,T.goldDarkText,
                                modifier=Modifier.weight(1f))
                            TextButton({
                                nav.ask("取消等待","只删除本机这个账号的登录状态，已有包裹和归档保留。","确认取消",true) {
                                    vm.unbind(waiting.client_account_id)
                                }
                            }) { Label("取消等待",12,Red) }
                        }
                    }
                    for (a in accounts) {
                        val id=a.client_account_id
                        val problem=h.failure(id)
                        Column(Modifier.padding(horizontal=13.dp,vertical=6.dp)) {
                            Row(verticalAlignment=Alignment.CenterVertically) {
                                Label(a.remark_name,15,Ink,true,Modifier.weight(1f),1)
                                if (problem!=null || a.status=="expired") Chip(if(a.status=="expired") "Cookie 失效" else "需处理",Red,T.semanticDangerBg)
                                else Chip("正常",Green,T.semanticPickedBg)
                                TextButton({
                                    nav.input("修改账号备注",a.remark_name,"用于区分来源账号，最多 8 字") { text ->
                                        val cleaned=validated(text,8,"备注")
                                        require(cleaned.isNotBlank()) { "请填写备注" }
                                        vm.edit { save(account(id).copy(remark_name=cleaned,updated_at=now())) }
                                    }
                                }) { Label("备注",12,Blue) }
                                TextButton({ nav.login(key,id) }) { Label("重登",12,Blue) }
                                TextButton({
                                    nav.ask("解绑$name · ${a.remark_name}","只删除该账号的本机 Cookie，并停止该账号的同步。同渠道其他账号不受影响，已取件记录保留。","确认解绑",true) {
                                        vm.unbind(id)
                                    }
                                }) { Label("解绑",12,Muted) }
                            }
                            Label(listOf(a.masked_nick,a.phone_tail.takeIf { it.isNotBlank() }?.let { "尾号 $it" }.orEmpty(),
                                if(a.last_sync_at!=null) "上次成功 ${friendly(a.last_sync_at)}" else "尚未取得物流",
                                h.local["order-note/$id"].orEmpty(), problem?.detail.orEmpty()).filter(String::isNotEmpty).joinToString(" · "),12,if(problem==null) Muted else T.goldDarkText)
                            Row(horizontalArrangement=Arrangement.spacedBy(9.dp)) {
                                if (a.status != "expired") Chip("查看官方订单") { nav.login(key,id,browse=true) }
                                Chip("刷新该账号") { vm.refresh("manual",setOf(id)) }
                            }
                            Gap(6)
                        }
                        HorizontalDivider(color=Background)
                    }
                    Box(Modifier.fillMaxWidth().background(if(full) T.semanticWarningBg else T.brandPrimaryBgSoft)
                        .testTag("add-$key").clickable {
                            if (full) nav.ask("已达 3 个账号上限","失效账号也占用名额。可在本渠道账号行选择「解绑」，再添加新账号。","查看账号") {}
                            else nav.ask("选择登录方式","内置官方网页仅在本机读取物流。已有本人 Cookie 可在网页底部选择手动导入。","内置网页登录") { nav.login(key) }
                        }.padding(13.dp),contentAlignment=Alignment.Center) {
                        Label(if (full) "已达 3 个账号上限，请先解绑" else "＋ 添加${name}账号（还可再绑 ${3-accounts.size} 个）",
                            13,if(full) T.goldDarkText else Blue,true)
                    }
                }
            }
            Action("抖音商城截图导入",Modifier.testTag("mall-from-image"),secondary=true) {
                nav.targetId=""; nav.sheet="screenshot"
            }
            Hint("抖音商城、1688、小红书等平台可在添加快递时选择，无需网页登录。")
            Gap()
        }
    }
}

@Composable fun LoginPage() {
    val nav=LocalNav.current
    val h=LocalData.current
    val vm=nav.model
    val key=nav.channel
    val name=channels[key].orEmpty()
    val site=vm.app.channelClient.sites.getValue(key)
    val current = h.accounts[nav.accountId]
    val active = h.activeAccounts.filter { it.channel==key }
    val scope=rememberCoroutineScope()
    var page by remember { mutableStateOf<OrderPage?>(null) }
    var status by remember { mutableStateOf("正在清理上一会话…") }
    var busy by remember { mutableStateOf(false) }
    var remark by remember { mutableStateOf(current?.remark_name ?: if(active.isEmpty()) "主号" else "账号${active.size+1}") }
    var showCookie by remember { mutableStateOf(false) }
    var input by remember { mutableStateOf("") }
    var initial by remember { mutableStateOf<Session?>(null) }
    var viaImport by remember { mutableStateOf(false) }
    var restart by remember { mutableIntStateOf(0) }
    var host by remember { mutableStateOf(site.origin(site.orders)) }
    DisposableEffect(Unit) {
        val window=(nav.context as? Activity)?.window
        window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        onDispose { window?.clearFlags(WindowManager.LayoutParams.FLAG_SECURE) }
    }
    LaunchedEffect(restart) {
        try {
            if (restart == 0 && nav.browseOrders && current != null) {
                val snapshot = withContext(Dispatchers.IO) {
                    vm.app.vault.session(vm.connection.value.scope,current.client_account_id)?.let { wire.decodeFromString<Session>(it) }
                }
                snapshot?.validate(site,key,current.platform_uid)
                initial = snapshot
                viaImport = snapshot != null && current.bind_method == "manual_cookie"
            }
            WebSessions.withPage(nav.context,site,initial) { activePage ->
                page=activePage
                activePage.onChange={
                    status=it
                    activePage.view.url?.takeIf(site::allowed)?.let { u -> host=site.origin(u) }
                }
                activePage.load(initial?.target ?: site.orders)
                awaitCancellation()
            }
        } catch (cancelled: CancellationException) { throw cancelled }
        catch (_: Exception) { status="无法启动隔离会话，请返回后重试" }
        finally { page=null }
    }
    fun save(result: LoginResult, update: Boolean) {
        scope.launch {
            try {
                busy=true
                vm.bind(key,remark,result,update,current)
                nav.back()
            } catch(e: Exception) { status=e.explanation() }
            finally { busy=false }
        }
    }
    fun read() {
        val currentPage=page ?: return
        busy=true
        scope.launch {
            try {
                val result=currentPage.confirm(key,viaImport)
                if (nav.browseOrders && result.rows.isEmpty()) unreadable()
                val match=active.find { it.platform_uid==result.identity }
                if (match!=null && current==null) {
                    nav.ask("已绑定「${match.remark_name}」","该平台账号已经存在。确认将更新原 Cookie，取消后可点换号登录。","更新原 Cookie") {
                        save(result,true)
                    }
                } else if (current == null) {
                    val label = result.maskedNick.ifBlank { "已核验平台身份" }
                    val summary = if (result.rows.isEmpty()) "暂未读到有效物流，保存后将重试" else "待核对 ${result.rows.size} 条物流"
                    nav.ask("确认绑定「${remark.trim().ifEmpty { "主号" }}」","$name · $label\n$summary。取消可修改备注或换号。","保存账号") { save(result,false) }
                } else save(result,false)
            } catch (_: TimeoutCancellationException) { status="读取超时，请在官方物流详情页重试" }
            catch (e: ChannelProblem) { status=e.detail }
            catch (e: Exception) { status=e.explanation() }
            finally { busy=false }
        }
    }
    Column(Modifier.fillMaxSize().navigationBarsPadding().imePadding()) {
        TitleBar(if (nav.browseOrders) "$name 官方订单" else "$name 官方登录","刷新") { page?.view?.reload() }
        Column(Modifier.padding(horizontal=13.dp,vertical=7.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Picture(R.drawable.lock,14,tint=T.goldDarkText); Gap(5)
                Label(host,11,Muted,modifier=Modifier.weight(1f),lines=1)
                Chip("换号") { initial=null; viaImport=false; restart++ }
                Gap(5)
                Chip("备用入口") { page?.load(site.alternative) }
            }
            Label(status,12, if(status.contains("失败") || status.contains("未")) T.goldDarkText else T.brandPrimaryActive,
                modifier=Modifier.testTag("login-status"),lines=3)
        }
        Box(Modifier.weight(1f).fillMaxWidth().background(White)) {
            val web=page
            if (web!=null) key(web) { AndroidView({ web.view },Modifier.fillMaxSize()) }
            else CircularProgressIndicator(Modifier.align(Alignment.Center))
        }
        Column(Modifier.fillMaxWidth().background(White).padding(12.dp),verticalArrangement=Arrangement.spacedBy(7.dp)) {
            if(showCookie) {
                Label("仅限本人官方会话。登录信息在本机校验，切勿发给他人。",12,T.goldDarkText)
                Field(input,{ input=it },"Cookie 请求头的值",secret=true)
                Action("在独立会话中验证",enabled=input.isNotBlank()) {
                    val header=input.trim().removePrefix("Cookie:").trim()
                    if (header.contains('\n') || header.contains('\r') || !header.contains('=')) {
                        status="请填写单行 Cookie 值"
                    } else {
                        initial=Session(site.orders,mapOf(site.origin(site.orders) to header))
                        viaImport=true
                        showCookie=false; input=""; restart++
                    }
                }
            } else {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Field(remark,{ remark=it },"账号备注（最多 8 字）",Modifier.weight(1f),tag="login-remark")
                    Gap(9)
                    Action(if (busy) "正在核验…" else "确认读取",Modifier.weight(1f).testTag("login-confirm"),enabled=!busy && page!=null) { read() }
                }
            }
            Row(verticalAlignment=Alignment.CenterVertically) {
                Label("独立会话 · Cookie 仅存本机",11,Muted,modifier=Modifier.weight(1f))
                Chip("官网") { page?.load(site.home) }
                Gap(5); Chip("订单页") { page?.load(site.orders) }
                Gap(5); Chip(if(showCookie) "网页登录" else "手动导入") { showCookie=!showCookie; input="" }
            }
        }
    }
}
