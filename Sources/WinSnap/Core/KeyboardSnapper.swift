import AppKit
import CoreGraphics

enum KeyboardSnapAction {
    case snapLeft
    case snapRight
    case snapUpMaximize
    case snapDownRestoreOrMinimize
    case topLeftQuarter
    case topRightQuarter
    case bottomLeftQuarter
    case bottomRightQuarter
    case moveNextMonitor
    case movePreviousMonitor
}

/// Implements Windows 10/11 `Win + Arrow` keyboard window management
/// (mapped cleanly to `Control + Option + Arrow` on macOS).
final class KeyboardSnapper {
    private let windowController: WindowController

    init(windowController: WindowController) {
        self.windowController = windowController
    }

    func perform(_ action: KeyboardSnapAction, gap: CGFloat) {
        guard let window = windowController.focusedWindow(),
              windowController.isResizable(window),
              let currentFrame = windowController.frame(of: window) else {
            return
        }

        let center = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        guard let screen = ScreenGeometry.screen(containingQuartzPoint: center) ?? NSScreen.main else {
            return
        }

        let existing = windowController.snappedRecord(for: window.windowID)

        switch action {
        case .snapLeft:
            let zone: SnapZone = (existing?.snappedZone == .topLeftQuarter || existing?.snappedZone == .bottomLeftQuarter)
                ? .leftHalf
                : .leftHalf
            let target = zone.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: zone, targetFrame: target, preDragFrame: currentFrame)

        case .snapRight:
            let zone: SnapZone = .rightHalf
            let target = zone.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: zone, targetFrame: target, preDragFrame: currentFrame)

        case .snapUpMaximize:
            // Windows behavior: if snapped left/right, Win+Up promotes to top quarter; otherwise maximizes
            let zone: SnapZone
            if existing?.snappedZone == .leftHalf {
                zone = .topLeftQuarter
            } else if existing?.snappedZone == .rightHalf {
                zone = .topRightQuarter
            } else {
                zone = .maximize
            }
            let target = zone.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: zone, targetFrame: target, preDragFrame: currentFrame)

        case .snapDownRestoreOrMinimize:
            // Windows behavior: if snapped left/right -> bottom quarter; if maximized/quartered -> restore; else minimize
            if existing?.snappedZone == .leftHalf {
                let target = SnapZone.bottomLeftQuarter.targetQuartzFrame(on: screen, gap: gap)
                windowController.snap(window, to: .bottomLeftQuarter, targetFrame: target, preDragFrame: currentFrame)
            } else if existing?.snappedZone == .rightHalf {
                let target = SnapZone.bottomRightQuarter.targetQuartzFrame(on: screen, gap: gap)
                windowController.snap(window, to: .bottomRightQuarter, targetFrame: target, preDragFrame: currentFrame)
            } else if existing != nil {
                windowController.restoreSnapped(window)
            } else {
                windowController.minimize(window)
            }

        case .topLeftQuarter:
            let target = SnapZone.topLeftQuarter.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: .topLeftQuarter, targetFrame: target, preDragFrame: currentFrame)

        case .topRightQuarter:
            let target = SnapZone.topRightQuarter.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: .topRightQuarter, targetFrame: target, preDragFrame: currentFrame)

        case .bottomLeftQuarter:
            let target = SnapZone.bottomLeftQuarter.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: .bottomLeftQuarter, targetFrame: target, preDragFrame: currentFrame)

        case .bottomRightQuarter:
            let target = SnapZone.bottomRightQuarter.targetQuartzFrame(on: screen, gap: gap)
            windowController.snap(window, to: .bottomRightQuarter, targetFrame: target, preDragFrame: currentFrame)

        case .moveNextMonitor:
            moveWindow(window, currentFrame: currentFrame, from: screen, delta: 1, gap: gap)

        case .movePreviousMonitor:
            moveWindow(window, currentFrame: currentFrame, from: screen, delta: -1, gap: gap)
        }
    }

    private func moveWindow(
        _ window: ManagedWindow,
        currentFrame: CGRect,
        from currentScreen: NSScreen,
        delta: Int,
        gap: CGFloat
    ) {
        let screens = NSScreen.screens
        guard screens.count > 1,
              let idx = screens.firstIndex(of: currentScreen) else {
            return
        }

        let targetIndex = (idx + delta + screens.count) % screens.count
        let targetScreen = screens[targetIndex]

        if let record = windowController.snappedRecord(for: window.windowID) {
            let target = record.snappedZone.targetQuartzFrame(on: targetScreen, gap: gap)
            windowController.snap(window, to: record.snappedZone, targetFrame: target, preDragFrame: record.originalFrame)
        } else {
            let srcVisible = ScreenGeometry.quartzVisibleFrame(of: currentScreen)
            let dstVisible = ScreenGeometry.quartzVisibleFrame(of: targetScreen)

            let relX = (currentFrame.minX - srcVisible.minX) / max(srcVisible.width, 1)
            let relY = (currentFrame.minY - srcVisible.minY) / max(srcVisible.height, 1)

            let newWidth = min(currentFrame.width, dstVisible.width)
            let newHeight = min(currentFrame.height, dstVisible.height)
            let newX = dstVisible.minX + relX * max(dstVisible.width - newWidth, 0)
            let newY = dstVisible.minY + relY * max(dstVisible.height - newHeight, 0)

            windowController.setFrame(
                CGRect(x: newX, y: newY, width: newWidth, height: newHeight),
                for: window
            )
        }
    }
}
