import SwiftUI

struct PhonesPage: View {
    @Environment(Router.self) private var nav
    @Environment(AppModel.self) private var model
    @State private var showHidden = false
    var body: some View {
        let profiles = model.hub.phones.values.sorted { $0.id < $1.id }
        let counts = Dictionary(grouping:model.hub.visible,by:\.phone_tail)
        CanvasPage(title:"尾号与备注（自动汇总）") {
            Hint(text:"尾号自动识别，备注会同步显示在首页分组，隐藏尾号不会删除包裹。",icon:"check_circle",color:green,bg:T.semanticPickedBg)
            if profiles.isEmpty { Text("添加或同步包裹后，识别到的尾号会显示在这里。").font(.subheadline).foregroundStyle(muted) }
            ForEach(profiles.filter { showHidden || $0.hidden == 0 }) { profile in
                let tail = profile.id
                Panel {
                    HStack(spacing:11) {
                        VStack(spacing:3) {
                            Text("后四位").font(.system(size:10)).foregroundStyle(blue)
                            Text(tail).font(.system(size:20,weight:.heavy)).monospacedDigit().foregroundStyle(T.brandPrimaryDeep)
                        }.padding(10).background(T.brandPrimaryBgSoft,in:.rect(cornerRadius:13))
                        VStack(alignment:.leading,spacing:6) {
                            Text(profile.remark.nilIfEmpty ?? "未备注").font(.system(size:15,weight:.bold))
                            Text([model.hub.local["mask/"+tail],"关联 \(counts[tail]?.count ?? 0) 件"].compactMap { $0 }.joined(separator:" · "))
                                .font(.caption).foregroundStyle(muted)
                        }
                        Spacer()
                        Button { nav.sheet = .remark(tail) } label: { Chip(label:"改备注") }
                            .accessibilityIdentifier("remark-"+tail)
                    }
                    HStack {
                        Text(profile.source == "auto" ? "自动识别":"手动输入").font(.caption).foregroundStyle(green)
                        Spacer()
                        Button {
                            model.save { ledger in
                                guard var value = ledger.hub.phones[tail] else { return }
                                value.hidden = 1 - value.hidden
                                value.source = "manual"
                                value.updated_at = stamp()
                                try ledger.store(value)
                            }
                        } label: { Chip(label:profile.hidden == 0 ? "隐藏此尾号":"恢复显示",color:muted,bg:T.neutralBgFill) }
                    }
                }
            }
            if profiles.contains(where:{ $0.hidden == 1 }) {
                Action(title:showHidden ? "收起已隐藏尾号" : "查看已隐藏尾号",secondary:true) { showHidden.toggle() }
            }
            Text("若隐私号码识别有误，可在对应包裹详情中单独纠正尾号。").font(.caption).foregroundStyle(muted)
        }
    }
}
struct GroupSettings: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        CanvasPage(title:"分组上下级偏好") {
            ForEach([""] + tabs,id:\.self) { tab in
                let key = tab.isEmpty ? "group_rule" : "group_rule_"+tab
                let options = tab.isEmpty ? modes : ["inherit"]+modes
                Panel {
                    Text(categories[tab] ?? "全局默认").font(.system(size:15,weight:.bold))
                    LazyVGrid(columns:[GridItem(.adaptive(minimum:133))]) {
                        ForEach(options,id:\.self) { value in
                            Choice(text:modeNames[value] ?? value,selected:model.hub.pref(key,options[0]) == value) { model.set(key,value) }
                        }
                    }
                }
            }
            Hint(text:"手动添加的单号固定放在对应分类的顶部，不与购物渠道合并。")
        }
    }
}
