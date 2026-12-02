import PhotosUI
import SwiftUI

/// Look and feel of one chat, with a live preview. "Use for all chats" saves it as the default.
struct ChatAppearanceSheet: View {
    let store: ChatStore
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var a = ChatAppearance()
    @State private var photo: PhotosPickerItem?
    @State private var bgMedia: MediaInfo?
    @State private var forAll = false
    @State private var userColor = Color.clear
    @State private var charColor = Color.clear
    @State private var uploading = false

    private var cast: [Character] { store.chat.map { library.cast(of: $0) } ?? [] }

    var body: some View {
        SheetScaffold(title: "Look and feel", trailing: AnyView(Button("Done") { Task { await save() } }.fontWeight(.semibold))) {
            preview
            group("Background") {
                HStack(spacing: 10) {
                    Button { a.backgroundId = nil; bgMedia = nil; a.useCharacterArt = true; Haptics.select() } label: {
                        Chip(text: "Character art", selected: a.backgroundId == nil && a.useCharacterArt != false)
                    }
                    Button { a.backgroundId = nil; bgMedia = nil; a.useCharacterArt = false; Haptics.select() } label: {
                        Chip(text: "Ambient", selected: a.backgroundId == nil && a.useCharacterArt == false)
                    }
                    PhotosPicker(selection: $photo, matching: .images) {
                        if uploading { ProgressView() } else { Chip(text: "Photo…", selected: a.backgroundId != nil, icon: "photo") }
                    }
                }
                slider("Blur", value: binding(\.blur, 26), range: 0...60)
                slider("Dim", value: binding(\.dim, 0.5), range: 0...0.9)
            }
            group("Messages") {
                Picker("Style", selection: Binding(get: { a.bubbleStyle ?? "bubbles" }, set: { a.bubbleStyle = $0; Haptics.select() })) {
                    Text("Bubbles").tag("bubbles"); Text("Novel").tag("novel"); Text("Minimal").tag("minimal")
                }
                .pickerStyle(.segmented)
                slider("Bubble opacity", value: binding(\.bubbleOpacity, 0.82), range: 0.1...1)
                HStack {
                    ColorPicker("Your bubble", selection: $userColor, supportsOpacity: false)
                    Spacer(minLength: 20)
                    ColorPicker("Their bubble", selection: $charColor, supportsOpacity: false)
                }
                .font(.system(size: 15)).foregroundStyle(p.text)
                Toggle("Show avatars", isOn: Binding(get: { a.showAvatars ?? true }, set: { a.showAvatars = $0 }))
                    .tint(p.accent).font(.system(size: 15)).foregroundStyle(p.text)
                Picker("Avatar shape", selection: Binding(get: { a.avatarShape ?? "circle" }, set: { a.avatarShape = $0 })) {
                    Text("Circle").tag("circle"); Text("Rounded").tag("rounded")
                }
                .pickerStyle(.segmented)
            }
            group("Text") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(MRFont.readingOptions, id: \.0) { id, label in
                            Button { a.font = id; Haptics.select() } label: {
                                Text(label).font(MRFont.reading(id, size: 15))
                                    .padding(.horizontal, 14).padding(.vertical, 9)
                                    .foregroundStyle((a.font ?? "system") == id ? p.onAccent : p.text)
                                    .background((a.font ?? "system") == id ? AnyShapeStyle(p.accent) : AnyShapeStyle(p.elevated), in: Capsule())
                            }
                        }
                    }
                }
                slider("Size", value: binding(\.textSize, 16), range: 13...24)
                slider("Line spacing", value: binding(\.lineSpacing, 4), range: 0...12)
            }
            Toggle("Use this look for all chats", isOn: $forAll).tint(p.accent).font(.system(size: 15, weight: .medium)).foregroundStyle(p.text)
            Button("Reset to default") {
                a = ChatAppearance(); bgMedia = nil
                userColor = p.userBubble; charColor = p.charBubble
            }
            .buttonStyle(GhostButtonStyle())
        }
        .onAppear {
            a = store.chat?.appearance ?? library.settings.appearance ?? ChatAppearance()
            bgMedia = store.chat?.backgroundMedia
            let r = ResolvedAppearance(a, fallback: nil, palette: p)
            userColor = r.userColor; charColor = r.charColor
        }
        .onChange(of: photo) { _, item in Task { await upload(item) } }
        .onChange(of: userColor) { _, c in a.userColor = c.hex }
        .onChange(of: charColor) { _, c in a.charColor = c.hex }
    }

    private var preview: some View {
        let r = ResolvedAppearance(a, fallback: nil, palette: p)
        let hero = cast.first
        let previewMsg = Message(id: "p1", role: "assistant", speakerId: hero?.id, content: "*\(hero?.displayName.components(separatedBy: " ").first ?? "She") glances up, a smile tugging at one corner of her mouth.* \"You came back. I wasn't sure you would.\"")
        let mine = Message(id: "p2", role: "user", content: "I told you I would.")
        return ZStack {
            ChatBackground(media: bgMedia ?? (r.useCharacterArt ? (hero?.backgroundMedia ?? hero?.avatar) : nil), blur: r.blur, dim: r.dim)
            VStack(spacing: 12) {
                MessageRow(message: previewMsg, isLast: false, speaker: hero, group: false, ap: r, streaming: false, personaName: nil,
                           onSwipe: { _ in }, onRegenerate: {}, onEdit: {}, onRemember: {}, onDelete: {}, onIllustrate: {}, onImage: { _ in })
                MessageRow(message: mine, isLast: false, speaker: nil, group: false, ap: r, streaming: false, personaName: nil,
                           onSwipe: { _ in }, onRegenerate: {}, onEdit: {}, onRemember: {}, onDelete: {}, onIllustrate: {}, onImage: { _ in })
            }
            .padding(14)
            .allowsHitTesting(false)
        }
        .frame(height: 260)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
    }

    private func binding(_ kp: WritableKeyPath<ChatAppearance, Double?>, _ def: Double) -> Binding<Double> {
        Binding(get: { a[keyPath: kp] ?? def }, set: { a[keyPath: kp] = $0 })
    }

    private func group<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            FieldLabel(text: title)
            content()
        }
    }

    private func slider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label).font(.system(size: 15)).foregroundStyle(p.text).frame(width: 118, alignment: .leading)
            Slider(value: value, in: range).tint(p.accent)
        }
    }

    @MainActor
    private func upload(_ item: PhotosPickerItem?) async {
        guard let item, let d = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: d),
              let jpg = img.resizedJPEG(max: 2200) else { return }
        uploading = true
        defer { uploading = false }
        if let m: MediaInfo = try? await API.shared.call("POST", "/api/media", body: ["data": jpg.base64EncodedString(), "kind": "background"], timeout: 120) {
            a.backgroundId = m.id
            bgMedia = m
            Haptics.success()
        }
    }

    @MainActor
    private func save() async {
        let obj = API.shared.jsonObject(a)
        await store.updateChat(["appearance": obj])
        if forAll { await library.saveSettings(["appearance": obj]) }
        if let c = store.chat { library.upsert(c) }
        dismiss()
    }
}

