import AppKit
import SwiftUI

@MainActor
final class WindowSwitcherState: ObservableObject {
    @Published var windows: [SwitcherWindowItem] = []
    @Published var thumbnails: [CGWindowID: NSImage] = [:]
    @Published var selectedIndex: Int = 0
    @Published var hasScreenRecording: Bool = true
}

private struct WindowSwitcherContentView: View {
    @ObservedObject var state: WindowSwitcherState
    let onSelect: (SwitcherWindowItem) -> Void
    let onClose: (SwitcherWindowItem) -> Void
    let onRequestScreenRecording: () -> Void

    private let cardWidth: CGFloat = 216
    private let previewHeight: CGFloat = 132

    private var maxPanelWidth: CGFloat {
        let screenWidth = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.width ?? 1440
        return min(screenWidth * 0.88, 1280)
    }

    private var idealContentWidth: CGFloat {
        let count = max(state.windows.count, 1)
        let cardsTotal = CGFloat(count) * cardWidth + CGFloat(max(count - 1, 0)) * 12 + 8
        return min(max(cardsTotal, 340), maxPanelWidth - 36)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !state.hasScreenRecording {
                HStack(spacing: 8) {
                    Image(systemName: "video.badge.checkmark")
                        .foregroundStyle(.orange)
                    Text("Enable Screen Recording for live window previews")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Enable Live Previews") {
                        onRequestScreenRecording()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.orange.opacity(0.12))
                )
            }

            if state.windows.isEmpty {
                Text("No open windows")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(width: 340, height: 100)
            } else {
                ScrollViewReader { proxy in
                    ScrollView(.horizontal, showsIndicators: true) {
                        LazyHStack(spacing: 12) {
                            ForEach(Array(state.windows.enumerated()), id: \.element.id) { index, item in
                                windows11Card(
                                    item: item,
                                    thumbnail: state.thumbnails[item.id],
                                    isSelected: index == state.selectedIndex
                                )
                                .id(item.id)
                                .onTapGesture {
                                    onSelect(item)
                                }
                            }
                        }
                        .padding(4)
                    }
                    .frame(width: idealContentWidth, height: previewHeight + 56)
                    .onAppear {
                        scrollToSelected(proxy: proxy, animated: false)
                    }
                    .onChange(of: state.selectedIndex) { _, _ in
                        scrollToSelected(proxy: proxy, animated: true)
                    }
                }
            }

            HStack {
                Text("Windows Switcher")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("Release key to switch • W to close • Esc to cancel")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(18)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.42), radius: 28, y: 12)
    }

    private func scrollToSelected(proxy: ScrollViewProxy, animated: Bool) {
        guard state.windows.indices.contains(state.selectedIndex) else { return }
        let targetID = state.windows[state.selectedIndex].id
        if animated {
            withAnimation(.easeOut(duration: 0.14)) {
                proxy.scrollTo(targetID, anchor: .center)
            }
        } else {
            proxy.scrollTo(targetID, anchor: .center)
        }
    }

    private func windows11Card(item: SwitcherWindowItem, thumbnail: NSImage?, isSelected: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            // Windows 11 card titlebar: small app icon + window title + close X
            HStack(spacing: 6) {
                Image(nsImage: item.appIcon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 16, height: 16)

                Text(item.windowTitle)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                    .foregroundStyle(.primary)

                Spacer(minLength: 4)

                Button {
                    onClose(item)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                        .background(
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color.primary.opacity(isSelected ? 0.10 : 0.04))
                        )
                }
                .buttonStyle(.plain)
                .help("Close window")
            }

            // Live window preview area
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(Color.black.opacity(0.22))

                if let thumb = thumbnail {
                    Image(nsImage: thumb)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(2)
                } else {
                    VStack(spacing: 6) {
                        Image(nsImage: item.appIcon)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: 42, height: 42)
                        Text(item.appName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if item.isMinimized {
                    VStack {
                        Spacer()
                        HStack {
                            Spacer()
                            Text("Minimized")
                                .font(.system(size: 9, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(.ultraThinMaterial))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(6)
                }
            }
            .frame(width: cardWidth - 16, height: previewHeight)
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
            )
        }
        .padding(8)
        .frame(width: cardWidth)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isSelected ? Color.accentColor : Color.white.opacity(0.12),
                    lineWidth: isSelected ? 2.5 : 1
                )
        )
    }
}

