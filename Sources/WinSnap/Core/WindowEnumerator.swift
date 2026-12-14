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

/// Enumerates individual user windows across all running apps and all Spaces
/// (including minimized windows and windows behind fullscreen Spaces),
/// deduplicates Chromium/Brave fullscreen overlay pairs, and focuses/raises via Accessibility.
enum WindowEnumerator {
    static func listOpenWindows() -> [SwitcherWindowItem] {
        let myPID = ProcessInfo.processInfo.processIdentifier

        // 1. Collect real standard/dialog AX windows per running regular app
        //    (filters out hidden macOS/Chromium helper windows & duplicate overlay surfaces).
        struct AXWinMeta {
            let pid: pid_t
            let appName: String
            let title: String
            let icon: NSImage
            let isMinimized: Bool
        }

        var axByWindowID: [CGWindowID: AXWinMeta] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && app.processIdentifier != myPID {
            let appElement = AXUIElementCreateApplication(app.processIdentifier)
            var windowsVal: AnyObject?
            guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsVal) == .success,
                  let axWindows = windowsVal as? [AXUIElement] else {
                continue
            }

            let appName = app.localizedName ?? "App"
            let icon = app.icon ?? NSWorkspace.shared.icon(for: .application)

            for axWin in axWindows {
                guard let winID = WindowController.windowID(of: axWin) else { continue }

                var subroleVal: AnyObject?
                if AXUIElementCopyAttributeValue(axWin, kAXSubroleAttribute as CFString, &subroleVal) == .success,
                   let subrole = subroleVal as? String,
                   subrole != (kAXStandardWindowSubrole as String) && subrole != (kAXDialogSubrole as String) {
                    continue
                }

                var minVal: AnyObject?
                let isMin = (AXUIElementCopyAttributeValue(axWin, kAXMinimizedAttribute as CFString, &minVal) == .success) && ((minVal as? Bool) == true)

                var titleVal: AnyObject?
                AXUIElementCopyAttributeValue(axWin, kAXTitleAttribute as CFString, &titleVal)
                let rawTitle = (titleVal as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = rawTitle.isEmpty ? appName : rawTitle

                axByWindowID[winID] = AXWinMeta(
                    pid: app.processIdentifier,
                    appName: appName,
                    title: title,
                    icon: icon,
                    isMinimized: isMin
                )
            }
        }

        // 2. Get z-order across ALL Spaces (.optionAll) + which windows are currently on-screen
        let onScreenList = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        let onScreenIDs = Set(onScreenList.compactMap { $0[kCGWindowNumber as String] as? CGWindowID })

        let allList = (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []

        var onScreenItems: [SwitcherWindowItem] = []
        var otherSpaceItems: [SwitcherWindowItem] = []
        var minimizedItems: [SwitcherWindowItem] = []
        var seenIDs = Set<CGWindowID>()
        // Deduplicate Chromium/Brave fullscreen video overlay + underlying browser window pairs
        var seenFullscreenTitlePerPID = Set<String>()

        for info in allList {
            guard let pid = info[kCGWindowOwnerPID as String] as? pid_t,
                  pid != myPID,
                  let layer = info[kCGWindowLayer as String] as? Int,
                  layer == 0,
                  let windowID = info[kCGWindowNumber as String] as? CGWindowID,
                  !seenIDs.contains(windowID) else {
                continue
            }

            // Skip completely invisible windows
            if let alpha = info[kCGWindowAlpha as String] as? Double, alpha <= 0.01 {
                continue
            }

            let boundsDict = info[kCGWindowBounds as String] as? [String: CGFloat] ?? [:]
            let bounds = CGRect(
                x: boundsDict["X"] ?? 0,
                y: boundsDict["Y"] ?? 0,
                width: boundsDict["Width"] ?? 0,
                height: boundsDict["Height"] ?? 0
            )

            let meta = axByWindowID[windowID]
            let isMinimized = meta?.isMinimized ?? false

            if !isMinimized && (bounds.width < 100 || bounds.height < 60) {
                continue
            }

            // Note: kAXWindowsAttribute only returns windows on the CURRENT Space,
            // so for windows on OTHER Spaces (when user is in Fullscreen), meta is nil
            // and we fall back to NSRunningApplication + CGWindowList metadata.
            let appName: String
            let appIcon: NSImage
            let fallbackTitle: String

            if let meta = meta {
                appName = meta.appName
                appIcon = meta.icon
                fallbackTitle = meta.title
            } else {
                guard let app = NSRunningApplication(processIdentifier: pid),
                      app.activationPolicy == .regular else {
                    continue
                }
                appName = app.localizedName ?? (info[kCGWindowOwnerName as String] as? String) ?? "App"
                appIcon = app.icon ?? NSWorkspace.shared.icon(for: .application)
                fallbackTitle = appName
            }

            let cgTitle = (info[kCGWindowName as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let finalTitle = cgTitle.isEmpty ? fallbackTitle : cgTitle

            // Skip untitled Chromium/Electron off-screen helper windows when not in AX
            if meta == nil && cgTitle.isEmpty && !onScreenIDs.contains(windowID) {
                continue
            }

            // Deduplicate fullscreen overlay pairs (same pid + same title + same bounds)
            let dedupKey = "\(pid)::\(finalTitle)::\(Int(bounds.width))x\(Int(bounds.height))"
            if !isMinimized && seenFullscreenTitlePerPID.contains(dedupKey) {
                continue
            }
            seenFullscreenTitlePerPID.insert(dedupKey)
            seenIDs.insert(windowID)

            let item = SwitcherWindowItem(
                id: windowID,
                pid: pid,
                appName: appName,
                windowTitle: finalTitle,
                appIcon: appIcon,
                bounds: bounds,
                isMinimized: isMinimized
            )

            if isMinimized {
                minimizedItems.append(item)
            } else if onScreenIDs.contains(windowID) {
                onScreenItems.append(item)
            } else {
                otherSpaceItems.append(item)
            }
        }

        // 3. Catch any remaining minimized AX windows not present in CGWindowList
        for (winID, meta) in axByWindowID where meta.isMinimized && !seenIDs.contains(winID) {
            seenIDs.insert(winID)
            minimizedItems.append(
                SwitcherWindowItem(
                    id: winID,
                    pid: meta.pid,
                    appName: meta.appName,
                    windowTitle: meta.title,
                    appIcon: meta.icon,
                    bounds: .zero,
                    isMinimized: true
                )
            )
        }

        return onScreenItems + otherSpaceItems + minimizedItems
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

        // Activate first so macOS switches Spaces if the target window is on another Space
        app.activate()

        let raiseTarget = {
            let appElement = AXUIElementCreateApplication(item.pid)
            var windowsValue: AnyObject?
            if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
               let axWindows = windowsValue as? [AXUIElement] {
                for axWin in axWindows {
                    if let winID = WindowController.windowID(of: axWin), winID == item.id {
                        AXUIElementSetAttributeValue(axWin, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
                        AXUIElementPerformAction(axWin, kAXRaiseAction as CFString)
                        AXUIElementSetAttributeValue(axWin, kAXMainAttribute as CFString, kCFBooleanTrue)
                        break
                    }
                }
            }
        }

        raiseTarget()
        // Re-raise after Space transition completes so multi-window apps focus the exact chosen window
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            raiseTarget()
        }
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
