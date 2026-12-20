import SwiftUI
import Charts

struct Plaque: ViewModifier {
    func body(content: Content) -> some View {
        content.padding(16).background(RoundedRectangle(cornerRadius: 13).fill(Ink.panel))
            .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.line))
    }
}
extension View { func plaque() -> some View { modifier(Plaque()) } }

struct HubForm: View {
    @ObservedObject var store: Monitor
    var hub: Hub?
    var finished: () -> Void
    var canCancel = true
    @State private var name = ""
    @State private var raw = ""
    @State private var account = ""
    @State private var password = ""
    @State private var busy = false
    @State private var issue: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label(hub == nil ? "接入 Beszel Hub" : "重新连接 Hub", systemImage: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 21, weight: .bold))
            Text("使用 Beszel 账号登录，自动读取该账号可见的所有节点。")
                .font(.callout).foregroundStyle(Ink.muted)
            field("Hub 地址", "https://beszel.example.com", $raw)
            field("显示名称（选填）", "例如：OCI 东京", $name)
            field("账号", "Beszel 登录邮箱", $account)
            VStack(alignment: .leading, spacing: 5) {
                Text("密码").font(.caption).foregroundStyle(Ink.muted)
                SecureField("Beszel 登录密码", text: $password).textFieldStyle(.roundedBorder)
                    .onSubmit { submit() }
            }
            if raw.lowercased().hasPrefix("http://") {
                Label("此地址使用明文 HTTP 传输登录信息。", systemImage: "lock.open").font(.caption).foregroundStyle(Ink.gold)
            }
            if let issue { Text(issue).font(.callout).foregroundStyle(Ink.red).textSelection(.enabled) }
            HStack {
                Image(systemName: "key.fill").foregroundStyle(Ink.mint)
                Text("密码保存在这台 Mac 的钥匙串").font(.caption).foregroundStyle(Ink.muted)
                Spacer()
                if canCancel { Button("取消", action: finished).disabled(busy) }
                Button(busy ? "连接中…" : "连接 Hub", action: submit)
                    .buttonStyle(.borderedProminent).tint(Ink.mint).foregroundStyle(.black)
                    .disabled(busy || raw.isEmpty || account.isEmpty || password.isEmpty)
            }
        }.padding(26).frame(width: 460).background(Ink.panel).onAppear {
            if let hub { name = hub.name; raw = hub.base.absoluteString; account = hub.account }
        }.interactiveDismissDisabled(busy).preferredColorScheme(.dark)
    }
    private func field(_ label: String, _ prompt: String, _ binding: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(Ink.muted)
            TextField(prompt, text: binding).textFieldStyle(.roundedBorder)
        }
    }
    private func submit() {
        guard !busy, !raw.isEmpty, !account.isEmpty, !password.isEmpty else { return }
        busy = true
        issue = nil
        Task {
            defer { busy = false }
            do { try await store.connect(name: name, raw: raw, account: account, password: password, existing: hub?.id)
                password = ""; finished()
            } catch { issue = error.localizedDescription }
        }
    }
}

