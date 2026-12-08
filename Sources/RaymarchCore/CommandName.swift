/// A command's id as words: "brew:install" reads "brew install" and "macos:shut_down" reads "macos shut down".
public enum CommandName {
    public static func words(_ id: String) -> String {
        String(id.map { $0 == ":" || $0 == "_" ? " " : $0 })
    }
}
