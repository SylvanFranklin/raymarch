import Foundation
import UniformTypeIdentifiers

/// The files in a downloads folder, for downloads:show_last, and the movies and pictures under folders, for downloads:show_last_media.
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

    /// True for a movie or a picture, by the file's extension.
    public static func isMedia(_ path: String) -> Bool {
        guard let type = UTType(filenameExtension: (path as NSString).pathExtension) else { return false }
        return type.conforms(to: .image) || type.conforms(to: .movie)
    }

    /// Every movie and picture under the folders. Hidden files and folders are skipped, and so are
    /// downloads that are not complete and what is inside a package (a Photos library, an app).
    public static func media(in folders: [String]) -> [Entry] {
        var found: [Entry] = [], seen: Set<String> = []
        let keys: [URLResourceKey] = [.addedToDirectoryDateKey, .creationDateKey, .contentModificationDateKey, .isRegularFileKey]
        for folder in folders {
            guard let walk = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: keys,
                                                            options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let url as URL in walk where isMedia(url.path) {
                let v = try? url.resourceValues(forKeys: Set(keys))
                guard v?.isRegularFile == true, seen.insert(url.path).inserted else { continue }
                found.append(Entry(path: url.path, added: v?.addedToDirectoryDate ?? v?.creationDate ?? v?.contentModificationDate ?? .distantPast))
            }
        }
        return found
    }

    /// The entry added last; of two added at one time, the first by path.
    public static func last(_ entries: [Entry]) -> Entry? {
        entries.min { $0.added != $1.added ? $0.added > $1.added : $0.path < $1.path }
    }
}
