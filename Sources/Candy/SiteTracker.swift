// SiteTracker.swift — theo dõi URL của tab đang mở trên trình duyệt để nhớ Việt/Anh theo trang web.
//
// Cách đọc URL, thử lần lượt:
//   1. Accessibility: thuộc tính AXDocument của cửa sổ (Safari và một số trình duyệt).
//   2. Accessibility: từ phần tử đang focus đi ngược lên tới AXWebArea rồi đọc AXURL.
//   3. AppleScript (Safari, họ Chromium) — cần quyền Automation, chỉ chạy khi tiêu đề cửa sổ đổi.
//   4. Accessibility: dò cây cửa sổ tìm AXWebArea (trình duyệt không hỗ trợ AppleScript, vd. Firefox).
// Mọi truy vấn chạy trên hàng đợi nền, không chặn luồng xử lý phím.
import Cocoa
import ApplicationServices

final class SiteTracker {
    /// Trình duyệt hỗ trợ AppleScript → câu lệnh lấy URL.
    private static let chromiumScript = "URL of active tab of front window"
    private static let safariScript = "URL of front document"
    private static let scripts: [String: String] = [
        "com.apple.Safari": safariScript, "com.apple.SafariTechnologyPreview": safariScript,
        "com.google.Chrome": chromiumScript, "com.google.Chrome.beta": chromiumScript,
        "com.google.Chrome.canary": chromiumScript, "org.chromium.Chromium": chromiumScript,
        "com.microsoft.edgemac": chromiumScript, "com.brave.Browser": chromiumScript,
        "com.vivaldi.Vivaldi": chromiumScript, "com.operasoftware.Opera": chromiumScript,
        "company.thebrowser.Browser": chromiumScript, "com.coccoc.Coccoc": chromiumScript,
    ]
    private static let otherBrowsers: Set<String> = [
        "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "app.zen-browser.zen", "com.kagi.kagimacOS", "com.duckduckgo.macos.browser",
    ]

    static func isBrowser(_ bundleID: String) -> Bool {
        scripts[bundleID] != nil || otherBrowsers.contains(bundleID)
    }

    // ── Trạng thái trên luồng chính ──
    /// Khoá trang hiện tại (vd. "github.com"); nil nếu không phải trình duyệt hoặc không đọc được URL.
    private(set) var currentSite: String?
    /// Trình duyệt đang ở trước nhưng chưa đọc được URL.
    private(set) var browserActive = false
    /// Gọi trên luồng chính khi trang hiện tại đổi.
    var onChange: ((String?) -> Void)?
    /// Gọi trên luồng chính mỗi khi URL đọc được đổi (kể cả khi khoá trang giữ nguyên).
    var onURLChange: ((String?) -> Void)?

    private var enabled = false
    private var includePath = false
    private var useScript = true
    private(set) var currentURL: String?
    private var pid: pid_t = 0
    private var bundleID = ""
    private var timer: Timer?
    private var busy = false
    /// Số lần liên tiếp không đọc được URL khi đang có trang.
    private var misses = 0
    private var generation = 0

    // ── Trạng thái trên hàng đợi nền ──
    private let queue = DispatchQueue(label: "vn.candy.site-tracker", qos: .utility)
    private var cachePID: pid_t = 0
    private var cacheTitle = ""
    private var cacheURL: String?
    private var cacheTime = Date.distantPast

    // MARK: - Điều khiển (luồng chính)

    func configure(enabled: Bool, includePath: Bool, useScript: Bool) {
        let keyChanged = includePath != self.includePath
        let toggled = enabled != self.enabled
        self.enabled = enabled
        self.includePath = includePath
        self.useScript = useScript
        if toggled { restart() } else if keyChanged { publish(url: currentURL) }
    }

    func appActivated(_ app: NSRunningApplication?) {
        pid = app?.processIdentifier ?? 0
        bundleID = app?.bundleIdentifier ?? ""
        restart()
    }

