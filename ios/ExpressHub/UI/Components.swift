import SwiftUI

let ink = T.neutralTextPrimary
let muted = T.neutralTextTertiary
let blue = T.brandPrimary
let green = T.semanticPickedText
let danger = T.semanticDangerText

struct Icon: View {
    let name: String
    var size: CGFloat = 17
    var color: Color? = nil
    var body: some View {
        Image(name).renderingMode(color == nil ? .original : .template).resizable().scaledToFit()
            .frame(width:size,height:size).foregroundStyle(color ?? blue).accessibilityHidden(true)
    }
}
struct Logo: View {
    let channel: String
    var large = false
    var body: some View {
        Icon(name:"channel_\(channel)" + (large ? "_large" : ""),size:large ? 48 : 24)
    }
}
struct Panel<Content: View>: View {
    var padding: CGFloat = 14
    var background: Color = .white
    var spacing: CGFloat = 9
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment:.leading,spacing:spacing,content:content)
            .frame(maxWidth:.infinity,alignment:.leading)
            .padding(padding)
            .background(background,in:.rect(cornerRadius:16))
            .shadow(color:ink.opacity(0.04),radius:5,y:2)
            .shadow(color:ink.opacity(0.03),radius:1,y:1)
    }
}
struct Chip: View {
    let label: String
    var color: Color = blue
    var bg: Color = T.brandPrimaryBgSoft
    var icon: String? = nil
    var size: CGFloat = 11
    var body: some View {
        HStack(spacing:4) {
            if let icon { Icon(name:"ic_"+icon,size:size+2,color:color) }
            Text(label).font(.system(size:size,weight:.semibold)).lineLimit(2)
        }.foregroundStyle(color).padding(.horizontal,8).padding(.vertical,5)
            .background(bg,in:.rect(cornerRadius:8))
    }
}
struct Action: View {
    let title: String
    var secondary = false
    var destructive = false
    var compact = false
    var icon: String? = nil
    var run: () -> Void
    @Environment(\.isEnabled) private var enabled
    private var fg: Color { !enabled ? muted : secondary ? (destructive ? danger : T.neutralTextSecondary) : .white }
    private var bg: Color { !enabled ? T.neutralBorderLight : secondary ? T.neutralBgFill : (destructive ? danger : blue) }
    var body: some View {
        Button(action:run) {
            HStack(spacing:5) {
                if let icon { Icon(name:"ic_"+icon,size:compact ? 14 : 17,color:fg) }
                Text(title).font(.system(size:compact ? 12 : 15,weight:.bold)).fixedSize(horizontal:false,vertical:true)
            }.foregroundStyle(fg).padding(.horizontal,compact ? 10 : 14).padding(.vertical,6)
                .frame(maxWidth:compact ? nil : .infinity,minHeight:compact ? 36 : 48)
                .background(bg,in:.rect(cornerRadius:compact ? 10 : 13))
                .shadow(color:blue.opacity(secondary ? 0 : 0.18),radius:6,y:4)
                .contentShape(.rect)
        }.buttonStyle(.plain)
    }
}
struct Hint: View {
    let text: String
    var icon = "shield"
    var color: Color = T.brandPrimaryActive
    var bg: Color = T.brandPrimaryBg
    var body: some View {
        HStack(alignment:.top,spacing:7) {
            Icon(name:"ic_"+icon,size:16,color:color)
            Text(text).font(.system(size:12)).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
            .foregroundStyle(color).padding(12).background(bg,in:.rect(cornerRadius:13))
    }
}
struct Field: View {
    let placeholder: String
    @Binding var value: String
    var secret = false
    var keyboard: UIKeyboardType = .default
    var body: some View {
        Group {
            if secret { SecureField(placeholder,text:$value) }
            else { TextField(placeholder,text:$value).keyboardType(keyboard) }
        }
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .font(.system(size:15,weight:.semibold))
        .padding(.horizontal,12).frame(minHeight:46)
        .background(.white,in:.rect(cornerRadius:11))
        .overlay { RoundedRectangle(cornerRadius:11).strokeBorder(T.neutralBorderBlue) }
    }
}
struct Choice: View {
    let text: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action:action) {
            HStack(spacing:5) {
                if selected { Icon(name:"ic_check_circle",size:14,color:blue) }
                Text(text).font(.system(size:13,weight:.semibold)).lineLimit(2)
            }.foregroundStyle(selected ? blue : T.neutralTextSecondary)
                .padding(.horizontal,10).frame(maxWidth:.infinity,minHeight:41)
                .background(selected ? T.brandPrimaryBgSoft : .white,in:.rect(cornerRadius:10))
                .overlay { RoundedRectangle(cornerRadius:10).strokeBorder(selected ? blue : T.neutralBorderLight) }
                .contentShape(.rect)
        }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
struct CanvasPage<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:13,content:content).padding(16).frame(maxWidth:.infinity,alignment:.leading)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(T.neutralBgPage)
        .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.white,for:.navigationBar)
        .toolbarBackgroundVisibility(.visible,for:.navigationBar)
    }
}

