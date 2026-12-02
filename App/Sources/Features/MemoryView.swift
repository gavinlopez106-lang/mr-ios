import SwiftUI

/// What the story remembers: memories (search, edit, pin, delete), chapters, each character's current state, and the
/// other people in the story (side characters with their own short profiles).
struct MemoryView: View {
    let chatId: String
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var tab = 0
    @State private var memories: [Memory] = []
    @State private var story: StoryState?
    @State private var query = ""
    @State private var kind: String?
    @State private var editing: Memory?
    @State private var adding = false
    @State private var notice: String?
    @State private var loading = true
    @State private var people: [Person] = []
    @State private var editingPerson: Person?
    @State private var addingPerson = false

    static let kinds: [(String, String, String)] = [
        ("event", "Events", "sparkles"), ("promise", "Promises", "hand.raised"), ("relationship", "Bonds", "heart"),
        ("fact", "Facts", "info.circle"), ("preference", "Likes", "star"), ("emotion", "Feelings", "face.smiling"),
        ("secret", "Secrets", "lock"), ("goal", "Goals", "flag"), ("world", "World", "globe"), ("quote", "Quotes", "quote.opening")]

    private var chat: Chat? { library.chats.first { $0.id == chatId } }
    private var cast: [Character] { chat.map { library.cast(of: $0) } ?? [] }

