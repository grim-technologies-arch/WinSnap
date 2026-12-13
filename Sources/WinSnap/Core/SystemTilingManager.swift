import Foundation

/// Suspends macOS Sequoia+ built-in drag-to-edge tiling while WinSnap is active
/// and restores the user's exact original macOS settings whenever WinSnap is disabled or closed.
final class SystemTilingManager {
    private let domain = "com.apple.WindowManager"
    private let keys = [
        "EnableTilingByEdgeDrag",
        "EnableTopTilingByEdgeDrag",
        "EnableTiledWindowMargins"
    ]

    private let backupKey = "WinSnap.SavedMacOSTilingSettings"
    private var isOverridden = false

    /// Disables macOS built-in edge tiling while backing up the user's original settings.
    func suspendMacOSTiling() {
        guard !isOverridden else { return }

        // Save original values only if we don't already have an unrestored backup (e.g., from a crash)
        if UserDefaults.standard.dictionary(forKey: backupKey) == nil {
            var backup: [String: Any] = [:]
            for key in keys {
                if let value = readSystemDefault(key: key) {
                    backup[key] = value
                } else {
                    backup[key] = "__UNSET__"
                }
            }
            UserDefaults.standard.set(backup, forKey: backupKey)
        }

        // Disable macOS built-in drag-to-edge tiling so it doesn't fight with WinSnap
        writeSystemDefault(key: "EnableTilingByEdgeDrag", boolValue: false)
        writeSystemDefault(key: "EnableTopTilingByEdgeDrag", boolValue: false)
        isOverridden = true
    }

    /// Restores the user's exact original macOS WindowManager tiling settings.
    func restoreMacOSTiling() {
        guard let backup = UserDefaults.standard.dictionary(forKey: backupKey) else {
            isOverridden = false
            return
        }

        for key in keys {
            guard let saved = backup[key] else { continue }
            if let str = saved as? String, str == "__UNSET__" {
                deleteSystemDefault(key: key)
            } else if let boolVal = saved as? Bool {
                writeSystemDefault(key: key, boolValue: boolVal)
            } else if let intVal = saved as? Int {
                writeSystemDefault(key: key, boolValue: intVal != 0)
            }
        }

        UserDefaults.standard.removeObject(forKey: backupKey)
        isOverridden = false
    }

    private func readSystemDefault(key: String) -> Bool? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", domain, key]

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            if output == "1" || output?.lowercased() == "true" {
                return true
            } else if output == "0" || output?.lowercased() == "false" {
                return false
            }
            return nil
        } catch {
            return nil
        }
    }

    private func writeSystemDefault(key: String, boolValue: Bool) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["write", domain, key, "-bool", boolValue ? "true" : "false"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }

    private func deleteSystemDefault(key: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["delete", domain, key]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }
}
