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
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.core.net.toUri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.*
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.expresshub.app.auth.Connection

class Navigation(val model: HubModel, val context: Context) {
    var root by mutableIntStateOf(0)
    var tab by mutableStateOf("pending")
    var filter by mutableStateOf(Filter())
    var page by mutableStateOf("")
    var sheet by mutableStateOf("")
    var detailId by mutableStateOf("")
    var group by mutableStateOf<Section?>(null)
    var channel by mutableStateOf("")
    var accountId by mutableStateOf("")
    var browseOrders by mutableStateOf(false)
    var targetId by mutableStateOf("")
    var choice by mutableStateOf<Decision?>(null)
    var prompt by mutableStateOf<Prompt?>(null)
    var previousPage by mutableStateOf("")
    fun jump(index: Int) { sheet = ""; page = ""; root = index }
    fun back() {
        if (sheet.isNotBlank()) sheet = "" else {
            page = previousPage
            previousPage = ""
        }
    }
    fun open(p: Parcel) { sheet = ""; detailId = p.client_pkg_id; page = "detail" }
    fun login(c: String, id: String = "", browse: Boolean = false) {
        if (c !in bindableChannels) return
        sheet = ""; channel = c; accountId = id; browseOrders = browse; previousPage = page; page = "login"
    }
    fun copy(text: String, what: String) {
        if (text.isBlank()) return
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(ClipData.newPlainText(what,text))
        model.toast("已复制$what")
    }
    fun ask(title: String, body: String, ok: String = "确定", danger: Boolean = false, action: () -> Unit) {
        choice = Decision(title, body, ok, danger, action)
    }
    fun input(title: String, value: String, hint: String, save: suspend (String) -> Unit) {
        prompt = Prompt(title, value, hint, save)
    }
    fun official(p: Parcel) {
        val site = model.app.channelClient.sites[p.channel] ?: return
        ask("打开${channels[p.channel]}确认", "将离开快递聚合助手，前往官方应用核对物流和取件码。未安装时会打开官方网页。", "打开官方应用") {
            val intent = context.packageManager.getLaunchIntentForPackage(site.pkg)
                ?: Intent(Intent.ACTION_VIEW, site.orders.toUri())
            runCatching { context.startActivity(intent) }.onFailure { model.toast("请先安装官方应用或浏览器") }
        }
    }
    fun code(p: Parcel) = input(if (p.pickup_code.isEmpty()) "手动填写取件码" else "修改取件码", p.pickup_code,
        "取件码限 1 至 20 字，保存后归入待取件") { v ->
        model.edit { changeCode(p.client_pkg_id, v) }; tab = "pending"; model.toast("取件码已保存")
    }
    fun share(p: Parcel) {
        val intent = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, Rules.share(p))
        context.startActivity(Intent.createChooser(intent, "分享包裹信息"))
    }
}
data class Decision(val title: String, val body: String, val ok: String, val danger: Boolean, val action: () -> Unit)
data class Prompt(val title: String, val value: String, val hint: String, val save: suspend (String) -> Unit)
val LocalNav = staticCompositionLocalOf<Navigation> { error("缺少导航") }
val LocalData = compositionLocalOf { Hub() }
val LocalConn = compositionLocalOf { Connection() }
val White = Color.White
val Background = T.neutralBgPage
val Ink = T.neutralTextPrimary
val Blue = T.brandPrimary
val Muted = T.neutralTextTertiary
val Green = T.semanticSuccessText
val Red = T.semanticDangerText
val CardShape = RoundedCornerShape(T.radiusLg.dp)

