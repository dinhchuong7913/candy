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

/// Ảnh chụp cấu hình cho luồng bắt phím: tính sẵn một lần mỗi khi cấu hình / app trước mặt đổi,
/// để mỗi phím không phải đụng tới SettingsStore (thuộc luồng chính) hay dò mảng.
private struct KeyState {
    var vietnamese = true
    var method: InputMethod = .telex
    var hotkeyFlags: CGEventFlags = []
    /// Phím chữ/số của phím chuyển (viết thường); nil = phím chuyển chỉ gồm phím bổ trợ.
    var hotkeyKey: Character?
    var excludedApps: Set<String> = []
    var macroInEnglish = false
    var restoreOnEsc = false
    var ctrlTempSpellOff = true
    var optionTempEnglish = false
    var fixBrowserAutocomplete = true
    var sendKeyStepByStep = false
    /// Tính theo app đang ở trước.
    var frontExcluded = false
    /// Đang ở trình duyệt và tab đang mở là phiên remote desktop của Teleport → ⌘ gửi đi như Ctrl.
    var cmdAsCtrl = false
    var frontAutocomplete = false
    var frontPID: pid_t = 0
    var frontIsExcel = false
    /// Nguồn nhập hiện tại của macOS là một bộ gõ (Telex của Apple, VietTelex, tiếng Nhật…) chứ không phải bàn phím thường.
    var foreignIME = false
    var debugLog = false
}

/// Nhật ký gỡ lỗi (bật ở menu): mỗi phím một dòng trong ~/Library/Logs/Candy/keys.log. Ghi trên hàng đợi riêng.
enum KeyLog {
    static let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Logs/Candy/keys.log")
    private static let queue = DispatchQueue(label: "vn.candy.keylog", qos: .utility)
    private static var handle: FileHandle?

    /// Xoá nhật ký cũ và bắt đầu file mới.
    static func restart() {
        queue.async {
            try? handle?.close()
            handle = nil
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: url.path, contents: nil)
        }
    }

    static func write(_ line: String) {
        let stamp = clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1_000_000
        queue.async {
            if handle == nil {
                if !FileManager.default.fileExists(atPath: url.path) {
                    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                    FileManager.default.createFile(atPath: url.path, contents: nil)
                }
                handle = try? FileHandle(forWritingTo: url)
                _ = try? handle?.seekToEnd()
            }
            handle?.write(Data("\(stamp) \(line)\n".utf8))
        }
    }

    /// Đọc lại (qua Accessibility) đoạn chữ ngay trước con trỏ của ô đang nhập, để đối chiếu màn hình với engine.
    static func snapshotScreen(pid: pid_t) {
        guard pid != 0 else { return }
        queue.asyncAfter(deadline: .now() + 0.15) {
            let app = AXUIElementCreateApplication(pid)
            _ = AXUIElementSetMessagingTimeout(app, 0.2)
            var focused: CFTypeRef?
            guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
                  let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { write("SCREEN ?focus"); return }
            let element = f as! AXUIElement
            var value: CFTypeRef?, rangeValue: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
                  let text = value as? String else { write("SCREEN ?value"); return }
            let units = Array(text.utf16)
            var end = units.count
            var range = CFRange()
            if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeValue) == .success,
               let r = rangeValue, CFGetTypeID(r) == AXValueGetTypeID(), AXValueGetValue(r as! AXValue, .cfRange, &range) {
                end = min(max(range.location, 0), units.count)
            }
            let tail = String(decoding: units[max(0, end - 40)..<end], as: UTF16.self).replacingOccurrences(of: "\n", with: "⏎")
            write("SCREEN «\(tail)»")
        }
    }
}

final class InputController {
    static let shared = InputController()

    // Event tap chạy trên LUỒNG RIÊNG (không phải luồng chính): luồng chính bận (mở menu, cửa sổ cài đặt, lưu
    // cấu hình, App Nap…) thì phím không bị trễ, và tap không bị macOS tắt vì quá thời gian trả lời — lúc tap bị tắt
    // phím đi thẳng tới app trong khi engine vẫn tưởng mình đã xử lý, sinh ra thừa/thiếu chữ.
    // `engine`, `state`, `pendingMods`, `keySinceModifier` dùng chung giữa hai luồng → luôn giữ `lock` khi đụng tới.
    private let lock = NSLock()
    private let engine = Engine()
    private var state = KeyState()
    private var macroCache: [String: String] = [:]
    /// Theo dõi trang web của tab đang mở trên trình duyệt.
    let sites = SiteTracker()
    private let store = SettingsStore.shared
    private var tap: CFMachPort?
    private var tapThread: Thread?
    private var activity: NSObjectProtocol?
    private let eventSource = CGEventSource(stateID: .privateState)
    private var cancellables = Set<AnyCancellable>()

