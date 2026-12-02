import Charts
import SwiftUI

struct SettingsView: View {
    @Environment(Library.self) private var library
    @Environment(Session.self) private var session
    @Environment(ThemeStore.self) private var theme
    @Environment(\.palette) private var p
    @State private var personaName = ""
    @State private var style: [String: JSONValue] = [:]
    @State private var model = ""
    @State private var memoryModel = ""
    @State private var creatorModel = ""
    @State private var fallbackModel = ""
    @State private var cap = 0.0
    @State private var styleDirty = false
    @State private var notice: String?
    @State private var confirmSignOut = false

    var body: some View {
        @Bindable var theme = theme
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    profile
                    group("Theme") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                            ForEach(Palette.builtIn + [theme.custom]) { pal in
                                Button {
                                    withAnimation(.smooth(duration: 0.4)) { theme.themeId = pal.id; theme.followSystem = false }
                                    Haptics.select()
                                } label: { swatch(pal, selected: !theme.followSystem && theme.themeId == pal.id) }
                                .accessibilityIdentifier("theme-\(pal.id)")
                            }
                        }
                        Toggle("Match the system (Nocturne / Paper)", isOn: $theme.followSystem).tint(p.accent).foregroundStyle(p.text)
                        if theme.themeId == "custom" && !theme.followSystem {
                            VStack(spacing: 10) {
                                ColorPicker("Accent", selection: $theme.customAccent, supportsOpacity: false)
                                ColorPicker("Background", selection: $theme.customBackground, supportsOpacity: false)
                                Toggle("Dark", isOn: $theme.customDark).tint(p.accent)
                            }
                            .foregroundStyle(p.text)
                            .padding(14).background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        Toggle("Haptics", isOn: $theme.haptics).tint(p.accent).foregroundStyle(p.text)
                    }
                    group("AI") {
                        labeled("Default model for stories") { ModelPicker(selection: $model) }
                        labeled("Memory keeper", "Writes memories and chapter summaries in the background") { ModelPicker(selection: $memoryModel) }
                        labeled("Character creator") { ModelPicker(selection: $creatorModel) }
                        labeled("When your plan's limit runs out", "Keep going on this model instead of stopping") { ModelPicker(selection: $fallbackModel, allowDefault: true) }
                        planStatus
                    }
                    group("Default writing style") {
                        StyleEditor(style: $style)
                        if styleDirty {
                            Button("Save writing style") {
                                Task { await library.saveSettings(["style": style.mapValues { $0.any }]); styleDirty = false; notice = "Saved" }
                            }
                            .buttonStyle(PrimaryButtonStyle())
                        }
                    }
                    group("Pictures") { images }
                    group("More") {
                        NavigationLink { UsageView() } label: { row("chart.bar.xaxis", "Usage and limits") }
                        NavigationLink { PersonasView() } label: { row("person.crop.square", "Personas") }
                        NavigationLink { LorebooksView() } label: { row("books.vertical", "Lorebooks") }
                        NavigationLink { GalleryView() } label: { row("photo.on.rectangle", "Pictures") }
                    }
                    group("Account") {
                        HStack {
                            Text("Server").foregroundStyle(p.secondary)
                            Spacer()
                            Text(URL(string: session.serverURL)?.host ?? session.serverURL).foregroundStyle(p.text).lineLimit(1)
                        }
                        .font(.system(size: 14))
                        NavigationLink { PasswordView() } label: { row("key", "Change password") }
                        Button("Sign out", role: .destructive) { confirmSignOut = true }
                            .buttonStyle(GhostButtonStyle())
                    }
                    about
                }
                .padding(.horizontal, 20).padding(.bottom, 40)
            }
            .background(AmbientBackground())
            .navigationTitle("You")
            .refreshable { await library.refreshAll(); fill() }
            .onAppear(perform: fill)
            .onChange(of: model) { _, new in if new != (library.settings.model ?? "") { Task { await library.saveSettings(["model": new]) } } }
            .onChange(of: memoryModel) { _, new in if new != (library.settings.memoryModel ?? "") { Task { await library.saveSettings(["memory_model": new]) } } }
            .onChange(of: creatorModel) { _, new in if new != (library.settings.creatorModel ?? "") { Task { await library.saveSettings(["creator_model": new]) } } }
            .onChange(of: fallbackModel) { _, new in if new != (library.settings.fallbackModel ?? "") { Task { await library.saveSettings(["fallback_model": new]) } } }
            .onChange(of: style) { _, _ in styleDirty = true }
            .confirmationDialog("Sign out of MR?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { Task { await session.signOut() } }
            }
            .toast($notice)
        }
    }

    private func fill() {
        let s = library.settings
        personaName = s.personaName ?? ""
        style = s.style ?? [:]
        model = s.model ?? ""
        memoryModel = s.memoryModel ?? ""
        creatorModel = s.creatorModel ?? ""
        fallbackModel = s.fallbackModel ?? ""
        cap = library.imageSettings?.monthlyCap ?? 0
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { styleDirty = false }
    }

    private var profile: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle().fill(LinearGradient(colors: [p.accent, p.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text(String((personaName.isEmpty ? (session.user?.displayName ?? "M") : personaName).prefix(1)).uppercased())
                    .font(MRFont.display(26, .bold)).foregroundStyle(p.onAccent)
            }
            .frame(width: 58, height: 58)
            VStack(alignment: .leading, spacing: 4) {
                FieldLabel(text: "Characters call you")
                TextField("Your name in stories", text: $personaName)
                    .font(.system(size: 20, weight: .semibold)).foregroundStyle(p.text)
                    .onSubmit { Task { await library.saveSettings(["persona_name": personaName]); notice = "Saved" } }
                    .submitLabel(.done)
            }
        }
        .padding(16)
        .background(p.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private var planStatus: some View {
        let cc = library.catalog?.providers.first { $0.id == "cc" }
        return HStack(spacing: 10) {
            Circle().fill(cc?.available ?? false ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(cc?.available ?? false ? "Claude plan connected" : (cc?.reason ?? "Claude plan unavailable"))
                .font(.system(size: 13)).foregroundStyle(p.secondary)
        }
    }

    @ViewBuilder
    private var images: some View {
        let s = library.imageSettings
        let prov = s?.providers?.first
        HStack(spacing: 10) {
            Circle().fill(prov?.available ?? false ? Color.green : Color.orange).frame(width: 8, height: 8)
            Text(imageStatus(prov)).font(.system(size: 13)).foregroundStyle(p.secondary)
        }
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(text: "Monthly picture budget: $\(String(format: "%.2f", cap))", hint: "Pictures cost money. Nothing is spent above this, and $0 means off.")
            Slider(value: $cap, in: 0...20, step: 0.5) { editing in
                if !editing { Task { await library.saveSettings(["image_budget": ["monthly_cap": cap]]) } }
            }
            .tint(p.accent)
            .disabled(session.user?.isAdmin != true)
        }
        if session.user?.isAdmin == true {
            Toggle("Illustrate stories automatically", isOn: Binding(get: { library.settings.autoImages ?? false },
                                                                    set: { v in Task { await library.saveSettings(["auto_images": v]) } }))
                .tint(p.accent).foregroundStyle(p.text)
        }
    }

    private func imageStatus(_ prov: ImageProviderInfo?) -> String {
        guard let prov else { return "No image provider yet" }
        if !prov.available { return prov.reason ?? "Not set up yet" }
        let est = String(format: "%.3f", prov.estimate ?? 0)
        return "\(prov.label) ready · about $\(est) a picture"
    }

    private var about: some View {
        VStack(spacing: 10) {
            MRMonogram().fill(LinearGradient(colors: [Color(hex: "#FFE7BE"), p.accent], startPoint: .top, endPoint: .bottom))
                .frame(width: 40 * MRMonogram.aspect, height: 40)
            Text("MR \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
                .font(.system(size: 12)).foregroundStyle(p.secondary)
        }
        .frame(maxWidth: .infinity).padding(.top, 10)
    }

    private func swatch(_ pal: Palette, selected: Bool) -> some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(pal.background)
                VStack(spacing: 4) {
                    Capsule().fill(pal.charBubble).frame(width: 34, height: 9).frame(maxWidth: .infinity, alignment: .leading)
                    Capsule().fill(pal.userBubble).frame(width: 30, height: 9).frame(maxWidth: .infinity, alignment: .trailing)
                    Circle().fill(pal.accent).frame(width: 10, height: 10)
                }
                .padding(9)
            }
            .frame(height: 64)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? p.accent : p.stroke, lineWidth: selected ? 2 : 1))
            Text(pal.name).font(.system(size: 11, weight: .medium)).foregroundStyle(selected ? p.accent : p.secondary)
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(title).font(MRFont.display(21)).foregroundStyle(p.text)
            content()
        }
    }

    private func labeled<C: View>(_ label: String, _ hint: String? = nil, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 7) { FieldLabel(text: label, hint: hint); content() }
    }

    private func row(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 16)).foregroundStyle(p.accent).frame(width: 26)
            Text(text).font(.system(size: 16)).foregroundStyle(p.text)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(p.secondary)
        }
        .padding(14)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

