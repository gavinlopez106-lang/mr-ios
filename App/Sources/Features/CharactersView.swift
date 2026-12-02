import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct CharactersView: View {
    @Environment(Library.self) private var library
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var p
    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var editing: Character?
    @State private var aiEditing: Character?
    @State private var creatingBlank = false
    @State private var importing = false
    @State private var notice: String?
    @State private var tag: String?

    private var tags: [String] {
        var seen: [String: Int] = [:]
        for c in library.characters { for t in c.tags ?? [] { seen[t.lowercased(), default: 0] += 1 } }
        return seen.sorted { $0.value > $1.value }.prefix(10).map { $0.key }
    }

    private var shown: [Character] {
        library.characters.filter { c in
            (query.isEmpty || c.displayName.localizedCaseInsensitiveContains(query) || (c.tagline ?? "").localizedCaseInsensitiveContains(query))
                && (tag == nil || (c.tags ?? []).contains { $0.lowercased() == tag })
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !tags.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                Button { withAnimation(.smooth) { tag = nil } } label: { Chip(text: "All", selected: tag == nil) }
                                ForEach(tags, id: \.self) { t in
                                    Button { withAnimation(.smooth) { tag = tag == t ? nil : t }; Haptics.select() } label: { Chip(text: t.capitalized, selected: tag == t) }
                                }
                            }
                        }
                    }
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible(), spacing: 14)], spacing: 14) {
                        ForEach(shown) { c in
                            Button { path.append(Route.character(c.id)) } label: { CharacterCard(character: c) }
                                .buttonStyle(PressableStyle())
                                .accessibilityIdentifier("char-\(c.displayName)")
                                .contextMenu {
                                    Button { aiEditing = c } label: { Label("Tweak with AI", systemImage: "wand.and.stars") }
                                    Button { editing = c } label: { Label("Edit", systemImage: "pencil") }
                                    Button(role: .destructive) { Task { await library.deleteCharacter(c.id) } } label: { Label("Delete", systemImage: "trash") }
                                }
                        }
                    }
                    if library.characters.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "person.crop.circle.badge.plus").font(.system(size: 40, weight: .light)).foregroundStyle(p.accent)
                            Text("Your cast is empty").font(MRFont.display(22)).foregroundStyle(p.text)
                            Text("Create one with AI from a picture or a few words, build one by hand, or import a character card.")
                                .font(.system(size: 15)).foregroundStyle(p.secondary).multilineTextAlignment(.center)
                        }.frame(maxWidth: .infinity).padding(.vertical, 60)
                    }
                }
                .padding(.horizontal, 18).padding(.bottom, 30)
            }
            .refreshable { await library.refreshAll() }
            .background(AmbientBackground())
            .navigationTitle("Characters")
            .searchable(text: $query, prompt: "Search characters")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { nav.tab = 2 } label: { Label("Create with AI", systemImage: "sparkles") }
                        Button { creatingBlank = true } label: { Label("Build by hand", systemImage: "square.and.pencil") }
                        Button { importing = true } label: { Label("Import character card", systemImage: "square.and.arrow.down") }
                    } label: { Image(systemName: "plus.circle.fill").font(.system(size: 22)).symbolRenderingMode(.hierarchical) }
                    .accessibilityIdentifier("add-character")
                }
            }
            .mrRoutes()
            .sheet(item: $editing) { c in CharacterEditor(character: c) }
            .sheet(item: $aiEditing) { c in AIEditSheet(character: c) }
            .sheet(isPresented: $creatingBlank) { CharacterEditor(character: nil) }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .json]) { result in
                guard case .success(let url) = result else { return }
                Task { await importCard(url) }
            }
            .toast($notice)
        }
    }

    private func importCard(_ url: URL) async {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { notice = "Couldn't read that file"; return }
        do {
            let c: Character = try await API.shared.call("POST", "/api/characters/import", body: ["data": data.base64EncodedString()], timeout: 120)
            await MainActor.run { library.upsert(c); notice = "Imported \(c.displayName)"; Haptics.success() }
        } catch {
            await MainActor.run { notice = error.localizedDescription }
        }
    }
}

struct CharacterCard: View {
    let character: Character
    @Environment(\.palette) private var p

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                LinearGradient(colors: [p.glow.opacity(0.8), p.surface], startPoint: .top, endPoint: .bottom)
                Text(String(character.displayName.prefix(1))).font(MRFont.display(64, .bold)).foregroundStyle(p.accent.opacity(0.5))
                RemoteImage(media: character.avatar)
            }
            .frame(height: 230)
            .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 3) {
                Text(character.displayName).font(MRFont.display(19, .bold)).foregroundStyle(.white).lineLimit(1)
                if let t = character.tagline, !t.isEmpty {
                    Text(t).font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 6)
    }
}

