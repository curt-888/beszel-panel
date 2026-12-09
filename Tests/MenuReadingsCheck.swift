import AppKit
import SwiftUI

@main struct ReadingsCheck {
    @MainActor static func main() throws {
        let now = Date()
        func item(_ id: Int, _ name: String, status: String = "在线", age: Double = 0) -> DeviceSnapshot {
            DeviceSnapshot(id: "\(id)", tile: Tile(hub: "测试", name: name, status: status, cpu: 4, memory: 63,
                checked: now.addingTimeInterval(-age), unavailable: false))
        }
        let sample = Summary(devices: [item(2, "测试 AGY"), item(1, "测试 Gemini"), item(3, "测试 A1"), item(4, "其他")])
        let rows = MenuReading.rows(sample, now: now)
        precondition(rows.map(\.id) == ["2", "1", "3"] && rows.map(\.shortName) == ["AGY", "Gemini", "A1"])
        precondition(rows.allSatisfy { $0.cpu == 4 && $0.memory == 63 })
        let bad = MenuReading.rows(Summary(devices: [item(1, "重复", status: "离线"), item(2, "重复", age: 150)]), now: now)
        precondition(bad[0].issue == "离线" && bad[1].issue == "待同步")
        precondition(bad[0].shortName != bad[1].shortName && bad.allSatisfy { $0.cpu == nil && $0.memory == nil })
        let wide = MenuStrip(rows: rows, palette: .standard, compact: false).image(scale: 2)!
        let small = MenuStrip(rows: rows, palette: .standard, compact: true).image(scale: 2)!
        precondition(wide.size.height == 21 && small.size.width < wide.size.width)
        print("标准与紧凑布局宽度", wide.size.width, small.size.width)
    }
}
