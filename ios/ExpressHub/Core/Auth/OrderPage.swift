import Foundation
import WebKit
import Observation

@MainActor @Observable
final class OrderPage: NSObject, WKNavigationDelegate {
    let site: Site
    let view: WKWebView
    var host = ""
    var status = "准备独立会话…"
    var loading = false
    var verifiedNavigation = false
    var loadError: Problem?
    private(set) var failedOrigin = ""
    private let store: WKWebsiteDataStore
    private let ownsStore: Bool
    private var automatic = false
    // Fit the viewport itself. Fixed-size sign-in dialogs in cross-origin
    // frames are clipped if only the outer page's CSS zoom changes.
    private(set) var viewportScale: CGFloat = 1
    private(set) var autoFit = true
    private var fitTask: Task<Void,Never>?
    var zoomText: String { String(Int((viewportScale*100).rounded()))+"%" }

    func zoom(by delta: CGFloat) {
        fitTask?.cancel()
        autoFit = false
        viewportScale = min(1,max(0.30,((viewportScale+delta)*100).rounded()/100))
    }
    func fitWindow(reset: Bool = true) {
        guard !automatic, !closed else { return }
        fitTask?.cancel()
        autoFit = true
        if reset { viewportScale = 1 }
        fitTask = Task { [weak self] in
            for delay in [125,360,700,1300,2200] {
                do { try await Task.sleep(for:.milliseconds(delay)) } catch { return }
                guard let self, self.autoFit, !self.closed, !self.automatic, self.verifiedNavigation, !self.loading,
                      self.view.window != nil, self.site.allows(self.view.url) else { return }
                await self.measureViewport()
            }
        }
    }
    static func fitScale(current: CGFloat, available: CGSize, required: CGSize) -> CGFloat {
        guard available.width > 0, available.height > 0, required.width > 0, required.height > 0 else { return current }
        let ratio = min(1, available.width / required.width, available.height / required.height)
        if ratio >= 0.985 { return current }
        return min(1,max(0.30,(current*ratio*98).rounded(.down)/100))
    }
    private func measureViewport() async {
        // Geometry only. Never read frame documents, form values or card data.
        let js = #"""
        (function(){
          if(!document.body || !innerWidth || !innerHeight) return '';
          const w=innerWidth, h=innerHeight;
          let width=w, height=h;
          let left=0,right=0,above=0,below=0,frames=0;
          for(const e of Array.from(document.querySelectorAll('iframe, [role=dialog]')).slice(0,20)){
            const r=e.getBoundingClientRect(), s=getComputedStyle(e);
            if (r.width<140 || r.height<120 || r.width>2200 || r.height>1800 ||
                s.display==='none'||s.visibility==='hidden'||s.opacity==='0') continue;
            if (e.tagName==='IFRAME' && !/login|signin|passport|auth/i.test(e.src) && s.position!=='fixed') continue;
            frames++;
            width=Math.max(width,r.width+16);
            height=Math.max(height,r.height+16);
            left=Math.max(left,-r.left);right=Math.max(right,r.right-w);
            above=Math.max(above,-r.top);below=Math.max(below,r.bottom-h);
          }
          if(frames) {
            width=Math.max(width,w+left+right);
            height=Math.max(height,h+above+below);
          }
          return [w,h,width,height,frames,left,right,above,below].map(v=>Math.min(9999,Math.ceil(v))).join(':');
        })()
        """#
        guard let result = try? await view.evaluateJavaScript(js,in:nil,contentWorld:.defaultClient) as? String,
              !Task.isCancelled,autoFit,!closed,!loading, result.has("^[0-9:]{8,56}$") else { return }
        let sizes = result.split(separator:":").compactMap { Int($0) }.map { CGFloat($0) }
        guard sizes.count == 9, sizes[0]>0, sizes[1]>0 else { return }
        #if DEBUG
        if PairedRun.channel != nil { ReadProgress.event("viewport",String(Int(viewportScale*100))+":"+result) }
        #endif
        let suggested = Self.fitScale(current:viewportScale,available:CGSize(width:sizes[0],height:sizes[1]),
                                      required:CGSize(width:sizes[2],height:sizes[3]))
        if suggested != viewportScale { viewportScale = suggested }
    }
    private var capturingDetail = false
    private var selectedRequest: URLRequest?
    private var visibleCheck: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    private var closed = false
    private struct Snapshot: Decodable {
        let verified: Bool
        let rows: [Shipment]
        let maskedNick: String
        let boundTail: String
    }

    init(_ site: Site, shared: WKWebsiteDataStore? = nil) {
        self.site = site
        let configuration = WKWebViewConfiguration()
        ownsStore = shared == nil
        store = shared ?? .nonPersistent()
        configuration.websiteDataStore = store
        configuration.ignoresViewportScaleLimits = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        view = WKWebView(frame:CGRect(x:0,y:0,width:390,height:844),configuration:configuration)
        super.init()
        view.navigationDelegate = self
        view.allowsBackForwardNavigationGestures = true
    }
    func close() {
        closed = true
        fitTask?.cancel()
        visibleCheck?.cancel()
        deadline?.cancel()
        view.stopLoading()
        view.navigationDelegate = nil
        if ownsStore { store.removeData(ofTypes:WKWebsiteDataStore.allWebsiteDataTypes(),modifiedSince:.distantPast) {} }
    }
    func setup(_ session: LoginSession) async {
        for item in session.cookies where site.readable(URL(string:"https://"+item.host)) {
            if let cookie = item.restored { await store.httpCookieStore.setCookie(cookie) }
        }
    }
    func load(_ raw: String) {
        guard let url = URL(string:raw),site.allows(url) else {
            status = "请使用本渠道官方入口"
            return
        }
        loading = true
        verifiedNavigation = false
        loadError = nil
        status = "正在连接官方网页…"
        host = url.host ?? ""
        view.load(URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:30))
    }
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.targetFrame?.isMainFrame == false {
            return url.scheme == "https" || url.absoluteString == "about:blank" ? .allow : .cancel
        }
        if capturingDetail {
            if selectedRequest == nil && action.request.httpMethod == "GET" && site.logisticsDetail(url) {
                selectedRequest = action.request
            } else { ReadProgress.event("rejected",site.readable(url) ? "notdetail" : "external") }
            return .cancel
        }
        if !automatic && action.targetFrame == nil && site.allows(url) && action.request.httpMethod == "GET",
           ["login.taobao.com","login.m.taobao.com"].contains(url.host ?? "") {
            webView.load(action.request)
            return .cancel
        }
        if automatic && url.path.has("(?i)payment|cashier|delete|remove|cancel|submit|modify|refund|logout|checkout|confirmreceipt") { return .cancel }
        guard site.allows(url) else {
            if action.targetFrame?.isMainFrame == true, url.scheme == "https" {
                status = "已阻止跳转到非本渠道页面"
                loading = false
            }
            return .cancel
        }
        host = url.host ?? ""
        return .allow
    }
    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        status = "正在打开官方网页…"
        verifiedNavigation = false
        loading = true
        loadError = nil
        visibleCheck?.cancel()
        deadline?.cancel()
        deadline = Task { [weak self] in
            do { try await Task.sleep(for:.seconds(25)) } catch { return }
            guard let self, self.loading, !self.closed else { return }
            self.view.stopLoading()
            self.fail(URLError(.timedOut))
        }
    }
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        visibleCheck?.cancel()
        visibleCheck = Task { [weak self] in
            for _ in 0..<60 {
                do { try await Task.sleep(for:.milliseconds(350)) } catch { break }
                guard let self, !self.closed, self.loading, let url = self.view.url,
                      self.site.allows(url), self.loadError == nil else { return }
                let ready = try? await self.view.evaluateJavaScript(
                    "document.readyState !== 'loading' && !!document.body && document.body.childElementCount > 0",
                    in:nil,contentWorld:.defaultClient)
                guard !Task.isCancelled, !self.closed, url == self.view.url else { return }
                if ready as? Bool == true { self.presentDocument(); return }
            }
        }
    }
    private func presentDocument() {
        guard !closed, loadError == nil, site.allows(view.url) else { return }
        deadline?.cancel()
        loading = false
        verifiedNavigation = true
        host = view.url?.host ?? ""
        if autoFit && !automatic { fitWindow(reset:false) }
        status = host.has("login|passport|auth") ? "请在官方网页登录，进入订单或物流详情" : "在订单或物流详情页点「确认读取」"
    }
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { presentDocument() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { fail(error) }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { fail(error) }
    private func fail(_ error: Error) {
        let code = (error as NSError).code
        if let failed = (error as NSError).userInfo[NSURLErrorFailingURLErrorKey] as? URL, site.allows(failed) {
            failedOrigin = failed.host ?? ""
        }
        guard code != NSURLErrorCancelled, !closed else { return }
        deadline?.cancel()
        visibleCheck?.cancel()
        status = "官方页面连接失败（\(code)），请检查网络或尝试备用入口"
        loadError = Problem(status,"network")
        loading = false
        verifiedNavigation = false
    }

    /// Only examine an approved order document, never a sign-in form. Mobile
    /// storefronts can render actionable content long after didFinish.
    func surface(_ action: String = "state", _ index: Int = 0) async throws -> String {
        if let error = loadError { throw error }
        guard !closed, !loading, verifiedNavigation, let url = view.url, site.allows(url) else { return "loading" }
        guard site.readable(url) else { return "login" }
        if ((url.host ?? "") + url.path).has("(?i)login|passport|oauth") { return "login" }
        guard let file = Bundle.main.url(forResource:"route",withExtension:"js"),
              ["state","evidence","filter","detail","summary","tapFilter","tapDetail"].contains(action), (0..<24).contains(index) else { throw Problem.unreadable }
        let source = try String(contentsOf:file, encoding:.utf8)
        let result = try await view.evaluateJavaScript(source+"('\(action)',\(index))",in:nil,contentWorld:.defaultClient)
        guard let text = result as? String,
              text.has("^(?:list:[0-9]{1,4}:[0-9]{1,4}|metrics:[0-9]{1,4}:[0-9]{1,4}:[01]{11}|scrolled|unsupported|loading|empty|orders|filtered|opened|outside|blocked|captcha|login|network|detail)$")
              else { return "loading" }
        return text
    }
    private func scopedCookies() async -> [StoredCookie] {
        await store.httpCookieStore.allCookies().map(StoredCookie.init).filter {
            $0.valid && site.readable(URL(string:"https://"+$0.host))
        }
    }
    func sameSession(_ channel:String, _ uid:String) async throws -> Bool {
        try await site.identify(channel,scopedCookies()) == uid
    }
    func hasIdentity(_ channel:String) async -> Bool {
        (try? await site.identify(channel,scopedCookies())) != nil
    }
    #if DEBUG
    /// No HTML, fields or page attributes leave the isolated rendering process.
    /// Only fixed, user-visible route categories are used for a paired login.
    func pairedLanding() async -> PairedRun.Stage {
        guard verifiedNavigation,!loading,site.readable(view.url) else { return .loading }
        let marker = """
        (function(){
          if (!document.body) return 'loading';
          const b = (document.body.innerText || '').slice(0,80000);
          if (/请完成安全验证|滑块验证|请拖动滑块|请进行验证|请完成验证|访问过于频繁/.test(b)) return 'challenge';
          if (document.querySelector('input[type=password],input[type=tel]') || /验证码登录|短信登录|手机号登录|登录注册|登录后查看|登录即可|登录后继续|手机登录|扫码登录|账号登录|立即登录|其他登录方式|请先登录|获取验证码/.test(b)) return 'login';
          if (/访问出错|页面不存在|页面走丢|页面已失效|链接已失效|页面无法访问|加载失败|页面找不到|网络异常|页面出错/.test(b)) return 'unavailable';
          if (/待收货|待发货|待付款|查看物流|订单详情|已买到的/.test(b)) return 'orders';
          if (/我的订单|全部订单|个人中心|订单中心|我的采购|我的淘宝/.test(b)) return 'home';
          if (/商城订单|我的购物车|购物车|订单管理|购物订单/.test(b)) return 'shopping';
          if (/抖音商城.*超值好物|超值好物省心选|Android 下载|iOS 下载/.test(b)) return 'download';
          if (/精选|直播|短剧/.test(b) && /登录|登陆/.test(b)) return 'signin';
          if (/打开APP|打开应用|打开拼多多|下载APP|打开客户端|立即打开/i.test(b)) return 'apprequired';
          if (/登录|登陆/.test(b)) return 'signin';
          return b.trim().length ? 'homepage' : 'loading';
        })()
        """
        guard let key = try? await view.evaluateJavaScript(marker,in:nil,contentWorld:.defaultClient) as? String else { return .loading }
        return PairedRun.Stage(rawValue:key) ?? .loading
    }
    #endif

    func renderedList() async throws -> Bool {
        guard verifiedNavigation, !loading, let url = view.url, site.isPurchaseOrigin(url) else { return false }
        let evidence = try await surface("evidence")
        return view.url == url && verifiedNavigation && !loading && (evidence == "orders" || evidence == "empty")
    }

    #if DEBUG
    /// Only report whether a top-level official sign-in document exposes
    /// login controls. No field content, DOM, URL parameters or IDs leave it.
    func signInPresentation() async -> String {
        guard verifiedNavigation,!loading,site.readable(view.url),
              let host = view.url?.host,host.has("login|passport|auth") else { return diagnosticPath }
        let realm = site.domains.first { host == $0 || host.hasSuffix("."+$0) } ?? "other"
        let origin = diagnosticPath == "other" ? "sso."+realm : diagnosticPath
        let marker = #"""
            (function(){
              if(!document.body)return 'loading';
              const text=(document.body.innerText||'').slice(0,16000);
              if (/访问异常|抱歉.*出错|页面不存在|404 Not Found|网络开小差|页面出错|系统繁忙|页面无法/.test(text)) return 'error';
              if (/请完成安全验证|滑块验证|请拖动滑块|请进行验证|验证你的身份/.test(text)) return 'challenge';
              const field=Array.from(document.querySelectorAll('input[type=password],input[type=tel],input[autocomplete=one-time-code],input[autocomplete=username]')).some(e=>e.getClientRects().length>0);
              const qr=/扫码登录|扫码登陆|扫一扫|二维码登录/.test(text);
              const sms=/短信登录|短信验证码|验证码登录|手机号登录|密码登录|获取验证码|手机号|账号登录/.test(text);
              if(field) return 'form';
              if(qr) return 'qr';
              if(sms) return 'sms';
              if(Array.from(document.querySelectorAll('iframe')).some(e=>e.getBoundingClientRect().width>120))return 'frame';
              return text.trim().length?'page':'loading';
            })()
        """#
        if let value = try? await view.evaluateJavaScript(marker,in:nil,contentWorld:.defaultClient) as? String,
           ["form","qr","sms","frame","page","challenge","loading","error"].contains(value) { return origin+"-"+value }
        return origin
    }
    var diagnosticPath: String {
        guard let u = view.url,site.readable(u) else { return "other" }
        let hosts = ["o.m.jd.com","trade.m.jd.com","order.jd.com","wqs.jd.com","h5.m.taobao.com","buyertrade.taobao.com","pages-g.m.taobao.com",
            "mobile.pinduoduo.com","mobile.yangkeduo.com","login.taobao.com","login.m.taobao.com","passport.taobao.com"]
        guard let host = u.host, hosts.contains(host) else { return "other" }
        let pieces = u.path.lowercased().split(separator:"/").prefix(6).map { raw -> String in
            let p = String(raw)
            let keys = ["awp","mtb","olist.htm","olist.html","orderlist","order-list","order","list","center",
                "index.html","index.action","orderlist_merge.shtml","list.action","orderlist.action","order_list.action",
                "order_list","orderlist.html","list.html","myorder","myorders","logistics","trade","noxin",
                "login.html","member","signin.htm","login.htm","signin.html","orders.html","personal.html","buyer-order-list.html","buyer_order_list.htm","user","self","app","shop",
                "login","login.htm","mall","index","jingxuan","recommend","discover","download","login","notfound","404","search","home","shopping","buyer","trade-order-list","purchase","order_list.html","seller","account"]
            if keys.contains(p) { return p }
            if p.contains("orderlist") { return "hasorderlist" }
            return p.contains("order") ? "hasorder" : "part"
        }
        return ([host]+pieces).joined(separator:"/")
    }
    #endif

    private func evaluate(_ name: String, preview: Bool = false) async throws -> String {
        guard let file = Bundle.main.url(forResource:name,withExtension:"js") else { throw Problem.unreadable }
        let source = try String(contentsOf:file, encoding:.utf8)
        let program = preview ? "(function(){ const expressHubBindingPreview=true; return (\n"+source+"\n); })()" : source
        let result = try await view.evaluateJavaScript(program,in:nil,contentWorld:.defaultClient)
        return result as? String ?? ""
    }
    func confirm(_ channel: String, imported: Bool, binding: Bool = false) async throws -> LoginResult {
        guard let url = view.url, verifiedNavigation, site.allows(url), !loading else { throw loadError ?? Problem("请等待官方页面加载完成") }
        try requireValid(site.readable(url),"请返回本渠道的订单或物流详情页")
        try requireValid(platforms.contains(channel),"此购物平台只支持手动添加快递")
        if !site.isPurchaseOrigin(url) {
            throw Problem("请先进入本渠道的买家订单或物流详情，登录页不能直接读取","verification")
        }
        let canPreview = binding && !imported && !automatic
        var preview = false
        if canPreview {
            let state = try await surface()
            if state == "login" { throw Problem("请先在官方网页完成登录","login_required") }
            if state == "captcha" { throw Problem.challenge }
            if state == "network" { throw Problem("官方订单页暂时不可用，请稍后重试","network") }
            if state.hasPrefix("list:") || state == "empty" {
                guard try await renderedList() else {
                    throw Problem("只看到订单栏目，尚未读取订单内容，请等待页面加载","verification")
                }
                guard await hasIdentity(channel) else {
                    throw Problem("订单页尚未确认账号身份，请保留页面等待登录完成","verification")
                }
                preview = true
            }
        }
        switch try await evaluate("reader",preview:preview) {
        case "captcha": throw Problem.challenge
        case "login_required": throw Problem("请先在官方网页完成登录","login_required")
        case "reading": break
        default: throw Problem("尚未确认订单页，请进入我的订单或物流详情再读取","verification")
        }
        var body = ""
        for _ in 0..<64 {
            try await Task.sleep(for:.milliseconds(150))
            guard view.url == url, verifiedNavigation else { throw Problem("页面已切换，请重新读取") }
            body = try await evaluate("result")
            if !body.isEmpty { break }
        }
        if body == "network" { throw Problem("官方订单页复核失败，请检查网络后重试","network") }
        if body == "login_required" { throw Problem("请先在官方网页完成登录","login_required") }
        if body == "captcha" { throw Problem.challenge }
        guard body.utf8.count <= 3_000_000, let snapshot = try? JSONDecoder().decode(Snapshot.self,from:Data(body.utf8)),
              snapshot.verified, view.url == url, verifiedNavigation, !closed else { throw Problem.unreadable }
        let cookies = await scopedCookies()
        let uid = try site.identify(channel,cookies)
        let target = site.target(url)
        let session = LoginSession(target:target,cookies:cookies)
        guard let endpoint = URL(string:target) else { throw Problem.unreadable }
        _ = try session.header(endpoint,site)
        try requireValid(view.url == url && !closed,"页面已切换，请重新读取")
        let orderList = (try? await renderedList()) == true
        try requireValid(view.url == url && verifiedNavigation && !closed,"页面已切换，请重新读取")
        if !orderList && snapshot.rows.isEmpty {
            throw Problem("请进入本人的买家订单列表或打开一条物流详情后再确认","verification")
        }
        let nick = snapshot.maskedNick
        return LoginResult(session:session,identity:uid,rows:snapshot.rows.prefix(200).map { $0.normalized() },
            method:imported ? "manual_cookie" : "web_auto",
            maskedNick:(4...5).contains(nick.count) && nick.contains("***") ? nick : "",
            boundTail:snapshot.boundTail.has("^[0-9]{4}$") ? snapshot.boundTail : "",orderList:orderList)
    }
    func manualSession(_ text: String) throws -> LoginSession {
        guard let host = URL(string:site.orders)?.host, !text.contains("\r"), !text.contains("\n") else {
            throw Problem("请粘贴单行 Cookie 值")
        }
        let cookies = text.split(separator:";").compactMap { piece -> StoredCookie? in
            let pair = piece.split(separator:"=",maxSplits:1)
            guard pair.count == 2 else { return nil }
            let name = String(pair[0]).clean
            guard !["domain","path","expires","secure","httponly","samesite","max-age"].contains(name.lowercased()) else { return nil }
            return StoredCookie(name,String(pair[1]).clean,host)
        }
        try requireValid(!cookies.isEmpty,"请粘贴 Cookie 请求头的值")
        return LoginSession(target:site.orders,cookies:cookies)
    }

    private func waitForList() async throws -> String {
        var last = ""
        var steady = 0
        for _ in 0..<80 {
            try Task.checkCancellation()
            let state = try await surface()
            if state != last {
                steady = 0
                last = state
                ReadProgress.event("surface",state)
            } else { steady += 1 }
            switch state {
            case "captcha": throw Problem.challenge
            case "login": if steady >= 4 { throw Problem.expired }
            case "network": if steady >= 3 { throw Problem("官方页面暂时无法加载","network") }
            case "empty": if steady >= 3 { return state }
            case "detail": if steady >= 1 { return state }
            case "outside": throw Problem.unreadable
            default:
                if state.hasPrefix("list:") && steady >= (state.hasSuffix(":0") ? 5 : 2) { return state }
            }
            try await Task.sleep(for:.milliseconds(160))
        }
        throw Problem("未能等到官方订单页面，请稍后重试","timeout")
    }

    private func operate(_ action:String, _ i:Int = 0) async throws -> String {
        var state = try await surface(action,i)
        if state == "scrolled" {
            try await Task.sleep(for:.milliseconds(220))
            state = try await surface(action,i)
        }
        if state == "captcha" { throw Problem.challenge }
        if state == "login" { throw Problem.expired }
        if state == "network" { throw Problem("官方订单页加载失败","network") }
        return state
    }

    private struct OrderCard: Decodable {
        let title: String
        let shop: String
    }
    private var orderCard: OrderCard?
    private func takeOrderCard() async -> OrderCard? {
        guard !loading, verifiedNavigation, site.readable(view.url), view.url?.path == "/orders.html" else { return nil }
        let script = """
        (function(){
          const item=window.__expressHubCard;
          delete window.__expressHubCard;
          return item ? JSON.stringify(item) : '';
        })()
        """
        guard let text = try? await view.evaluateJavaScript(script,in:nil,contentWorld:.defaultClient) as? String,
              text.utf8.count <= 1600 else { return nil }
        return try? JSONDecoder().decode(OrderCard.self,from:Data(text.utf8))
    }
    private func deliveryPage(_ req: URLRequest) -> OrderPage {
        let child = OrderPage(site,shared:store)
        child.automatic = true
        child.loading = true
        child.view.load(req)
        return child
    }

    private func requestDetail(_ i: Int, account a: Account) async throws -> URLRequest? {
        try Task.checkCancellation()
        guard try await sameSession(a.channel,a.platform_uid) else { throw Problem("账号身份发生变化","verification") }
        selectedRequest = nil
        capturingDetail = true
        defer { capturingDetail = false; selectedRequest = nil }
        for action in ["detail","tapDetail"] {
            let result = try await operate(action,i)
            ReadProgress.event("control","\(i) "+result)
            if result == "opened" {
                for _ in 0..<8 {
                    if let captured = selectedRequest { return captured }
                    try await Task.sleep(for:.milliseconds(75))
                }
            }
            if let captured = selectedRequest { return captured }
            if !(try await surface()).hasPrefix("list:") { break }
        }
        return nil
    }
    private func confirmRows(_ a:Account) async throws -> [Shipment] {
        try Task.checkCancellation()
        let result = try await confirm(a.channel,imported:false)
        try result.session.verify(site,a)
        return result.rows
    }
    private func readMobile(_ a: Account, _ observation: OrderObservation?) async throws -> ShipmentRead {
        var state = try await waitForList()
        guard try await sameSession(a.channel,a.platform_uid) else { throw Problem("官方身份与当前账号不符","verification") }
        ReadProgress.event("identity","match")
        if state.hasPrefix("list:"), try await surface("evidence") == "orders" {
            observation?.receivedList()
            ReadProgress.event("orders","verified")
        }
        if state == "detail" { return .shipments(try await confirmRows(a)) }
        let before = try await operate("summary")
        ReadProgress.event("before",before)
        if state.hasPrefix("list:1:") {
            let actions = a.channel == "taobao" ? ["tapFilter","filter"] : ["filter","tapFilter"]
            for action in actions {
                let press = try await operate(action)
                ReadProgress.event("tab",press)
                guard press == "filtered" else { continue }
                try await Task.sleep(for:.milliseconds(550))
                let after = try await waitForList()
                let summary = try await operate("summary")
                ReadProgress.event("after",summary)
                state = after
                if state == "empty" || summary != before || summary.split(separator:":").last?.first == "1" { break }
            }
        }
        if state == "empty" {
            let proof = try await operate("summary")
            guard Self.emptyConfirmed(state,proof) else { throw Problem.unreadable }
            try await Task.sleep(for:.milliseconds(480))
            guard try await operate("state") == "empty", try await operate("summary") == proof,
                  try await sameSession(a.channel,a.platform_uid) else { throw Problem.unreadable }
            observation?.receivedList()
            ReadProgress.event("empty","confirmed")
            return .verifiedEmpty
        }
        let count = state.hasPrefix("list:") ? Int(state.split(separator:":").last ?? "") ?? 0 : 0
        if count == 0 {
            let rows = try await confirmRows(a)
            ReadProgress.event("direct",String(rows.count))
            guard !rows.isEmpty else { throw Problem.unreadable }
            return .shipments(rows)
        }
        if observation?.verified == false, try await surface("evidence") == "orders",
           try await sameSession(a.channel,a.platform_uid) {
            observation?.receivedList()
            ReadProgress.event("orders","verified")
        }
        guard count <= 24 else { throw Problem("当前待收货订单较多，请进入官方详情分批核对","parse") }
        // A single list issues the official read-only navigation requests in
        // order. Let at most two detail pages render at the same time, using
        // only this account's in-memory store. A partial batch never commits.
        let parallelism = 2
        let partial = Problem("部分物流详情未能核验，请打开官方订单补充读取","parse")
        var items: [Shipment] = []
        var seen = Set<String>()
        var visited = Set<URL>()
        for start in stride(from:0,to:count,by:parallelism) {
            var pages = [OrderPage]()
            defer { pages.forEach { $0.close() } }
            for i in start..<min(start+parallelism,count) {
                guard let request = try await requestDetail(i,account:a),let url = request.url else {
                    ReadProgress.event("miss",String(i))
                    throw partial
                }
                guard visited.insert(url).inserted else { continue }
                let detail = deliveryPage(request)
                if a.channel == "pdd" { detail.orderCard = await takeOrderCard() }
                pages.append(detail)
                ReadProgress.event("detail",String(i))
            }
            for page in pages {
                guard try await page.waitForList() == "detail" else { throw partial }
                let rows = try await page.confirmRows(a)
                var recognized = false
                for var row in rows {
                    if rows.count == 1, let card = page.orderCard {
                        if row.title.isEmpty { row.title = card.title.safe(255) }
                        if row.shop.isEmpty { row.shop = card.shop.safe(64) }
                    }
                    let category = Rules.classify(row.status,row.traces.joined(separator:"\n"),row.code)
                    guard category != "ignore" else { continue }
                    recognized = true
                    guard seen.insert(row.tracking).inserted else { continue }
                    #if DEBUG
                    let flags = [row.title,row.shop,row.location,row.address,row.phone,row.eta,row.code,row.status].map { $0.isEmpty ? "0":"1" }.joined()
                    ReadProgress.event("fields",flags)
                    let proof = (row.traces.first ?? "").has(StatusPatterns.proof+"|"+StatusPatterns.collected)
                    ReadProgress.event("shipment",category+" events:"+String(row.traces.count)+" carrier:"+(row.courier.isEmpty ? "0" : "1")+" proof:"+(proof ? "1" : "0"))
                    #endif
                    items.append(row)
                }
                guard recognized else { throw partial }
            }
        }
        guard !items.isEmpty, try await sameSession(a.channel,a.platform_uid) else { throw Problem.unreadable }
        return .shipments(items)
    }

    static func emptyConfirmed(_ state: String, _ summary: String) -> Bool {
        // Exactly one selected delivery tab, a specific no-orders message,
        // no shipments, receipt buttons, tracking numbers or tracking links.
        state == "empty" && summary.has("^metrics:1:0:1100[01]{3}000[01]$")
    }

    static func refresh(_ site: Site, _ session: LoginSession, _ a: Account, _ observation: OrderObservation? = nil) async throws -> ChannelRead {
        try requireValid(platforms.contains(a.channel),"此购物平台不支持自动刷新")
        let page = OrderPage(site)
        defer { page.close() }
        await page.setup(session)
        page.automatic = true
        var entry = session.target
        if a.channel == "jd", let mobile = URL(string:"https://o.m.jd.com/list"),
           (try? session.header(mobile,site)) != nil { entry = mobile.absoluteString }
        page.load(entry)
        let records = try await page.readMobile(a,observation)
        let refreshed = await page.scopedCookies()
        guard try site.identify(a.channel,refreshed) == a.platform_uid else { throw Problem("账号身份发生变化","verification") }
        return ChannelRead(records,renewed:refreshed)
    }
}

/// Available only in Debug when a paired development launch explicitly asks
/// for a single-account inspection. No URL, DOM contents, names, secrets,
/// identifiers or shipment fields are persisted.
@MainActor enum ReadProgress {
    #if DEBUG
    static let file = URL.cachesDirectory.appending(path:"express-order-status")
    static let channel: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let idx = args.firstIndex(of:"-expressReadAccount"), idx+1 < args.count,
              platforms.contains(args[idx+1]) else { return nil }
        return args[idx+1]
    }()
    private static var started = Date()
    private static var steps: [String] = []
    private static var last = ""
    static func start() {
        started = .now
        steps.removeAll()
        last = ""
        event("begin")
    }
    #endif
    static func event(_ name:String, _ attrs:String = "") {
        #if DEBUG
        guard let channel, name.has("^[a-z]{2,16}$"), attrs.has("^[a-z0-9:_ -]{0,140}$") else { return }
        let entry = name + " " + attrs
        guard last != entry, steps.count < 90 else { return }
        last = entry
        let ms = max(0,Int(Date().timeIntervalSince(started)*1000))
        steps.append("\(channel) \(ms) "+entry)
        try? Data(steps.joined(separator:"\n").utf8).write(to:file,options:[.atomic,.completeFileProtection])
        #endif
    }
}
