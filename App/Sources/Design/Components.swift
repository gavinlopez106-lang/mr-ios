import SwiftUI
import UIKit

// MARK: - Images (memory + disk cache; signed media URLs are stable for a day)

final class ImageCache {
    static let shared = ImageCache()
    private let mem = NSCache<NSString, UIImage>()
    private let dir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("mr-images")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    init() { mem.countLimit = 300 }

    private func key(_ url: URL) -> String {
        // /media/<id>?e=..&s=.. -> the id is the stable part
        url.path.split(separator: "/").last.map(String.init) ?? url.absoluteString
    }

    func cached(_ url: URL) -> UIImage? {
        let k = key(url)
        if let i = mem.object(forKey: k as NSString) { return i }
        if let d = try? Data(contentsOf: dir.appendingPathComponent(k)), let i = UIImage(data: d) {
            mem.setObject(i, forKey: k as NSString)
            return i
        }
        return nil
    }

    func load(_ url: URL) async -> UIImage? {
        if let i = cached(url) { return i }
        guard let (d, r) = try? await URLSession.shared.data(from: url), (r as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: d) else { return nil }
        let k = key(url)
        mem.setObject(img, forKey: k as NSString)
        try? d.write(to: dir.appendingPathComponent(k))
        return img
    }
}

struct RemoteImage: View {
    let media: MediaInfo?
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            }
        }
        .task(id: media?.id) {
            guard let url = API.shared.mediaURL(media?.url) else { image = nil; return }
            if let c = ImageCache.shared.cached(url) { image = c; return }
            let i = await ImageCache.shared.load(url)
            withAnimation(.easeOut(duration: 0.25)) { image = i }
        }
    }
}

struct Avatar: View {
    let media: MediaInfo?
    let name: String
    var size: CGFloat = 40
    var shape: String = "circle"
    @Environment(\.palette) private var p

    var body: some View {
        ZStack {
            LinearGradient(colors: [p.accent.opacity(0.85), p.accent2.opacity(0.7)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Text(String(name.prefix(1)).uppercased())
                .font(MRFont.display(size * 0.46))
                .foregroundStyle(p.onAccent)
            RemoteImage(media: media)
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 0.5))
    }

    /// A circle is a rounded square with radius size/2; one shape type keeps strokeBorder available.
    private var radius: CGFloat { shape == "rounded" ? size * 0.28 : size / 2
    }
}

// MARK: - Surfaces and controls

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    @Environment(\.palette) private var p

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(p.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.palette) private var p
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(p.onAccent)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(colors: [p.accent.mix(.white, 0.18), p.accent, p.accent.mix(.black, 0.12)],
                                         startPoint: .top, endPoint: .bottom))
                    .shadow(color: p.accent.opacity(configuration.isPressed ? 0.15 : 0.35), radius: configuration.isPressed ? 6 : 16, y: 6)
            }
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    @Environment(\.palette) private var p

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(p.text)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(p.elevated.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.spring(response: 0.28, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct Chip: View {
    let text: String
    var selected = false
    var icon: String?
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
            Text(text).font(.system(size: 13, weight: .medium))
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .foregroundStyle(selected ? p.onAccent : p.text.opacity(0.85))
        .background(selected ? AnyShapeStyle(p.accent) : AnyShapeStyle(p.elevated), in: Capsule())
        .overlay(Capsule().strokeBorder(selected ? .clear : p.stroke, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String
    var trailing: String?
    var action: (() -> Void)?
    @Environment(\.palette) private var p

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(text).font(MRFont.display(22)).foregroundStyle(p.text)
            Spacer()
            if let trailing, let action {
                Button(trailing, action: action).font(.system(size: 14, weight: .medium)).foregroundStyle(p.accent)
            }
        }
    }
}

struct FieldLabel: View {
    let text: String
    var hint: String?
    @Environment(\.palette) private var p

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(text.uppercased()).font(.system(size: 11, weight: .semibold)).tracking(1.1).foregroundStyle(p.secondary)
            if let hint { Text(hint).font(.system(size: 12)).foregroundStyle(p.secondary.opacity(0.8)) }
        }
    }
}

/// A multi-line text box in MR's style.
struct TextArea: View {
    let placeholder: String
    @Binding var text: String
    var minHeight: CGFloat = 90
    @Environment(\.palette) private var p

    var body: some View {
        TextField(placeholder, text: $text, axis: .vertical)
            .lineLimit(3...40)
            .font(.system(size: 16))
            .foregroundStyle(p.text)
            .padding(14)
            .frame(minHeight: minHeight, alignment: .topLeading)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
    }
}

struct LineField: View {
    let placeholder: String
    @Binding var text: String
    @Environment(\.palette) private var p

    var body: some View {
        TextField(placeholder, text: $text)
            .font(.system(size: 16))
            .foregroundStyle(p.text)
            .padding(.horizontal, 14).frame(height: 50)
            .background(p.elevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(p.stroke, lineWidth: 1))
    }
}

// MARK: - Ambient background (slow drifting light, iOS 17 safe)

struct AmbientBackground: View {
    var tint: Color? = nil
    @Environment(\.palette) private var p
    @State private var t: CGFloat = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { tl in
            let s = tl.date.timeIntervalSinceReferenceDate
            ZStack {
                p.background
                RadialGradient(colors: [(tint ?? p.glow).opacity(p.dark ? 0.55 : 0.35), .clear], center: UnitPoint(x: 0.2 + 0.1 * sin(s / 9), y: 0.15 + 0.06 * cos(s / 11)),
                               startRadius: 0, endRadius: 420)
                RadialGradient(colors: [p.accent.opacity(p.dark ? 0.16 : 0.14), .clear], center: UnitPoint(x: 0.85 + 0.08 * cos(s / 13), y: 0.75 + 0.07 * sin(s / 10)),
                               startRadius: 0, endRadius: 380)
            }
        }
        .ignoresSafeArea()
    }
}

// MARK: - Loading

struct MonogramLoader: View {
    var size: CGFloat = 64
    @Environment(\.palette) private var p
    @State private var phase: CGFloat = 0

    var body: some View {
        ZStack {
            MRMonogram().fill(p.accent.opacity(0.18))
            MRMonogram().trim(from: 0, to: 1)
                .stroke(p.accent, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round, dash: [40, 260], dashPhase: phase))
        }
        .frame(width: size * MRMonogram.aspect, height: size)
        .onAppear { withAnimation(.linear(duration: 2.2).repeatForever(autoreverses: false)) { phase = -300 } }
    }
}

struct Toast: View {
    let text: String
    var icon = "checkmark.circle.fill"
    @Environment(\.palette) private var p

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).foregroundStyle(p.accent)
            Text(text).font(.system(size: 14, weight: .medium)).foregroundStyle(p.text)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(p.stroke, lineWidth: 1))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }
}

/// Styled sheet container: title, close button, scroll content.
struct SheetScaffold<Content: View>: View {
    let title: String
    var trailing: AnyView? = nil
    @ViewBuilder var content: Content
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var p

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) { content }
                    .padding(.horizontal, 20).padding(.bottom, 40).padding(.top, 8)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(p.background.ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)) }
                        .tint(p.secondary)
                }
                if let trailing { ToolbarItem(placement: .topBarTrailing) { trailing } }
            }
        }
        .tint(p.accent)
    }
}

extension View {
    func toast(_ text: Binding<String?>) -> some View {
        overlay(alignment: .top) {
            if let t = text.wrappedValue {
                Toast(text: t)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(nanoseconds: 2_200_000_000)
                        withAnimation(.smooth) { text.wrappedValue = nil }
                    }
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: text.wrappedValue)
    }
}
