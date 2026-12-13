import AppKit
import ApplicationServices
import CoreGraphics
import ScreenCaptureKit
import UniformTypeIdentifiers

struct SwitcherWindowItem: Identifiable, Equatable {
    let id: CGWindowID
    let pid: pid_t
    let appName: String
    let windowTitle: String
    let appIcon: NSImage
    let bounds: CGRect
    let isMinimized: Bool

    static func == (lhs: SwitcherWindowItem, rhs: SwitcherWindowItem) -> Bool {
        lhs.id == rhs.id && lhs.windowTitle == rhs.windowTitle && lhs.isMinimized == rhs.isMinimized
    }
}

/// Enumerates individual user windows across all running apps (Windows-style per-window list),
/// including minimized windows, and focuses/raises or closes specific windows via Accessibility.
enum WindowEnumerator {
    static func listOpenWindows() -> [SwitcherWindowItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier

        // 1. On-screen windows in front-to-back z-order
        let onScreenList = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var results: [SwitcherWindowItem] = []
        var seenIDs = Set<CGWindowID>()

        for info in onScreenList {
            if let item = makeItem(from: info, myPID: myPID, isMinimized: false), !seenIDs.contains(item.id) {
                seenIDs.insert(item.id)
                results.append(item)
            }
        }

        // 2. Minimized windows via Accessibility on running regular apps
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != myPID {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var windowsVal: AnyObject?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsVal) == .success,
                  let axWindows = windowsVal as? [AXUIElement] else {
                continue
            }

            for axWin in axWindows {
                var minVal: AnyObject?
                let isMin = (AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minVal) == .success) && ((minVal as? Bool) == true)
                guard isMin,
                      let winID = WindowController.windowID(of: axWin),
                      !seenIDs.contains(winID) else {
                    continue
                }

                var titleVal: AnyObject?
                AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleVal)
                let rawTitle = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let appName = app.localizedName ?? "App"
                let title = rawTitle.isEmpty ? appName : rawTitle
                let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)

                seenIDs.insert(winID)
                results.append(
                    SwitcherWindowItem(
                        id: winID,
                        pid: app.processIdentifier,
                        appName: appName,
                        windowTitle: title,
                        appIcon: icon,
                        bounds: .zero,
                        isMinimized: true
                    )
                )
            }
        }

        return results
    }

    private static func makeItem(from info: [String: Any], myPID: pid_t, isMinimized: Bool) -> SwitcherWindowItem? {
        guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
              pid != myPID,
              let layer = info[kCGWindowLayer as String] as? Int,
              layer == 0,
              let windowID = info[kCGWindowNumber as String] as? CGWindowID else {
            return nil
        }

        let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
        let bounds = CGRect(
            x: boundsDict["X"] ?? 0,
            y: boundsDict["Y"] ?? 0,
            width: boundsDict["Width"] ?? 0,
            height: boundsDict["Height"] ?? 0
        )
        // Skip tiny helper / status windows
        guard bounds.width >= 100, bounds.height >= 60 else { return nil }

        guard let app = NSRunningApplication(processIdentifier: pid),
              app.activationPolicy == .regular else {
            return nil
        }

        let appName = app.localizedName ?? (info[kCGWindowOwnerName as String] as? String) ?? "App"
        let rawTitle = (info[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = rawTitle.isEmpty ? appName : rawTitle
        let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)

        return SwitcherWindowItem(
            id: windowID,
            pid: pid,
            appName: appName,
            windowTitle: title,
            appIcon: icon,
            bounds: bounds,
            isMinimized: isMinimized
        )
    }

    static func hasScreenRecordingPermission() -> Bool {
        CGPreflightScreenCaptureAccess()
    }

    static func requestScreenRecordingPermission() {
        CGRequestScreenCaptureAccess()
    }

    /// Captures live window thumbnails asynchronously using ScreenCaptureKit.
    /// Calls `onThumbnail(windowID, image)` on the MainActor as each window finishes capturing.
    static func captureThumbnails(
        for windowIDs: [CGWindowID],
        onThumbnail: @escaping @MainActor (CGWindowID, NSImage) -> Void
    ) {
        guard !windowIDs.isEmpty, hasScreenRecordingPermission() else { return }
        let targetSet = Set(windowIDs)

        Task.detached(priority: .userInitiated) {
            guard let content = try? await SCShareableContent.excludingDesktopWindows(
                false,
                onScreenWindowsOnly: false
            ) else {
                return
            }

            let matchingWindows = content.windows.filter { targetSet.contains($0.windowID) }

            await withTaskGroup(of: (CGWindowID, NSImage?).self) { group in
                for scWin in matchingWindows {
                    group.addTask {
                        let filter = SCContentFilter(desktopIndependentWindow: scWin)
                        let config = SCStreamConfiguration()
                        let aspect = scWin.frame.height > 0 ? scWin.frame.width / scWin.frame.height : 1.6
                        let targetWidth = 380
                        let targetHeight = max(120, min(320, Int(Double(targetWidth) / max(aspect, 0.5))))
                        config.width = targetWidth
                        config.height = targetHeight
                        config.showsCursor = false
                        config.scalesToFit = true

                        guard let cgImage = try? await SCScreenshotManager.captureImage(
                            contentFilter: filter,
                            configuration: config
                        ) else {
                            return (scWin.windowID, nil)
                        }

                        let nsImage = NSImage(
                            cgImage: cgImage,
                            size: NSSize(width: cgImage.width, height: cgImage.height)
                        )
                        return (scWin.windowID, nsImage)
                    }
                }

                for await (winID, image) in group {
                    if let image = image {
                        await MainActor.run {
                            onThumbnail(winID, image)
                        }
                    }
                }
            }
        }
    }

    static func focusWindow(_ item: SwitcherWindowItem) {
        guard let app = NSRunningApplication(processIdentifier: item.pid) else { return }

        let appElement = AXUIElementCreateApplication(item.pid)
        var windowsValue: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let axWindows = windowsValue as? [AXUIElement] {
            for axWin in axWindows {
                if let winID = WindowController.windowID(of: axWin), winID == item.id {
                    // Unminimize if needed
                    AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                    AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
                    AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
                    break
                }
            }
        }

        app.activate()
    }

    static func closeWindow(_ item: SwitcherWindowItem) {
        let appElement = AXUIElementCreateApplication(item.pid)
        var windowsValue: AnyObject?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
              let axWindows = windowsValue as? [AXUIElement] else {
            return
        }

        for axWin in axWindows {
            if let winID = WindowController.windowID(of: axWin), winID == item.id {
                var closeBtnVal: AnyObject?
                if AXUIElementCopyAttributeValue(axWin, kAXCloseButtonAttribute as CFString, &closeBtnVal) == .success,
                   let closeBtn = closeBtnVal,
                   CFGetTypeID(closeBtn) == AXUIElementGetTypeID() {
                    AXUIElementPerformAction(closeBtn as! AXUIElement, kAXPressAction as CFString)
                }
                break
            }
        }
    }
}