@Composable fun ExpressRoot(model: HubModel, open: String?) {
    val hub by model.hub.collectAsStateWithLifecycle()
    val conn by model.connection.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val nav = remember(context,conn.scope) { Navigation(model,context) }
    val main = nav.page.isEmpty()
    val currentPage = nav.page
    SideEffect { (context as? Activity)?.let {
        WindowCompat.getInsetsController(it.window, it.window.decorView).isAppearanceLightStatusBars = !main
    } }
    BackHandler(!main || nav.root != 0) { if (!main) nav.back() else nav.jump(0) }
    LaunchedEffect(open) {
        if (open?.startsWith("account/") == true) nav.jump(1)
        else if (open != null) { nav.detailId = open; nav.page = "detail" }
    }
    MaterialTheme(colorScheme = lightColorScheme(primary = Blue, background = Background, surface = White, onSurface = Ink,
        onBackground = Ink, error = Red, outline = T.neutralBorderLight, secondary = T.navyMid)) {
        CompositionLocalProvider(LocalNav provides nav, LocalData provides hub, LocalConn provides conn) {
            Box(Modifier.fillMaxSize().background(Background)) {
                when (currentPage) {
                    "detail" -> DetailPage()
                    "login" -> LoginPage()
                    "phones" -> PhonesPage()
                    "sync" -> ConnectionPage()
                    "refresh" -> RefreshSettings()
                    "grouping" -> GroupSettings()
                    else -> Column(Modifier.fillMaxSize()) {
                        Box(Modifier.weight(1f)) {
                            when (nav.root) { 0 -> Home(); 1 -> ChannelList(); else -> Mine() }
                        }
                        Tabs()
                    }
                }
                when (nav.sheet) {
                    "menu" -> Menu()
                    "manual", "screenshot" -> ManualSheet()
                    "filter" -> FilterSheet()
                    "group" -> GroupSheet()
                    "codes" -> CodesSheet()
                }
                nav.choice?.let { c ->
                    AlertDialog(onDismissRequest = { nav.choice = null }, containerColor = White, shape = CardShape,
                        title = { Label(c.title,18,bold=true) }, text = { Label(c.body,14,T.neutralTextSecondary) },
                        confirmButton = { TextButton({ nav.choice = null; c.action() }) { Label(c.ok,14,if(c.danger) Red else Blue,true) } },
                        dismissButton = { TextButton({ nav.choice = null }) { Label("取消",14,Muted) } })
                }
                nav.prompt?.let { p ->
                    var text by remember(p) { mutableStateOf(p.value) }
                    var error by remember(p) { mutableStateOf("") }
                    var busy by remember(p) { mutableStateOf(false) }
                    AlertDialog(onDismissRequest = { nav.prompt = null }, containerColor = White, shape = CardShape,
                        title = { Label(p.title,18,bold = true) },
                        text = { Column { Label(p.hint); Gap(10); Field(text, { text = it; error = "" }, p.title, tag = "prompt")
                            if (error.isNotEmpty()) Label(error,12,Red) } },
                        confirmButton = { TextButton(enabled = !busy, onClick = {
                            busy = true
                            model.launch { try { p.save(text); nav.prompt = null }
                            catch (e: Exception) { error = e.explanation() } finally { busy = false } }
                        }) { Label("保存",14,Blue,true) } },
                        dismissButton = { TextButton({ nav.prompt = null }) { Label("取消",14,Muted) } })
                }
            }
        }
    }
}

@Composable fun Label(text: String, size: Int = 13, color: Color = Ink, bold: Boolean = false,
    modifier: Modifier = Modifier, lines: Int = Int.MAX_VALUE) {
    Text(text, modifier, color = color, fontSize = size.sp, lineHeight = (size*1.38f).sp,
        fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal, maxLines = lines, overflow = TextOverflow.Ellipsis)
}

