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

import androidx.compose.ui.layout.ContentScale
import kotlinx.coroutines.delay

@Composable fun InfoRow(name: String, value: String, copy: String? = null) {
    val nav = LocalNav.current
    Row(Modifier.fillMaxWidth().padding(vertical=11.dp),verticalAlignment=Alignment.CenterVertically) {
        Label(name,13,Muted,modifier=Modifier.width(100.dp))
        Label(value.ifEmpty { "暂无" },13,Ink,true,Modifier.weight(1f))
        if (!copy.isNullOrBlank()) { Gap(6); Chip("复制") { nav.copy(copy,name) } }
    }
}
@Composable fun DetailPage() {
    val nav = LocalNav.current
    val h = LocalData.current
    val id = nav.detailId
    val p = h.visible().find { it.client_pkg_id == id }
    if (p == null) { Screen("包裹详情") { Hint("本机暂无该记录，可能已删除或已超出保留期限。") }; return }
    val archive = h.archive(id)
    val transit = p.status_category == "transit"
    val manual = p.source_type == "manual"
    val name = p.origin
    val title = if(archive!=null) "取件时间" else if (transit) "预计送达" else "驿站取件码"
    val headline = if(archive!=null) friendly(archive.picked_at) else if(transit) p.eta_text.ifBlank { "等待物流更新" } else p.pickup_code.ifEmpty { "暂无取件码" }
    val account = h.accounts[p.account_client_id]
    val phone = p.phone_tail.ifEmpty { "待确认" }
    val timeline = h.history(id).ifEmpty { listOfNotNull(p.latest_trace.ifBlank { null }) }
    var deleting by remember(id) { mutableStateOf(false) }
    LaunchedEffect(deleting) { if (deleting) { delay(3000); deleting=false } }
    Column(Modifier.fillMaxSize().navigationBarsPadding()) {
        TitleBar("包裹详情","分享") { nav.share(p) }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp),verticalArrangement=Arrangement.spacedBy(13.dp)) {
            Row(verticalAlignment=Alignment.CenterVertically) {
                Picture(logo(p.shoppingChannel,true),47); Gap(11)
                Column {
                    Label(p.title,16,Ink,true)
                    Label(listOf(name,h.accountName(p),p.merchant).filter { it.isNotBlank() }.joinToString(" · "),12,Muted)
                }
            }
            Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(21.dp)).background(when {
                archive!=null -> Green; transit -> Blue; else -> T.navyBase
            })) {
                if (!transit && archive==null) Image(painterResource(R.drawable.bg_finance_header),null,Modifier.matchParentSize(),contentScale=ContentScale.Crop)
                Column(Modifier.padding(18.dp)) {
                    Row(verticalAlignment=Alignment.CenterVertically) {
                        Label(title,13,if(transit || archive!=null) White else T.goldLight,true,Modifier.weight(1f))
                        if (p.pickup_code.isNotBlank()) Chip("复制取件码",T.goldLight,T.navyBase.copy(alpha=.42f),12) {
                            nav.copy(p.pickup_code,"取件码")
                        }
                    }
                    Gap(9)
                    Label(headline,if (headline.length<=9 && !transit) 40 else 25,White,true,
                        Modifier.testTag("detail-headline").clickable(enabled=p.pickup_code.isNotEmpty()) { nav.copy(p.pickup_code,"取件码") })
                    Gap(9)
                    Label(p.location_name.ifBlank { "地点待补充" }+" · 尾号 $phone",15,White,true)
                    Gap(4)
                    val summary = when {
                        archive!=null -> (if(archive.picked_source=="manual") "手动标记" else "自动识别") +
                            (if(archive.time_source=="platform") " · 平台签收时间" else " · 本机记录时间")
                        transit -> if(manual) "到站后请手动补码" else "包裹入站后更新取件码"
                        p.code_source=="manual" -> "用户手动填写 · 平台刷新保留此码"
                        else -> p.location_addr.ifBlank { p.status_label }
                    }
                    Label(summary,12,White.copy(alpha=.86f))
                }
            }
            if (archive==null && (!transit || manual)) {
                Row(horizontalArrangement=Arrangement.spacedBy(9.dp)) {
                    if (p.channel in bindableChannels && p.pickup_code.isEmpty()) Action("去官方确认",Modifier.weight(1f),icon=R.drawable.link) { nav.official(p) }
                    Action(if (transit) "已到站，补填取件码" else if (p.pickup_code.isEmpty()) "手动填码" else "修改取件码",
                        Modifier.weight(1f),secondary=true) { nav.code(p) }
                }
            }
            Panel {
                Label("包裹与账号归属",15,Ink,true)
                Gap(6)
                InfoRow("来源渠道账号","$name · ${h.accountName(p)}" + if(account?.deleted==1) "（已解绑）" else "")
                HorizontalDivider(color=Background)
                InfoRow("快递单号","${p.courier} ${p.tracking_no}",p.tracking_no)
                HorizontalDivider(color=Background)
                InfoRow("收件手机尾号",phone+when {
                    h.local["correct/$id"] != null -> "（手动纠正）"
                    h.local["fallback/$id"]=="1" -> "（账号尾号推断）"
                    else -> ""
                })
                HorizontalDivider(color=Background)
                InfoRow(if(transit) "当前 / 预计" else "取件地点",p.location_name,
                    p.location_name.takeUnless { it == "取件地点待补充" || it == "暂无物流位置" })
                if (p.location_addr.isNotEmpty()) InfoRow("取件地址",p.location_addr,p.location_addr)
                if (archive!=null && p.pickup_code.isNotBlank()) InfoRow("取件码",p.pickup_code,p.pickup_code)
                if (account != null && h.failure(p.account_client_id) != null) Label("旧数据 · ${friendly(account.last_sync_at)}",12,T.goldDarkText)
                if (archive==null) TextButton({
                    nav.input("纠正包裹尾号",p.phone_tail,"只纠正这一件。可填 4 位尾号或 11 位手机号，完整号不入库") { text ->
                        nav.model.edit { correct(id,text) }
                    }
                }) { Label("尾号有误？手动纠正",12,Muted) }
                val original = h.local["original/$id"]
                if (archive==null && original != null && h.local["correct/$id"] != null) {
                    TextButton({ nav.model.save { correct(id,original) } }) { Label("恢复面单尾号 $original",12,Blue) }
                }
            }
            Panel {
                Label("物流轨迹",15,Ink,true)
                Gap(10)
                val traces = buildList {
                    if (archive!=null) add("${friendly(archive.picked_at)}  已取件")
                    addAll(timeline)
                    if (manual && isEmpty()) add("手动添加的单号，不自动查询物流。")
                    if (isEmpty()) add("官方页面尚未提供更多轨迹。")
                }
                for ((i,trace) in traces.withIndex()) Row(Modifier.fillMaxWidth().padding(vertical=6.dp)) {
                    Box(Modifier.padding(top=5.dp).size(9.dp).clip(CardShape).background(if(i==0) Blue else T.neutralBorderBlue))
                    Gap(10)
                    Label(trace,13,if(i==0) Ink else Muted,i==0)
                }
            }
            if (manual) {
                if (archive==null) Action("编辑手动单号", secondary=true) { nav.targetId=id; nav.sheet="manual" }
                Action(if(deleting) "再次点击确认删除" else "删除此单号",Modifier.testTag("delete-manual"),secondary=true,danger=true,icon=R.drawable.trash) {
                    if (!deleting) deleting=true else nav.model.launch {
                        nav.model.edit { deleteManual(id) }
                        nav.back(); nav.model.toast("单号已删除")
                    }
                }
            } else Action("打开$name",secondary=true,icon=R.drawable.link) { nav.official(p) }
        }
        Box(Modifier.background(White).padding(16.dp)) {
            if (archive==null) Action("我已取件",Modifier.testTag("pick"),icon=R.drawable.check_circle) {
                nav.model.launch {
                    nav.model.edit { pick(id) }
                    nav.tab="picked"; nav.model.toast("已归档，可在详情中撤回")
                }
            } else Action("撤回到待取件",Modifier.testTag("undo"),secondary=true) {
                nav.model.launch { nav.model.edit { undo(id) }; nav.tab="pending"; nav.model.toast("已恢复至待取件") }
            }
        }
    }
}