// MARK: - Usage

struct UsageView: View {
    @Environment(\.palette) private var p
    @State private var u: UsageSummary?
    @State private var days = 30

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Picker("", selection: $days) { Text("7 days").tag(7); Text("30 days").tag(30); Text("90 days").tag(90) }
                    .pickerStyle(.segmented)
                if let u {
                    planCard(u)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        tile("Replies + jobs", "\(u.totals.calls ?? 0)", "model calls")
                        tile("Cache hits", "\(Int((u.cacheHitRate ?? 0) * 100))%", "of prompt tokens read from cache")
                        tile("Plan value", "$\(String(format: "%.2f", u.totals.costPlanEquiv ?? 0))", "what the API would have charged")
                        tile("API spend", "$\(String(format: "%.2f", u.month?.apiCost ?? 0))", "this month")
                        tile("Pictures", "$\(String(format: "%.2f", u.month?.imageCost ?? 0))", "of $\(String(format: "%.2f", u.month?.imageCap ?? 0)) budget")
                        tile("Reply speed", u.avgReplyMs.map { String(format: "%.1fs", Double($0) / 1000) } ?? "–", "average")
                    }
                    if let byDay = u.byDay, !byDay.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Tokens per day").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text)
                                Chart(byDay) { d in
                                    BarMark(x: .value("Day", String(d.day.suffix(5))), y: .value("Cached", d.cacheRead ?? 0)).foregroundStyle(p.accent.opacity(0.45))
                                    BarMark(x: .value("Day", String(d.day.suffix(5))), y: .value("New", (d.input ?? 0) + (d.cacheWrite ?? 0) + (d.output ?? 0))).foregroundStyle(p.accent)
                                }
                                .frame(height: 180)
                                HStack(spacing: 14) {
                                    Label("read from cache", systemImage: "square.fill").foregroundStyle(p.accent.opacity(0.45))
                                    Label("new + written", systemImage: "square.fill").foregroundStyle(p.accent)
                                }.font(.system(size: 11))
                            }
                        }
                    }
                    if let kinds = u.byKind, !kinds.isEmpty {
                        Card {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Where it goes").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text)
                                ForEach(kinds.keys.sorted(), id: \.self) { k in
                                    HStack {
                                        Text(k.capitalized).foregroundStyle(p.text)
                                        Spacer()
                                        Text(kindLine(kinds[k])).foregroundStyle(p.secondary)
                                    }.font(.system(size: 14))
                                }
                            }
                        }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity).padding(60)
                }
            }
            .padding(20)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Usage")
        .task(id: days) { u = try? await API.shared.get("/api/usage", query: ["days": String(days)]) }
    }

    private func kindLine(_ b: UsageBucket?) -> String {
        let calls: Int = b?.calls ?? 0
        let input: Int = b?.input ?? 0
        let cached: Int = b?.cacheRead ?? 0
        let output: Int = b?.output ?? 0
        let k: Int = (input + cached + output) / 1000
        return "\(calls) calls · \(k)k tokens"
    }

    private func planCard(_ u: UsageSummary) -> some View {
        let five = u.plan?["five_hour"]?.object, week = u.plan?["seven_day"]?.object
        return Card {
            VStack(alignment: .leading, spacing: 12) {
                Text("Claude plan").font(.system(size: 15, weight: .semibold)).foregroundStyle(p.text)
                gauge("5-hour window", five?["pct"]?.double, five?["resets_at"]?.double)
                gauge("This week", week?["pct"]?.double, week?["resets_at"]?.double)
                if let until = u.planLimitedUntil, until > Date().timeIntervalSince1970 {
                    Text("Limit reached until \(until.date.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 13)).foregroundStyle(.orange)
                }
                if five == nil && week == nil {
                    Text("Shows after the next reply on your plan.").font(.system(size: 13)).foregroundStyle(p.secondary)
                }
            }
        }
    }

    private func gauge(_ label: String, _ pct: Double?, _ reset: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(label).font(.system(size: 13)).foregroundStyle(p.secondary)
                Spacer()
                Text(pct.map { "\(Int($0))%" } ?? "–").font(.system(size: 13, weight: .semibold).monospacedDigit()).foregroundStyle(p.text)
            }
            ProgressView(value: min(100, pct ?? 0), total: 100).tint((pct ?? 0) > 85 ? .orange : p.accent)
            if let reset, reset > 0 { Text("resets \(reset.date.formatted(.relative(presentation: .named)))").font(.system(size: 11)).foregroundStyle(p.secondary) }
        }
    }

    private func tile(_ title: String, _ value: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 12)).foregroundStyle(p.secondary)
            Text(value).font(MRFont.display(26, .bold)).foregroundStyle(p.text)
            Text(sub).font(.system(size: 11)).foregroundStyle(p.secondary).lineLimit(2)
        }
        .padding(14).frame(maxWidth: .infinity, minHeight: 110, alignment: .topLeading)
        .background(p.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Password

struct PasswordView: View {
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var old = ""
    @State private var new = ""
    @State private var again = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                field("Current password", $old)
                field("New password (8+ characters)", $new)
                field("New password again", $again)
                if let error { Text(error).font(.system(size: 14)).foregroundStyle(Color(hex: "#FF8A80")) }
                Button {
                    Task {
                        busy = true
                        defer { busy = false }
                        do {
                            _ = try await API.shared.raw("POST", "/api/auth/password", body: ["old": old, "new": new])
                            Haptics.success()
                            dismiss()
                        } catch { self.error = error.localizedDescription; Haptics.error() }
                    }
                } label: { if busy { ProgressView() } else { Text("Change password") } }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(old.isEmpty || new.count < 8 || new != again || busy)
            }
            .padding(20)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Password")
    }

    private func field(_ label: String, _ text: Binding<String>) -> some View {
        SecureField(label, text: text)
            .font(.system(size: 16)).foregroundStyle(p.text)
            .padding(.horizontal, 14).frame(height: 50)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
    }
}

