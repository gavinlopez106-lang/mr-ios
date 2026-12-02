import Foundation
import Observation
import SwiftUI

// MARK: - Disk cache (instant launch, readable offline)

enum DiskCache {
    static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("mr-cache")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func save<T: Encodable>(_ v: T, _ name: String) {
        let e = JSONEncoder()
        if let d = try? e.encode(v) { try? d.write(to: dir.appendingPathComponent(name + ".json"), options: .atomic) }
    }

    static func load<T: Decodable>(_ t: T.Type, _ name: String) -> T? {
        guard let d = try? Data(contentsOf: dir.appendingPathComponent(name + ".json")) else { return nil }
        return try? JSONDecoder().decode(t, from: d)
    }

    static func clear() { try? FileManager.default.removeItem(at: dir) }
}

// MARK: - Session

@Observable
final class Session {
    enum Phase { case launching, signedOut, signedIn }
    var phase: Phase = .launching
    var user: User?
    var serverURL: String { API.shared.baseURL.absoluteString }
    var lastError: String?

    init() {
        API.shared.onSignedOut = { [weak self] in self?.signOutLocally() }
        if API.shared.token != nil {
            user = DiskCache.load(User.self, "user")
            phase = .signedIn
        } else {
            phase = .signedOut
        }
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let s = env["MR_SERVER"] { setServer(s) }
        if env["MR_RESET"] == "1" { signOutLocally() }
        #endif
    }

    func setServer(_ s: String) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let u = URL(string: t), u.scheme != nil else { return }
        API.shared.baseURL = u
        UserDefaults.standard.set(t, forKey: "mr.server")
    }

    @MainActor
    func signIn(username: String, password: String) async throws {
        let r: AuthResponse = try await API.shared.call("POST", "/api/auth/login",
                                                         body: ["username": username, "password": password, "device": deviceName])
        finish(r)
    }

    @MainActor
    func pair(code: String) async throws {
        let r: AuthResponse = try await API.shared.call("POST", "/api/auth/pair", body: ["code": code, "device": deviceName])
        finish(r)
    }

    @MainActor
    private func finish(_ r: AuthResponse) {
        API.shared.token = r.token
        Keychain.set("mr.token", r.token)
        user = r.user
        DiskCache.save(r.user, "user")
        Haptics.success()
        withAnimation(.smooth(duration: 0.5)) { phase = .signedIn }
    }

    @MainActor
    func signOut() async {
        _ = try? await API.shared.raw("POST", "/api/auth/logout")
        signOutLocally()
    }

    func signOutLocally() {
        API.shared.token = nil
        Keychain.set("mr.token", nil)
        DiskCache.clear()
        user = nil
        phase = .signedOut
    }

    private var deviceName: String { "iPhone (MR \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))" }
}

// MARK: - Library: characters, personas, lorebooks, chats, settings

@Observable
final class Library {
    var characters: [Character] = []
    var personas: [Persona] = []
    var lorebooks: [Lorebook] = []
    var chats: [Chat] = []
    var settings = UserSettings()
    var imageSettings: ImageSettings?
    var catalog: ModelCatalog?
    var providersConfigured: [String: Bool] = [:]
    var loading = false
    var error: String?
    var lastSync: Double = 0
    var memoryTick = 0          // bumps when the server says a chat's memory changed
    var memoryChat: String?
    var imageTick = 0
    private var eventsTask: Task<Void, Never>?

    struct Snapshot: Codable {
        var characters: [Character]
        var personas: [Persona]
        var lorebooks: [Lorebook]
        var chats: [Chat]
        var settings: UserSettings
        var lastSync: Double
    }

    init() {
        if let s = DiskCache.load(Snapshot.self, "library") {
            characters = s.characters; personas = s.personas; lorebooks = s.lorebooks; chats = s.chats
            settings = s.settings; lastSync = s.lastSync
        }
    }

    func character(_ id: String?) -> Character? { characters.first { $0.id == id } }
    func persona(_ id: String?) -> Persona? { personas.first { $0.id == id } }
    func cast(of chat: Chat) -> [Character] { (chat.characterIds ?? []).compactMap { character($0) } }

    var sortedChats: [Chat] {
        chats.filter { $0.archived != true }.sorted { ($0.lastAt ?? $0.updated ?? 0) > ($1.lastAt ?? $1.updated ?? 0) }
    }

