import SwiftUI

enum Ink {
    static let base = Color(red: 0.086, green: 0.094, blue: 0.094)
    static let panel = Color(red: 0.124, green: 0.133, blue: 0.133)
    static let line = Color.white.opacity(0.12)
    static let mint = Color(red: 0.30, green: 0.87, blue: 0.43)
    static let gold = Color(red: 0.99, green: 0.72, blue: 0.28)
    static let red = Color(red: 0.99, green: 0.40, blue: 0.38)
    static let muted = Color(red: 0.66, green: 0.73, blue: 0.73)
}

extension RGB {
    var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255)
    }
}

extension MetricPalette {
    func tint(_ value: Double?) -> Color { rgb(for: value)?.color ?? Ink.muted }
}

func cardBackground(_ value: Summary) -> LinearGradient {
    let offline = value.focus?.status == "离线"
    let corner = offline ? Color(red: 0.27, green: 0.12, blue: 0.12) : Color(red: 0.12, green: 0.20, blue: 0.14)
    return LinearGradient(colors: [corner, Ink.panel, Ink.base], startPoint: .topTrailing, endPoint: .bottomLeading)
}

struct Meter: View {
    let name: String
    let value: Double?
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(name); Spacer(minLength: 3); Text(percent(value)).monospacedDigit().foregroundStyle(tint) }
                .font(.system(size: 11, weight: .medium))
            GeometryReader { geo in
                Capsule().fill(Ink.line).overlay(alignment: .leading) {
                    Capsule().fill(tint).frame(width: geo.size.width * max(0, min(1, (value ?? 0) / 100)))
                }
            }.frame(height: 3)
        }
    }
}

struct FleetCard: View {
    let value: Summary
    let medium: Bool
    var now = Date()
    private var palette: MetricPalette { value.palette ?? .standard }

    var body: some View {
        VStack(alignment: .leading, spacing: medium ? 6 : 3) {
            if let node = value.focus {
                let stale = node.unavailable || (node.checked.map { now.timeIntervalSince($0) > 100 } ?? true)
                let offline = node.status == "离线"
                HStack(spacing: 6) {
                    Circle().fill(stale ? Ink.gold : (offline ? Ink.red : (node.status == "在线" ? Ink.mint : Ink.muted))).frame(width: 8, height: 8)
                    Text(node.name).font(.system(size: medium ? 19 : 16, weight: .bold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if medium && value.total > 0 { Text("\(value.online)/\(value.total) 在线").font(.caption2).foregroundStyle(Ink.muted) }
                }
                Text(node.hub + " · " + (stale ? "上次记录" : node.status)).font(.caption2).lineLimit(1).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
                if offline || node.unavailable {
                    HStack {
                        Image(systemName: node.unavailable ? "wifi.exclamationmark" : "xmark.circle")
                        Text(node.unavailable ? "Hub 连接异常" : "节点离线")
                    }.font(.headline).foregroundStyle(node.unavailable ? Ink.gold : Ink.red)
                } else if medium {
                    HStack(spacing: 14) {
                        big("CPU", node.cpu)
                        big("内存", node.memory)
                        big("磁盘", node.disk)
                    }
                } else {
                    Meter(name: "CPU", value: node.cpu, tint: palette.tint(node.cpu))
                    Meter(name: "内存", value: node.memory, tint: palette.tint(node.memory))
                    Meter(name: "磁盘", value: node.disk, tint: palette.tint(node.disk))
                }
                Spacer(minLength: 0)
                if let date = node.checked {
                    HStack(spacing: 3) { Image(systemName: "clock"); Text(date, style: .time) }
                        .font(.system(size: 9)).foregroundStyle(Ink.muted)
                }
            } else {
                Image(systemName: "waveform.path.ecg").foregroundStyle(Ink.mint)
                Spacer(minLength: 0)
                Text(value.missingDevice ?? (value.hubs == 0 ? "等待接入 Hub" : "暂无节点")).font(.headline)
                Text(value.missingDevice != nil ? "设备不可用，请重新选择设备" : (value.hubs == 0 ? "打开仪表盘添加 Beszel Hub" : "请查看 Hub 与节点状态"))
                    .font(.caption).foregroundStyle(Ink.muted)
                Spacer(minLength: 0)
            }
        }.foregroundStyle(.white)
    }

    private func big(_ name: String, _ v: Double?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption2).foregroundStyle(Ink.muted)
            Text(percent(v)).font(.system(size: 23, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(palette.tint(v))
            GeometryReader { g in
                Capsule().fill(Ink.line).overlay(alignment: .leading) {
                    Capsule().fill(palette.tint(v)).frame(width: g.size.width * min(1, max(0, (v ?? 0) / 100)))
                }
            }.frame(height: 4)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
