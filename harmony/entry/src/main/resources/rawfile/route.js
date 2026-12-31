// During interactive login, only access/state/evidence and presentation checks are allowed.
// Navigation actions run only in an isolated, fresh order-reading view.
// The platform retains control of its own URLs, scripts and authenticated requests.
// Native supplies only an allowlisted action and a zero-based index.
(function (action, index) {
  'use strict';
  if (typeof document === 'undefined' || !document.body) return 'loading';
  if (location.protocol !== 'https:' || location.port && location.port !== '443') return 'outside';
  const h = location.hostname, path = location.pathname;
  // The visible login page remains under the user's control. Return one fixed
  // state, with no form values, document contents or URL arguments. The host
  // decides how to display help. No request or button press is made here.
  if (action === 'access') {
    if (!/(^|\.)(?:1688|alibaba|taobao)\.com$/.test(h)) return 'outside';
    if (visibleLoginFrame(document)) return 'embedded';
    const b = (document.body.innerText||'').slice(0,16000);
    if (verificationThrottled(b)) return 'limited';
    if (/请完成安全验证|请拖动滑块|请进行验证|访问过于频繁|滑块验证|验证你的身份/.test(b)) return 'captcha';
    if (/(?:login|passport|signin|oauth|auth)/i.test(h+path) ||
        /验证码登录|短信登录|请先登录|扫码登录|账号登录|获取验证码|账号密码登录/.test(b)) return 'login';
    return 'clear';
  }
  const tb = h === 'h5.m.taobao.com' &&
    (/^\/awp\/mtb\/olist\.htm$/.test(path) ||
     /^\/(?:[a-z0-9_-]+\/){1,8}[a-z0-9_-]*(?:olist\.htm|orderlist|order-list)[a-z0-9_-]*(?:\.html?)?(?:\/(?:index\.html?)?)?$/i.test(path));
  const jd = h === 'o.m.jd.com' && path === '/list' || ['wqs.jd.com','o.m.jd.com','order.jd.com'].includes(h) &&
    /(?:^|\/)(?:orderlist(?:_merge)?(?:\.[a-z]+)?|order\/list(?:\.[a-z]+)?|center\/list\.action|order\/noxin\/order_list\.action)\/?$/i.test(path);
  const pdd = ['mobile.pinduoduo.com','mobile.yangkeduo.com'].includes(h) && path === '/orders.html';
  const wholesale = (h === 'air.1688.com' && path === '/app/ctf-page/trade-order-list/buyer-order-list.html') ||
    (h === 'trade.1688.com' && path === '/order/buyer_order_list.htm');
  const mall = ['www.douyin.com','mall.douyin.com','haohuo.jinritemai.com'].includes(h);
  const buyerMall = mall && new RegExp('^/(?:(?:shop|mall|ecommerce|trade|buyer|consumer)/){0,3}(?:orders|order[-_]?list|my[-_]?orders?|orders?/list)(?:/index)?(?:[.]html?)?/?$','i').test(path);
  const mallDetail = mall && new RegExp('^/(?:(?:shop|mall|ecommerce|trade|buyer|consumer|orders?)/){0,4}(?:logistics|express|waybill|delivery|track)(?:/(?:index|detail))?(?:[.]html?)?/?$','i').test(path);
  const channelHost = buyerMall ? /^(?:(?:www|mall)\.douyin\.com|haohuo\.jinritemai\.com)$/ : tb ? /(^|\.)taobao\.com$/ : pdd ? /(^|\.)(?:pinduoduo|yangkeduo)\.com$/ :
    wholesale ? /(^|\.)1688\.com$/ : /(^|\.)jd\.com$/;
  if (/(?:^|\.)(?:passport|plogin|login|signin)\./i.test(h) || /login|passport|oauth/i.test(path) ||
      document.querySelector('input[type=password]') || visibleLoginFrame(document)) return 'login';
  if (/captcha|verify|challenge/i.test(h + path)) return 'captcha';
  if (/pay\.|cashier|payment|checkout|refund|cancel|delete|confirmorder/i.test(h + path)) return 'outside';
  const text = (document.body.innerText || '').slice(0,250000).replace(/[\u200b\u200c\u200d\ufeff]/g, '');
  if (verificationThrottled(text) || /请完成安全验证|请拖动滑块|请进行验证|访问过于频繁|滑块验证|网络环境存在风险|请完成验证/.test(text)) return 'captcha';
  if (/登录后继续|需要登录|请先登录|账号密码登录|登录已失效|手机号登录|扫码登录|请重新登录/.test(text)) return 'login';
  if (/网络异常|系统繁忙|网络开小差|页面加载失败|请求失败，请重试/.test(text) && !/查看物流|快递单号|物流单号|运单号/.test(text)) return 'network';
  // BEGIN SHARED CARRIER LABEL
  // Some Taobao carrier cards expose "承运公司 … 单号 …" in their
  // accessible name, alongside a separate "复制快递单号" control. Never
  // treat an order/after-sales/reference number as a tracking number.
  function carrierLabel(value) {
    const s=String(value||'').replace(/[\u200b\u200c\u200d\ufeff]/g,'').trim();
    if (location.hostname !== 'pages-g.m.taobao.com' || s.length>200 ||
        /订单号|订单编号|交易号|退款|退货|售后|工单号|取件单号|验证码|密码|手机号|收货地址|https?:\/\/|token|cookie/i.test(s)) return s;
    const found=s.match(/(?:快递|速运|物流|邮政|速递|中通|申通|顺丰|德邦|菜鸟|配送|极兔|韵达|京东)[^0-9A-Za-z]{0,16}?单号[：:\s]*([A-Za-z0-9][A-Za-z0-9_-]{5,63})(?![\w*-])/);
    if (!found || !/\d/.test(found[1]) || /(?:运单号|快递单号|物流单号|配送单号|包裹单号)/.test(s)) return s;
    return s.replace(/单号[：:\s]*[A-Za-z0-9][A-Za-z0-9_-]{5,63}/,'快递单号：'+found[1]);
  }
  // Pinduoduo's mobile express card can put the carrier, separator,
  // waybill and copy action on four consecutive lines, with no 单号 label.
  // A bare number elsewhere (including another "复制") is never a waybill.
  function pddWaybill(text) {
    if (location.protocol !== 'https:' || location.port && location.port !== '443' ||
        !['mobile.pinduoduo.com','mobile.yangkeduo.com'].includes(location.hostname) ||
        location.pathname !== '/goods_express.html') return '';
    const lines = text.split(/\n/).map(s=>s.trim()).filter(Boolean);
    const carrier = /^(?:顺丰速运|京东物流|京东快递|邮政快递包裹|邮政快递|中通快递|圆通速递|极兔速递|韵达快递|申通快递|德邦快递|中国邮政|菜鸟速递|菜鸟直送|京东快运|中通速递|韵达速递|圆通快递|极兔快递|EMS|顺丰快递|京东配送|京东|邮政EMS|邮政速递|邮政标准快递|申通速递|韵达物流|中通|申通|圆通|顺丰|韵达|极兔|德邦)$/i;
    const positions = [];
    for (let i=0; i<lines.length-2; ++i) {
      if (!carrier.test(lines[i])) continue;
      const n = i + (/^[-|｜·:：—‐–丨]$/.test(lines[i+1]) ? 2 : 1);
      if (lines[n+1] === '复制' && /^[A-Za-z]{0,5}[0-9]{8,24}(?:CN)?$/i.test(lines[n]) &&
          !/^1[3-9]\d{9}$/.test(lines[n])) positions.push(n);
    }
    if (positions.length !== 1 || positions[0] > 9) return '';
    const n = positions[0];
    const code = lines.slice(0,n-1).findIndex(x=>/^(?:取件码|取货码)[：:\s为是]*[0-9A-Za-z_-]{1,20}$/.test(x));
    if (code>=0 && lines[code+1]==='复制' && code+2<n-1) {
      const station = lines[code+2];
      if (station.length<=80 && /驿站|代收点|自提点|快递柜|丰巢|取件点|服务站/.test(station) &&
          !/电话|地址|联系|收货人|\d{8}|\*{3}|验证码|https?:\/\/|请您|签收|取件码/.test(station)) {
        lines[code+2]='取件地点：'+station;
      }
    }
    lines[n] = '快递单号：'+lines[n];
    return lines.join('\n');
  }
  // A signed-out 1688 buyer list renders its navigation behind a separate,
  // visible authentication frame. Check only its outer geometry and origin.
  // Do not inspect any frame document, field, URL parameters or response.
  function visibleLoginFrame(doc) {
    if (!doc.body || !doc.body.querySelectorAll ||
        !['air.1688.com','trade.1688.com','m.1688.com'].includes(location.hostname)) return false;
    return Array.from(doc.body.querySelectorAll('iframe')).slice(0,20).some(frame=>{
      if (!frame.src || !frame.getBoundingClientRect || frame.closest('[hidden],[aria-hidden=true]')) return false;
      const r=frame.getBoundingClientRect();
      if (r.width<120 || r.height<90) return false;
      const style=getComputedStyle(frame);
      if (style.visibility!=='visible' || style.display==='none' || style.opacity==='0') return false;
      try {
        const u=new URL(frame.src,location.href);
        return u.protocol==='https:' && /(^|\.)(1688|taobao|alibaba)\.com$/i.test(u.hostname) &&
          /login|passport|signin/i.test(u.hostname+u.pathname);
      } catch (_) { return false; }
    });
  }
  // Recognize a visible rate-limit warning without touching login fields.
  // Treat it as a challenge, never as an expired account or a fresh order.
  function verificationThrottled(text) {
    return /(?:短信|验证码|校验码).{0,14}(?:频繁|过多|超限|已达上限|达到上限|超过.{0,4}限制|明天再试)|(?:频繁|超过.{0,4}限制).{0,12}(?:短信|验证码)/.test(text);
  }
  // END SHARED CARRIER LABEL
  // Authenticated order navigation alone can be rendered while the page is
  // still loading, before SSO or behind a dialog. No identifiers leave here.
  if (action === 'evidence') {
    const altBuyer = h==='buyertrade.taobao.com' && path==='/trade/itemlist/list_bought_items.htm';
    if (!jd && !tb && !pdd && !wholesale && !buyerMall && !altBuyer) return 'outside';
    const section = /待收货|待签收/.test(text) ||
      wholesale && /待确认收货|等待买家确认收货|已发货|采购订单/.test(text);
    if (!section || !/待发货|待付款|待支付|待评价|全部订单|查看物流|待分享/.test(text)) return 'loading';
    const row = /查看物流|查物流|跟踪包裹|物流跟踪|订单跟踪|(?:订单号|订单编号|交易单号)[：:\s]*[0-9A-Za-z_-]{6,64}/.test(text) ||
      /订单详情|再次购买|再来一单|删除订单/.test(text) && /已发货|交易成功|已完成|已取消|已签收|交易关闭/.test(text);
    if (row) return 'orders';
    if (/没有相关订单|暂无订单|还没有订单|没有查到相关订单|暂无相关订单|没有符合条件的订单|还没有该类型的订单|没有找到相关订单|暂无此类订单|还没有相关订单/.test(text)) return 'empty';
    return 'loading';
  }
  if (!tb && !jd && !pdd && !wholesale && !buyerMall) {
    if (mallDetail && /快递单号|运单号|物流单号|配送单号|快递编号|包裹单号/.test(text)) return 'detail';
    if (pddWaybill(text)) return 'detail';
    if (/(^|\.)(taobao\.com|jd\.com|tmall\.com|pinduoduo\.com|yangkeduo\.com|1688\.com)$/.test(h) &&
      /快递单号|运单号|物流单号|配送单号|快递编号|包裹单号/.test(text)) return 'detail';
    if (/(^|\.)(taobao\.com|jd\.com|tmall\.com|pinduoduo\.com|yangkeduo\.com|1688\.com)$/.test(h) && document.body.querySelectorAll &&
        Array.from(document.body.querySelectorAll('[aria-label]')).slice(0,600).some(el=>
          !el.closest('form,input,textarea,[contenteditable=true],[hidden],[aria-hidden=true]') &&
          el.getClientRects().length && /(?:运单号(?:码)?|快递单号|物流单号|配送单号|包裹单号|快递编号)[：:\s]*[A-Za-z0-9][A-Za-z0-9_-]{5,63}/.test(carrierLabel(el.getAttribute('aria-label'))))) return 'detail';
    return 'loading';
  }
  if (!/待收货|待签收|全部订单|订单中心|我的订单|已买到的宝贝/.test(text)) return 'loading';
  // Exact, visible leaf controls only. Never select by the position of a
  // neighbouring button and never invoke a link or action supplied by a caller.
  const label = e => (e.innerText || '').trim();
  const badAction = /确认收货|确认签收|同意|付款|购买|退款|催发货|取消订单|删除订单|申请售后|延长收货|退货|评价商品|再来一单/;
  function eligible(e, re) {
    const t = label(e);
    if (!re.test(t) || typeof e.click !== 'function' || !e.isConnected) return false;
    if (e.closest('form,input,textarea,select,[contenteditable=true],[disabled],[aria-disabled=true],[hidden],[aria-hidden=true]')) return false;
    const rect = e.getBoundingClientRect();
    if (!(rect.height > 0 && rect.width > 0)) return false;
    const style = getComputedStyle(e);
    if (style.visibility !== 'visible' || style.display === 'none' || Number(style.opacity) === 0) return false;
    // JD wraps the accessible tab in a role=button with the same visible
    // label repeated by an aria-hidden decoration. Keep the interactive owner.
    if (Array.from(e.children).some(c=>label(c)===t && c.getClientRects().length &&
        !c.closest('[hidden],[aria-hidden=true]'))) return false;
    const link = e.closest('a[href]');
    if (link) {
      try {
        const u = new URL(link.href, location.href);
        if (u.protocol !== 'https:' || u.username || u.password || u.port ||
          !channelHost.test(u.hostname)) return false;
        if (/delete|remove|cancel|confirm|submit|accept|create|update|payment|pay\.|checkout|buy|login|passport|refund|logout|redirect|callback|returnurl/i.test(decodeURIComponent(u.href))) return false;
        if (u.href.split('#')[0] !== location.href.split('#')[0] &&
          !/logistic|track|wuliu|waybill|shipment|express|delivery|orderlist|olist\.htm/i.test(u.pathname)) return false;
      } catch (_) { return false; }
    }
    const owner = e.closest('a,button,[role=button],[role=tab],[onclick]');
    if (owner && (badAction.test(label(owner)) || badAction.test(owner.getAttribute('aria-label') || ''))) return false;
    return !badAction.test(e.getAttribute('aria-label') || '');
  }
  const nodes = Array.from(document.body.querySelectorAll('a,button,span,div,p,li,b,[role=button],[role=tab]')).slice(0,15000);
  const list = re => nodes.filter(e=>eligible(e,re));
  const tab = /^(?:待收货|待签收)(?:\s*\d{1,3}\+?)?$/;
  const track = /^(?:查看物流|查物流|查看物流详情|跟踪包裹|物流跟踪|订单跟踪)$/;
  const candidates = /待发货|待付款|待支付|待分享|待评价|全部订单/.test(text) ? list(tab) : [];
  // Some stores repeat 待收货 inside every order. Only the navigation
  // tab sits next to other order filters. Never press a status on a card.
  const tabs = candidates.length > 1 ? candidates.filter(e => {
    for (let p=e.parentElement, n=0; p && n<5; ++n,p=p.parentElement) {
      const row=label(p);
      if (row.length>100 || /查看物流|确认收货|订单编号|催发货/.test(row)) break;
      if ((p.getAttribute('role')==='tablist' || /待付款|待支付|待分享|待发货/.test(row)) &&
          /全部|待评价|待评论|待成团|待签收/.test(row)) return true;
    }
    return false;
  }) : candidates;
  const controls = list(track);
  // Capture only the text of the single product belonging to the pressed
  // control, before the page can re-order the list. Skip split/multi-item cards.
  function captureOrderCard(control) {
    if (!pdd || typeof window === 'undefined') return;
    delete window.__expressHubCard;
    const safe = s=>s && !/收货人|收货地址|身份证|订单号|订单编号|交易号|手机号|联系电话|取件码|\d{8}|\*{3}|https?:\/\/|密码|验证码|cookie|session|token/i.test(s);
    for (let e=control.parentElement, k=0; e && k<12 && e!==document.body; e=e.parentElement,k++) {
      const raw=label(e);
      if (raw.length>2000 || (raw.match(/查看物流/g)||[]).length!==1) return;
      const lines=raw.split(/\n/).map(x=>x.trim()).filter(Boolean);
      if (lines.length<6 || lines[1].length>28 || !/^(?:待收货|已签收|待取件|已发货|已送达|派送中|运输中|已取件)/.test(lines[1])) continue;
      const amounts=lines.filter(v=>/^[×xX]\s*\d{1,4}$/.test(v));
      if (amounts.length!==1 || !lines.slice(3,7).some(x=>/^[¥￥]\s*\d/.test(x)) ||
          !safe(lines[2]) || lines[2].length>255 || lines[2].length<2 || /^(申请|退款|待收货|确认收货|查看物流|[¥￥])/.test(lines[2])) return;
      window.__expressHubCard = {title:lines[2],shop:safe(lines[0]) && lines[0].length<=64 ? lines[0] : ''};
      return;
    }
  }

  if (action === 'summary') {
    const selected = tabs.length === 1 && (() => {
      let el = tabs[0];
      for (let layer=0; el && layer < 4; layer++, el=el.parentElement) {
        if (!tab.test(label(el))) break;
        if (el.getAttribute('aria-selected')==='true' || el.getAttribute('aria-current')==='page' ||
            /(^|[-_ \t])(active|selected|checked|current|cur|on)(?:$|[-_ \t])/i.test(String(el.className||''))) return true;
      }
      return false;
    })();
    const states = [selected,/没有相关订单|暂无订单|还没有订单|没有查到相关订单|暂无相关订单|没有符合条件的订单|还没有该类型的订单|没有找到相关订单|暂无此类订单|还没有相关订单|没有更多订单/.test(text),
      /已发货|派送中|运输中|配送中|出库完成|已出库|等待签收|正在配送/.test(text),/确认收货/.test(text),
      /已完成|交易成功/.test(text), /已取消|订单取消|交易关闭/.test(text), /待发货|待付款/.test(text),
      /运单号|快递单号|物流单号/.test(text),/查看更多物流|查物流|查看物流/.test(text),
      /跟踪|订单追踪|物流追踪|订单跟踪/.test(text),/没有订单|没有找到|暂时没有|还没有|暂无|空空如也|去逛逛|去购物|逛一逛/.test(text)];
    return 'metrics:' + [tabs.length,controls.length,states.map(Number).join('')].join(':');
  }
  // Touch-only mobile controls do not always implement HTMLElement.click.
  // Use the displayed read-only control's standard DOM event handler. Never
  // synthesize events for a form, challenge, hidden control or app launch.
  if (action === 'tapFilter' || action === 'tapDetail') {
    const filter = action === 'tapFilter';
    const candidate = filter ? (tabs.length===1 ? tabs[0] : null) :
      (Number.isInteger(index) && index >= 0 && index < Math.min(controls.length,24) ? controls[index] : null);
    if (!candidate) return 'blocked';
    const re = filter ? tab : track;
    const r = candidate.getBoundingClientRect();
    const x = r.left+r.width/2, y = r.top+r.height/2;
    if (x<0 || y<0 || x>=window.innerWidth || y>=window.innerHeight) {
      candidate.scrollIntoView({behavior:'instant',block:'center',inline:'nearest'});
      return 'scrolled';
    }
    const el = document.elementFromPoint(x,y);
    if (!el || !(el===candidate || el.contains(candidate) || candidate.contains(el)) || !re.test(label(el)) ||
        el.closest('form,input,textarea,select,[contenteditable=true],[disabled],[aria-disabled=true],[hidden],[aria-hidden=true]') ||
        badAction.test(el.getAttribute('aria-label') || '')) return 'blocked';
    const parent = el.closest('a,button,[role=button],[role=tab],[onclick]');
    if (parent && (badAction.test(label(parent)) || badAction.test(parent.getAttribute('aria-label')||''))) return 'blocked';
    if (typeof TouchEvent !== 'function' || typeof Touch !== 'function') return 'unsupported';
    try {
      const point = new Touch({identifier:1,target:el,clientX:x,clientY:y,pageX:x+scrollX,pageY:y+scrollY,screenX:x,screenY:y});
      const begin = new TouchEvent('touchstart',{bubbles:true,cancelable:true,touches:[point],targetTouches:[point],changedTouches:[point]});
      const end = new TouchEvent('touchend',{bubbles:true,cancelable:true,touches:[],targetTouches:[],changedTouches:[point]});
      if (!filter) captureOrderCard(candidate);
      el.dispatchEvent(begin);
      if (!el.isConnected || !re.test(label(el)) || document.elementFromPoint(x,y) !== el) return 'blocked';
      el.dispatchEvent(end);
      return filter ? 'filtered' : 'opened';
    } catch (_) { return 'unsupported'; }
  }
  if (action === 'state') {
    if (!controls.length && /没有相关订单|暂无订单|还没有订单|没有查到相关订单|暂无相关订单|没有符合条件的订单|还没有该类型的订单/.test(text)) return 'empty';
    return 'list:' + tabs.length + ':' + controls.length;
  }
  if (action === 'tabPoint' || action === 'waybillPoint') {
    const filter = action === 'tabPoint';
    const re = filter ? tab : track;
    const target = filter ? (tabs.length === 1 ? tabs[0] : null) :
      (Number.isInteger(index) && index >= 0 && index < Math.min(controls.length, 24) ? controls[index] : null);
    if (!target) return 'blocked';
    const r = target.getBoundingClientRect();
    const viewport = window.visualViewport;
    const w = viewport ? viewport.width : window.innerWidth;
    const height = viewport ? viewport.height : window.innerHeight;
    if (!(w > 0 && height > 0) || (viewport && (viewport.offsetLeft || viewport.offsetTop))) return 'blocked';
    const x = r.left + r.width / 2, y = r.top + r.height / 2;
    if (y < 1 || y >= height - 1 || x < 1 || x >= w - 1) {
      target.scrollIntoView({block:'center',inline:'nearest',behavior:'instant'});
      return 'scrolled';
    }
    // Do not tap through an overlay, floating bar or nested destructive control.
    const hit = document.elementFromPoint(x, y);
    if (!hit || !(hit===target || target.contains(hit) || hit.contains(target)) ||
        !re.test(label(hit)) || badAction.test(hit.getAttribute('aria-label') || '') ||
        hit.closest('form,input,textarea,select,[contenteditable=true],[disabled],[aria-disabled=true],[aria-hidden=true]')) return 'blocked';
    const owner = hit.closest('a,button,[role=button],[role=tab],[onclick]');
    if (owner && (badAction.test(label(owner)) || badAction.test(owner.getAttribute('aria-label') || ''))) return 'blocked';
    return 'point:' + Math.round(x*10000/w) + ':' + Math.round(y*10000/height);
  }
  if (action === 'filter' && tabs.length === 1) {
    tabs[0].click();
    return 'filtered';
  }
  if (action === 'detail' && Number.isInteger(index) && index >= 0 && index < Math.min(controls.length, 24)) {
    captureOrderCard(controls[index]);
    controls[index].click();
    return 'opened';
  }
  return 'blocked';
})
