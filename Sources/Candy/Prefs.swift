// Prefs.swift — cấu hình người dùng, lưu vào UserDefaults dạng JSON.
import Foundation
import Combine
import VNEngine

struct MacroItem: Codable, Identifiable, Hashable {
    var id = UUID()
    var key: String
    var value: String
}

/// Phím chuyển Việt/Anh: tổ hợp phím bổ trợ + (tuỳ chọn) một phím chữ/số. Mặc định ⌃⇧.
struct Hotkey: Codable, Equatable {
    var control = true
    var shift = true
    var option = false
    var command = false
    var key = ""

    var display: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        return s + key.uppercased()
    }
}

struct Prefs: Codable, Equatable {
    var vietnamese = true
    var method: InputMethod = .telex
    var codeTable: CodeTable = .unicode

    var spellCheck = true
    var autoRestore = true
    var modernTone = true
    var freeMarking = true
    var allowZWJF = false
    var quickStart = false
    var quickEnd = false
    var autoCapitalize = false

    var macroEnabled = true
    var macroInEnglish = false
    var macroAutoCaps = true
    var macros: [MacroItem] = [
        MacroItem(key: "vn", value: "Việt Nam"),
        MacroItem(key: "ko", value: "không"),
        MacroItem(key: "dc", value: "được"),
    ]

    /// Chuyển chế độ thông minh: nhớ Việt/Anh theo từng ứng dụng.
    var smartSwitch = true
    var appModes: [String: Bool] = [:]
    /// Trong trình duyệt: nhớ Việt/Anh theo trang web của tab đang mở (cần smartSwitch).
    var siteSwitch = true
    /// false: theo tên miền (github.com); true: tên miền + đường dẫn (github.com/org/repo).
    var siteIncludePath = false
    /// Cho phép dùng AppleScript để hỏi URL khi Accessibility không đọc được (Chrome, Edge, Arc…).
    var siteUseAppleScript = true
    var siteModes: [String: Bool] = [:]
    /// Ứng dụng loại trừ: luôn gõ tiếng Anh.
    var excludedApps: [String] = []
    /// Ứng dụng điều khiển máy Windows từ xa: trong các app này phím ⌘ được gửi đi như Ctrl (⌘C → Ctrl+C).
    var cmdAsCtrlApps: [String] = ["gravitational.teleport.connect"]
    /// Tự nhận trang điều khiển Windows của Teleport bản web (…/web/cluster/<cụm>/desktops/…) trong trình duyệt.
    var cmdAsCtrlTeleportWeb = true
    /// Tên miền trang web điều khiển máy từ xa do người dùng tự thêm (vd. "remote.congty.vn").
    var cmdAsCtrlSites: [String] = []

    /// URL này có phải trang điều khiển máy Windows từ xa không (→ ⌘ gửi đi như Ctrl).
    func isRemoteDesktop(url: String?) -> Bool {
        guard let url = url else { return false }
        if cmdAsCtrlTeleportWeb {
            let path = (URLComponents(string: url)?.path ?? "").lowercased()
            if path.contains("/web/cluster/") && path.contains("/desktops/") { return true }
        }
        guard !cmdAsCtrlSites.isEmpty, let host = SiteTracker.siteKey(url, includePath: false) else { return false }
        return cmdAsCtrlSites.contains(host)
    }

    var hotkey = Hotkey()
    var beepOnSwitch = false
    /// Hiện thêm tên kiểu gõ (Telex/VNI) cạnh chữ V trên menu bar.
    var showMethodInMenuBar = false

    var fixBrowserAutocomplete = true
    var sendKeyStepByStep = false
    var restoreOnEsc = false
    var ctrlTempSpellOff = true
    var optionTempEnglish = false
    /// Ghi nhật ký gỡ lỗi từng phím vào ~/Library/Logs/Candy/keys.log (mã phím + kết quả xử lý — từ mã phím suy ra được nội dung đã gõ, chỉ bật khi cần gỡ lỗi).
    var debugLog = false

