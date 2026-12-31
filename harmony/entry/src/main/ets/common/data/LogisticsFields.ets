// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
export class LogisticsFields {
  static readonly tracking: string[] = ["waybillno", "waybillcode", "waybillnumber", "waybillsn", "expressno", "expresssn", "expressnumber", "expresscode", "logisticsno", "logisticscode", "logisticsnumber", "trackingno", "trackingnumber", "mailno", "postno", "outshipno", "deliveryno", "outsid", "运单号", "快递单号", "物流单号"]
  static readonly status: string[] = ["logisticsstatusdesc", "waybillstatusname", "expressstatusdesc", "logisticsstatusname", "deliverystatusdesc", "statusdesc", "statusname", "statustext", "statename", "最新状态", "logisticsstatus", "status"]
  static readonly code: string[] = ["pickupcode", "takecode", "stationcode", "fetchcode", "取件码"]
  static readonly courier: string[] = ["expresscompanyname", "logisticscompanyname", "companyname", "expressname", "carriername", "deliverycompany", "expresscompany", "courier", "快递公司"]
  static readonly title: string[] = ["skuname", "goodsname", "itemtitle", "productname", "goodstitle", "title", "商品名"]
  static readonly shop: string[] = ["shopname", "mallname", "sellernick", "storename"]
  static readonly location: string[] = ["stationname", "pickuplocation", "pickupaddress", "lastnodename", "locationname", "poststationname", "自提点"]
  static readonly address: string[] = ["stationaddress", "pickupaddress", "locationaddr", "stationaddr", "取件地址"]
  static readonly phone: string[] = ["receivermobile", "receiverphone", "mobilemask", "phonetail", "consigneephone", "consigneemobile", "phoneend", "收件人尾号"]
  static readonly eta: string[] = ["etatext", "expecttime", "estimateddeliverytime", "promisetime", "预计送达"]
  static readonly pickedAt: string[] = ["signtime", "signedtime", "pickedat", "finishtime"]
  static readonly traceKeys: string[] = ["traces", "tracelist", "tracklist", "logisticsdetaillist", "logisticsnodes", "routelist", "details", "progresslist", "steps", "routes", "transitstepinfo", "ordertrack", "traceinfolist"]
  static readonly traceText: string[] = ["content", "desc", "description", "message", "context", "tracetext", "statusdesc", "operemark", "text", "info", "opetitle"]
  static readonly traceTime: string[] = ["time", "operatetime", "accepttime", "timestr", "statustime", "opetime"]
  static readonly parts: string[] = ["waybillinfo", "expressinfo", "logisticsinfo", "logisticsdetail", "deliveryinfo", "packageinfo", "stationinfo", "pickupinfo", "consigneeinfo", "receiverinfo", "iteminfo", "productinfo", "goodsinfo", "skuinfo", "shopinfo", "traceinfo"]
  static readonly operations: string[] = ["operemark", "opetitle", "opetime"]
}