/// Windows 11-style per-window Alt+Tab (`⌥Tab` / `⌘Tab`) switcher HUD with live window previews.
@MainActor
final class WindowSwitcherController {
    private let state = WindowSwitcherState()
    private var panel: NSPanel?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func cycle(backward: Bool) {
        if !isVisible {
            let openWindows = WindowEnumerator.listOpenWindows()
            guard !openWindows.isEmpty else { return }

            state.windows = openWindows
            // Keep cached thumbnails for minimized windows that may no longer have a live buffer
            let openIDs = Set(openWindows.map { $0.id })
            state.thumbnails = state.thumbnails.filter { openIDs.contains($0.key) }
            state.hasScreenRecording = WindowEnumerator.hasScreenRecordingPermission()

            // Start on the second window (most recently used previous window), just like Windows Alt+Tab
            if openWindows.count > 1 {
                state.selectedIndex = backward ? (openWindows.count - 1) : 1
            } else {
                state.selectedIndex = 0
            }

            showPanel()

            let ids = openWindows.map { $0.id }
            WindowEnumerator.captureThumbnails(for: ids) { [weak self] winID, image in
                guard let self = self, self.isVisible else { return }
                self.state.thumbnails[winID] = image
            }
        } else {
            guard !state.windows.isEmpty else { return }
            if backward {
                state.selectedIndex = (state.selectedIndex - 1 + state.windows.count) % state.windows.count
            } else {
                state.selectedIndex = (state.selectedIndex + 1) % state.windows.count
            }
        }
    }

    func moveSelection(delta: Int) {
        guard isVisible, !state.windows.isEmpty else { return }
        state.selectedIndex = (state.selectedIndex + delta + state.windows.count) % state.windows.count
    }

    func closeSelectedWindow() {
        guard isVisible, state.windows.indices.contains(state.selectedIndex) else { return }
        let target = state.windows[state.selectedIndex]
        WindowEnumerator.closeWindow(target)
        state.windows.remove(at: state.selectedIndex)
        state.thumbnails.removeValue(forKey: target.id)
        if state.windows.isEmpty {
            cancel()
        } else {
            state.selectedIndex = min(state.selectedIndex, state.windows.count - 1)
        }
    }

    func commitSelection() {
        guard isVisible else { return }
        let selected: SwitcherWindowItem? = state.windows.indices.contains(state.selectedIndex)
            ? state.windows[state.selectedIndex]
            : nil
        hidePanel()
        if let item = selected {
            WindowEnumerator.focusWindow(item)
        }
    }

    func cancel() {
        hidePanel()
    }

    private func showPanel() {
        let contentView = WindowSwitcherContentView(
            state: state,
            onSelect: { [weak self] item in
                self?.hidePanel()
                WindowEnumerator.focusWindow(item)
            },
            onClose: { [weak self] item in
                WindowEnumerator.closeWindow(item)
                self?.state.windows.removeAll { $0.id == item.id }
                self?.state.thumbnails.removeValue(forKey: item.id)
                if self?.state.windows.isEmpty == true {
                    self?.hidePanel()
                }
            },
            onRequestScreenRecording: { [weak self] in
                self?.hidePanel()
                WindowEnumerator.requestScreenRecordingPermission()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        let fittingSize = hosting.fittingSize
        let screenWidth = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame.width ?? 1440
        let size = CGSize(
            width: max(360, min(fittingSize.width, screenWidth * 0.92)),
            height: max(180, min(fittingSize.height, 280))
        )

        let p = ensurePanel()
        p.contentView = hosting

        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let origin = NSPoint(
                x: vf.midX - size.width / 2,
                y: vf.midY - size.height / 2
            )
            p.setFrame(NSRect(origin: origin, size: size), display: true)
        }

        p.orderFrontRegardless()
    }

    private func hidePanel() {
        panel?.orderOut(nil)
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 260),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .screenSaver
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.panel = p
        return p
    }
}