struct Banner<Content: View>: View {
    let title: String
    let subtitle: String
    var menu = true
    @ViewBuilder var content: () -> Content
    @Environment(Router.self) private var nav
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                VStack(alignment:.leading,spacing:5) {
                    Text(title).font(.system(size:24,weight:.bold))
                    Text(subtitle).font(.system(size:11)).foregroundStyle(.white.opacity(0.82)).lineLimit(2)
                }
                Spacer()
                if menu {
                    Button { nav.sheet = .menu } label: {
                        HStack(spacing:6) {
                            Icon(name:"ic_menu",size:15,color:T.goldLight)
                            Text("菜单").font(.system(size:13,weight:.bold))
                        }.padding(.horizontal,14).padding(.vertical,9).background(.white.opacity(0.14),in:.capsule)
                            .overlay { Capsule().strokeBorder(.white.opacity(0.27)) }
                    }.buttonStyle(.plain).accessibilityIdentifier("menu")
                }
            }
            content()
                .frame(maxWidth:.infinity).padding(.vertical,11)
                .background(.white.opacity(0.11),in:.rect(cornerRadius:16))
                .overlay { RoundedRectangle(cornerRadius:16).strokeBorder(.white.opacity(0.16)) }
        }.foregroundStyle(.white).padding(.horizontal,17).padding(.top,13).padding(.bottom,18)
            .background {
                T.navyBase.overlay {
                    Image("bg_finance_header").resizable().scaledToFill()
                }.clipShape(.rect(bottomLeadingRadius:24,bottomTrailingRadius:24)).ignoresSafeArea(edges:.top)
            }
    }
}
struct Overview: View {
    let subtitle: String
    @Environment(AppModel.self) private var model
    @Environment(Router.self) private var nav
    var body: some View {
        let h = model.hub
        let counts = Dictionary(grouping:h.visible,by:\.status_category)
        let active = h.active
        let good = active.filter { $0.status == "bound" && h.error($0.id) == nil }.count
        Banner(title:"快递聚合",subtitle:subtitle) {
            HStack(spacing:0) {
                ForEach(tabs+["accounts"],id:\.self) { key in
                    let n = key == "accounts" ? "\(good)/\(active.count)" : String(counts[key]?.count ?? 0)
                    let label = ["pending":"待取件","transit":"在途包裹","picked":"绑定后已取","accounts":"正常账号"][key] ?? ""
                    Button {
                        if key == "accounts" { nav.root = "channel" }
                        else { nav.tab = key; nav.root = "express" }
                    } label: {
                        VStack(spacing:3) {
                            Text(n).font(.system(size:21,weight:.bold)).monospacedDigit().foregroundStyle(key == "pending" ? T.goldLight : .white)
                            Text(label).font(.system(size:11)).foregroundStyle(.white.opacity(0.88))
                        }.frame(maxWidth:.infinity).contentShape(.rect)
                    }.buttonStyle(.plain)
                    if key != "accounts" { Rectangle().fill(.white.opacity(0.16)).frame(width:1,height:33) }
                }
            }
        }
    }
}