    private var shown: [Memory] {
        memories.filter { m in
            (kind == nil || m.kind == kind) &&
                (query.isEmpty || m.content.localizedCaseInsensitiveContains(query) || (m.quote ?? "").localizedCaseInsensitiveContains(query)
                    || (m.title ?? "").localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                stats
                Picker("", selection: $tab) {
                    Text("Memories").tag(0); Text("Chapters").tag(1); Text("Characters").tag(2); Text("People").tag(3)
                }
                .pickerStyle(.segmented)
                switch tab {
                case 0: memoriesTab
                case 1: chaptersTab
                case 2: charactersTab
                default: peopleTab
                }
            }
            .padding(.horizontal, 18).padding(.bottom, 40)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Memory")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)) }.tint(p.secondary)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { if tab == 3 { addingPerson = true } else { adding = true } } label: { Image(systemName: "plus") }.accessibilityIdentifier("memory-add")
            }
        }
        .task { await load() }
        .onChange(of: library.memoryTick) { _, _ in Task { await load() } }
        .refreshable { await load() }
        .sheet(item: $editing) { m in MemoryEditor(chatId: chatId, memory: m, cast: cast) { await load() } }
        .sheet(isPresented: $adding) { MemoryEditor(chatId: chatId, memory: nil, cast: cast) { await load() } }
        .sheet(item: $editingPerson) { m in PersonEditor(chatId: chatId, person: m) { await load() } }
        .sheet(isPresented: $addingPerson) { PersonEditor(chatId: chatId, person: nil) { await load() } }
        .toast($notice)
    }

    private var stats: some View {
        let s = story?.stats
        let busy = !(story?.jobs ?? []).isEmpty
        return HStack(spacing: 10) {
            stat("\(s?.memories ?? memories.count)", "memories")
            stat("\(s?.chapters ?? 0)", "chapters")
            stat(s?.liveTokens.map { $0 > 999 ? String(format: "%.1fk", Double($0) / 1000) : "\($0)" } ?? "–", "in context")
            Button {
                Task {
                    _ = try? await API.shared.raw("POST", "/api/chats/\(chatId)/memory/process")
                    notice = "Updating memory…"
                    Haptics.light()
                    try? await Task.sleep(nanoseconds: 4_000_000_000)
                    await load()
                }
            } label: {
                VStack(spacing: 4) {
                    if busy { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.triangle.2.circlepath").font(.system(size: 17)) }
                    Text(busy ? "working" : "update").font(.system(size: 11)).foregroundStyle(p.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 62)
                .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .accessibilityIdentifier("memory-update")
        }
    }

    private func stat(_ v: String, _ label: String) -> some View {
        VStack(spacing: 3) {
            Text(v).font(MRFont.display(22, .bold)).foregroundStyle(p.text)
            Text(label).font(.system(size: 11)).foregroundStyle(p.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 62)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: memories

    private var memoriesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(p.secondary)
                TextField("Search memories", text: $query).foregroundStyle(p.text)
            }
            .padding(.horizontal, 12).frame(height: 42)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { kind = nil } label: { Chip(text: "All", selected: kind == nil) }
                    ForEach(Self.kinds.filter { k in memories.contains { $0.kind == k.0 } }, id: \.0) { k in
                        Button { kind = kind == k.0 ? nil : k.0; Haptics.select() } label: { Chip(text: k.1, selected: kind == k.0, icon: k.2) }
                    }
                }
            }
            if loading && memories.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            } else if memories.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "brain").font(.system(size: 34, weight: .light)).foregroundStyle(p.accent)
                    Text("Nothing remembered yet").font(MRFont.display(20)).foregroundStyle(p.text)
                    Text("MR writes memories as the story goes: promises, secrets, what changed between you. Long-press any message and pick Remember this to save a moment now.")
                        .font(.system(size: 14)).foregroundStyle(p.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
            }
            ForEach(shown) { m in
                MemoryCard(memory: m, cast: cast)
                    .onTapGesture { editing = m }
                    .contextMenu {
                        Button { Task { await pin(m) } } label: { Label(m.pinned == true ? "Unpin" : "Pin (always remembered)", systemImage: "pin") }
                        Button { editing = m } label: { Label("Edit", systemImage: "pencil") }
                        Button(role: .destructive) { Task { await delete(m) } } label: { Label("Forget", systemImage: "trash") }
                    }
            }
        }
    }

    // MARK: chapters

    private var chaptersTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("When the story outgrows what the model reads at once, older parts become chapters: a summary plus memories. The full conversation is always kept.")
                .font(.system(size: 13)).foregroundStyle(p.secondary)
            if (story?.chapters ?? []).isEmpty {
                Text("No chapters yet. The first one closes after a long stretch of story.")
                    .font(.system(size: 14)).foregroundStyle(p.secondary).padding(.vertical, 20)
            }
            ForEach(Array((story?.chapters ?? []).enumerated()), id: \.element.id) { i, ch in
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Circle().fill(p.accent).frame(width: 10, height: 10).padding(.top, 6)
                        Rectangle().fill(p.stroke).frame(width: 1.5)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text((ch.level ?? 1) > 1 ? "ARC" : "CHAPTER \(i + 1)").font(.system(size: 11, weight: .bold)).tracking(1.3).foregroundStyle(p.accent)
                        Text(ch.title ?? "Untitled").font(MRFont.display(19)).foregroundStyle(p.text)
                        Text(ch.content).font(.system(size: 14.5)).foregroundStyle(p.text.opacity(0.85)).lineSpacing(3)
                    }
                    .padding(.bottom, 16)
                }
            }
        }
    }

    // MARK: characters

    private var charactersTab: some View {
        let state = story?.state
        let chars = state?["characters"]?.object ?? [:]
        let rels = state?["relationships"]?.array ?? []
        let threads = state?["open_threads"]?.array?.compactMap { $0.string } ?? []
        return VStack(alignment: .leading, spacing: 14) {
            if let t = state?["story_time"]?.string { Label(t, systemImage: "clock").font(.system(size: 14)).foregroundStyle(p.secondary) }
            if let l = state?["location"]?.string { Label(l, systemImage: "mappin.and.ellipse").font(.system(size: 14)).foregroundStyle(p.secondary) }
            if chars.isEmpty {
                Text("Character states appear after the first memory pass.").font(.system(size: 14)).foregroundStyle(p.secondary).padding(.vertical, 20)
            }
            ForEach(chars.keys.sorted(), id: \.self) { name in
                let cs = chars[name]?.object ?? [:]
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            let c = cast.first { $0.displayName == name || $0.displayName.hasPrefix(name) }
                            Avatar(media: c?.avatar, name: name, size: 36)
                            Text(name).font(MRFont.display(19)).foregroundStyle(p.text)
                        }
                        ForEach([("mood", "Mood"), ("feelings_toward_user", "Toward you"), ("goals", "Wants"), ("location", "Where"),
                                 ("condition", "Condition"), ("development", "How they've grown")], id: \.0) { key, label in
                            if let v = cs[key], !(v.string ?? "").isEmpty || v.array != nil {
                                VStack(alignment: .leading, spacing: 2) {
                                    FieldLabel(text: label)
                                    Text(v.string ?? v.array?.compactMap { $0.string }.joined(separator: " · ") ?? "")
                                        .font(.system(size: 14.5)).foregroundStyle(p.text.opacity(0.9))
                                }
                            }
                        }
                    }
                }
            }
            if !rels.isEmpty {
                SectionTitle(text: "Relationships")
                ForEach(Array(rels.enumerated()), id: \.offset) { _, r in
                    Card {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("\(r["a"]?.string ?? "") & \(r["b"]?.string ?? "")").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text)
                            if let s = r["summary"]?.string { Text(s).font(.system(size: 14)).foregroundStyle(p.text.opacity(0.85)) }
                            meter("Trust", r["trust"]?.double)
                            meter("Affection", r["affection"]?.double)
                        }
                    }
                }
            }
            if !threads.isEmpty {
                SectionTitle(text: "Open threads")
                ForEach(threads, id: \.self) { t in
                    Label(t, systemImage: "circle.dashed").font(.system(size: 14.5)).foregroundStyle(p.text.opacity(0.9))
                }
            }
        }
    }

    // MARK: people

    private var peopleTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Everyone else in the story. The storyteller writes a short profile the first time someone shows up, so they stay the same person when they come back.")
                .font(.system(size: 13)).foregroundStyle(p.secondary)
            if people.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "person.2").font(.system(size: 34, weight: .light)).foregroundStyle(p.accent)
                    Text("No one else yet").font(MRFont.display(20)).foregroundStyle(p.text)
                    Text("When someone new says or does something in the story, they appear here.")
                        .font(.system(size: 14)).foregroundStyle(p.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
            }
            ForEach(people) { person in
                PersonCard(person: person)
                    .onTapGesture { editingPerson = person }
                    .contextMenu {
                        Button { editingPerson = person } label: { Label("Edit", systemImage: "pencil") }
                        Button(role: .destructive) { Task { await deletePerson(person) } } label: { Label("Remove", systemImage: "trash") }
                    }
            }
        }
    }

    private func meter(_ label: String, _ v: Double?) -> some View {
        HStack {
            Text(label).font(.system(size: 12)).foregroundStyle(p.secondary).frame(width: 70, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(p.elevated)
                    Capsule().fill(LinearGradient(colors: [p.accent2, p.accent], startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * CGFloat(min(10, max(0, v ?? 0)) / 10))
                }
            }
            .frame(height: 6)
            Text(v.map { String(Int($0)) } ?? "–").font(.system(size: 12).monospacedDigit()).foregroundStyle(p.secondary).frame(width: 20)
        }
    }

    // MARK: data

    @MainActor
    private func load() async {
        defer { loading = false }
        async let m: [String: [Memory]] = API.shared.get("/api/chats/\(chatId)/memories")
        async let s: StoryState = API.shared.get("/api/chats/\(chatId)/story")
        if let mm = try? await m { memories = mm["memories"] ?? [] }
        if let ss = try? await s { story = ss }
        if let pp: [String: [Person]] = try? await API.shared.get("/api/chats/\(chatId)/people") { people = pp["people"] ?? [] }
    }

    @MainActor
    private func deletePerson(_ person: Person) async {
        _ = try? await API.shared.raw("DELETE", "/api/people/\(person.id)")
        withAnimation { people.removeAll { $0.id == person.id } }
        Haptics.warning()
    }

    @MainActor
    private func pin(_ m: Memory) async {
        let _: Memory? = try? await API.shared.call("PATCH", "/api/memories/\(m.id)", body: ["pinned": !(m.pinned ?? false)])
        Haptics.success()
        await load()
    }

    @MainActor
    private func delete(_ m: Memory) async {
        _ = try? await API.shared.raw("DELETE", "/api/memories/\(m.id)")
        withAnimation { memories.removeAll { $0.id == m.id } }
        Haptics.warning()
    }
}

