import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var updateManager: UpdateManager

    init(appState: AppState) {
        self.appState = appState
        self.updateManager = appState.updateManager
    }

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            snappingTab
                .tabItem {
                    Label("Snapping", systemImage: "rectangle.split.2x2")
                }

            windowsExtrasTab
                .tabItem {
                    Label("Windows Extras", systemImage: "sparkles")
                }

            shortcutsTab
                .tabItem {
                    Label("Shortcuts", systemImage: "keyboard")
                }
        }
        .frame(width: 520, height: 470)
    }

    private var generalTab: some View {
        Form {
            Section {
                Toggle("Enable WinSnap", isOn: $appState.isEnabled)
                Toggle("Replace macOS built-in edge tiling while active", isOn: $appState.replaceMacOSTiling)
                    .disabled(!appState.isEnabled)
                Toggle("Launch at Login", isOn: Binding(
                    get: { appState.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))
            } header: {
                Text("System Integration")
            } footer: {
                Text("Disabling WinSnap or quitting the app immediately restores your original macOS window manager settings.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                HStack {
                    Label(
                        appState.isAccessibilityGranted ? "Accessibility Permission Granted" : "Accessibility Permission Required",
                        systemImage: appState.isAccessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                    )
                    .foregroundStyle(appState.isAccessibilityGranted ? .green : .orange)

                    Spacer()

                    if !appState.isAccessibilityGranted {
                        Button("Open System Settings") {
                            appState.requestAccessibilityPermission()
                        }
                    } else {
                        Button("Re-check") {
                            appState.refreshAccessibilityStatus(prompt: false)
                        }
                    }
                }
            }

            Section("Updates") {
                Toggle("Automatically check for updates", isOn: $updateManager.autoCheckForUpdates)
                Toggle("Automatically install updates in background", isOn: $updateManager.autoInstallUpdates)
                    .disabled(!updateManager.autoCheckForUpdates)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Build: \(updateManager.shortCurrentCommit)")
                            .font(.subheadline)
                        Text(updateStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    switch updateManager.status {
                    case .checking:
                        ProgressView()
                            .controlSize(.small)
                    case .installing:
                        ProgressView()
                            .controlSize(.small)
                    case .available:
                        Button("Install & Relaunch") {
                            updateManager.installUpdateAndRelaunch()
                        }
                        .buttonStyle(.borderedProminent)
                    default:
                        Button("Check for Updates") {
                            updateManager.checkForUpdates(userInitiated: true)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var updateStatusText: String {
        switch updateManager.status {
        case .idle:
            return "Ready to check GitHub for updates"
        case .checking:
            return "Checking GitHub..."
        case .upToDate:
            return "WinSnap is up to date"
        case .available(let sha, let msg):
            return "Update \(String(sha.prefix(7))): \(msg)"
        case .installing(let msg):
            return msg
        case .error(let msg):
            return msg
        }
    }

    private var snappingTab: some View {
        Form {
            Section("Aero Snap (Drag to Edges)") {
                Toggle("Enable Aero Snap dragging", isOn: $appState.enableAeroSnap)
                Toggle("Top edge — Maximize window", isOn: $appState.enableTopMaximize)
                    .disabled(!appState.enableAeroSnap)
                Toggle("Left & right edges — 50% Split", isOn: $appState.enableHalves)
                    .disabled(!appState.enableAeroSnap)
                Toggle("Screen corners — 25% Quarters", isOn: $appState.enableCorners)
                    .disabled(!appState.enableAeroSnap)
                Toggle("Restore original size when dragging away", isOn: $appState.restoreOnDrag)
                    .disabled(!appState.enableAeroSnap)
            }
            .disabled(!appState.isEnabled)

            Section("Windows 11 Snap Layouts & Maximize") {
                Toggle("Show Snap Layouts popup when hovering green zoom button", isOn: $appState.enableSnapLayoutsHover)
                Toggle("True Maximize on green button click (instead of Full Screen Space)", isOn: $appState.enableTrueMaximize)
                Toggle("Keyboard Window Snapping (⌃⌥ + Arrows)", isOn: $appState.enableKeyboardSnapping)
            }
            .disabled(!appState.isEnabled)

            Section("Appearance & Feel") {
                Picker("Snap preview overlay", selection: $appState.previewStyle) {
                    ForEach(PreviewOverlayStyle.allCases) { style in
                        Text(style.displayName).tag(style)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Window gap")
                        Spacer()
                        Text("\(Int(appState.windowGap)) px")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $appState.windowGap, in: 0...16, step: 2)
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Edge trigger sensitivity")
                        Spacer()
                        Text("\(Int(appState.edgeMargin)) px")
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    Slider(value: $appState.edgeMargin, in: 4...24, step: 2)
                }
            }
            .disabled(!appState.isEnabled)
        }
        .formStyle(.grouped)
    }

    private var windowsExtrasTab: some View {
        Form {
            Section {
                Toggle("Windows-style Per-Window Switcher (⌥Tab)", isOn: $appState.enableWindowSwitcher)
                Toggle("Also replace macOS ⌘Tab App Switcher", isOn: $appState.replaceCmdTab)
                    .disabled(!appState.enableWindowSwitcher)
            } header: {
                Text("Window Switching")
            } footer: {
                Text("Switches between individual windows across all apps instead of macOS's app-only ⌘Tab. Press W to close a window or Esc to cancel.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Finder Cut & Paste for files (⌘X → ⌘V)", isOn: $appState.enableFinderCutPaste)
            } header: {
                Text("File Management")
            } footer: {
                Text("Lets you press ⌘X and ⌘V in Finder to move files cleanly like Windows Explorer, while still allowing normal text editing.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Built-in Clipboard History", isOn: $appState.enableClipboardHistory)
                Picker("Clipboard shortcut (Win+V style)", selection: $appState.clipboardShortcut) {
                    ForEach(ClipboardShortcutPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }
                .disabled(!appState.enableClipboardHistory)
            } header: {
                Text("Clipboard")
            } footer: {
                Text("Keeps recent copied text with pinning and instant paste, inspired by Windows 11 Win+V.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Reverse external mouse scroll wheel (keep trackpad Natural Scrolling)", isOn: $appState.enableMouseScrollFlip)
            } header: {
                Text("Scrolling")
            } footer: {
                Text("Flips scroll direction only for discrete external mouse wheels while leaving your MacBook trackpad untouched.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .disabled(!appState.isEnabled)
    }

    private var shortcutsTab: some View {
        Form {
            Section("Window Snapping") {
                shortcutRow("Snap Left Half", "⌃ ⌥ ←")
                shortcutRow("Snap Right Half", "⌃ ⌥ →")
                shortcutRow("Maximize / Top Quarter", "⌃ ⌥ ↑")
                shortcutRow("Restore / Bottom Quarter / Minimize", "⌃ ⌥ ↓")
                shortcutRow("Top-Left / Top-Right Quarter", "⌃ ⌥ U / I")
                shortcutRow("Bottom-Left / Bottom-Right Quarter", "⌃ ⌥ J / K")
                shortcutRow("Move Window to Previous / Next Monitor", "⌃ ⌥ ⌘ ← / →")
                shortcutRow("Open Windows 11 Snap Layouts", "⌃ ⌥ Z")
            }

            Section("Windows Extras") {
                shortcutRow("Per-Window Switcher (Alt+Tab)", appState.replaceCmdTab ? "⌥ Tab or ⌘ Tab" : "⌥ Tab / ⌥ ⇧ Tab")
                shortcutRow("Clipboard History (Win+V)", appState.clipboardShortcut.shortLabel)
                shortcutRow("Finder Move File (Cut & Paste)", "⌘ X → ⌘ V")
            }
        }
        .formStyle(.grouped)
    }

    private func shortcutRow(_ title: String, _ keys: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys)
                .font(.system(.caption, design: .monospaced).weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                )
        }
    }
}
