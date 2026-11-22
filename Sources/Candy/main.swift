import Cocoa

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // chỉ hiện trên menu bar

// Tự kiểm tra gõ phím đầu-cuối: Candy --typing-test <file kết quả>   (xem TypingTest.swift)
if let i = CommandLine.arguments.firstIndex(of: "--typing-test"), i + 1 < CommandLine.arguments.count {
    let path = CommandLine.arguments[i + 1]
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { TypingTest.shared.run(output: path) }
}
app.run()