    func persist() {
        DiskCache.save(Snapshot(characters: characters, personas: personas, lorebooks: lorebooks, chats: chats,
                                settings: settings, lastSync: lastSync), "library")
    }

    @MainActor
    func refreshAll() async {
        loading = true
        defer { loading = false }
        do {
            async let s: SyncResponse = API.shared.get("/api/sync", query: ["since": "0"])
            async let st: SettingsResponse = API.shared.get("/api/settings")
            async let cat: ModelCatalog = API.shared.get("/api/models")
            let (sync, sett, models) = try await (s, st, cat)
            characters = sync.characters.filter { $0.deleted != true }
            personas = sync.personas.filter { $0.deleted != true }
            lorebooks = sync.lorebooks.filter { $0.deleted != true }
            chats = sync.chats.filter { $0.deleted != true }
            settings = sett.settings
            imageSettings = sett.images
            providersConfigured = sett.providersConfigured ?? [:]
            catalog = models
            lastSync = sync.serverTime
            error = nil
            persist()
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func refreshChats() async {
        if let s: SyncResponse = try? await API.shared.get("/api/sync", query: ["since": String(lastSync - 5)]) {
            merge(s)
        }
    }

    @MainActor
    private func merge(_ s: SyncResponse) {
        func apply<T: Identifiable>(_ list: inout [T], _ new: [T], deleted: (T) -> Bool) where T.ID == String {
            for item in new {
                list.removeAll { $0.id == item.id }
                if !deleted(item) { list.append(item) }
            }
        }
        apply(&characters, s.characters) { $0.deleted == true }
        apply(&personas, s.personas) { $0.deleted == true }
        apply(&lorebooks, s.lorebooks) { $0.deleted == true }
        apply(&chats, s.chats) { $0.deleted == true }
        characters.sort { ($0.updated ?? 0) > ($1.updated ?? 0) }
        lastSync = s.serverTime
        persist()
    }

    /// Live updates from the server (memory written, chat titled, image ready, other devices).
    @MainActor
    func startEvents() {
        eventsTask?.cancel()
        eventsTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    for try await ev in API.shared.events("/api/events") {
                        await self?.handle(ev)
                    }
                } catch {}
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    func stopEvents() { eventsTask?.cancel(); eventsTask = nil }

    @MainActor
    private func handle(_ ev: GenEvent) async {
        switch ev.type {
        case "chat.updated", "character.updated", "chat.compacted":
            await refreshChats()
        case "memory.updated", "people.updated":
            memoryTick += 1
        case "image.ready":
            imageTick += 1
        case "settings.updated":
            if let st: SettingsResponse = try? await API.shared.get("/api/settings") { settings = st.settings; imageSettings = st.images }
        default: break
        }
    }

    // MARK: mutations

    @MainActor
    func saveSettings(_ patch: [String: Any]) async {
        do {
            let r: SettingsResponse = try await API.shared.call("PATCH", "/api/settings", body: patch)
            settings = r.settings
            imageSettings = r.images
            persist()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func upsert(_ c: Character) {
        characters.removeAll { $0.id == c.id }
        characters.insert(c, at: 0)
        persist()
    }

    @MainActor
    func upsert(_ c: Chat) {
        chats.removeAll { $0.id == c.id }
        chats.insert(c, at: 0)
        persist()
    }

    @MainActor
    func deleteCharacter(_ id: String) async {
        _ = try? await API.shared.raw("DELETE", "/api/characters/\(id)")
        characters.removeAll { $0.id == id }
        persist()
    }

    @MainActor
    func deleteChat(_ id: String) async {
        _ = try? await API.shared.raw("DELETE", "/api/chats/\(id)")
        chats.removeAll { $0.id == id }
        persist()
    }

    var modelOptions: [ModelInfo] { catalog?.providers.flatMap { p in p.models.map { var m = $0; if !p.available { m.blurb = p.reason }; return m } } ?? [] }

    func modelLabel(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "Default" }
        if let m = modelOptions.first(where: { $0.id == id }) {
            return m.label + ((m.plan ?? false) ? "" : " · \(m.providerLabel ?? "")")
        }
        return id.components(separatedBy: ":").last ?? id
    }

    func providerAvailable(_ modelId: String?) -> Bool {
        let p = (modelId ?? "").components(separatedBy: ":").first ?? "cc"
        return catalog?.providers.first { $0.id == p }?.available ?? true
    }
}
