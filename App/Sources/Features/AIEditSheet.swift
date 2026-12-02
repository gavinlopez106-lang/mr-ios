import SwiftUI

/// "Tweak with AI" (Gavin 2026-12-02: "an ai edit for the characters so you can tweak a character with ai"). Say what
/// should change; the server proposes new versions of only the fields involved; review before/after, then apply.
struct AIEditSheet: View {
    let character: Character
    var onApplied: (Character) -> Void = { _ in }
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var instruction = ""
    @State private var busy = false
    @State private var proposal: Proposal?
    @State private var error: String?
    @State private var applying = false

    struct Proposal: Codable {
        var summary: String?
        var changes: [String: JSONValue]
        var before: [String: JSONValue]?
    }

    private let ideas = ["Make them warmer", "More flirty", "Give them a dark secret", "Make the opening shorter",
                         "More playful and teasing", "Add a rival in their past", "Make them shy around me", "Older and more mature"]

    private static let labels: [String: String] = [
        "name": "Name", "tagline": "Tagline", "description": "At a glance", "appearance": "Appearance",
        "personality": "Personality", "speech": "How they talk", "background": "Background", "likes": "Likes",
        "dislikes": "Dislikes", "goals": "What they want", "secrets": "Secrets", "scenario": "Scenario",
        "first_message": "Opening message", "alternate_greetings": "Other openings", "example_dialogue": "Example dialogue",
        "tags": "Tags"]

    var body: some View {
        SheetScaffold(title: "Tweak \(character.displayName)") {
            if let proposal {
                review(proposal)
            } else {
                HStack(spacing: 12) {
                    Avatar(media: character.avatar, name: character.displayName, size: 52, shape: "rounded")
                    Text("Describe what should change. MR rewrites only what's needed and shows you before anything is saved.")
                        .font(.system(size: 14)).foregroundStyle(p.secondary)
                }
                TextArea(placeholder: "e.g. Make her softer with me but still sharp with everyone else", text: $instruction, minHeight: 110)
                    .accessibilityIdentifier("aiedit-text")
                FlowLayout(spacing: 8) {
                    ForEach(ideas, id: \.self) { idea in
                        Button { instruction = idea; Haptics.select() } label: { Chip(text: idea) }
                    }
                }
                if let error { Text(error).font(.system(size: 14)).foregroundStyle(Color(hex: "#FF8A80")) }
                Button { Task { await propose() } } label: {
                    if busy {
                        HStack(spacing: 10) { ProgressView().tint(p.onAccent); Text("Rewriting…") }
                    } else { Label("Tweak with AI", systemImage: "wand.and.stars") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(instruction.trimmingCharacters(in: .whitespaces).isEmpty || busy)
                .accessibilityIdentifier("aiedit-go")
            }
        }
    }

    @ViewBuilder
    private func review(_ pr: Proposal) -> some View {
        if let s = pr.summary, !s.isEmpty {
            Label(s, systemImage: "wand.and.stars").font(.system(size: 15, weight: .medium)).foregroundStyle(p.text)
        }
        if pr.changes.isEmpty {
            Text("Nothing needed changing for that. Try saying it another way.").font(.system(size: 14)).foregroundStyle(p.secondary)
        }
        ForEach(pr.changes.keys.sorted(), id: \.self) { key in
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: Self.labels[key] ?? key)
                if let old = text(pr.before?[key]), !old.isEmpty {
                    Text(old).font(.system(size: 13)).foregroundStyle(p.secondary).strikethrough(color: p.secondary.opacity(0.5))
                        .lineLimit(4)
                }
                Text(text(pr.changes[key]) ?? "").font(.system(size: 15)).foregroundStyle(p.text).lineSpacing(2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.accent.opacity(0.3), lineWidth: 1))
        }
        Button { Task { await apply(pr) } } label: {
            if applying { ProgressView().tint(p.onAccent) } else { Label("Apply changes", systemImage: "checkmark") }
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(pr.changes.isEmpty || applying)
        .accessibilityIdentifier("aiedit-apply")
        HStack(spacing: 10) {
            Button { Task { await propose() } } label: { Label("Try again", systemImage: "arrow.counterclockwise") }
                .buttonStyle(GhostButtonStyle())
            Button { withAnimation(.smooth) { proposal = nil } } label: { Label("Change request", systemImage: "pencil") }
                .buttonStyle(GhostButtonStyle())
        }
    }

    private func text(_ v: JSONValue?) -> String? {
        guard let v else { return nil }
        if let a = v.array { return a.compactMap { $0.string }.joined(separator: a.count > 3 ? ", " : "\n\n") }
        return v.string
    }

    @MainActor
    private func propose() async {
        busy = true
        error = nil
        defer { busy = false }
        Haptics.medium()
        do {
            let pr: Proposal = try await API.shared.call("POST", "/api/characters/\(character.id)/ai-edit",
                                                         body: ["instruction": instruction], timeout: 240)
            withAnimation(.smooth(duration: 0.4)) { proposal = pr }
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
            Haptics.error()
        }
    }

    @MainActor
    private func apply(_ pr: Proposal) async {
        applying = true
        defer { applying = false }
        do {
            let c: Character = try await API.shared.call("POST", "/api/characters/\(character.id)/ai-edit/apply",
                                                        body: ["changes": pr.changes.mapValues { $0.any }])
            library.upsert(c)
            onApplied(c)
            Haptics.success()
            dismiss()
        } catch { self.error = error.localizedDescription }
    }
}
