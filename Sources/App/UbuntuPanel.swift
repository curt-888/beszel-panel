import AppKit
import SwiftUI
import UserNotifications
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    static let shared = AppDelegate()
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NSApp.setActivationPolicy(.accessory)
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        NSApp.keyWindow?.close()
        return .terminateCancel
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
    @Environment(\.dismiss) private var dismiss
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
                Button("关闭此面板") { dismiss() }
            }
        }.padding(16).frame(width: 320).background(Ink.base).preferredColorScheme(.dark)
    }
}

@MainActor final class MenuBarController: NSObject {
    static let shared = MenuBarController()
    private var item: NSStatusItem?
    private let popover = NSPopover()
    private var store: Monitor?
    private var observer: AnyCancellable?

    func install(store: Monitor) {
        guard item == nil else { return }
        self.store = store
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 320, height: 480)
        popover.contentViewController = NSHostingController(rootView: MenuPanel(store: store))
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(pressStatusItem)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item = statusItem
        observer = store.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.updateTitle() }
        }
        updateTitle()
    }

    @objc private func pressStatusItem() {
        guard let button = item?.button else { return }
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            let quit = NSMenuItem(title: "完全退出 Ubuntu Panel", action: #selector(quitApplication), keyEquivalent: "")
            quit.target = self
            menu.addItem(quit)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
            return
        }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @objc private func quitApplication() {
        NSApp.terminate(nil)
    }

    private func updateTitle() {
        guard let store, let button = item?.button else { return }
        let summary = store.summary
        button.setAccessibilityLabel("Ubuntu Panel")
        button.setAccessibilityHelp("左键打开监控面板，右键显示完全退出")

        let rows = MenuReading.rows(summary)
        let mode = MenuDisplay(rawValue: UserDefaults.standard.string(forKey: MenuDisplay.preference) ?? "") ?? .readings
        if mode != .icon, !rows.isEmpty,
           let image = MenuStrip(rows: rows, palette: store.palette, compact: mode == .compact)
                .image(scale: NSScreen.screens.map(\.backingScaleFactor).max() ?? 2) {
            button.image = image
            button.title = ""
            button.imagePosition = .imageOnly
            button.toolTip = "Ubuntu 节点监控，" + rows.map(\.description).joined(separator: "；")
        } else {
            button.image = NSImage(systemSymbolName: summary.offline > 0 || summary.failed > 0
                ? "exclamationmark.circle" : "waveform.path.ecg", accessibilityDescription: "Ubuntu 节点监控")
            button.title = ""
            button.toolTip = "Ubuntu 节点监控"
        }
    }
}

@main struct UbuntuPanel: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store: Monitor

    init() {
        let model = Monitor()
        _store = StateObject(wrappedValue: model)
        model.start()
        MenuBarController.shared.install(store: model)
        if Desktop.shared.size != 0 { Desktop.shared.show(Desktop.shared.size, store: model) }
    }

    var body: some Scene {
        Window("Ubuntu Panel", id: "dashboard") {
            Dashboard(store: store).onOpenURL { _ in NSApp.activate(ignoringOtherApps: true) }
        }.defaultSize(width: 1000, height: 665).windowResizability(.contentMinSize)
    }
}
