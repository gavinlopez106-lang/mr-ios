import SwiftUI

enum Route: Hashable {
    case chat(String)
    case character(String)
    case memory(String)
}

extension View {
    func mrRoutes() -> some View {
        navigationDestination(for: Route.self) { r in
            switch r {
            case .chat(let id): ChatView(chatId: id)
            case .character(let id): CharacterDetailView(characterId: id)
            case .memory(let id): MemoryView(chatId: id)
            }
        }
    }
}

struct HomeView: View {
    @Environment(Library.self) private var library
    @Environment(Session.self) private var session
    @Environment(\.palette) private var p
    @State private var path = NavigationPath()

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        let part = h < 5 ? "Late night" : h < 12 ? "Good morning" : h < 18 ? "Good afternoon" : "Good evening"
        let name = library.settings.personaName ?? session.user?.displayName ?? ""
        return name.isEmpty ? part : "\(part), \(name)"
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    header
                    if let first = library.sortedChats.first {
                        ContinueCard(chat: first) { path.append(Route.chat(first.id)) }
                    }
                    CreateWithAICard()
                    if !library.characters.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "Start something new")
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(library.characters.prefix(12)) { c in
                                        Button { path.append(Route.character(c.id)) } label: {
                                            VStack(spacing: 7) {
                                                Avatar(media: c.avatar, name: c.displayName, size: 64)
                                                    .overlay(Circle().strokeBorder(LinearGradient(colors: [p.accent, p.accent2], startPoint: .top, endPoint: .bottom), lineWidth: 1.5).padding(-3))
                                                Text(c.displayName.components(separatedBy: " ").first ?? "")
                                                    .font(.system(size: 12, weight: .medium)).foregroundStyle(p.text).lineLimit(1)
                                            }
                                            .frame(width: 72)
                                        }
                                        .buttonStyle(PressableStyle())
                                    }
                                }
                                .padding(.horizontal, 4).padding(.vertical, 4)
                            }
                        }
                    }
                    if library.sortedChats.count > 1 {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionTitle(text: "More stories")
                            LazyVStack(spacing: 10) {
                                ForEach(library.sortedChats.dropFirst()) { chat in
                                    StoryRow(chat: chat) { path.append(Route.chat(chat.id)) }
                                        .contextMenu {
                                            Button(role: .destructive) { Task { await library.deleteChat(chat.id) } } label: {
                                                Label("Delete story", systemImage: "trash")
                                            }
                                        }
                                }
                            }
                        }
                    }
                    if library.chats.isEmpty && !library.loading {
                        EmptyStories()
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .refreshable { await library.refreshAll() }
            .background(AmbientBackground())
            .navigationBarHidden(true)
            .mrRoutes()
        }
    }

    private var header: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                Text(greeting).font(.system(size: 15, weight: .medium)).foregroundStyle(p.secondary)
                Text("Your stories").font(MRFont.display(34, .bold)).foregroundStyle(p.text)
            }
            Spacer()
            MRMonogram()
                .fill(LinearGradient(colors: [Color(hex: "#FFE7BE"), p.accent], startPoint: .top, endPoint: .bottom))
                .frame(width: 30 * MRMonogram.aspect, height: 30)
                .shadow(color: p.accent.opacity(0.35), radius: 10)
        }
        .padding(.top, 12)
    }
}

struct ContinueCard: View {
    let chat: Chat
    let open: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p

    var body: some View {
        let cast = library.cast(of: chat)
        let hero = cast.first
        Button(action: { Haptics.light(); open() }) {
            ZStack(alignment: .bottomLeading) {
                ZStack {
                    LinearGradient(colors: [p.glow, p.surface], startPoint: .topLeading, endPoint: .bottomTrailing)
                    RemoteImage(media: chat.backgroundMedia ?? hero?.backgroundMedia ?? hero?.avatar)
                }
                .frame(height: 300)
                .clipped()
                LinearGradient(colors: [.clear, .black.opacity(0.25), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 8) {
                    Text("CONTINUE").font(.system(size: 11, weight: .bold)).tracking(1.6).foregroundStyle(p.accent)
                    Text(chat.title ?? hero?.displayName ?? "Story").font(MRFont.display(28, .bold)).foregroundStyle(.white).lineLimit(2)
                    if let last = chat.lastMessage, !last.isEmpty {
                        Text(last.replacingOccurrences(of: "*", with: ""))
                            .font(.system(size: 15)).foregroundStyle(.white.opacity(0.8)).lineLimit(2)
                    }
                    HStack(spacing: 8) {
                        ForEach(cast.prefix(4)) { c in Avatar(media: c.avatar, name: c.displayName, size: 26) }
                        Text(cast.map { $0.displayName }.joined(separator: ", ")).font(.system(size: 13, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        Spacer()
                        if let t = chat.lastAt ?? chat.updated { Text(t.date.relative).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)) }
                    }
                }
                .padding(20)
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 12)
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("continue-card")
    }
}

/// Big, obvious entry to the AI creator (Gavin couldn't find it as only a tab).
struct CreateWithAICard: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.palette) private var p

    var body: some View {
        Button { Haptics.light(); nav.tab = 2 } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().fill(LinearGradient(colors: [p.accent, p.accent2], startPoint: .topLeading, endPoint: .bottomTrailing))
                    Image(systemName: "sparkles").font(.system(size: 22, weight: .semibold)).foregroundStyle(p.onAccent)
                }
                .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Create a character with AI").font(.system(size: 17, weight: .semibold)).foregroundStyle(p.text)
                    Text("From a photo, a few words, or both").font(.system(size: 14)).foregroundStyle(p.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(p.secondary)
            }
            .padding(14)
            .background(p.surface.opacity(0.9), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(p.accent.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
        .accessibilityIdentifier("home-create-ai")
    }
}

struct StoryRow: View {
    let chat: Chat
    let open: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.palette) private var p

    var body: some View {
        let cast = library.cast(of: chat)
        Button(action: open) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    Avatar(media: cast.first?.avatar, name: cast.first?.displayName ?? "?", size: 54, shape: "rounded")
                    if cast.count > 1 {
                        Text("+\(cast.count - 1)").font(.system(size: 10, weight: .bold)).foregroundStyle(p.onAccent)
                            .padding(.horizontal, 5).padding(.vertical, 2).background(p.accent, in: Capsule()).offset(x: 4, y: 4)
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(chat.title ?? cast.first?.displayName ?? "Story").font(.system(size: 16, weight: .semibold)).foregroundStyle(p.text).lineLimit(1)
                        Spacer()
                        if let t = chat.lastAt ?? chat.updated { Text(t.date.relative).font(.system(size: 12)).foregroundStyle(p.secondary) }
                    }
                    Text((chat.lastMessage ?? "").replacingOccurrences(of: "*", with: ""))
                        .font(.system(size: 14)).foregroundStyle(p.secondary).lineLimit(2).multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .background(p.surface.opacity(0.85), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
        }
        .buttonStyle(PressableStyle())
    }
}

struct EmptyStories: View {
    @Environment(\.palette) private var p

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "book.closed").font(.system(size: 40, weight: .light)).foregroundStyle(p.accent)
            Text("No stories yet").font(MRFont.display(24)).foregroundStyle(p.text)
            Text("Create a character in the Create tab, or pick one from Characters, and start your first story.")
                .font(.system(size: 15)).foregroundStyle(p.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 50)
    }
}
