import AppKit
import Carbon
import Combine
import ServiceManagement
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // Master switch
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.isEnabled)
            applyEnabledState()
        }
    }

    @Published var replaceMacOSTiling: Bool {
        didSet {
            UserDefaults.standard.set(replaceMacOSTiling, forKey: Keys.replaceMacOSTiling)
            applySystemTilingState()
        }
    }

    // Aero Snap
    @Published var enableAeroSnap: Bool {
        didSet { UserDefaults.standard.set(enableAeroSnap, forKey: Keys.enableAeroSnap) }
    }

    @Published var enableTopMaximize: Bool {
        didSet { UserDefaults.standard.set(enableTopMaximize, forKey: Keys.enableTopMaximize) }
    }

    @Published var enableHalves: Bool {
        didSet { UserDefaults.standard.set(enableHalves, forKey: Keys.enableHalves) }
    }

    @Published var enableCorners: Bool {
        didSet { UserDefaults.standard.set(enableCorners, forKey: Keys.enableCorners) }
    }

    @Published var restoreOnDrag: Bool {
        didSet { UserDefaults.standard.set(restoreOnDrag, forKey: Keys.restoreOnDrag) }
    }

    @Published var windowGap: Double {
        didSet { UserDefaults.standard.set(windowGap, forKey: Keys.windowGap) }
    }

    @Published var edgeMargin: Double {
        didSet { UserDefaults.standard.set(edgeMargin, forKey: Keys.edgeMargin) }
    }

    @Published var previewStyle: PreviewOverlayStyle {
        didSet { UserDefaults.standard.set(previewStyle.rawValue, forKey: Keys.previewStyle) }
    }

    // Windows 10/11 Extras
    @Published var enableKeyboardSnapping: Bool {
        didSet {
            UserDefaults.standard.set(enableKeyboardSnapping, forKey: Keys.enableKeyboardSnapping)
            applyGlobalHotKeys()
        }
    }

    @Published var enableSnapLayoutsHover: Bool {
        didSet { UserDefaults.standard.set(enableSnapLayoutsHover, forKey: Keys.enableSnapLayoutsHover) }
    }

    @Published var enableTrueMaximize: Bool {
        didSet { UserDefaults.standard.set(enableTrueMaximize, forKey: Keys.enableTrueMaximize) }
    }

    @Published var enableWindowSwitcher: Bool {
        didSet { UserDefaults.standard.set(enableWindowSwitcher, forKey: Keys.enableWindowSwitcher) }
    }

    @Published var replaceCmdTab: Bool {
        didSet { UserDefaults.standard.set(replaceCmdTab, forKey: Keys.replaceCmdTab) }
    }

    @Published var enableFinderCutPaste: Bool {
        didSet { UserDefaults.standard.set(enableFinderCutPaste, forKey: Keys.enableFinderCutPaste) }
    }

    @Published var enableMouseScrollFlip: Bool {
        didSet { UserDefaults.standard.set(enableMouseScrollFlip, forKey: Keys.enableMouseScrollFlip) }
    }

    @Published var enableClipboardHistory: Bool {
        didSet {
            UserDefaults.standard.set(enableClipboardHistory, forKey: Keys.enableClipboardHistory)
            applyClipboardState()
            applyGlobalHotKeys()
        }
    }

    @Published var clipboardShortcut: ClipboardShortcutPreset {
        didSet {
            UserDefaults.standard.set(clipboardShortcut.rawValue, forKey: Keys.clipboardShortcut)
            applyGlobalHotKeys()
        }
    }

    @Published var launchAtLogin: Bool = false
    @Published var isAccessibilityGranted: Bool = false
    @Published var isMonitorRunning: Bool = false

    let clipboardManager = ClipboardManager()
    let updateManager = UpdateManager()

    private let windowController = WindowController()
    private let tilingManager = SystemTilingManager()
    private let hotKeyManager = HotKeyManager()
    private var dragMonitor: DragMonitor?
    private var inputInterceptor: InputInterceptor?
    private var permissionTimer: Timer?

    private enum Keys {
        static let isEnabled = "WinSnap.isEnabled"
        static let replaceMacOSTiling = "WinSnap.replaceMacOSTiling"
        static let enableAeroSnap = "WinSnap.enableAeroSnap"
        static let enableTopMaximize = "WinSnap.enableTopMaximize"
        static let enableHalves = "WinSnap.enableHalves"
        static let enableCorners = "WinSnap.enableCorners"
        static let restoreOnDrag = "WinSnap.restoreOnDrag"
        static let windowGap = "WinSnap.windowGap"
        static let edgeMargin = "WinSnap.edgeMargin"
        static let previewStyle = "WinSnap.previewStyle"
        static let enableKeyboardSnapping = "WinSnap.enableKeyboardSnapping"
        static let enableSnapLayoutsHover = "WinSnap.enableSnapLayoutsHover"
        static let enableTrueMaximize = "WinSnap.enableTrueMaximize"
        static let enableWindowSwitcher = "WinSnap.enableWindowSwitcher"
        static let replaceCmdTab = "WinSnap.replaceCmdTab"
        static let enableFinderCutPaste = "WinSnap.enableFinderCutPaste"
        static let enableMouseScrollFlip = "WinSnap.enableMouseScrollFlip"
        static let enableClipboardHistory = "WinSnap.enableClipboardHistory"
        static let clipboardShortcut = "WinSnap.clipboardShortcut"
    }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            Keys.isEnabled: true,
            Keys.replaceMacOSTiling: true,
            Keys.enableAeroSnap: true,
            Keys.enableTopMaximize: true,
            Keys.enableHalves: true,
            Keys.enableCorners: true,
            Keys.restoreOnDrag: true,
            Keys.windowGap: 0.0,
            Keys.edgeMargin: 12.0,
            Keys.previewStyle: PreviewOverlayStyle.windows11Acrylic.rawValue,
            Keys.enableKeyboardSnapping: true,
            Keys.enableSnapLayoutsHover: true,
            Keys.enableTrueMaximize: true,
            Keys.enableWindowSwitcher: true,
            Keys.replaceCmdTab: true,
            Keys.enableFinderCutPaste: true,
            Keys.enableMouseScrollFlip: false,
            Keys.enableClipboardHistory: true,
            Keys.clipboardShortcut: ClipboardShortcutPreset.cmdShiftV.rawValue
        ])

        self.isEnabled = defaults.bool(forKey: Keys.isEnabled)
        self.replaceMacOSTiling = defaults.bool(forKey: Keys.replaceMacOSTiling)
        self.enableAeroSnap = defaults.bool(forKey: Keys.enableAeroSnap)
        self.enableTopMaximize = defaults.bool(forKey: Keys.enableTopMaximize)
        self.enableHalves = defaults.bool(forKey: Keys.enableHalves)
        self.enableCorners = defaults.bool(forKey: Keys.enableCorners)
        self.restoreOnDrag = defaults.bool(forKey: Keys.restoreOnDrag)
        self.windowGap = defaults.double(forKey: Keys.windowGap)
        self.edgeMargin = defaults.double(forKey: Keys.edgeMargin)
        self.previewStyle = PreviewOverlayStyle(rawValue: defaults.string(forKey: Keys.previewStyle) ?? "") ?? .windows11Acrylic
        self.enableKeyboardSnapping = defaults.bool(forKey: Keys.enableKeyboardSnapping)
        self.enableSnapLayoutsHover = defaults.bool(forKey: Keys.enableSnapLayoutsHover)
        self.enableTrueMaximize = defaults.bool(forKey: Keys.enableTrueMaximize)
        self.enableWindowSwitcher = defaults.bool(forKey: Keys.enableWindowSwitcher)
        self.replaceCmdTab = defaults.bool(forKey: Keys.replaceCmdTab)
        self.enableFinderCutPaste = defaults.bool(forKey: Keys.enableFinderCutPaste)
        self.enableMouseScrollFlip = defaults.bool(forKey: Keys.enableMouseScrollFlip)
        self.enableClipboardHistory = defaults.bool(forKey: Keys.enableClipboardHistory)
        self.clipboardShortcut = ClipboardShortcutPreset(rawValue: defaults.string(forKey: Keys.clipboardShortcut) ?? "") ?? .cmdShiftV

        self.launchAtLogin = SMAppService.mainApp.status == .enabled

        self.dragMonitor = DragMonitor(windowController: windowController) { [weak self] in
            guard let self = self else {
                return SnapSettingsSnapshot(
                    isEnabled: false,
                    enableTopMaximize: true,
                    enableHalves: true,
                    enableCorners: true,
                    restoreOnDrag: true,
                    windowGap: 0,
                    edgeMargin: 12,
                    previewStyle: .windows11Acrylic
                )
            }
            return SnapSettingsSnapshot(
                isEnabled: self.isEnabled && self.enableAeroSnap,
                enableTopMaximize: self.enableTopMaximize,
                enableHalves: self.enableHalves,
                enableCorners: self.enableCorners,
                restoreOnDrag: self.restoreOnDrag,
                windowGap: CGFloat(self.windowGap),
                edgeMargin: CGFloat(self.edgeMargin),
                previewStyle: self.previewStyle
            )
        }

        self.inputInterceptor = InputInterceptor(
            windowController: windowController,
            clipboardManager: clipboardManager
        ) { [weak self] in
            guard let self = self else {
                return FeatureSettingsSnapshot(
                    isEnabled: false,
                    enableKeyboardSnapping: false,
                    enableSnapLayoutsHover: false,
                    enableTrueMaximize: false,
                    enableWindowSwitcher: false,
                    replaceCmdTab: false,
                    enableFinderCutPaste: false,
                    enableMouseScrollFlip: false,
                    enableClipboardHistory: false,
                    clipboardShortcut: .cmdShiftV,
                    windowGap: 0
                )
            }
            return FeatureSettingsSnapshot(
                isEnabled: self.isEnabled,
                enableKeyboardSnapping: self.enableKeyboardSnapping,
                enableSnapLayoutsHover: self.enableSnapLayoutsHover,
                enableTrueMaximize: self.enableTrueMaximize,
                enableWindowSwitcher: self.enableWindowSwitcher,
                replaceCmdTab: self.replaceCmdTab,
                enableFinderCutPaste: self.enableFinderCutPaste,
                enableMouseScrollFlip: self.enableMouseScrollFlip,
                enableClipboardHistory: self.enableClipboardHistory,
                clipboardShortcut: self.clipboardShortcut,
                windowGap: CGFloat(self.windowGap)
            )
        }

        refreshAccessibilityStatus(prompt: false)
        applyEnabledState()
        startPermissionPollingIfNeeded()
        observeSystemWake()
        updateManager.startScheduledChecks()
    }

    private func observeSystemWake() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.refreshAccessibilityStatus(prompt: false)
                if self.isEnabled && self.isAccessibilityGranted {
                    self.dragMonitor?.stop()
                    self.inputInterceptor?.stop()
                    self.applyEnabledState()
                }
            }
        }
    }

    func toggleClipboardHistory() {
        inputInterceptor?.toggleClipboardHistory()
    }

    func showSnapLayouts() {
        inputInterceptor?.showSnapLayoutsForFocusedWindow()
    }

    func refreshAccessibilityStatus(prompt: Bool = false) {
        let trusted = WindowController.isAccessibilityTrusted(prompt: prompt)
        isAccessibilityGranted = trusted
        if trusted {
            permissionTimer?.invalidate()
            permissionTimer = nil
            applyEnabledState()
        }
    }

    func requestAccessibilityPermission() {
        refreshAccessibilityStatus(prompt: true)
        if !isAccessibilityGranted {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
            startPermissionPollingIfNeeded()
        }
    }

    func resetAndRequestAccessibilityPermission() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = ["reset", "Accessibility", "com.winsnap.app"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()

        requestAccessibilityPermission()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = SMAppService.mainApp.status == .enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func shutdownAndRestoreMacOS() {
        permissionTimer?.invalidate()
        permissionTimer = nil
        updateManager.stopScheduledChecks()
        hotKeyManager.unregisterAll()
        dragMonitor?.stop()
        inputInterceptor?.stop()
        clipboardManager.stopMonitoring()
        isMonitorRunning = false
        tilingManager.restoreMacOSTiling()
    }

    private func applyEnabledState() {
        applyClipboardState()
        applyGlobalHotKeys()
        if isEnabled {
            applySystemTilingState()
            if isAccessibilityGranted {
                let dragOK = dragMonitor?.start() ?? false
                let inputOK = inputInterceptor?.start() ?? false
                isMonitorRunning = dragOK && inputOK
            } else {
                dragMonitor?.stop()
                inputInterceptor?.stop()
                isMonitorRunning = false
            }
        } else {
            dragMonitor?.stop()
            inputInterceptor?.stop()
            isMonitorRunning = false
            tilingManager.restoreMacOSTiling()
        }
    }

    private func applyGlobalHotKeys() {
        hotKeyManager.unregisterAll()
        guard isEnabled else { return }

        if enableClipboardHistory {
            hotKeyManager.register(
                id: 1,
                keyCode: UInt32(kVK_ANSI_V),
                modifiers: clipboardShortcut.carbonModifiers
            ) { [weak self] in
                self?.toggleClipboardHistory()
            }
        }

        if enableKeyboardSnapping {
            let ctrlOpt = UInt32(controlKey | optionKey)
            let ctrlOptCmd = UInt32(controlKey | optionKey | cmdKey)

            hotKeyManager.register(id: 10, keyCode: UInt32(kVK_LeftArrow), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.snapLeft)
            }
            hotKeyManager.register(id: 11, keyCode: UInt32(kVK_RightArrow), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.snapRight)
            }
            hotKeyManager.register(id: 12, keyCode: UInt32(kVK_UpArrow), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.snapUpMaximize)
            }
            hotKeyManager.register(id: 13, keyCode: UInt32(kVK_DownArrow), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.snapDownRestoreOrMinimize)
            }
            hotKeyManager.register(id: 14, keyCode: UInt32(kVK_ANSI_U), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.topLeftQuarter)
            }
            hotKeyManager.register(id: 15, keyCode: UInt32(kVK_ANSI_I), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.topRightQuarter)
            }
            hotKeyManager.register(id: 16, keyCode: UInt32(kVK_ANSI_J), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.bottomLeftQuarter)
            }
            hotKeyManager.register(id: 17, keyCode: UInt32(kVK_ANSI_K), modifiers: ctrlOpt) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.bottomRightQuarter)
            }
            hotKeyManager.register(id: 18, keyCode: UInt32(kVK_LeftArrow), modifiers: ctrlOptCmd) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.movePreviousMonitor)
            }
            hotKeyManager.register(id: 19, keyCode: UInt32(kVK_RightArrow), modifiers: ctrlOptCmd) { [weak self] in
                self?.inputInterceptor?.performKeyboardSnap(.moveNextMonitor)
            }
            hotKeyManager.register(id: 20, keyCode: UInt32(kVK_ANSI_Z), modifiers: ctrlOpt) { [weak self] in
                self?.showSnapLayouts()
            }
        }
    }

    private func applyClipboardState() {
        if isEnabled && enableClipboardHistory {
            clipboardManager.startMonitoring()
        } else {
            clipboardManager.stopMonitoring()
        }
    }

    private func applySystemTilingState() {
        if isEnabled && replaceMacOSTiling {
            tilingManager.suspendMacOSTiling()
        } else {
            tilingManager.restoreMacOSTiling()
        }
    }

    private func startPermissionPollingIfNeeded() {
        guard !isAccessibilityGranted, permissionTimer == nil else { return }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.refreshAccessibilityStatus(prompt: false)
            }
        }
    }
}
