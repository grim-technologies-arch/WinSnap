import AppKit
import ApplicationServices
import CoreGraphics

// Private SPI used by macOS window managers (Rectangle, AltTab, Amethyst) to reliably get CGWindowID from AXUIElement.
@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ element: AXUIElement, _ windowID: UnsafeMutablePointer<CGWindowID>) -> AXError

struct ManagedWindow {
    let element: AXUIElement
    let pid: pid_t
    let windowID: CGWindowID
}

struct SnappedWindowRecord {
    let originalFrame: CGRect
    let snappedZone: SnapZone
    let snappedFrame: CGRect
}

/// Manages macOS windows via the Accessibility (AXUIElement) API.
final class WindowController {
    private var snappedRecords: [CGWindowID: SnappedWindowRecord] = [:]

    /// Returns the CGWindowID for an AXUIElement window if available.
    static func windowID(of element: AXUIElement) -> CGWindowID? {
        var winID: CGWindowID = 0
        let err = _AXUIElementGetWindow(element, &winID)
        if err == .success && winID != 0 {
            return winID
        }
        return nil
    }

    /// Returns the focused standard window of the frontmost application.
    func focusedWindow() -> ManagedWindow? {
        guard let frontApp = NSWorkspace.shared.frontmostApplication,
              frontApp.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return nil
        }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedValue: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue) == .success,
              let focusedObj = focusedValue,
              CFGetTypeID(focusedObj) == AXUIElementGetTypeID() else {
            return nil
        }
        return makeManagedWindow(from: focusedObj as! AXUIElement, pid: frontApp.processIdentifier)
    }

    /// Checks whether the given Quartz point is over a window's green zoom/fullscreen button.
    func greenZoomButtonHit(at quartzPoint: CGPoint) -> (window: ManagedWindow, buttonFrame: CGRect)? {
        let systemWide = AXUIElementCreateSystemWide()
        var hitElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(
            systemWide,
            Float(quartzPoint.x),
            Float(quartzPoint.y),
            &hitElement
        ) == .success, let element = hitElement else {
            return nil
        }

        guard role(of: element) == (kAXButtonRole as String),
              let sub = subrole(of: element),
              sub == (kAXFullScreenButtonSubrole as String) || sub == (kAXZoomButtonSubrole as String) else {
            return nil
        }

        guard let window = resolveWindow(from: element),
              let pos = position(of: element),
              let sz = size(of: element) else {
            return nil
        }

        return (window, CGRect(origin: pos, size: sz))
    }

    /// Returns whether the currently focused UI element in the frontmost app is an editable text field.
    func isEditingTextInFrontmostApp() -> Bool {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return false }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedVal: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focusedVal) == .success,
              let focusedObj = focusedVal,
              CFGetTypeID(focusedObj) == AXUIElementGetTypeID() else {
            return false
        }
        let el = focusedObj as! AXUIElement
        let r = role(of: el) ?? ""
        return r == (kAXTextFieldRole as String) ||
               r == (kAXTextAreaRole as String) ||
               r == (kAXComboBoxRole as String) ||
               r == "AXSearchField"
    }

    func minimize(_ window: ManagedWindow) {
        AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
    }

    /// Restores a previously snapped window to its exact pre-snap frame.
    @discardableResult
    func restoreSnapped(_ window: ManagedWindow) -> Bool {
        guard let record = snappedRecords.removeValue(forKey: window.windowID) else {
            return false
        }
        setFrame(record.originalFrame, for: window)
        return true
    }

    /// Toggles Windows-style True Maximize (fills visible desktop without entering macOS Full Screen Space).
    func toggleTrueMaximize(_ window: ManagedWindow, gap: CGFloat) {
        guard let currentFrame = frame(of: window) else { return }
        let center = CGPoint(x: currentFrame.midX, y: currentFrame.midY)
        guard let screen = ScreenGeometry.screen(containingQuartzPoint: center) ?? NSScreen.main else { return }

        if let record = snappedRecords[window.windowID], record.snappedZone == .maximize {
            restoreSnapped(window)
        } else {
            let target = SnapZone.maximize.targetQuartzFrame(on: screen, gap: gap)
            snap(window, to: .maximize, targetFrame: target, preDragFrame: currentFrame)
        }
    }

    /// Snaps a window to an arbitrary custom rect (used by Windows 11 Snap Layouts like 70/30 or thirds).
    func snapToCustomRect(_ window: ManagedWindow, targetFrame: CGRect) {
        let current = frame(of: window)
        snap(window, to: .maximize, targetFrame: targetFrame, preDragFrame: current)
    }

    /// Returns whether Accessibility permission is currently granted.
    static func isAccessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Finds the resizable standard window currently under the cursor (or focused window of frontmost app).
    func windowUnderCursor(at quartzPoint: CGPoint) -> ManagedWindow? {
        // 1. Try system-wide element hit test at the cursor point
        let systemWide = AXUIElementCreateSystemWide()
        var hitElement: AXUIElement?
        let hitResult = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(quartzPoint.x),
            Float(quartzPoint.y),
            &hitElement
        )

        if hitResult == .success, let element = hitElement {
            if let window = resolveWindow(from: element) {
                return window
            }
        }

        // 2. Fallback: frontmost application's focused window
        guard let frontApp = NSWorkspace.shared.frontmostApplication else { return nil }
        let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)
        var focusedValue: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue) == .success,
           let focusedObj = focusedValue,
           CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
            let winElement = focusedObj as! AXUIElement
            return makeManagedWindow(from: winElement, pid: frontApp.processIdentifier)
        }

        return nil
    }

    private func resolveWindow(from element: AXUIElement) -> ManagedWindow? {
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)

        // Ignore our own app (overlay / settings)
        if pid == ProcessInfo.processInfo.processIdentifier {
            return nil
        }

        // Check if element itself is a window
        if role(of: element) == (kAXWindowRole as String) {
            return makeManagedWindow(from: element, pid: pid)
        }

        // Walk up kAXWindowAttribute
        var windowValue: AnyObject?
        if AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString, &windowValue) == .success,
           let windowObj = windowValue,
           CFGetTypeID(windowObj) == AXUIElementGetTypeID() {
            let winElement = windowObj as! AXUIElement
            return makeManagedWindow(from: winElement, pid: pid)
        }

        return nil
    }

    private func makeManagedWindow(from element: AXUIElement, pid: pid_t) -> ManagedWindow? {
        if pid == ProcessInfo.processInfo.processIdentifier {
            return nil
        }

        // Only manage standard windows (skip sheets, menus, popovers, Desktop)
        if let subrole = subrole(of: element),
           subrole != (kAXStandardWindowSubrole as String) && subrole != (kAXDialogSubrole as String) {
            return nil
        }

        var winID: CGWindowID = 0
        let err = _AXUIElementGetWindow(element, &winID)
        if err != .success || winID == 0 {
            // Fallback hash if private API doesn't return an ID
            winID = CGWindowID(bitPattern: Int32(truncatingIfNeeded: CFHash(element)))
        }

        return ManagedWindow(element: element, pid: pid, windowID: winID)
    }

    func frame(of window: ManagedWindow) -> CGRect? {
        guard let pos = position(of: window.element),
              let sz = size(of: window.element) else {
            return nil
        }
        return CGRect(origin: pos, size: sz)
    }

    func position(of element: AXUIElement) -> CGPoint? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }
        var point = CGPoint.zero
        AXValueGetValue(axValue as! AXValue, .cgPoint, &point)
        return point
    }

    func size(of element: AXUIElement) -> CGSize? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &value) == .success,
              let axValue = value,
              CFGetTypeID(axValue) == AXValueGetTypeID() else {
            return nil
        }
        var size = CGSize.zero
        AXValueGetValue(axValue as! AXValue, .cgSize, &size)
        return size
    }

    func isResizable(_ window: ManagedWindow) -> Bool {
        var settable = DarwinBoolean(false)
        let err = AXUIElementIsAttributeSettable(window.element, kAXSizeAttribute as CFString, &settable)
        return err == .success && settable.boolValue
    }

    func setFrame(_ rect: CGRect, for window: ManagedWindow) {
        let appElement = AXUIElementCreateApplication(window.pid)

        // Workaround for Chromium / Electron apps: temporarily disable AXEnhancedUserInterface
        // so resize + move happens instantaneously without lag or wrong bounds.
        let enhancedUIAttr = "AXEnhancedUserInterface" as CFString
        var wasEnhanced = false
        var enhancedVal: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, enhancedUIAttr, &enhancedVal) == .success,
           let boolVal = enhancedVal as? Bool, boolVal {
            wasEnhanced = true
            AXUIElementSetAttributeValue(appElement, enhancedUIAttr, kCFBooleanFalse)
        }

        defer {
            if wasEnhanced {
                AXUIElementSetAttributeValue(appElement, enhancedUIAttr, kCFBooleanTrue)
            }
        }

        // Standard macOS AX resize sequence: size -> position -> size
        // Ensures cross-monitor moves and size constraints are handled cleanly.
        setSize(rect.size, on: window.element)
        setPosition(rect.origin, on: window.element)
        setSize(rect.size, on: window.element)
    }

    private func setPosition(_ point: CGPoint, on element: AXUIElement) {
        var pt = point
        if let val = AXValueCreate(.cgPoint, &pt) {
            AXUIElementSetAttributeValue(element, kAXPositionAttribute as CFString, val)
        }
    }

    private func setSize(_ size: CGSize, on element: AXUIElement) {
        var sz = size
        if let val = AXValueCreate(.cgSize, &sz) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, val)
        }
    }

    // MARK: - Snap & Restore State Tracking

    func snap(_ window: ManagedWindow, to zone: SnapZone, targetFrame: CGRect, preDragFrame: CGRect?) {
        // Preserve the true original (unsnapped) frame if the window is being re-snapped from another zone
        let originalFrame: CGRect
        if let existing = snappedRecords[window.windowID] {
            originalFrame = existing.originalFrame
        } else if let preDrag = preDragFrame {
            originalFrame = preDrag
        } else if let current = frame(of: window) {
            originalFrame = current
        } else {
            originalFrame = targetFrame
        }

        setFrame(targetFrame, for: window)

        snappedRecords[window.windowID] = SnappedWindowRecord(
            originalFrame: originalFrame,
            snappedZone: zone,
            snappedFrame: targetFrame
        )
    }

    func snappedRecord(for windowID: CGWindowID) -> SnappedWindowRecord? {
        snappedRecords[windowID]
    }

    /// Restores a previously snapped window to its original size, anchored proportionally under the cursor
    /// (just like Windows 10/11 Aero Snap when dragging a maximized or snapped window away).
    func restoreOnDrag(_ window: ManagedWindow, cursorQuartzPoint: CGPoint, initialFrame: CGRect) -> Bool {
        guard let record = snappedRecords[window.windowID] else {
            return false
        }

        // Only restore if the window's current size is still close to its snapped size
        let sizeMatches =
            abs(initialFrame.width - record.snappedFrame.width) < 24 &&
            abs(initialFrame.height - record.snappedFrame.height) < 24

        snappedRecords.removeValue(forKey: window.windowID)

        guard sizeMatches else {
            return false
        }

        let restoredSize = record.originalFrame.size

        // Compute horizontal ratio of cursor along the snapped titlebar so the restored window
        // stays naturally glued under the user's pointer.
        let ratioX: CGFloat
        if initialFrame.width > 0 {
            ratioX = min(max((cursorQuartzPoint.x - initialFrame.minX) / initialFrame.width, 0.15), 0.85)
        } else {
            ratioX = 0.5
        }

        let offsetY = min(max(cursorQuartzPoint.y - initialFrame.minY, 8), 32)
        let newOrigin = CGPoint(
            x: cursorQuartzPoint.x - restoredSize.width * ratioX,
            y: cursorQuartzPoint.y - offsetY
        )

        setFrame(CGRect(origin: newOrigin, size: restoredSize), for: window)
        return true
    }

    func clearSnappedRecord(for windowID: CGWindowID) {
        snappedRecords.removeValue(forKey: windowID)
    }

    private func role(of element: AXUIElement) -> String? {
        var val: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &val) == .success else {
            return nil
        }
        return val as? String
    }

    private func subrole(of element: AXUIElement) -> String? {
        var val: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXSubroleAttribute as CFString, &val) == .success else {
            return nil
        }
        return val as? String
    }
}
