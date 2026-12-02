import SwiftUI

struct ResolvedAppearance {
    var blur: Double = 26
    var dim: Double = 0.5
    var bubbleStyle = "bubbles"
    var bubbleOpacity: Double = 0.82
    var font = "system"
    var textSize: Double = 16
    var lineSpacing: Double = 4
    var userColor: Color
    var charColor: Color
    var textColor: Color?
    var showAvatars = true
    var avatarShape = "circle"
    var useCharacterArt = true

    init(_ a: ChatAppearance?, fallback: ChatAppearance?, palette p: Palette) {
        userColor = p.userBubble
        charColor = p.charBubble
        for src in [fallback, a] {
            guard let s = src else { continue }
            if let v = s.blur { blur = v }
            if let v = s.dim { dim = v }
            if let v = s.bubbleStyle { bubbleStyle = v }
            if let v = s.bubbleOpacity { bubbleOpacity = v }
            if let v = s.font { font = v }
            if let v = s.textSize { textSize = v }
            if let v = s.lineSpacing { lineSpacing = v }
            if let v = s.userColor, !v.isEmpty { userColor = Color(hex: v) }
            if let v = s.charColor, !v.isEmpty { charColor = Color(hex: v) }
            if let v = s.textColor, !v.isEmpty { textColor = Color(hex: v) }
            if let v = s.showAvatars { showAvatars = v }
            if let v = s.avatarShape { avatarShape = v }
            if let v = s.useCharacterArt { useCharacterArt = v }
        }
    }
}

struct ChatView: View {
    let chatId: String
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var store: ChatStore
    @State private var draft = ""
    @State private var atBottom = true
    @State private var editing: Message?
    @State private var showAppearance = false
    @State private var showStory = false
    @State private var showMemory = false
    @State private var nextSpeaker: String?
    @State private var viewer: MediaInfo?
    @FocusState private var composing: Bool

    init(chatId: String) {
        self.chatId = chatId
        _store = State(initialValue: ChatStore(chatId: chatId))
    }

    private var chat: Chat? { store.chat ?? library.chats.first { $0.id == chatId } }
    private var cast: [Character] { chat.map { library.cast(of: $0) } ?? [] }
    private var ap: ResolvedAppearance { ResolvedAppearance(chat?.appearance, fallback: library.settings.appearance, palette: p) }
    private var group: Bool { cast.count > 1 }

    var body: some View {
        let ap = self.ap
        ZStack {
            ChatBackground(media: chat?.backgroundMedia ?? (ap.useCharacterArt ? (cast.first?.backgroundMedia ?? cast.first?.avatar) : nil),
                           blur: ap.blur, dim: ap.dim)
            messageList(ap)
        }
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { composer }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .task {
            if store.chat == nil, let c = library.chats.first(where: { $0.id == chatId }) { store.chat = c }
            await store.load()
        }
        .onChange(of: scenePhase) { _, ph in if ph == .active { Task { await store.resume() } } }
        .sheet(item: $editing) { m in EditMessageSheet(message: m, store: store) }
        .sheet(isPresented: $showAppearance) { ChatAppearanceSheet(store: store) }
        .sheet(isPresented: $showStory) { StorySettingsSheet(store: store) }
        .sheet(isPresented: $showMemory) { NavigationStack { MemoryView(chatId: chatId) } }
        .fullScreenCover(item: Binding(get: { viewer.map { IdentifiedMedia(media: $0) } }, set: { viewer = $0?.media })) { im in
            ImageViewer(media: im.media)
        }
        .toast(Binding(get: { store.notice }, set: { store.notice = $0 }))
    }

