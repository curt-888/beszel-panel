import SwiftUI

struct DeviceLayout: View {
    @ObservedObject var store: Monitor
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("设备与排序").font(.title2.bold())
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Text("星标设备显示在菜单栏、实时卡片和选择了「跟随仪表盘」的系统小组件中。")
                .font(.callout).foregroundStyle(Ink.muted)
            Button {
                store.pinned = nil
            } label: {
                Label("自动选择（优先离线设备）", systemImage: store.pinned == nil ? "checkmark.circle.fill" : "circle")
            }.buttonStyle(.plain).foregroundStyle(store.pinned == nil ? Ink.mint : .white)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(store.hubs) { hub in
                        HStack {
                            Text(hub.name).font(.headline)
                            Spacer()
                            if store.hubs.count > 1 {
                                arrows(first: hub.id == store.hubs.first?.id, last: hub.id == store.hubs.last?.id,
                                       label: "Hub") { store.moveHub(hub.id, by: $0) }
                            }
                        }
                        let nodes = store.orderedNodes(hub.id)
                        if nodes.isEmpty { Text("暂无可见设备").foregroundStyle(Ink.muted) }
                        ForEach(nodes) { node in
                            let ref = NodeRef(hub: hub.id, node: node.id)
                            HStack {
                                Button {
                                    store.pinned = store.pinned == ref ? nil : ref
                                } label: {
                                    Image(systemName: store.pinned == ref ? "star.fill" : "star")
                                        .foregroundStyle(store.pinned == ref ? Ink.gold : Ink.muted)
                                }.buttonStyle(.plain).accessibilityLabel("选择 " + node.name)
                                Text(node.name).lineLimit(1)
                                Spacer()
                                arrows(first: node.id == nodes.first?.id, last: node.id == nodes.last?.id,
                                       label: node.name) { store.moveNode(ref, by: $0) }
                            }.padding(.horizontal, 12).padding(.vertical, 7).background(Ink.panel, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
            }
        }.padding(22).frame(width: 485, height: 440).background(Ink.base).preferredColorScheme(.dark)
    }
    private func arrows(first: Bool, last: Bool, label: String, move: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 7) {
            Button { move(-1) } label: { Image(systemName: "chevron.up") }.disabled(first).help("上移" + label)
            Button { move(1) } label: { Image(systemName: "chevron.down") }.disabled(last).help("下移" + label)
        }.controlSize(.small)
    }
}

struct DeviceMenu: View {
    @ObservedObject var store: Monitor
    var body: some View {
        Button { store.pinned = nil } label: {
            Label("自动选择", systemImage: store.pinned == nil ? "checkmark" : "circle")
        }
        ForEach(store.hubs) { hub in
            Section(hub.name) {
                ForEach(store.orderedNodes(hub.id)) { node in
                    let ref = NodeRef(hub: hub.id, node: node.id)
                    Button { store.pinned = ref } label: {
                        Label(node.name, systemImage: store.pinned == ref ? "checkmark" : "server.rack")
                    }
                }
            }
        }
    }
}
