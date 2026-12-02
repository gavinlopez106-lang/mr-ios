import Foundation

// MARK: - Any JSON (styles, story state, settings blobs)

enum JSONValue: Codable, Hashable {
    case string(String), number(Double), bool(Bool), object([String: JSONValue]), array([JSONValue]), null

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else if let o = try? c.decode([String: JSONValue].self) { self = .object(o) }
        else { self = .null }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        case .object(let o): try c.encode(o)
        case .array(let a): try c.encode(a)
        case .null: try c.encodeNil()
        }
    }

    var string: String? { if case .string(let s) = self { return s }; if case .number(let n) = self { return n == n.rounded() ? String(Int(n)) : String(n) }; return nil }
    var double: Double? { if case .number(let n) = self { return n }; if case .string(let s) = self { return Double(s) }; return nil }
    var bool: Bool? { if case .bool(let b) = self { return b }; return nil }
    var object: [String: JSONValue]? { if case .object(let o) = self { return o }; return nil }
    var array: [JSONValue]? { if case .array(let a) = self { return a }; return nil }
    subscript(key: String) -> JSONValue? { object?[key] }

    var any: Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b
        case .object(let o): return o.mapValues { $0.any }
        case .array(let a): return a.map { $0.any }
        case .null: return NSNull()
        }
    }

    static func from(_ any: Any?) -> JSONValue {
        switch any {
        case let s as String: return .string(s)
        case let b as Bool: return .bool(b)
        case let n as Int: return .number(Double(n))
        case let n as Double: return .number(n)
        case let o as [String: Any]: return .object(o.mapValues { JSONValue.from($0) })
        case let a as [Any]: return .array(a.map { JSONValue.from($0) })
        default: return .null
        }
    }
}

// MARK: - Server models (snake_case on the wire, converted by the decoder)

struct MediaInfo: Codable, Hashable {
    let id: String
    let url: String
    var w: Int?
    var h: Int?
}

struct User: Codable, Hashable {
    let id: String
    var username: String
    var displayName: String?
    var isAdmin: Bool?
}

struct CharacterAppearance: Codable, Hashable {
    var description: String?
    var referenceMedia: [String]?
}

struct LoreEntry: Codable, Hashable, Identifiable {
    var id: String
    var keys: [String]
    var secondaryKeys: [String]?
    var content: String
    var enabled: Bool?
    var constant: Bool?
    var comment: String?

    init(id: String = UUID().uuidString.prefix(10).lowercased(), keys: [String] = [], content: String = "", constant: Bool = false) {
        self.id = String(id); self.keys = keys; self.content = content; self.constant = constant; self.enabled = true
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString.prefix(10).lowercased()
        keys = (try? c.decode([String].self, forKey: .keys)) ?? []
        secondaryKeys = try? c.decode([String].self, forKey: .secondaryKeys)
        content = (try? c.decode(String.self, forKey: .content)) ?? ""
        enabled = try? c.decode(Bool.self, forKey: .enabled)
        constant = try? c.decode(Bool.self, forKey: .constant)
        comment = try? c.decode(String.self, forKey: .comment)
    }
}

struct CharacterBook: Codable, Hashable {
    var name: String?
    var entries: [LoreEntry]?
}

struct ChatStub: Codable, Hashable, Identifiable {
    let id: String
    var title: String?
    var updated: Double?
    var lastMessage: String?
}

struct Character: Codable, Identifiable, Hashable {
    let id: String
    var name: String?
    var tagline: String?
    var description: String?
    var personality: String?
    var speech: String?
    var background: String?
    var likes: String?
    var dislikes: String?
    var goals: String?
    var secrets: String?
    var scenario: String?
    var firstMessage: String?
    var alternateGreetings: [String]?
    var exampleDialogue: String?
    var systemPrompt: String?
    var postHistoryInstructions: String?
    var creatorNotes: String?
    var tags: [String]?
    var appearance: CharacterAppearance?
    var avatarId: String?
    var avatar: MediaInfo?
    var backgroundId: String?
    var backgroundMedia: MediaInfo?
    var referenceImages: [MediaInfo]?
    var model: String?
    var style: [String: JSONValue]?
    var lorebookIds: [String]?
    var characterBook: CharacterBook?
    var talkativeness: Double?
    var favorite: Bool?
    var createdByAi: Bool?
    var imagePrompt: String?
    var created: Double?
    var updated: Double?
    var deleted: Bool?
    var chats: [ChatStub]?