// MARK: - Personas

struct PersonasView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @State private var editing: Persona?
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Who you play. Pick one per story in Story settings; the default is set here.")
                    .font(.system(size: 14)).foregroundStyle(p.secondary)
                ForEach(library.personas) { per in
                    Button { editing = per } label: {
                        HStack(spacing: 12) {
                            Avatar(media: per.avatar, name: per.name ?? "?", size: 44)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(per.name ?? "Persona").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text)
                                    if library.settings.defaultPersonaId == per.id { Chip(text: "Default") }
                                }
                                Text(per.description ?? "").font(.system(size: 13)).foregroundStyle(p.secondary).lineLimit(2)
                            }
                            Spacer()
                        }
                        .padding(12).background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Personas")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { PersonaEditor(persona: $0) }
        .sheet(isPresented: $adding) { PersonaEditor(persona: nil) }
    }
}

struct PersonaEditor: View {
    let persona: Persona?
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var desc = ""
    @State private var isDefault = false

    var body: some View {
        SheetScaffold(title: persona == nil ? "New persona" : "Edit persona", trailing: AnyView(Button("Save") { Task { await save() } }.fontWeight(.semibold).disabled(name.isEmpty))) {
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "Name"); LineField(placeholder: "Your name in the story", text: $name) }
            VStack(alignment: .leading, spacing: 8) { FieldLabel(text: "About you", hint: "Looks, background, anything characters would notice"); TextArea(placeholder: "…", text: $desc, minHeight: 140) }
            Toggle("Use by default", isOn: $isDefault).tint(p.accent).foregroundStyle(p.text)
            if let persona {
                Button("Delete persona", role: .destructive) {
                    Task { _ = try? await API.shared.raw("DELETE", "/api/personas/\(persona.id)"); await library.refreshAll(); dismiss() }
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .onAppear {
            name = persona?.name ?? ""; desc = persona?.description ?? ""
            isDefault = persona != nil && library.settings.defaultPersonaId == persona?.id
        }
    }

    @MainActor
    private func save() async {
        let body: [String: Any] = ["name": name, "description": desc]
        var saved: Persona?
        if let persona {
            saved = try? await API.shared.call("PATCH", "/api/personas/\(persona.id)", body: body)
        } else {
            saved = try? await API.shared.call("POST", "/api/personas", body: body)
        }
        if isDefault, let s = saved { await library.saveSettings(["default_persona_id": s.id, "persona_name": s.name ?? name]) }
        await library.refreshAll()
        Haptics.success()
        dismiss()
    }
}

// MARK: - Lorebooks

struct LorebooksView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @State private var editing: Lorebook?
    @State private var adding = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Shared world facts. Attach a lorebook to a story in Story settings or to a character; entries are added when their keywords come up.")
                    .font(.system(size: 14)).foregroundStyle(p.secondary)
                ForEach(library.lorebooks) { b in
                    Button { editing = b } label: {
                        HStack {
                            Image(systemName: "book.closed.fill").foregroundStyle(p.accent)
                            VStack(alignment: .leading) {
                                Text(b.name ?? "Lorebook").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text)
                                Text("\(b.entries?.count ?? 0) entries").font(.system(size: 13)).foregroundStyle(p.secondary)
                            }
                            Spacer()
                        }
                        .padding(14).background(p.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(20)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Lorebooks")
        .toolbar { Button { adding = true } label: { Image(systemName: "plus") } }
        .sheet(item: $editing) { LorebookEditor(book: $0) }
        .sheet(isPresented: $adding) { LorebookEditor(book: nil) }
    }
}

struct LorebookEditor: View {
    let book: Lorebook?
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var entries: [LoreEntry] = []