    // MARK: header

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left").font(.system(size: 18, weight: .semibold)).frame(width: 36, height: 36)
            }
            .tint(p.text)
            .accessibilityIdentifier("chat-back")
            Button { showStory = true } label: {
                HStack(spacing: 10) {
                    ZStack {
                        ForEach(Array(cast.prefix(3).enumerated()), id: \.element.id) { i, c in
                            Avatar(media: c.avatar, name: c.displayName, size: 38).offset(x: CGFloat(i) * 14)
                        }
                    }
                    .frame(width: 38 + CGFloat(max(0, min(3, cast.count) - 1)) * 14, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(chat?.title ?? cast.map { $0.displayName }.joined(separator: ", "))
                            .font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text).lineLimit(1)
                        Text(statusText).font(.system(size: 12)).foregroundStyle(store.isBusy ? p.accent : p.secondary).lineLimit(1)
                            .contentTransition(.opacity).animation(.smooth, value: statusText)
                    }
                }
            }
            .buttonStyle(.plain)
            Spacer()
            Button { showMemory = true } label: {
                Image(systemName: "brain.head.profile").font(.system(size: 17)).frame(width: 36, height: 36)
            }
            .tint(p.text)
            .accessibilityIdentifier("chat-memory")
            Menu {
                Button { showAppearance = true } label: { Label("Look and feel", systemImage: "paintpalette") }
                Button { showStory = true } label: { Label("Story settings", systemImage: "slider.horizontal.3") }
                Button { Task { await store.illustrate(nil) } } label: { Label("Illustrate this moment", systemImage: "paintbrush") }
                if let c = cast.first {
                    Button { Task { await newStory(c) } } label: { Label("New story with \(c.displayName)", systemImage: "plus.bubble") }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 17, weight: .semibold)).frame(width: 36, height: 36)
            }
            .tint(p.text)
            .accessibilityIdentifier("chat-menu")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) { Rectangle().fill(p.stroke).frame(height: 0.5) }
    }

    private var statusText: String {
        switch store.phase {
        case .waiting: return "thinking…"
        case .streaming: return "writing…"
        case .idle:
            if group { return cast.map { $0.displayName.components(separatedBy: " ").first ?? "" }.joined(separator: " · ") }
            return cast.first?.tagline ?? library.modelLabel(chat?.model ?? library.settings.model)
        }
    }

    // MARK: messages

    private func messageList(_ ap: ResolvedAppearance) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: ap.bubbleStyle == "novel" ? 22 : 14) {
                    if store.hasMore {
                        Button("Earlier messages") { Task { await store.loadOlder() } }
                            .font(.system(size: 13, weight: .medium)).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    if let scen = chat?.scenario ?? cast.first?.scenario, !scen.isEmpty, !store.hasMore {
                        Text(scen.replacingOccurrences(of: "{{user}}", with: library.settings.personaName ?? "you")
                            .replacingOccurrences(of: "{{char}}", with: cast.first?.displayName ?? ""))
                            .font(.system(size: 13).italic()).foregroundStyle(.white.opacity(0.65))
                            .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.horizontal, 30).padding(.vertical, 8)
                    }
                    ForEach(store.messages.filter { $0.hidden != true || !$0.content.isEmpty }) { m in
                        MessageRow(message: m, isLast: m.id == store.messages.last?.id, speaker: speaker(of: m), group: group,
                                   ap: ap, streaming: m.id == store.streamingId, personaName: library.settings.personaName,
                                   onSwipe: { d in Task { await store.swipe(m, by: d) } },
                                   onRegenerate: { Task { await store.regenerate(m) } },
                                   onEdit: { editing = m },
                                   onRemember: { Task { await store.remember(m) } },
                                   onDelete: { Task { await store.delete(m) } },
                                   onIllustrate: { Task { await store.illustrate(m) } },
                                   onImage: { viewer = $0 })
                            .id(m.id)
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    }
                    if let e = store.error {
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color(hex: "#FFB4A8"))
                            Text(e).font(.system(size: 14)).foregroundStyle(.white).lineLimit(4)
                            Spacer()
                            if let last = store.messages.last, last.isAssistant {
                                Button("Retry") { store.error = nil; Task { await store.regenerate(last) } }.font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .padding(12).background(Color.red.opacity(0.22), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    Color.clear.frame(height: 1).id("bottom")
                        .onAppear { atBottom = true }
                        .onDisappear { atBottom = false }
                }
                .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 8)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.messages.last?.content) { _, _ in
                if atBottom || store.phase == .waiting { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: store.messages.count) { _, _ in
                withAnimation(.smooth(duration: 0.3)) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .onChange(of: composing) { _, f in if f { withAnimation { proxy.scrollTo("bottom", anchor: .bottom) } } }
        }
    }

    private func speaker(of m: Message) -> Character? {
        guard m.isAssistant else { return nil }
        return cast.first { $0.id == m.speakerId } ?? cast.first
    }

    // MARK: composer

    private var composer: some View {
        VStack(spacing: 8) {
            if group {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Next:").font(.system(size: 12, weight: .medium)).foregroundStyle(p.secondary)
                        Button { nextSpeaker = nil; Haptics.select() } label: { Chip(text: "Auto", selected: nextSpeaker == nil) }
                        ForEach(cast) { c in
                            Button { nextSpeaker = c.id; Haptics.select() } label: {
                                Chip(text: c.displayName.components(separatedBy: " ").first ?? "", selected: nextSpeaker == c.id)
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }
            }
            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    if group {
                        ForEach(cast) { c in
                            Button { Task { await store.continueStory(speakerId: c.id) } } label: { Label("Let \(c.displayName) speak", systemImage: "text.bubble") }
                        }
                    } else {
                        Button { Task { await store.continueStory() } } label: { Label("Continue the scene", systemImage: "forward") }
                    }
                    Button { Task { await store.surprise() } } label: { Label("Surprise me", systemImage: "sparkles") }
                    Button { Task { await store.illustrate(store.messages.last) } } label: { Label("Illustrate this moment", systemImage: "paintbrush") }
                    if let last = store.messages.last, last.isAssistant {
                        Button { Task { await store.regenerate(last) } } label: { Label("Rewrite the last reply", systemImage: "arrow.clockwise") }
                    }
                } label: {
                    Image(systemName: "plus").font(.system(size: 18, weight: .semibold)).foregroundStyle(p.text)
                        .frame(width: 42, height: 42).background(.ultraThinMaterial, in: Circle())
                        .overlay(Circle().strokeBorder(p.stroke, lineWidth: 1))
                }
                .disabled(store.isBusy)
                .accessibilityIdentifier("composer-plus")
                HStack(alignment: .bottom) {
                    TextField(placeholder, text: $draft, axis: .vertical)
                        .lineLimit(1...7)
                        .font(.system(size: 16))
                        .foregroundStyle(p.text)
                        .focused($composing)
                        .padding(.leading, 16).padding(.vertical, 11)
                        .accessibilityIdentifier("composer")
                    Button {
                        if store.isBusy { Task { await store.cancel() } } else { send() }
                    } label: {
                        Image(systemName: store.isBusy ? "stop.fill" : "arrow.up")
                            .font(.system(size: store.isBusy ? 13 : 16, weight: .bold))
                            .foregroundStyle(p.onAccent)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(p.accent))
                            .contentTransition(.symbolEffect(.replace))
                    }
                    .disabled(!store.isBusy && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .opacity(!store.isBusy && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.45 : 1)
                    .padding(5)
                    .accessibilityIdentifier(store.isBusy ? "stop" : "send")
                }
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
            }
            .padding(.horizontal, 12)
        }
        .padding(.top, 8).padding(.bottom, 8)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private var placeholder: String {
        group ? "Write to the group…" : "Message \(cast.first?.displayName.components(separatedBy: " ").first ?? "")…"
    }

    private func send() {
        let t = draft
        draft = ""
        Task { await store.send(t, speakerId: nextSpeaker) }
    }

    @MainActor
    private func newStory(_ c: Character) async {
        if let r: ChatDetail = try? await API.shared.call("POST", "/api/chats", body: ["character_ids": [c.id]]) {
            library.upsert(r.chat)
            store.notice = "New story started. Find it on the Stories tab."
        }
    }
}

