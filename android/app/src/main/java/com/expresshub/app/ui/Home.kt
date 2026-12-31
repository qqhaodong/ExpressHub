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

import androidx.compose.foundation.lazy.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.nestedscroll.*
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.platform.LocalDensity
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.expresshub.app.Refresh
import com.expresshub.app.auth.*
import kotlinx.coroutines.delay

@Composable fun Home() {
    val nav = LocalNav.current
    val h = LocalData.current
    val vm = nav.model
    val job by vm.progress.collectAsStateWithLifecycle()
    val recovered by vm.lastRecoveries.collectAsStateWithLifecycle()
    val all = remember(h) { h.visible() }
    val filtered = remember(all,nav.filter) { all.filter(nav.filter::matches) }
    val items = remember(filtered,nav.tab) { filtered.filter { it.status_category == nav.tab } }
    val mode = h.mode(nav.tab)
    val sections = remember(items,mode,h.phones) { Rules.group(items,mode,h.phones) }
    val errors = h.activeAccounts.filter { h.failure(it.client_account_id) != null }
    val subtitle = when {
        job.active && job.trigger == "open" -> "正在自动更新 · 仍可浏览本机记录"
        job.active -> "正在刷新 · 列表可继续查看"
        nav.filter.active -> "已筛选 · 共 ${filtered.size} 件包裹"
        errors.isNotEmpty() -> "${h.activeAccounts.size - errors.size} 个账号正常 · ${errors.size} 个需处理"
        nav.tab == "picked" -> "只记录绑定后完成的取件 · 保留 ${h.pref("keep_days","90")} 天"
        nav.tab == "transit" -> "在途包裹 ${items.size} 件 · 到站后自动归入待取件"
        h.activeAccounts.isEmpty() -> "把不同渠道的快递放在一起"
        else -> "${h.activeAccounts.size} 个已绑定账号 · ${groupModes[mode]}"
    }
    val scroll = rememberLazyListState()
    val density = LocalDensity.current.density
    val allow = h.on("allow_pull_refresh")
    var drag by remember { mutableFloatStateOf(0f) }
    val nested = remember(scroll,density,allow,job.active) {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source != NestedScrollSource.UserInput || drag <= 0 || available.y >= 0) return Offset.Zero
                val consumed = maxOf(available.y,-drag*density)
                drag += consumed / density
                return Offset(0f,consumed)
            }
            override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
                if (allow && !job.active && source == NestedScrollSource.UserInput && !scroll.canScrollBackward && available.y > 0) {
                    drag = minOf(86f/T.motionRefreshDamping,drag+available.y/density)
                    return Offset(0f,available.y)
                }
                return Offset.Zero
            }
            override suspend fun onPreFling(available: Velocity): Velocity {
                val value = Rules.pull(drag)
                drag = 0f
                if (value > T.motionRefreshThresholdPt) vm.refresh("pull")
                return if (value > 0) Velocity(0f,available.y) else Velocity.Zero
            }
        }
    }
    LaunchedEffect(nav.tab,nav.filter) { scroll.scrollToItem(0); drag=0f }
    LaunchedEffect(job.active) {
        if (job.active && job.trigger != "open") { drag = 0f; scroll.scrollToItem(0) }
    }
    Column(Modifier.fillMaxSize()) {
        Overview(subtitle)
        if (job.active && job.trigger == "open") LinearProgressIndicator(Modifier.fillMaxWidth().height(3.dp),color=Blue)
        Row(Modifier.fillMaxWidth().padding(horizontal=16.dp,vertical=12.dp).clip(RoundedCornerShape(13.dp))
            .background(T.neutralBorderLight).padding(3.dp)) {
            categories.entries.forEach { (key, title) ->
                val active = key == nav.tab
                Row(Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(if(active) White else Color.Transparent)
                    .testTag("category-$key").clickable { nav.tab = key }.padding(vertical=8.dp),
                    verticalAlignment=Alignment.CenterVertically,horizontalArrangement=Arrangement.Center) {
                    Label(title,14,if(active) Blue else Muted,true)
                    Gap(5)
                    Label(filtered.count { it.status_category == key }.toString(),11,if(active) Blue else Muted,true,
                        Modifier.clip(CardShape).background(if(active) T.brandPrimaryBg else T.neutralBgFill).padding(horizontal=6.dp))
                }
            }
        }
        if (drag > 0) Box(Modifier.fillMaxWidth().height(Rules.pull(drag).dp),contentAlignment=Alignment.Center) {
            Label(if (Rules.pull(drag) > T.motionRefreshThresholdPt) "松手刷新" else "下拉刷新",13,Blue,true)
        }
        LazyColumn(Modifier.weight(1f).nestedScroll(nested).testTag("packages"),
            state=scroll, contentPadding=PaddingValues(start=14.dp,end=14.dp,bottom=22.dp),verticalArrangement=Arrangement.spacedBy(10.dp)) {
            if (job.active && job.trigger != "open") item("progress") { ProgressPanel(job) }
            if (!job.active && errors.isNotEmpty()) item("errors") {
                Hint("${errors.size} 个账号未更新，旧包裹已保留。其他账号可正常使用。",R.drawable.alert,T.goldDarkText,T.semanticWarningBg)
            }
            if (!job.active) items(errors,key={ "fail/"+it.client_account_id }) { account ->
                FailurePanel(account,h.failure(account.client_account_id)!!)
            }
            if (!job.active && errors.size > 1) item { Action("一键重试全部失败账号",secondary=true) {
                vm.refresh("manual",errors.map { it.client_account_id }.toSet()) } }
            if (!job.active) items(recovered.filterKeys { id -> errors.none { it.client_account_id == id } }.values.toList()) {
                Hint("$it · 重试成功，已更新",R.drawable.check_circle,Green,T.semanticPickedBg)
            }
            item("controls") {
                Row(Modifier.fillMaxWidth().padding(horizontal=3.dp),verticalAlignment=Alignment.CenterVertically) {
                    Chip("${groupModes[mode]}  ▾", icon=R.drawable.sliders) { nav.sheet="group" }
                    Spacer(Modifier.weight(1f))
                    if(nav.filter.active) Chip("清除筛选",icon=R.drawable.close) { nav.filter=Filter() }
                    else if (allow) Chip("下拉刷新",icon=R.drawable.refresh) { vm.refresh("pull") }
                }
            }
            if (nav.tab != "pending") item {
                Hint(if(nav.tab=="transit") "运输中、派送中与已揽收都在这里。包裹到站或入柜后转入待取件。" else
                    "只显示绑定后完成取件的记录。误标的包裹可以在详情里撤回。",if(nav.tab=="transit") R.drawable.truck else R.drawable.shield)
            }
            if (items.isEmpty()) item { EmptyResults(nav.filter.active) }
            for (section in sections) {
                val foldedKey = "${nav.tab}/${section.key}"
                val isFolded = h.local["fold/$foldedKey"] != null
                if (section.title.isNotEmpty()) {
                    item("group/$foldedKey") { SectionHeader(section,foldedKey,isFolded,true) }
                    if (isFolded) continue
                }
                if (section.children.isEmpty()) {
                    items(section.items, key={ it.client_pkg_id }) { PackageCard(it) }
                } else for (child in section.children) {
                    val childKey = "${nav.tab}/${child.key}"
                    val folded = h.local["fold/$childKey"] != null
                    item("sub/$childKey") { SectionHeader(child,childKey,folded,false) }
                    if (!folded) items(child.items, key={ it.client_pkg_id }) { PackageCard(it) }
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable fun ProgressPanel(job: Refresh) {
    Panel(Modifier.border(1.dp,T.neutralBorderBlue,CardShape).testTag("refresh-panel")) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            CircularProgressIndicator(Modifier.size(29.dp),color=Blue,strokeWidth=3.dp)
            Gap(13)
            Column(Modifier.weight(1f)) {
                Label("正在刷新快递…",15,Ink,true)
                Label(job.current.ifEmpty { if (job.names.isEmpty()) "正在同步记录" else "等待账号响应" },12,Muted)
            }
            Label("${job.done}/${job.names.size}",18,Blue,true)
        }
        Gap(12)
        LinearProgressIndicator(progress = { job.fraction }, modifier = Modifier.fillMaxWidth().height(5.dp),color=Blue,trackColor=T.brandPrimaryBg)
        Gap(6)
        FlowRow(horizontalArrangement=Arrangement.spacedBy(6.dp),verticalArrangement=Arrangement.spacedBy(6.dp)) {
            for ((id,name) in job.names) {
                    val status = job.result[id]
                    val pair = when (status) {
                        "ok" -> Green to T.semanticPickedBg
                        "fail" -> Red to T.semanticDangerBg
                        "running" -> Blue to T.brandPrimaryBg
                        else -> Muted to T.neutralBgFill
                    }
                    val label = when (status) { "ok" -> "✓ "; "fail" -> "失败 "; "running" -> "更新 "; else -> "等待 " }
                Chip(label+name,pair.first,pair.second,11)
            }
        }
    }
}
@Composable fun FailurePanel(account: Account, failure: Failure) {
    val nav = LocalNav.current
    val hub = LocalData.current
    val login = failure.reason in setOf("cookie_expired","verification","login_required","captcha","parse")
    val id = account.client_account_id
    Panel(Modifier.border(1.dp,if(login) T.semanticDangerBgBorder else T.semanticWarningBgBorder,CardShape)) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Picture(logo(account.channel),26); Gap()
            Label(hub.label(account),15,Ink,true,Modifier.weight(1f),1)
            Chip(when (failure.reason) { "cookie_expired" -> "Cookie 失效"; "timeout" -> "网络超时"; "login_required" -> "需登录"; else -> "未更新" },
                if(login) Red else T.semanticWarningText,if(login) T.semanticDangerBg else T.semanticWarningBg)
        }
        Gap()
        Label(failure.detail,13,Muted)
        if (account.last_sync_at != null) Label("保留旧数据 · ${friendly(account.last_sync_at)}",12,Muted)
        Gap(10)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (login) {
                Action("只重试接口",Modifier.weight(1f),secondary=true,compact=true) { nav.model.refresh("manual",setOf(id)) }
                Action(if(failure.reason=="parse") "去官方页读取" else "去重登${account.remark_name}",Modifier.weight(1.3f),compact=true) {
                    nav.login(account.channel,id,browse=failure.reason=="parse")
                }
            } else Action("单独重试「${hub.label(account)}」",icon=R.drawable.refresh) { nav.model.refresh("manual",setOf(id)) }
        }
    }
}