struct MemoryCard: View {
    let memory: Memory
    let cast: [Character]
    @Environment(\.palette) private var p

    var body: some View {
        let k = MemoryView.kinds.first { $0.0 == memory.kind }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: k?.2 ?? "circle").font(.system(size: 12, weight: .semibold)).foregroundStyle(p.accent)
                Text((k?.1 ?? "Memory").uppercased()).font(.system(size: 10.5, weight: .bold)).tracking(1.1).foregroundStyle(p.secondary)
                if let t = memory.storyTime { Text("· \(t)").font(.system(size: 11)).foregroundStyle(p.secondary).lineLimit(1) }
                Spacer()
                if memory.pinned == true { Image(systemName: "pin.fill").font(.system(size: 12)).foregroundStyle(p.accent) }
                importance
            }
            if let t = memory.title, !t.isEmpty { Text(t).font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text) }
            Text(memory.content).font(.system(size: 14.5)).foregroundStyle(p.text.opacity(0.88)).lineSpacing(2)
            if let q = memory.quote, !q.isEmpty {
                Text(q).font(.system(size: 14.5, design: .serif).italic()).foregroundStyle(p.accent.mix(p.text, 0.35))
                    .padding(.leading, 10)
                    .overlay(alignment: .leading) { Rectangle().fill(p.accent.opacity(0.6)).frame(width: 2) }
            }
            if let kb = memory.knownBy, !kb.contains("*") {
                let names = cast.filter { kb.contains($0.id) }.map { $0.displayName }
                Label(names.isEmpty ? "No character knows this" : "Known by \(names.joined(separator: ", "))", systemImage: "eye")
                    .font(.system(size: 12)).foregroundStyle(p.secondary)
            }
        }
        .padding(14)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(memory.pinned == true ? p.accent.opacity(0.5) : p.stroke, lineWidth: 1))
    }

    private var importance: some View {
        HStack(spacing: 2) {
            ForEach(0..<5) { i in
                Circle().fill(Double(i) < (memory.importance ?? 5) / 2 ? p.accent : p.elevated).frame(width: 5, height: 5)
            }
        }
    }
}

