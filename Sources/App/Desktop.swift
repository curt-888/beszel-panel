import AppKit
import Combine
import SwiftUI

@MainActor final class Desktop: ObservableObject {
    static let shared = Desktop()
    @Published var size = UserDefaults.standard.integer(forKey: "desktopSize")
    private var card: NSPanel?
    private var changes: AnyCancellable?
    private var lastCount: Int?
    func show(_ newSize: Int, store: Monitor) {
        changes?.cancel()
        lastCount = nil
        card?.orderOut(nil)
        card = nil
        size = newSize
        UserDefaults.standard.set(size, forKey: "desktopSize")
        guard size != 0 else { return }
        let medium = size == 2
        let rect = NSRect(x: 0, y: 0, width: newSize == 3 ? 356 : (medium ? 344 : 172), height: 172)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        if newSize == 3 {
            panel.contentView = NSHostingView(rootView: DesktopGrid(store: store))
        } else {
            panel.contentView = NSHostingView(rootView: LiveFace(store: store, medium: medium))
        }
        let saved = "UbuntuPanelDesktop\(newSize)"
        if !panel.setFrameUsingName(saved), let screen = NSScreen.main {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.visibleFrame.maxX - rect.width - 24,
                                               y: screen.visibleFrame.maxY - 28))
        }
        panel.setFrameAutosaveName(saved)
        if newSize == 3 {
            fitGrid(panel, count: store.summary.total)
            changes = store.objectWillChange.sink { [weak self, weak panel, weak store] _ in
                Task { @MainActor in
                    if let self, let panel, let store { self.fitGrid(panel, count: store.summary.total) }
                }
            }
        }
        panel.orderFrontRegardless()
        card = panel
    }

    private func fitGrid(_ panel: NSPanel, count: Int) {
        guard count != lastCount, let bounds = (panel.screen ?? NSScreen.main)?.visibleFrame else { return }
        lastCount = count
        let rows = max(1, (count + 1) / 2)
        let height = min(CGFloat(rows) * 178 - 10, max(168, bounds.height - 48))
        let x = min(max(panel.frame.minX, bounds.minX), bounds.maxX - 356)
        let top = max(min(panel.frame.maxY, bounds.maxY), bounds.minY + height)
        panel.setFrame(NSRect(x: x, y: top - height, width: 356, height: height), display: true)
    }
}

struct LiveFace: View {
    @ObservedObject var store: Monitor
    let medium: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { clock in
            FleetCard(value: store.summary, medium: medium, now: clock.date).padding(16)
                .background(RoundedRectangle(cornerRadius: 20).fill(cardBackground(store.summary)))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Ink.line))
        }.contextMenu { DeviceMenu(store: store) }.preferredColorScheme(.dark)
    }
}

struct DesktopGrid: View {
    @ObservedObject var store: Monitor

    var body: some View {
        let summary = store.summary
        let devices = summary.devices ?? []
        ScrollView {
            VStack(spacing: 10) {
                if devices.isEmpty { tile(summary, medium: true) }
                ForEach(0..<((devices.count + 1) / 2), id: \.self) { row in
                    let i = row * 2
                    let single = i + 1 == devices.count
                    HStack(spacing: 12) {
                        tile(summary.selecting(devices[i].id), medium: single)
                        if !single { tile(summary.selecting(devices[i+1].id), medium: false) }
                    }
                }
            }.frame(maxWidth: .infinity)
        }.scrollIndicators(.hidden).preferredColorScheme(.dark)
    }

    private func tile(_ value: Summary, medium: Bool) -> some View {
        FleetCard(value: value, medium: medium).padding(14)
            .frame(width: medium ? 356 : 172, height: 168)
            .background(RoundedRectangle(cornerRadius: 20).fill(cardBackground(value)))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Ink.line))
    }
}

struct DesktopPicker: View {
    @ObservedObject var desktop = Desktop.shared
    @ObservedObject var store: Monitor
    var body: some View {
        Picker("桌面实时卡片", selection: Binding(get: { desktop.size }, set: { desktop.show($0, store: store) })) {
            Text("关闭").tag(0); Text("小号").tag(1); Text("中号").tag(2); Text("展示全部设备").tag(3)
        }
    }
}
