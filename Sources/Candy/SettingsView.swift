// SettingsView.swift — cửa sổ cài đặt (SwiftUI).
import SwiftUI
import AppKit
import ServiceManagement
import UniformTypeIdentifiers
import VNEngine

enum SettingsTab: Hashable { case general, typing, macro, apps, sites, convert, about, version }

/// Trạng thái giao diện của cửa sổ cài đặt.
/// Không dùng `@State`: với SDK macOS mới, `@State` là macro cần plugin SwiftUIMacros — plugin này chỉ có trong Xcode,
/// không có trong Command Line Tools. `@Published` + `@ObservedObject` thì build được ở cả hai.
final class UIState: ObservableObject {
    static let shared = UIState()
    @Published var tab: SettingsTab = .general
    // Chung
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var launchError = ""
    // Gõ tắt
    @Published var macroMessage = ""
    // Trang web
    @Published var newSite = ""
    @Published var newMode = false
    // Chuyển mã
    @Published var convertFrom: CodeTable = .tcvn3
    @Published var convertTo: CodeTable = .unicode
    @Published var caseMode = 0          // 0 giữ nguyên, 1 HOA, 2 thường
    @Published var stripMarks = false
    @Published var convertInput = ""
    @Published var convertOutput = ""
    @Published var convertMessage = ""
}

struct SettingsView: View {
    @ObservedObject private var store = SettingsStore.shared
    @ObservedObject private var ui = UIState.shared

    var body: some View {
        TabView(selection: $ui.tab) {
            GeneralTab(prefs: $store.prefs)
                .tabItem { Label("Chung", systemImage: "keyboard") }.tag(SettingsTab.general)
            TypingTab(prefs: $store.prefs)
                .tabItem { Label("Gõ phím", systemImage: "character.cursor.ibeam") }.tag(SettingsTab.typing)
            MacroTab(prefs: $store.prefs)
                .tabItem { Label("Gõ tắt", systemImage: "text.badge.plus") }.tag(SettingsTab.macro)
            AppsTab(prefs: $store.prefs)
                .tabItem { Label("Ứng dụng", systemImage: "macwindow") }.tag(SettingsTab.apps)
            SitesTab(prefs: $store.prefs)
                .tabItem { Label("Trang web", systemImage: "globe") }.tag(SettingsTab.sites)
            ConvertTab()
                .tabItem { Label("Chuyển mã", systemImage: "arrow.left.arrow.right") }.tag(SettingsTab.convert)
            AboutTab()
                .tabItem { Label("Hướng dẫn", systemImage: "questionmark.circle") }.tag(SettingsTab.about)
            VersionTab()
                .tabItem { Label("Phiên bản", systemImage: "info.circle") }.tag(SettingsTab.version)
        }
        .padding(12)
        .frame(width: 700, height: 580)
    }
}

/// Công tắc kèm dòng giải thích.
struct OptionToggle: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

// MARK: - Chung

struct GeneralTab: View {
    @ObservedObject private var ui = UIState.shared
    @Binding var prefs: Prefs