    private func restart() {
        generation += 1
        busy = false
        misses = 0
        timer?.invalidate()
        timer = nil
        if currentURL != nil { onURLChange?(nil) }
        currentURL = nil
        currentSite = nil
        browserActive = enabled && pid != 0 && SiteTracker.isBrowser(bundleID)
        guard browserActive else { return }
        let t = Timer(timeInterval: 0.6, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    private func tick() {
        guard browserActive, !busy else { return }
        busy = true
        let gen = generation, pid = self.pid, bundleID = self.bundleID
        let script = useScript ? SiteTracker.scripts[bundleID] : nil
        let scriptable = SiteTracker.scripts[bundleID] != nil
        queue.async { [weak self] in
            guard let self = self else { return }
            let url = self.resolve(pid: pid, bundleID: bundleID, script: script, scriptable: scriptable)
            DispatchQueue.main.async {
                guard gen == self.generation else { return }
                self.busy = false
                // Trình duyệt đang bận (vd. người dùng gõ nhanh) thì truy vấn dễ quá hạn: một lần hụt không có nghĩa
                // là đã rời trang — chờ hụt 3 lần liền (~2 giây) mới coi là mất trang, tránh nhảy chế độ giữa chừng.
                if url == nil && self.currentSite != nil {
                    self.misses += 1
                    if self.misses < 3 { return }
                }
                self.misses = 0
                self.publish(url: url)
            }
        }
    }

    private func publish(url: String?) {
        let urlChanged = url != currentURL
        currentURL = url
        if urlChanged { onURLChange?(url) }
        let key = url.flatMap { SiteTracker.siteKey($0, includePath: includePath) }
        if key != currentSite {
            currentSite = key
            onChange?(key)
        }
    }

    // MARK: - Khoá trang

    /// "https://www.GitHub.com/a/b?x=1" → "github.com" (hoặc "github.com/a/b" nếu tính cả đường dẫn).
    static func siteKey(_ raw: String, includePath: Bool) -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let c = URLComponents(string: text), let scheme = c.scheme?.lowercased(),
              scheme == "http" || scheme == "https", var host = c.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        guard includePath else { return host }
        var path = c.path
        while path.hasSuffix("/") { path.removeLast() }
        return host + path
    }

    // MARK: - Đọc URL (hàng đợi nền)

    private func resolve(pid: pid_t, bundleID: String, script: String?, scriptable: Bool) -> String? {
        let app = AXUIElementCreateApplication(pid)
        _ = AXUIElementSetMessagingTimeout(app, 0.3)
        let window = element(app, "AXFocusedWindow")
        let title = window.flatMap { string($0, "AXTitle") } ?? ""

        // 1 & 2: rẻ, thử mỗi lần.
        if let w = window, let doc = string(w, "AXDocument"), doc.contains("://") { return doc }
        if let focused = element(app, "AXFocusedUIElement"), let url = webAreaURL(above: focused) { return url }

        // 3 & 4: đắt — chỉ làm lại khi tiêu đề cửa sổ đổi (đổi tab / chuyển trang), hoặc thử lại sau 5 giây nếu lần trước thất bại.
        let sameWindow = pid == cachePID && title == cacheTitle
        if sameWindow && (cacheURL != nil || Date().timeIntervalSince(cacheTime) < 5) { return cacheURL }
        var url: String? = nil
        if let s = script {
            url = runAppleScript("with timeout of 2 seconds\ntell application id \"\(bundleID)\" to get \(s)\nend timeout")
        } else if !scriptable, let w = window {
            url = searchWebArea(in: w)
        }
        cachePID = pid; cacheTitle = title; cacheURL = url; cacheTime = Date()
        return url
    }

    private func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(el, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func element(_ el: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(el, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    private func string(_ el: AXUIElement, _ name: String) -> String? {
        attribute(el, name) as? String
    }

    private func urlValue(_ el: AXUIElement) -> String? {
        guard let v = attribute(el, "AXURL") else { return nil }
        if let u = v as? URL { return u.absoluteString }
        return v as? String
    }

    private func webAreaURL(above start: AXUIElement) -> String? {
        var current: AXUIElement? = start
        var hops = 0
        while let el = current, hops < 40 {
            if string(el, "AXRole") == "AXWebArea", let u = urlValue(el) { return u }
            current = element(el, "AXParent")
            hops += 1
        }
        return nil
    }

    /// Dò theo chiều rộng, giới hạn số nút để không tốn thời gian với trang lớn.
    private func searchWebArea(in window: AXUIElement) -> String? {
        var frontier: [AXUIElement] = [window]
        var visited = 0
        while !frontier.isEmpty && visited < 500 {
            var next: [AXUIElement] = []
            for el in frontier {
                visited += 1
                if visited > 500 { break }
                if string(el, "AXRole") == "AXWebArea" {
                    if let u = urlValue(el) { return u }
                    continue        // không đi sâu vào nội dung trang
                }
                if let children = attribute(el, "AXChildren") as? [AXUIElement] { next.append(contentsOf: children) }
            }
            frontier = next
        }
        return nil
    }

    private func runAppleScript(_ source: String) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", source]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == "missing value" ? nil : trimmed
    }
}
