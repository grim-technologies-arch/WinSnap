import AppKit
import Carbon
import CoreGraphics

enum ClipboardShortcutPreset: String, CaseIterable, Identifiable, Sendable {
    case cmdShiftV = "cmdShiftV"
    case optionV = "optionV"
    case optionShiftV = "optionShiftV"
    case ctrlShiftV = "ctrlShiftV"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .cmdShiftV: return "⌘ ⇧ V (Cmd + Shift + V)"
        case .optionV: return "⌥ V (Option + V — 2-key like Win+V)"
        case .optionShiftV: return "⌥ ⇧ V (Option + Shift + V)"
        case .ctrlShiftV: return "⌃ ⇧ V (Ctrl + Shift + V)"
        }
    }

    var shortLabel: String {
        switch self {
        case .cmdShiftV: return "⌘⇧V"
        case .optionV: return "⌥V"
        case .optionShiftV: return "⌥⇧V"
        case .ctrlShiftV: return "⌃⇧V"
        }
    }

    var carbonModifiers: UInt32 {
        switch self {
        case .cmdShiftV: return UInt32(cmdKey | shiftKey)
        case .optionV: return UInt32(optionKey)
        case .optionShiftV: return UInt32(optionKey | shiftKey)
        case .ctrlShiftV: return UInt32(controlKey | shiftKey)
        }
    }
}

struct FeatureSettingsSnapshot: Sendable {
    let isEnabled: Bool
    let enableKeyboardSnapping: Bool
    let enableSnapLayoutsHover: Bool
    let enableTrueMaximize: Bool
    let enableWindowSwitcher: Bool
    let replaceCmdTab: Bool
    let enableFinderCutPaste: Bool
    let enableMouseScrollFlip: Bool
    let enableClipboardHistory: Bool
    let clipboardShortcut: ClipboardShortcutPreset
    let windowGap: CGFloat
}

/// Unified CGEventTap interceptor powering Windows-style keyboard snapping, per-window Alt+Tab,
/// Windows 11 Snap Layouts hover, True Maximize, Finder Cut & Paste, Clipboard History,
/// and independent external mouse wheel scroll direction.
@MainActor
final class InputInterceptor {
    private let windowController: WindowController
    private let keyboardSnapper: KeyboardSnapper
    private let snapLayouts: SnapLayoutsController
    private let windowSwitcher: WindowSwitcherController
    private let clipboardHistory: ClipboardHistoryController
    private let settingsProvider: () -> FeatureSettingsSnapshot

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Active switcher modifier (.maskAlternate or .maskCommand)
    private var activeSwitcherModifier: CGEventFlags?

    // Finder Cut & Paste state
    private var finderCutPending = false
    private var finderCutPasteboardCount = -1

    // Green button hover state for Windows 11 Snap Layouts
    private var lastHoverCheckTime: TimeInterval = 0
    private var hoverTimer: Timer?
    private var pendingHoverWindowID: CGWindowID?

    var isRunning: Bool {
        eventTap != nil
    }

    init(
        windowController: WindowController,
        clipboardManager: ClipboardManager,
        settingsProvider: @escaping () -> FeatureSettingsSnapshot
    ) {
        self.windowController = windowController
        self.keyboardSnapper = KeyboardSnapper(windowController: windowController)
        self.snapLayouts = SnapLayoutsController(windowController: windowController) {
            settingsProvider().windowGap
        }
        self.windowSwitcher = WindowSwitcherController()
        self.clipboardHistory = ClipboardHistoryController(manager: clipboardManager)
        self.settingsProvider = settingsProvider
    }

    func performKeyboardSnap(_ action: KeyboardSnapAction) {
        keyboardSnapper.perform(action, gap: settingsProvider().windowGap)
    }

    func toggleClipboardHistory() {
        clipboardHistory.toggle()
    }

    func showSnapLayoutsForFocusedWindow() {
        guard let win = windowController.focusedWindow() else { return }
        snapLayouts.show(for: win, nearButtonQuartzRect: nil)
    }

