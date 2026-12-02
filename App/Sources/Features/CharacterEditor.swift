import PhotosUI
import SwiftUI

/// Create or edit a character by hand. Gavin 2026-12-02: the form was "way too much ... for just giving it a
/// personality", so it is four boxes (name, who they are, scenario, opening); everything else folds under More.
struct CharacterEditor: View {
    let character: Character?
    var onSaved: ((Character) -> Void)? = nil
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var tagline = ""
    @State private var tags = ""
    @State private var description = ""
    @State private var appearance = ""
    @State private var personality = ""
    @State private var speech = ""
    @State private var background = ""
    @State private var likes = ""
    @State private var dislikes = ""
    @State private var goals = ""
    @State private var secrets = ""
    @State private var scenario = ""
    @State private var greetings: [String] = [""]
    @State private var examples = ""
    @State private var systemPrompt = ""
    @State private var postHistory = ""
    @State private var model = ""
    @State private var talkativeness = 0.5
    @State private var lore: [LoreEntry] = []
    @State private var avatarId: String?
    @State private var avatar: MediaInfo?
    @State private var photo: PhotosPickerItem?
    @State private var saving = false
    @State private var error: String?
    @State private var open: Set<String> = []

    var body: some View {
        SheetScaffold(title: character == nil ? "New character" : "Edit \(character?.displayName ?? "")",
                      trailing: AnyView(Button("Save") { Task { await save() } }.fontWeight(.semibold).disabled(name.isEmpty || saving))) {
            portraitPicker
            labeled("Name") { LineField(placeholder: "Who are they?", text: $name).accessibilityIdentifier("char-name") }
            labeled("Who they are", "Personality, how they talk, what they want") {
                TextArea(placeholder: "A quiet, blunt girl who says exactly what she thinks. Doesn't let people in easily, but is secretly kind. Talks short and flat.", text: $personality, minHeight: 130)
            }
            labeled("Scenario", "Where the story starts") { TextArea(placeholder: "{{user}} and {{char}} get paired up for a school project.", text: $scenario) }
            labeled("Opening message") {
                TextArea(placeholder: "*Actions in asterisks.* \"Dialogue in quotes.\"", text: $greetings[0], minHeight: 120)
            }
            section("more", "More") {
                labeled("Tagline", "One line that makes you want to talk to them") { LineField(placeholder: "Cartographer of impossible places", text: $tagline) }
                labeled("Tags", "Comma separated") { LineField(placeholder: "fantasy, mystery, slow burn", text: $tags) }
                labeled("Appearance", "Keeps pictures consistent") { TextArea(placeholder: "Hair, eyes, build, clothes, anything distinctive.", text: $appearance) }
                labeled("At a glance") { TextArea(placeholder: "Optional", text: $description) }
                labeled("How they talk") { TextArea(placeholder: "Optional", text: $speech) }
                labeled("Background") { TextArea(placeholder: "Optional", text: $background) }
                HStack(spacing: 10) {
                    labeled("Likes") { TextArea(placeholder: "…", text: $likes, minHeight: 70) }
                    labeled("Dislikes") { TextArea(placeholder: "…", text: $dislikes, minHeight: 70) }
                }
                labeled("What they want") { TextArea(placeholder: "Optional", text: $goals, minHeight: 70) }
                labeled("Secrets", "Only they know these, until the story reveals them") { TextArea(placeholder: "Optional", text: $secrets, minHeight: 70) }
                ForEach(greetings.indices.dropFirst(), id: \.self) { i in
                    labeled("Alternate opening \(i)") {
                        TextArea(placeholder: "*Actions in asterisks.* \"Dialogue in quotes.\"", text: $greetings[i], minHeight: 120)
                    }
                }
                Button { greetings.append("") } label: { Label("Add another opening", systemImage: "plus") }
                    .font(.system(size: 14, weight: .medium))
                labeled("Example dialogue", "Shows the voice; never part of the story") {
                    TextArea(placeholder: "{{user}}: …\n{{char}}: …", text: $examples)
                }
            }
            section("lore", "Lore (\(lore.count))") {
                Text("Facts about the world or their past that come up when a keyword appears in the chat.")
                    .font(.system(size: 13)).foregroundStyle(p.secondary)
                ForEach($lore) { $e in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            LineField(placeholder: "Keywords, comma separated", text: Binding(get: { e.keys.joined(separator: ", ") },
                                                                                             set: { e.keys = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                            Button { lore.removeAll { $0.id == e.id } } label: { Image(systemName: "trash").foregroundStyle(p.secondary) }
                        }
                        TextArea(placeholder: "What's true about it.", text: $e.content, minHeight: 60)
                        Toggle("Always included", isOn: Binding(get: { e.constant ?? false }, set: { e.constant = $0 }))
                            .font(.system(size: 14)).tint(p.accent)
                    }
                    .padding(12).background(p.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                Button { lore.append(LoreEntry()) } label: { Label("Add lore entry", systemImage: "plus") }.font(.system(size: 14, weight: .medium))
            }
            section("advanced", "Advanced") {
                labeled("Model for this character") { ModelPicker(selection: $model, allowDefault: true) }
                labeled("Talkativeness in groups") { Slider(value: $talkativeness, in: 0...1).tint(p.accent) }
                labeled("Character instructions", "Extra rules for how this character is played") {
                    TextArea(placeholder: "Optional", text: $systemPrompt)
                }
                labeled("Reminder after the chat", "Sent with every turn, e.g. \"Keep replies short\"") {
                    TextArea(placeholder: "Optional", text: $postHistory, minHeight: 60)
                }
            }
            if let error { Text(error).foregroundStyle(Color(hex: "#FF8A80")).font(.system(size: 14)) }
        }
        .onAppear(perform: fill)
        .onChange(of: photo) { _, item in Task { await upload(item) } }
    }

    private var portraitPicker: some View {
        HStack(spacing: 16) {
            Avatar(media: avatar, name: name.isEmpty ? "?" : name, size: 92, shape: "rounded")
            VStack(alignment: .leading, spacing: 8) {
                PhotosPicker(selection: $photo, matching: .images) {
                    Label(avatar == nil ? "Add a portrait" : "Change portrait", systemImage: "photo")
                        .font(.system(size: 15, weight: .medium))
                }
                Text("Square works best. It's also the reference for generated pictures.")
                    .font(.system(size: 12)).foregroundStyle(p.secondary)
            }
        }
    }

    @ViewBuilder
    private func section<C: View>(_ id: String, _ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(.smooth(duration: 0.3)) { if open.contains(id) { open.remove(id) } else { open.insert(id) } }
                Haptics.select()
            } label: {
                HStack {
                    Text(title).font(MRFont.display(20)).foregroundStyle(p.text)
                    Spacer()
                    Image(systemName: "chevron.down").rotationEffect(.degrees(open.contains(id) ? 0 : -90)).foregroundStyle(p.secondary)
                }
            }
            if open.contains(id) { content() }
        }
        .padding(.top, 6)
    }

    private func labeled<C: View>(_ label: String, _ hint: String? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) { FieldLabel(text: label, hint: hint); content() }
    }

