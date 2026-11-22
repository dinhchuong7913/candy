// TypingTest.swift — tự kiểm tra đầu-cuối: `Candy --typing-test <file kết quả>`.
// Mở một cửa sổ có ô nhập, tự phát phím ở tầng HID (như bàn phím thật) với nhiều tốc độ, để event tap của chính
// tiến trình này xử lý, rồi so nội dung ô nhập với kết quả mà lõi gõ tính ra. Dùng để tái hiện lỗi mất chữ khi gõ nhanh.
// Chỉ phát phím khi cửa sổ thử đang là cửa sổ nhận phím — mất focus thì dừng ngay, không gõ nhầm sang app khác.
import Cocoa
import VNEngine

final class TypingTest: NSObject, NSWindowDelegate {
    static let shared = TypingTest()

    private var window: NSWindow!
    private var textView: NSTextView!
    private var output = ""
    /// Đọc từ luồng phát phím.
    private var focused = false
    private let focusLock = NSLock()

    private static let keyCodes: [Character: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
        "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45,
        "m": 46, " ": 49, "\n": 36, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29,
    ]

    private var isFocused: Bool {
        focusLock.lock(); defer { focusLock.unlock() }
        return focused
    }

    private func setFocused(_ v: Bool) {
        focusLock.lock(); focused = v; focusLock.unlock()
    }

    func run(output path: String) {
        output = path
        let scroll = NSTextView.scrollableTextView()
        textView = (scroll.documentView as! NSTextView)
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 360),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Candy — đang tự kiểm tra gõ phím, xin đừng gõ (khoảng 30 giây)"
        window.contentView = scroll
        window.delegate = self
        window.center()
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(textView)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.start() }
    }

    func windowDidBecomeKey(_ notification: Notification) { setFocused(NSApp.isActive) }
    func windowDidResignKey(_ notification: Notification) { setFocused(false) }

    private func start() {
        setFocused(NSApp.isActive && window.isKeyWindow)
        let prefs = SettingsStore.shared.prefs
        let vni = prefs.method == .vni
        let sentence = vni
            ? "tie6ng1 vie6t5 d9ang go4 thu73 nghie6m5 nhanh nay2 co1 bi5 ma61t chu74 kho6ng nhi3 d9u7o7ng2 ve62 que6 hu7o7ng "
            : "tieengs vieetj ddang gox thuwr nghieemj nhanh nayf cos bij maats chuwx khoong nhir dduwowngf veef quee huwowng "
        // (khoảng cách giữa hai phím tính bằng ms, có gõ chồng phím không)
        let runs: [(Int, Bool)] = [(60, false), (25, false), (10, false), (10, true), (4, false), (4, true), (1, false), (0, false), (0, true)]
        let expected = TypingTest.simulate(sentence, config: prefs.engineConfig, macros: prefs.macroTable)

        Thread.detachNewThread {
            var aborted = false
            for (gap, overlap) in runs {
                if !self.type(sentence + "\n", gapMs: gap, overlap: overlap) { aborted = true; break }
                usleep(700_000)
            }
            usleep(800_000)
            DispatchQueue.main.async {
                let lines = self.textView.string.components(separatedBy: "\n")
                var report = "method=\(prefs.method.title) aborted=\(aborted) ime=\(InputController.shared.foreignInputMethod ?? "-")\nexpected: \(expected)\n"
                for (i, r) in runs.enumerated() {
                    let got = i < lines.count ? lines[i] : "<thiếu dòng>"
                    let ok = got.unicodeScalars.elementsEqual(expected.unicodeScalars)
                    report += "gap=\(r.0)ms overlap=\(r.1) \(ok ? "OK  " : "FAIL") : \(got)\n"
                }
                try? report.write(toFile: self.output, atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
        }
    }

    /// Phát chuỗi phím ở tầng HID. Trả về false nếu mất focus giữa chừng.
    private func type(_ keys: String, gapMs: Int, overlap: Bool) -> Bool {
        let source = CGEventSource(stateID: .hidSystemState)
        var pendingUp: CGKeyCode?
        func post(_ code: CGKeyCode, down: Bool) {
            CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)?.post(tap: .cghidEventTap)
        }
        for ch in keys {
            guard isFocused else { return false }
            guard let code = TypingTest.keyCodes[ch] else { continue }
            post(code, down: true)
            if overlap {
                // Gõ chồng phím (rollover): phím trước chỉ nhả sau khi phím sau đã nhấn.
                if let p = pendingUp { post(p, down: false) }
                pendingUp = code
            } else {
                post(code, down: false)
            }
            if gapMs > 0 { usleep(UInt32(gapMs) * 1000) }
        }
        if let p = pendingUp { post(p, down: false) }
        return true
    }

    /// Kết quả đúng theo lõi gõ (cùng cách mô phỏng màn hình như EngineSelfTest).
    static func simulate(_ keys: String, config: EngineConfig, macros: [String: String]) -> String {
        let e = Engine()
        e.config = config
        e.macros = macros
        var screen: [Character] = []
        for k in keys {
            let o = e.handleChar(k, vietnamese: true)
            screen.removeLast(min(o.backspaces, screen.count))
            screen.append(contentsOf: o.text)
            if !o.consume { screen.append(k) }
        }
        return String(screen)
    }
}
