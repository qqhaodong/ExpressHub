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

import androidx.compose.foundation.layout.FlowRow
import androidx.compose.runtime.saveable.rememberSaveable
import com.expresshub.app.auth.ChannelProblem

@Composable fun Menu() {
    val nav = LocalNav.current
    Sheet("快递快捷菜单","添加、筛选和刷新快递") {
        Panel(space=0) {
            MenuItem(R.drawable.plus,"添加快递","选择购物渠道、填写单号或识别抖音截图",Blue) { nav.targetId=""; nav.sheet="manual" }
            HorizontalDivider(color = Background)
            MenuItem(R.drawable.filter,"筛选快递","按购物渠道、来源账号、手机号尾号筛选",T.semanticPendingDot) { nav.sheet="filter" }
            HorizontalDivider(color = Background)
            MenuItem(R.drawable.refresh,"刷新快递","更新全部账号的物流和同步记录",Green) {
                nav.sheet=""; nav.jump(0); nav.model.refresh("menu")
            }
        }
        Action("取消",secondary=true) { nav.sheet="" }
    }
}
@Composable fun MenuItem(icon: Int, title: String, sub: String, color: Color, click: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick=click).padding(15.dp),verticalAlignment=Alignment.CenterVertically) {
        Box(Modifier.size(42.dp).clip(RoundedCornerShape(13.dp)).background(color), contentAlignment=Alignment.Center) {
            Picture(icon,20,tint=White)
        }
        Gap(12)
        Column(Modifier.weight(1f)) { Label(title,16,Ink,true); Gap(4); Label(sub,12,Muted) }
        Gap(6)
        Picture(R.drawable.chevron_right,15,tint=Muted)
    }
}
@Composable fun Choice(text: String, selected: Boolean, modifier: Modifier = Modifier, click: () -> Unit) {
    Row(modifier.clip(RoundedCornerShape(10.dp)).background(if(selected) T.brandPrimaryBgSoft else White)
        .border(1.dp, if (selected) Blue else T.neutralBorderLight,RoundedCornerShape(10.dp))
        .clickable(onClick=click).padding(horizontal=12.dp,vertical=10.dp), verticalAlignment = Alignment.CenterVertically) {
        if(selected) { Picture(R.drawable.check_circle,14,tint=Blue); Gap(4) }
        Label(text,13,if(selected) Blue else T.neutralTextSecondary,selected,lines=1)
    }
}
@OptIn(ExperimentalLayoutApi::class)
@Composable fun Options(items: Map<String,String>, selected: Set<String>, change: (String) -> Unit) {
    FlowRow(horizontalArrangement=Arrangement.spacedBy(7.dp),verticalArrangement=Arrangement.spacedBy(7.dp)) {
        for ((k,v) in items) Choice(v,k in selected,Modifier.testTag("option-$k")) { change(k) }
    }
}
private fun Set<String>.toggle(item: String) = if (item in this) this - item else this + item

