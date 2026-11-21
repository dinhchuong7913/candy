// InputController.swift — bắt phím toàn hệ thống bằng CGEventTap, đưa qua Engine,
// rồi gửi lại ký tự tiếng Việt (xoá lùi + chuỗi Unicode) cho ứng dụng đang gõ.
import Cocoa
import Carbon
import Combine
import VNEngine

extension Hotkey {
    var flags: CGEventFlags {
        var f: CGEventFlags = []
        if control { f.insert(.maskControl) }
        if shift { f.insert(.maskShift) }
        if option { f.insert(.maskAlternate) }
        if command { f.insert(.maskCommand) }
        return f
    }
}

/// Hàm C callback của event tap — không được capture gì, nên đi qua singleton.
private func tapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    return InputController.shared.handle(proxy: proxy, type: type, event: event)
}

final class InputController {
    static let shared = InputController()

    let engine = Engine()
    /// Theo dõi trang web của tab đang mở trên trình duyệt.
    let sites = SiteTracker()
    private let store = SettingsStore.shared
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let eventSource = CGEventSource(stateID: .privateState)
    private var cancellables = Set<AnyCancellable>()

    private(set) var frontBundleID = ""
    private var pendingMods: CGEventFlags = []
    private var keySinceModifier = false

    /// Đánh dấu sự kiện do chính Candy phát ra để không xử lý lại.
    private static let marker: Int64 = 0x5669_5479

    /// Ứng dụng có ô nhập tự gợi ý (bôi đen phần gợi ý) làm hỏng thao tác xoá lùi.
    private static let autocompleteApps: Set<String> = [
        "com.apple.Safari", "com.apple.SafariTechnologyPreview", "com.google.Chrome", "com.google.Chrome.canary",
        "org.chromium.Chromium", "com.microsoft.edgemac", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition",
        "company.thebrowser.Browser", "com.brave.Browser", "com.operasoftware.Opera", "com.vivaldi.Vivaldi",
        "com.coccoc.Coccoc", "com.microsoft.Excel",
    ]

    /// Mã phím (ANSI) → ký tự, dùng cho phím chuyển có kèm chữ/số.
    private static let keyChars: [Int: Character] = [
        0: "a", 1: "s", 2: "d", 3: "f", 4: "h", 5: "g", 6: "z", 7: "x", 8: "c", 9: "v", 11: "b", 12: "q", 13: "w",
        14: "e", 15: "r", 16: "y", 17: "t", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7",
        28: "8", 29: "0", 31: "o", 32: "u", 34: "i", 35: "p", 37: "l", 38: "j", 40: "k", 45: "n", 46: "m", 49: " ",
    ]

    /// Phím di chuyển con trỏ / xoá tới: làm mất đồng bộ với từ đang gõ → reset.
    private static let navigationKeys: Set<Int> = [123, 124, 125, 126, 115, 116, 117, 119, 121, 114, 71]
    /// Phím chức năng F1–F20: không ảnh hưởng văn bản.
    private static let functionKeys: Set<Int> = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    private init() {
        sites.onChange = { [weak self] site in self?.siteChanged(site) }
        apply(store.prefs)
        store.$prefs
            .sink { [weak self] p in self?.apply(p) }
            .store(in: &cancellables)

        let ws = NSWorkspace.shared
        appActivated(ws.frontmostApplication)
        _ = ws.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.appActivated(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }

    private func apply(_ p: Prefs) {
        engine.config = p.engineConfig
        engine.macros = p.macroTable
        sites.configure(enabled: p.smartSwitch && p.siteSwitch, includePath: p.siteIncludePath, useScript: p.siteUseAppleScript)
    }

    var isRunning: Bool { tap != nil }

    /// Tạo event tap. Trả về false nếu chưa được cấp quyền Accessibility.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        var mask: CGEventMask = 0
        for t in types { mask |= CGEventMask(1) << CGEventMask(t.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: tapCallback, userInfo: nil) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        runLoopSource = source
        return true
    }

    // MARK: - Trạng thái Việt/Anh

    func toggleVietnamese() {
        var p = store.prefs
        p.vietnamese.toggle()
        if p.smartSwitch {
            // Đang ở một trang web đã nhận diện → nhớ theo trang; còn lại nhớ theo ứng dụng.
            if p.siteSwitch, let site = sites.currentSite {
                p.siteModes[site] = p.vietnamese
            } else if !frontBundleID.isEmpty {
                p.appModes[frontBundleID] = p.vietnamese
            }
        }
        store.prefs = p
        engine.reset()
        if p.beepOnSwitch { NSSound.beep() }
    }

    private func appActivated(_ app: NSRunningApplication?) {
        let id = app?.bundleIdentifier ?? ""
        frontBundleID = id
        engine.reset()
        // App Cocoa của Apple xoá cả cụm ký tự tổ hợp bằng một lần xoá lùi.
        engine.clusterBackspace = id.hasPrefix("com.apple.")
        let p = store.prefs
        if p.smartSwitch, let saved = p.appModes[id], saved != p.vietnamese {
            store.prefs.vietnamese = saved
        }
        sites.appActivated(app)     // nếu là trình duyệt, siteChanged sẽ được gọi khi đọc xong URL
    }

    /// Tab/trang hiện tại đổi: áp chế độ đã nhớ cho trang; trang chưa nhớ thì theo chế độ của trình duyệt.
    private func siteChanged(_ site: String?) {
        engine.reset()
        let p = store.prefs
        guard p.smartSwitch, p.siteSwitch else { return }
        let saved = site.flatMap { p.siteModes[$0] } ?? p.appModes[frontBundleID]
        if let v = saved, v != p.vietnamese { store.prefs.vietnamese = v }
    }

    // MARK: - Xử lý sự kiện

    private static func modifiers(_ flags: CGEventFlags) -> CGEventFlags {
        flags.intersection([.maskControl, .maskShift, .maskAlternate, .maskCommand])
    }

    func handle(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            engine.reset()
            return pass
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            engine.reset()
            keySinceModifier = true
            return pass
        case .flagsChanged:
            handleFlags(event)
            return pass
        case .keyDown:
            if event.getIntegerValueField(.eventSourceUserData) == InputController.marker { return pass }
            return handleKeyDown(proxy, event)
        default:
            return pass
        }
    }

