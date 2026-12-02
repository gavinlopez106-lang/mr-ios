import PhotosUI
import SwiftUI

/// "Upload a picture or describe what you want or do both": MR writes the whole character.
struct CreatorView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @State private var path = NavigationPath()
    @State private var text = ""
    @State private var name = ""
    @State private var vibes: Set<String> = []
    @State private var photo: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var phase: Phase = .input
    @State private var result: CreatorResult?
    @State private var error: String?
    @State private var line = 0
    @State private var editing: Character?
    @State private var saving = false

    enum Phase { case input, working, result }

    private let vibeOptions = ["Fantasy", "Romance", "Sci-fi", "Mystery", "Slice of life", "Horror", "Adventure",
                               "Comedy", "Historical", "Dark", "Cozy", "Rivals"]
    private let lines = ["Sketching their face…", "Giving them a past…", "Finding their voice…", "Deciding what they want…",
                         "Hiding a secret or two…", "Writing how you meet…", "Polishing the details…"]

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                AmbientBackground()
                switch phase {
                case .input: input
                case .working: working
                case .result: resultView
                }
            }
            .navigationTitle(phase == .result ? "" : "Create")
            .navigationBarTitleDisplayMode(.large)
            .mrRoutes()
            .sheet(item: $editing) { c in CharacterEditor(character: c) { saved in library.upsert(saved) } }
        }
    }

    // MARK: input

    private var input: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Describe a character, add a picture of how they look, or both. MR writes the rest: who they are, where the story starts and how it opens.")
                    .font(.system(size: 15)).foregroundStyle(p.secondary)
                PhotosPicker(selection: $photo, matching: .images) {
                    ZStack {
                        if let image {
                            Image(uiImage: image).resizable().scaledToFill().frame(height: 260).frame(maxWidth: .infinity).clipped()
                            LinearGradient(colors: [.clear, .black.opacity(0.5)], startPoint: .center, endPoint: .bottom)
                            Label("Change picture", systemImage: "photo").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                                .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 14)
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "photo.badge.plus").font(.system(size: 34, weight: .light)).foregroundStyle(p.accent)
                                Text("Add a picture").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text)
                                Text("Their look comes from it").font(.system(size: 13)).foregroundStyle(p.secondary)
                            }
                            .frame(height: 170).frame(maxWidth: .infinity)
                        }
                    }
                    .background(p.surface.opacity(0.8), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(style: StrokeStyle(lineWidth: 1, dash: image == nil ? [6, 5] : [])).foregroundStyle(p.secondary.opacity(0.35)))
                }
                .accessibilityIdentifier("creator-photo")
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(text: "Describe them")
                    TextArea(placeholder: "A retired dragon hunter who now runs a tea shop and pretends she doesn't miss the danger…", text: $text, minHeight: 130)
                        .accessibilityIdentifier("creator-text")
                }
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(text: "Vibe", hint: "Optional")
                    FlowLayout(spacing: 8) {
                        ForEach(vibeOptions, id: \.self) { v in
                            Button {
                                if vibes.contains(v) { vibes.remove(v) } else { vibes.insert(v) }
                                Haptics.select()
                            } label: { Chip(text: v, selected: vibes.contains(v)) }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    FieldLabel(text: "Name", hint: "Optional, or let MR pick")
                    LineField(placeholder: "Leave empty for a surprise", text: $name)
                }
                if let error { Text(error).font(.system(size: 14)).foregroundStyle(Color(hex: "#FF8A80")) }
                Button { Task { await create() } } label: { Label("Create with AI", systemImage: "sparkles") }
                    .buttonStyle(PrimaryButtonStyle())
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty && image == nil)
                    .accessibilityIdentifier("creator-go")
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .onChange(of: photo) { _, item in
            Task {
                if let d = try? await item?.loadTransferable(type: Data.self), let img = UIImage(data: d) {
                    withAnimation(.smooth) { image = img }
                    Haptics.light()
                }
            }
        }
    }

    // MARK: working

    private var working: some View {
        VStack(spacing: 28) {
            ZStack {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 150, height: 150).clipShape(Circle())
                        .overlay(Circle().strokeBorder(p.accent.opacity(0.6), lineWidth: 1.5))
                        .shadow(color: p.accent.opacity(0.4), radius: 26)
                } else {
                    MonogramLoader(size: 80)
                }
            }
            Text(lines[line % lines.count])
                .font(MRFont.display(22)).foregroundStyle(p.text)
                .id(line).transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            Text("This takes about a minute.").font(.system(size: 14)).foregroundStyle(p.secondary)
        }
        .task {
            while phase == .working {
                try? await Task.sleep(nanoseconds: 2_600_000_000)
                withAnimation(.smooth(duration: 0.5)) { line += 1 }
            }
        }
    }

    // MARK: result

    private var resultView: some View {
        let card = result?.card ?? [:]
        let nm = card["name"]?.string ?? "Your character"
        let greetings = [card["first_message"]?.string].compactMap { $0 } + (card["alternate_greetings"]?.array?.compactMap { $0.string } ?? [])
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ZStack(alignment: .bottomLeading) {
                    ZStack {
                        LinearGradient(colors: [p.glow, p.surface], startPoint: .top, endPoint: .bottom)
                        if let image { Image(uiImage: image).resizable().scaledToFill() } else { RemoteImage(media: result?.avatar) }
                    }
                    .frame(height: 380).frame(maxWidth: .infinity).clipped()
                    LinearGradient(colors: [.clear, .black.opacity(0.85)], startPoint: .center, endPoint: .bottom)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(nm).font(MRFont.display(36, .bold)).foregroundStyle(.white)
                        if let t = card["tagline"]?.string { Text(t).font(.system(size: 16, weight: .medium)).foregroundStyle(p.accent) }
                    }.padding(20)
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                if let d = card["description"]?.string { Text(d).font(.system(size: 16)).foregroundStyle(p.text).lineSpacing(3) }
                ForEach([("Who they are", "personality"), ("Where it starts", "scenario"), ("Voice", "speech"), ("Background", "background"), ("Wants", "goals")], id: \.1) { label, key in
                    if let v = card[key]?.string, !v.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            FieldLabel(text: label)
                            Text(v).font(.system(size: 15)).foregroundStyle(p.text.opacity(0.88)).lineSpacing(2)
                        }
                    }
                }
                if let g = greetings.first {
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel(text: "How it begins", hint: greetings.count > 1 ? "\(greetings.count) openings to choose from" : nil)
                        StyledText(text: g.replacingOccurrences(of: "{{char}}", with: nm).replacingOccurrences(of: "{{user}}", with: library.settings.personaName ?? "you"), font: "serif", size: 15)
                            .padding(14).background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
                Button { Task { await accept(startChat: true) } } label: {
                    if saving { ProgressView().tint(p.onAccent) } else { Label("Start their story", systemImage: "book.pages") }
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("creator-start")
                HStack(spacing: 10) {
                    Button { Task { await accept(startChat: false, edit: true) } } label: { Label("Edit", systemImage: "pencil") }
                        .buttonStyle(GhostButtonStyle())
                    Button { withAnimation(.smooth) { phase = .input; result = nil } } label: { Label("Try again", systemImage: "arrow.counterclockwise") }
                        .buttonStyle(GhostButtonStyle())
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 40)
        }
    }

    // MARK: actions

    @MainActor
    private func create() async {
        error = nil
        withAnimation(.smooth) { phase = .working }
        Haptics.medium()
        var body: [String: Any] = ["description": text, "name": name]
        if !vibes.isEmpty { body["extra"] = "Vibe: " + vibes.sorted().joined(separator: ", ") }
        if let image, let jpg = image.resizedJPEG(max: 1536) { body["image"] = jpg.base64EncodedString() }
        do {
            let r: CreatorResult = try await API.shared.call("POST", "/api/characters/generate", body: body, timeout: 300)
            result = r
            Haptics.success()
            withAnimation(.smooth(duration: 0.5)) { phase = .result }
        } catch {
            self.error = error.localizedDescription
            Haptics.error()
            withAnimation(.smooth) { phase = .input }
        }
    }

    @MainActor
    private func accept(startChat: Bool, edit: Bool = false) async {
        guard let card = result?.card else { return }
        saving = true
        defer { saving = false }
        do {
            let c: Character = try await API.shared.call("POST", "/api/characters", body: card.mapValues { $0.any })
            library.upsert(c)
            if edit { editing = c }
            if startChat {
                let r: ChatDetail = try await API.shared.call("POST", "/api/chats", body: ["character_ids": [c.id]])
                library.upsert(r.chat)
                DiskCache.save(r.messages, "chat-\(r.chat.id)")
                path.append(Route.chat(r.chat.id))
            }
            text = ""; name = ""; vibes = []; image = nil; photo = nil
            phase = .input
            result = nil
            Haptics.success()
        } catch { self.error = error.localizedDescription }
    }
}

/// Wrapping row of chips.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? 360
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, width: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > maxW, x > 0 { x = 0; y += rowH + spacing; rowH = 0 }
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
            width = max(width, x)
        }
        return CGSize(width: min(width, maxW), height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for s in subviews {
            let sz = s.sizeThatFits(.unspecified)
            if x + sz.width > bounds.maxX, x > bounds.minX { x = bounds.minX; y += rowH + spacing; rowH = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            x += sz.width + spacing
            rowH = max(rowH, sz.height)
        }
    }
}
