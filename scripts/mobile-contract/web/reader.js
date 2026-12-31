// Runs inside the app's isolated first-party order page. Never reads form
// values, cookies, storage, headers, or login responses. No external endpoint.
(function () {
  'use strict';
  const marker = '__expressHubReadV1';
  const deny = /login|passport|captcha|security|register|payment|pay\.|cashier|verify|oauth/i;
  const mutation = /delete|remove|confirm|cancel|receive|submit|modify|refund|signorder|accept|create|update|payment|buy|checkout|subscribe|logout/i;
  const privateArgument = /token|cookie|session|authorization|callback|redirect|returnurl|targeturl|goto|password|secret|passport/i;
  // BEGIN GENERATED SHIPMENT FIELDS
  const keys = {
    tracking: ["waybillno", "waybillcode", "waybillnumber", "waybillsn", "expressno", "expresssn", "expressnumber", "expresscode", "logisticsno", "logisticscode", "logisticsnumber", "trackingno", "trackingnumber", "mailno", "postno", "outshipno", "deliveryno", "outsid", "运单号", "快递单号", "物流单号"],
    status: ["logisticsstatusdesc", "waybillstatusname", "expressstatusdesc", "logisticsstatusname", "deliverystatusdesc", "statusdesc", "statusname", "statustext", "statename", "最新状态", "logisticsstatus", "status"],
    code: ["pickupcode", "takecode", "stationcode", "fetchcode", "取件码"],
    courier: ["expresscompanyname", "logisticscompanyname", "companyname", "expressname", "carriername", "deliverycompany", "expresscompany", "courier", "快递公司"],
    title: ["skuname", "goodsname", "itemtitle", "productname", "goodstitle", "title", "商品名"],
    shop: ["shopname", "mallname", "sellernick", "storename"],
    location: ["stationname", "pickuplocation", "pickupaddress", "lastnodename", "locationname", "poststationname", "自提点"],
    address: ["stationaddress", "pickupaddress", "locationaddr", "stationaddr", "取件地址"],
    phone: ["receivermobile", "receiverphone", "mobilemask", "phonetail", "consigneephone", "consigneemobile", "phoneend", "收件人尾号"],
    eta: ["etatext", "expecttime", "estimateddeliverytime", "promisetime", "预计送达"],
    pickedAt: ["signtime", "signedtime", "pickedat", "finishtime"],
    traceKeys: ["traces", "tracelist", "tracklist", "logisticsdetaillist", "logisticsnodes", "routelist", "details", "progresslist", "steps", "routes", "transitstepinfo", "ordertrack", "traceinfolist"],
    traceText: ["content", "desc", "description", "message", "context", "tracetext", "statusdesc", "operemark", "text", "info", "opetitle"],
    traceTime: ["time", "operatetime", "accepttime", "timestr", "statustime", "opetime"],
    parts: ["waybillinfo", "expressinfo", "logisticsinfo", "logisticsdetail", "deliveryinfo", "packageinfo", "stationinfo", "pickupinfo", "consigneeinfo", "receiverinfo", "iteminfo", "productinfo", "goodsinfo", "skuinfo", "shopinfo", "traceinfo"],
    operations: ["operemark", "opetitle", "opetime"],
  };
  // END GENERATED SHIPMENT FIELDS
  const fields = ['status','code','courier','title','shop','location','address','phone','eta','pickedAt'];
  function str(value) {
    if (typeof value === 'number' || typeof value === 'string') return String(value).trim().slice(0, 500);
    return '';
  }
  function find(obj, keys) {
    for (const key of keys) if (str(obj[key])) return str(obj[key]);
    return '';
  }
  function privacy(s) {
    return s.replace(/(^|[^\d])1[3-9]\d{5}(\d{4})(?!\d)/g, '$1尾号$2')
      .replace(/1\d{2}\*{4}(\d{4})/g, '尾号$1');
  }
  function match(text, re) { return (text.match(re) || [])[1] || ''; }
  // BEGIN GENERATED RECIPIENT PATTERNS
  const recipient = /(?:收件人|收货人|收件方|收货方|收方|收件|收货|您的|预留)(?:的)?(?:联系)?(?:手机(?:号码?)?|电话)?[：:为 \t]*(?:1[0-9]{2}(?:\*{4}|[0-9]{4})|(?:尾号|尾数|后四位|后4位)[：:为 \t]*)([0-9]{4})(?![0-9])/;
  const otherContact = /快递员|派件|派送员|配送员|送货员|取件员|小哥|师傅|快递电话|物流电话|寄件人|发件人|商家|客服|咨询|联系|投诉|服务电话|站点电话|驿站电话|网点电话|联系电话|代收人|值班|绑定手机|注册手机|账号手机|订单号|运单号|快递单号/;
  const tailLabel = /(?:尾号|尾数|手机(?:号码?)?后(?:四|4)位)[：:为 \t]*([0-9]{4})(?![0-9])/;
  // END GENERATED RECIPIENT PATTERNS
  function traceTail(text) {
    const explicit = match(text, recipient);
    if (explicit) return explicit;
    for (const part of text.split(/[，,。;；\n]/)) {
      if (otherContact.test(part)) continue;
      const tail = match(part, tailLabel);
      if (tail) return tail;
    }
    return '';
  }
  function canonical(obj) {
    const out = Object.create(null);
    for (const name of Object.keys(obj)) out[name.toLowerCase().replace(/_/g,'')] = obj[name];
    return out;
  }
  function mergeParts(raw) {
    const obj = canonical(raw);
    const parts = keys.parts.map(k => obj[k]).filter(v => v && typeof v === 'object' && !Array.isArray(v)).map(canonical);
    // Only siblings belonging to a single explicit waybill may supply data.
    const waybills = new Set([obj, ...parts].flatMap(p => keys.tracking.map(k => str(p[k]).replace(/\s/g,'').toUpperCase()).filter(valid)));
    if (waybills.size !== 1) return null;
    for (const part of parts) {
      for (const name of Object.keys(part)) if (!obj[name]) obj[name] = part[name];
    }
    return {obj, no:waybills.values().next().value};
  }
  function latest(events) {
    const list = [...new Set(events)];
    if (list.every(t => /^\d{4}-\d\d-\d\d[ T]\d\d:\d\d:\d\d/.test(t))) {
      list.sort((a,b) => b.slice(0,19).replace('T',' ').localeCompare(a.slice(0,19).replace('T',' ')));
    }
    return list.slice(0,100);
  }
  function traceList(obj) {
    for (const name of keys.traceKeys) {
      let values = obj[name];
      if (!values || typeof values !== 'object') continue;
      if (!Array.isArray(values)) values = canonical(values).transitstepinfo;
      if (!Array.isArray(values)) continue;
      const rows = values.slice(0,100).filter(Boolean).map(t => {
        const item = typeof t === 'object' ? canonical(t) : {};
        const d = str(t) || find(item,keys.traceText);
        return d ? privacy((find(item,keys.traceTime) + ' ' + d).trim()).slice(0,500) : '';
      }).filter(Boolean);
      if (rows.length) return latest(rows);
    }
    const event = find(obj, ['operemark','opetitle']);
    return event ? [privacy((str(obj.opetime)+' '+event).trim()).slice(0,500)] : [];
  }
  function addRow(out, row) {
    const existing = out.find(r=>r.tracking === row.tracking);
    if (!existing) { out.push(row); return; }
    existing.traces = latest(existing.traces.concat(row.traces));
    for (const field of fields) if (!existing[field]) existing[field] = row[field];
  }
  function valid(no) { return /^[a-z0-9][a-z0-9_-]{5,63}$/i.test(no) && /\d/.test(no); }
  // Only explicit signed-in buyer metadata is eligible for account fallback.
  // Neither the full nickname nor an account phone crosses into native code.
  function profileOf(node, profile) {
    if (!profile) return;
    for (const name of ['currentUser','buyerInfo','loginUser','loginUserInfo','accountInfo','buyerProfile','currentMember']) {
      const info = node[name];
      if (!info || typeof info !== 'object' || Array.isArray(info)) continue;
      const phone = find(info,['boundMobile','bindMobile','mobileMask','maskedMobile','bindPhone','accountMobile','mobileTail']);
      const match = phone.replace(/\s/g,'').match(/^(?:1\d{2}(?:\*{4}|\d{4})|尾号)?(\d{4})$/);
      if (match && !profile.tail) profile.tail = match[1];
      const nick = find(info,['nickName','buyerNick','nickname','nick','displayName']);
      if (!profile.nick && /^[\u3400-\u9fffA-Za-z0-9_.*-]{1,60}$/.test(nick) && !/^\d+$/.test(nick)) {
        profile.nick = nick[0] + '***' + (nick.length > 2 ? nick.slice(-1) : '');
      }
    }
  }
  function unpack(value, out, depth, seen, profile) {
    if (!value || typeof value !== 'object' || depth > 15 || seen.count++ > 10000 || out.length >= 200) return;
    if (Array.isArray(value)) {
      for (const entry of value) unpack(entry, out, depth + 1, seen, profile);
      return;
    }
    profileOf(value, profile);
    const data = mergeParts(value);
    if (data) {
      const {obj, no} = data;
      const row = {tracking:no, traces:traceList(obj)};
      for (const name of fields) row[name] = privacy(find(obj, keys[name]));
      row.phone = match(row.phone, /(?:尾号|^)([0-9]{4})$/);
      if ((row.status && !/^\d+$/.test(row.status)) || row.traces.length || row.code) addRow(out,row);
    }
    for (const child of Object.values(value)) unpack(child, out, depth + 1, seen, profile);
  }
  function tracePrivacy(line) {
    // An unlabelled mobile in a scan may be the driver or a shop. Recipient
    // extraction runs against the original on-device text. Do not create new
    // “尾号” labels which downstream readers would interpret as recipient data.
    return line.replace(/(^|[^\d])1[3-9]\d{5}\d{4}(?!\d)/g,'$1（电话已隐藏）')
      .replace(/1\d{2}\*{4}\d{4}/g,'（电话已隐藏）');
  }
  function parseVisible(text, out) {
    const rows = text.slice(0,250000).replace(/[\u200b\u200c\u200d\ufeff]/g, '').split(/\n/).map(s => s.trim()).filter(Boolean);
    const label = /(?:运单号(?:码)?|快递单号|物流单号|配送单号|包裹单号|快递编号)[：:\s]*([A-Za-z0-9][A-Za-z0-9_-]{5,63})/;
    const indices = [];
    rows.forEach((line, i) => { if (label.test(line + ' ' + (rows[i+1] || ''))) {
      if (label.test(line) || /(?:运单号(?:码)?|快递单号|物流单号|配送单号|包裹单号|快递编号)/.test(line)) indices.push(i);
    } });
    for (let n = 0; n < indices.length && out.length < 200; n++) {
      const i = indices[n], start = indices.length === 1 ? Math.max(0, i - 60) : i;
      const block = rows.slice(start, Math.min(indices[n+1] || rows.length, i + 100)).map(tracePrivacy);
      const source = block.join('\n');
      // Inspect role labels before replacing phone numbers with tail text.
      // Converting an unlabelled courier number to “尾号” would invent a recipient.
      const recipientText = rows.slice(start,Math.min(indices[n+1]||rows.length,i+100)).join('\n');
      const no = match(rows[i] + ' ' + (rows[i+1] || ''), label).toUpperCase();
      if (!valid(no)) continue;
      const status = match(source, /(本人已签收|收件人已签收|已取走|取件成功|已取件|待取件|已入柜|已入库|已签收|派送中|运输中|已揽收|已发货|派送途中|已收寄|已揽件|待签收|已送达|已出库|已入站|妥投)/);
      const code = match(source, /(?:取件码|提货码|取货码|开柜码)[：:\s为是]*([0-9A-Za-z_-]{1,20})(?![\w-])/);
      const traces = block.filter(v => /驿站代收|凭码取件|已入柜|已存放|完成取件|已成功取件|已从.{1,20}取出|已取件|待取件|签收|揽收|派送|运输|离开|发往|已到达|已取走|取件成功|已放入|已投递|转运中心|快递员已取件|代收点|签收人|已揽件|已出库|暂存|保管|收费/.test(v))
        .map(v => v.slice(0,500)).slice(0,100);
      // A short headline often repeats the first event. Preserve the actual
      // event as the newest trace for completed pickup vs. station custody.
      if (traces[0] === status && traces.length > 1 && /完成取件|取件成功|已取走|已成功取件|已从.{1,20}取出|本人已签收|驿站代收|凭码取件/.test(traces[1])) traces.shift();
      if (!status && !code && traces.length === 0) continue;
      addRow(out,{tracking:no, status, code, traces,
        courier:match(source, /(顺丰速运|京东物流|京东快递|邮政快递包裹|中通快递|圆通速递|极兔速递|韵达快递|申通快递|德邦快递|中国邮政|菜鸟速递|菜鸟直送|京东快运|中通速递|韵达速递|圆通快递|极兔快递|顺丰快递|京东配送|邮政快递|EMS)/),
        title:match(source, /(?:商品(?:名称|名)?|宝贝名称)[：:]\s*([^\n]{1,120})/),
        shop:match(source, /店铺名称[：:]\s*([^\n]{1,60})/),
        location:match(source, /(?:取件地点|自提点|驿站名称|代收点|已放入|已存放在|当前位置)[：:\s【]*([^】。\n，,；]{2,80})/),
        address:match(source, /(?:取件地址|驿站地址|自提地址)[：:]\s*([^\n]{1,150})/),
        phone:traceTail(recipientText),eta:match(source, /(预计[^\n，。]{1,32})/),pickedAt:''});
    }
  }
  function readDoc(doc, out, profile) {
    if (doc.querySelector('input[type="password"]')) return;
    const initial = /^(?:window\.)?(?:__INITIAL_STATE__|__PRELOADED_STATE__|__INIT_DATA__|__NEXT_DATA__|__INITIAL_DATA__|__REDUX_STATE__)\s*=\s*([\[{][\s\S]*[\]}])\s*;?\s*$/;
    for (const script of Array.from(doc.querySelectorAll('script:not([src])')).slice(0,60)) {
      if (script.textContent.length > 3000000) continue;
      const source = script.textContent.trim();
      const literal = /^(?:application\/json|application\/ld\+json)$/i.test(script.type || '') || script.id === '__NEXT_DATA__'
        ? source : match(source,initial);
      if (literal) try { unpack(JSON.parse(literal), out, 0, {count:0}, profile); } catch (_) {}
    }
    const text = bodyText(doc);
    if (profile && !profile.tail) {
      profile.tail = match(privacy(text.slice(0, 250000)), /(?:绑定手机(?:号码?)?|账号手机)[：:\s]*(?:尾号)?(\d{4})(?!\d)/);
    }
    parseVisible(text, out);
  }
  // Mobile logistics detail cards sometimes render a waybill as an accessible
  // label and a copy control, without a visible text node. Keep only relevant
  // labels in the rendered order. Ignore all inputs and hidden templates.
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
  function deliveryLabels(doc) {
    if (!doc.body || !doc.body.querySelectorAll) return [];
    const result = [];
    const allow = /快递单号|运单号|物流单号|配送单号|包裹单号|快递编号|快递公司|包裹状态|签收|揽收|运输中|派送|代收|驿站|自提点|取件|取货码|提货码|入柜|已取走|已投递|已送达|已揽件|已收寄|预计送达|收件人尾号|取出|韵达|中通|顺丰|邮政|京东物流|京东快递|圆通|申通|极兔|德邦|菜鸟速递/;
    for (const el of Array.from(doc.body.querySelectorAll('[aria-label]')).slice(0,600)) {
      if (el.closest('form,input,textarea,select,script,style,template,[contenteditable=true],[hidden],[aria-hidden=true]')) continue;
      const label = carrierLabel(el.getAttribute('aria-label'));
      if (!label || label.length > 500 || !allow.test(label) ||
          /口令|密码|验证码|收货地址|复制地址|登录|支付密码|https?:\/\/|cookie|token|session/i.test(label)) continue;
      if (!el.getClientRects().length) continue;
      const css = getComputedStyle(el);
      if (css.display === 'none' || css.visibility !== 'visible' || css.opacity === '0') continue;
      if (!result.includes(label)) result.push(label);
    }
    return result;
  }
  function bodyText(doc) {
    if (!doc.body) return '';
    if (doc === document) {
      let text = (doc.body.innerText || '').slice(0,250000);
      if (!/运单号|快递单号|物流单号|配送单号|包裹单号/.test(text) && doc.body.querySelectorAll) {
        // Native commerce pages may render the visible waybill inside web
        // components. Only walk open roots, never login or cross-origin frames.
        const roots = [doc.body];
        for (let i = 0; i < roots.length && i < 24 && text.length < 250000; i++) {
          for (const el of Array.from(roots[i].querySelectorAll('*')).slice(0,2500)) {
            if (el.shadowRoot && el.getClientRects().length && !el.shadowRoot.querySelector('form,input,textarea')) {
              roots.push(el.shadowRoot);
              for (const child of el.shadowRoot.children) {
                if (child.getClientRects().length && child.innerText) text += '\n' + child.innerText;
              }
            }
          }
        }
      }
      if (/(^|\.)(?:taobao|tmall|jd|yangkeduo|pinduoduo|1688|douyin|jinritemai)\.com$/.test(location.hostname || '') &&
          !doc.querySelector('input[type=password]')) {
        const labels = deliveryLabels(doc);
        // Prefer an explicit semantic label with a number. A generic copy
        // button that merely says "快递单号" is never evidence of a shipment.
        const shipmentNo = /(?:运单号(?:码)?|快递单号|物流单号|配送单号|包裹单号|快递编号)[：:\s]*([A-Za-z0-9][A-Za-z0-9_-]{5,63})/;
        if (labels.some(s=>shipmentNo.test(s)) && !shipmentNo.test(text)) {
          text = labels.join('\n') + '\n' + text;
        }
      }
      text = text.slice(0,250000).replace(/[\u200b\u200c\u200d\ufeff]/g, '');
      return pddWaybill(text) || text;
    }
    // The detached DOM from an official HTML response has no layout. Exclude
    // non-display nodes before reading its text, including all executable code.
    if (!doc.body.cloneNode) return (doc.body.textContent || '').slice(0,250000);
    const body = doc.body.cloneNode(true);
    body.querySelectorAll('script, style, noscript, template, form, textarea, [hidden]').forEach(el => el.remove());
    body.querySelectorAll('br,li,p,div,tr').forEach(el => el.after('\n'));
    return (body.textContent || '').slice(0,250000);
  }
  function gate(doc, text) {
    if (verificationThrottled(text) || /请完成安全验证|滑块验证|访问过于频繁|请进行验证|请拖动滑块|网络环境存在风险/.test(text)) return 'captcha';
    if (doc.querySelector('input[type="password"]') ||
        /请先登录|登录后查看|请登录后|登录后继续|登录后可继续|登录已失效|手机号登录|账号密码登录|扫码登录/.test(text)) return 'login_required';
    return '';
  }
  if (typeof document === 'undefined') return {parseVisible, unpack, traceTail};
  if (visibleLoginFrame(document)) return 'login_required';
  const body = bodyText(document);
  const stop = gate(document,body);
  if (stop) return stop;
  if (deny.test(location.hostname + location.pathname)) return 'login_required';
  const verified = /全部订单|我的订单|待收货|已买到的宝贝|订单中心|订单详情|物流详情|运单号|快递单号|物流单号|配送单号|包裹单号|查看物流|查物流|跟踪包裹/.test(body);
  const state = {verified, rows:[], done:false, profile:{nick:'',tail:''}, failure:''};
  window[marker] = state;
  if (!verified) { state.done = true; return 'unrecognized'; }
  readDoc(document, state.rows, state.profile);
  // When the native sign-in view already rendered verifiable buyer rows,
  // snapshot them now. The scheduled per-account refresh performs the network
  // verification in its own WebKit store, after the user confirms the binding.
  if (typeof expressHubBindingPreview !== 'undefined' && expressHubBindingPreview === true) {
    state.done = true;
    return 'reading';
  }
  // Same-origin, read-only logistics links exposed by the official page.
  // Signed pages can run their own scripts normally. Do not guess or forge signatures.
  const urls = new Set();
  // Use only the official read-only order route that this browser just opened.
  // Scripts/iframes that handle login, payment and challenges are never replayed.
  const listRoute = /(?:^|\/)(?:orders?\.html?|orderlist_merge\.shtml|list_bought_items\.htm|buyer-order-list\.html|olist\.htm|buyer_order_list\.htm|list\.action)$/i;
  let proof = '';
  try {
    const u = new URL(location.href);
    if (u.protocol === 'https:' && !u.username && !u.password && !u.search &&
        listRoute.test(u.pathname) && !deny.test(u.href) && !mutation.test(u.href)) {
      u.hash = '';
      proof = u.href;
      urls.add(proof);
    }
  } catch (_) {}
  for (const a of document.querySelectorAll('a[href]')) {
    if (!/查看物流|查物流|物流详情|跟踪包裹|物流跟踪|订单跟踪/.test(a.innerText || '')) continue;
    try {
      const u = new URL(a.href, location.href);
      if (u.origin !== location.origin || u.protocol !== 'https:' || u.username || u.password || mutation.test(u.href) || deny.test(u.href)) continue;
      const path = decodeURIComponent(u.pathname);
      if (path.includes('%') || mutation.test(path) || deny.test(path) || mutation.test(decodeURIComponent(u.search))) continue;
      if (Array.from(u.searchParams.keys()).some(k => privateArgument.test(k))) continue;
      if (!/logistic|express|waybill|track|delivery|shipment|order.*detail/i.test(path)) continue;
      if (u.href !== location.href) urls.add(u.href);
    } catch (_) {}
  }
  // Fetch only URL paths linked by this authenticated page. Links, query strings
  // and HTML never cross the JS boundary.
  const requests = Array.from(urls).slice(0,24);
  async function next() {
    while (requests.length && !state.failure) {
      const target = requests.shift();
      try {
        const res = await fetch(target, {method:'GET', credentials:'same-origin', redirect:'error', cache:'no-store'});
        if (res.status === 401) { state.failure = 'login_required'; break; }
        if (res.status === 403) { state.failure = 'captcha'; break; }
        if (!res.ok || Number(res.headers.get('content-length')) > 3000000) {
          if (target === proof) state.failure = 'network';
          continue;
        }
        const text = await res.text();
        if (!text.trim() || text.length > 3000000) {
          if (target === proof) state.failure = 'network';
          continue;
        }
        if (/^\s*[\[{]/.test(text)) {
          const json = JSON.parse(text);
          if (target === proof && /FAIL_SYS_SESSION_EXPIRED|NOT_LOGIN/.test(String(json.ret || json.code || ''))) {
            state.failure = 'login_required'; break;
          }
          if (target === proof && /FAIL_SYS_USER_VALIDATE/.test(String(json.ret || json.code || ''))) {
            state.failure = 'captcha'; break;
          }
          unpack(json, state.rows, 0, {count:0}, state.profile);
        } else {
          const page = new DOMParser().parseFromString(text, 'text/html');
          const blocked = gate(page,bodyText(page));
          if (blocked) { state.failure = blocked; break; }
          readDoc(page, state.rows, state.profile);
        }
      } catch (_) {
        // An unverified list response cannot validate even a previously rendered order.
        if (target === proof) state.failure = 'network';
      }
    }
  }
  Promise.all([next(), next()]).finally(() => { state.done = true; });
  return 'reading';
})()