    /// Chỉ đọc/ghi trên luồng chính.
    private(set) var frontBundleID = ""
    /// Tên bộ gõ của macOS đang được chọn (nil = bàn phím thường). Khi khác nil, Candy đứng ngoài để khỏi xử lý chồng.
    private(set) var foreignInputMethod: String?
    /// Gọi trên luồng chính khi `foreignInputMethod` đổi.
    var onStatusChange: (() -> Void)?
    /// Mã các phím thật đang được giữ (đã nhấn, chưa nhả). Đang giữ `lock`.
    private var heldKeys = Set<Int64>()
    /// Ứng viên mã phím "vỏ" cho sự kiện mang ký tự Unicode: a, z, x, c, v, b, q.
    private static let carrierKeys: [CGKeyCode] = [0, 6, 7, 8, 9, 11, 12]
    /// Ghi chú cho nhật ký gỡ lỗi của phím đang xử lý (đang giữ `lock`).
    private var trace = ""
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
        // Mặc định, sau khi một nguồn phát sự kiện tổng hợp, macOS được phép chặn sự kiện bàn phím THẬT trong một
        // khoảng ngắn (0,25 giây). Candy phát xoá lùi + ký tự liên tục nên phím gõ ngay sau đó có thể bị nuốt —
        // gõ càng nhanh càng dễ rơi vào khoảng này. Tắt hẳn khoảng chặn và cho phép mọi sự kiện thật.
        if let src = eventSource {
            src.localEventsSuppressionInterval = 0
            let all: CGEventFilterMask = [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents]
            src.setLocalEventsFilterDuringSuppressionState(all, state: .eventSuppressionStateSuppressionInterval)
            src.setLocalEventsFilterDuringSuppressionState(all, state: .eventSuppressionStateRemoteMouseDrag)
        }
        sites.onChange = { [weak self] site in self?.siteChanged(site) }
        sites.onURLChange = { [weak self] url in
            guard let self = self else { return }
            let remote = self.remoteDesktopActive(self.store.prefs, url: url)
            self.lock.lock()
            let changed = self.state.cmdAsCtrl != remote
            self.state.cmdAsCtrl = remote
            let logging = self.state.debugLog
            self.lock.unlock()
            if changed && logging { KeyLog.write("CMD-AS-CTRL site=\(remote)") }
        }
        apply(store.prefs)
        store.$prefs
            .sink { [weak self] p in self?.apply(p) }
            .store(in: &cancellables)

