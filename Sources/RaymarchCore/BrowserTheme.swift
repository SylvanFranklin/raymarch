import Foundation

extension RGBA {
    /// The color as CSS reads it: "#rrggbb", or "#rrggbbaa" when it is not opaque.
    public var css: String {
        let parts = [r, g, b, a].map { Int(($0 * 255).rounded()) }
        return "#" + parts.prefix(parts[3] == 255 ? 3 : 4).map { String(format: "%02x", $0) }.joined()
    }
}

extension Config.Appearance {
    /// The launcher's look as CSS values, for the passwords browser extension: its list of logins, its
    /// save bar and its popup. 'family' is the family name of 'font', empty for the system font. The text
    /// is smaller than the launcher's, as its actions menu is, since these are small windows in a page.
    public func browserTheme(family: String) -> [String: String] {
        var theme = [
            "bg": background.css, "fg": foreground.css, "dim": dimmed.css, "accent": accent.css, "sel": selection.css,
            "border": border.css, "bw": "\(Int(max(1, borderWidth).rounded()))px", "radius": "\(Int(cornerRadius.rounded()))px",
            "size": "\(Int((fontSize * 0.85).rounded()))px",
        ]
        if !family.isEmpty { theme["font"] = family }
        return theme
    }
}
