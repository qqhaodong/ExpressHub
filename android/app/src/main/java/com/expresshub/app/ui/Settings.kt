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

import android.Manifest
import android.app.NotificationManager
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.expresshub.app.auth.*
import kotlinx.coroutines.*

@Composable fun SettingRow(icon: Int, title: String, text: String, color: Color = Blue, tap: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick=tap).padding(horizontal=14.dp,vertical=13.dp),
        verticalAlignment=Alignment.CenterVertically) {
        Box(Modifier.size(34.dp).clip(RoundedCornerShape(11.dp)).background(color.copy(alpha=.09f)),contentAlignment=Alignment.Center) {
            Picture(icon,17,tint=color)
        }
        Gap(10)
        Label(title,14,Ink,true,Modifier.weight(1f))
        Label(text,12,Muted,modifier=Modifier.widthIn(max=134.dp),lines=2)
        Picture(R.drawable.chevron_right,15,tint=Muted)
    }
}
@Composable fun Toggle(key: String, title: String, default: Boolean=true) {
    val nav=LocalNav.current
    val h=LocalData.current
    val launcher=rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        nav.model.prefer(key,granted.toString())
        if(!granted) nav.model.toast("通知权限未开启，请在系统设置中允许")
    }
    Row(Modifier.fillMaxWidth().padding(horizontal=14.dp,vertical=2.dp), verticalAlignment = Alignment.CenterVertically) {
        Label(title,14,Ink,true,Modifier.weight(1f))
        Switch(h.on(key,default),{ checked ->
            if(checked && key.startsWith("notify_") && Build.VERSION.SDK_INT>=33) launcher.launch(Manifest.permission.POST_NOTIFICATIONS)
            else nav.model.prefer(key,checked.toString())
        }, colors=SwitchDefaults.colors(checkedTrackColor=Green,checkedThumbColor=White))
    }
}