    var displayName: String { (name?.isEmpty == false ? name : nil) ?? "Unnamed" }
    var greetings: [String] { [firstMessage].compactMap { $0 }.filter { !$0.isEmpty } + (alternateGreetings ?? []).filter { !$0.isEmpty } }
}

struct Persona: Codable, Identifiable, Hashable {
    let id: String
    var name: String?
    var description: String?
    var avatarId: String?
    var avatar: MediaInfo?
    var deleted: Bool?
    var updated: Double?
}

struct Lorebook: Codable, Identifiable, Hashable {
    let id: String
    var name: String?
    var description: String?
    var entries: [LoreEntry]?
    var deleted: Bool?
    var updated: Double?
}

struct ChatAppearance: Codable, Hashable {
    var backgroundId: String?
    var useCharacterArt: Bool?
    var blur: Double?
    var dim: Double?
    var bubbleStyle: String?        // bubbles | novel | minimal
    var bubbleOpacity: Double?
    var font: String?               // system | serif | rounded | literata | mono
    var textSize: Double?
    var lineSpacing: Double?
    var userColor: String?          // hex
    var charColor: String?
    var textColor: String?
    var showAvatars: Bool?
    var avatarShape: String?        // circle | rounded | none
}

struct Chat: Codable, Identifiable, Hashable {
    let id: String
    var title: String?
    var characterIds: [String]?
    var personaId: String?
    var lorebookIds: [String]?
    var model: String?
    var style: [String: JSONValue]?
    var appearance: ChatAppearance?
    var scenario: String?
    var systemPrompt: String?
    var lastMessage: String?
    var lastAt: Double?
    var created: Double?
    var updated: Double?
    var leafId: String?
    var memory: [String: JSONValue]?
    var autoImages: Bool?
    var surprises: Bool?
    var pinned: Bool?
    var archived: Bool?
    var deleted: Bool?
    var generating: Bool?
    var generationId: String?
    var backgroundMedia: MediaInfo?
}

struct Siblings: Codable, Hashable {
    var count: Int
    var index: Int
    var ids: [String]
}

struct MessageImage: Codable, Hashable {
    var imageId: String?
    var media: MediaInfo?
}

struct MessageUsage: Codable, Hashable {
    var input: Int?
    var output: Int?
    var cacheRead: Int?
    var cacheWrite: Int?
    var cost: Double?
    var plan: Bool?
    var ms: Int?
}

struct Message: Codable, Identifiable, Hashable {
    let id: String
    var chatId: String?
    var parentId: String?
    var role: String
    var speakerId: String?
    var content: String
    var status: String?
    var model: String?
    var created: Double?
    var updated: Double?
    var hidden: Bool?
    var edited: Bool?
    var images: [MessageImage]?
    var remembered: Bool?
    var error: String?
    var event: String?
    var usage: MessageUsage?
    var siblings: Siblings?

    var isUser: Bool { role == "user" }
    var isAssistant: Bool { role == "assistant" }
}

struct MessagesPage: Codable {
    var messages: [Message]
    var hasMore: Bool?
    var leafId: String?
    var total: Int?
}

struct ChatDetail: Codable {
    var chat: Chat
    var messages: [Message]
    var hasMore: Bool?
    var leafId: String?
}

struct GenerationStart: Codable {
    var generationId: String
    var messageId: String
    var status: String?
    var userMessage: Message?
    var message: Message?
}

struct GenEvent: Codable {
    var type: String
    var text: String?
    var offset: Int?
    var message: Message?
    var error: String?
    var kind: String?
}

struct Memory: Codable, Identifiable, Hashable {
    let id: String
    var chatId: String?
    var kind: String?
    var title: String?
    var content: String
    var quote: String?
    var importance: Double?
    var pinned: Bool?
    var knownBy: [String]?
    var entities: [String]?
    var sourceIds: [String]?
    var storyTime: String?
    var origin: String?
    var created: Double?
    var updated: Double?
}

/// Someone in the story besides the cast and the user (a classmate, a rival, a shopkeeper): made by the storyteller
/// when they first appear, kept up to date by the memory keeper; Gavin can edit or add them.
struct Person: Codable, Identifiable, Hashable {
    let id: String
    var chatId: String?
    var name: String
    var aka: String?
    var summary: String
    var origin: String?
    var edited: Bool?
    var created: Double?
    var updated: Double?
}

struct Chapter: Codable, Identifiable, Hashable {
    let id: String
    var level: Int?
    var title: String?
    var content: String
    var tokens: Int?
    var created: Double?
}