    var body: some View {
        SheetScaffold(title: book == nil ? "New lorebook" : "Edit lorebook", trailing: AnyView(Button("Save") { Task { await save() } }.fontWeight(.semibold).disabled(name.isEmpty))) {
            LineField(placeholder: "Name", text: $name)
            ForEach($entries) { $e in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        LineField(placeholder: "Keywords, comma separated", text: Binding(get: { e.keys.joined(separator: ", ") },
                                                                                         set: { e.keys = $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }))
                        Button { entries.removeAll { $0.id == e.id } } label: { Image(systemName: "trash").foregroundStyle(p.secondary) }
                    }
                    TextArea(placeholder: "What's true about it.", text: $e.content, minHeight: 60)
                    Toggle("Always included", isOn: Binding(get: { e.constant ?? false }, set: { e.constant = $0 })).tint(p.accent).font(.system(size: 14))
                }
                .padding(12).background(p.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            Button { entries.append(LoreEntry()) } label: { Label("Add entry", systemImage: "plus") }
            if let book {
                Button("Delete lorebook", role: .destructive) {
                    Task { _ = try? await API.shared.raw("DELETE", "/api/lorebooks/\(book.id)"); await library.refreshAll(); dismiss() }
                }
                .buttonStyle(GhostButtonStyle())
            }
        }
        .onAppear { name = book?.name ?? ""; entries = book?.entries ?? [] }
    }

