import AppKit
import SwiftUI

struct PaletteEditor: View {
    @ObservedObject var store: Monitor
    @Environment(\.dismiss) private var dismiss
    @State private var draft: MetricPalette

    init(store: Monitor) {
        self.store = store
        _draft = State(initialValue: store.palette)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("指标配色").font(.title2.bold())
            Text("按实际占用率为 CPU、内存和磁盘着色。").foregroundStyle(Ink.muted)
            row("20% 及以下", sample: 20, color: $draft.low)
            row("超过 20%，至 60%", sample: 60, color: $draft.middle)
            row("超过 60%", sample: 85, color: $draft.high)
            Divider()
            HStack {
                Button("恢复默认颜色") { draft = .standard }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") { store.palette = draft; dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 435).preferredColorScheme(.dark)
    }

    private func row(_ label: String, sample: Double, color: Binding<RGB>) -> some View {
        HStack(spacing: 16) {
            Text(label).frame(width: 138, alignment: .leading)
            Meter(name: "示例", value: sample, tint: draft.tint(sample))
            ColorPicker(label, selection: Binding(
                get: { color.wrappedValue.color },
                set: { chosen in
                    guard let rgb = NSColor(chosen).usingColorSpace(.sRGB) else { return }
                    func channel(_ v: CGFloat) -> UInt8 { UInt8((max(0, min(1, v)) * 255).rounded()) }
                    color.wrappedValue = RGB(red: channel(rgb.redComponent),
                        green: channel(rgb.greenComponent), blue: channel(rgb.blueComponent))
                }), supportsOpacity: false).labelsHidden().accessibilityLabel(label + "颜色")
        }
    }
}