struct MemoryEditor: View {
    let chatId: String
    let memory: Memory?
    let cast: [Character]
    let done: () async -> Void
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var content = ""
    @State private var quote = ""
    @State private var title = ""
    @State private var kind = "event"
    @State private var importance = 6.0
    @State private var pinned = false
    @State private var everyone = true
    @State private var knownBy: Set<String> = []

    var body: some View {
        SheetScaffold(title: memory == nil ? "New memory" : "Edit memory", trailing: AnyView(Button("Save") { Task { await save() } }.fontWeight(.semibold).disabled(content.isEmpty))) {
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "Title"); LineField(placeholder: "Short label", text: $title) }
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "What happened / what's true"); TextArea(placeholder: "Write it as a fact about the story.", text: $content, minHeight: 110) }
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "Exact words", hint: "Optional: kept word for word"); TextArea(placeholder: "Mira: \"…\"", text: $quote, minHeight: 70) }
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Kind")
                FlowLayout(spacing: 8) {
                    ForEach(MemoryView.kinds, id: \.0) { k in
                        Button { kind = k.0; Haptics.select() } label: { Chip(text: k.1, selected: kind == k.0, icon: k.2) }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                FieldLabel(text: "Importance \(Int(importance))/10")
                Slider(value: $importance, in: 1...10, step: 1).tint(p.accent)
            }
            Toggle("Pinned: always in the story's memory", isOn: $pinned).tint(p.accent).foregroundStyle(p.text)
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Who knows this", hint: "Characters only act on what they know")
                Toggle("Every character", isOn: $everyone).tint(p.accent).foregroundStyle(p.text)
                if !everyone {
                    ForEach(cast) { c in
                        Toggle(c.displayName, isOn: Binding(get: { knownBy.contains(c.id) }, set: { if $0 { knownBy.insert(c.id) } else { knownBy.remove(c.id) } }))
                            .tint(p.accent).foregroundStyle(p.text)
                    }
                }
            }
        }
        .onAppear {
            guard let m = memory else { return }
            content = m.content; quote = m.quote ?? ""; title = m.title ?? ""; kind = m.kind ?? "event"
            importance = m.importance ?? 6; pinned = m.pinned ?? false
            let kb = m.knownBy ?? ["*"]
            everyone = kb.contains("*"); knownBy = Set(kb.filter { $0 != "*" })
        }
    }

    @MainActor
    private func save() async {
        let body: [String: Any] = ["content": content, "quote": quote.isEmpty ? (NSNull() as Any) : (quote as Any), "title": title, "kind": kind,
                                   "importance": importance, "pinned": pinned,
                                   "known_by": everyone ? ["*"] : Array(knownBy)]
        if let m = memory {
            let _: Memory? = try? await API.shared.call("PATCH", "/api/memories/\(m.id)", body: body)
        } else {
            let _: Memory? = try? await API.shared.call("POST", "/api/chats/\(chatId)/memories", body: body)
        }
        Haptics.success()
        await done()
        dismiss()
    }
}