// MARK: - Detail

struct CharacterDetailView: View {
    let characterId: String
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var detail: Character?
    @State private var greeting = 0
    @State private var starting = false
    @State private var editing = false
    @State private var newChatId: String?
    @State private var exportURL: URL?
    @State private var notice: String?
    @State private var confirmDelete = false
    @State private var pickCast = false
    @State private var aiEditing = false

    private var c: Character? { detail ?? library.character(characterId) }

    var body: some View {
        ScrollView {
            if let c {
                VStack(alignment: .leading, spacing: 22) {
                    hero(c)
                    VStack(alignment: .leading, spacing: 22) {
                        if let tags = c.tags, !tags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack { ForEach(tags, id: \.self) { Chip(text: $0) } }
                            }
                        }
                        if let d = c.description, !d.isEmpty {
                            Text(d).font(.system(size: 16)).foregroundStyle(p.text.opacity(0.9)).lineSpacing(3)
                        }
                        let gs = c.greetings
                        if !gs.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                FieldLabel(text: "Opening scene", hint: gs.count > 1 ? "Swipe to choose how the story starts" : nil)
                                TabView(selection: $greeting) {
                                    ForEach(Array(gs.enumerated()), id: \.offset) { i, g in
                                        ScrollView {
                                            StyledText(text: g.replacingOccurrences(of: "{{user}}", with: library.settings.personaName ?? "you")
                                                .replacingOccurrences(of: "{{char}}", with: c.displayName), font: "serif", size: 15)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        }
                                        .padding(16)
                                        .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                                        .padding(.horizontal, 2)
                                        .tag(i)
                                    }
                                }
                                .tabViewStyle(.page(indexDisplayMode: gs.count > 1 ? .always : .never))
                                .frame(height: 230)
                            }
                        }
                        Button { Task { await start(c) } } label: {
                            if starting { ProgressView().tint(p.onAccent) } else { Label("Start a new story", systemImage: "sparkle") }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .accessibilityIdentifier("start-story")
                        HStack(spacing: 10) {
                            Button { aiEditing = true } label: { Label("Tweak with AI", systemImage: "wand.and.stars") }
                                .buttonStyle(GhostButtonStyle())
                            Button { pickCast = true } label: { Label("Group story", systemImage: "person.3") }
                                .buttonStyle(GhostButtonStyle())
                        }
                        if let chats = detail?.chats, !chats.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                SectionTitle(text: "Stories with \(c.displayName.components(separatedBy: " ").first ?? "")")
                                ForEach(chats) { ch in
                                    NavigationLink(value: Route.chat(ch.id)) {
                                        HStack {
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(ch.title ?? "Untitled story").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text)
                                                Text((ch.lastMessage ?? "").replacingOccurrences(of: "*", with: "")).font(.system(size: 13)).foregroundStyle(p.secondary).lineLimit(1)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right").foregroundStyle(p.secondary)
                                        }
                                        .padding(14).background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    }
                                }
                            }
                        }
                        aboutSection(c)
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 40)
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(p.background.ignoresSafeArea())
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { aiEditing = true } label: { Label("Tweak with AI", systemImage: "wand.and.stars") }
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                    Button { Task { await duplicate() } } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                    Button { Task { await export() } } label: { Label("Export card", systemImage: "square.and.arrow.up") }
                    Button { Task { await portrait() } } label: { Label("Paint a portrait", systemImage: "paintbrush") }
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle.fill").font(.system(size: 22)).symbolRenderingMode(.hierarchical) }
            }
        }
        .task { await load() }
        .sheet(isPresented: $editing, onDismiss: { Task { await load() } }) { CharacterEditor(character: c) }
        .sheet(isPresented: $aiEditing) { if let c { AIEditSheet(character: c) { detail = $0 } } }
        .sheet(isPresented: $pickCast) { CastPicker(first: characterId) { id in newChatId = id } }
        .navigationDestination(item: $newChatId) { id in ChatView(chatId: id) }
        .sheet(item: $exportURL) { url in ShareSheet(items: [url]) }
        .confirmationDialog("Delete \(c?.displayName ?? "")?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await library.deleteCharacter(characterId); dismiss() } }
        } message: { Text("Their stories stay, but you can't start new ones.") }
        .toast($notice)
    }

    private func hero(_ c: Character) -> some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                LinearGradient(colors: [p.glow, p.background], startPoint: .top, endPoint: .bottom)
                if c.avatar == nil {
                    // no portrait yet: a big soft initial instead of an empty block
                    Text(String(c.displayName.prefix(1))).font(MRFont.display(180, .bold))
                        .foregroundStyle(LinearGradient(colors: [p.accent.opacity(0.55), p.accent.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                        .offset(y: 10)
                }
                RemoteImage(media: c.avatar)
            }
            .frame(height: c.avatar == nil ? 330 : 460).frame(maxWidth: .infinity).clipped()
            LinearGradient(colors: [.clear, p.background.opacity(0.6), p.background], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 6) {
                Text(c.displayName).font(MRFont.display(40, .bold)).foregroundStyle(p.text)
                if let t = c.tagline, !t.isEmpty { Text(t).font(.system(size: 16, weight: .medium)).foregroundStyle(p.accent) }
            }
            .padding(.horizontal, 20).padding(.bottom, 6)
        }
    }

    @ViewBuilder
    private func aboutSection(_ c: Character) -> some View {
        let rows: [(String, String?)] = [("Personality", c.personality), ("Voice", c.speech), ("Background", c.background),
                                          ("Likes", c.likes), ("Dislikes", c.dislikes), ("Wants", c.goals), ("Scenario", c.scenario)]
        let filled = rows.filter { !($0.1 ?? "").isEmpty }
        if !filled.isEmpty {
            VStack(alignment: .leading, spacing: 14) {
                SectionTitle(text: "About")
                ForEach(filled, id: \.0) { r in
                    VStack(alignment: .leading, spacing: 5) {
                        FieldLabel(text: r.0)
                        Text((r.1 ?? "").replacingOccurrences(of: "{{user}}", with: library.settings.personaName ?? "you")
                            .replacingOccurrences(of: "{{char}}", with: c.displayName))
                            .font(.system(size: 15)).foregroundStyle(p.text.opacity(0.88)).lineSpacing(2)
                    }
                }
            }
        }
    }

    @MainActor
    private func load() async {
        if let d: Character = try? await API.shared.get("/api/characters/\(characterId)") {
            detail = d
            library.upsert(d)
        }
    }

    @MainActor
    private func start(_ c: Character) async {
        starting = true
        defer { starting = false }
        do {
            let r: ChatDetail = try await API.shared.call("POST", "/api/chats", body: ["character_ids": [c.id], "greeting_index": greeting])
            library.upsert(r.chat)
            DiskCache.save(r.messages, "chat-\(r.chat.id)")
            Haptics.success()
            newChatId = r.chat.id
        } catch { notice = error.localizedDescription }
    }

    @MainActor
    private func duplicate() async {
        if let d: Character = try? await API.shared.call("POST", "/api/characters/\(characterId)/duplicate") {
            library.upsert(d); notice = "Duplicated"
        }
    }

    @MainActor
    private func export() async {
        guard let data = try? await API.shared.raw("GET", "/api/characters/\(characterId)/export") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(c?.displayName ?? "character").png")
        try? data.write(to: url)
        exportURL = url
    }

    @MainActor
    private func portrait() async {
        do {
            let _: ImageItem = try await API.shared.call("POST", "/api/images", body: ["kind": "portrait", "character_id": characterId])
            notice = "Painting a portrait…"
        } catch { notice = error.localizedDescription }
    }
}

