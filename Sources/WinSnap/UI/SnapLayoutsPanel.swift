import AppKit
import SwiftUI

struct SnapLayoutTile: Identifiable, Hashable {
    let id: String
    /// Normalized rect within the screen's visible frame (0.0...1.0)
    let normalizedRect: CGRect

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct SnapLayoutPreset: Identifiable {
    let id: String
    let name: String
    let tiles: [SnapLayoutTile]

    static let allPresets: [SnapLayoutPreset] = [
        SnapLayoutPreset(
            id: "halves",
            name: "50 / 50",
            tiles: [
                SnapLayoutTile(id: "h-l", normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 1)),
                SnapLayoutTile(id: "h-r", normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 1))
            ]
        ),
        SnapLayoutPreset(
            id: "wide-left",
            name: "67 / 33",
            tiles: [
                SnapLayoutTile(id: "wl-l", normalizedRect: CGRect(x: 0, y: 0, width: 0.6667, height: 1)),
                SnapLayoutTile(id: "wl-r", normalizedRect: CGRect(x: 0.6667, y: 0, width: 0.3333, height: 1))
            ]
        ),
        SnapLayoutPreset(
            id: "thirds",
            name: "3 Columns",
            tiles: [
                SnapLayoutTile(id: "t-1", normalizedRect: CGRect(x: 0, y: 0, width: 1.0 / 3.0, height: 1)),
                SnapLayoutTile(id: "t-2", normalizedRect: CGRect(x: 1.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 1)),
                SnapLayoutTile(id: "t-3", normalizedRect: CGRect(x: 2.0 / 3.0, y: 0, width: 1.0 / 3.0, height: 1))
            ]
        ),
        SnapLayoutPreset(
            id: "half-quarters",
            name: "Half + Quarters",
            tiles: [
                SnapLayoutTile(id: "hq-l", normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 1)),
                SnapLayoutTile(id: "hq-tr", normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)),
                SnapLayoutTile(id: "hq-br", normalizedRect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
            ]
        ),
        SnapLayoutPreset(
            id: "quarters",
            name: "2×2 Grid",
            tiles: [
                SnapLayoutTile(id: "q-tl", normalizedRect: CGRect(x: 0, y: 0, width: 0.5, height: 0.5)),
                SnapLayoutTile(id: "q-tr", normalizedRect: CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)),
                SnapLayoutTile(id: "q-bl", normalizedRect: CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)),
                SnapLayoutTile(id: "q-br", normalizedRect: CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5))
            ]
        ),
        SnapLayoutPreset(
            id: "center-focus",
            name: "25 / 50 / 25",
            tiles: [
                SnapLayoutTile(id: "cf-l", normalizedRect: CGRect(x: 0, y: 0, width: 0.25, height: 1)),
                SnapLayoutTile(id: "cf-c", normalizedRect: CGRect(x: 0.25, y: 0, width: 0.5, height: 1)),
                SnapLayoutTile(id: "cf-r", normalizedRect: CGRect(x: 0.75, y: 0, width: 0.25, height: 1))
            ]
        )
    ]
}

private struct SnapLayoutsContentView: View {
    let onSelectTile: (SnapLayoutTile) -> Void
    let onMaximize: () -> Void
    @State private var hoveredTileID: String?

    private let columns = [
        GridItem(.fixed(82), spacing: 10),
        GridItem(.fixed(82), spacing: 10),
        GridItem(.fixed(82), spacing: 10)
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Snap Layouts")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Maximize") {
                    onMaximize()
                }
                .buttonStyle(.borderless)
                .font(.caption.weight(.medium))
                .foregroundStyle(Color.accentColor)
            }

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(SnapLayoutPreset.allPresets) { preset in
                    presetThumbnail(preset)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }

    private func presetThumbnail(_ preset: SnapLayoutPreset) -> some View {
        let width: CGFloat = 82
        let height: CGFloat = 50
        let gap: CGFloat = 3

        return ZStack(alignment: .topLeading) {
            ForEach(preset.tiles) { tile in
                let x = tile.normalizedRect.minX * width + gap / 2
                let y = tile.normalizedRect.minY * height + gap / 2
                let w = max(6, tile.normalizedRect.width * width - gap)
                let h = max(6, tile.normalizedRect.height * height - gap)
                let isHovered = hoveredTileID == tile.id

                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.85) : Color.primary.opacity(0.16))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                isHovered ? Color.white.opacity(0.85) : Color.primary.opacity(0.22),
                                lineWidth: 1
                            )
                    )
                    .frame(width: w, height: h)
                    .offset(x: x, y: y)
                    .onHover { hovering in
                        hoveredTileID = hovering ? tile.id : (hoveredTileID == tile.id ? nil : hoveredTileID)
                    }
                    .onTapGesture {
                        onSelectTile(tile)
                    }
            }
        }
        .frame(width: width, height: height)
        .help(preset.name)
    }
}