@Composable fun Gap(value: Int = 8) = Spacer(Modifier.size(value.dp))
@Composable fun Picture(id: Int, size: Int = 20, name: String? = null, tint: Color? = null) {
    val paint = painterResource(id)
    if (tint == null) Image(paint, name, Modifier.size(size.dp))
    else Icon(paint, name, Modifier.size(size.dp), tint)
}
fun logo(channel: String, big: Boolean = false) = when(channel) {
    "jd" -> if (big) R.drawable.channel_jd_large else R.drawable.channel_jd
    "taobao" -> if (big) R.drawable.channel_taobao_large else R.drawable.channel_taobao
    "pdd" -> if (big) R.drawable.channel_pdd_large else R.drawable.channel_pdd
    "1688" -> if (big) R.drawable.channel_1688_large else R.drawable.channel_1688
    "douyin" -> if (big) R.drawable.channel_douyin_large else R.drawable.channel_douyin
    else -> if (big) R.drawable.channel_manual_large else R.drawable.channel_manual
}
@Composable fun Panel(modifier: Modifier = Modifier, space: Int = 14, bg: Color = White,
    content: @Composable ColumnScope.() -> Unit) {
    Column(modifier.fillMaxWidth().shadow(2.dp, CardShape, ambientColor = T.navyBase.copy(alpha = .09f),
        spotColor = T.navyBase.copy(alpha = .09f)).clip(CardShape).background(bg).padding(space.dp), content = content)
}
@Composable fun Chip(text: String, color: Color = Blue, bg: Color = T.brandPrimaryBgSoft, size: Int = 11,
    icon: Int? = null, modifier: Modifier = Modifier, action: (() -> Unit)? = null) {
    Row(modifier.clip(RoundedCornerShape(8.dp)).background(bg).then(
        if (action != null) Modifier.clickable(onClick = action) else Modifier).padding(horizontal = 8.dp, vertical = if (action != null) 8.dp else 4.dp),
        verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) { Picture(icon,size+2, tint = color); Gap(4) }
        Label(text,size,color,true,lines=1)
    }
}
@Composable fun Action(text: String, modifier: Modifier = Modifier, secondary: Boolean = false,
    danger: Boolean = false, icon: Int? = null, compact: Boolean = false, enabled: Boolean = true, run: () -> Unit) {
    val bg = when { !enabled -> T.neutralBorderLight; secondary -> T.neutralBgFill; danger -> Red; else -> Blue }
    val fg = when { !enabled -> Muted; secondary && danger -> Red; secondary -> T.neutralTextSecondary; else -> White }
    val shape = RoundedCornerShape(if (compact) 10.dp else 13.dp)
    Row(modifier.then(if (compact) Modifier else Modifier.fillMaxWidth()).heightIn(min = if (compact) 36.dp else 48.dp)
        .shadow(if (secondary) 0.dp else 3.dp,shape,spotColor = Blue).clip(shape).background(bg)
        .clickable(enabled=enabled, onClick = run).padding(horizontal = if (compact) 9.dp else 14.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) { Picture(icon,if (compact) 14 else 17,tint = fg); Gap(5) }
        Label(text,if (compact) 12 else 15,fg,true,lines=2)
    }
}
@Composable fun Hint(text: String, icon: Int = R.drawable.shield, color: Color = T.brandPrimaryActive, bg: Color = T.brandPrimaryBg) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(13.dp)).background(bg).padding(12.dp),verticalAlignment = Alignment.CenterVertically) {
        Picture(icon,16,tint=color); Gap(7); Label(text,12,color)
    }
}
@Composable fun Field(value: String, change: (String) -> Unit, hint: String, modifier: Modifier = Modifier,
    secret: Boolean = false, number: Boolean = false, tag: String = hint) {
    OutlinedTextField(value, change, modifier.fillMaxWidth().testTag(tag), singleLine = true, shape=RoundedCornerShape(11.dp),
        placeholder = { Label(hint,13,T.neutralTextPlaceholder) },
        textStyle = LocalTextStyle.current.copy(fontSize = 15.sp, fontWeight = FontWeight.SemiBold),
        keyboardOptions = KeyboardOptions(keyboardType = if (secret) KeyboardType.Password else if (number) KeyboardType.Number else KeyboardType.Text),
        visualTransformation = if (secret) PasswordVisualTransformation() else VisualTransformation.None,
        colors = OutlinedTextFieldDefaults.colors(unfocusedContainerColor = White,focusedContainerColor = White,
            unfocusedBorderColor = T.neutralBorderBlue, focusedBorderColor = Blue))
}
@Composable fun TitleBar(title: String, trailing: String = "", onTrailing: () -> Unit = {}) {
    val nav = LocalNav.current
    Box(Modifier.fillMaxWidth().background(White).statusBarsPadding().height(54.dp)) {
        TextButton({ nav.back() },Modifier.align(Alignment.CenterStart)) { Label("‹ 返回",15,Blue) }
        Label(title,17, Ink,true,Modifier.align(Alignment.Center),1)
        if (trailing.isNotBlank()) TextButton(onTrailing,Modifier.align(Alignment.CenterEnd)) { Label(trailing,14,Blue) }
    }
}
@Composable fun Screen(title: String, footer: (@Composable () -> Unit)? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize().navigationBarsPadding().imePadding()) {
        TitleBar(title)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement=Arrangement.spacedBy(12.dp), content=content)
        if (footer != null) Box(Modifier.padding(16.dp)) { footer() }
    }
}
@OptIn(ExperimentalMaterial3Api::class)
@Composable fun Sheet(title: String, subtitle: String = "", footer: (@Composable ColumnScope.() -> Unit)? = null,
                      content: @Composable ColumnScope.() -> Unit) {
    val nav = LocalNav.current
    ModalBottomSheet({ nav.sheet = "" }, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Background, scrimColor = T.neutralMask, shape = RoundedCornerShape(topStart=24.dp,topEnd=24.dp)) {
        Column(Modifier.fillMaxWidth().imePadding()) {
            Column(Modifier.fillMaxWidth().weight(1f, fill=false).verticalScroll(rememberScrollState()).padding(start=18.dp,end=18.dp,bottom=if (footer == null) 20.dp else 10.dp),
                verticalArrangement = Arrangement.spacedBy(11.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Label(title,18,Ink,true,Modifier.weight(1f))
                    if (nav.sheet != "menu") Box(Modifier.clip(CardShape).clickable { nav.sheet="" }.padding(5.dp)) {
                        Picture(R.drawable.close,18,"关闭",Muted) }
                }
                if (subtitle.isNotBlank()) Label(subtitle,12,Muted)
                content()
            }
            if (footer != null) Column(Modifier.fillMaxWidth().padding(start=18.dp,end=18.dp,top=6.dp,bottom=14.dp),
                verticalArrangement=Arrangement.spacedBy(6.dp), content=footer)
        }
    }
}