struct PersonCard: View {
    let person: Person
    @Environment(\.palette) private var p

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Avatar(media: nil, name: person.name, size: 38)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(person.name).font(MRFont.display(18)).foregroundStyle(p.text)
                    if person.edited == true { Image(systemName: "pencil").font(.system(size: 11, weight: .semibold)).foregroundStyle(p.secondary) }
                }
                if let aka = person.aka, !aka.isEmpty, aka.lowercased() != person.name.lowercased() {
                    Text(aka).font(.system(size: 12.5).italic()).foregroundStyle(p.secondary)
                }
                Text(person.summary).font(.system(size: 14.5)).foregroundStyle(p.text.opacity(0.88)).lineSpacing(2)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
        .contentShape(Rectangle())
    }
}

struct PersonEditor: View {
    let chatId: String
    let person: Person?
    let done: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var aka = ""
    @State private var summary = ""

    var body: some View {
        SheetScaffold(title: person == nil ? "New person" : "Edit person", trailing: AnyView(Button("Save") { Task { await save() } }.fontWeight(.semibold).disabled(name.isEmpty || summary.isEmpty))) {
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "Name"); LineField(placeholder: "Kenji Arai", text: $name) }
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "Known as", hint: "Optional: how the characters see them"); LineField(placeholder: "the boy from class", text: $aka) }
            VStack(alignment: .leading, spacing: 8) {
                FieldLabel(text: "Who they are", hint: "Your wording is kept; the story won't overwrite it")
                TextArea(placeholder: "Who they are to the characters, their personality, how they talk.", text: $summary, minHeight: 120)
            }
        }
        .onAppear {
            guard let x = person else { return }
            name = x.name; aka = x.aka ?? ""; summary = x.summary
        }
    }

    @MainActor
    private func save() async {
        let body: [String: Any] = ["name": name, "aka": aka, "summary": summary]
        if let x = person {
            let _: Person? = try? await API.shared.call("PATCH", "/api/people/\(x.id)", body: body)
        } else {
            let _: Person? = try? await API.shared.call("POST", "/api/chats/\(chatId)/people", body: body)
        }
        Haptics.success()
        await done()
        dismiss()
    }
}