@Composable fun FilterSheet() {
    val nav = LocalNav.current
    val h = LocalData.current
    var filter by remember { mutableStateOf(nav.filter) }
    val all = remember(h) { h.visible() }
    val result = all.filter(filter::matches)
    val accounts = h.accounts.values.filter { a -> (a.deleted==0 && a.channel in bindableChannels) || all.any { it.account_client_id == a.client_account_id } }
        .associate { it.client_account_id to h.label(it) } + ("manual" to "手动添加")
    val phones = h.tailOptions().associate { it.phone_tail to "${it.remark} ${it.phone_tail}".trim() } +
        if (all.any { it.phone_tail.isBlank() }) mapOf("" to "尾号未知") else emptyMap()
    Sheet("筛选快递 · ${result.size} 件","同类条件可多选，不同类别同时生效。当前分类 ${result.count { it.status_category==nav.tab }} 件") {
        Field(filter.query, { filter=filter.copy(query=it) }, "搜索商品、单号、取件码或地点",tag="keyword")
        Label("购物渠道",14,Ink,true)
        val sources = shoppingSources.filterKeys { id ->
            id in bindableChannels || id in filter.channel || all.any { it.shoppingChannel == id }
        } + ("manual" to "全部手动单")
        Options(sources,filter.channel) { filter=filter.copy(channel=filter.channel.toggle(it)) }
        Label("来源账号",14,Ink,true)
        Options(accounts,filter.account) { filter=filter.copy(account=filter.account.toggle(it)) }
        Label("手机号尾号",14,Ink,true)
        if (phones.isEmpty()) Label("添加或同步包裹后自动识别",12,Muted)
        Options(phones,filter.tail) { filter=filter.copy(tail=filter.tail.toggle(it)) }
        Row(horizontalArrangement=Arrangement.spacedBy(10.dp)) {
            Action("重置",Modifier.weight(.8f),secondary=true) { filter=Filter() }
            Action("查看 ${result.size} 件",Modifier.weight(1.5f)) {
                nav.filter=filter
                if (result.isNotEmpty() && result.none { it.status_category==nav.tab }) nav.tab=result.first().status_category
                nav.jump(0)
            }
        }
    }
}
@Composable fun GroupSheet() {
    val nav = LocalNav.current
    val hub = LocalData.current
    var mode by remember { mutableStateOf(hub.mode(nav.tab)) }
    var global by remember { mutableStateOf(false) }
    Sheet("切换分组","只改当前分类，或设为全部分类的默认分组") {
        for ((k,v) in groupModes) Choice(v,k==mode,Modifier.fillMaxWidth()) { mode=k }
        Row(Modifier.fillMaxWidth().clickable { global=!global },verticalAlignment=Alignment.CenterVertically) {
            Checkbox(global,{ global=it }); Label("应用到待取件、在途和已取件")
        }
        Action("确认分组") {
            nav.model.save {
                if(global) {
                    pref("group_rule",mode)
                    categories.keys.forEach { pref("group_rule_$it","inherit") }
                } else pref("group_rule_${nav.tab}",mode)
            }
            nav.sheet=""
        }
    }
}
@Composable fun CodesSheet() {
    val nav = LocalNav.current
    val s = nav.group ?: return
    val current = LocalData.current.select("pending",nav.filter).associateBy { it.client_pkg_id }
    val list = s.items.mapNotNull { current[it.client_pkg_id] }
    Sheet("取件码清单 · ${list.size} 件",s.title+" · 缺少取件码的包裹附带说明") {
        for (p in list) Panel(space=12) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Picture(logo(p.shoppingChannel),22); Gap()
                Label("${p.courier} · ${p.phone_tail.ifBlank { "未知尾号" }}",13,Ink,true,Modifier.weight(1f))
                if (p.pickup_code.isNotBlank()) Chip(p.pickup_code,size=15) { nav.copy(p.pickup_code,"取件码") }
                else Label("缺码，请核对",12,T.semanticWarningText)
            }
            Label(p.title,12,Muted,lines=1)
        }
        Action("复制整组",icon=R.drawable.copy,enabled=list.isNotEmpty()) { nav.copy(Rules.codes(list),"整组取件码") }
    }
}

