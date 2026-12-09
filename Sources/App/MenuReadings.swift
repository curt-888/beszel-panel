import AppKit
import SwiftUI

enum MenuDisplay: String, CaseIterable {
    case readings = "三台读数"
    case compact = "紧凑读数"
    case icon = "仅图标"
    static let preference = "menuBarReadingsStyle"
}

struct MenuReading: Identifiable {
    let id: String
    let name: String
    let hub: String
    let shortName: String
    let cpu: Double?
    let memory: Double?
    let issue: String?

    var description: String {
        name + "（" + hub + "） " + (issue ?? "CPU " + percent(cpu) + "，内存 " + percent(memory))
    }

    static func rows(_ summary: Summary, now: Date = Date()) -> [Self] {
        let devices = Array((summary.devices ?? []).prefix(3))
        let names = devices.map { device in
            let name = device.tile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = name.split(whereSeparator: { $0.isWhitespace }).last.map(String.init) ?? name
            return suffix.count <= 8 ? suffix : String(suffix.prefix(5)) + "…"
        }
        return devices.enumerated().map { index, device in
            let tile = device.tile
            let label = names[index]
            let ambiguous = label.isEmpty || names.filter { $0 == label }.count > 1
            let issue: String?
            if tile.unavailable { issue = "连接异常" }
            else if tile.checked.map({ now.timeIntervalSince($0) > 100 }) ?? true { issue = "待同步" }
            else if tile.status != "在线" { issue = tile.status }
            else { issue = nil }
            return Self(id: device.id, name: tile.name, hub: tile.hub,
                        shortName: ambiguous ? "\(index + 1)·\(label)" : label,
                        cpu: issue == nil ? tile.cpu : nil, memory: issue == nil ? tile.memory : nil, issue: issue)
        }
    }
}

struct MenuDisplayPicker: View {
    @AppStorage(MenuDisplay.preference) var mode = MenuDisplay.readings
    var body: some View {
        Picker("菜单栏显示", selection: $mode) {
            ForEach(MenuDisplay.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.pickerStyle(.menu)
    }
}

struct MenuStrip: View {
    let rows: [MenuReading]
    let palette: MetricPalette
    let compact: Bool

    var body: some View {
        HStack(spacing: compact ? 4 : 6) {
            ForEach(rows) { row in
                if row.id != rows.first?.id {
                    Rectangle().fill(Color.white.opacity(0.26)).frame(width: 1, height: 14)
                }
                if let issue = row.issue {
                    VStack(spacing: 0) {
                        Text(verbatim: row.shortName).font(.system(size: 9, weight: .semibold))
                        Text(issue).font(.system(size: 8)).foregroundStyle(Ink.gold)
                    }
                } else if compact {
                    VStack(spacing: 0) {
                        Text(verbatim: row.shortName).font(.system(size: 9, weight: .semibold))
                        HStack(spacing: 1) {
                            number(row.cpu)
                            Text("/").foregroundStyle(.gray)
                            number(row.memory)
                        }.font(.system(size: 9, weight: .semibold))
                    }
                } else {
                    HStack(spacing: 4) {
                        Text(verbatim: row.shortName).font(.system(size: 11, weight: .semibold))
                        VStack(alignment: .leading, spacing: 0) {
                            Text("CPU")
                            Text("内存")
                        }.font(.system(size: 8, weight: .medium)).foregroundStyle(.white.opacity(0.8))
                        VStack(alignment: .trailing, spacing: 0) {
                            number(row.cpu)
                            number(row.memory)
                        }
                    }
                }
            }
        }.fixedSize().padding(.horizontal, 5).frame(height: 21).foregroundStyle(.white)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color(white: 0.105)))
    }

    private func number(_ value: Double?) -> some View {
        Text(verbatim: percent(value)).font(.system(size: 9, weight: .semibold)).monospacedDigit()
            .foregroundStyle(palette.tint(value))
    }

    @MainActor func image(scale: CGFloat) -> NSImage? {
        // 菜单栏标签使用原尺寸位图，以保留两行排版和用户的指标颜色。
        let renderer = ImageRenderer(content: self)
        renderer.scale = scale
        return renderer.nsImage
    }
}
