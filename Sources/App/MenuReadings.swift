import AppKit
import SwiftUI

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
        let devices = Array((summary.devices ?? []).prefix(4))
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