struct IdentifiedMedia: Identifiable { let media: MediaInfo; var id: String { media.id } }

struct ChatBackground: View {
    let media: MediaInfo?
    let blur: Double
    let dim: Double
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            AmbientBackground()
            if media != nil {
                GeometryReader { g in
                    RemoteImage(media: media)
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                        .blur(radius: blur, opaque: true)
                        .scaleEffect(blur > 0 ? 1.15 : 1)
                }
                .ignoresSafeArea()
                Color.black.opacity(dim).ignoresSafeArea()
            }
        }
    }
}

// MARK: - One message

struct MessageRow: View {
    let message: Message
    let isLast: Bool
    let speaker: Character?
    let group: Bool
    let ap: ResolvedAppearance
    let streaming: Bool
    let personaName: String?
    var onSwipe: (Int) -> Void
    var onRegenerate: () -> Void
    var onEdit: () -> Void
    var onRemember: () -> Void
    var onDelete: () -> Void
    var onIllustrate: () -> Void
    var onImage: (MediaInfo) -> Void
    @Environment(\.palette) private var p
    @State private var drag: CGFloat = 0
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: message.isUser ? .trailing : .leading, spacing: 6) {
            if message.isUser { userBody } else { assistantBody }
            if let imgs = message.images, !imgs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(imgs, id: \.self) { im in
                            if let m = im.media {
                                Button { onImage(m) } label: {
                                    RemoteImage(media: m).frame(width: 220, height: 150).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                            }
                        }
                    }
                }
            }
            if message.isAssistant, let s = message.siblings, (s.count > 1 || isLast), !streaming {
                swipeBar(s)
            }
        }
        .frame(maxWidth: .infinity, alignment: message.isUser ? .trailing : .leading)
        .offset(x: drag)
        .gesture(isLast && message.isAssistant && !streaming ? swipeGesture : nil)
        .contextMenu { menu }
        .confirmationDialog("Delete this message and everything after it?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: onDelete)
        }
    }

    private var textColor: Color { ap.textColor ?? .white }

    @ViewBuilder
    private var userBody: some View {
        if ap.bubbleStyle == "novel" {
            StyledText(text: message.content, font: ap.font, size: ap.textSize * 0.95, color: p.accent.mix(.white, 0.35), lineSpacing: ap.lineSpacing)
                .multilineTextAlignment(.trailing)
                .padding(.leading, 50)
        } else {
            StyledText(text: message.content, font: ap.font, size: ap.textSize, color: textColor, lineSpacing: ap.lineSpacing)
                .padding(.horizontal, 15).padding(.vertical, 11)
                .background(ap.userColor.opacity(ap.bubbleOpacity), in: BubbleShape(mine: true, style: ap.bubbleStyle))
                .overlay(BubbleShape(mine: true, style: ap.bubbleStyle).stroke(Color.white.opacity(0.08), lineWidth: 0.5))
                .padding(.leading, 48)
                .overlay(alignment: .bottomTrailing) {
                    if message.edited == true { Text("edited").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5)).offset(y: 14) }
                }
        }
    }

    @ViewBuilder
    private var assistantBody: some View {
        HStack(alignment: .top, spacing: 10) {
            if ap.showAvatars && ap.bubbleStyle != "novel", let s = speaker {
                Avatar(media: s.avatar, name: s.displayName, size: 34, shape: ap.avatarShape == "rounded" ? "rounded" : "circle")
            }
            VStack(alignment: .leading, spacing: 5) {
                if message.event != nil {
                    Label("Twist", systemImage: "sparkles").font(.system(size: 10.5, weight: .bold)).textCase(.uppercase)
                        .foregroundStyle(p.accent).padding(.horizontal, 8).padding(.vertical, 3)
                        .background(p.accent.opacity(0.15), in: Capsule())
                        .accessibilityIdentifier("twist")
                }
                if group || ap.bubbleStyle == "novel", let s = speaker {
                    Text(s.displayName.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.2).foregroundStyle(p.accent)
                }
                Group {
                    if message.content.isEmpty && streaming {
                        TypingDots()
                    } else {
                        StyledText(text: message.content, font: ap.font, size: ap.textSize, color: textColor, lineSpacing: ap.lineSpacing)
                    }
                }
                .padding(.horizontal, ap.bubbleStyle == "bubbles" ? 15 : 0).padding(.vertical, ap.bubbleStyle == "bubbles" ? 12 : 0)
                .padding(.leading, ap.bubbleStyle == "minimal" ? 12 : 0)
                .background {
                    if ap.bubbleStyle == "bubbles" {
                        BubbleShape(mine: false, style: "bubbles").fill(ap.charColor.opacity(ap.bubbleOpacity))
                    }
                }
                .overlay(alignment: .leading) {
                    if ap.bubbleStyle == "minimal" { Capsule().fill(p.accent.opacity(0.8)).frame(width: 2.5) }
                }
                if message.status == "cancelled" || message.status == "interrupted" {
                    Text(message.status == "cancelled" ? "Stopped" : "Interrupted").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                if message.remembered == true {
                    Label("Remembered", systemImage: "brain").font(.system(size: 11)).foregroundStyle(p.accent.opacity(0.8))
                }
            }
            .padding(.trailing, ap.bubbleStyle == "bubbles" ? 28 : 0)
        }
    }

    private func swipeBar(_ s: Siblings) -> some View {
        HStack(spacing: 14) {
            Button { onSwipe(-1) } label: { Image(systemName: "chevron.left") }
                .disabled(s.index == 0).opacity(s.index == 0 ? 0.3 : 1)
            Text("\(s.index + 1) / \(s.count)").font(.system(size: 12, weight: .medium).monospacedDigit())
            Button { onSwipe(1) } label: { Image(systemName: s.index + 1 >= s.count ? "arrow.clockwise" : "chevron.right") }
                .accessibilityIdentifier("swipe-next")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white.opacity(0.75))
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .padding(.leading, ap.showAvatars && ap.bubbleStyle != "novel" ? 44 : 0)
    }

    private var swipeGesture: some Gesture {
        DragGesture(minimumDistance: 24)
            .onChanged { v in
                guard abs(v.translation.width) > abs(v.translation.height) * 1.6 else { return }
                drag = v.translation.width * 0.45
            }
            .onEnded { v in
                let w = v.translation.width
                withAnimation(.spring(response: 0.35, dampingFraction: 0.75)) { drag = 0 }
                guard abs(w) > abs(v.translation.height) * 1.6, abs(w) > 70 else { return }
                onSwipe(w < 0 ? 1 : -1)
            }
    }

    @ViewBuilder
    private var menu: some View {
        Button { UIPasteboard.general.string = message.content; Haptics.light() } label: { Label("Copy", systemImage: "doc.on.doc") }
        Button(action: onEdit) { Label(message.isUser ? "Edit" : "Edit reply", systemImage: "pencil") }
        if message.isAssistant {
            Button(action: onRegenerate) { Label("Rewrite", systemImage: "arrow.clockwise") }
        }
        Button(action: onRemember) { Label("Remember this", systemImage: "brain") }
        Button(action: onIllustrate) { Label("Illustrate", systemImage: "paintbrush") }
        Divider()
        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete from here", systemImage: "trash") }
    }
}

