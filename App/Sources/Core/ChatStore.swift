import Foundation
import Observation
import SwiftUI

/// One open conversation: the visible branch, live streaming, and every action on messages.
@Observable
final class ChatStore {
    enum Phase: Equatable { case idle, waiting, streaming }

    let chatId: String
    var chat: Chat?
    var messages: [Message] = []
    var hasMore = false
    var phase: Phase = .idle
    var streamingId: String?
    var generationId: String?
    var error: String?
    var notice: String?
    var loading = false
    private var streamTask: Task<Void, Never>?
    private var received = 0

    init(chatId: String, cached: Chat? = nil) {
        self.chatId = chatId
        self.chat = cached
        if let page = DiskCache.load([Message].self, "chat-\(chatId)") { messages = page }
    }

    var isBusy: Bool { phase != .idle }

    private func cache() { DiskCache.save(Array(messages.suffix(120)), "chat-\(chatId)") }

    @MainActor
    func load() async {
        loading = messages.isEmpty
        defer { loading = false }
        do {
            let d: ChatDetail = try await API.shared.get("/api/chats/\(chatId)", query: ["limit": "80"])
            chat = d.chat
            if streamingId == nil { messages = d.messages }
            hasMore = d.hasMore ?? false
            cache()
            if let gid = d.chat.generationId, d.chat.generating == true, streamTask == nil,
               let last = d.messages.last, last.isAssistant {
                attach(gid, messageId: last.id, already: last.content.unicodeScalars.count)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func loadOlder() async {
        guard hasMore, let first = messages.first else { return }
        if let p: MessagesPage = try? await API.shared.get("/api/chats/\(chatId)/messages", query: ["before": first.id, "limit": "60"]) {
            messages.insert(contentsOf: p.messages, at: 0)
            hasMore = p.hasMore ?? false
        }
    }

    // MARK: streaming

    @MainActor
    private func attach(_ gid: String, messageId: String, already: Int = 0) {
        streamTask?.cancel()
        generationId = gid
        streamingId = messageId
        received = already
        phase = already > 0 ? .streaming : .waiting
        streamTask = Task { [weak self] in
            guard let self else { return }
            var attempts = 0
            while !Task.isCancelled {
                do {
                    for try await ev in API.shared.events("/api/generations/\(gid)/stream", query: ["offset": String(self.received)]) {
                        await self.apply(ev)
                    }
                    if self.phase == .idle { break }
                    attempts += 1
                } catch {
                    attempts += 1
                }
                if self.phase == .idle || attempts > 20 { break }
                try? await Task.sleep(nanoseconds: UInt64(min(4.0, 0.5 * Double(attempts)) * 1_000_000_000))
            }
            await MainActor.run {
                if self.phase != .idle { self.finishStreaming() ; Task { await self.load() } }
                self.streamTask = nil
            }
        }
    }

    @MainActor
    private func apply(_ ev: GenEvent) {
        switch ev.type {
        case "delta":
            // offsets count Unicode scalars (the server is Python: len() = code points), not Characters
            guard let t = ev.text, let off = ev.offset, off <= received else { return }
            let scalars = Array(t.unicodeScalars)
            let skip = received - off
            guard skip < scalars.count else { return }
            var view = String.UnicodeScalarView()
            view.append(contentsOf: scalars[skip...])
            let fresh = String(view)
            if phase == .waiting { Haptics.soft() }
            phase = .streaming
            received += scalars.count - skip
            if let i = messages.lastIndex(where: { $0.id == streamingId }) {
                messages[i].content += fresh
            }
        case "reset":
            received = 0
            if let i = messages.lastIndex(where: { $0.id == streamingId }) { messages[i].content = "" }
        case "done", "cancelled", "error":
            if let m = ev.message, let i = messages.lastIndex(where: { $0.id == m.id }) {
                withAnimation(.smooth(duration: 0.25)) { messages[i] = m }
            }
            if ev.type == "error" {
                error = ev.error ?? "The reply failed."
                Haptics.error()
            } else if ev.type == "done" {
                Haptics.light()
            }
            finishStreaming()
            cache()
        default: break
        }
    }

    @MainActor
    private func finishStreaming() {
        phase = .idle
        streamingId = nil
        generationId = nil
    }

    // MARK: actions

    @MainActor
    func send(_ text: String, speakerId: String? = nil) async {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        error = nil
        Haptics.medium()
        let temp = Message(id: "local-\(UUID().uuidString)", chatId: chatId, parentId: messages.last?.id, role: "user",
                           speakerId: nil, content: t, status: "sending")
        withAnimation(.smooth(duration: 0.3)) { messages.append(temp) }
        phase = .waiting
        do {
            var body: [String: Any] = ["content": t]
            if let speakerId { body["speaker_id"] = speakerId }
            let g: GenerationStart = try await API.shared.call("POST", "/api/chats/\(chatId)/send", body: body)
            if let i = messages.firstIndex(where: { $0.id == temp.id }) {
                messages[i] = g.userMessage ?? temp
            }
            appendPlaceholder(g.messageId, parent: g.userMessage?.id)
            attach(g.generationId, messageId: g.messageId)
        } catch {
            messages.removeAll { $0.id == temp.id }
            phase = .idle
            self.error = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func appendPlaceholder(_ id: String, parent: String?, speaker: String? = nil) {
        let p = Message(id: id, chatId: chatId, parentId: parent, role: "assistant", speakerId: speaker, content: "", status: "streaming")
        withAnimation(.smooth(duration: 0.3)) { messages.append(p) }
    }

    @MainActor
    func regenerate(_ m: Message) async {
        guard m.isAssistant else { return }
        error = nil
        Haptics.medium()
        do {
            let g: GenerationStart = try await API.shared.call("POST", "/api/messages/\(m.id)/regenerate")
            if g.status == "done", let msg = g.message {   // a greeting: the next one, instantly
                await reloadPath()
                _ = msg
                return
            }
            if let i = messages.firstIndex(where: { $0.id == m.id }) {
                messages.removeSubrange(i...)
            }
            var placeholder = Message(id: g.messageId, chatId: chatId, parentId: m.parentId, role: "assistant",
                                      speakerId: m.speakerId, content: "", status: "streaming")
            if let s = m.siblings { placeholder.siblings = Siblings(count: s.count + 1, index: s.count, ids: s.ids + [g.messageId]) }
            withAnimation(.smooth(duration: 0.25)) { messages.append(placeholder) }
            attach(g.generationId, messageId: g.messageId)
        } catch {
            self.error = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    func continueStory(speakerId: String? = nil) async {
        error = nil
        Haptics.medium()
        do {
            var body: [String: Any] = [:]
            if let speakerId { body["speaker_id"] = speakerId }
            let g: GenerationStart = try await API.shared.call("POST", "/api/chats/\(chatId)/continue", body: body)
            if let u = g.userMessage { messages.append(u) }
            appendPlaceholder(g.messageId, parent: g.userMessage?.id, speaker: speakerId)
            attach(g.generationId, messageId: g.messageId)
        } catch {
            self.error = error.localizedDescription
        }
    }

    @MainActor
    func swipe(_ m: Message, by delta: Int) async {
        guard let s = m.siblings else { return }
        let target = s.index + delta
        if target >= s.count, m.isAssistant {   // swiping past the last version writes a new one
            await regenerate(m)
            return
        }
        guard target >= 0, target < s.count else { Haptics.rigid(); return }
        Haptics.select()
        do {
            let p: MessagesPage = try await API.shared.call("POST", "/api/messages/\(s.ids[target])/select")
            withAnimation(.smooth(duration: 0.25)) { messages = p.messages }
            hasMore = p.hasMore ?? false
            cache()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func edit(_ m: Message, to text: String) async {
        do {
            let updated: Message = try await API.shared.call("PATCH", "/api/messages/\(m.id)", body: ["content": text])
            if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i] = updated }
            Haptics.success()
            cache()
        } catch { self.error = error.localizedDescription }
    }

    /// Edit a user message as a new branch and get a fresh reply (the old version stays as a sibling).
    @MainActor
    func branch(_ m: Message, to text: String) async {
        do {
            let g: GenerationStart = try await API.shared.call("POST", "/api/messages/\(m.id)/branch", body: ["content": text])
            if let i = messages.firstIndex(where: { $0.id == m.id }) { messages.removeSubrange(i...) }
            if let u = g.userMessage { messages.append(u) }
            appendPlaceholder(g.messageId, parent: g.userMessage?.id)
            attach(g.generationId, messageId: g.messageId)
            Haptics.medium()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func delete(_ m: Message) async {
        do {
            let p: MessagesPage = try await API.shared.call("DELETE", "/api/messages/\(m.id)")
            withAnimation(.smooth) { messages = p.messages }
            Haptics.warning()
            cache()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func remember(_ m: Message) async {
        do {
            let _: Memory = try await API.shared.call("POST", "/api/messages/\(m.id)/remember", body: [String: String](), timeout: 120)
            if let i = messages.firstIndex(where: { $0.id == m.id }) { messages[i].remembered = true }
            notice = "Saved to memory"
            Haptics.success()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func cancel() async {
        guard let gid = generationId else { return }
        Haptics.rigid()
        _ = try? await API.shared.raw("POST", "/api/generations/\(gid)/cancel")
    }

    /// Arm a surprise event for the next message (the director writes one that fits the scene).
    @MainActor
    func surprise() async {
        do {
            _ = try await API.shared.raw("POST", "/api/chats/\(chatId)/surprise", timeout: 90)
            notice = "Something unexpected is coming…"
            Haptics.light()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func illustrate(_ m: Message?) async {
        do {
            var body: [String: Any] = ["kind": "scene", "chat_id": chatId]
            if let m { body["message_id"] = m.id }
            let _: ImageItem = try await API.shared.call("POST", "/api/images", body: body)
            notice = "Painting the sceneâ€¦"
            Haptics.light()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    func reloadPath() async {
        if let p: MessagesPage = try? await API.shared.get("/api/chats/\(chatId)/messages", query: ["limit": "80"]) {
            withAnimation(.smooth) { messages = p.messages }
            hasMore = p.hasMore ?? false
            cache()
        }
    }

    @MainActor
    func updateChat(_ patch: [String: Any]) async {
        do {
            let c: Chat = try await API.shared.call("PATCH", "/api/chats/\(chatId)", body: patch)
            chat = c
        } catch { self.error = error.localizedDescription }
    }

    /// Back from the background: pick the stream up again where it stopped.
    @MainActor
    func resume() async {
        if let gid = generationId, streamTask == nil, let sid = streamingId {
            attach(gid, messageId: sid, already: received)
        } else if phase == .idle {
            await load()
        }
    }
}
