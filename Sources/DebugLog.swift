import Foundation

/// Plain-text log at ~/Library/Logs/MouseUnleashed.log, for troubleshooting.
enum DebugLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/MouseUnleashed.log")
    private static let queue = DispatchQueue(label: "mouseunleashed.log")
    /// Appends across launches; starts over once the file passes 2 MB.
    private static let handle: FileHandle? = {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
        if size == nil || size! > 2_000_000 {
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
        let handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        return handle
    }()
    private static let formatter: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f
    }()

    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.async { handle?.write(line.data(using: .utf8)!) }
    }
}
