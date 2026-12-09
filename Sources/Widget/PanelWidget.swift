import SwiftUI
import WidgetKit

struct Entry: TimelineEntry { let date: Date; let value: Summary }

struct Feed: IntentTimelineProvider {
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), value: Summary(hubs: 1, online: 1, total: 1,
            focus: Tile(hub: "Beszel", name: "Ubuntu", status: "在线", cpu: 24, memory: 48, disk: 30, checked: Date(), unavailable: false)))
    }
    func getSnapshot(for configuration: PanelDeviceIntent, in context: Context, completion: @escaping (Entry) -> Void) {
        completion(Entry(date: Date(), value: (SharedSnapshot.read() ?? Summary()).selecting(configuration.device?.identifier, label: configuration.device?.displayString)))
    }
    func getTimeline(for configuration: PanelDeviceIntent, in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let now = Date()
        let value = (SharedSnapshot.read() ?? Summary()).selecting(configuration.device?.identifier, label: configuration.device?.displayString)
        let next = now.addingTimeInterval(300)
        completion(Timeline(entries: [Entry(date: now, value: value), Entry(date: next, value: value)], policy: .after(next)))
    }
}

struct WidgetFace: View {
    @Environment(\.widgetFamily) var family
    let entry: Entry
    var body: some View {
        FleetCard(value: entry.value, medium: family == .systemMedium, now: entry.date)
            .containerBackground(for: .widget) { cardBackground(entry.value) }
            .widgetURL(URL(string: "ubuntupanel://dashboard"))
    }
}

@main struct PanelWidget: Widget {
    var body: some WidgetConfiguration {
        IntentConfiguration(kind: SharedSnapshot.kind, intent: PanelDeviceIntent.self, provider: Feed()) { WidgetFace(entry: $0) }
            .configurationDisplayName("Ubuntu 节点监控")
            .description("每张小组件可选择一台设备，或跟随仪表盘。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
