import AppKit
import CoreGraphics

/// Converts accurately between macOS AppKit coordinates (bottom-left origin)
/// and Quartz / Accessibility coordinates (top-left origin of primary display).
enum ScreenGeometry {
    /// Height of the primary display (screen at index 0), used as the reference axis for Y-flipping.
    static var primaryScreenHeight: CGFloat {
        NSScreen.screens.first?.frame.height ?? 0
    }

    /// Converts an AppKit NSRect (bottom-left origin) to a Quartz / AX CGRect (top-left origin).
    static func appKitToQuartz(_ rect: NSRect) -> CGRect {
        let primaryHeight = primaryScreenHeight
        let y = primaryHeight - rect.origin.y - rect.size.height
        return CGRect(x: rect.origin.x, y: y, width: rect.size.width, height: rect.size.height)
    }

    /// Converts a Quartz / AX CGRect (top-left origin) to an AppKit NSRect (bottom-left origin).
    static func quartzToAppKit(_ rect: CGRect) -> NSRect {
        let primaryHeight = primaryScreenHeight
        let y = primaryHeight - rect.origin.y - rect.size.height
        return NSRect(x: rect.origin.x, y: y, width: rect.size.width, height: rect.size.height)
    }

    /// Converts a Quartz / AX CGPoint (top-left origin) to an AppKit NSPoint (bottom-left origin).
    static func quartzToAppKit(_ point: CGPoint) -> NSPoint {
        NSPoint(x: point.x, y: primaryScreenHeight - point.y)
    }

    /// Returns the NSScreen containing the given Quartz/AX point (e.g. from CGEvent.location).
    static func screen(containingQuartzPoint point: CGPoint) -> NSScreen? {
        let nsPoint = quartzToAppKit(point)
        if let exact = NSScreen.screens.first(where: { $0.frame.contains(nsPoint) }) {
            return exact
        }
        // Handle exact right/bottom edge boundary clamping
        return NSScreen.screens.min { a, b in
            distance(from: nsPoint, to: a.frame) < distance(from: nsPoint, to: b.frame)
        }
    }

    /// Returns the screen's full frame in Quartz/AX coordinates.
    static func quartzFrame(of screen: NSScreen) -> CGRect {
        appKitToQuartz(screen.frame)
    }

    /// Returns the screen's visible frame (excluding Menu Bar and Dock) in Quartz/AX coordinates.
    static func quartzVisibleFrame(of screen: NSScreen) -> CGRect {
        appKitToQuartz(screen.visibleFrame)
    }

    private static func distance(from point: NSPoint, to rect: NSRect) -> CGFloat {
        let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return hypot(dx, dy)
    }
}