@Composable fun Tabs() {
    val nav = LocalNav.current
    val normal = listOf(R.drawable.tab_express_normal,R.drawable.tab_channel_normal,R.drawable.tab_mine_normal)
    val selected = listOf(R.drawable.tab_express_active,R.drawable.tab_channel_active,R.drawable.tab_mine_active)
    Row(Modifier.fillMaxWidth().background(White).navigationBarsPadding()) {
        listOf("快递","渠道","我的").forEachIndexed { index, name ->
            val active = nav.root == index
            Column(Modifier.weight(1f).testTag("tab-$index").clickable { nav.jump(index) }.padding(vertical=9.dp),
                horizontalAlignment=Alignment.CenterHorizontally) {
                Picture(if (active) selected[index] else normal[index],23)
                Gap(3)
                Label(name,11,if (active) Blue else Muted,active)
            }
        }
    }
}
@Composable fun Header(mine: Boolean = false, subtitle: String, inner: @Composable () -> Unit) {
    val nav = LocalNav.current
    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(bottomStart=24.dp,bottomEnd=24.dp)).background(T.navyBase)) {
        Image(painterResource(R.drawable.bg_finance_header),null,Modifier.matchParentSize(), contentScale = ContentScale.Crop)
        Column(Modifier.statusBarsPadding().padding(horizontal=17.dp).padding(top=13.dp,bottom=18.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f)) {
                    Label(if (mine) "我的" else "快递聚合",T.typeTitleLargeSize,White,true)
                    Gap(3)
                    Label(subtitle,11,White.copy(alpha=.82f),lines=2)
                }
                if (!mine) Row(Modifier.clip(CardShape).background(White.copy(alpha=.12f)).border(1.dp,White.copy(alpha=.27f),CardShape)
                    .testTag("menu").clickable { nav.sheet="menu" }.padding(horizontal=14.dp,vertical=9.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Picture(R.drawable.menu,15,tint = T.goldLight); Gap(5); Label("菜单",13,White,true)
                }
            }
            Gap(14)
            Box(Modifier.fillMaxWidth().clip(CardShape).background(White.copy(alpha=.11f))
                .border(1.dp,White.copy(alpha=.16f),CardShape).padding(vertical=11.dp)) { inner() }
        }
    }
}
@Composable fun Overview(subtitle: String) {
    val h = LocalData.current
    val nav = LocalNav.current
    val items = remember(h) { h.visible() }
    val accounts = h.activeAccounts
    val good = accounts.count { h.failure(it.client_account_id) == null && it.status == "bound" }
    Header(subtitle=subtitle) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            listOf("待取件","在途包裹","绑定后已取","正常账号").forEachIndexed { i, name ->
                if (i != 0) Box(Modifier.size(1.dp,33.dp).background(White.copy(alpha=.16f)))
                Column(Modifier.weight(1f).clickable {
                    if (i == 3) nav.jump(1) else { nav.tab = categories.keys.elementAt(i); nav.jump(0) }
                },horizontalAlignment = Alignment.CenterHorizontally) {
                    val number = if (i == 3) "$good/${accounts.size}" else items.count { it.status_category == categories.keys.elementAt(i) }.toString()
                    Label(number,20,if(i==0) T.goldLight else White,true)
                    Label(name,11,White.copy(alpha=.86f))
                }
            }
        }
    }
}
