import AppKit
import SwiftUI
import UserNotifications
import WidgetKit


@MainActor final class Monitor: ObservableObject {
    @Published private(set) var hubs: [Hub]
    @Published private(set) var states: [UUID:HubState]
    @Published private(set) var active: Set<UUID> = []
    @Published private var ordering: [UUID:[String]]
    @Published var pinned: NodeRef? { didSet { save(); publishWidget(force: true) } }
    @Published var palette: MetricPalette {
        didSet {
            guard oldValue != palette else { return }
            defaults.set(try? JSONEncoder().encode(palette), forKey: "metricPalette")
            publishWidget(force: true)
        }
    }
    @Published var alerts: Bool { didSet { defaults.set(alerts, forKey: "alerts") } }
    @Published var message: String?
    private let defaults = UserDefaults.standard
    private var needsLogin: Set<UUID> = []
    private var tokens: [UUID:String] = [:]
    private var versions: [UUID:UUID] = [:]
    private var loop: Task<Void,Never>?
    private var lastWidget = Date.distantPast
    private var widgetSignature = ""
    private var wakeObserver: NSObjectProtocol?

    init() {
        let d = UserDefaults.standard
        func read<T: Decodable>(_ key: String, _ fallback: T) -> T {
            d.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } ?? fallback
        }
        hubs = read("hubs", [])
        states = read("states", [:])
        ordering = read("nodeOrder", [:])
        pinned = read("pinned", nil as NodeRef?)
        palette = read("metricPalette", .standard)
        alerts = d.bool(forKey: "alerts")
        for key in states.keys { states[key]?.issue = "等待本次连接" }
    }

    func start() {
        guard loop == nil else { return }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main) { [weak self] _ in Task { @MainActor in self?.refresh(automatic: true) } }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh(automatic: true)
                try? await Task.sleep(for: .seconds(30))
            }
        }
        publishWidget(force: true)
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(hubs), forKey: "hubs")
        defaults.set(try? JSONEncoder().encode(states), forKey: "states")
        defaults.set(try? JSONEncoder().encode(ordering), forKey: "nodeOrder")
        defaults.set(try? JSONEncoder().encode(pinned), forKey: "pinned")
    }

    func connect(name: String, raw: String, account: String, password: String, existing: UUID?) async throws {
        let url = try Beszel.address(raw)
        let identity = account.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identity.isEmpty, !password.isEmpty else { throw PanelError("请填写账号和密码。") }
        let api = Beszel(url)
        let token = try await api.login(identity, password)
        let nodes = try await api.systems(token)
        if let existing, !hubs.contains(where: { $0.id == existing }) { throw PanelError("此 Hub 已移除。") }
        if hubs.contains(where: { $0.base == url && $0.account == identity && $0.id != existing }) {
            throw PanelError("此 Hub 和账号已添加。")
        }
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let hub = Hub(id: existing ?? UUID(), name: title.isEmpty ? (url.host ?? "Hub") : title, base: url, account: identity)
        try Vault.save(password, id: hub.id)
        needsLogin.remove(hub.id)
        versions[hub.id] = UUID()
        active.remove(hub.id)
        tokens[hub.id] = token
        if let i = hubs.firstIndex(where: { $0.id == hub.id }) { hubs[i] = hub } else { hubs.append(hub) }
        states[hub.id] = HubState(nodes: nodes, lastSuccess: Date(), issue: nil)
        save()
        publishWidget(force: true)
    }

    func remove(_ hub: Hub) {
        do { try Vault.remove(hub.id) } catch { message = error.localizedDescription; return }
        needsLogin.remove(hub.id)
        versions.removeValue(forKey: hub.id)
        hubs.removeAll { $0.id == hub.id }
        states.removeValue(forKey: hub.id)
        ordering.removeValue(forKey: hub.id)
        tokens.removeValue(forKey: hub.id)
        active.remove(hub.id)
        if pinned?.hub == hub.id { pinned = nil }
        save()
        publishWidget(force: true)
    }

    func refresh(automatic: Bool = false) {
        for hub in hubs where !active.contains(hub.id) {
            if automatic && needsLogin.contains(hub.id) { continue }
            let version = versions[hub.id] ?? UUID()
            versions[hub.id] = version
            active.insert(hub.id)
            Task { await poll(hub, version: version) }
        }
    }

    private func poll(_ hub: Hub, version: UUID) async {
        let api = Beszel(hub.base)
        defer { if versions[hub.id] == version { active.remove(hub.id) } }
        do {
            var token: String
            if let cached = tokens[hub.id] { token = cached }
            else { token = try await api.login(hub.account, Vault.password(hub.id)) }
            let nodes: [Server]
            do { nodes = try await api.systems(token) }
            catch APIError.http(400, _, _) where tokens[hub.id] != nil,
                  APIError.http(401, _, _), APIError.http(403, _, _) {
                guard versions[hub.id] == version else { return }
                tokens.removeValue(forKey: hub.id)
                token = try await api.login(hub.account, Vault.password(hub.id))
                nodes = try await api.systems(token)
            }
            guard versions[hub.id] == version else { return }
            needsLogin.remove(hub.id)
            tokens[hub.id] = token
            let previous = states[hub.id]?.nodes ?? []
            if alerts {
                let old = Dictionary(previous.map { ($0.id, $0.status) }, uniquingKeysWith: { a, _ in a })
                for node in nodes where node.status == "down" && old[node.id] == "up" {
                    notify(title: "\(node.name) 已离线", body: "\(hub.name) · Beszel 已确认节点掉线。")
                }
            }
            states[hub.id] = HubState(nodes: nodes, lastSuccess: Date(), issue: nil)
        } catch {
            guard versions[hub.id] == version else { return }
            // 暂停无效凭据的定时重试，仍允许手动刷新和重新连接。
            if case let APIError.http(code, path, _) = error,
               [400, 401, 403].contains(code), path.hasSuffix("/auth-with-password") {
                needsLogin.insert(hub.id)
            } else if error is Vault.ReadFailure {
                needsLogin.insert(hub.id)
            }
            states[hub.id, default: HubState()].issue = error.localizedDescription
        }
        save()
        publishWidget()
    }

    func history(_ ref: NodeRef, span: Span) async throws -> [HistoryRecord] {
        guard let hub = hubs.first(where: { $0.id == ref.hub }) else { throw PanelError("找不到 Hub。") }
        let api = Beszel(hub.base)
        let token: String
        if let cached = tokens[hub.id] { token = cached }
        else { token = try await api.login(hub.account, Vault.password(hub.id)) }
        do { return try await api.history(ref.node, span, token: token) }
        catch APIError.http(401, _, _), APIError.http(403, _, _) {
            let renewed = try await api.login(hub.account, Vault.password(hub.id))
            return try await api.history(ref.node, span, token: renewed)
        }
    }

    func toggleAlerts() async {
        if alerts { alerts = false; return }
        do {
            alerts = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
            if !alerts { message = "请在“系统设置 → 通知 → Ubuntu Panel”中允许通知。" }
        } catch { message = error.localizedDescription }
    }
    private func notify(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(.init(identifier: UUID().uuidString, content: content, trigger: nil)) { _ in }
    }

    func orderedNodes(_ hub: UUID) -> [Server] {
        let nodes = states[hub]?.nodes ?? []
        let order = ordering[hub] ?? []
        guard !order.isEmpty else { return nodes }
        let ranks = Dictionary(order.enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: min)
        return nodes.enumerated().sorted {
            (ranks[$0.element.id] ?? Int.max, $0.offset) < (ranks[$1.element.id] ?? Int.max, $1.offset)
        }.map(\.element)
    }

    func moveNode(_ ref: NodeRef, by step: Int) {
        var ids = orderedNodes(ref.hub).map(\.id)
        guard let i = ids.firstIndex(of: ref.node), ids.indices.contains(i + step) else { return }
        ids.swapAt(i, i + step)
        ordering[ref.hub] = ids
        save()
        publishWidget(force: true)
    }

    func moveHub(_ id: UUID, by step: Int) {
        guard let i = hubs.firstIndex(where: { $0.id == id }), hubs.indices.contains(i + step) else { return }
        hubs.swapAt(i, i + step)
        save()
        publishWidget(force: true)
    }

    var summary: Summary {
        var result = Summary(palette: palette)
        result.devices = []
        result.hubs = hubs.count
        var first: Tile?, down: Tile?, selected: Tile?
        for hub in hubs {
            guard let s = states[hub.id] else { continue }
            if s.issue != nil { result.failed += 1 }
            if let checked = s.lastSuccess { result.checked = max(checked, result.checked ?? .distantPast) }
            for n in orderedNodes(hub.id) {
                result.total += 1
                if s.issue == nil {
                    if n.status == "up" { result.online += 1 }
                    if n.status == "down" { result.offline += 1 }
                }
                let tile = Tile(hub: hub.name, name: n.name, status: n.statusName, cpu: n.info?.cpu,
                    memory: n.info?.mp, disk: n.info?.dp, checked: s.lastSuccess, unavailable: s.issue != nil)
                result.devices?.append(DeviceSnapshot(id: NodeRef(hub: hub.id, node: n.id).key, tile: tile))
                if first == nil || (first?.unavailable == true && !tile.unavailable) { first = tile }
                if n.status == "down" && s.issue == nil && down == nil { down = tile }
                if pinned == NodeRef(hub: hub.id, node: n.id) { selected = tile }
            }
        }
        result.focus = selected ?? down ?? first
        return result
    }

    private func publishWidget(force: Bool = false) {
        let value = summary
        do { try SharedSnapshot.write(value) }
        catch {
            if !hubs.isEmpty { message = "系统小组件共享失败：\(error.localizedDescription)" }
            return
        }
        let deviceSignature = (value.devices ?? []).map { [$0.id, $0.tile.name, $0.tile.hub, $0.tile.status, String($0.tile.unavailable)].joined(separator: "|") }.joined(separator: ";")
        let signature = deviceSignature + "/\(value.hubs)/\(value.total)/\(value.online)/\(value.offline)/\(value.failed)/\(value.focus?.name ?? "")"
        if force || signature != widgetSignature || Date().timeIntervalSince(lastWidget) >= 300 {
            lastWidget = Date()
            widgetSignature = signature
            WidgetCenter.shared.reloadTimelines(ofKind: SharedSnapshot.kind)
        }
    }
}
