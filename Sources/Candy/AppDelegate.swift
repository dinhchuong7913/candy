// AppDelegate.swift — biểu tượng menu bar, menu nhanh, xin quyền Accessibility, cửa sổ cài đặt.
import Cocoa
import Carbon
import Combine
import SwiftUI
import VNEngine

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = SettingsStore.shared
    private var statusItem: NSStatusItem!
    private var settingsWindow: NSWindow?
    private var permissionTimer: Timer?
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        refreshIcon(store.prefs)

        store.$prefs
            .receive(on: RunLoop.main)
            .sink { [weak self] p in self?.refreshIcon(p) }
            .store(in: &cancellables)

        InputController.shared.onStatusChange = { [weak self] in
            guard let self = self else { return }
            self.refreshIcon(self.store.prefs)
        }
        requestPermissionAndStart()
    }

    // MARK: - Quyền Accessibility

    private func requestPermissionAndStart() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options) && InputController.shared.start() {
            refreshIcon(store.prefs)
            return
        }
        // Chờ người dùng bật quyền trong System Settings → Privacy & Security → Accessibility.
        permissionTimer = Timer.scheduledTimer(timeInterval: 1.5, target: self, selector: #selector(checkPermission),
                                               userInfo: nil, repeats: true)
    }

    @objc private func checkPermission() {
        guard AXIsProcessTrusted(), InputController.shared.start() else { return }
        permissionTimer?.invalidate()
        permissionTimer = nil
        refreshIcon(store.prefs)
    }

    // MARK: - Menu bar

    private func refreshIcon(_ p: Prefs) {
        guard let button = statusItem?.button else { return }
        let running = InputController.shared.isRunning
        let foreign = InputController.shared.foreignInputMethod
        // Icon menu bar: chỉ một chữ — V (tiếng Việt), E (tiếng Anh) hoặc ! (chưa có quyền / đang phải đứng ngoài).
        button.image = StatusIcon.image(letter: !running || foreign != nil ? "!" : (p.vietnamese ? "V" : "E"))
        // Tuỳ chọn: thêm tên kiểu gõ khi đang gõ tiếng Việt (Cài đặt → Chung, mặc định tắt).
        let showMethod = running && p.vietnamese && p.showMethodInMenuBar
        button.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        button.title = showMethod ? " " + p.method.shortTitle : ""
        button.imagePosition = showMethod ? .imageLeft : .imageOnly
        button.toolTip = !running
            ? "Candy chưa có quyền Accessibility"
            : foreign != nil ? "Bộ gõ «\(foreign!)» của macOS đang bật — Candy tạm nghỉ để khỏi xung đột. Hãy chuyển bàn phím hệ thống về ABC."
            : "Candy — \(p.vietnamese ? "Tiếng Việt" : "English") · \(p.method.title) · \(p.hotkey.display) để chuyển"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        let p = store.prefs
        menu.removeAllItems()

        if !InputController.shared.isRunning {
            menu.addItem(item("Cấp quyền Accessibility…", #selector(openAccessibilitySettings)))
            menu.addItem(.separator())
        } else if let foreign = InputController.shared.foreignInputMethod {
            for line in ["Bộ gõ «\(foreign)» của macOS đang bật — Candy tạm nghỉ để khỏi xung đột",
                         "Chuyển bàn phím hệ thống về ABC (hoặc gỡ bộ gõ đó) để dùng Candy"] {
                let warn = NSMenuItem(title: line, action: nil, keyEquivalent: "")
                warn.isEnabled = false
                menu.addItem(warn)
            }
            menu.addItem(.separator())
        } else if IsSecureEventInputEnabled() {
            let warn = NSMenuItem(title: "Secure Input đang bật (ô mật khẩu) — tạm thời không gõ được tiếng Việt", action: nil, keyEquivalent: "")
            warn.isEnabled = false
            menu.addItem(warn)
            menu.addItem(.separator())
        }

        menu.addItem(item("Gõ tiếng Việt  (\(p.hotkey.display))", #selector(toggleVietnamese), on: p.vietnamese))
        menu.addItem(.separator())

        let methodHeader = NSMenuItem(title: "Kiểu gõ", action: nil, keyEquivalent: "")
        methodHeader.isEnabled = false
        menu.addItem(methodHeader)
        for m in InputMethod.allCases {
            menu.addItem(item(m.title, #selector(selectMethod(_:)), on: p.method == m, tag: m.rawValue, indent: 1))
        }

        let tableItem = NSMenuItem(title: "Bảng mã", action: nil, keyEquivalent: "")
        let tableMenu = NSMenu()
        for t in CodeTable.allCases {
            tableMenu.addItem(item(t.title, #selector(selectTable(_:)), on: p.codeTable == t, tag: t.rawValue))
        }
        tableItem.submenu = tableMenu
        menu.addItem(tableItem)
        menu.addItem(.separator())

        menu.addItem(item("Kiểm tra chính tả", #selector(toggleSpellCheck), on: p.spellCheck))
        menu.addItem(item("Tự khôi phục từ tiếng Anh", #selector(toggleAutoRestore), on: p.autoRestore))
        menu.addItem(item("Gõ tắt", #selector(toggleMacro), on: p.macroEnabled))
        menu.addItem(item("Nhớ Việt/Anh theo ứng dụng", #selector(toggleSmartSwitch), on: p.smartSwitch))
        let siteItem = item("Nhớ theo trang web trong trình duyệt", #selector(toggleSiteSwitch), on: p.siteSwitch && p.smartSwitch, indent: 1)
        if !p.smartSwitch { siteItem.action = nil }
        menu.addItem(siteItem)
        let tracker = InputController.shared.sites
        if tracker.browserActive {
            var text = "Không đọc được URL của tab này"
            if let site = tracker.currentSite {
                if let saved = p.siteModes[site] {
                    text = "Trang: \(site) — đang nhớ \(saved ? "Tiếng Việt" : "English")"
                } else {
                    text = "Trang: \(site) — chưa nhớ"
                }
            }
            let info = NSMenuItem(title: text, action: nil, keyEquivalent: "")
            info.isEnabled = false
            info.indentationLevel = 1
            menu.addItem(info)
        }

        if let host = tracker.currentURL.flatMap({ SiteTracker.siteKey($0, includePath: false) }) {
            let listed = p.cmdAsCtrlSites.contains(host)
            if !listed && p.isRemoteDesktop(url: tracker.currentURL) {
                let info = NSMenuItem(title: "Trang Teleport desktop — ⌘ đang gửi thành Ctrl", action: nil, keyEquivalent: "")
                info.isEnabled = false
                menu.addItem(info)
            } else {
                menu.addItem(item("Đổi ⌘ thành Ctrl trong trang \(host) (điều khiển Windows)", #selector(toggleCmdAsCtrlSite), on: listed))
            }
        }

        let front = InputController.shared.frontBundleID
        if !front.isEmpty && front != Bundle.main.bundleIdentifier {
            let name = NSWorkspace.shared.frontmostApplication?.localizedName ?? front
            menu.addItem(item("Luôn gõ tiếng Anh trong \(name)", #selector(toggleExcludeFrontApp), on: p.excludedApps.contains(front)))
            menu.addItem(item("Đổi ⌘ thành Ctrl trong \(name) (điều khiển Windows)", #selector(toggleCmdAsCtrlFrontApp),
                              on: p.cmdAsCtrlApps.contains(front)))
        }
        menu.addItem(.separator())

        menu.addItem(item("Chuyển mã clipboard…", #selector(openConverter)))
        menu.addItem(item("Ghi nhật ký gõ phím (gỡ lỗi)", #selector(toggleDebugLog), on: p.debugLog))
        menu.addItem(item("Cài đặt…", #selector(showCandySettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(item("Thoát Candy", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ action: Selector, on: Bool = false, tag: Int = 0, indent: Int = 0, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        i.state = on ? .on : .off
        i.tag = tag
        i.indentationLevel = indent
        return i
    }

    // MARK: - Hành động

    @objc private func toggleVietnamese() { InputController.shared.toggleVietnamese() }

    @objc private func selectMethod(_ sender: NSMenuItem) {
        if let m = InputMethod(rawValue: sender.tag) { store.prefs.method = m }
    }

    @objc private func selectTable(_ sender: NSMenuItem) {
        if let t = CodeTable(rawValue: sender.tag) { store.prefs.codeTable = t }
    }

    @objc private func toggleSpellCheck() { store.prefs.spellCheck.toggle() }
    @objc private func toggleAutoRestore() { store.prefs.autoRestore.toggle() }
    @objc private func toggleMacro() { store.prefs.macroEnabled.toggle() }
    @objc private func toggleSmartSwitch() { store.prefs.smartSwitch.toggle() }
    @objc private func toggleSiteSwitch() { store.prefs.siteSwitch.toggle() }
    @objc private func toggleDebugLog() { store.prefs.debugLog.toggle() }

    @objc private func toggleCmdAsCtrlSite() {
        guard let host = InputController.shared.sites.currentURL.flatMap({ SiteTracker.siteKey($0, includePath: false) }) else { return }
        if let idx = store.prefs.cmdAsCtrlSites.firstIndex(of: host) {
            store.prefs.cmdAsCtrlSites.remove(at: idx)
        } else {
            store.prefs.cmdAsCtrlSites.append(host)
        }
    }

    @objc private func toggleCmdAsCtrlFrontApp() {
        let id = InputController.shared.frontBundleID
        guard !id.isEmpty else { return }
        if let idx = store.prefs.cmdAsCtrlApps.firstIndex(of: id) {
            store.prefs.cmdAsCtrlApps.remove(at: idx)
        } else {
            store.prefs.cmdAsCtrlApps.append(id)
        }
    }

    @objc private func toggleExcludeFrontApp() {
        let id = InputController.shared.frontBundleID
        guard !id.isEmpty else { return }
        if let idx = store.prefs.excludedApps.firstIndex(of: id) {
            store.prefs.excludedApps.remove(at: idx)
        } else {
            store.prefs.excludedApps.append(id)
        }
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openConverter() {
        UIState.shared.tab = .convert
        showSettingsWindow()
    }

    /// Không đặt tên `openSettings`: macOS mới tự gắn icon bánh răng cho mục menu có action tên đó.
    @objc private func showCandySettings() {
        showSettingsWindow()
    }

    private func showSettingsWindow() {
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView())
            let w = NSWindow(contentViewController: host)
            w.title = "Candy"
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