/// Story settings for one chat: model, writing style, persona, memory, instructions.
struct StorySettingsSheet: View {
    let store: ChatStore
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var model = ""
    @State private var style: [String: JSONValue] = [:]
    @State private var personaId = ""
    @State private var memoryOn = true
    @State private var instructions = ""
    @State private var autoImages = false
    @State private var surprises = true
    @State private var title = ""
    @State private var preview: String?

    var body: some View {
        SheetScaffold(title: "Story settings", trailing: AnyView(Button("Done") { Task { await save() } }.fontWeight(.semibold))) {
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Title")
                LineField(placeholder: "Named automatically", text: $title)
            }
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Model", hint: "Only for this story")
                ModelPicker(selection: $model, allowDefault: true)
            }
            StyleEditor(style: $style)
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "You are playing")
                Picker("Persona", selection: $personaId) {
                    Text(library.settings.personaName ?? "Default").tag("")
                    ForEach(library.personas) { per in Text(per.name ?? "Persona").tag(per.id) }
                }
                .pickerStyle(.menu)
            }
            Toggle("Long-term memory", isOn: $memoryOn).tint(p.accent).foregroundStyle(p.text)
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Surprise events", isOn: $surprises).tint(p.accent).foregroundStyle(p.text)
                Text("Now and then (never within 10 messages of the last one) something unexpected happens that fits the scene.")
                    .font(.system(size: 12)).foregroundStyle(p.secondary)
            }
            Toggle("Illustrate the story now and then", isOn: $autoImages).tint(p.accent).foregroundStyle(p.text)
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Your instructions", hint: "Rules for this story, sent with the character's definition")
                TextArea(placeholder: "e.g. Keep it slow-burn. Never skip time without asking.", text: $instructions)
            }
            Button { Task { await loadPreview() } } label: { Label("See what the model gets", systemImage: "eye") }
                .buttonStyle(GhostButtonStyle())
            if let preview {
                Text(preview).font(.system(size: 12, design: .monospaced)).foregroundStyle(p.secondary)
                    .padding(12).background(p.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .textSelection(.enabled)
            }
        }
        .onAppear {
            let c = store.chat
            model = c?.model ?? ""
            style = c?.style ?? [:]
            personaId = c?.personaId ?? ""
            memoryOn = c?.memory?["enabled"]?.bool ?? true
            instructions = c?.systemPrompt ?? ""
            autoImages = c?.autoImages ?? false
            surprises = c?.surprises ?? true
            title = c?.title ?? ""
        }
    }

    @MainActor
    private func save() async {
        var patch: [String: Any] = ["model": model, "style": style.mapValues { $0.any }, "system_prompt": instructions,
                                    "auto_images": autoImages, "surprises": surprises, "memory": ["enabled": memoryOn]]
        patch["persona_id"] = personaId.isEmpty ? (NSNull() as Any) : (personaId as Any)
        if !title.isEmpty { patch["title"] = title }
        await store.updateChat(patch)
        if let c = store.chat { library.upsert(c) }
        Haptics.success()
        dismiss()
    }

    @MainActor
    private func loadPreview() async {
        struct Prev: Codable { var system: [String]; var messages: [PMsg]; var estimatedTokens: Int?; var recalled: [String]?; var ccResume: Bool?; var liveMessages: Int? }
        struct PMsg: Codable { var role: String; var content: JSONValue }
        if let r: Prev = try? await API.shared.get("/api/chats/\(store.chatId)/context") {
            let last = r.messages.last?.content.string ?? ""
            preview = "About \(r.estimatedTokens ?? 0) tokens · \(r.liveMessages ?? 0) live messages · \(r.recalled?.count ?? 0) memories recalled · cache \((r.ccResume ?? false) ? "warm" : "rebuild")\n\n— Long-term memory —\n\(r.system.count > 1 ? r.system[1] : "")\n\n— Next turn —\n\(last)"
        }
    }
}

