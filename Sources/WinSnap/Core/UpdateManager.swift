import AppKit
import Foundation

enum UpdateStatus: Equatable {
    case idle
    case checking
    case upToDate
    case available(sha: String, message: String)
    case installing(String)
    case error(String)
}

private struct GitHubCommitResponse: Decodable {
    let sha: String
    let commit: CommitDetail

    struct CommitDetail: Decodable {
        let message: String
    }
}

/// Checks GitHub for new WinSnap commits and performs seamless in-place updates
/// while preserving the persistent local code-signing identity and macOS permissions.
@MainActor
final class UpdateManager: ObservableObject {
    @Published private(set) var status: UpdateStatus = .idle
    @Published private(set) var lastCheckedDate: Date?

    @Published var autoCheckForUpdates: Bool {
        didSet { UserDefaults.standard.set(autoCheckForUpdates, forKey: Keys.autoCheck) }
    }

    @Published var autoInstallUpdates: Bool {
        didSet { UserDefaults.standard.set(autoInstallUpdates, forKey: Keys.autoInstall) }
    }

    private let repoOwner = "grim-technologies-arch"
    private let repoName = "WinSnap"
    private var periodicTimer: Timer?

    private enum Keys {
        static let autoCheck = "WinSnap.autoCheckForUpdates"
        static let autoInstall = "WinSnap.autoInstallUpdates"
    }

    var currentCommit: String {
        (Bundle.main.object(forInfoDictionaryKey: "WinSnapGitCommit") as? String) ?? "unknown"
    }

    var shortCurrentCommit: String {
        currentCommit == "unknown" ? "dev" : String(currentCommit.prefix(7))
    }

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.autoCheck: true,
            Keys.autoInstall: false
        ])
        self.autoCheckForUpdates = defaults.bool(forKey: Keys.autoCheck)
        self.autoInstallUpdates = defaults.bool(forKey: Keys.autoInstall)
    }

    func startScheduledChecks() {
        periodicTimer?.invalidate()

        // Initial check 10 seconds after launch
        if autoCheckForUpdates {
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                guard let self = self, self.autoCheckForUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }

        // Check every 6 hours
        periodicTimer = Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, self.autoCheckForUpdates else { return }
                self.checkForUpdates(userInitiated: false)
            }
        }
    }

    func stopScheduledChecks() {
        periodicTimer?.invalidate()
        periodicTimer = nil
    }

    func checkForUpdates(userInitiated: Bool) {
        if case .installing = status { return }
        if case .checking = status { return }

        status = .checking

        let urlString = "https://api.github.com/repos/\(repoOwner)/\(repoName)/commits/main"
        guard let url = URL(string: urlString) else {
            status = .error("Invalid update URL")
            return
        }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")
        request.setValue("WinSnap-Updater", forHTTPHeaderField: "User-Agent")

        let localSHA = currentCommit

        Task {
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    if userInitiated {
                        self.status = .error("Could not reach GitHub")
                    } else {
                        self.status = .idle
                    }
                    return
                }

                let decoded = try JSONDecoder().decode(GitHubCommitResponse.self, from: data)
                self.lastCheckedDate = Date()

                let firstLine = decoded.commit.message
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? "New update"

                if localSHA != "unknown" && decoded.sha == localSHA {
                    self.status = .upToDate
                } else if localSHA == "unknown" {
                    // Built outside git; offer update if user asked, otherwise stay quiet
                    self.status = userInitiated ? .available(sha: decoded.sha, message: firstLine) : .upToDate
                } else {
                    self.status = .available(sha: decoded.sha, message: firstLine)
                    if self.autoInstallUpdates && !userInitiated {
                        self.installUpdateAndRelaunch()
                    }
                }
            } catch {
                if userInitiated {
                    self.status = .error(error.localizedDescription)
                } else {
                    self.status = .idle
                }
            }
        }
    }

    func installUpdateAndRelaunch() {
        if case .installing = status { return }
        status = .installing("Downloading latest WinSnap...")

        let repoURL = "https://github.com/\(repoOwner)/\(repoName).git"
        let currentBundlePath = Bundle.main.bundleURL.path
        let targetAppPath = currentBundlePath.hasSuffix(".app") ? currentBundlePath : "/Applications/WinSnap.app"
        let currentPID = ProcessInfo.processInfo.processIdentifier

        Task { @MainActor in
            let tmpDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("WinSnapUpdate-\(UUID().uuidString)")

            do {
                try await Self.runDetached {
                    try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
                    let repoDir = tmpDir.appendingPathComponent("WinSnap")
                    try Self.runProcess("/usr/bin/git", args: ["clone", "--depth", "1", repoURL, repoDir.path])
                }

                self.status = .installing("Building & signing update...")

                let builtAppPath = try await Self.runDetached { () -> String in
                    let repoDir = tmpDir.appendingPathComponent("WinSnap")
                    let buildScript = repoDir.appendingPathComponent("scripts/build-app.sh").path
                    try Self.runProcess("/bin/bash", args: [buildScript], cwd: repoDir.path)

                    let builtPath = repoDir.appendingPathComponent("build/WinSnap.app").path
                    guard FileManager.default.fileExists(atPath: builtPath) else {
                        throw NSError(domain: "WinSnapUpdater", code: 1, userInfo: [
                            NSLocalizedDescriptionKey: "Updated app bundle was not produced."
                        ])
                    }
                    return builtPath
                }

                self.status = .installing("Relaunching WinSnap...")

                let swapScriptPath = tmpDir.appendingPathComponent("swap.sh").path
                let scriptContent = """
                #!/bin/bash
                while kill -0 \(currentPID) 2>/dev/null; do
                  sleep 0.2
                done
                rm -rf "\(targetAppPath)"
                cp -R "\(builtAppPath)" "\(targetAppPath)"
                open "\(targetAppPath)"
                rm -rf "\(tmpDir.path)"
                """
                try scriptContent.write(toFile: swapScriptPath, atomically: true, encoding: .utf8)

                let launcher = Process()
                launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
                launcher.arguments = [swapScriptPath]
                launcher.standardOutput = Pipe()
                launcher.standardError = Pipe()
                try launcher.run()

                AppState.shared.shutdownAndRestoreMacOS()
                NSApp.terminate(nil)
            } catch {
                try? FileManager.default.removeItem(at: tmpDir)
                self.status = .error("Update failed: \(error.localizedDescription)")
            }
        }
    }

    private nonisolated static func runDetached<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated) {
            try work()
        }.value
    }

    private nonisolated static func runProcess(_ launchPath: String, args: [String], cwd: String? = nil) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: launchPath)
        process.arguments = args
        if let cwd = cwd {
            process.currentDirectoryURL = URL(fileURLWithPath: cwd)
        }
        let errPipe = Pipe()
        process.standardOutput = Pipe()
        process.standardError = errPipe

        try process.run()
        process.waitUntilExit()

        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Exit code \(process.terminationStatus)"
            throw NSError(domain: "WinSnapUpdater", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: errText
            ])
        }
    }
}
