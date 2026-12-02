import SwiftUI

/// Roleplay text: *actions* in italics and softer color, "dialogue" brighter, **bold** kept. Plain AttributedString
/// runs, so long replies stay fast while streaming.
struct StyledText: View {
    let text: String
    var font: String? = "system"
    var size: CGFloat = 16
    var color: Color? = nil
    var lineSpacing: CGFloat = 4
    @Environment(\.palette) private var p

    var body: some View {
        Text(StyledText.attributed(text, font: font, size: size, base: color ?? p.text, action: (color ?? p.text).opacity(0.68),
                                   dialogue: color ?? p.text))
            .lineSpacing(lineSpacing)
            .textSelection(.enabled)
    }

    static func attributed(_ s: String, font: String?, size: CGFloat, base: Color, action: Color, dialogue: Color) -> AttributedString {
        var out = AttributedString()
        var buf = ""
        var italic = false, bold = false, quote = false
        func flush() {
            guard !buf.isEmpty else { return }
            var run = AttributedString(buf)
            run.font = MRFont.reading(font, size: size, italic: italic && !quote, bold: bold)
            run.foregroundColor = quote ? dialogue : (italic ? action : base)
            out += run
            buf = ""
        }
        let chars = Array(s)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if c == "*" {
                if i + 1 < chars.count && chars[i + 1] == "*" {
                    flush(); bold.toggle(); i += 2; continue
                }
                flush(); italic.toggle(); i += 1; continue
            }
            if c == "\"" || c == "\u{201C}" || c == "\u{201D}" {
                if !quote { flush(); quote = true; buf.append(c) } else { buf.append(c); flush(); quote = false }
                i += 1
                continue
            }
            if c == "\n" && quote { flush(); quote = false }
            buf.append(c)
            i += 1
        }
        flush()
        return out
    }
}