    var body: some View {
        Form {
            Section("Kiểu gõ & bảng mã") {
                Toggle("Gõ tiếng Việt", isOn: $prefs.vietnamese)
                Picker("Kiểu gõ", selection: $prefs.method) {
                    ForEach(InputMethod.allCases, id: \.self) { m in Text(m.title).tag(m) }
                }
                Picker("Bảng mã", selection: $prefs.codeTable) {
                    ForEach(CodeTable.allCases, id: \.self) { t in Text(t.title).tag(t) }
                }
            }
            Section("Phím chuyển Việt/Anh") {
                HStack(spacing: 14) {
                    Toggle("⌃ Control", isOn: $prefs.hotkey.control).fixedSize()
                    Toggle("⌥ Option", isOn: $prefs.hotkey.option).fixedSize()
                    Toggle("⇧ Shift", isOn: $prefs.hotkey.shift).fixedSize()
                    Toggle("⌘ Command", isOn: $prefs.hotkey.command).fixedSize()
                    Spacer(minLength: 8)
                    Text("Phím").fixedSize()
                    // Nhãn của TextField trong Form bị ép vào khung hẹp nên rớt dòng → ẩn nhãn, dùng Text riêng ở trên.
                    TextField("", text: Binding(
                        get: { prefs.hotkey.key },
                        set: { prefs.hotkey.key = String($0.suffix(1)).lowercased() }))
                        .labelsHidden()
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 44)
                }
                .toggleStyle(.checkbox)
                Text("Để trống ô phím nếu chỉ dùng phím bổ trợ (vd. ⌃⇧). Hiện tại: \(prefs.hotkey.display)")
                    .font(.caption).foregroundColor(.secondary)
                Toggle("Phát tiếng bíp khi chuyển", isOn: $prefs.beepOnSwitch)
            }
            Section("Menu bar") {
                OptionToggle(title: "Hiện thêm kiểu gõ cạnh icon",
                             detail: "Mặc định menu bar chỉ hiện V (tiếng Việt) hoặc E (tiếng Anh). Bật để thành “V Telex” / “V VNI”.",
                             isOn: $prefs.showMethodInMenuBar)
            }
            Section("Hệ thống") {
                Toggle("Khởi động cùng macOS", isOn: Binding(
                    get: { ui.launchAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            ui.launchAtLogin = on
                            ui.launchError = ""
                        } catch {
                            ui.launchError = error.localizedDescription
                        }
                    }))
                if !ui.launchError.isEmpty {
                    Text(ui.launchError).font(.caption).foregroundColor(.red)
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Gõ phím

struct TypingTab: View {
    @Binding var prefs: Prefs

    var body: some View {
        Form {
            Section("Chính tả") {
                OptionToggle(title: "Kiểm tra chính tả",
                             detail: "Không bỏ dấu vào chuỗi không thể là tiếng Việt.", isOn: $prefs.spellCheck)
                OptionToggle(title: "Tự khôi phục phím gốc với từ sai",
                             detail: "Hết từ mà không phải tiếng Việt thì trả lại đúng phím đã gõ (user, what, Windows…).",
                             isOn: $prefs.autoRestore)
                    .disabled(!prefs.spellCheck)
                OptionToggle(title: "Nhấn ⌃ Control để tạm tắt chính tả",
                             detail: "Áp dụng cho từ đang gõ — dùng khi cần gõ tên riêng, từ lạ.", isOn: $prefs.ctrlTempSpellOff)
                OptionToggle(title: "Nhấn ⌥ Option để tạm gõ tiếng Anh",
                             detail: "Áp dụng cho từ đang gõ, hết từ tự quay lại tiếng Việt.", isOn: $prefs.optionTempEnglish)
                OptionToggle(title: "Khôi phục phím gốc bằng ESC",
                             detail: "Tắt nếu bạn dùng Vim hoặc app dùng ESC nhiều.", isOn: $prefs.restoreOnEsc)
            }
            Section("Bỏ dấu") {
                OptionToggle(title: "Bỏ dấu kiểu mới (oà, uý)",
                             detail: "Tắt để dùng kiểu cũ (òa, úy).", isOn: $prefs.modernTone)
                OptionToggle(title: "Gõ tự do",
                             detail: "Cho gõ dấu mũ/móc/đ sau phụ âm cuối: duongw → dương, dungd → đung.", isOn: $prefs.freeMarking)
                OptionToggle(title: "Tự viết hoa đầu câu",
                             detail: "Sau dấu . ! ? hoặc xuống dòng.", isOn: $prefs.autoCapitalize)
            }
            Section("Phụ âm") {
                OptionToggle(title: "Cho phép z, w, j, f làm phụ âm đầu",
                             detail: "Coi các từ như “zá”, “fở” là hợp lệ, không khôi phục.", isOn: $prefs.allowZWJF)
                OptionToggle(title: "Gõ tắt phụ âm đầu", detail: "f → ph, j → gi, w → qu.", isOn: $prefs.quickStart)
                OptionToggle(title: "Gõ tắt phụ âm cuối", detail: "g → ng, h → nh, k → ch.", isOn: $prefs.quickEnd)
            }
            Section("Tương thích") {
                OptionToggle(title: "Sửa lỗi gợi ý trên trình duyệt, Excel",
                             detail: "Khắc phục lặp chữ/mất dấu ở thanh địa chỉ và ô có tự động gợi ý.",
                             isOn: $prefs.fixBrowserAutocomplete)
                OptionToggle(title: "Gửi từng ký tự",
                             detail: "Chậm hơn nhưng ổn định hơn với một số app (game, remote desktop).",
                             isOn: $prefs.sendKeyStepByStep)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Gõ tắt

struct MacroTab: View {
    @ObservedObject private var ui = UIState.shared
    @Binding var prefs: Prefs

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                Toggle("Bật gõ tắt", isOn: $prefs.macroEnabled)
                Toggle("Cả khi gõ tiếng Anh", isOn: $prefs.macroInEnglish)
                Toggle("Tự viết hoa theo từ tắt", isOn: $prefs.macroAutoCaps)
            }
            Text("Gõ từ tắt rồi nhấn dấu cách hoặc dấu câu. Vd: vn → Việt Nam, Vn → Việt Nam, VN → VIỆT NAM.")
                .font(.caption).foregroundColor(.secondary)

            List {
                ForEach($prefs.macros) { $m in
                    HStack {
                        TextField("từ tắt", text: $m.key)
                            .frame(width: 130)
                        Image(systemName: "arrow.right").foregroundColor(.secondary)
                        TextField("nội dung", text: $m.value)
                        Button {
                            let id = m.id
                            DispatchQueue.main.async { prefs.macros.removeAll { $0.id == id } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                    .textFieldStyle(.roundedBorder)
                }
            }
            .frame(minHeight: 300)

            HStack {
                Button("Thêm") { prefs.macros.append(MacroItem(key: "", value: "")) }
                Button("Nhập từ file…") { importMacros() }
                Button("Xuất ra file…") { exportMacros() }
                Spacer()
                Text(ui.macroMessage.isEmpty ? "\(prefs.macros.count) mục" : ui.macroMessage)
                    .font(.caption).foregroundColor(.secondary)
            }
        }
        .padding()
    }

    /// Định dạng mỗi dòng "từ_tắt:nội dung" (tương thích file gõ tắt của Unikey/EVKey).
    private func importMacros() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let text = (try? String(contentsOf: url, encoding: .utf8)) ?? (try? String(contentsOf: url, encoding: .utf16)) else {
            ui.macroMessage = "Không đọc được file"
            return
        }
        var existing = Set(prefs.macros.map { $0.key })
        var added = 0
        for line in text.split(whereSeparator: { $0.isNewline }) {
            if line.hasPrefix(";") || line.hasPrefix("#") { continue }
            guard let sep = line.firstIndex(of: ":") else { continue }
            let key = String(line[line.startIndex..<sep]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: sep)...])
            if key.isEmpty || value.isEmpty || existing.contains(key) { continue }
            prefs.macros.append(MacroItem(key: key, value: value))
            existing.insert(key)
            added += 1
        }
        ui.macroMessage = "Đã nhập \(added) mục"
    }

    private func exportMacros() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "candy-macros.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = prefs.macros.filter { !$0.key.isEmpty }.map { "\($0.key):\($0.value)" }.joined(separator: "\n") + "\n"
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            ui.macroMessage = "Đã xuất \(prefs.macros.count) mục"
        } catch {
            ui.macroMessage = error.localizedDescription
        }
    }
}

// MARK: - Ứng dụng

struct AppEntry: Identifiable, Hashable {
    let id: String      // bundle identifier
    let name: String
}

struct AppsTab: View {
    @Binding var prefs: Prefs

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OptionToggle(title: "Chuyển chế độ thông minh",
                         detail: "Nhớ trạng thái Việt/Anh riêng cho từng ứng dụng và tự chuyển khi đổi cửa sổ.",
                         isOn: $prefs.smartSwitch)
            HStack {
                Text("Đang nhớ \(prefs.appModes.count) ứng dụng").font(.caption).foregroundColor(.secondary)
                Button("Xoá bộ nhớ") { prefs.appModes.removeAll() }
                    .controlSize(.small)
                    .disabled(prefs.appModes.isEmpty)
            }
            Divider()
            Text("Ứng dụng loại trừ — luôn gõ tiếng Anh").font(.headline)
            List {
                ForEach(prefs.excludedApps, id: \.self) { id in
                    HStack {
                        Image(nsImage: AppsTab.icon(for: id)).resizable().frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(AppsTab.name(for: id))
                            Text(id).font(.caption).foregroundColor(.secondary)
                        }
                        Spacer()
                        Button {
                            DispatchQueue.main.async { prefs.excludedApps.removeAll { $0 == id } }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 260)
            HStack {
                Menu("Thêm ứng dụng đang chạy") {
                    ForEach(AppsTab.runningApps()) { app in
                        Button(app.name) { add(app.id) }
                    }
                }
                .frame(width: 220)
                Button("Chọn từ ổ đĩa…") { pickApp() }
                Spacer()
            }
        }
        .padding()
    }

    private func add(_ id: String) {
        if !id.isEmpty && !prefs.excludedApps.contains(id) { prefs.excludedApps.append(id) }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let id = Bundle(url: url)?.bundleIdentifier else { return }
        add(id)
    }

    static func runningApps() -> [AppEntry] {
        var seen = Set<String>()
        var out: [AppEntry] = []
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular {
            guard let id = app.bundleIdentifier, !seen.contains(id) else { continue }
            seen.insert(id)
            out.append(AppEntry(id: id, name: app.localizedName ?? id))
        }
        return out.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func name(for id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path)
    }

    static func icon(for id: String) -> NSImage {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
            return NSWorkspace.shared.icon(forFile: url.path)
        }
        return NSImage(systemSymbolName: "app", accessibilityDescription: nil) ?? NSImage()
    }
}

// MARK: - Trang web

struct SitesTab: View {
    @ObservedObject private var ui = UIState.shared
    @Binding var prefs: Prefs