struct Dashboard: View {
    @ObservedObject var store: Monitor
    @State private var filter: UUID?
    @State private var selected: NodeRef?
    @State private var layout = false
    @State private var colors = false
    @State private var form = false
    @State private var edit: Hub?
    @State private var removing: Hub?
    @State private var query = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 9) {
                    Image(systemName: "waveform.path.ecg.rectangle.fill").font(.system(size: 27)).foregroundStyle(Ink.mint)
                    Text("Ubuntu Panel").font(.system(size: 18, weight: .semibold, design: .rounded))
                }
                sideButton("全部节点", "square.grid.2x2", nil)
                HStack { Text("HUB").font(.caption.bold()).tracking(2).foregroundStyle(Ink.muted); Spacer()
                    Button { edit = nil; form = true } label: { Image(systemName: "plus") }.help("添加 Hub")
                }.buttonStyle(.plain)
                ScrollView {
                    VStack(spacing: 5) {
                        ForEach(store.hubs) { h in
                            sideButton(h.name, "server.rack", h.id).contextMenu {
                                Button("重新连接") { edit = h; form = true }
                                Button("移除 Hub…") { removing = h }
                            }
                        }
                    }
                }
                Divider()
                Button { layout = true } label: { Label("设备与排序", systemImage: "arrow.up.arrow.down") }
                    .disabled(store.hubs.isEmpty)
                Button { colors = true } label: { Label("指标配色", systemImage: "paintpalette") }
                DesktopPicker(store: store).pickerStyle(.menu)
                Toggle("节点掉线通知", isOn: Binding(get: { store.alerts }, set: { _ in Task { await store.toggleAlerts() } }))
                    .toggleStyle(.switch).controlSize(.small)
            }.padding(16).frame(width: 208).background(Ink.panel)
            Divider()
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("节点监控").font(.caption.bold()).foregroundStyle(Ink.mint)
                        Text(selected != nil ? "节点详情" : (store.hubs.first { $0.id == filter }?.name ?? "全部节点"))
                            .font(.system(size: 27, weight: .bold, design: .rounded))
                    }
                    Spacer()
                    if !store.hubs.isEmpty {
                        Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                            .help("立即同步所有 Hub").disabled(!store.active.isEmpty)
                        Button("添加 Hub") { edit = nil; form = true }
                    }
                }.padding(.horizontal, 24).padding(.vertical, 17)
                Divider()
                if store.hubs.isEmpty {
                    Spacer()
                    HStack { Spacer(); HubForm(store: store, finished: {}, canCancel: false).clipShape(RoundedRectangle(cornerRadius: 16)); Spacer() }
                    Spacer()
                } else if let ref = selected, let hub = store.hubs.first(where: { $0.id == ref.hub }),
                          let node = store.states[ref.hub]?.nodes.first(where: { $0.id == ref.node }) {
                    Detail(store: store, hub: hub, node: node, back: { selected = nil }).id(ref)
                } else {
                    list
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.base)
        }.foregroundStyle(.white).tint(Ink.mint).frame(minWidth: 810, minHeight: 580)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $colors) { PaletteEditor(store: store) }
        .sheet(isPresented: $layout) { DeviceLayout(store: store) }
        .sheet(isPresented: $form) { HubForm(store: store, hub: edit, finished: { form = false }) }
        .alert("移除这个 Hub？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("取消", role: .cancel) {}
            Button("移除", role: .destructive) { if let h = removing { store.remove(h); filter = nil; selected = nil } }
        } message: { Text("移除本机的连接、缓存和密码。Beszel 服务器上的数据会保留。") }
        .alert("Ubuntu Panel", isPresented: Binding(get: { store.message != nil }, set: { if !$0 { store.message = nil } })) {
            Button("好") { store.message = nil }
        } message: { Text(store.message ?? "") }
    }

    private func sideButton(_ title: String, _ icon: String, _ id: UUID?) -> some View {
        Button { filter = id; selected = nil } label: {
            HStack { Image(systemName: icon); Text(title).lineLimit(1); Spacer()
                if let id, store.states[id]?.issue != nil { Circle().fill(Ink.gold).frame(width: 6, height: 6) }
            }.padding(9).background(RoundedRectangle(cornerRadius: 8).fill(filter == id ? Ink.mint.opacity(0.13) : Color.clear))
        }.buttonStyle(.plain).foregroundStyle(filter == id ? Ink.mint : .white)
    }

    private var filtered: [Hub] { store.hubs.filter { filter == nil || filter == $0.id } }
    private var list: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let states = filtered.compactMap { store.states[$0.id] }
                let known = states.filter { $0.issue == nil }.flatMap(\.nodes)
                HStack(spacing: 12) {
                    count("节点总数", states.flatMap(\.nodes).count, .white)
                    count("在线", known.filter { $0.status == "up" }.count, Ink.mint)
                    count("离线", known.filter { $0.status == "down" }.count, Ink.red)
                }
                TextField("搜索节点名称或主机", text: $query).textFieldStyle(.roundedBorder)
                ForEach(filtered) { h in
                    let state = store.states[h.id] ?? HubState()
                    let matches = store.orderedNodes(h.id).filter { query.isEmpty || ($0.name + " " + ($0.host ?? "")).localizedCaseInsensitiveContains(query) }
                    HStack { Text(h.name).font(.headline); Spacer()
                        if let d = state.lastSuccess { Text("最近同步").font(.caption); Text(d, style: .time).font(.caption) }
                        Menu { Button("重新连接") { edit = h; form = true }; Button("移除 Hub…") { removing = h } }
                            label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    }.foregroundStyle(Ink.muted)
                    if let issue = state.issue {
                        HStack {
                            Label(issue, systemImage: "wifi.exclamationmark").font(.callout).foregroundStyle(Ink.gold)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("重新连接") { edit = h; form = true }
                        }
                    }
                    if matches.isEmpty { Text(query.isEmpty ? "此账号暂无可见节点" : "没有匹配的节点").foregroundStyle(Ink.muted) }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 228), spacing: 12)], spacing: 12) {
                        ForEach(matches) { n in
                            let tile = Tile(hub: n.host ?? h.name, name: n.name, status: n.statusName, cpu: n.info?.cpu,
                                memory: n.info?.mp, disk: n.info?.dp, checked: state.lastSuccess, unavailable: state.issue != nil)
                            let summary = Summary(focus: tile, palette: store.palette)
                            Button { selected = NodeRef(hub: h.id, node: n.id) } label: {
                                FleetCard(value: summary, medium: true).padding(14).frame(height: 144)
                                    .background(cardBackground(summary)).clipShape(RoundedRectangle(cornerRadius: 13))
                                    .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Ink.line))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(24)
        }
    }

    private func count(_ label: String, _ n: Int, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).foregroundStyle(Ink.muted).font(.caption)
            Text(String(n)).font(.system(size: 31, weight: .semibold, design: .rounded)).foregroundStyle(color)
        }.frame(maxWidth: .infinity, alignment: .leading).plaque()
    }
}

