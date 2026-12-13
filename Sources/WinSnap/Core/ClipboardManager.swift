import AppKit
import CoreGraphics
import Foundation

struct ClipboardItem: Identifiable, Codable, Equatable {
    let id: UUID
    let text: String
    let date: Date
    var isPinned: Bool

    init(id: UUID = UUID(), text: String, date: Date = Date(), isPinned: Bool = false) {
        self.id = id
        self.text = text
        self.date = date
        self.isPinned = isPinned
    }
}

/// Lightweight Windows 10/11-style Clipboard History (`Win+V` / `Option+Shift+V`).
@MainActor
final class ClipboardManager: ObservableObject {
    @Published private(set) var items: [ClipboardItem] = []

    private var timer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private let maxUnpinnedItems = 40
    private let pinnedStorageKey = "WinSnap.PinnedClipboardItems"
    private var isMonitoring = false

    init() {
        loadPinnedItems()
    }

    func startMonitoring() {
        guard !isMonitoring else { return }
        isMonitoring = true
        lastChangeCount = NSPasteboard.general.changeCount
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkPasteboard()
            }
        }
    }

    func stopMonitoring() {
        isMonitoring = false
        timer?.invalidate()
        timer = nil
    }

    func togglePin(_ item: ClipboardItem) {
        guard let idx = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[idx].isPinned.toggle()
        sortAndTrim()
        savePinnedItems()
    }

    func delete(_ item: ClipboardItem) {
        items.removeAll { $0.id == item.id }
        savePinnedItems()
    }

    func clearUnpinned() {
        items.removeAll { !$0.isPinned }
    }

    func copyAndPaste(_ item: ClipboardItem) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(item.text, forType: .string)
        lastChangeCount = pb.changeCount

        // Move to top if unpinned
        if let idx = items.firstIndex(where: { $0.id == item.id }), !items[idx].isPinned {
            let moved = items.remove(at: idx)
            let updated = ClipboardItem(id: moved.id, text: moved.text, date: Date(), isPinned: false)
            items.insert(updated, at: 0)
            sortAndTrim()
        }

        // Synthesize Cmd+V into the newly refocused target app after a brief beat
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Self.sendCommandV()
        }
    }

    private func checkPasteboard() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount

        guard let raw = pb.string(forType: .string) else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Deduplicate existing entry while preserving pin status
        var wasPinned = false
        if let existingIdx = items.firstIndex(where: { $0.text == raw }) {
            wasPinned = items[existingIdx].isPinned
            items.remove(at: existingIdx)
        }

        let newItem = ClipboardItem(text: raw, date: Date(), isPinned: wasPinned)
        items.insert(newItem, at: 0)
        sortAndTrim()
        if wasPinned {
            savePinnedItems()
        }
    }

    private func sortAndTrim() {
        let pinned = items.filter { $0.isPinned }.sorted { $0.date > $1.date }
        let unpinned = Array(items.filter { !$0.isPinned }.sorted { $0.date > $1.date }.prefix(maxUnpinnedItems))
        items = pinned + unpinned
    }

    private func savePinnedItems() {
        let pinned = items.filter { $0.isPinned }
        if let data = try? JSONEncoder().encode(pinned) {
            UserDefaults.standard.set(data, forKey: pinnedStorageKey)
        }
    }

    private func loadPinnedItems() {
        guard let data = UserDefaults.standard.data(forKey: pinnedStorageKey),
              let saved = try? JSONDecoder().decode([ClipboardItem].self, from: data) else {
            return
        }
        items = saved
    }

    private static func sendCommandV() {
        let src = CGEventSource(stateID: .hidSystemState)
        let vKeyCode: CGKeyCode = 9 // kVK_ANSI_V
        guard let keyDown = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: src, virtualKey: vKeyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
