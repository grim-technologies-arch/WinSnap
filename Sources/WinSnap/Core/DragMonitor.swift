import AppKit
import CoreGraphics

struct SnapSettingsSnapshot: Sendable {
    let isEnabled: Bool
    let enableTopMaximize: Bool
    let enableHalves: Bool
    let enableCorners: Bool
    let restoreOnDrag: Bool
    let windowGap: CGFloat
    let edgeMargin: CGFloat
    let previewStyle: PreviewOverlayStyle
}

/// Monitors global mouse events via CGEventTap (listen-only) to provide Windows 10/11 Aero Snap.
@MainActor
final class DragMonitor {
    private let windowController: WindowController
    private let overlay = SnapPreviewOverlay()

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var settingsProvider: () -> SnapSettingsSnapshot

    // Active drag tracking state
    private var trackedWindow: ManagedWindow?
    private var initialWindowFrame: CGRect?
    private var mouseDownPoint: CGPoint?
    private var isDraggingWindow = false
    private var didRestoreDuringThisDrag = false
    private var activeSnapZone: SnapZone?
    private var activeTargetFrame: CGRect?
    private var lastCheckTime: TimeInterval = 0

    var isRunning: Bool {
        eventTap != nil
    }

    init(windowController: WindowController, settingsProvider: @escaping () -> SnapSettingsSnapshot) {
        self.windowController = windowController
        self.settingsProvider = settingsProvider
    }

    func start() -> Bool {
        guard eventTap == nil else { return true }
        guard WindowController.isAccessibilityTrusted(prompt: false) else { return false }

        let mask =
            (1 << CGEventType.leftMouseDown.rawValue) |
            (1 << CGEventType.leftMouseDragged.rawValue) |
            (1 << CGEventType.leftMouseUp.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon = refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let monitor = Unmanaged<DragMonitor>.fromOpaque(refcon).takeUnretainedValue()
                let location = event.location
                let eventType = type

                if eventType == .tapDisabledByTimeout || eventType == .tapDisabledByUserInput {
                    Task { @MainActor in
                        monitor.reenableTapIfNeeded()
                    }
                    return Unmanaged.passUnretained(event)
                }

                // Dispatch to MainActor for safe AppKit + state updates
                Task { @MainActor in
                    monitor.handleEvent(type: eventType, location: location)
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: userInfo
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    func stop() {
        resetDragState()
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func reenableTapIfNeeded() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: true)
        }
    }

    private func handleEvent(type: CGEventType, location: CGPoint) {
        let settings = settingsProvider()
        guard settings.isEnabled else {
            resetDragState()
            return
        }

        switch type {
        case .leftMouseDown:
            handleMouseDown(at: location)
        case .leftMouseDragged:
            handleMouseDragged(at: location, settings: settings)
        case .leftMouseUp:
            handleMouseUp(at: location)
        default:
            break
        }
    }

    private func handleMouseDown(at quartzPoint: CGPoint) {
        resetDragState()
        mouseDownPoint = quartzPoint

        guard let window = windowController.windowUnderCursor(at: quartzPoint),
              windowController.isResizable(window),
              let frame = windowController.frame(of: window) else {
            return
        }

        trackedWindow = window
        initialWindowFrame = frame
    }

    private func handleMouseDragged(at quartzPoint: CGPoint, settings: SnapSettingsSnapshot) {
        guard let window = trackedWindow,
              let startFrame = initialWindowFrame,
              let downPoint = mouseDownPoint else {
            return
        }

        // Throttle AX queries slightly during rapid mouse movement (~60-90Hz)
        let now = ProcessInfo.processInfo.systemUptime
        if !isDraggingWindow && (now - lastCheckTime) < 0.016 {
            return
        }
        lastCheckTime = now

        // Confirm this is a genuine window move (origin changed, size did NOT change)
        if !isDraggingWindow {
            let dragDist = hypot(quartzPoint.x - downPoint.x, quartzPoint.y - downPoint.y)
            guard dragDist >= 6 else { return }

            guard let currentFrame = windowController.frame(of: window) else { return }

            let originMoved =
                abs(currentFrame.origin.x - startFrame.origin.x) > 1.5 ||
                abs(currentFrame.origin.y - startFrame.origin.y) > 1.5
            let sizeChanged =
                abs(currentFrame.width - startFrame.width) > 1.5 ||
                abs(currentFrame.height - startFrame.height) > 1.5

            if sizeChanged {
                // User is resizing a window edge, not moving the window -> abort snap tracking
                resetDragState()
                return
            }

            guard originMoved else { return }
            isDraggingWindow = true

            // Windows 10/11 Restore-on-Drag: if dragging a previously snapped window, restore its original size
            if settings.restoreOnDrag && !didRestoreDuringThisDrag {
                if windowController.restoreOnDrag(window, cursorQuartzPoint: quartzPoint, initialFrame: startFrame) {
                    didRestoreDuringThisDrag = true
                }
            }
        }

        // Detect SnapZone under cursor on the active display
        guard let screen = ScreenGeometry.screen(containingQuartzPoint: quartzPoint) else {
            activeSnapZone = nil
            activeTargetFrame = nil
            overlay.hide()
            return
        }

        if let zone = SnapZone.detect(
            at: quartzPoint,
            on: screen,
            edgeMargin: settings.edgeMargin,
            enableTopMaximize: settings.enableTopMaximize,
            enableHalves: settings.enableHalves,
            enableCorners: settings.enableCorners
        ) {
            let target = zone.targetQuartzFrame(on: screen, gap: settings.windowGap)
            activeSnapZone = zone
            activeTargetFrame = target
            overlay.show(quartzRect: target, fromCursor: quartzPoint, style: settings.previewStyle)
        } else {
            activeSnapZone = nil
            activeTargetFrame = nil
            overlay.hide()
        }
    }

    private func handleMouseUp(at quartzPoint: CGPoint) {
        defer {
            resetDragState()
        }

        guard isDraggingWindow,
              let window = trackedWindow,
              let zone = activeSnapZone,
              let target = activeTargetFrame else {
            return
        }

        // Perform the snap just after the target app finishes handling leftMouseUp
        let preDrag = initialWindowFrame
        let controller = windowController
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            controller.snap(
                window,
                to: zone,
                targetFrame: target,
                preDragFrame: preDrag
            )
        }
    }

    private func resetDragState() {
        trackedWindow = nil
        initialWindowFrame = nil
        mouseDownPoint = nil
        isDraggingWindow = false
        didRestoreDuringThisDrag = false
        activeSnapZone = nil
        activeTargetFrame = nil
        overlay.hide()
    }
}
