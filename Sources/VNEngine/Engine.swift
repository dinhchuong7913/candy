// Engine.swift — phiên gõ: nhận từng phím, trả về số lần xoá lùi + chuỗi cần gửi ra màn hình.

public final class Engine {
    /// Kết quả xử lý một phím.
    public struct Output: Equatable, Sendable {
        /// true: nuốt phím gốc (ta tự gửi ký tự). false: gửi `backspaces`/`text` (nếu có) rồi cho phím gốc đi tiếp.
        public var consume = false
        public var backspaces = 0
        public var text = ""
        public static let pass = Output()
        public var isPass: Bool { !consume && backspaces == 0 && text.isEmpty }
    }

    public var config = EngineConfig() { didSet { if config.method != oldValue.method || config.codeTable != oldValue.codeTable { reset() } } }
    /// Bảng gõ tắt: từ tắt → nội dung.
    public var macros: [String: String] = [:] { didSet { rebuildMacroIndex() } }
    /// true: ứng dụng đích xoá cả cụm ký tự tổ hợp bằng một lần xoá lùi (app Cocoa của Apple).
    public var clusterBackspace = false

    private var word = Word()
    /// Phần đã gõ kể từ khoảng trắng gần nhất, trước từ hiện tại (để so khớp gõ tắt có dấu câu).
    private var committed = ""
    /// Các từ trước đó (cách nhau bởi dấu cách) — để xoá lùi về vẫn sửa dấu được.
    private var history: [(word: Word, spaces: Int)] = []
    private var capitalizeNext = false
    private var sentenceEnd = false
    private var tempSpellOff = false
    private var tempEnglish = false
    private var macroIndex: [String: String] = [:]

    public init() {}

    // MARK: - API

    /// Xoá toàn bộ trạng thái (đổi cửa sổ, click chuột, phím di chuyển…).
    public func reset() {
        word = Word(); committed = ""; history.removeAll()
        capitalizeNext = false; sentenceEnd = false
        tempSpellOff = false; tempEnglish = false
    }

    /// Tạm tắt kiểm tra chính tả cho từ đang gõ.
    public func disableSpellCheckForCurrentWord() { tempSpellOff = true }
    /// Tạm gõ tiếng Anh cho từ đang gõ.
    public func disableVietnameseForCurrentWord() { tempEnglish = true; word.literal = true }

    public var hasPendingWord: Bool { !word.isEmpty }

    /// Xử lý một ký tự in được (kể cả dấu cách, "\n", "\t").
    public func handleChar(_ c: Character, vietnamese: Bool) -> Output {
        let isLetter = c.isASCII && c.isLetter
        if vietnamese && !tempEnglish {
            if isLetter || Word.isMethodKey(c, method: config.method) {
                var ch = c
                if config.autoCapitalize && capitalizeNext && word.isEmpty && isLetter && c.isLowercase {
                    ch = Character(c.uppercased())
                }
                let old = units(word)
                var w = word
                if w.feed(ch, cfg: config, spell: spellActive) {
                    word = w
                    capitalizeNext = false; sentenceEnd = false
                    return diff(old: old, new: units(word), typed: c)
                }
            }
            return handleBreak(c, vietnamese: true)
        }
        if isLetter {
            word.literal = true
            _ = word.feed(c, cfg: config, spell: false)
            capitalizeNext = false; sentenceEnd = false
            return .pass
        }
        return handleBreak(c, vietnamese: false)
    }

    public func handleBackspace() -> Output {
        if !word.isEmpty {
            let old = units(word)
            word.removeLast(method: config.method, modern: config.modernTone)
            let new = units(word)
            reviveLiteral(shown: new)
            let p = commonPrefix(old, new)
            let bs = old.count - p
            let text = new[p...].joined()
            if bs == 1 && text.isEmpty { return .pass }
            return Output(consume: true, backspaces: bs, text: text)
        }
        if !committed.isEmpty {
            committed = ""
        } else if let last = history.last {
            if last.spaces > 1 { history[history.count - 1].spaces -= 1 } else { word = history.removeLast().word }
        }
        return .pass
    }

    /// Khôi phục phím gốc của từ đang gõ (phím ESC). nil nếu không có gì để khôi phục.
    public func restoreRawKeys() -> Output? {
        guard !word.isEmpty, !word.literal else { return nil }
        let raw = word.rawString
        guard raw != word.unicodeText(cfg: config) else { return nil }
        let out = Output(consume: true, backspaces: units(word).count, text: raw)
        word = literalWord(word.raw)
        return out
    }

    // MARK: - Nội bộ

    private var spellActive: Bool { config.spellCheck && !tempSpellOff }

    private static let macroTriggers = Set<Character>(" \n\t,.;:!?)")