@Composable fun ManualSheet() {
    val nav = LocalNav.current
    val hub = LocalData.current
    val p = hub.parcels[nav.targetId]
    val edit = p != null
    var image by rememberSaveable { mutableStateOf(!edit && nav.sheet=="screenshot") }
    var source by rememberSaveable { mutableStateOf(p?.sourceId.orEmpty()) }
    var choosing by remember { mutableStateOf(false) }
    var scanning by remember { mutableStateOf(false) }
    var ready by remember { mutableStateOf(false) }
    var needsStatus by remember { mutableStateOf(false) }
    var typed by remember { mutableStateOf(Manual("")) }
    var tracking by rememberSaveable { mutableStateOf(p?.tracking_no.orEmpty()) }
    var company by rememberSaveable { mutableStateOf(p?.courier.orEmpty()) }
    var title by rememberSaveable { mutableStateOf(p?.title.orEmpty()) }
    var pending by rememberSaveable { mutableStateOf(p?.status_category != "transit") }
    var code by rememberSaveable { mutableStateOf(p?.pickup_code.orEmpty()) }
    var location by rememberSaveable { mutableStateOf(p?.location_name.orEmpty()) }
    var phone by remember { mutableStateOf(p?.phone_tail.orEmpty()) }
    var failure by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val parsed = runCatching { Rules.phone(phone) }.getOrNull()
    var editingCompany by remember { mutableStateOf(false) }
    val automatic = Rules.company(tracking)
    fun load(d: Manual) {
        tracking=d.tracking; company=d.company; title=d.title; pending=d.atStation
        code=d.code; location=d.location; phone=d.phone; source=d.source
        failure=""; editingCompany=false; choosing=false
    }
    Sheet(if(edit) "编辑手动快递" else if(image) "抖音商城截图导入" else "手动添加快递单号",
        if(image) "仅在本机识别，逐项核对后保存为手动单" else "可填写 4 位尾号或 11 位手机号，只把尾号同步到服务器",
        footer=if (image && !ready) null else { {
            if (failure.isNotEmpty()) Label(failure,13,Red,true)
            Action(if(image) "核对无误，保存包裹" else "保存并查看这个包裹",Modifier.testTag("manual-save"),enabled=!busy && !scanning && !needsStatus) {
                // Snapshot the submitted values on the UI thread. Field errors don't require Room.
                val draft = Manual(tracking, company, title, pending, code, location, phone, source, image)
                try {
                    Rules.manual(draft)
                } catch (e: IllegalArgumentException) {
                    failure = e.explanation()
                    return@Action
                }
                busy = true
                nav.model.launch {
                    try {
                        val item = nav.model.edit { manual(draft, p?.client_pkg_id) }
                        nav.tab=item.status_category; nav.filter=Filter(); nav.jump(0); nav.open(item)
                    } catch (e: Exception) { failure=e.explanation() }
                    finally { busy=false }
                }
            }
        } }) {
        if (!edit) Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            Choice("手动填写",!image,Modifier.weight(1f).testTag("mode-manual")) {
                if (image && !scanning && !busy) {
                    load(typed); needsStatus=false; ready=false; image=false
                }
            }
            Choice("抖音截图识别",image,Modifier.weight(1f).testTag("mode-screenshot")) {
                if (!image && !busy) {
                    typed=Manual(tracking,company,title,pending,code,location,phone,source)
                    image=true; ready=false; choosing=false
                }
            }
        }
        if (image) {
            ScreenshotPicker(scanning || busy,{ scanning=it }) { result ->
                ready=result!=null
                needsStatus=result?.statusKnown==false
                if (result != null) load(result.draft)
            }
            if (!ready) return@Sheet
            Label("请逐位核对运单号，识别结果可以修改，不会绑定账号或自动刷新。",12,T.goldDarkText)
        }
        Choice("购物渠道  " + (shoppingSources[source] ?: "请选择（选填）"), choosing,
            Modifier.fillMaxWidth().testTag("source-picker")) { choosing = !choosing }
        if (choosing) {
            Options(if (image) shoppingSources else shoppingSources + ("" to "不指定"), setOf(source)) {
                source=it; choosing=false
            }
        }
        Label("快递单号 *",13,Ink,true)
        Field(tracking,{ tracking=it; if(!editingCompany) company=""; failure="" },"请输入至少 6 位单号",tag="manual-tracking")
        Row(verticalAlignment=Alignment.CenterVertically) {
            Label(if(company.isBlank()) "自动识别 · $automatic" else "快递公司 · $company",12,Green,true,Modifier.weight(1f))
            Chip(if(editingCompany) "收起" else "修改快递公司") { editingCompany=!editingCompany }
        }
        if(editingCompany) {
            Field(company,{company=it},automatic,tag="manual-company")
            Options(carriers.values.distinct().associateWith { it },setOf(company)) { company=it; editingCompany=false }
        }
        Label(if(needsStatus) "未能确认物流状态，请选择" else "当前状态",13,Ink,true)
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            Choice("已到驿站",!needsStatus && pending,Modifier.weight(1f)) { pending=true; needsStatus=false; failure="" }
            Choice("还在路上",!needsStatus && !pending,Modifier.weight(1f)) { pending=false; needsStatus=false; failure="" }
        }
        Row(horizontalArrangement=Arrangement.spacedBy(8.dp)) {
            if(pending) Field(code,{code=it;failure=""},"取件码 *",Modifier.weight(1f),tag="manual-code")
            Field(location,{location=it},if(pending)"取件地点" else "当前 / 预计地点",Modifier.weight(1.4f),tag="manual-location")
        }
        Field(title,{title=it},"商品名称或备注（选填）",tag="manual-title")
        Label("收件手机号尾号",13,Ink,true)
        val tails = hub.tailOptions().associate { it.phone_tail to "${it.remark} ${it.phone_tail}".trim() }
        if (tails.isNotEmpty()) Options(tails,setOf(parsed?.digits.orEmpty())) { phone=it; failure="" }
        Field(phone,{phone=it;failure=""},"4 位尾号或 11 位手机号（选填）",number=true,tag="manual-phone")
        if (parsed == null) Label("请填 4 位尾号或 11 位手机号",12,T.semanticWarningText)
        else if(parsed.digits.isNotEmpty()) Label("已提取尾号 ${parsed.digits}"+if(parsed.mask.isNotBlank()) " · ${parsed.mask} 只保存在本机" else "",12,Green)
    }
}
