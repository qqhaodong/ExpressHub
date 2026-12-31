import SwiftUI

enum Route: Hashable {
    case detail(String)
    case login(String,String?,browse: Bool = false)
    case phones, grouping, refresh, sync
}
enum Popup: Identifiable {
    case menu, filter, group
    case manual(String?)
    case mallScreenshot
    case codes(ParcelGroup)
    case code(String)
    case rename(String)
    case remark(String)
    case correct(String)

    var id: String {
        switch self {
        case .menu: "menu"
        case .filter: "filter"
        case .group: "group"
        case .mallScreenshot: "mall-screenshot"
        case .manual(let key): "manual/"+(key ?? "")
        case .codes(let g): "codes/"+g.id
        case .code(let id): "code/"+id
        case .rename(let id): "rename/"+id
        case .remark(let id): "remark/"+id
        case .correct(let id): "correct/"+id
        }
    }
}
struct Decision: Identifiable {
    var id = UUID()
    let title: String
    let body: String
    let ok: String
    let destructive: Bool
    let action: @MainActor () -> Void
}
@MainActor @Observable
final class Router {
    var root = "express"
    var tab = "pending"
    var filter = Filter()
    var sheet: Popup?
    var path: [Route] = []
    var confirm: Decision?
    func ask(_ title: String,_ body: String,_ ok: String = "确定",danger: Bool = false,action: @escaping @MainActor () -> Void) {
        confirm = Decision(title:title,body:body,ok:ok,destructive:danger,action:action)
    }
    func official(_ p: Parcel,_ model: AppModel) {
        ask("打开\(p.origin)确认","将离开快递聚合助手，到官方应用核对取件码和物流。未安装时会打开官方网页。","打开官方应用") {
            model.openOfficial(p.channel)
        }
    }
    func close() { if !path.isEmpty { path.removeLast() } }
}
