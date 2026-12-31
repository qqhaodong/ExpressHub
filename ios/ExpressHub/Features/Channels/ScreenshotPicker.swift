import SwiftUI
import PhotosUI

struct ScreenshotPicker: View {
    @Binding var draft: Manual
    @Binding var ready: Bool
    @Binding var needsStatus: Bool
    @Binding var busy: Bool
    @Environment(\.scenePhase) private var phase
    @State private var selected: PhotosPickerItem?
    @State private var error = ""
    @State private var preview: UIImage?
    @State private var expanded = false

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Hint(text:"在抖音商城打开「订单详情 → 查看物流」，选择一张含快递公司、运单号和最新状态的截图。可先裁掉姓名、地址和支付信息。")
            let isReading = busy
            let actionTitle = busy ? "正在本机识别…" : preview == nil ? "选择订单或物流截图" : "重新选择截图"
            PhotosPicker(selection:$selected,matching:.images) {
                HStack(spacing:8) {
                    if isReading { ProgressView().tint(.white) }
                    else { Logo(channel:"douyin") }
                    Text(actionTitle)
                        .font(.system(size:15,weight:.semibold))
                }.foregroundStyle(.white)
                    .frame(maxWidth:.infinity,minHeight:48).background(blue,in:.rect(cornerRadius:13))
            }.buttonStyle(.plain).disabled(busy).accessibilityIdentifier("mall-select-image")
            if !error.isEmpty {
                Text(error).font(.subheadline).foregroundStyle(danger).fixedSize(horizontal:false,vertical:true)
            }
            if let preview, ready {
                Button { expanded.toggle() } label: {
                    Text(expanded ? "收起原图" : "对照原图核实单号").font(.subheadline.bold())
                }
                if expanded && phase == .active {
                    Image(uiImage:preview).resizable().scaledToFit().clipShape(.rect(cornerRadius:12))
                        .accessibilityLabel("本次选择的订单截图")
                }
                Text("请逐位核对运单号。保存后按手动单号同步，不会绑定购物账号或自动更新物流。")
                    .font(.caption).foregroundStyle(T.goldDarkText).fixedSize(horizontal:false,vertical:true)
            }
        }
        .task(id:selected) {
            guard let item = selected else { return }
            busy = true
            ready = false
            expanded = false
            needsStatus = false
            preview = nil
            error = ""
            defer {
                if selected == item { busy = false; selected = nil }
            }
            do {
                guard let data = try await item.loadTransferable(type:Data.self) else {
                    throw Problem("无法打开这张图片，请选择清晰的截图")
                }
                try Task.checkCancellation()
                let result = try await MallScreenshot.recognize(data)
                try Task.checkCancellation()
                guard selected == item else { return }
                draft = result.draft
                needsStatus = !result.statusKnown
                preview = UIImage(data:data)
                ready = true
            } catch {
                guard !Task.isCancelled, selected == item else { return }
                self.error = (error as? Problem)?.message ?? "图片读取失败，请确认截图已保存在本机后重试"
            }
        }
        .onChange(of:phase) { _,next in if next != .active { expanded = false } }
        .onDisappear { selected = nil; preview = nil }
    }
}