    private func handleBreak(_ c: Character, vietnamese: Bool) -> Output {
        var out = Output()
        let isSpace = c == " " || c == "\n" || c == "\t"
        var shown = word.unicodeText(cfg: config)
        var macroDone = false

        if config.macroEnabled, Engine.macroTriggers.contains(c), !(committed.isEmpty && word.isEmpty),
           let exp = lookupMacro(committed + shown) ?? lookupMacro(committed + word.rawString) {
            out.backspaces = unitCount(committed) + units(word).count
            out.text = Converter.encode(exp, to: config.codeTable)
            shown = exp
            committed = ""
            word = Word()
            macroDone = true
        } else if vietnamese, config.autoRestore, spellActive, !word.isEmpty, !word.literal,
                  word.rawString != shown, !word.isValid(strict: true, cfg: config) {
            out.backspaces = units(word).count
            out.text = word.rawString
            word = literalWord(word.raw)
            shown = out.text
        }

        if isSpace {
            if c == " " && !word.isEmpty && !macroDone {
                history.append((word, 1))
                if history.count > 32 { history.removeFirst() }
            } else if c == " " && word.isEmpty && committed.isEmpty && !history.isEmpty && !macroDone {
                history[history.count - 1].spaces += 1
            } else {
                history.removeAll()
            }
            committed = ""
            if config.autoCapitalize && (c == "\n" || sentenceEnd) { capitalizeNext = true }
            sentenceEnd = false
        } else {
            committed += shown
            committed.append(c)
            history.removeAll()
            sentenceEnd = c == "." || c == "!" || c == "?"
            capitalizeNext = false
        }
        word = Word()
        tempSpellOff = false
        tempEnglish = false
        return out
    }

    /// Từ đang ở dạng literal (đã hoàn tác dấu / đã bị khôi phục phím gốc) mà người dùng xoá lùi để gõ lại: nếu phần còn
    /// lại gõ lại từ đầu vẫn cho đúng những gì đang hiện trên màn hình thì cho từ "sống lại" để bỏ dấu được tiếp
    /// ("texx" → xoá "x" → gõ "s" phải ra "té", không kẹt ở "tes").
    private func reviveLiteral(shown: [String]) {
        guard word.literal, !tempEnglish, !word.isEmpty else { return }
        var fresh = Word()
        for l in word.letters {
            let key = l.upper ? Character(String(l.base).uppercased()) : l.base
            guard fresh.feed(key, cfg: config, spell: spellActive) else { return }
        }
        guard !fresh.literal else { return }
        let again = units(fresh)
        guard again.count == shown.count, commonPrefix(again, shown) == shown.count else { return }
        word = fresh
    }

    private func literalWord(_ raw: [Character]) -> Word {
        var w = Word()
        w.literal = true
        w.raw = raw
        w.letters = raw.map { Letter(base: $0, upper: false) }
        return w
    }

    /// Đơn vị xoá lùi của từ: theo từng chữ (cluster) hoặc từng scalar.
    private func units(_ w: Word) -> [String] {
        let letters = w.render(cfg: config)
        if config.codeTable == .unicode || (clusterBackspace && config.codeTable == .unicodeCompound) { return letters }
        var out: [String] = []
        for l in letters { for s in l.unicodeScalars { out.append(String(Character(s))) } }
        return out
    }

    private func unitCount(_ text: String) -> Int {
        if config.codeTable == .unicode || (clusterBackspace && config.codeTable == .unicodeCompound) { return text.count }
        return Converter.encode(text, to: config.codeTable).unicodeScalars.count
    }

    private func commonPrefix(_ a: [String], _ b: [String]) -> Int {
        var p = 0
        let n = min(a.count, b.count)
        // So sánh theo scalar (String == dùng tương đương chuẩn tắc, không phù hợp ở đây).
        while p < n && a[p].unicodeScalars.elementsEqual(b[p].unicodeScalars) { p += 1 }
        return p
    }

    private func diff(old: [String], new: [String], typed: Character) -> Output {
        let p = commonPrefix(old, new)
        let bs = old.count - p
        let text = new[p...].joined()
        if bs == 0 && text.unicodeScalars.elementsEqual(String(typed).unicodeScalars) { return .pass }
        return Output(consume: true, backspaces: bs, text: text)
    }

    private func rebuildMacroIndex() {
        macroIndex.removeAll()
        for (k, v) in macros where !k.isEmpty { macroIndex[k.lowercased()] = v }
    }

    private func lookupMacro(_ token: String) -> String? {
        guard !token.isEmpty else { return nil }
        if let v = macros[token] { return v }
        guard config.macroAutoCaps, let v = macroIndex[token.lowercased()], macros[token.lowercased()] != nil else { return nil }
        let letters = token.filter { $0.isLetter }
        guard let first = letters.first, first.isUppercase else { return nil }
        if letters.count > 1 && letters.allSatisfy({ $0.isUppercase }) { return v.uppercased() }
        guard let f = v.first else { return v }
        return f.uppercased() + v.dropFirst()
    }
}
