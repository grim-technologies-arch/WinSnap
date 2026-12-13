import AppKit
import QuartzCore

enum PreviewOverlayStyle: String, CaseIterable, Identifiable {
    case windows11Acrylic = "acrylic"
    case minimalOutline = "minimal"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .windows11Acrylic: return "Windows 11 Acrylic"
        case .minimalOutline: return "Minimal Glass Border"
        }
    }
}

/// Non-activating, click-through floating overlay that previews the target snap zone
/// with a smooth Windows 11-style frosted glass animation.
@MainActor
final class SnapPreviewOverlay {
    private var panel: NSPanel?
    private var visualEffectView: NSVisualEffectView?
    private var borderView: NSView?
    private var isShowing = false
    private var currentTargetRect: NSRect = .zero

    func show(quartzRect: CGRect, fromCursor cursorQuartz: CGPoint, style: PreviewOverlayStyle) {
        let appKitRect = ScreenGeometry.quartzToAppKit(quartzRect).insetBy(dx: 6, dy: 6)
        guard appKitRect.width > 20, appKitRect.height > 20 else { return }

        let panel = ensurePanel(style: style)
        applyStyle(style)

        if !isShowing {
            // Start slightly expanded from the cursor for a crisp Windows 11 "bloom" feel
            let cursorAppKit = ScreenGeometry.quartzToAppKit(cursorQuartz)
            let startSize = CGSize(width: 80, height: 60)
            let startRect = NSRect(
                x: min(max(cursorAppKit.x - startSize.width / 2, appKitRect.minX), appKitRect.maxX - startSize.width),
                y: min(max(cursorAppKit.y - startSize.height / 2, appKitRect.minY), appKitRect.maxY - startSize.height),
                width: startSize.width,
                height: startSize.height
            )

            panel.setFrame(startRect, display: false)
            panel.alphaValue = 0.0
            panel.orderFrontRegardless()
            isShowing = true
            currentTargetRect = appKitRect

            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1.0, 0.3, 1.0)
                panel.animator().setFrame(appKitRect, display: true)
                panel.animator().alphaValue = 1.0
            }
        } else if abs(appKitRect.origin.x - currentTargetRect.origin.x) > 1 ||
                  abs(appKitRect.origin.y - currentTargetRect.origin.y) > 1 ||
                  abs(appKitRect.width - currentTargetRect.width) > 1 ||
                  abs(appKitRect.height - currentTargetRect.height) > 1 {
            currentTargetRect = appKitRect
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1.0)
                panel.animator().setFrame(appKitRect, display: true)
            }
        }
    }

    func hide() {
        guard isShowing, let panel = panel else { return }
        isShowing = false
        currentTargetRect = .zero

        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.11
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self = self, !self.isShowing else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    private func ensurePanel(style: PreviewOverlayStyle) -> NSPanel {
        if let existing = panel {
            return existing
        }

        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.level = .floating
        newPanel.ignoresMouseEvents = true
        newPanel.hidesOnDeactivate = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        newPanel.animationBehavior = .none

        let container = NSView(frame: newPanel.contentView?.bounds ?? .zero)
        container.autoresizingMask = [.width, .height]
        container.wantsLayer = true

        let vfx = NSVisualEffectView(frame: container.bounds)
        vfx.autoresizingMask = [.width, .height]
        vfx.blendingMode = .behindWindow
        vfx.material = .hudWindow
        vfx.state = .active
        vfx.wantsLayer = true
        vfx.layer?.cornerRadius = 12
        vfx.layer?.masksToBounds = true

        let border = NSView(frame: container.bounds)
        border.autoresizingMask = [.width, .height]
        border.wantsLayer = true
        border.layer?.cornerRadius = 12
        border.layer?.masksToBounds = true

        container.addSubview(vfx)
        container.addSubview(border)
        newPanel.contentView = container

        self.panel = newPanel
        self.visualEffectView = vfx
        self.borderView = border
        applyStyle(style)
        return newPanel
    }

    private func applyStyle(_ style: PreviewOverlayStyle) {
        guard let vfx = visualEffectView, let border = borderView else { return }
        switch style {
        case .windows11Acrylic:
            vfx.isHidden = false
            vfx.alphaValue = 0.72
            border.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.14).cgColor
            border.layer?.borderWidth = 1.5
            border.layer?.borderColor = NSColor.white.withAlphaComponent(0.55).cgColor
        case .minimalOutline:
            vfx.isHidden = true
            border.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.10).cgColor
            border.layer?.borderWidth = 2.0
            border.layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
        }
    }
}
