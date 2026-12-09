import Foundation
import Darwin

struct Metrics: Codable, Equatable {
    var cpu: Double?
    var mp: Double?
    var dp: Double?
    var bb: Double?
    var b: Double?
    var h: String?
    var k: String?
    var u: Double?
    var c: Int?
    var m: String?
}

struct Server: Codable, Identifiable, Equatable {
    let id: String
    let name: String
    let host: String?
    let status: String
    let info: Metrics?
    let updated: String?

    var statusName: String {
        switch status {
        case "up": return "在线"
        case "down": return "离线"
        case "paused": return "已暂停"
        case "pending": return "待连接"
        default: return "未知"
        }
    }
}

struct Hub: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let base: URL
    let account: String
}

struct HubState: Codable, Equatable {
    var nodes: [Server] = []
    var lastSuccess: Date?
    var issue: String?
}

struct Tile: Codable {
    var hub: String
    var name: String
    var status: String
    var cpu: Double?
    var memory: Double?
    var disk: Double?
    var checked: Date?
    var unavailable: Bool
}

struct NodeRef: Codable, Hashable {
    let hub: UUID
    let node: String
    var key: String { hub.uuidString + "/" + node }
}

struct DeviceSnapshot: Codable {
    let id: String
    let tile: Tile
}

struct RGB: Codable, Equatable {
    var red: UInt8
    var green: UInt8
    var blue: UInt8
}

struct MetricPalette: Codable, Equatable {
    var low = RGB(red: 77, green: 222, blue: 110)
    var middle = RGB(red: 255, green: 210, blue: 61)
    var high = RGB(red: 255, green: 92, blue: 85)
    static let standard = MetricPalette()

    func rgb(for value: Double?) -> RGB? {
        guard let value, value.isFinite else { return nil }
        if value > 60 { return high }
        if value > 20 { return middle }
        return low
    }
}

struct Summary: Codable {
    var hubs = 0
    var failed = 0
    var online = 0
    var offline = 0
    var total = 0
    var focus: Tile?
    var checked: Date?
    var devices: [DeviceSnapshot]?
    var missingDevice: String?
    var palette: MetricPalette?

    func selecting(_ id: String?, label: String? = nil) -> Summary {
        guard let id, id != "automatic" else { return self }
        var view = self
        view.focus = devices?.first { $0.id == id }?.tile
        if view.focus == nil { view.missingDevice = label ?? "所选设备" }
        return view
    }
}

enum SharedSnapshot {
    static let kind = "UbuntuPanelSummary"

    static func file() throws -> URL {
        // 小组件的沙盒主目录与登录用户不同；仅共享当前用户目录中的摘要文件。
        guard let home = getpwuid(getuid())?.pointee.pw_dir else { throw PanelError("无法读取本机用户目录。") }
        return URL(fileURLWithPath: String(cString: home), isDirectory: true)
            .appendingPathComponent("Library/Application Support/UbuntuPanelWidget", isDirectory: true)
            .appendingPathComponent("summary.json")
    }

    static func write(_ value: Summary) throws {
        let url = try file()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(value).write(to: url, options: .atomic)
    }

    static func read() -> Summary? {
        guard let url = try? file(), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Summary.self, from: data)
    }
}

struct PanelError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func percent(_ value: Double?) -> String {
    guard let value, value.isFinite else { return "—" }
    // 跨过阈值的细小变化也要在取整后的读数中体现。
    let rounded = String(format: "%.0f%%", value)
    if value > 20 && rounded == "20%" { return ">20%" }
    if value > 60 && rounded == "60%" { return ">60%" }
    return rounded
}

enum Span: String, CaseIterable, Identifiable {
    case hour = "1 小时", day = "24 小时", week = "7 天"
    var id: Self { self }
    var seconds: Double {
        switch self { case .hour: return 3600; case .day: return 86400; case .week: return 604800 }
    }
    var type: String {
        switch self { case .hour: return "1m"; case .day: return "20m"; case .week: return "120m" }
    }
    var interval: Double {
        switch self { case .hour: return 60; case .day: return 1200; case .week: return 7200 }
    }
}

struct HistoryRecord: Decodable {
    let created: String
    struct Values: Decodable {
        let cpu: Double?
        let mp: Double?
        let dp: Double?
    }
    let stats: Values?
}
