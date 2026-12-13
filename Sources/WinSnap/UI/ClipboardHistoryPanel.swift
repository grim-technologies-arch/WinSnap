import AppKit
import SwiftUI

private struct ClipboardHistoryContentView: View {
    @ObservedObject var manager: ClipboardManager
    let onPaste: (ClipboardItem) -> Void
    let onDismiss: () -> Void

    @State private var searchText = ""

    private var filteredItems: [ClipboardItem] {
        if searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return manager.items
        }
        return manager.items.filter { $0.text.localizedCaseInsensitiveContains(searchText) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Clipboard History", systemImage: "clipboard")
                    .font(.headline)
                Spacer()
                if !manager.items.isEmpty {
                    Button("Clear") {
                        manager.clearUnpinned()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            TextField("Search clipboard...", text: $searchText)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)

            if filteredItems.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.title2)
                        .foregroundStyle(.tertiary)
                    Text(manager.items.isEmpty ? "Copy something to start your history" : "No matching clips")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredItems) { item in
                            clipRow(item)
                        }
                    }
                }
                .frame(maxHeight: 280)
            }
        }
        .padding(14)
        .frame(width: 340)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.30), radius: 18, y: 8)
    }

    private func clipRow(_ item: ClipboardItem) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                onPaste(item)
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.text.trimmingCharacters(in: .whitespacesAndNewlines))
                        .font(.subheadline)
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    Text(item.date, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            VStack(spacing: 6) {
                Button {
                    manager.togglePin(item)
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.caption)
                        .foregroundStyle(item.isPinned ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "Unpin" : "Pin")

                Button {
                    manager.delete(item)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete")
            }
        }
        .padding(9)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}

private final class KeyablePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Windows 11-style `Win+V` (`Option+Shift+V`) floating clipboard history popup.
@MainActor
final class ClipboardHistoryController {
    private let manager: ClipboardManager
    private var panel: KeyablePanel?
    private var clickOutsideMonitor: Any?
    private var previousApp: NSRunningApplication?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    init(manager: ClipboardManager) {
        self.manager = manager
    }

    func toggle() {
        if isVisible {
            hide()
        } else {
            showNearCursor()
        }
    }

    func showNearCursor() {
        // Remember which app was active so pasting returns focus cleanly to it
        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousApp = front
        }

        let contentView = ClipboardHistoryContentView(
            manager: manager,
            onPaste: { [weak self] item in
                guard let self = self else { return }
                let targetApp = self.previousApp
                self.hide()
                targetApp?.activate()
                self.manager.copyAndPaste(item)
            },
            onDismiss: { [weak self] in
                self?.hide()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let size = CGSize(width: 340, height: 390)
        hosting.frame = NSRect(origin: .zero, size: size)

        let p = ensurePanel()
        p.contentView = hosting

        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let x = min(max(mouseLoc.x - size.width / 2, vf.minX + 12), vf.maxX - size.width - 12)
        let y = min(max(mouseLoc.y - size.height + 24, vf.minY + 12), vf.maxY - size.height - 12)

        p.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        NSApp.activate(ignoringOtherApps: true)
        p.makeKeyAndOrderFront(nil)

        installOutsideClickMonitor()
    }

    func hide() {
        removeOutsideClickMonitor()
        panel?.orderOut(nil)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        clickOutsideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self = self, let p = self.panel, p.isVisible else { return }
                if !p.frame.contains(NSEvent.mouseLocation) {
                    self.hide()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let m = clickOutsideMonitor {
            NSEvent.removeMonitor(m)
            clickOutsideMonitor = nil
        }
    }

    private func ensurePanel() -> KeyablePanel {
        if let existing = panel {
            return existing
        }
        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 390),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.panel = p
        return p
    }
}