/// Writing style controls (used per chat and as the global default). Length, voice, dialogue and detail are locked on
/// the server (style.LOCKED: they keep characters feeling human, Gavin 2026-12-02), so they are not shown.
struct StyleEditor: View {
    @Binding var style: [String: JSONValue]
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FieldLabel(text: "Writing style", hint: "Replies always stay conversational and match your length")
            seg("Point of view", "pov", "third_past", [("third_past", "3rd past"), ("third_present", "3rd now"), ("first_present", "1st"), ("second_present", "2nd")])
            seg("Pacing", "pacing", "balanced", [("slow", "Slow"), ("balanced", "Natural"), ("fast", "Brisk")])
            slider("Initiative", "initiative", 0.5, "Follows you", "Drives plot")
            slider("Emotion", "emotion", 0.6, "Subtle", "Vivid")
            slider("Humor", "humor", 0.3, "Serious", "Playful")
            seg("Format", "formatting", "asterisks", [("asterisks", "*Actions*"), ("prose", "Prose"), ("plain", "Plain")])
            VStack(alignment: .leading, spacing: 6) {
                Text("Tone").font(.system(size: 14, weight: .medium)).foregroundStyle(p.text)
                LineField(placeholder: "e.g. dark and tense, cozy, sweeping romance",
                          text: Binding(get: { style["tone"]?.string ?? "" }, set: { style["tone"] = .string($0) }))
            }
        }
    }

    private func seg(_ label: String, _ key: String, _ def: String, _ opts: [(String, String)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(p.text)
            Picker(label, selection: Binding(get: { style[key]?.string ?? def }, set: { style[key] = .string($0); Haptics.select() })) {
                ForEach(opts, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
        }
    }

    private func slider(_ label: String, _ key: String, _ def: Double, _ lo: String, _ hi: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 14, weight: .medium)).foregroundStyle(p.text)
            HStack(spacing: 10) {
                Text(lo).font(.system(size: 11)).foregroundStyle(p.secondary).frame(width: 66, alignment: .leading)
                Slider(value: Binding(get: { style[key]?.double ?? def }, set: { style[key] = .number(($0 * 100).rounded() / 100) }), in: 0...1)
                    .tint(p.accent)
                Text(hi).font(.system(size: 11)).foregroundStyle(p.secondary).frame(width: 66, alignment: .trailing)
            }
        }
    }
}
