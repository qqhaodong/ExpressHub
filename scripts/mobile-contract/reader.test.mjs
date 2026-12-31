import { readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

const read = name => readFileSync(new URL(name,import.meta.url),'utf8');
const script = read('web/reader.js');
const reader = runInNewContext(script);
test('只读取有单号的物流业务对象，屏蔽完整电话号码和订单号', () => {
  const data = JSON.parse(read('tests/logistics.json'));
  const out = [];
  reader.unpack(data, out, 0, {count:0});
  assert.equal(out.length,3);
  assert.equal(out[0].phone,'0037');
  assert.equal(out[1].phone,'1111');
  assert.equal(out[0].code,'8-123');
  assert.ok(!JSON.stringify(out).includes('1381234'));
});
test('官方页面只识别明示的运单号和状态', () => {
  const out = [];
  reader.parseVisible('订单详情\n订单号：12345678\n待收货', out);
  assert.equal(out.length,0);
  reader.parseVisible('订单详情\n京东物流\n运单号：JD0013377\n已签收\n驿站代收\n取件码：8-123\n尾号：0037', out);
  assert.equal(out.length,1);
  assert.equal(out[0].courier,'京东物流');
  assert.equal(out[0].tracking,'JD0013377');
  assert.equal(out[0].code,'8-123');
  assert.equal(out[0].phone,'0037');
});
test('登录页及验证页不抓取内容', () => {
  for(const [host, body, expected] of [['passport.jd.com','登录','login_required'],['wqs.jd.com','请完成安全验证','captcha']]){
    const environment = {document:{body:{innerText:body},querySelector(){return null;}},location:{hostname:host, pathname:'/'}};
    assert.equal(runInNewContext(script,environment),expected);
  }
});
test('仅访问本页明确提供的同源只读物流链接',async()=>{
  const origin = 'https://wqs.jd.com', sent=[];
  const links=['/track/detail?a=1','/track/delete?a=1','https://remote.invalid/track/detail','/pay/order'];
  const data = read('tests/logistics.json');
  const environment = {URL,window:{},location:{origin,href:origin+'/order/list',hostname:'wqs.jd.com', pathname:'/order/list'},
    document:{body:{innerText:'我的订单'},querySelector(){return null;},
      querySelectorAll(s){return s==='a[href]' ? links.map(href=>({href,innerText:'查看物流'})):[];}},
    async fetch(url, options) {sent.push([url,options.method]);return {ok:true,headers:{get:()=>null},text:async()=>data};}};
  assert.equal(runInNewContext(script,environment),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(sent,[[origin+'/track/detail?a=1','GET']]);
  const got=JSON.parse(runInNewContext(read('web/result.js'),environment));
  assert.equal(got.rows.length,3);
  assert.ok(!JSON.stringify(got).includes('/track/'));
});

test('订单轻量复核只提取当前买家脱敏昵称和绑定尾号',async()=>{
  const origin='https://wqs.jd.com', requests=[];
  const pathname='/order/orderlist_merge.shtml';
  const json={buyerInfo:{nickName:'测试用户',bindMobile:'13812349876'},
    sellerInfo:{nickName:'卖家信息',mobileMask:'139****2233'},receiverMobile:'13812348765',
    userId:'private-id',waybillNo:'JD123456',logisticsStatusDesc:'运输中'};
  const environment={URL,window:{},location:{origin,href:origin+pathname,hostname:'wqs.jd.com',pathname},
    document:{body:{innerText:'我的订单'},querySelector(){return null;},querySelectorAll(){return [];}},
    async fetch(url,opts){requests.push([url,opts.method,opts.redirect]);return {
      ok:true,status:200,headers:{get:()=>null},text:async()=>JSON.stringify(json)};}};
  assert.equal(runInNewContext(script,environment),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  const text=runInNewContext(read('web/result.js'),environment), result=JSON.parse(text);
  assert.deepEqual(requests,[[origin+pathname,'GET','error']]);
  assert.equal(result.boundTail,'9876');
  assert.equal(result.maskedNick,'测***户');
  assert.equal(result.rows[0].phone,'8765');
  assert.doesNotMatch(text,/测试用户|卖家信息|private-id|1381234|2233/);
});
test('复核发现登录过期或风控时停止，不能把旧页面当作新数据',async()=>{
  for (const [status,expected] of [[401,'login_required'],[403,'captcha']]) {
    const origin='https://mobile.pinduoduo.com',pathname='/orders.html';
    const environment={URL,window:{},location:{origin,hostname:'mobile.pinduoduo.com',href:origin+pathname,pathname},
      document:{body:{innerText:'我的订单\n运单号：JD1234501\n已入柜'},querySelector(){return null;},querySelectorAll(){return [];}},
      async fetch(){return {ok:false,status};}};
    runInNewContext(script,environment);
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(runInNewContext(read('web/result.js'),environment), expected);
  }
});

test('收件人尾号优先，排除快递员和站点电话',()=>{
  for (const [text,tail] of JSON.parse(read('tests/rules.json')).recipient) {
    assert.equal(reader.traceTail(text),tail,text);
  }
  const rows = [];
  reader.parseVisible('物流详情\n运单号：JD1000293\n派送中\n快递员电话 13912340123\n收件人电话 13812340037',rows);
  assert.equal(rows[0].phone,'0037');
  assert.doesNotMatch(JSON.stringify(rows),/1391234|1381234/);
});

test('订单复核遇到登录 HTML、验证码或服务故障时不复用上屏包裹',async()=>{
  for (const [response,expected] of [['请登录后查看订单','login_required'],['请完成安全验证','captcha'],['','network']]) {
    const origin='https://shop.invalid',pathname='/orders.html';
    const environment={URL,window:{},location:{origin,hostname:'shop.invalid',href:origin+pathname,pathname},
      document:{body:{innerText:'我的订单\n快递单号：SF111222\n派送中'},querySelector(){return null;},querySelectorAll(){return [];}},
      DOMParser:class {parseFromString(html) {return {body:{textContent:html},querySelector(){return null;},querySelectorAll(){return [];}}}},
      async fetch(){return {ok:!!response,status:response?200:503,headers:{get:()=>null},text:async()=>response};}};
    assert.equal(runInNewContext(script,environment),'reading');
    await new Promise(resolve=>setImmediate(resolve));
    assert.equal(runInNewContext(read('web/result.js'),environment), expected);
  }
});

test('分单不串码、轨迹按时间倒序、只处理有明确物流证据的运单',()=>{
  const rows = [];
  reader.unpack(JSON.parse(read('tests/shipments.json')), rows, 0, {count:0});
  const by = id => rows.find(r => r.tracking===id);
  assert.equal(rows.length,6);
  assert.equal(by('YT700001').courier,'圆通速递');
  assert.match(by('YT700001').traces[0],/^2026-12-30.*驿站代收/);
  assert.equal(by('SF700002').phone,'5678');
  assert.equal(by('SF700002').title,'组合包裹乙');
  assert.equal(by('SF700002').status,'派送中');
  assert.match(by('JD700003').traces[0],/本人已签收/);
  assert.equal(by('JD700003').traces.length,2);
  assert.equal(by('JD700004').traces.length,1);
  assert.equal(by('ST700005').code,'');
  assert.equal(by('ST700006').code,'Z-9');
  assert.doesNotMatch(JSON.stringify(rows),/4070301|OTHER|NOT-A|13912345|13823450/);
});

test('页面摘要与取件码按单号合并，只读纯 JSON 状态，不执行脚本文本',async()=>{
  const origin='https://shop.invalid',pathname='/order/detail';
  const scripts=[
    {textContent:'window.__INITIAL_STATE__ = {"waybillCode":"JD991138","skuName":"随单附送配件","statusName":"运输中"};'},
    {textContent:'window.__INITIAL_STATE__ = {"waybillCode":"SF888991","statusName":"已发货"}; window.changed=true;'},
    {textContent:'window.OTHER_STATE = {"waybillCode":"SF888992","statusName":"已发货"};'},
  ];
  const environment={URL,window:{},location:{origin,hostname:'shop.invalid',href:origin+pathname,pathname},
    document:{body:{innerText:'物流详情\n运单号：jd991138\n已入柜\n取件码：A-123\n收件人电话：139****0038'},
      querySelector(){return null;},querySelectorAll(s){return s.startsWith('script')?scripts:[];}}};
  assert.equal(runInNewContext(script,environment),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  const result=JSON.parse(runInNewContext(read('web/result.js'),environment));
  assert.equal(result.rows.length,1);
  assert.equal(result.rows[0].tracking,'JD991138');
  assert.equal(result.rows[0].title,'随单附送配件');
  assert.equal(result.rows[0].code,'A-123');
  assert.equal(result.rows[0].phone,'0038');
  assert.equal(environment.window.changed,undefined);
});
test('物流详情里明确的十一位单号保留，联系电话仅保留尾号',()=>{
  const rows=[];
  reader.parseVisible('物流单号：13800033322\n派送中\n收件人手机：13999888877',rows);
  assert.equal(rows.length,1);
  assert.equal(rows[0].tracking,'13800033322');
  assert.equal(rows[0].phone,'8877');
  assert.doesNotMatch(JSON.stringify(rows),/1399988/);
});
test('明示的物流查看链接也拒绝携带支付、登录、令牌和跳转参数',async()=>{
  const origin='https://shop.invalid',pathname='/order/detail',seen=[];
  const links=['/logistics/detail?returnUrl=bad','/track/detail?token=x','/track/%64elete',
    '/track/detail?buy=1','/track/detail?operation=confirm','/track/detail?orderId=27'];
  const environment={URL,window:{},location:{origin,hostname:'shop.invalid',href:origin+pathname,pathname},
    document:{body:{innerText:'订单详情'},querySelector(){return null;},
      querySelectorAll(s){return s==='a[href]' ? links.map(href=>({href,innerText:'查看物流'})):[];}},
    async fetch(url,options){seen.push(url);return {status:401,ok:false};}};
  runInNewContext(script,environment);
  await new Promise(resolve=>setImmediate(resolve));
  assert.deepEqual(seen,[origin+'/track/detail?orderId=27']);
  assert.equal(runInNewContext(read('web/result.js'),environment),'login_required');
});

const router = read('web/route.js');
function rendered(url, body, controls=[]) {
  const style = {visibility:'visible',display:'block',opacity:'1'};
  const env = {URL, location:new URL(url), getComputedStyle:el=>el.style || style,
    document:{querySelector:()=>null,body:{innerText:body,querySelectorAll:()=>controls}}};
  return (action='state',index=0)=>runInNewContext(router+'('+JSON.stringify(action)+','+index+')',env);
}
function button(label, touched, overrides={}) {
  return {innerText:label, getBoundingClientRect:()=>({height:36,width:102}), getClientRects:()=>[1],
    getAttribute:()=>null, closest:()=>null, click:()=>touched.push(label),isConnected:true,children:[],...overrides};
}
test('仅在官方订单列表操作可见且精确命名的待收货与物流按钮',()=>{
  const hits=[], b=label=>button(label,hits);
  const tab=b('待收货'), track=b('查看物流'), buttons=[tab,b('确认收货'),b('退货'),b('确认收货 查看物流'),
    button('查看物流',hits,{children:[track]}),track,b('查看物流详情'),b('删除订单')];
  const route = rendered('https://h5.m.taobao.com/awp/mtb/olist.htm','我的订单 待收货 待发货 查看物流',buttons);
  assert.equal(route(),'list:1:2');
  assert.equal(route('filter'),'filtered');
  assert.equal(route('detail',1),'opened');
  assert.equal(route('detail',2),'blocked');
  assert.equal(route('detail',-1),'blocked');
  assert.equal(route('confirm'),'blocked');
  assert.deepEqual(hits,['待收货','查看物流详情']);
});
test('非订单页面、跨站链接、账号验证、禁用按钮、付款和退款路径均禁止跳转',()=>{
  const hits=[], c=button('查看物流',hits);
  for (const path of ['https://h5.m.taobao.com.attacker.invalid/awp/mtb/olist.htm',
    'https://o.m.jd.com/payment/checkout','http://h5.m.taobao.com/awp/mtb/olist.htm',
    'https://h5.m.taobao.com/pay/confirm','https://h5.m.taobao.com/account/']) {
    assert.notEqual(rendered(path,'待收货 已发货 我的订单',[c])('detail'),'opened');
  }
  const tb='https://h5.m.taobao.com/awp/mtb/olist.htm';
  for(const text of ['请重新登录','请完成安全验证','滑块验证','访问过于频繁']){
    assert.notEqual(rendered(tb,'我的订单 '+text,[c])('detail'),'opened');
  }
  const controls=[button('查看物流',hits,{isConnected:false}),button('查看物流',hits,{closest:()=>({})}),
    button('查看物流',hits,{getAttribute:()=> '确认收货'}),
    button('查看物流',hits,{style:{visibility:'hidden'}}),
    ...['https://example.invalid/detail','https://h5.m.taobao.com/track/confirm','javascript:void(0)',
      'https://m.taobao.com/order/submit'].map(href=>button('查看物流',hits,
      {closest:s=>s==='a[href]'? {href}:null}))];
  assert.equal(rendered(tb,'我的订单 待收货',controls)('detail'),'blocked');
  assert.deepEqual(hits,[]);
});
test('最新活动明确完成取件时不能因为旧的代收轨迹而误报',()=>{
  const out=[];
  reader.parseVisible('物流详情\n快递单号：QA90281574\n已签收\n您已在自提点完成取件\n驿站代收，请凭码取件',out);
  assert.equal(out.length,1);
  assert.match(out[0].traces[0],/完成取件/);
});

test('淘宝可访问标签有运单号，正文只有物流进度，提取后遵守历史基线', async()=>{
  const element=(label,hidden=false)=>({getAttribute:k=>k==='aria-label'?label:null,closest:()=>null,getClientRects:()=>hidden?[]:[{}]});
  const labels=[element('快递单号：TEST39204000'),element('快递单号：TESTHIDDEN81',true),element('申通快递'),
    element('已签收'),element('您已在服务点完成取件'),element('收货地址：不应出现在轨迹中'),
    element('验证码000000，取件码：X绝不提取'),element('复制快递单号')];
  const env={window:{},URL,getComputedStyle:()=>({display:'block',visibility:'visible',opacity:'1'}),
    location:new URL('https://pages-g.m.taobao.com/logistics/details'),
    document:{body:{innerText:'物流进度\n已签收\n驿站代收',querySelectorAll:q=>q==='[aria-label]'?labels:[]},
      querySelectorAll:()=>[],querySelector:()=>null}};
  assert.equal(runInNewContext(router+"('state',0)",env),'detail');
  assert.equal(runInNewContext(script,env),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  const result=JSON.parse(runInNewContext(read('web/result.js'),env));
  assert.equal(result.rows.length,1);
  const p=result.rows[0];
  assert.equal(p.tracking,'TEST39204000');
  assert.equal(p.courier,'申通快递');
  assert.equal(p.status,'已签收');
  assert.equal(p.code,'');
  assert.match(p.traces[0],/完成取件/);
  assert.doesNotMatch(JSON.stringify(result),/收货地址|验证码|不应出现|TESTHIDDEN/);
});
test('京东的移动端官方列表只在已确认的路径上启用',()=>{
  const hits=[], tabs=[button('待收货',hits),button('查看物流',hits)];
  const list=rendered('https://o.m.jd.com/list','我的订单 待付款 待收货',tabs);
  assert.equal(list(),'list:1:1');
  const wrong=rendered('https://o.m.jd.com/refund/list','我的订单 待付款 待收货',tabs);
  assert.notEqual(wrong('detail'),'opened');
  assert.deepEqual(hits,[]);
});

test('京东移动页保留有文字装饰的待收货控件，隐藏装饰本身不可被点选',()=>{
  const hits=[], url='https://o.m.jd.com/list';
  const decoration=button('待收货',hits,{closest:s=>s.includes('aria-hidden')?{}:null});
  const parent=button('待收货',hits,{children:[decoration],getAttribute:key=>key==='aria-selected'?'true':null});
  const order=rendered(url,'全部  待付款 待收货 已完成 已取消 没有相关订单',[decoration,parent]);
  assert.equal(order('filter'),'filtered');
  assert.equal(order('state'),'empty');
  assert.match(order('summary'),/^metrics:1:0:1100[01]{3}000[01]$/);
  assert.equal(order('detail'),'blocked');
  const failed=rendered(url,'我的订单 待付款 暂无订单 待收货 页面加载失败',[parent]);
  assert.equal(failed('summary'),'network');
  assert.equal(failed('state'),'network');
  assert.equal(rendered(url,'我的订单 待付款 待收货 已取消',[parent])('state'),'list:1:0');
  assert.deepEqual(hits,['待收货']);
});

test('淘宝承运公司组合标签只取明确单号，订单号、售后编号和隐私输入均排除',async()=>{
  const accessible=s=>({getAttribute:key=>key==='aria-label'?s:null,closest:()=>null,getClientRects:()=>[{}]});
  for(const [value,want] of [
    ['中通快递，单号：TEST400001','TEST400001'],['顺丰速运 单号 SF400002','SF400002'],
    ['京东物流 订单号：ORDER400003',''],['快递公司 退款单号：ORDER400004',''],
    ['运费订单号：ORDER400005',''],['快递 售后单号：ORDER400006',''],
    ['验 证 码',''],['快递 单号 TESTONLY',''],['复制快递单号','']]){
    const labels=[value,'已签收','您已在服务点完成取件','复制快递单号'].map(accessible);
    const env={URL,window:{},location:new URL('https://pages-g.m.taobao.com/logistics/detail'),
      getComputedStyle:()=>({visibility:'visible',display:'block',opacity:'1'}),
      document:{querySelector:()=>null,querySelectorAll:()=>[],body:{innerText:'物流详情\n已签收\n驿站代收',
        querySelectorAll:q=>q==='[aria-label]'?labels:[]}}};
    assert.equal(runInNewContext(router+"('state',0)",env),want?'detail':'loading');
    assert.equal(runInNewContext(script,env),'reading');
    await new Promise(resolve=>setImmediate(resolve));
    const rows=JSON.parse(runInNewContext(read('web/result.js'),env)).rows;
    assert.equal(rows.length,want?1:0);
    if(want) {
      assert.equal(rows[0].tracking,want);
      assert.match(rows[0].traces[0],/完成取件/);
    }
  }
});

test('只在无遮挡且文案精确的移动订单控件上发送触摸事件',()=>{
  const hits=[];
  const target=button('待收货',hits,{getBoundingClientRect:()=>({width:80,height:24,left:0,top:0}),
      dispatchEvent:e=>hits.push(e.type),contains:()=>false});
  const overlay=button('确认收货',hits,{contains:()=>false});
  const env={URL,window:{innerWidth:390,innerHeight:844},scrollX:0,scrollY:0,
    Touch:class {},TouchEvent:class {constructor(t){this.type=t}},
    getComputedStyle:()=>({visibility:'visible',display:'block',opacity:'1'}),
    location:new URL('https://h5.m.taobao.com/awp/mtb/olist.htm'),
    document:{querySelector:()=>null,elementFromPoint:()=>overlay,body:{innerText:'我的订单 待付款 待收货',querySelectorAll:()=>[target]}}};
  const tap=()=>runInNewContext(router+"('tapFilter',0)",env);
  assert.equal(tap(),'blocked');
  assert.deepEqual(hits,[]);
  env.document.elementFromPoint=()=>target;
  assert.equal(tap(),'filtered');
  assert.deepEqual(hits,['touchstart','touchend']);
});

test('拼多多只按已授权物流页的承运人与复制控件识别分行单号',async()=>{
  const page='https://mobile.pinduoduo.com/goods_express.html';
  const ok='快递已到达\n取件码：8-567\n复制\n测试区菜鸟驿站\n顺丰快递\n|\nSF7832100001\n复制\n收货地址\n复制\n已签收\n本站代收点\n快递员电话：13999998888';
  for (const [url,content,expected] of [
    [page,ok,true],
    [page.replace('pinduoduo','yangkeduo'),ok.replace('顺丰快递','京东配送').replace('SF7832100001','JD1234567890'),true],
    [page,ok.replace('顺丰快递','订单号'),false],
    [page,ok.replace('顺丰快递','快递员电话'),false],
    [page,ok.replace('SF7832100001','13912345678'),false],
    [page,ok.replace('SF7832100001','SF783****001'),false],
    [page,ok.replace('SF7832100001\n复制','SF7832100001'),false],
    [page,ok.replace('|','退货单号'),false],
    [page,ok+'\n顺丰速运\nSF7832100002\n复制',false],
    [page.replace('goods_express','personal'),ok,false],
    [page.replace('.com/','.com.invalid/'),ok,false],
    [page.replace('https:','http:'),ok,false],
  ]) {
    const env={window:{},URL,location:new URL(url),document:{body:{innerText:content,querySelectorAll:()=>[]},
      querySelector:()=>null,querySelectorAll:()=>[]}};
    assert.equal(runInNewContext(router+"('state',0)",env),expected?'detail':url.startsWith('http:')?'outside':'loading');
    if(runInNewContext(script,env)==='unrecognized') { assert.equal(expected,false); continue; }
    await new Promise(resolve=>setImmediate(resolve));
    const out=JSON.parse(runInNewContext(read('web/result.js'),env)).rows;
    assert.equal(out.length,expected?1:0);
    if (expected) {
      assert.equal(out[0].tracking,content.includes('京东')?'JD1234567890':'SF7832100001');
      assert.equal(out[0].location,'测试区菜鸟驿站');
      assert.equal(out[0].code,'8-567');
      assert.equal(out[0].phone,'');
      assert.ok(out[0].courier);
      assert.doesNotMatch(JSON.stringify(out),/13999998888/);
    }
  }
});
test('拼多多筛选只按顶部导航，物流只关联当前卡片，不串单或读取多商品订单',()=>{
  const hits=[], nav=button('全部 待付款 待分享 待发货 待收货 待评价',hits);
  const tab=button('待收货',hits,{parentElement:nav});
  const cards=['单件甲','单件乙','两件丙','收件人 13800006666'].flatMap((title,i)=>{
    const parent=button('测试店铺\n待收货\n'+title+'\n规格\n¥12.00\n×1\n'+(i===2?'附加商品\n¥5\n×1\n':'')+'确认收货\n查看物流',hits);
    return [button('待收货',hits,{parentElement:parent,click:()=>hits.push('禁止点击')}),
       button('查看物流',hits,{parentElement:parent})];
  });
  const env = {window:{},URL,location:new URL('https://mobile.pinduoduo.com/orders.html'),
    getComputedStyle:()=>({visibility:'visible',display:'block',opacity:1}),
    document:{querySelector:()=>null,body:{innerText:nav.innerText+' 查看物流',querySelectorAll:()=>[tab,...cards]}}};
  const run=(op,id)=>runInNewContext(router+'('+JSON.stringify(op)+','+id+')',env);
  assert.equal(run('state',0),'list:1:4');
  assert.equal(run('filter',0),'filtered');
  for(const [i,name] of ['单件甲','单件乙',undefined,undefined].entries()){
    assert.equal(run('detail',i),'opened');
    assert.equal(env.window.__expressHubCard?.title,name);
  }
  assert.deepEqual(hits,['待收货','查看物流','查看物流','查看物流','查看物流']);
});

test('1688 登录浮层不能把后面的订单栏目误判为可读状态，不访问登录框内容',()=>{
  const url=new URL('https://air.1688.com/app/ctf-page/trade-order-list/buyer-order-list.html');
  const hits=[], filter=button('待收货',hits);
  const frame={src:'https://login.1688.com/member/signin.htm',getBoundingClientRect:()=>({width:762,height:460}),
    closest:()=>null,get contentDocument(){throw new Error("禁止读取登录框");}};
  const env={URL,window:{},location:url,getComputedStyle:()=>({visibility:'visible',display:'block',opacity:'1'}),
    document:{querySelector:()=>null,querySelectorAll:()=>[],body:{innerText:'全部订单 待付款 待收货 暂无订单',
      querySelectorAll:q=>q==='iframe'?[frame]:[filter]}}};
  const state=()=>runInNewContext(router+"('state',0)",env);
  assert.equal(state(),'login');
  assert.equal(runInNewContext(script,env),'login_required');
  assert.deepEqual(hits,[]);
  frame.getBoundingClientRect=()=>({width:1,height:1});
  assert.equal(state(),'empty');
  frame.getBoundingClientRect=()=>({width:762,height:460});
  frame.src='https://example.invalid/embedded-widget';
  assert.equal(state(),'empty');
});

test('旧取件码和已签收原状态分别保留，未标注收件人的联系电话不生成尾号',async()=>{
  const data='取件码：2-345\n复制\n某某驿站\n圆通快递\n|\nYT8475628199\n复制\n已签收\n快递已签收\n运输中，联系电话 13899880000';
  const env={window:{},URL,location:new URL('https://mobile.pinduoduo.com/goods_express.html'),
    document:{body:{innerText:data,querySelectorAll:()=>[]},querySelector:()=>null,querySelectorAll:()=>[]}};
  assert.equal(runInNewContext(script,env),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  const r=JSON.parse(runInNewContext(read('web/result.js'),env)).rows[0];
  assert.equal(r.status,'已签收');
  assert.equal(r.code,'2-345');
  assert.equal(r.phone,'');
  assert.doesNotMatch(JSON.stringify(r),/尾号0000|13899880000/);
});

test('已验证订单预览不在用户保存账号以前发起额外物流请求',async()=>{
  const sent=[];
  const env={window:{},URL,expressHubBindingPreview:true,location:new URL('https://mobile.pinduoduo.com/orders.html'),
    document:{body:{innerText:'全部订单 待付款 待收货 查看物流',querySelectorAll:()=>[]},
      querySelector:()=>null,querySelectorAll:q=>q==='a[href]'?[{innerText:'查看物流',href:'/goods_express.html'}]:[]},
    async fetch(url){sent.push(url);return {status:401};}};
  assert.equal(runInNewContext(script,env),'reading');
  const initial=JSON.parse(runInNewContext(read('web/result.js'),env));
  assert.equal(initial.verified,true);
  assert.equal(initial.rows.length,0);
  assert.deepEqual(sent,[]);
  env.expressHubBindingPreview=false;
  assert.equal(runInNewContext(script,env),'reading');
  await new Promise(resolve=>setImmediate(resolve));
  assert.ok(sent.length>0);
  assert.equal(runInNewContext(read('web/result.js'),env),'login_required');
});

test('买家页必须有订单行或明确的空列表，仅有导航、加载提示或短信限流时不能绑定',()=>{
  const url='https://air.1688.com/app/ctf-page/trade-order-list/buyer-order-list.html';
  const tab='全部订单 待付款 待发货 待收货 ';
  const e = (body,path=url)=> rendered(path,tab+body)('evidence');
  for (const shell of ['', '加载中，请稍后','搜索订单 请输入订单编号','打开APP','已完成 交易关闭','我的订单(0)']) {
    assert.equal(e(shell),'loading',shell);
  }
  for (const row of ['查看物流','订单编号：2026876355123456 待发货','订单号 123456789000 待收货','交易成功 订单详情']) {
    assert.equal(e(row),'orders',row);
  }
  assert.equal(e('暂无相关订单'),'empty');
  assert.equal(e('请先登录 查看物流'),'login');
  assert.equal(e('滑块验证 查看物流'),'captcha');
  assert.equal(e('订单号：2026876355123456','https://air.1688.com/seller/orders.html'),'outside');
  assert.equal(e('查看物流','https://www.douyin.com/jingxuan'),'outside');
  assert.equal(e('查看物流','https://m.1688.com/'),'outside');
  for (const line of ['获取验证码次数过多，请稍后重试','短信发送过于频繁','发送验证码已达上限','今日获取验证码次数已超限','验证码发送次数过多']) {
    assert.equal(e(line+' 查看物流'),'captcha');
    const env={URL,location:new URL(url),window:{},document:{querySelector:()=>null,querySelectorAll:()=>[],
      body:{innerText:tab+line+' 查看物流',querySelectorAll:()=>[]}}};
    assert.equal(runInNewContext(script,env),'captcha');
  }
});

test('只在买家订单地址识别 1688 的交易状态，绝不点确认收货',()=>{
  const url='https://trade.1688.com/order/buyer_order_list.htm';
  const touched=[], buttons=['待付款','待发货','待确认收货','确认收货','查看物流'].map(t=>button(t,touched));
  const route=rendered(url,'全部订单 待付款 待发货 待确认收货 已发货 查看物流',buttons);
  assert.equal(route('evidence'),'orders');
  assert.equal(route('filter'),'blocked');
  assert.equal(route('detail',0),'opened');
  assert.deepEqual(touched,['查看物流']);
});

test('独立登录页只反馈短信受限、待验证或登录状态，禁止自动取码和读取表单',()=>{
  const url = 'https://login.1688.com/member/signin.htm';
  const touched=[];
  const field=button('获取验证码',touched);
  Object.defineProperty(field,'value',{get(){throw new Error('禁止访问登录信息');}});
  for (const [text,state] of [
    ['手机号登录 获取验证码','login'],['请拖动滑块 获取验证码','captcha'],
    ['今日获取验证码次数过多，请稍后重试','limited'],['短信发送已达上限','limited']]) {
    const read=rendered(url,text,[field]);
    assert.equal(read('access'),state);
    assert.equal(read('detail',0),'login');
    assert.equal(read('filter'),'login');
  }
  assert.equal(rendered('https://login.taobao.com/member/login.htm','账号登录')('access'),'login');
  assert.equal(rendered('https://mall.douyin.com/','获取验证码')('access'),'outside');
  assert.deepEqual(touched,[]);
});

test('抖音仅识别商城买家列表，精选、个人页、下载页、商家工作台和跳转页不能读取',()=>{
  const touched=[];
  const controls=['待收货','查看物流','确认收货'].map(t=>button(t,touched));
  const content = '我的订单 待发货 待收货 交易成功 查看物流';
  for (const url of ['https://mall.douyin.com/', 'https://www.douyin.com/jingxuan',
      'https://www.douyin.com/user/self','https://www.douyin.com/mall','https://buyin.jinritemai.com/order/list',
      'https://www.douyin.com/seller/orders', 'https://mall.douyin.com/merchant/orders',
      'https://www.douyin.com/user/video/orders','https://www.douyin.com/video/order',
      'https://mall.douyin.com.evil.invalid/shop/orders']) {
    const page = rendered(url,content,controls);
    assert.equal(page('evidence'),'outside');
    assert.notEqual(page('detail'),'opened');
  }
  const site = rendered('https://mall.douyin.com/buyer/order/list',content,controls);
  assert.equal(site('evidence'),'orders');
  assert.equal(site('detail'),'opened');
  assert.deepEqual(touched,['查看物流']);
});
