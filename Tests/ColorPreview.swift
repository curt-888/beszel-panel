import AppKit
import SwiftUI

@main struct PreviewRender {
    @MainActor static func main() throws {
        let now = Date()
        func tile(_ title: String, _ isUp: Bool, _ cpu: Double, _ mem: Double, _ disk: Double) -> Summary {
            Summary(hubs: 2, online: 3, offline: 1, total: 4, focus: Tile(hub: "OCI · Tokyo", name: title,
                status: isUp ? "在线" : "离线", cpu: cpu, memory: mem, disk: disk, checked: now, unavailable: false))
        }
        func card(_ s: Summary, _ medium: Bool) -> some View {
            FleetCard(value: s, medium: medium, now: now).padding(16)
                .frame(width: medium ? 352 : 170, height: 158).background(cardBackground(s))
                .clipShape(RoundedRectangle(cornerRadius: 19))
                .overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(Ink.line))
        }
        let board = VStack(spacing: 12) {
            card(tile("web-01", true, 23, 61, 34), true)
            HStack(spacing: 12) {
                card(tile("api-gateway", true, 41, 72, 58), false)
                card(tile("cache-01", false, 0, 0, 0), false)
            }
            card(tile("db-primary", true, 8, 44, 67), true)
        }.padding(19).background(LinearGradient(colors: [Color(red: 0.09, green: 0.18, blue: 0.29), Color(red: 0.16, green: 0.30, blue: 0.48)], startPoint: .topLeading, endPoint: .bottomTrailing))
        let renderer = ImageRenderer(content: board.environment(\.locale, Locale(identifier: "zh_CN")).preferredColorScheme(.dark))
        renderer.scale = 2
        guard let img = renderer.cgImage else { throw PanelError("预览渲染失败。") }
        try NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
    }
}
