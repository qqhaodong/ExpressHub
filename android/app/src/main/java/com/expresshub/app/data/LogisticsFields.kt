// 由 scripts/mobile-contract/generate.py 生成，请在源契约修改。
package com.expresshub.app.data

internal object LogisticsFields {
    val tracking = listOf("waybillno", "waybillcode", "waybillnumber", "waybillsn", "expressno", "expresssn", "expressnumber", "expresscode", "logisticsno", "logisticscode", "logisticsnumber", "trackingno", "trackingnumber", "mailno", "postno", "outshipno", "deliveryno", "outsid", "运单号", "快递单号", "物流单号")
    val status = listOf("logisticsstatusdesc", "waybillstatusname", "expressstatusdesc", "logisticsstatusname", "deliverystatusdesc", "statusdesc", "statusname", "statustext", "statename", "最新状态", "logisticsstatus", "status")
    val code = listOf("pickupcode", "takecode", "stationcode", "fetchcode", "取件码")
    val courier = listOf("expresscompanyname", "logisticscompanyname", "companyname", "expressname", "carriername", "deliverycompany", "expresscompany", "courier", "快递公司")
    val title = listOf("skuname", "goodsname", "itemtitle", "productname", "goodstitle", "title", "商品名")
    val shop = listOf("shopname", "mallname", "sellernick", "storename")
    val location = listOf("stationname", "pickuplocation", "pickupaddress", "lastnodename", "locationname", "poststationname", "自提点")
    val address = listOf("stationaddress", "pickupaddress", "locationaddr", "stationaddr", "取件地址")
    val phone = listOf("receivermobile", "receiverphone", "mobilemask", "phonetail", "consigneephone", "consigneemobile", "phoneend", "收件人尾号")
    val eta = listOf("etatext", "expecttime", "estimateddeliverytime", "promisetime", "预计送达")
    val pickedAt = listOf("signtime", "signedtime", "pickedat", "finishtime")
    val traceKeys = listOf("traces", "tracelist", "tracklist", "logisticsdetaillist", "logisticsnodes", "routelist", "details", "progresslist", "steps", "routes", "transitstepinfo", "ordertrack", "traceinfolist")
    val traceText = listOf("content", "desc", "description", "message", "context", "tracetext", "statusdesc", "operemark", "text", "info", "opetitle")
    val traceTime = listOf("time", "operatetime", "accepttime", "timestr", "statustime", "opetime")
    val parts = listOf("waybillinfo", "expressinfo", "logisticsinfo", "logisticsdetail", "deliveryinfo", "packageinfo", "stationinfo", "pickupinfo", "consigneeinfo", "receiverinfo", "iteminfo", "productinfo", "goodsinfo", "skuinfo", "shopinfo", "traceinfo")
    val operations = listOf("operemark", "opetitle", "opetime")
}