struct Detail: View {
    @ObservedObject var store: Monitor
    let hub: Hub
    let node: Server
    let back: () -> Void
    @State private var span: Span = .hour
    @State private var points: [Point] = []
    @State private var issue: String?
    @State private var loading = true
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
        let metric: String
        let segment: Int
    }
    var ref: NodeRef { NodeRef(hub: hub.id, node: node.id) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Button("返回节点列表", systemImage: "chevron.left", action: back)
                    Spacer()
                    Button(store.pinned == ref ? "取消置顶" : "置顶到小组件", systemImage: "pin") {
                        store.pinned = store.pinned == ref ? nil : ref
                    }
                }
                Text(node.name).font(.title.bold())
                Text([hub.name, node.host, node.info?.m, node.info?.k].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.callout).foregroundStyle(Ink.muted).textSelection(.enabled)
                if let issue = store.states[hub.id]?.issue { Label(issue, systemImage: "wifi.exclamationmark").foregroundStyle(Ink.gold) }
                HStack {
                    Label(node.statusName, systemImage: "circle.fill").foregroundStyle(node.status == "up" ? Ink.mint : Ink.gold)
                    Spacer()
                    if let updated = node.updated { Text("采样  " + updated).font(.caption).foregroundStyle(Ink.muted) }
                }
                HStack(spacing: 22) {
                    Meter(name: "CPU", value: node.info?.cpu, tint: store.palette.tint(node.info?.cpu))
                    Meter(name: "内存", value: node.info?.mp, tint: store.palette.tint(node.info?.mp))
                    Meter(name: "磁盘", value: node.info?.dp, tint: store.palette.tint(node.info?.dp))
                }.plaque()
                VStack(alignment: .leading, spacing: 15) {
                    HStack {
                        Text("历史占用率").font(.headline); Spacer()
                        Picker("范围", selection: $span) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }
                            .labelsHidden().pickerStyle(.segmented).fixedSize()
                    }
                    if let issue { Text(issue).foregroundStyle(Ink.gold) }
                    if points.isEmpty {
                        Text(loading ? "读取历史记录…" : (issue == nil ? "此时间范围暂无采样" : "历史记录暂不可用"))
                            .foregroundStyle(Ink.muted).frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        Chart(points) { p in
                            LineMark(x: .value("时间", p.date), y: .value("占用率", p.value),
                                series: .value("采样段", p.metric + String(p.segment)))
                                .foregroundStyle(by: .value("指标", p.metric))
                            PointMark(x: .value("时间", p.date), y: .value("占用率", p.value))
                                .symbolSize(12).foregroundStyle(store.palette.tint(p.value))
                        }.chartYScale(domain: 0...100)
                        .chartForegroundStyleScale(["CPU": Ink.mint, "内存": Ink.gold, "磁盘": Color(red: 0.54, green: 0.69, blue: 0.97)])
                        .chartYAxisLabel("%").frame(height: 210)
                    }
                }.plaque()
            }.padding(24)
        }.task(id: span) {
            let range = span
            points = []; issue = nil; loading = true
            while !Task.isCancelled {
                do {
                    let records = try await store.history(ref, span: range)
                    try Task.checkCancellation()
                    let fmt = Beszel.formatter(), fallback = ISO8601DateFormatter()
                    var result: [Point] = [], last: Date?, segment = 0
                    for row in records {
                        let stamp = row.created.replacingOccurrences(of: " ", with: "T")
                        guard let d = fmt.date(from: stamp) ?? fallback.date(from: stamp) else { continue }
                        if let last, d.timeIntervalSince(last) > range.interval * 1.6 { segment += 1 }
                        last = d
                        for (m, v) in [("CPU", row.stats?.cpu), ("内存", row.stats?.mp), ("磁盘", row.stats?.dp)] {
                            if let v { result.append(Point(id: result.count, date: d, value: v, metric: m, segment: segment)) }
                        }
                    }
                    points = result; issue = nil
                } catch { if Task.isCancelled { return }; issue = error.localizedDescription }
                loading = false
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
            }
        }
    }
}