struct BubbleShape: Shape {
    let mine: Bool
    let style: String

    func path(in rect: CGRect) -> Path {
        let r: CGFloat = style == "bubbles" ? 20 : 10
        let small: CGFloat = 6
        return UnevenRoundedRectangle(topLeadingRadius: mine ? r : small, bottomLeadingRadius: r,
                                      bottomTrailingRadius: r, topTrailingRadius: mine ? small : r, style: .continuous).path(in: rect)
    }
}

struct TypingDots: View {
    @State private var on = false
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<3) { i in
                Circle().fill(Color.white.opacity(0.85)).frame(width: 7, height: 7)
                    .scaleEffect(on ? 1 : 0.55).opacity(on ? 1 : 0.4)
                    .animation(.easeInOut(duration: 0.55).repeatForever().delay(Double(i) * 0.18), value: on)
            }
        }
        .padding(.vertical, 6)
        .onAppear { on = true }
        .accessibilityIdentifier("typing")
    }
}

struct ImageViewer: View {
    let media: MediaInfo
    @Environment(\.dismiss) private var dismiss
    @State private var scale: CGFloat = 1

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            RemoteImage(media: media, contentMode: .fit)
                .scaleEffect(scale)
                .gesture(MagnificationGesture().onChanged { scale = max(1, $0) }.onEnded { _ in withAnimation { scale = 1 } })
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 40, height: 40).background(.ultraThinMaterial, in: Circle())
            }
            .padding()
        }
    }
}

struct EditMessageSheet: View {
    let message: Message
    let store: ChatStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p
    @State private var text = ""

    var body: some View {
        SheetScaffold(title: message.isUser ? "Edit message" : "Edit reply") {
            TextEditor(text: $text)
                .font(.system(size: 16))
                .scrollContentBackground(.hidden)
                .padding(10)
                .frame(minHeight: 260)
                .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            if message.isUser {
                Button {
                    Task { await store.branch(message, to: text); dismiss() }
                } label: { Label("Send as a new branch", systemImage: "arrow.triangle.branch") }
                .buttonStyle(PrimaryButtonStyle())
                Text("Keeps the original. Swipe between both versions later.").font(.system(size: 13)).foregroundStyle(p.secondary)
                Button("Just fix the text") { Task { await store.edit(message, to: text); dismiss() } }
                    .buttonStyle(GhostButtonStyle())
            } else {
                Button("Save") { Task { await store.edit(message, to: text); dismiss() } }
                    .buttonStyle(PrimaryButtonStyle())
                Text("The story continues from your version.").font(.system(size: 13)).foregroundStyle(p.secondary)
            }
        }
        .onAppear { text = message.content }
    }
}
