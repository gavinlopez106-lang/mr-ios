import Foundation
import Security

enum APIError: LocalizedError {
    case http(Int, String)
    case offline(String)
    case decoding(String)
    case signedOut

    var errorDescription: String? {
        switch self {
        case .http(_, let m): return m
        case .offline(let m): return m
        case .decoding(let m): return "Unexpected answer from the server (\(m))."
        case .signedOut: return "Your sign-in has expired. Sign in again."
        }
    }

    var status: Int? { if case .http(let s, _) = self { return s }; return nil }
}

/// Talks to the MR server. All calls are async; the token rides in the Authorization header.
final class API: @unchecked Sendable {
    static let defaultServer = "https://metis-games.tail5cf540.ts.net/mr"
    static let shared = API()

    var baseURL: URL
    var token: String?
    var onSignedOut: (() -> Void)?

    let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        return d
    }()
    let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.keyEncodingStrategy = .convertToSnakeCase
        return e
    }()

    let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 60
        c.timeoutIntervalForResource = 600
        c.waitsForConnectivity = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    init() {
        let saved = UserDefaults.standard.string(forKey: "mr.server") ?? API.defaultServer
        baseURL = URL(string: saved) ?? URL(string: API.defaultServer)!
        token = Keychain.get("mr.token")
    }

    func url(_ path: String, query: [String: String] = [:]) -> URL {
        var comps = URLComponents(url: baseURL.appendingPathComponent(path.hasPrefix("/") ? String(path.dropFirst()) : path),
                                  resolvingAgainstBaseURL: false)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        return comps.url!
    }

    /// Full URL for a server-relative media link ("/media/...").
    func mediaURL(_ rel: String?) -> URL? {
        guard let rel, !rel.isEmpty else { return nil }
        if rel.hasPrefix("http") { return URL(string: rel) }
        return URL(string: baseURL.absoluteString + rel)
    }

    func makeRequest(_ method: String, _ path: String, body: Any? = nil, query: [String: String] = [:]) throws -> URLRequest {
        var r = URLRequest(url: url(path, query: query))
        r.httpMethod = method
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            if let enc = body as? Encodable {
                r.httpBody = try encoder.encode(AnyEncodable(enc))
            } else {
                r.httpBody = try JSONSerialization.data(withJSONObject: body)
            }
        }
        return r
    }

    @discardableResult
    func raw(_ method: String, _ path: String, body: Any? = nil, query: [String: String] = [:], timeout: TimeInterval = 60) async throws -> Data {
        var req = try makeRequest(method, path, body: body, query: query)
        req.timeoutInterval = timeout
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await session.data(for: req)
        } catch let e as URLError {
            throw APIError.offline(e.code == .notConnectedToInternet ? "You're offline." : "Can't reach MR right now. \(e.localizedDescription)")
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && token != nil && !path.contains("/auth/") {
            DispatchQueue.main.async { self.onSignedOut?() }
            throw APIError.signedOut
        }
        if code >= 400 {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"]
            let msg = (detail as? String) ?? "Something went wrong (\(code))."
            throw APIError.http(code, msg)
        }
        return data
    }

    func call<T: Decodable>(_ method: String, _ path: String, body: Any? = nil, query: [String: String] = [:], timeout: TimeInterval = 60) async throws -> T {
        let data = try await raw(method, path, body: body, query: query, timeout: timeout)
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding("\(T.self): \(error)")
        }
    }

    func get<T: Decodable>(_ path: String, query: [String: String] = [:]) async throws -> T { try await call("GET", path, query: query) }

    /// Server-sent events: one JSON object per `data:` line.
    func events(_ path: String, query: [String: String] = [:]) -> AsyncThrowingStream<GenEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var req = try makeRequest("GET", path, query: query)
                    req.timeoutInterval = 300
                    req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
                    let (bytes, resp) = try await session.bytes(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    if code >= 400 { throw APIError.http(code, "Stream failed (\(code)).") }
                    for try await line in bytes.lines {
                        guard line.hasPrefix("data: ") else { continue }
                        let json = Data(line.dropFirst(6).utf8)
                        if let ev = try? decoder.decode(GenEvent.self, from: json) {
                            continuation.yield(ev)
                            if ev.type == "end" { break }
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Encodable -> JSON object (for PATCH bodies built from models).
    func jsonObject<T: Encodable>(_ v: T) -> Any {
        guard let d = try? encoder.encode(v), let o = try? JSONSerialization.jsonObject(with: d) else { return [:] as [String: Any] }
        return o
    }
}

struct AnyEncodable: Encodable {
    let value: Encodable
    init(_ v: Encodable) { value = v }
    func encode(to encoder: Encoder) throws { try value.encode(to: encoder) }
}

enum Keychain {
    static func set(_ key: String, _ value: String?) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecAttrService as String: "com.gavinlopez.mr"]
        SecItemDelete(q as CFDictionary)
        guard let value else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecAttrService as String: "com.gavinlopez.mr", kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
}