        refreshInputSource()
        DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main
        ) { [weak self] _ in self?.refreshInputSource() }

        let ws = NSWorkspace.shared
        appActivated(ws.frontmostApplication)
        _ = ws.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.appActivated(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }

    /// Hai bộ gõ cùng xử lý một phím thì chữ bị xoá / mất dấu / thừa chữ. macOS có thể đổi nguồn nhập theo từng
    /// cửa sổ ("Automatically switch to a document's input source") nên phải theo dõi liên tục. Luồng chính.
    private func refreshInputSource() {
        var name: String?
        if let src = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
           let typePtr = TISGetInputSourceProperty(src, kTISPropertyInputSourceType) {
            let type = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue()
            if !CFEqual(type, kTISTypeKeyboardLayout) {
                name = "bộ gõ khác"
                if let namePtr = TISGetInputSourceProperty(src, kTISPropertyLocalizedName) {
                    name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
                }
            }
        }
        guard name != foreignInputMethod else { return }
        foreignInputMethod = name
        lock.lock()
        state.foreignIME = name != nil
        engine.reset()
        let logging = state.debugLog
        lock.unlock()
        if logging { KeyLog.write("IME \(name ?? "-")") }
        onStatusChange?()
    }

    /// Luồng chính. Không được gọi khi đang giữ `lock`.
    private func apply(_ p: Prefs) {
        let config = p.engineConfig
        let table = p.macroTable
        let key = p.hotkey.key.lowercased()
        let remote = remoteDesktopActive(p, url: sites.currentURL)
        lock.lock()
        engine.config = config
        if table != macroCache { macroCache = table; engine.macros = table }
        state.vietnamese = p.vietnamese
        state.method = p.method
        state.hotkeyFlags = p.hotkey.flags
        state.hotkeyKey = key.count == 1 ? key.first : nil
        state.excludedApps = Set(p.excludedApps)
        state.macroInEnglish = p.macroEnabled && p.macroInEnglish
        state.restoreOnEsc = p.restoreOnEsc
        state.ctrlTempSpellOff = p.ctrlTempSpellOff
        state.optionTempEnglish = p.optionTempEnglish
        state.fixBrowserAutocomplete = p.fixBrowserAutocomplete
        state.sendKeyStepByStep = p.sendKeyStepByStep
        state.frontExcluded = state.excludedApps.contains(frontBundleID)
        state.cmdAsCtrl = remote
        let startLog = p.debugLog && !state.debugLog
        state.debugLog = p.debugLog
        lock.unlock()
        if startLog {
            KeyLog.restart()
            KeyLog.write("START method=\(p.method.rawValue) table=\(p.codeTable.rawValue) app=\(frontBundleID) ime=\(foreignInputMethod ?? "-")")
        }
        // Dò URL cũng cần cho việc nhận trang điều khiển Windows từ xa, kể cả khi tắt "nhớ theo trang web".
        sites.configure(enabled: (p.smartSwitch && p.siteSwitch) || p.cmdAsCtrlTeleportWeb, includePath: p.siteIncludePath, useScript: p.siteUseAppleScript)
    }

    var isRunning: Bool { tap != nil }

    /// Tạo event tap. Trả về false nếu chưa được cấp quyền Accessibility.
    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        // keyUp chỉ để ghi nhật ký gỡ lỗi (thấy nhả phím mà không thấy nhấn = phím bị mất trước khi tới Candy).
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        var mask: CGEventMask = 0
        for t in types { mask |= CGEventMask(1) << CGEventMask(t.rawValue) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: tapCallback, userInfo: nil) else { return false }
        tap = port
        // Không cho App Nap hạ ưu tiên / dồn timer của tiến trình: bộ gõ phải trả lời từng phím ngay.
        activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                         reason: "Xử lý phím gõ tiếng Việt")
        let thread = Thread {
            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            CGEvent.tapEnable(tap: port, enable: true)
            CFRunLoopRun()
        }
        thread.name = "vn.candy.event-tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        tapThread = thread
        return true
    }

    // MARK: - Trạng thái Việt/Anh

    /// Chuyển Việt/Anh từ menu (luồng chính).
    func toggleVietnamese() {
        lock.lock()
        let v = toggleLocked()
        lock.unlock()
        commitMode(v)
    }

    /// Đổi chế độ ngay cho phím kế tiếp. Phải đang giữ `lock`.
    private func toggleLocked() -> Bool {
        state.vietnamese.toggle()
        engine.reset()
        return state.vietnamese
    }

    /// Ghi chế độ mới vào cấu hình + nhớ theo trang/app (luồng chính).
    private func commitMode(_ vietnamese: Bool) {
        var p = store.prefs
        p.vietnamese = vietnamese
        if p.smartSwitch {
            // Đang ở một trang web đã nhận diện → nhớ theo trang; còn lại nhớ theo ứng dụng.
            if p.siteSwitch, let site = sites.currentSite {
                p.siteModes[site] = p.vietnamese
            } else if !frontBundleID.isEmpty {
                p.appModes[frontBundleID] = p.vietnamese
            }
        }
        store.prefs = p
        if p.beepOnSwitch { NSSound.beep() }
    }

    private func resetEngine() {
        lock.lock()
        engine.reset()
        lock.unlock()
    }

    private func appActivated(_ app: NSRunningApplication?) {
        let id = app?.bundleIdentifier ?? ""
        frontBundleID = id
        lock.lock()
        engine.reset()
        // App Cocoa của Apple xoá cả cụm ký tự tổ hợp bằng một lần xoá lùi.
        engine.clusterBackspace = id.hasPrefix("com.apple.")
        state.frontExcluded = state.excludedApps.contains(id)
        state.cmdAsCtrl = false        // bật lại khi SiteTracker đọc được URL của tab
        state.frontAutocomplete = InputController.autocompleteApps.contains(id)
        state.frontPID = app?.processIdentifier ?? 0
        state.frontIsExcel = id == "com.microsoft.Excel"
        let logging = state.debugLog
        lock.unlock()
        if logging { KeyLog.write("APP \(id)") }
        refreshInputSource()
        // Nguồn nhập theo từng cửa sổ có thể đổi trễ hơn thông báo đổi app một chút.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.refreshInputSource() }
        let p = store.prefs
        if p.smartSwitch, let saved = p.appModes[id], saved != p.vietnamese {
            store.prefs.vietnamese = saved
        }
        sites.appActivated(app)     // nếu là trình duyệt, siteChanged sẽ được gọi khi đọc xong URL
    }

    /// Tab/trang hiện tại đổi: áp chế độ đã nhớ cho trang; trang chưa nhớ thì theo chế độ của trình duyệt.
    /// Chỉ reset engine khi chế độ thật sự đổi: URL có thể đổi ngay giữa lúc đang gõ (trang tự cập nhật địa chỉ),
    /// reset lúc đó làm hỏng từ đang gõ. Chuyển tab bằng chuột / ⌘-phím thì engine đã được reset sẵn.
    private func siteChanged(_ site: String?) {
        let p = store.prefs
        guard p.smartSwitch, p.siteSwitch else { return }
        let saved = site.flatMap { p.siteModes[$0] } ?? p.appModes[frontBundleID]
        if let v = saved, v != p.vietnamese {
            resetEngine()
            store.prefs.vietnamese = v
        }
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
            lock.lock()
            engine.reset()
            heldKeys.removeAll()        // có thể đã lỡ sự kiện nhả phím
            if state.debugLog { KeyLog.write("TAP-DISABLED \(type == .tapDisabledByTimeout ? "timeout" : "user-input")") }
            lock.unlock()
            return pass
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            lock.lock()
            engine.reset()
            keySinceModifier = true
            if state.debugLog { KeyLog.write("MOUSE") }
            lock.unlock()
            return pass
        case .flagsChanged:
            lock.lock()
            handleFlags(event)
            let remap = state.cmdAsCtrl
            lock.unlock()
            if remap { InputController.commandToControl(event, isFlagsChanged: true) }
            return pass
        case .keyUp:
            if event.getIntegerValueField(.eventSourceUserData) == InputController.marker { return pass }
            lock.lock()
            heldKeys.remove(event.getIntegerValueField(.keyboardEventKeycode))
            if state.debugLog { KeyLog.write("UP code=\(event.getIntegerValueField(.keyboardEventKeycode))") }
            let remap = state.cmdAsCtrl
            lock.unlock()
            if remap { InputController.commandToControl(event, isFlagsChanged: false) }
            return pass
        case .keyDown:
            if event.getIntegerValueField(.eventSourceUserData) == InputController.marker { return pass }
            lock.lock()
            defer { lock.unlock() }
            let result = handleKeyDown(proxy, event)
            // Ghi nhận SAU khi xử lý: lúc gửi ký tự cho phím này, chính nó chưa tính là "đang giữ" đối với app.
            heldKeys.insert(event.getIntegerValueField(.keyboardEventKeycode))
            if state.debugLog {
                let code = event.getIntegerValueField(.keyboardEventKeycode)
                let rep = event.getIntegerValueField(.keyboardEventAutorepeat)
                let late = (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) &- event.timestamp) / 1_000_000
                KeyLog.write("KEY code=\(code) flags=\(String(event.flags.rawValue, radix: 16)) rep=\(rep) late=\(late)ms \(trace)")
                if code == 49 || code == 36 || code == 43 || code == 47 { KeyLog.snapshotScreen(pid: state.frontPID) }
            }
            // Đổi SAU khi Candy xử lý xong (phím chuyển, reset vì có ⌘… vẫn tính theo phím thật).
            if state.cmdAsCtrl, result != nil { InputController.commandToControl(event, isFlagsChanged: false) }
            return result
        default:
            return pass
        }
    }

    // MARK: - ⌘ → Ctrl trong phiên remote desktop của Teleport (trình duyệt)

    /// Chỉ đổi ⌘ → Ctrl khi app trước mặt là trình duyệt VÀ tab đang mở là một phiên remote desktop của Teleport. Luồng chính.
    func remoteDesktopActive(_ p: Prefs, url: String?) -> Bool {
        p.cmdAsCtrlTeleportWeb && SiteTracker.isBrowser(frontBundleID) && Prefs.isTeleportDesktop(url: url)
    }

    /// Phím vẫn để macOS xử lý dù đang đổi ⌘ → Ctrl: Tab (đổi app), Space (Spotlight), ` (đổi cửa sổ).
    private static let cmdKeptKeys: Set<Int64> = [48, 49, 50]

    /// Sửa sự kiện tại chỗ: cờ ⌘ thành cờ ⌃ (kể cả bit trái/phải mức thiết bị), phím ⌘ trái/phải thành ⌃ trái/phải.
    /// Máy Windows bên kia nhận Ctrl thay vì phím Windows.
    private static func commandToControl(_ event: CGEvent, isFlagsChanged: Bool) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        if isFlagsChanged {
            if code == 55 { event.setIntegerValueField(.keyboardEventKeycode, value: 59) }
            else if code == 54 { event.setIntegerValueField(.keyboardEventKeycode, value: 62) }
        } else if cmdKeptKeys.contains(code) {
            return
        }
        var raw = event.flags.rawValue
        let command: UInt64 = 0x100000, control: UInt64 = 0x40000
        let leftCmd: UInt64 = 0x08, rightCmd: UInt64 = 0x10, leftCtrl: UInt64 = 0x01, rightCtrl: UInt64 = 0x2000
        guard raw & command != 0 else { return }
        let right = raw & rightCmd != 0, left = raw & leftCmd != 0
        raw &= ~(command | leftCmd | rightCmd)
        raw |= control
        if right { raw |= rightCtrl }
        if left || !right { raw |= leftCtrl }
        event.flags = CGEventFlags(rawValue: raw)
    }

    /// Đổi chế độ bằng phím chuyển (luồng bắt phím, đang giữ `lock`): có hiệu lực ngay, phần lưu cấu hình đẩy về luồng chính.
    private func toggleFromTap() {
        let v = toggleLocked()
        DispatchQueue.main.async { [weak self] in self?.commitMode(v) }
    }

    /// Phím bổ trợ: phát hiện "nhấn rồi nhả mà không gõ phím nào khác" (⌃⇧ để chuyển, ⌃ tạm tắt chính tả…).
    private func handleFlags(_ event: CGEvent) {
        let mods = InputController.modifiers(event.flags)
        if mods.isEmpty {
            let pressed = pendingMods
            pendingMods = []
            guard !keySinceModifier, !pressed.isEmpty else { return }
            let p = state
            if p.hotkeyKey == nil && pressed == p.hotkeyFlags {
                toggleFromTap()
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
        let p = state
        let flags = event.flags
        let mods = InputController.modifiers(flags)
        let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))

        // Phím chuyển có kèm phím chữ (vd. ⌥Z).
        if let key = p.hotkeyKey, !mods.isEmpty, mods == p.hotkeyFlags, InputController.keyChars[keyCode] == key {
            toggleFromTap()
            trace = "hotkey"
            return nil
        }
        /// Bỏ qua phím này: reset engine, cho phím gốc đi tiếp.
        func bail(_ reason: String) -> Unmanaged<CGEvent>? {
            engine.reset()
            trace = "reset:" + reason
            return pass
        }
        // Bộ gõ khác của macOS đang được chọn → không đụng vào, kẻo hai bộ gõ cùng xoá/chèn.
        if p.foreignIME { return bail("ime") }
        // Phím tự lặp do giữ phím: app có thể chèn hoặc bỏ qua (bảng chọn dấu của macOS) — không đoán được màn hình
        // nên không biến đổi. Riêng xoá lùi lặp thì vẫn theo dõi được.
        if keyCode != 51 && event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return bail("repeat") }

        let vietnamese = p.vietnamese && !p.frontExcluded
        let macroOnly = !vietnamese && !p.frontExcluded && p.macroInEnglish
        guard vietnamese || macroOnly else { return bail("off") }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) { return bail("cmd/ctrl") }

        var out: Engine.Output
        switch keyCode {
        case 51:                                    // Delete (xoá lùi)
            if flags.contains(.maskAlternate) { return bail("opt-delete") }
            out = engine.handleBackspace()
        case 36, 76:                                // Return, Enter
            out = engine.handleChar("\n", vietnamese: vietnamese)
        case 48:                                    // Tab
            out = engine.handleChar("\t", vietnamese: vietnamese)
        case 53:                                    // Escape
            if p.restoreOnEsc, let o = engine.restoreRawKeys() {
                out = o
            } else {
                return bail("esc")
            }
        default:
            if InputController.navigationKeys.contains(keyCode) { return bail("nav") }
            if InputController.functionKeys.contains(keyCode) { trace = "fn"; return pass }
            if flags.contains(.maskNumericPad) && p.method == .vni { return bail("numpad") }
            var length = 0
            var buffer = [UniChar](repeating: 0, count: 4)
            event.keyboardGetUnicodeString(maxStringLength: 4, actualStringLength: &length, unicodeString: &buffer)
            guard length == 1, let scalar = Unicode.Scalar(buffer[0]), scalar.value >= 0x20, scalar.value != 0x7F else {
                return bail("char-len=\(length)")
            }
            out = engine.handleChar(Character(scalar), vietnamese: vietnamese)
        }

        if p.debugLog {
            trace = out.isPass ? "pass" : "out consume=\(out.consume) bs=\(out.backspaces) text=\(out.text.unicodeScalars.count)"
        }
        if out.isPass { return pass }
        post(out, proxy: proxy, state: p)
        return out.consume ? nil : pass
    }

    // MARK: - Gửi phím

    private func post(_ out: Engine.Output, proxy: CGEventTapProxy, state: KeyState) {
        var backspaces = out.backspaces
        if backspaces > 0 && state.fixBrowserAutocomplete && state.frontAutocomplete {
            // Phần gợi ý tự điền (thanh địa chỉ, ô Excel) là một đoạn đang BÔI ĐEN sau con trỏ: xoá lùi chỉ xoá đoạn đó
            // chứ không xoá chữ. Cách chữa: gõ một ký tự "rỗng" đè lên đoạn bôi đen rồi xoá thêm một lần.
            // Chỉ làm khi ô nhập THẬT SỰ đang có đoạn bôi đen — nhiều ô nhập trên web không nhận ký tự rỗng, khi đó lần
            // xoá thêm ăn mất một chữ thật ("nà" còn "à"). Không hỏi được thì: trình duyệt bỏ qua, Excel giữ cách cũ.
            let selection = hasSelection(pid: state.frontPID)
            let needed = selection ?? state.frontIsExcel
            if state.debugLog { trace += " sel=\(selection.map { $0 ? "1" : "0" } ?? "?")" }
            if needed {
                sendUnits([0x202F], proxy: proxy)
                backspaces += 1
            }
        }
        for _ in 0..<backspaces { sendKey(51, proxy: proxy) }
        guard !out.text.isEmpty else { return }
        let limit = state.sendKeyStepByStep ? 1 : 16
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


    /// Ô nhập đang focus của app trước mặt có đoạn bôi đen không? nil = không hỏi được (quá hạn, app không hỗ trợ).
    /// Gọi trên luồng bắt phím nên giới hạn 50 ms.
    private func hasSelection(pid: pid_t) -> Bool? {
        guard pid != 0 else { return nil }
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.05)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        let element = f as! AXUIElement
        _ = AXUIElementSetMessagingTimeout(element, 0.05)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let v = value, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var range = CFRange()
        guard AXValueGetValue(v as! AXValue, .cfRange, &range) else { return nil }
        return range.length > 0
    }

    private func sendKey(_ keyCode: CGKeyCode, proxy: CGEventTapProxy) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else { return }
        emit(down, up, proxy: proxy)
    }

    private func sendUnits(_ units: [UniChar], proxy: CGEventTapProxy) {
        // Sự kiện mang ký tự Unicode vẫn phải có một mã phím. Nếu mã đó trùng phím người dùng ĐANG GIỮ (gõ nhanh: chưa
        // kịp nhả "a" đã bấm phím dấu) thì app họ Chromium (Edge, Chrome, VS Code…) coi là phím tự lặp và bỏ qua →
        // mất luôn ký tự có dấu ("naf" còn "n"). Vì vậy chọn mã phím không trùng phím nào đang giữ.
        let code = InputController.carrierKeys.first { !heldKeys.contains(Int64($0)) } ?? 0
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: code, keyDown: false) else { return }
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
