// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
import Foundation

enum LogisticsFields {
    static let tracking = ["waybillno", "waybillcode", "waybillnumber", "waybillsn", "expressno", "expresssn", "expressnumber", "expresscode", "logisticsno", "logisticscode", "logisticsnumber", "trackingno", "trackingnumber", "mailno", "postno", "outshipno", "deliveryno", "outsid", "运单号", "快递单号", "物流单号"]
    static let status = ["logisticsstatusdesc", "waybillstatusname", "expressstatusdesc", "logisticsstatusname", "deliverystatusdesc", "statusdesc", "statusname", "statustext", "statename", "最新状态", "logisticsstatus", "status"]
    static let code = ["pickupcode", "takecode", "stationcode", "fetchcode", "取件码"]
    static let courier = ["expresscompanyname", "logisticscompanyname", "companyname", "expressname", "carriername", "deliverycompany", "expresscompany", "courier", "快递公司"]
    static let title = ["skuname", "goodsname", "itemtitle", "productname", "goodstitle", "title", "商品名"]
    static let shop = ["shopname", "mallname", "sellernick", "storename"]
    static let location = ["stationname", "pickuplocation", "pickupaddress", "lastnodename", "locationname", "poststationname", "自提点"]
    static let address = ["stationaddress", "pickupaddress", "locationaddr", "stationaddr", "取件地址"]
    static let phone = ["receivermobile", "receiverphone", "mobilemask", "phonetail", "consigneephone", "consigneemobile", "phoneend", "收件人尾号"]
    static let eta = ["etatext", "expecttime", "estimateddeliverytime", "promisetime", "预计送达"]
    static let pickedAt = ["signtime", "signedtime", "pickedat", "finishtime"]
    static let traceKeys = ["traces", "tracelist", "tracklist", "logisticsdetaillist", "logisticsnodes", "routelist", "details", "progresslist", "steps", "routes", "transitstepinfo", "ordertrack", "traceinfolist"]
    static let traceText = ["content", "desc", "description", "message", "context", "tracetext", "statusdesc", "operemark", "text", "info", "opetitle"]
    static let traceTime = ["time", "operatetime", "accepttime", "timestr", "statustime", "opetime"]
    static let parts = ["waybillinfo", "expressinfo", "logisticsinfo", "logisticsdetail", "deliveryinfo", "packageinfo", "stationinfo", "pickupinfo", "consigneeinfo", "receiverinfo", "iteminfo", "productinfo", "goodsinfo", "skuinfo", "shopinfo", "traceinfo"]
    static let operations = ["operemark", "opetitle", "opetime"]
}