    @MainActor
    private func save() async {
        let body: [String: Any] = ["name": name, "entries": entries.map { ["id": $0.id, "keys": $0.keys, "content": $0.content, "constant": $0.constant ?? false] }]
        if let book { _ = try? await API.shared.raw("PATCH", "/api/lorebooks/\(book.id)", body: body) }
        else { _ = try? await API.shared.raw("POST", "/api/lorebooks", body: body) }
        await library.refreshAll()
        dismiss()
    }
}

// MARK: - Gallery

struct GalleryView: View {
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @State private var images: [ImageItem] = []
    @State private var viewer: MediaInfo?

    var body: some View {
        ScrollView {
            if images.isEmpty {
                Text("Pictures you make in stories and portraits show up here.").font(.system(size: 14)).foregroundStyle(p.secondary).padding(30)
            }
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(images) { im in
                    ZStack {
                        p.surface
                        if let m = im.media { RemoteImage(media: m) }
                        else if im.status == "error" { Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange) }
                        else { ProgressView() }
                    }
                    .frame(height: 200).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .onTapGesture { viewer = im.media }
                }
            }
            .padding(12)
        }
        .background(p.background.ignoresSafeArea())
        .navigationTitle("Pictures")
        .task(id: library.imageTick) {
            struct R: Codable { var images: [ImageItem] }
            if let r: R = try? await API.shared.get("/api/images") { images = r.images }
        }
        .fullScreenCover(item: Binding(get: { viewer.map { IdentifiedMedia(media: $0) } }, set: { viewer = $0?.media })) { ImageViewer(media: $0.media) }
    }
}
