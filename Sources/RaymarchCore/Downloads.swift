import Foundation

/// The files in a downloads folder, for downloads:show_last.
public enum Downloads {
    public struct Entry: Equatable, Sendable {
        public let path: String
        /// When the file came into the folder.
        public let added: Date
        public init(path: String, added: Date) {
            self.path = path
            self.added = added
        }
    }

    /// Extensions browsers give a download that is not complete.
    static let partial: Set<String> = ["crdownload", "download", "part", "partial", "opdownload"]

    public static func isPartial(_ path: String) -> Bool { partial.contains((path as NSString).pathExtension.lowercased()) }

    /// What is directly in the folder: files and folders. Hidden ones and downloads that are not complete are skipped.
    public static func entries(in folder: String) -> [Entry] {
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: keys,
                                                                 options: [.skipsHiddenFiles])) ?? []
        return urls.filter { !isPartial($0.path) }.map { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return Entry(path: url.path, added: v?.addedToDirectoryDate ?? v?.creationDate ?? v?.contentModificationDate ?? .distantPast)
        }
    }

    /// The entry added last; of two added at one time, the first by path.
    public static func last(_ entries: [Entry]) -> Entry? {
        entries.min { $0.added != $1.added ? $0.added > $1.added : $0.path < $1.path }
    }
}