    private var sortedSites: [String] { prefs.siteModes.keys.sorted() }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            OptionToggle(title: "Nhớ Việt/Anh theo trang web trong trình duyệt",
                         detail: "Mỗi lần chuyển Việt/Anh khi đang ở một trang, Candy nhớ cho trang đó và tự áp lại khi bạn quay về tab/trang đó. Trang chưa nhớ thì theo chế độ của trình duyệt.",
                         isOn: $prefs.siteSwitch)
                .disabled(!prefs.smartSwitch)
            if !prefs.smartSwitch {
                Text("Cần bật “Chuyển chế độ thông minh” ở tab Ứng dụng.").font(.caption).foregroundColor(.orange)
            }
            Picker("Nhớ theo", selection: $prefs.siteIncludePath) {
                Text("Tên miền (github.com)").tag(false)
                Text("Tên miền + đường dẫn (github.com/org/repo)").tag(true)
            }
            .frame(width: 430)
            OptionToggle(title: "Dùng AppleScript khi không đọc được URL",
                         detail: "Cần cho Chrome, Edge, Brave, Arc, Cốc Cốc… macOS sẽ hỏi quyền Automation một lần cho mỗi trình duyệt. Safari thường không cần.",
                         isOn: $prefs.siteUseAppleScript)
            Divider()
            Text("Trang đã nhớ").font(.headline)
            List {
                ForEach(sortedSites, id: \.self) { site in
                    HStack {
                        Text(site).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Picker("", selection: Binding(
                            get: { prefs.siteModes[site] ?? true },
                            set: { prefs.siteModes[site] = $0 })) {
                            Text("Tiếng Việt").tag(true)
                            Text("English").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 170)
                        Button {
                            DispatchQueue.main.async { prefs.siteModes.removeValue(forKey: site) }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
            .frame(minHeight: 200)
            HStack {
                TextField("vd. github.com hoặc dán cả URL", text: $ui.newSite)
                    .textFieldStyle(.roundedBorder)
                Picker("", selection: $ui.newMode) {
                    Text("Tiếng Việt").tag(true)
                    Text("English").tag(false)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                Button("Thêm") {
                    if let key = SiteTracker.siteKey(ui.newSite, includePath: prefs.siteIncludePath) {
                        prefs.siteModes[key] = ui.newMode
                        ui.newSite = ""
                    }
                }
                .disabled(SiteTracker.siteKey(ui.newSite, includePath: prefs.siteIncludePath) == nil)
                Button("Xoá hết") { prefs.siteModes.removeAll() }
                    .disabled(prefs.siteModes.isEmpty)
            }
        }
        .padding()
    }
}

// MARK: - Chuyển mã

struct ConvertTab: View {
    @ObservedObject private var ui = UIState.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Từ", selection: $ui.convertFrom) {
                    ForEach(CodeTable.allCases, id: \.self) { t in Text(t.title).tag(t) }
                }
                Button {
                    let t = ui.convertFrom
                    ui.convertFrom = ui.convertTo
                    ui.convertTo = t
                } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                Picker("Sang", selection: $ui.convertTo) {
                    ForEach(CodeTable.allCases, id: \.self) { t in Text(t.title).tag(t) }
                }
            }
            HStack(spacing: 16) {
                Picker("Chữ", selection: $ui.caseMode) {
                    Text("Giữ nguyên").tag(0)
                    Text("CHỮ HOA").tag(1)
                    Text("chữ thường").tag(2)
                }
                .frame(width: 220)
                Toggle("Bỏ dấu", isOn: $ui.stripMarks)
            }
            TextEditor(text: $ui.convertInput)
                .font(.body)
                .border(Color.secondary.opacity(0.3))
                .frame(minHeight: 150)
            HStack {
                Button("Dán") { ui.convertInput = NSPasteboard.general.string(forType: .string) ?? "" }
                Button("Chuyển") { ui.convertOutput = convert(ui.convertInput) }
                    .keyboardShortcut(.defaultAction)
                Button("Chuyển thẳng clipboard") { convertClipboard() }
                Spacer()
                Text(ui.convertMessage).font(.caption).foregroundColor(.secondary)
            }
            TextEditor(text: $ui.convertOutput)
                .font(.body)
                .border(Color.secondary.opacity(0.3))
                .frame(minHeight: 150)
            Button("Sao chép kết quả") {
                copy(ui.convertOutput)
                ui.convertMessage = "Đã sao chép"
            }
            .disabled(ui.convertOutput.isEmpty)
        }
        .padding()
    }