@Composable fun Mine() {
    val nav=LocalNav.current
    val h=LocalData.current
    val vm=nav.model
    val status by vm.syncStatus.collectAsStateWithLifecycle()
    val c=LocalConn.current
    Column(Modifier.fillMaxSize()) {
        Header(true,"数据安全与同步中心") {
            Row(Modifier.fillMaxWidth().clickable { nav.page="sync" }.padding(horizontal=13.dp, vertical=3.dp),
                verticalAlignment=Alignment.CenterVertically) {
                Picture(R.drawable.shield,23,tint=T.goldChampagne)
                Gap(10)
                Column(Modifier.weight(1f)) {
                    Label(when {
                        c.base.isEmpty() -> "记录保存在本机"
                        status.startsWith("同步失败") -> "同步需要处理"
                        h.queued>0 -> "${h.queued} 条变更待同步"
                        h.local["lastSync"]!=null -> "记录已同步至远端数据库"
                        else -> "设置数据同步"
                    },14,White,true)
                    Gap(3)
                    Label("登录凭证和截图仅在本机处理",11,White.copy(alpha=.8f))
                }
                Picture(R.drawable.chevron_right,17,tint=White)
            }
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(14.dp),verticalArrangement=Arrangement.spacedBy(12.dp)) {
            if(status.startsWith("同步失败")) Hint(status,R.drawable.alert,T.goldDarkText,T.semanticWarningBg)
            Panel(space=0) {
                SettingRow(R.drawable.people,"手机号尾号与备注","自动识别 ${h.phones.size} 个") { nav.page="phones" }
                HorizontalDivider(color=Background)
                SettingRow(R.drawable.sliders,"分组上下级偏好",groupModes[h.mode(nav.tab)].orEmpty(),T.semanticPendingDot) { nav.page="grouping" }
                HorizontalDivider(color=Background)
                SettingRow(R.drawable.refresh,"后台刷新与本地通知","",Green) { nav.page="refresh" }
                HorizontalDivider(color=Background)
                SettingRow(R.drawable.shield,"数据同步与换机恢复",if(h.local["lastSync"]!=null) friendly(h.local["lastSync"]) else "配置连接") { nav.page="sync" }
            }
            Panel(space=0) {
                Toggle("auto_refresh_on_open","打开 App 立即自动刷新")
                Toggle("notify_on_pending","新到取件本地通知提醒")
                Toggle("allow_pull_refresh","允许下拉刷新")
            }
            Panel {
                Label("已取件保留时间",14,Ink,true)
                Gap(10)
                Row(horizontalArrangement=Arrangement.spacedBy(7.dp)) {
                    for(days in listOf("30","90","180")) Choice("$days 天",h.pref("keep_days","90")==days,Modifier.weight(1f)) {
                        if(days.toInt()<h.pref("keep_days","90").toInt()) nav.ask("缩短保留时间","超过 $days 天的取件记录将清理，待取件和在途单号不受影响。","确认",true) {
                            vm.prefer("keep_days",days)
                        } else vm.prefer("keep_days",days)
                    }
                }
            }
            Action("清空已取件记录（仅归档）",secondary=true,danger=true,icon=R.drawable.trash) {
                nav.ask("清空已取件记录","将清空本同步空间的已取件历史，其他设备将在同步后生效。待取件和在途不受影响。","确认清空",true) {
                    vm.save("已清空归档") { clearArchive() }
                }
            }
            Label("快递聚合助手 1.0.0 · 所有购物渠道由本机访问",11,Muted)
        }
    }
}
@Composable fun PhonesPage() {
    val nav=LocalNav.current
    val h=LocalData.current
    var show by remember { mutableStateOf(false) }
    Screen("尾号与备注（自动汇总）") {
        Hint("包裹尾号自动识别。备注会同步显示在首页分组，隐藏尾号不会删除包裹。",R.drawable.check_circle,Green,T.semanticPickedBg)
        val sorted=h.phones.values.sortedWith(compareBy({ it.hidden },{ it.phone_tail }))
        if(sorted.isEmpty()) Label("尚未识别到手机号尾号。添加或同步包裹后会出现在这里。",13,Muted)
        for (profile in sorted.filter { it.hidden==0 || show }) {
            val tail=profile.phone_tail
            val count=h.visible().count { it.phone_tail==tail }
            Panel {
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Column(Modifier.clip(CardShape).background(T.brandPrimaryBgSoft).padding(horizontal=10.dp,vertical=7.dp),
                        horizontalAlignment=Alignment.CenterHorizontally) {
                        Label("后四位",10,Blue); Label(tail,20,T.brandPrimaryDeep,true)
                    }
                    Gap(10)
                    Column(Modifier.weight(1f)) {
                        Label(profile.remark.ifEmpty { "未备注" },15,Ink,true)
                        Label(listOfNotNull(h.local["mask/$tail"],"关联 $count 件").joinToString(" · "),12,Muted)
                    }
                    Chip("改备注") {
                        nav.input("尾号 $tail 的备注",profile.remark,"最多 32 个字，保存后联动分组标题") { name ->
                            val remark=validated(name,32,"备注").also { require(it.isNotBlank()) { "备注不能为空" } }
                            nav.model.edit { save(profile.copy(remark=remark,source="manual",updated_at=now())) }
                        }
                    }
                }
                Gap(8)
                Row(verticalAlignment=Alignment.CenterVertically) {
                    Label(if(profile.source=="auto") "自动识别" else "手动输入",12,Green,modifier=Modifier.weight(1f))
                    Chip(if(profile.hidden==0) "隐藏此尾号" else "恢复显示",Muted,T.neutralBgFill) {
                        nav.model.save { save(profile.copy(hidden=1-profile.hidden,source="manual",updated_at=now())) }
                    }
                }
            }
        }
        if(sorted.any { it.hidden==1 }) Action(if(show) "收起已隐藏尾号" else "查看已隐藏尾号",secondary=true) { show=!show }
        Label("如果识别有误，可以在对应包裹详情中单独纠正尾号。",12,Muted)
    }
}
@Composable fun GroupSettings() {
    val nav=LocalNav.current
    val h=LocalData.current
    Screen("分组上下级偏好") {
        for ((tag,label) in mapOf("" to "全局默认") + categories) {
            val key=if (tag.isBlank()) "group_rule" else "group_rule_$tag"
            val choices=if (tag.isBlank()) groupModes else mapOf("inherit" to "跟随全局")+groupModes
            Panel {
                Label(label,15,Ink,true); Gap(10)
                Options(choices,setOf(h.pref(key,choices.keys.first()))) { nav.model.prefer(key,it) }
            }
        }
        Hint("手动添加的单号固定放在对应分类的顶部，不与购物渠道合并。")
    }
}
@Composable fun RefreshSettings() {
    val nav=LocalNav.current
    val allowed=nav.context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()
    Screen("后台刷新与本地通知") {
        Panel(space=0) {
            Toggle("bg_refresh_enabled","后台定期刷新",false)
            Toggle("wifi_only","仅 Wi-Fi 自动刷新",false)
            Toggle("auto_refresh_on_open","打开时自动刷新")
            Toggle("allow_pull_refresh","允许下拉刷新")
        }
        Hint("后台任务约每 30 分钟申请执行，实际时间由系统安排。需要网页验证的渠道请在前台刷新。")
        Panel(space=0) {
            Toggle("notify_on_pending","新到站提醒")
            Toggle("notify_on_expired","账号失效提醒")
            Toggle("notify_on_code","取件码更新提醒",false)
            Toggle("notify_on_fee","轨迹出现收费提示",false)
            SettingRow(R.drawable.bell,"系统通知权限",if (allowed) "已允许" else "去开启") {
                nav.context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE,nav.context.packageName))
            }
        }
        Label("仅使用本机通知，不会上传登录凭据。",12,Muted)
    }
}
@Composable fun ConnectionPage() {
    val nav=LocalNav.current
    val c=LocalConn.current
    val vm=nav.model
    val sync by vm.syncStatus.collectAsStateWithLifecycle()
    var url by remember { mutableStateOf(c.base) }
    var owner by remember { mutableStateOf(c.owner) }
    var key by remember { mutableStateOf("") }
    var status by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    val scope=rememberCoroutineScope()
    fun go(mode: String) {
        fun act() {
            scope.launch {
                busy=true
                status=if(mode=="test") "正在检查数据库和鉴权…" else "正在保存…"
                try {
                    val next=Connection.parse(url,owner)
                    vm.test(next,key.trim())
                    if(mode=="test") {
                        status="连接成功 · 数据库与鉴权正常"
                    } else {
                        val secret=key
                        key=""
                        vm.configure(next,secret,mode=="restore")
                        status=if(mode=="restore") vm.syncStatus.value else "已保存"
                    }
                } catch(e: Exception) { status=e.explanation() }
                finally { busy=false }
            }
        }
        act()
    }
    Screen("数据同步与换机恢复") {
        Hint("请输入自己的 HTTPS 服务地址。仅本机空间与各服务器、同步键的记录相互独立，切换不会上传旧空间数据。换机需重新登录购物账号。")
        Panel {
            Label("API 地址",14,Ink,true); Gap(7)
            Field(url,{url=it;key=""},"https://…/api/v1",tag="base-url")
            Gap(13); Label("API 密钥",14,Ink,true); Gap(7)
            Field(key,{key=it},"留空沿用该地址已保存的密钥",secret=true,tag="api-key")
            Gap(13); Label("同步键",14,Ink,true); Gap(7)
            Field(owner,{owner=it},"default",tag="owner-key")
            Gap(9)
            Label("密钥使用本机 Keystore 加密。更换地址需重新录入。",12,Muted)
        }
        if(sync.isNotBlank()) Label(sync,13,Muted)
        if(status.isNotBlank()) Label(status,14,if(status.contains("成功")) Green else T.goldDarkText,true)
        Row(horizontalArrangement=Arrangement.spacedBy(10.dp)) {
            Action("测试连接",Modifier.weight(1f),secondary=true,enabled=!busy) { go("test") }
            Action("保存并同步",Modifier.weight(1f),enabled=!busy) { go("save") }
        }
        Action("换机恢复 · 全量拉取",secondary=true,icon=R.drawable.refresh,enabled=!busy) { go("restore") }
        if (c.base.isNotEmpty()) Action("返回仅本机空间",secondary=true,enabled=!busy) {
            vm.launch { vm.configure(Connection(),"",false); nav.jump(2) }
        }
        if (c.base.isNotEmpty()) Action("移除本机 API 密钥",secondary=true,danger=true,enabled=!busy) {
            nav.ask("移除该地址的密钥","移除后停止该地址的记录同步，保留本地包裹。","移除",true) {
                vm.launch {
                    withContext(Dispatchers.IO) { vm.app.vault.configure(c,"") }
                    key=""; status="已移除本机密钥"; vm.syncStatus.value="仅保存在本机"
                }
            }
        }
    }
}