    func start() -> Bool {
        guard eventTap == nil else { return true }
        guard WindowController.isAccessibilityTrusted(prompt: false) else { return false }

        let mask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue) |
            (1 << CGEventType.scrollWheel.rawValue) |
            (1 << CGEventType.mouseMoved.rawValue) |
            (1 << CGEventType.leftMouseDown.rawValue)

        let userInfo = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, type, event, refcon in
                guard let refcon = refcon else {
                    return Unmanaged.passUnretained(event)
                }
                let interceptor = Unmanaged<InputInterceptor>.fromOpaque(refcon).takeUnretainedValue()
                return MainActor.assumeIsolated {
                    interceptor.handleCGEvent(type: type, event: event)
                }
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
        hoverTimer?.invalidate()
        hoverTimer = nil
        pendingHoverWindowID = nil
        finderCutPending = false
        snapLayouts.hide()
        windowSwitcher.cancel()
        clipboardHistory.hide()

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            return Unmanaged.passUnretained(event)
        }

        let settings = settingsProvider()
        guard settings.isEnabled else {
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .scrollWheel:
            return handleScrollWheel(event, settings: settings)
        case .mouseMoved:
            handleMouseMoved(event, settings: settings)
            return Unmanaged.passUnretained(event)
        case .leftMouseDown:
            return handleLeftMouseDown(event, settings: settings)
        case .keyDown:
            return handleKeyDown(event, settings: settings)
        case .flagsChanged:
            handleFlagsChanged(event)
            return Unmanaged.passUnretained(event)
        default:
            return Unmanaged.passUnretained(event)
        }
    }

    // MARK: - 1. Independent External Mouse Scroll Direction

    private func handleScrollWheel(_ event: CGEvent, settings: FeatureSettingsSnapshot) -> Unmanaged<CGEvent>? {
        guard settings.enableMouseScrollFlip else {
            return Unmanaged.passUnretained(event)
        }

        // 0 = discrete mouse scroll wheel; 1 = continuous trackpad / Magic Mouse
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
        guard isContinuous == 0 else {
            return Unmanaged.passUnretained(event)
        }

        let deltaY = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        let pointDeltaY = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
        let fixedDeltaY = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)

        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: -deltaY)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -pointDeltaY)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedDeltaY)

        return Unmanaged.passUnretained(event)
    }

    // MARK: - 2. Windows 11 Snap Layouts on Green Button Hover

    private func handleMouseMoved(_ event: CGEvent, settings: FeatureSettingsSnapshot) {
        let loc = event.location

        if snapLayouts.isVisible {
            snapLayouts.handleMouseMoved(to: loc)
            return
        }

        guard settings.enableSnapLayoutsHover else { return }

        let now = ProcessInfo.processInfo.systemUptime
        guard (now - lastHoverCheckTime) >= 0.08 else { return }
        lastHoverCheckTime = now

        if let hit = windowController.greenZoomButtonHit(at: loc) {
            if pendingHoverWindowID != hit.window.windowID {
                hoverTimer?.invalidate()
                pendingHoverWindowID = hit.window.windowID
                let capturedWindow = hit.window
                let capturedRect = hit.buttonFrame
                hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.35, repeats: false) { [weak self] _ in
                    Task { @MainActor in
                        guard let self = self else { return }
                        self.pendingHoverWindowID = nil
                        self.snapLayouts.show(for: capturedWindow, nearButtonQuartzRect: capturedRect)
                    }
                }
            }
        } else {
            if pendingHoverWindowID != nil {
                hoverTimer?.invalidate()
                hoverTimer = nil
                pendingHoverWindowID = nil
            }
        }
    }

    // MARK: - 3. Windows-Style True Maximize on Green Zoom Button Click

    private func handleLeftMouseDown(_ event: CGEvent, settings: FeatureSettingsSnapshot) -> Unmanaged<CGEvent>? {
        hoverTimer?.invalidate()
        hoverTimer = nil
        pendingHoverWindowID = nil

        guard settings.enableTrueMaximize else {
            return Unmanaged.passUnretained(event)
        }

        // Let Option+Click pass through to macOS normally
        let flags = event.flags
        if flags.contains(.maskAlternate) || flags.contains(.maskCommand) || flags.contains(.maskControl) {
            return Unmanaged.passUnretained(event)
        }

        let loc = event.location
        if let hit = windowController.greenZoomButtonHit(at: loc) {
            snapLayouts.hide()
            windowController.toggleTrueMaximize(hit.window, gap: settings.windowGap)
            return nil // Swallow click so macOS doesn't enter Full Screen Space
        }

        return Unmanaged.passUnretained(event)
    }

    // MARK: - 4. Keyboard Shortcuts (Alt+Tab, Win+Arrows, Clipboard History, Finder Cut & Paste)

    private func handleKeyDown(_ event: CGEvent, settings: FeatureSettingsSnapshot) -> Unmanaged<CGEvent>? {
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let flags = event.flags

        let hasCmd = flags.contains(.maskCommand)
        let hasOpt = flags.contains(.maskAlternate)
        let hasCtrl = flags.contains(.maskControl)
        let hasShift = flags.contains(.maskShift)

        // A. Active Window Switcher keys (Esc, W, Arrows)
        if windowSwitcher.isVisible {
            switch keyCode {
            case 53: // Escape
                windowSwitcher.cancel()
                return nil
            case 13: // W -> close selected window
                windowSwitcher.closeSelectedWindow()
                return nil
            case 123: // Left arrow
                windowSwitcher.moveSelection(delta: -1)
                return nil
            case 124: // Right arrow
                windowSwitcher.moveSelection(delta: 1)
                return nil
            case 48: // Tab
                windowSwitcher.cycle(backward: hasShift)
                return nil
            default:
                break
            }
        }

        // B. Per-window Alt+Tab (Option + Tab, and optionally Command + Tab to replace macOS switcher)
        if settings.enableWindowSwitcher && keyCode == 48 {
            if hasOpt && !hasCmd && !hasCtrl {
                activeSwitcherModifier = .maskAlternate
                windowSwitcher.cycle(backward: hasShift)
                return nil
            }
            if settings.replaceCmdTab && hasCmd && !hasOpt && !hasCtrl {
                activeSwitcherModifier = .maskCommand
                windowSwitcher.cycle(backward: hasShift)
                return nil
            }
        }

        // C. Finder Cut & Paste (Cmd+X -> Cmd+V moves files just like Windows Explorer)
        if settings.enableFinderCutPaste && hasCmd && !hasOpt && !hasCtrl && !hasShift {
            if let frontID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
               frontID == "com.apple.finder" {
                if keyCode == 7 { // Cmd+X
                    if !windowController.isEditingTextInFrontmostApp() {
                        // Transform Cmd+X into Cmd+C and arm pending move
                        event.setIntegerValueField(.keyboardEventKeycode, value: 8) // C
                        finderCutPending = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                            self?.finderCutPasteboardCount = NSPasteboard.general.changeCount
                        }
                        return Unmanaged.passUnretained(event)
                    }
                } else if keyCode == 8 { // Cmd+C clears any pending cut
                    finderCutPending = false
                } else if keyCode == 9 { // Cmd+V
                    if finderCutPending && !windowController.isEditingTextInFrontmostApp() {
                        let currentCount = NSPasteboard.general.changeCount
                        if finderCutPasteboardCount == -1 || currentCount == finderCutPasteboardCount {
                            // Transform Cmd+V into Cmd+Option+V ("Move Item Here")
                            var newFlags = event.flags
                            newFlags.insert(.maskAlternate)
                            event.flags = newFlags
                        }
                        finderCutPending = false
                        return Unmanaged.passUnretained(event)
                    }
                }
            }
        }

        return Unmanaged.passUnretained(event)
    }

    private func handleFlagsChanged(_ event: CGEvent) {
        guard windowSwitcher.isVisible else {
            activeSwitcherModifier = nil
            return
        }
        if let mod = activeSwitcherModifier {
            if !event.flags.contains(mod) {
                activeSwitcherModifier = nil
                windowSwitcher.commitSelection()
            }
        } else if !event.flags.contains(.maskAlternate) && !event.flags.contains(.maskCommand) {
            windowSwitcher.commitSelection()
        }
    }
}
