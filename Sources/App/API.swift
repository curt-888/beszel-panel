import Foundation
import Security

enum APIError: LocalizedError {
    case http(Int, String, String?)
    var errorDescription: String? {
        switch self {
        case let .http(400, path, detail) where path.hasSuffix("/auth-with-password"):
            return "Beszel 登录失败（HTTP 400）。请点「重新连接」，输入网页版的登录邮箱和当前密码。" + Self.suffix(detail)
        case let .http(400, path, detail):
            return "Hub 拒绝了数据查询（HTTP 400，\(path)）。请检查 Hub 版本和账号权限。" + Self.suffix(detail)
        case .http(401, _, _), .http(403, _, _): return "登录失效或访问受限，请重新连接 Hub。"
        case let .http(404, path, detail):
            return "找不到 Beszel 接口（\(path)），请检查 Hub 地址和反向代理路径。" + Self.suffix(detail)
        case let .http(code, _, detail): return "Hub 返回 HTTP \(code)。" + Self.suffix(detail)
        }
    }

    private static func suffix(_ detail: String?) -> String {
        guard let detail, !detail.isEmpty else { return "" }
        return "\nHub 提示：\(detail)"
    }
}

final class DirectOnly: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // 拒绝重定向，确保认证请求只到用户填写的地址。
        completionHandler(nil)
    }
}

struct Beszel {
    static let direct: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        return URLSession(configuration: config, delegate: DirectOnly(), delegateQueue: nil)
    }()
    let base: URL
    let session: URLSession
    init(_ base: URL, session: URLSession = direct) { self.base = base; self.session = session }

    static func address(_ raw: String) throws -> URL {
        let input = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: input), let scheme = parts.scheme?.lowercased(),
              ["https", "http"].contains(scheme), let host = parts.host, !host.isEmpty,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil
        else { throw PanelError("请输入含 https:// 或 http:// 的完整 Hub 地址。") }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { throw PanelError("Hub 地址无效。") }
        return url
    }

    private func request<T: Decodable>(_ path: String, token: String? = nil, query: [URLQueryItem] = [],
                                       body: [String:String]? = nil) async throws -> T {
        guard var url = URLComponents(url: base.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        else { throw PanelError("无法构建接口地址。") }
        url.queryItems = query.isEmpty ? nil : query
        guard let endpoint = url.url else { throw PanelError("无法构建查询地址。") }
        var req = URLRequest(url: endpoint)
        if let token { req.setValue(token, forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else { throw PanelError("Hub 未返回 HTTP 响应。") }
        guard (200...299).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data)) as? [String:Any]
            // 仅展示已知错误，避免把服务器回显的私密内容写入本机缓存。
            let message: String?
            switch (detail?["message"] as? String)?.lowercased() {
            case "failed to authenticate.": message = "账号或密码未通过验证。"
            case "invalid filter parameters.": message = "筛选条件无效。"
            case "invalid sort parameters.": message = "排序条件无效。"
            default: message = nil
            }
            throw APIError.http(http.statusCode, path, message)
        }
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw PanelError("返回格式与 Beszel 不符，请检查 Hub 地址与版本。") }
    }

    func login(_ account: String, _ password: String) async throws -> String {
        struct Auth: Decodable { let token: String }
        let result: Auth = try await request("api/collections/users/auth-with-password",
                                              body: ["identity": account, "password": password])
        guard !result.token.isEmpty else { throw PanelError("Hub 未返回登录令牌。") }
        return result.token
    }

    private struct Page<T: Decodable>: Decodable { let items: [T]; let totalPages: Int }
    private func list<T: Decodable>(_ collection: String, token: String, query: [URLQueryItem]) async throws -> [T] {
        var all: [T] = [], number = 1
        while true {
            try Task.checkCancellation()
            let page: Page<T> = try await request("api/collections/\(collection)/records", token: token,
                query: query + [.init(name: "page", value: String(number)), .init(name: "perPage", value: "200")])
            all.append(contentsOf: page.items)
            if number >= page.totalPages || page.items.isEmpty { return all }
            number += 1
        }
    }

    func systems(_ token: String) async throws -> [Server] {
        do {
            return try await list("systems", token: token, query: [.init(name: "sort", value: "name,id"),
                .init(name: "fields", value: "id,name,host,status,info,updated")])
        } catch APIError.http(400, _, _) {
            // 部分 Hub 不接受排序或字段参数，改用基础分页并在本机排序。
            let nodes: [Server] = try await list("systems", token: token, query: [])
            return nodes.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
        }
    }

    func history(_ id: String, _ span: Span, token: String, now: Date = Date()) async throws -> [HistoryRecord] {
        guard !id.isEmpty, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") })
        else { throw PanelError("节点编号无效。") }
        let stamp = Self.formatter().string(from: now.addingTimeInterval(-span.seconds)).replacingOccurrences(of: "T", with: " ")
        let filter = "system='\(id)' && type='\(span.type)' && created >= '\(stamp)'"
        return try await list("system_stats", token: token, query: [.init(name: "filter", value: filter),
            .init(name: "sort", value: "created"), .init(name: "fields", value: "created,stats")])
    }
    static func formatter() -> ISO8601DateFormatter {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }
}

enum Vault {
    struct ReadFailure: LocalizedError {
        let code: OSStatus
        var errorDescription: String? { "无法读取钥匙串（\(code)），请重新连接 Hub。" }
    }
    static func query(_ id: UUID) -> [String:Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.ubuntupanel.hub",
         kSecAttrAccount as String: id.uuidString]
    }
    static func password(_ id: UUID) throws -> String {
        var q = query(id)
        q[kSecReturnData as String] = true
        var result: CFTypeRef?
        let code = SecItemCopyMatching(q as CFDictionary, &result)
        guard code == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8)
        else { throw ReadFailure(code: code) }
        return value
    }
    static func save(_ password: String, id: UUID) throws {
        let value = [kSecValueData as String: Data(password.utf8)]
        var code = SecItemUpdate(query(id) as CFDictionary, value as CFDictionary)
        if code == errSecItemNotFound {
            var new = query(id).merging(value) { _, rhs in rhs }
            new[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            code = SecItemAdd(new as CFDictionary, nil)
        }
        guard code == errSecSuccess else { throw PanelError("密码未能保存到钥匙串（\(code)）。") }
    }
    static func remove(_ id: UUID) throws {
        let code = SecItemDelete(query(id) as CFDictionary)
        guard code == errSecSuccess || code == errSecItemNotFound else { throw PanelError("无法移除钥匙串条目（\(code)）。") }
    }
}
