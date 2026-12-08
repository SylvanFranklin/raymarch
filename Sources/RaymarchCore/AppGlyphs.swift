import Foundation

/// Glyphs of sketchybar-app-font for apps by name, read from that project's icon_map.sh: a shell `case`
/// whose patterns are quoted names, some ending in * for any name that starts so, each followed by
/// icon_result=":glyph:". The font draws ":glyph:" as one figure.
public struct AppGlyphs {
    private var exact: [String: String] = [:]
    private var prefixes: [(name: String, glyph: String)] = []

    public init(script: String) {
        var pending: [(name: String, prefix: Bool)] = []
        let pattern = try! NSRegularExpression(pattern: "\"([^\"]*)\"(\\*?)")
        for line in script.split(separator: "\n") {
            let line = line.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("\""), line.hasSuffix(")") {
                let ns = line as NSString
                pending = pattern.matches(in: line, range: NSRange(location: 0, length: ns.length)).map {
                    (ns.substring(with: $0.range(at: 1)), $0.range(at: 2).length > 0)
                }
            } else if line.hasPrefix("icon_result=\""), line.hasSuffix("\"") {
                let glyph = String(line.dropFirst(13).dropLast())
                for p in pending {
                    if p.prefix { prefixes.append((p.name, glyph)) } else if exact[p.name] == nil { exact[p.name] = glyph }
                }
                pending = []
            }
        }
    }

    public var isEmpty: Bool { exact.isEmpty && prefixes.isEmpty }

    /// The glyph for an app, or nil when the map does not name it.
    public func glyph(for app: String) -> String? {
        exact[app] ?? prefixes.first { app.hasPrefix($0.name) }?.glyph
    }
}