@Composable fun SectionHeader(s: Section, key: String, folded: Boolean, primary: Boolean) {
    val nav = LocalNav.current
    val hub = LocalData.current
    val phone = (hub.mode(nav.tab) == "phone_then_loc") == primary
    val icon = if (s.key == "manual") R.drawable.box else if (phone) R.drawable.person else R.drawable.location
    val color = if(phone) Green else Blue
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(if(primary) T.neutralBorderLight.copy(alpha=.75f) else Color.Transparent)
        .clickable { nav.model.fold(key) }.padding(horizontal=9.dp,vertical=if(primary) 8.dp else 2.dp),verticalAlignment=Alignment.CenterVertically) {
        Picture(icon,if(primary) 18 else 14,tint=color); Gap(7)
        Label(s.title,if(primary) 15 else 13,Ink,true,Modifier.weight(1f),2)
        Label("${s.items.size} 件",12,Muted,true)
        Gap(4)
        Picture(if(folded) R.drawable.chevron_right else R.drawable.chevron_down,13,tint=Muted)
        if (primary && nav.tab=="pending") {
            Gap(5)
            Chip("取件码清单",Blue,White) { nav.group=s; nav.sheet="codes" }
        }
    }
}
@Composable fun PackageCard(p: Parcel) {
    val nav = LocalNav.current
    val hub = LocalData.current
    val account = hub.accounts[p.account_client_id]
    val stale = account?.let { it.deleted != 0 || hub.failure(it.client_account_id) != null } ?: false
    val category = p.status_category
    val pending = category=="pending"
    val transit = category=="transit"
    Panel(Modifier.testTag("parcel-"+p.client_pkg_id).clickable { nav.open(p) },space=13) {
        Row(verticalAlignment=Alignment.CenterVertically) {
            Picture(logo(p.shoppingChannel),24); Gap(6)
            Label(p.origin,12,Ink,true,lines=1)
            Gap(5)
            Label(hub.accountName(p),11,T.neutralTextSecondary,true,
                Modifier.widthIn(max=80.dp).clip(RoundedCornerShape(6.dp)).background(T.neutralBgFill).padding(4.dp),1)
            Gap(6)
            Label(p.courier,11,Muted,modifier=Modifier.weight(1f),lines=1)
            Chip(p.status_label.ifEmpty { categories[category].orEmpty() },
                if (pending) T.semanticPendingText else if (transit) Blue else Green,
                if (pending) T.semanticPendingBg else if (transit) T.brandPrimaryBg else T.semanticPickedBg)
        }
        Gap(7)
        Label(p.title.ifBlank { p.tracking_no },15,Ink,true,lines=2)
        Gap(6)
        Row(verticalAlignment=Alignment.CenterVertically) {
            Picture(R.drawable.location,14,tint=Blue); Gap(4)
            if(transit) { Label(if(p.location_name.isEmpty()) "预计 " else "当前 ",12,Blue) }
            Label(p.location_name.ifBlank { if(transit) p.eta_text.ifBlank { "等待物流更新" } else "地点待补充" },
                12,T.neutralTextSecondary,modifier=Modifier.weight(1f),lines=2)
            Gap(5)
            Chip(if(p.phone_tail.isBlank()) "尾号待确认" else "尾号 ${p.phone_tail}",T.neutralTextSecondary,T.neutralBgFill)
        }
        Gap(8)
        when {
            pending && p.pickup_code.isNotEmpty() -> Row(verticalAlignment=Alignment.CenterVertically) {
                Row(Modifier.weight(1f).clip(RoundedCornerShape(10.dp)).background(T.brandPrimaryBgSoft)
                    .border(1.dp,T.neutralBorderBlue,RoundedCornerShape(10.dp)).clickable { nav.copy(p.pickup_code,"取件码") }
                    .padding(horizontal=10.dp,vertical=5.dp), verticalAlignment=Alignment.CenterVertically) {
                    Label("取件码",11,Blue); Gap(7)
                    Label(p.pickup_code,if(p.pickup_code.length > 11) 16 else T.typeCodeInlineSize,T.brandPrimaryDeep,true,lines=2)
                }
                Gap(8)
                Action("复制",icon=R.drawable.copy,compact=true) { nav.copy(p.pickup_code,"取件码") }
            }
            pending -> Row(verticalAlignment=Alignment.CenterVertically) {
                Label("取件码待补充",12,Muted,modifier=Modifier.weight(1f))
                if (p.channel in bindableChannels) { Chip("跳官方",icon=R.drawable.link) { nav.official(p) }; Gap(5) }
                Chip("手动填码",White,Blue) { nav.code(p) }
            }
            transit -> Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(9.dp)).background(T.brandPrimaryBgSoft).padding(9.dp),
                verticalAlignment=Alignment.CenterVertically) {
                Picture(R.drawable.truck,15,tint=Blue); Gap(5)
                Label(p.eta_text.ifBlank { "预计时间待更新" },13,Blue,true,Modifier.weight(1f),2)
                if (p.source_type=="manual") Chip("到站补码",Blue,White) { nav.code(p) } else Label("到站后显示取件码",11,Muted)
            }
            else -> Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(9.dp)).background(T.neutralBgSubtle).padding(9.dp)) {
                val pickup = hub.archive(p.client_pkg_id)
                Label("${friendly(pickup?.picked_at)}  ${p.pickup_code}",12,Muted,modifier=Modifier.weight(1f),lines=1)
                Label(if (pickup?.picked_source=="manual") "手动标记" else "自动识别",12,Green,true)
            }
        }
        if (stale && category != "picked") {
            Gap(5)
            Label((if (account?.deleted == 1) "原账号已解绑" else "旧数据") + " · ${friendly(account?.last_sync_at)}",11,T.goldDarkText)
        }
    }
}

@Composable fun EmptyResults(filtered: Boolean) {
    val nav = LocalNav.current
    val hub = LocalData.current
    Column(Modifier.fillMaxWidth().clip(CardShape).background(White).padding(vertical=22.dp,horizontal=18.dp),horizontalAlignment=Alignment.CenterHorizontally) {
        val canBind = hub.activeAccounts.isEmpty() && !filtered
        Picture(if(canBind) R.drawable.illus_bind_channel else R.drawable.illus_empty_packages,136)
        Label(if(filtered) "没有匹配的包裹" else "暂无${categories[nav.tab]}包裹",17,Ink,true)
        Gap(5)
        Label(if(filtered) "可以换个条件再试试" else if(canBind) "绑定购物渠道，或添加一个快递单号" else "刷新后可在这里查看最新进度",13,Muted)
        Gap(15)
        if(filtered) Action("清除筛选",compact=true) { nav.filter=Filter() }
        else Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            if (canBind) Action("绑定渠道",compact=true) { nav.jump(1) }
            Action("添加快递",secondary=canBind,icon=R.drawable.plus,compact=true) { nav.targetId=""; nav.sheet="manual" }
        }
    }
}