    private func fill() {
        guard let c = character else { return }
        name = c.name ?? ""; tagline = c.tagline ?? ""; tags = (c.tags ?? []).joined(separator: ", ")
        description = c.description ?? ""; appearance = c.appearance?.description ?? ""; personality = c.personality ?? ""
        speech = c.speech ?? ""; background = c.background ?? ""; likes = c.likes ?? ""; dislikes = c.dislikes ?? ""
        goals = c.goals ?? ""; secrets = c.secrets ?? ""; scenario = c.scenario ?? ""
        greetings = c.greetings.isEmpty ? [""] : c.greetings
        examples = c.exampleDialogue ?? ""; systemPrompt = c.systemPrompt ?? ""; postHistory = c.postHistoryInstructions ?? ""
        model = c.model ?? ""; talkativeness = c.talkativeness ?? 0.5; lore = c.characterBook?.entries ?? []
        avatarId = c.avatarId; avatar = c.avatar
    }

    @MainActor
    private func upload(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data),
              let jpg = img.resizedJPEG(max: 1536) else { return }
        do {
            let m: MediaInfo = try await API.shared.call("POST", "/api/media", body: ["data": jpg.base64EncodedString(), "kind": "avatar"], timeout: 120)
            avatarId = m.id
            avatar = m
            Haptics.success()
        } catch { self.error = error.localizedDescription }
    }

    @MainActor
    private func save() async {
        saving = true
        defer { saving = false }
        let gs = greetings.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        var refs = character?.appearance?.referenceMedia ?? []
        if let avatarId, !refs.contains(avatarId) { refs.insert(avatarId, at: 0) }
        var body: [String: Any] = [
            "name": name, "tagline": tagline, "description": description, "personality": personality, "speech": speech,
            "background": background, "likes": likes, "dislikes": dislikes, "goals": goals, "secrets": secrets,
            "scenario": scenario, "first_message": gs.first ?? "", "alternate_greetings": Array(gs.dropFirst()),
            "example_dialogue": examples, "system_prompt": systemPrompt, "post_history_instructions": postHistory,
            "tags": tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty },
            "appearance": ["description": appearance, "reference_media": refs], "talkativeness": talkativeness,
            "model": model,
            "character_book": ["entries": lore.map { ["id": $0.id, "keys": $0.keys, "content": $0.content, "constant": $0.constant ?? false, "enabled": true] }],
        ]
        if let avatarId { body["avatar_id"] = avatarId }
        do {
            let saved: Character
            if let c = character {
                saved = try await API.shared.call("PATCH", "/api/characters/\(c.id)", body: body)
            } else {
                saved = try await API.shared.call("POST", "/api/characters", body: body)
            }
            library.upsert(saved)
            Haptics.success()
            onSaved?(saved)
            dismiss()
        } catch { self.error = error.localizedDescription; Haptics.error() }
    }
}

extension UIImage {
    func resizedJPEG(max side: CGFloat, quality: CGFloat = 0.86) -> Data? {
        let scale = min(1, side / max(size.width, size.height))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let fmt = UIGraphicsImageRendererFormat.default()
        fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: target, format: fmt).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
        return img.jpegData(compressionQuality: quality)
    }
}

/// Model choice grouped by provider; unavailable providers show why.
struct ModelPicker: View {
    @Binding var selection: String
    var allowDefault = false
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p

    var body: some View {
        Menu {
            if allowDefault { Button("Default") { selection = "" } }
            ForEach(library.catalog?.providers ?? []) { prov in
                Section(prov.label + (prov.available ? "" : " (not set up)")) {
                    ForEach(prov.models) { m in
                        Button {
                            selection = m.id
                            Haptics.select()
                        } label: {
                            if selection == m.id { Label(m.label, systemImage: "checkmark") } else { Text(m.label) }
                        }
                        .disabled(!prov.available)
                    }
                }
            }
        } label: {
            HStack {
                Text(selection.isEmpty ? "Default" : library.modelLabel(selection)).foregroundStyle(p.text)
                Spacer()
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 13)).foregroundStyle(p.secondary)
            }
            .padding(.horizontal, 14).frame(height: 48)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
        }
    }
}
