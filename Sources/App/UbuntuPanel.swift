import AppKit
import SwiftUI
import UserNotifications

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

struct MenuPanel: View {
    @ObservedObject var store: Monitor
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack { Image(systemName: "waveform.path.ecg").foregroundStyle(Ink.mint); Text("Ubuntu Panel").font(.headline)
                Spacer(); Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }.help("立即同步") }
            FleetCard(value: store.summary, medium: true).padding(12).frame(height: 139)
                .background(cardBackground(store.summary)).clipShape(RoundedRectangle(cornerRadius: 10))
            if store.summary.failed > 0 { Label("\(store.summary.failed) 个 Hub 连接异常", systemImage: "wifi.exclamationmark").foregroundStyle(Ink.gold) }
            if store.summary.total > 0 { Text("\(store.hubs.count) 个 Hub   ·   \(store.summary.total) 个节点   ·   \(store.summary.offline) 台离线").font(.caption).foregroundStyle(Ink.muted) }
            let rows = MenuReading.rows(store.summary)
            if !rows.isEmpty {
                Divider()
                Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 5) {
                    GridRow { Text("顶部设备"); Text("CPU"); Text("内存") }.foregroundStyle(Ink.muted)
                    ForEach(rows) { row in
                        GridRow {
                            Text(row.name).lineLimit(1).help(row.hub)
                            if let issue = row.issue {
                                Text(issue).foregroundStyle(Ink.gold).gridCellColumns(2)
                            } else {
                                Text(percent(row.cpu)).foregroundStyle(store.palette.tint(row.cpu))
                                Text(percent(row.memory)).foregroundStyle(store.palette.tint(row.memory))
                            }
                        }
                    }
                }.font(.caption).monospacedDigit()
            }
            MenuDisplayPicker()
            Menu("选择设备") { DeviceMenu(store: store) }
            DesktopPicker(store: store)
            Divider()
            HStack {
                Button("打开仪表盘") { NSApp.activate(ignoringOtherApps: true); openWindow(id: "dashboard") }
                Spacer()
                Button("退出") { NSApp.terminate(nil) }
            }
        }.padding(16).frame(width: 320).background(Ink.base).preferredColorScheme(.dark)
    }
}

@main struct UbuntuPanel: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store: Monitor
    @AppStorage(MenuDisplay.preference) private var menuDisplay = MenuDisplay.readings
    init() {
        let model = Monitor()
        _store = StateObject(wrappedValue: model)
        model.start()
        if Desktop.shared.size != 0 { Desktop.shared.show(Desktop.shared.size, store: model) }
    }
    var body: some Scene {
        Window("Ubuntu Panel", id: "dashboard") {
            Dashboard(store: store).onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
        }.defaultSize(width: 1000, height: 665).windowResizability(.contentMinSize)
        MenuBarExtra {
            MenuPanel(store: store)
        } label: {
            let summary = store.summary
            let rows = MenuReading.rows(summary)
            if menuDisplay != .icon, !rows.isEmpty,
               let strip = MenuStrip(rows: rows, palette: store.palette, compact: menuDisplay == .compact)
                    .image(scale: NSScreen.screens.map(\.backingScaleFactor).max() ?? 2) {
                Image(nsImage: strip).renderingMode(.original)
                    .accessibilityLabel("Ubuntu 节点监控，" + rows.map(\.description).joined(separator: "；"))
            } else {
                Image(systemName: summary.offline > 0 || summary.failed > 0 ? "exclamationmark.circle" : "waveform.path.ecg")
                    .accessibilityLabel("Ubuntu 节点监控")
            }
        }.menuBarExtraStyle(.window)
    }
}