struct StoryStats: Codable, Hashable {
    var memories: Int?
    var pinned: Int?
    var people: Int?
    var messages: Int?
    var liveMessages: Int?
    var liveTokens: Int?
    var chapters: Int?
}

struct StoryJob: Codable, Hashable {
    var id: Int
    var kind: String
    var status: String
    var error: String?
}

struct StoryState: Codable {
    var chapters: [Chapter]
    var state: JSONValue?
    var stats: StoryStats?
    var jobs: [StoryJob]?
}

struct ModelInfo: Codable, Hashable, Identifiable {
    let id: String
    var label: String
    var provider: String?
    var providerLabel: String?
    var blurb: String?
    var vision: Bool?
    var plan: Bool?
}

struct ProviderInfo: Codable, Hashable, Identifiable {
    let id: String
    var label: String
    var available: Bool
    var reason: String?
    var models: [ModelInfo]
}

struct ModelCatalog: Codable {
    var providers: [ProviderInfo]
    var `default`: String?
}

struct ImageProviderInfo: Codable, Hashable {
    var id: String
    var label: String
    var available: Bool
    var reason: String?
    var estimate: Double?
    var paid: Bool?
}

struct ImageSettings: Codable, Hashable {
    var provider: String?
    var quality: String?
    var openaiModel: String?
    var monthlyCap: Double?
    var providers: [ImageProviderInfo]?
}

struct ThemeSettings: Codable, Hashable {
    var id: String?
    var accent: String?
    var base: String?
    var background: String?
}

struct UserSettings: Codable, Hashable {
    var model: String?
    var memoryModel: String?
    var lightModel: String?
    var creatorModel: String?
    var fallbackModel: String?
    var style: [String: JSONValue]?
    var personaName: String?
    var defaultPersonaId: String?
    var theme: ThemeSettings?
    var appearance: ChatAppearance?
    var autoImages: Bool?
    var systemPrompt: String?
    var haptics: Bool?
    var onboarded: Bool?
}

struct SettingsResponse: Codable {
    var settings: UserSettings
    var images: ImageSettings?
    var providersConfigured: [String: Bool]?
}

struct ImageItem: Codable, Identifiable, Hashable {
    let id: String
    var chatId: String?
    var messageId: String?
    var characterId: String?
    var kind: String?
    var prompt: String?
    var status: String?
    var cost: Double?
    var error: String?
    var created: Double?
    var media: MediaInfo?
}

struct UsageBucket: Codable, Hashable {
    var calls: Int?
    var input: Int?
    var output: Int?
    var cacheRead: Int?
    var cacheWrite: Int?
    var cost: Double?
}

struct UsageDay: Codable, Hashable, Identifiable {
    var day: String
    var calls: Int?
    var input: Int?
    var output: Int?
    var cacheRead: Int?
    var cacheWrite: Int?
    var cost: Double?
    var id: String { day }
}

struct PlanWindow: Codable, Hashable {
    var pct: Double?
    var resetsAt: Double?
}

struct UsageTotals: Codable, Hashable {
    var input: Int?
    var output: Int?
    var cacheRead: Int?
    var cacheWrite: Int?
    var costApi: Double?
    var costPlanEquiv: Double?
    var calls: Int?
}

struct UsageMonth: Codable, Hashable {
    var apiCost: Double?
    var imageCost: Double?
    var imageCap: Double?
}

struct UsageSummary: Codable {
    var days: Int?
    var totals: UsageTotals
    var cacheHitRate: Double?
    var avgReplyMs: Int?
    var byKind: [String: UsageBucket]?
    var byDay: [UsageDay]?
    var plan: [String: JSONValue]?
    var planLimitedUntil: Double?
    var month: UsageMonth?
}

struct CreatorResult: Codable {
    var card: [String: JSONValue]
    var avatar: MediaInfo?
    var character: Character?
}

struct SyncResponse: Codable {
    var serverTime: Double
    var characters: [Character]
    var personas: [Persona]
    var lorebooks: [Lorebook]
    var chats: [Chat]
}

struct AuthResponse: Codable {
    var token: String
    var user: User
}

struct Health: Codable {
    var ok: Bool
    var version: String?
    var planEngine: Bool?
    var planReason: String?
}

// MARK: - helpers

extension Double {
    var date: Date { Date(timeIntervalSince1970: self) }
}

extension Date {
    var relative: String {
        let f = RelativeDateTimeFormatter()
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }
}