    /// Phím bổ trợ: phát hiện "nhấn rồi nhả mà không gõ phím nào khác" (⌃⇧ để chuyển, ⌃ tạm tắt chính tả…).
    private func handleFlags(_ event: CGEvent) {
        let mods = InputController.modifiers(event.flags)
        if mods.isEmpty {
            let pressed = pendingMods
            pendingMods = []
            guard !keySinceModifier, !pressed.isEmpty else { return }
            let p = store.prefs
            if p.hotkey.key.isEmpty && pressed == p.hotkey.flags {
                toggleVietnamese()
            } else if pressed == CGEventFlags.maskControl && p.ctrlTempSpellOff {
                engine.disableSpellCheckForCurrentWord()
            } else if pressed == CGEventFlags.maskAlternate && p.optionTempEnglish {
                engine.disableVietnameseForCurrentWord()
            }
        } else {
            if pendingMods.isEmpty { keySinceModifier = false }
            pendingMods.formUnion(mods)
        }
    }

    private func handleKeyDown(_ proxy: CGEventTapProxy, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        keySinceModifier = true
        let p = store.prefs
        let flags = event.flags
        let mods = InputController.modifiers(flags)
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))

        // Phím chuyển có kèm phím chữ (vd. ⌥Z).
        let hk = p.hotkey
        if !hk.key.isEmpty, !mods.isEmpty, mods == hk.flags,
           let ch = InputController.keyChars[keyCode], String(ch) == hk.key.lowercased() {
            toggleVietnamese()
            return nil
        }

        let excluded = p.excludedApps.contains(frontBundleID)
        let vietnamese = p.vietnamese && !excluded
        let macroOnly = !vietnamese && !excluded && p.macroEnabled && p.macroInEnglish
        guard vietnamese || macroOnly else {
            engine.reset()
            return pass
        }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) {
            engine.reset()
            return pass
        }

        var out: Engine.Output
        switch keyCode {
        case 51:                                    // Delete (xoá lùi)
            if flags.contains(.maskAlternate) { engine.reset(); return pass }
            out = engine.handleBackspace()
        case 36, 76:                                // Return, Enter
            out = engine.handleChar("\n", vietnamese: vietnamese)
        case 48:                                    // Tab
            out = engine.handleChar("\t", vietnamese: vietnamese)
        case 53:                                    // Escape
            if p.restoreOnEsc, let o = engine.restoreRawKeys() {
                out = o
            } else {
                engine.reset()
                return pass
            }
        default:
            if InputController.navigationKeys.contains(keyCode) { engine.reset(); return pass }
            if InputController.functionKeys.contains(keyCode) { return pass }
            if flags.contains(.maskNumericPad) && p.method == .vni { engine.reset(); return pass }
            var length = 0
            var buffer = [UniChar](repeating: 0, count: 4)
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &buffer)
            guard length == 1, let scalar = Unicode.Scalar(buffer[0]), scalar.value >= 0x20, scalar.value != 0x7F else {
                engine.reset()
                return pass
            }
            out = engine.handleChar(Character(scalar), vietnamese: vietnamese)
        }

        if out.isPass { return pass }
        post(out, proxy: proxy, prefs: p)
        return out.consume ? nil : pass
    }

    // MARK: - Gửi phím

    private func post(_ out: Engine.Output, proxy: CGEventTapProxy, prefs: Prefs) {
        var backspaces = out.backspaces
        if backspaces > 0 && prefs.fixBrowserAutocomplete && InputController.autocompleteApps.contains(frontBundleID) {
            // Gõ một ký tự "rỗng" để huỷ phần gợi ý đang bôi đen, rồi xoá luôn ký tự đó.
            sendUnits([0x202F], proxy: proxy)
            backspaces += 1
        }
        for _ in 0..<backspaces { sendKey(51, proxy: proxy) }
        guard !out.text.isEmpty else { return }
        let limit = prefs.sendKeyStepByStep ? 1 : 16
        var chunk: [UniChar] = []
        for ch in out.text {
            let units = Array(String(ch).utf16)
            if !chunk.isEmpty && chunk.count + units.count > limit {
                sendUnits(chunk, proxy: proxy)
                chunk.removeAll(keepingCapacity: true)
            }
            chunk.append(contentsOf: units)
        }
        if !chunk.isEmpty { sendUnits(chunk, proxy: proxy) }
    }

    private func sendKey(_ keyCode: CGKeyCode, proxy: CGEventTapProxy) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else { return }
        emit(down, up, proxy: proxy)
    }

    private func sendUnits(_ units: [UniChar], proxy: CGEventTapProxy) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: false) else { return }
        down.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        up.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
        emit(down, up, proxy: proxy)
    }

    private func emit(_ down: CGEvent, _ up: CGEvent, proxy: CGEventTapProxy) {
        for e in [down, up] {
            e.flags = .maskNonCoalesced
            e.setIntegerValueField(.eventSourceUserData, value: InputController.marker)
            e.tapPostEvent(proxy)
        }
    }
}