extension URL: Identifiable { public var id: String { absoluteString } }
extension String: Identifiable { public var id: String { self } }

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: items, applicationActivities: nil) }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Pick the cast for a group story.
struct CastPicker: View {
    let first: String
    let created: (String) -> Void
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String] = []
    @State private var busy = false

    var body: some View {
        SheetScaffold(title: "Group story") {
            Text("Pick who's in the scene. Each character keeps their own knowledge, feelings and voice.")
                .font(.system(size: 15)).foregroundStyle(p.secondary)
            ForEach(library.characters) { c in
                Button {
                    if picked.contains(c.id) { picked.removeAll { $0 == c.id } } else { picked.append(c.id) }
                    Haptics.select()
                } label: {
                    HStack(spacing: 12) {
                        Avatar(media: c.avatar, name: c.displayName, size: 44)
                        Text(c.displayName).font(.system(size: 16, weight: .medium)).foregroundStyle(p.text)
                        Spacer()
                        Image(systemName: picked.contains(c.id) ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22)).foregroundStyle(picked.contains(c.id) ? p.accent : p.secondary)
                    }
                    .padding(10).background(p.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            Button {
                Task {
                    busy = true
                    if let r: ChatDetail = try? await API.shared.call("POST", "/api/chats", body: ["character_ids": picked]) {
                        library.upsert(r.chat)
                        dismiss()
                        created(r.chat.id)
                    }
                    busy = false
                }
            } label: { if busy { ProgressView() } else { Text("Start with \(picked.count) characters") } }
            .buttonStyle(PrimaryButtonStyle())
            .disabled(picked.count < 2 || busy)
        }
        .onAppear { picked = [first] }
    }
}
