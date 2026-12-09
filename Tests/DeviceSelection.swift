import Foundation
import Intents

@main struct DeviceSelectionTest {
    static func main() throws {
        let old = try JSONDecoder().decode(Summary.self, from: Data(#"{"hubs":1,"failed":0,"online":0,"offline":0,"total":0}"#.utf8))
        precondition(old.devices == nil)
        let a = Tile(hub: "Hub A", name: "Ubuntu", status: "在线", checked: Date(), unavailable: false)
        let b = Tile(hub: "Hub B", name: "Ubuntu", status: "离线", checked: Date(), unavailable: false)
        let ref1 = NodeRef(hub: UUID(), node: "1"), ref2 = NodeRef(hub: UUID(), node: "1")
        let summary = Summary(focus: a, devices: [.init(id: ref1.key, tile: a), .init(id: ref2.key, tile: b)])
        let first = PanelDeviceIntent(), second = PanelDeviceIntent()
        first.device = PanelDeviceChoice(identifier: ref1.key, display: a.name)
        second.device = PanelDeviceChoice(identifier: ref2.key, display: b.name)
        precondition(summary.selecting(first.device?.identifier).focus?.hub == a.hub)
        precondition(summary.selecting(second.device?.identifier).focus?.hub == b.hub)
        precondition(summary.selecting("automatic").focus?.hub == a.hub)
        precondition(summary.selecting("removed").missingDevice != nil && summary.selecting("removed").focus == nil)
        print("通过：两张小组件独立保存同名设备、缺失设备状态、自动模式和旧版摘要。")
    }
}
