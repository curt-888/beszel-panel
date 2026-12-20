import Foundation

final class Fixture: URLProtocol, @unchecked Sendable {
    static var reached: [String] = []
    static var range = ""
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        let url = request.url!
        let path = url.path
        let params = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems ?? []
        func param(_ key: String) -> String? { params.first { $0.name == key }?.value }
        precondition(url.host == "local.invalid" && path.hasPrefix("/monitor/api/collections/"))
        Self.reached.append(path)
        var status = 200, response = ""
        if path.hasSuffix("/auth-with-password") {
            precondition(request.httpMethod == "POST")
            response = #"{"token":"fixture-token"}"#
        } else if request.value(forHTTPHeaderField: "Authorization") != "fixture-token" {
            status = 401; response = "{}"
        } else if path.hasSuffix("/systems/records") {
            if param("page") == "1" {
                response = #"{"totalPages":2,"items":[{"id":"node1","name":"Server A","status":"up","info":{"cpu":23,"mp":61,"dp":34}}]}"#
            } else {
                response = #"{"totalPages":2,"items":[{"id":"node2","name":"Server B","status":"pending","info":null}]}"#
            }
        } else if path.hasSuffix("/system_stats/records") {
            precondition(param("filter")!.contains("system='node1'") && param("filter")!.contains("type='\(Self.range)'"))
            response = #"{"totalPages":1,"items":[{"created":"2026-12-08 12:00:00.000Z","stats":{"cpu":23,"mp":61,"dp":34}}]}"#
        } else { preconditionFailure("未知接口") }
        let reply = HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(response.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

@main struct Checks {
    static func main() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [Fixture.self]
        let base = try Beszel.address(" https://local.invalid/monitor/ ")
        precondition(base.path == "/monitor")
        for input in ["file:///tmp", "https://user:pw@example.com", "not-a-url"] {
            precondition((try? Beszel.address(input)) == nil)
        }
        let api = Beszel(base, session: URLSession(configuration: cfg))
        let token = try await api.login("example", "test")
        let nodes = try await api.systems(token)
        precondition(nodes.map(\.id) == ["node1", "node2"] && nodes[0].info?.mp == 61 && nodes[1].info == nil)
        for span in Span.allCases {
            Fixture.range = span.type
            let rows = try await api.history("node1", span, token: token)
            precondition(rows[0].stats?.dp == 34)
        }
        do { _ = try await api.systems("expired"); preconditionFailure("应拒绝过期令牌") }
        catch APIError.http(401, _, _) {}
        print("通过：登录、子路径、分页、空指标、三档历史查询与过期令牌。")
    }
}
