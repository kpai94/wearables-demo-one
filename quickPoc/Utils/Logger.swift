import Foundation
import OSLog

/// Simple logging utility (console + file) for debugging SDK and RAG flow.
struct AppLogger {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.puregreens.app",
        category: "PureGreens"
    )
    private static let fileQueue = DispatchQueue(label: "com.puregreens.logger.file")
    private static var didEnsureFile: Bool = false

    /// Log file location (Caches directory).
    static var logFileURL: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        return caches.appendingPathComponent("puregreens.log", isDirectory: false)
    }

    /// Ensure the log file exists (useful for ShareLink / sandbox extension creation).
    static func ensureLogFileExists() {
        fileQueue.async {
            guard !didEnsureFile else { return }
            didEnsureFile = true
            do {
                let url = logFileURL
                if FileManager.default.fileExists(atPath: url.path) { return }
                try Data().write(to: url, options: [.atomic])
            } catch {
                logger.error("❌ Failed to create log file: \(error.localizedDescription)")
            }
        }
    }

    private static func appendToFile(_ line: String) {
        fileQueue.async {
            do {
                if !didEnsureFile { didEnsureFile = true }
                let data = (line + "\n").data(using: .utf8) ?? Data()
                let url = logFileURL

                if FileManager.default.fileExists(atPath: url.path) == false {
                    try data.write(to: url, options: [.atomic])
                    return
                }

                let handle = try FileHandle(forWritingTo: url)
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
                try handle.close()
            } catch {
                logger.error("❌ File logging failed: \(error.localizedDescription)")
            }
        }
    }

    private static func stamp(_ level: String, _ message: String) -> String {
        let iso = ISO8601DateFormatter().string(from: Date())
        return "\(iso) [\(level)] \(message)"
    }

    static func info(_ message: String) {
        logger.info("ℹ️ \(message)")
        print("INFO: \(message)")
        ensureLogFileExists()
        appendToFile(stamp("INFO", message))
    }

    static func debug(_ message: String) {
        logger.debug("🪲 \(message)")
        print("DEBUG: \(message)")
        ensureLogFileExists()
        appendToFile(stamp("DEBUG", message))
    }

    static func error(_ message: String, error: Error? = nil) {
        let errorDesc = error != nil ? " | Error: \(error!.localizedDescription)" : ""
        logger.error("❌ \(message)\(errorDesc)")
        print("ERROR: \(message)\(errorDesc)")
        ensureLogFileExists()
        appendToFile(stamp("ERROR", message + errorDesc))
    }

    static func sdk(_ message: String) {
        logger.log("🕶️ [SDK]: \(message)")
        print("SDK: \(message)")
        ensureLogFileExists()
        appendToFile(stamp("SDK", message))
    }

    static func rag(_ message: String) {
        logger.log("🤖 [RAG]: \(message)")
        print("RAG: \(message)")
        ensureLogFileExists()
        appendToFile(stamp("RAG", message))
    }
}