/// Manages the floating Windows 11 Snap Layouts picker triggered by hovering over a window's green zoom button
/// or pressing `Control + Option + Z`.
@MainActor
final class SnapLayoutsController {
    private var panel: NSPanel?
    private var targetWindow: ManagedWindow?
    private var anchorButtonQuartzRect: CGRect?
    private var dismissTimer: Timer?

    private let windowController: WindowController
    private let gapProvider: () -> CGFloat

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    init(windowController: WindowController, gapProvider: @escaping () -> CGFloat) {
        self.windowController = windowController
        self.gapProvider = gapProvider
    }

    func show(for window: ManagedWindow, nearButtonQuartzRect buttonRect: CGRect?) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        targetWindow = window
        anchorButtonQuartzRect = buttonRect

        let panelSize = CGSize(width: 292, height: 158)
        let originAppKit: NSPoint

        if let btn = buttonRect {
            let btnAppKit = ScreenGeometry.quartzToAppKit(btn)
            originAppKit = NSPoint(
                x: max(12, btnAppKit.midX - 42),
                y: max(12, btnAppKit.minY - panelSize.height - 8)
            )
        } else if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            originAppKit = NSPoint(
                x: vf.midX - panelSize.width / 2,
                y: vf.midY - panelSize.height / 2
            )
        } else {
            originAppKit = NSPoint(x: 200, y: 200)
        }

        let contentView = SnapLayoutsContentView(
            onSelectTile: { [weak self] tile in
                self?.applyTile(tile)
            },
            onMaximize: { [weak self] in
                self?.applyMaximize()
            }
        )

        let hosting = NSHostingView(rootView: contentView)
        hosting.frame = NSRect(origin: .zero, size: panelSize)

        let p = ensurePanel()
        p.contentView = hosting
        p.setFrame(NSRect(origin: originAppKit, size: panelSize), display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            p.animator().alphaValue = 1.0
        }
    }

    func hide() {
        dismissTimer?.invalidate()
        dismissTimer = nil
        targetWindow = nil
        anchorButtonQuartzRect = nil
        panel?.orderOut(nil)
    }

    /// Called on mouse movement to dismiss the panel smoothly when cursor moves away from both the button and panel.
    func handleMouseMoved(to quartzPoint: CGPoint) {
        guard isVisible, let p = panel else { return }
        let appKitPoint = ScreenGeometry.quartzToAppKit(quartzPoint)
        let expandedPanel = p.frame.insetBy(dx: -16, dy: -16)

        var insideAnchor = false
        if let btn = anchorButtonQuartzRect {
            let expandedBtn = ScreenGeometry.quartzToAppKit(btn).insetBy(dx: -18, dy: -18)
            insideAnchor = expandedBtn.contains(appKitPoint)
        }

        if expandedPanel.contains(appKitPoint) || insideAnchor {
            dismissTimer?.invalidate()
            dismissTimer = nil
        } else if dismissTimer == nil {
            dismissTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: false) { [weak self] _ in
                Task { @MainActor in
                    self?.hide()
                }
            }
        }
    }

    private func applyTile(_ tile: SnapLayoutTile) {
        guard let win = targetWindow,
              let currentFrame = windowController.frame(of: win) else {
            hide()
            return
        }

        let center = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        guard let screen = ScreenGeometry.screen(containingQuartzPoint: center) ?? NSScreen.main else {
            hide()
            return
        }

        let visible = ScreenGeometry.quartzVisibleFrame(of: screen)
        let g = max(0, gapProvider())
        let r = tile.normalizedRect

        let target = CGRect(
            x: visible.minX + r.minX * visible.width + g,
            y: visible.minY + r.minY * visible.height + g,
            width: r.width * visible.width - g * 2,
            height: r.height * visible.height - g * 2
        )

        windowController.snapToCustomRect(win, targetFrame: target)
        hide()
    }

    private func applyMaximize() {
        guard let win = targetWindow else {
            hide()
            return
        }
        windowController.toggleTrueMaximize(win, gap: gapProvider())
        hide()
    }

    private func ensurePanel() -> NSPanel {
        if let existing = panel {
            return existing
        }
        let p = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 292, height: 158),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        self.panel = p
        return p
    }
}
