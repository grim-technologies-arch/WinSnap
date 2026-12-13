import AppKit
import SwiftUI

struct MenuBarView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var updateManager: UpdateManager
    @Environment(\.openWindow) private var openWindow

    init(appState: AppState) {
        self.appState = appState
        self.updateManager = appState.updateManager
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header + Master Toggle
            HStack(spacing: 10) {
                Image(systemName: appState.isEnabled ? "rectangle.split.2x2.fill" : "rectangle.split.2x2")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(statusColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text("WinSnap")
                        .font(.headline)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Toggle("", isOn: $appState.isEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
            }

            if !appState.isAccessibilityGranted {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Label("Accessibility Permission Required", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)

                    Text("WinSnap needs Accessibility access to manage windows, shortcuts, and scroll events.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(spacing: 8) {
                        Button("Grant Access...") {
                            appState.requestAccessibilityPermission()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button("Reset Stale Entry") {
                            appState.resetAndRequestAccessibilityPermission()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .help("Clears old cached permissions if WinSnap was already toggled on")
                    }
                }
            }

            if case let .available(sha, message) = updateManager.status {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Label("Update Available (\(String(sha.prefix(7))))", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Button("Install & Relaunch") {
                        updateManager.installUpdateAndRelaunch()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            } else if case let .installing(progress) = updateManager.status {
                Divider()
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text(progress)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Windows Features")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)

                Toggle("Aero Snap (Drag to Edges)", isOn: $appState.enableAeroSnap)
                    .font(.subheadline)
                Toggle("Snap Layouts (Hover Green Button)", isOn: $appState.enableSnapLayoutsHover)
                    .font(.subheadline)
                Toggle("True Maximize (Green Button)", isOn: $appState.enableTrueMaximize)
                    .font(.subheadline)
                Toggle("Per-Window Switcher (⌥Tab / ⌘Tab)", isOn: $appState.enableWindowSwitcher)
                    .font(.subheadline)
                Toggle("Finder Cut & Paste (⌘X → ⌘V)", isOn: $appState.enableFinderCutPaste)
                    .font(.subheadline)
                Toggle("Clipboard History (\(appState.clipboardShortcut.shortLabel))", isOn: $appState.enableClipboardHistory)
                    .font(.subheadline)
                Toggle("Flip External Mouse Scroll", isOn: $appState.enableMouseScrollFlip)
                    .font(.subheadline)
            }
            .disabled(!appState.isEnabled)

            Divider()

            HStack(spacing: 8) {
                Button {
                    appState.showSnapLayouts()
                } label: {
                    Label("Layouts", systemImage: "square.grid.2x2")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!appState.isEnabled || !appState.isAccessibilityGranted)

                Button {
                    appState.toggleClipboardHistory()
                } label: {
                    Label("Clipboard", systemImage: "clipboard")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!appState.isEnabled || !appState.enableClipboardHistory)
            }

            Divider()

            HStack {
                Button {
                    NSApp.activate(ignoringOtherApps: true)
                    openWindow(id: "settings")
                } label: {
                    Label("Settings...", systemImage: "gearshape")
                }
                .buttonStyle(.borderless)

                Spacer()

                Button(role: .destructive) {
                    appState.shutdownAndRestoreMacOS()
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "power")
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(14)
        .frame(width: 296)
    }

    private var statusColor: Color {
        if !appState.isEnabled {
            return .secondary
        }
        return appState.isAccessibilityGranted ? .accentColor : .orange
    }

    private var statusSubtitle: String {
        if !appState.isEnabled {
            return "Disabled (macOS native active)"
        }
        if !appState.isAccessibilityGranted {
            return "Waiting for Accessibility..."
        }
        return appState.isMonitorRunning ? "Active — Windows Mode" : "Starting..."
    }
}
