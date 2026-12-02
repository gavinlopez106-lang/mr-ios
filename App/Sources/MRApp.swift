import Observation
import SwiftUI

@main
struct MRApp: App {
    @State private var session = Session()
    @State private var library = Library()
    @State private var theme = ThemeStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(session)
                .environment(library)
                .environment(theme)
                .onOpenURL { url in handle(url) }
        }
    }

    private func handle(_ url: URL) {
        guard url.scheme == "mr" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if url.host == "pair", let code = items.first(where: { $0.name == "code" })?.value {
            if let server = items.first(where: { $0.name == "server" })?.value { session.setServer(server) }
            Task { try? await session.pair(code: code) }
        }
    }
}

struct RootView: View {
    @Environment(Session.self) private var session
    @Environment(Library.self) private var library
    @Environment(ThemeStore.self) private var theme
    @Environment(\.colorScheme) private var systemScheme
    @Environment(\.scenePhase) private var scenePhase
    @State private var showSplash = true

    var body: some View {
        let p = theme.palette
        ZStack {
            switch session.phase {
            case .launching: p.background.ignoresSafeArea()
            case .signedOut: SignInView().transition(.opacity)
            case .signedIn: MainView().transition(.opacity)
            }
            if showSplash {
                SplashView().transition(.opacity).zIndex(10)
            }
        }
        .environment(\.palette, p)
        .preferredColorScheme(theme.followSystem ? nil : p.scheme)
        .tint(p.accent)
        .onAppear { theme.systemDark = systemScheme == .dark }
        .onChange(of: systemScheme) { _, s in theme.systemDark = s == .dark }
        .task {
            try? await Task.sleep(nanoseconds: 1_350_000_000)
            withAnimation(.easeOut(duration: 0.5)) { showSplash = false }
        }
        .task(id: session.phase) {
            if session.phase == .signedIn {
                await library.refreshAll()
                library.startEvents()
            } else {
                library.stopEvents()
            }
        }
        .onChange(of: scenePhase) { _, ph in
            if ph == .active, session.phase == .signedIn {
                Task { await library.refreshChats(); library.startEvents() }
            }
        }
    }
}

/// Launch: the monogram draws itself in gold, then fills.
struct SplashView: View {
    @Environment(\.palette) private var p
    @State private var draw: CGFloat = 0
    @State private var fill = false

    var body: some View {
        ZStack {
            AmbientBackground()
            ZStack {
                MRMonogram()
                    .fill(LinearGradient(colors: [Color(hex: "#FFE7BE"), p.accent, p.accent.mix(.black, 0.2)], startPoint: .top, endPoint: .bottom))
                    .opacity(fill ? 1 : 0)
                    .shadow(color: p.accent.opacity(fill ? 0.45 : 0), radius: 24)
                MRMonogram()
                    .trim(from: 0, to: draw)
                    .stroke(p.accent, style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
                    .opacity(fill ? 0 : 1)
            }
            .frame(width: 150 * MRMonogram.aspect, height: 150)
            .accessibilityIdentifier("splash")
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.85)) { draw = 1 }
            withAnimation(.easeOut(duration: 0.45).delay(0.75)) { fill = true }
        }
    }
}

struct SignInView: View {
    @Environment(Session.self) private var session
    @Environment(\.palette) private var p
    @State private var username = ""
    @State private var password = ""
    @State private var server = API.shared.baseURL.absoluteString
    @State private var busy = false
    @State private var error: String?
    @State private var showServer = false
    @FocusState private var focus: Int?

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(spacing: 28) {
                    Spacer(minLength: 70)
                    MRMonogram()
                        .fill(LinearGradient(colors: [Color(hex: "#FFE7BE"), p.accent], startPoint: .top, endPoint: .bottom))
                        .frame(width: 92 * MRMonogram.aspect, height: 92)
                        .shadow(color: p.accent.opacity(0.4), radius: 20)
                    VStack(spacing: 8) {
                        Text("Stories that remember.")
                            .font(MRFont.display(30)).foregroundStyle(p.text)
                        Text("Sign in to your MR server.")
                            .font(.system(size: 16)).foregroundStyle(p.secondary)
                    }
                    VStack(spacing: 12) {
                        LineField(placeholder: "Username", text: $username)
                            .textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focus, equals: 0).submitLabel(.next).onSubmit { focus = 1 }
                            .accessibilityIdentifier("username")
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .font(.system(size: 16)).foregroundStyle(p.text)
                            .padding(.horizontal, 14).frame(height: 50)
                            .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
                            .focused($focus, equals: 1).submitLabel(.go).onSubmit { go() }
                            .accessibilityIdentifier("password")
                        if let error {
                            Text(error).font(.system(size: 14)).foregroundStyle(Color(hex: "#FF8A80")).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button { go() } label: {
                            if busy { ProgressView().tint(p.onAccent) } else { Text("Sign in") }
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(username.isEmpty || password.isEmpty || busy)
                        .accessibilityIdentifier("signin")
                    }
                    Button(showServer ? "Hide server" : "Server: \(URL(string: server)?.host ?? server)") {
                        withAnimation(.smooth) { showServer.toggle() }
                    }
                    .font(.system(size: 13)).foregroundStyle(p.secondary)
                    if showServer {
                        LineField(placeholder: "https://…/mr", text: $server)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                            .onSubmit { session.setServer(server) }
                    }
                    Spacer(minLength: 40)
                }
                .padding(.horizontal, 28)
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }

    private func go() {
        guard !busy else { return }
        session.setServer(server)
        busy = true
        error = nil
        Task {
            do { try await session.signIn(username: username, password: password) }
            catch { self.error = error.localizedDescription; Haptics.error() }
            busy = false
        }
    }
}

/// Which tab is showing; any screen can switch tabs (e.g. Home's "Create with AI" card).
@Observable
final class Navigator {
    var tab = 0
}

struct MainView: View {
    @Environment(\.palette) private var p
    @State private var nav = Navigator()

    var body: some View {
        @Bindable var nav = nav
        TabView(selection: $nav.tab) {
            HomeView()
                .tabItem { Label("Stories", systemImage: "book.pages") }.tag(0)
            CharactersView()
                .tabItem { Label("Characters", systemImage: "person.2") }.tag(1)
            CreatorView()
                .tabItem { Label("Create", systemImage: "sparkles") }.tag(2)
            SettingsView()
                .tabItem { Label("You", systemImage: "slider.horizontal.3") }.tag(3)
        }
        .tint(p.accent)
        .environment(nav)
        .onChange(of: nav.tab) { _, _ in Haptics.select() }
        .onAppear {
            let a = UITabBarAppearance()
            a.configureWithDefaultBackground()
            a.backgroundEffect = UIBlurEffect(style: p.dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
            a.backgroundColor = UIColor(p.background.opacity(0.55))
            UITabBar.appearance().standardAppearance = a
            UITabBar.appearance().scrollEdgeAppearance = a
        }
    }
}