    private func convert(_ text: String) -> String {
        var s = Converter.decode(text, from: ui.convertFrom)
        if ui.stripMarks { s = Converter.removeMarks(s) }
        if ui.caseMode == 1 { s = s.uppercased() } else if ui.caseMode == 2 { s = s.lowercased() }
        return Converter.encode(s, to: ui.convertTo)
    }

    private func copy(_ text: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }

    private func convertClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            ui.convertMessage = "Clipboard không có văn bản"
            return
        }
        ui.convertInput = text
        ui.convertOutput = convert(text)
        copy(ui.convertOutput)
        ui.convertMessage = "Đã chuyển \(text.count) ký tự và chép lại vào clipboard"
    }
}

// MARK: - Hướng dẫn

struct AboutTab: View {
    private let rows: [(String, String, String)] = [
        ("Dấu sắc", "s", "1"), ("Dấu huyền", "f", "2"), ("Dấu hỏi", "r", "3"), ("Dấu ngã", "x", "4"),
        ("Dấu nặng", "j", "5"), ("Xoá dấu", "z", "0"), ("â ê ô", "aa ee oo", "a6 e6 o6"),
        ("ơ ư", "ow uw  hoặc  [ ]", "o7 u7"), ("ă", "aw", "a8"), ("đ", "dd", "d9"),
        ("Huỷ dấu vừa gõ", "gõ lặp phím: ass → as", "a11 → a1"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Candy").font(.title2).bold()
            Text("Bộ gõ tiếng Việt cho macOS (Apple Silicon). Cần quyền Accessibility để hoạt động.")
                .foregroundColor(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 28, verticalSpacing: 6) {
                GridRow {
                    Text("").gridColumnAlignment(.leading)
                    Text("Telex").bold()
                    Text("VNI").bold()
                }
                ForEach(0..<rows.count, id: \.self) { i in
                    GridRow {
                        Text(rows[i].0)
                        Text(rows[i].1).font(.system(.body, design: .monospaced))
                        Text(rows[i].2).font(.system(.body, design: .monospaced))
                    }
                }
            }
            Divider()
            Text("Mẹo").font(.headline)
            Text("• Xoá lùi về từ trước đó vẫn sửa dấu tiếp được (trong cùng một dòng gõ).\n• Nhấn ⌃ một lần để tạm tắt chính tả cho từ đang gõ.\n• Ô mật khẩu bật Secure Input nên bộ gõ tự ngừng — đây là cơ chế của macOS.\n• Không gõ được sau khi cập nhật app: xoá Candy khỏi danh sách Accessibility rồi thêm lại.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
        }
        .padding()
    }
}

// MARK: - Phiên bản

struct VersionTab: View {
    private let rows: [(String, String)] = [
        ("Phiên bản", AppInfo.version),
        ("Số build", AppInfo.build),
        ("Ngày build", AppInfo.buildDate),
        ("Bundle ID", AppInfo.bundleID),
        ("Đang chạy từ", AppInfo.path),
        ("Hệ điều hành", AppInfo.system),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Candy").font(.title).bold()
                    Text("Bộ gõ tiếng Việt cho macOS").foregroundColor(.secondary)
                }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                ForEach(0..<rows.count, id: \.self) { i in
                    GridRow {
                        Text(rows[i].0).foregroundColor(.secondary)
                        Text(rows[i].1).textSelection(.enabled)
                    }
                }
            }
            Divider()
            HStack {
                Button("Chép thông tin phiên bản") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(AppInfo.summary, forType: .string)
                }
                Button("Mở trang GitHub") {
                    if let url = URL(string: AppInfo.repoURL) { NSWorkspace.shared.open(url) }
                }
            }
            Spacer()
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