    var engineConfig: EngineConfig {
        var c = EngineConfig()
        c.method = method; c.codeTable = codeTable
        c.spellCheck = spellCheck; c.autoRestore = autoRestore
        c.modernTone = modernTone; c.freeMarking = freeMarking
        c.allowZWJF = allowZWJF; c.quickStart = quickStart; c.quickEnd = quickEnd
        c.autoCapitalize = autoCapitalize
        c.macroEnabled = macroEnabled; c.macroAutoCaps = macroAutoCaps
        return c
    }

    var macroTable: [String: String] {
        var d: [String: String] = [:]
        for m in macros where !m.key.isEmpty && !m.value.isEmpty { d[m.key] = m.value }
        return d
    }
}

final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()
    private static let key = "prefs.v1"

    @Published var prefs: Prefs {
        didSet { if prefs != oldValue { save() } }
    }

    private init() { prefs = SettingsStore.load() }

    /// Đọc cấu hình; khoá nào thiếu (bản cũ hơn) thì lấy giá trị mặc định.
    private static func load() -> Prefs {
        let def = Prefs()
        guard let data = UserDefaults.standard.data(forKey: key),
              let stored = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let defData = try? JSONEncoder().encode(def),
              var merged = (try? JSONSerialization.jsonObject(with: defData)) as? [String: Any]
        else { return def }
        for (k, v) in stored { merged[k] = v }
        guard let mergedData = try? JSONSerialization.data(withJSONObject: merged),
              let p = try? JSONDecoder().decode(Prefs.self, from: mergedData)
        else { return def }
        return p
    }

    private func save() {
        if let data = try? JSONEncoder().encode(prefs) {
            UserDefaults.standard.set(data, forKey: SettingsStore.key)
        }
    }
}

extension InputMethod {
    var title: String {
        switch self {
        case .telex: return "Telex"
        case .vni: return "VNI"
        case .simpleTelex: return "Telex đơn giản"
        }
    }
}

extension InputMethod {
    /// Tên ngắn hiện trên menu bar.
    var shortTitle: String {
        switch self {
        case .telex: return "Telex"
        case .vni: return "VNI"
        case .simpleTelex: return "Telex ĐG"
        }
    }
}

extension CodeTable {
    var title: String {
        switch self {
        case .unicode: return "Unicode (dựng sẵn)"
        case .unicodeCompound: return "Unicode tổ hợp"
        case .tcvn3: return "TCVN3 (ABC)"
        case .vniWindows: return "VNI Windows"
        }
    }
}

// MARK: - Thông tin phiên bản

enum AppInfo {
    private static let info = Bundle.main.infoDictionary
    /// "1.2.0" — CFBundleShortVersionString của bundle đang chạy.
    static let version = info?["CFBundleShortVersionString"] as? String ?? "?"
    /// Số build — CFBundleVersion.
    static let build = info?["CFBundleVersion"] as? String ?? "?"
    static let bundleID = Bundle.main.bundleIdentifier ?? "?"
    static let path = Bundle.main.bundlePath
    static let repoURL = "https://github.com/dinhchuong7913/candy"

    /// Thời điểm build (ngày sửa của file thực thi) — để biết bản đang chạy có phải bản vừa build không.
    static let buildDate: String = {
        guard let exe = Bundle.main.executablePath,
              let date = (try? FileManager.default.attributesOfItem(atPath: exe))?[.modificationDate] as? Date else { return "?" }
        let f = DateFormatter()
        f.locale = Locale(identifier: "vi_VN")
        f.dateFormat = "dd/MM/yyyy HH:mm"
        return f.string(from: date)
    }()

    static let system: String = {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }()

    /// Gộp lại để chép gửi khi báo lỗi.
    static let summary = "Candy \(version) (\(build)) — build \(buildDate) — \(system)"
}
