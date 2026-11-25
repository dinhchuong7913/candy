// Word.swift — mô hình một âm tiết đang gõ: phân tích cấu trúc, kiểm tra chính tả,
// xử lý phím (Telex / VNI / Telex đơn giản), đặt dấu thanh và xuất ký tự.

public struct EngineConfig: Sendable {
    public var method: InputMethod = .telex
    public var codeTable: CodeTable = .unicode
    /// Kiểm tra chính tả: không bỏ dấu vào từ không thể là tiếng Việt.
    public var spellCheck = true
    /// Tự khôi phục phím gốc khi kết thúc từ mà từ không hợp lệ (vd. "user" không thành "ủe").
    public var autoRestore = true
    /// Bỏ dấu kiểu mới: oà, uý (tắt: òa, úy).
    public var modernTone = true
    /// Gõ tự do: cho phép gõ dấu mũ/móc/đ sau khi đã gõ phụ âm cuối (vd. "duongw", "dungd").
    public var freeMarking = true
    /// Cho phép z, w, j, f làm phụ âm đầu.
    public var allowZWJF = false
    /// Gõ tắt phụ âm đầu: f→ph, j→gi, w→qu.
    public var quickStart = false
    /// Gõ tắt phụ âm cuối: g→ng, h→nh, k→ch.
    public var quickEnd = false
    /// Tự viết hoa chữ đầu câu.
    public var autoCapitalize = false
    public var macroEnabled = true
    /// Tự đổi hoa/thường phần mở rộng theo cách gõ từ tắt (Vn → Việt Nam, VN → VIỆT NAM).
    public var macroAutoCaps = true
    public init() {}
}

struct Letter: Equatable {
    /// Chữ gốc viết thường (a-z, ă â ê ô ơ ư đ); ở chế độ literal có thể là ký tự bất kỳ.
    var base: Character
    var upper: Bool
    /// Phím đã sinh ra chữ này nếu khác mặc định (w→ư, [→ơ, ]→ư) — để hoàn tác.
    var origKey: Character? = nil
}

struct Word {
    var letters: [Letter] = []
    var tone = 0
    /// Chuỗi phím thật đã gõ — dùng để khôi phục.
    var raw: [Character] = []
    /// Ngừng biến đổi (sau khi hoàn tác dấu, hoặc từ gõ ở chế độ tiếng Anh).
    var literal = false

    var isEmpty: Bool { letters.isEmpty }
    var rawString: String { String(raw) }

    // MARK: - Phân tích cấu trúc

    /// Phụ âm đầu = [0, ns), nguyên âm = [ns, ne), phụ âm cuối = [ne, count).
    struct Parts { var ns: Int; var ne: Int; var ok: Bool }

    func parse() -> Parts {
        let n = letters.count
        var i = 0
        while i < n && !VN.isVowel(letters[i].base) { i += 1 }
        if i == 1 && i < n {
            // "qu" và "gi" + nguyên âm: u / i thuộc phụ âm đầu.
            if letters[0].base == "q" && letters[1].base == "u" {
                i = 2
            } else if letters[0].base == "g" && letters[1].base == "i" && n > 2 {
                let c = letters[2].base
                if VN.isVowel(c) && c != "i" && c != "y" { i = 2 }
            }
        }
        var j = i
        while j < n && VN.isVowel(letters[j].base) { j += 1 }
        var ok = true
        for k in 0..<n {
            let c = letters[k].base
            let isAlpha = (c >= "a" && c <= "z") || c == "đ" || VN.isVowel(c)
            if !isAlpha || (k >= j && VN.isVowel(c)) { ok = false; break }
        }
        return Parts(ns: i, ne: j, ok: ok)
    }

    private func text(_ r: Range<Int>) -> String { String(letters[r].map { $0.base }) }

    // MARK: - Kiểm tra chính tả

    static let initials: Set<String> = [
        "", "b", "c", "ch", "d", "đ", "g", "gh", "gi", "h", "k", "kh", "l", "m", "n", "ng", "ngh", "nh",
        "p", "ph", "qu", "r", "s", "t", "th", "tr", "v", "x",
    ]
    static let finals: Set<String> = ["", "c", "ch", "m", "n", "ng", "nh", "p", "t", "k"]
    static let stopFinals: Set<String> = ["c", "ch", "p", "t", "k"]

    /// Vần hợp lệ → 0: không được có phụ âm cuối, 1: tuỳ ý, 2: bắt buộc có.
    static let nuclei: [String: Int] = [
        "a": 1, "ă": 2, "â": 2, "e": 1, "ê": 1, "i": 1, "o": 1, "ô": 1, "ơ": 1, "u": 1, "ư": 1, "y": 1,
        "ai": 0, "ao": 0, "au": 0, "ay": 0, "âu": 0, "ây": 0, "eo": 0, "êu": 0, "ia": 0, "iu": 0,
        "iê": 2, "oa": 1, "oă": 2, "oe": 1, "oi": 0, "oo": 2, "ôi": 0, "ơi": 0, "ua": 0, "uâ": 2,
        "uê": 1, "ui": 0, "uô": 2, "uơ": 0, "uy": 1, "ưa": 0, "ưi": 0, "ưu": 0, "ươ": 2, "yê": 2,
        "iêu": 0, "oai": 0, "oao": 0, "oay": 0, "oeo": 0, "uây": 0, "uôi": 0, "uya": 0, "uyê": 2,
        "uyu": 0, "ươi": 0, "ươu": 0, "yêu": 0, "uêu": 0,
    ]
    /// Vần "đang gõ dở" (chưa thêm mũ/móc) — chỉ chấp nhận khi đang gõ, không tính là từ hoàn chỉnh.
    static let partialNuclei: [String: Int] = [
        "ie": 1, "ye": 1, "uo": 1, "ue": 1, "uye": 1, "ua": 1, "ưo": 1, "uu": 0,
        "ieu": 0, "yeu": 0, "uoi": 0, "uou": 0, "uay": 0,
    ]
    static let chNuclei: Set<String> = ["a", "ê", "i", "y", "oa", "uê", "uy"]

    /// strict = từ đã hoàn chỉnh và đúng chính tả; lenient = còn có thể trở thành từ tiếng Việt.
    func isValid(strict: Bool, cfg: EngineConfig) -> Bool {
        let p = parse()
        guard p.ok else { return false }
        if p.ne == p.ns { return strict && tone == 0 }   // chỉ có phụ âm: "đ", "đc"…
        let ini = text(0..<p.ns), nuc = text(p.ns..<p.ne), fin = text(p.ne..<letters.count)
        guard Word.initials.contains(ini) || (cfg.allowZWJF && ["z", "w", "j", "f"].contains(ini)) else { return false }
        guard Word.finals.contains(fin) else { return false }
        var policy: Int
        if strict {
            guard let v = Word.nuclei[nuc] else { return false }
            policy = v
        } else {
            guard let v = Word.partialNuclei[nuc] ?? Word.nuclei[nuc] else { return false }
            policy = v
        }
        if policy == 0 && !fin.isEmpty { return false }
        if strict && policy == 2 && fin.isEmpty { return false }
        if Word.stopFinals.contains(fin) && !(tone == 0 || tone == 1 || tone == 5) { return false }
        if strict && (fin == "ch" || fin == "nh") && !Word.chNuclei.contains(nuc) { return false }
        return true
    }

    // MARK: - Xử lý phím

    private enum Action {
        case tone(Int), clearTone
        case circumflex(Character?)          // nil = bất kỳ a/e/o (VNI 6)
        case horn(horn: Bool, breve: Bool)   // Telex w = cả hai; VNI 7 = móc; VNI 8 = trăng
        case dStroke
        case direct(Character)               // [ → ơ, ] → ư
        case none
    }

    private func action(for k: Character, method: InputMethod) -> Action {
        switch method {
        case .telex, .simpleTelex:
            switch k {
            case "s": return .tone(1)
            case "f": return .tone(2)
            case "r": return .tone(3)
            case "x": return .tone(4)
            case "j": return .tone(5)
            case "z": return .clearTone
            case "a", "e", "o": return .circumflex(k)
            case "w": return .horn(horn: true, breve: true)
            case "d": return .dStroke
            case "[", "{": return method == .telex ? .direct("ơ") : .none
            case "]", "}": return method == .telex ? .direct("ư") : .none
            default: return .none
            }
        case .vni:
            switch k {
            case "1": return .tone(1)
            case "2": return .tone(2)
            case "3": return .tone(3)
            case "4": return .tone(4)
            case "5": return .tone(5)
            case "0": return .clearTone
            case "6": return .circumflex(nil)
            case "7": return .horn(horn: true, breve: false)
            case "8": return .horn(horn: false, breve: true)
            case "9": return .dStroke
            default: return .none
            }
        }
    }

    /// Phím này có thể là phím chức năng của kiểu gõ (ngoài chữ cái) không?
    static func isMethodKey(_ c: Character, method: InputMethod) -> Bool {
        switch method {
        case .telex: return c == "[" || c == "]" || c == "{" || c == "}"
        case .simpleTelex: return false
        case .vni: return c >= "0" && c <= "9"
        }
    }

    /// Nạp một phím vào từ. Trả về false nếu phím không thuộc về từ (ký tự ngắt từ).
    mutating func feed(_ ch: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        let isLetter = ch.isASCII && ch.isLetter
        if literal {
            guard isLetter else { return false }
            raw.append(ch)
            letters.append(Letter(base: ch, upper: false))
            return true
        }
        let lower = Character(ch.lowercased())
        let up = ch.isUppercase || ch == "{" || ch == "}"
        var applied = false
        switch action(for: lower, method: cfg.method) {
        case .tone(let t): applied = applyTone(t, key: ch, cfg: cfg, spell: spell)
        case .clearTone:
            if tone != 0 && parse().ok { tone = 0; applied = true }
        case .circumflex(let target): applied = applyCircumflex(target, key: ch, cfg: cfg, spell: spell)
        case .horn(let h, let b):
            applied = applyHorn(horn: h, breve: b, key: ch, cfg: cfg, spell: spell)
            if !applied && cfg.method == .telex && lower == "w" && !(cfg.quickStart && letters.isEmpty) {
                applied = appendDirect("ư", upper: up, key: "w", cfg: cfg, spell: spell)
            }
        case .dStroke: applied = applyDStroke(key: ch, cfg: cfg, spell: spell)
        case .direct(let v):
            if let last = letters.last, last.origKey == lower || (last.origKey == "[" && lower == "{") || (last.origKey == "]" && lower == "}") {
                undo(replacingLastWith: ch)
                applied = true
            } else {
                applied = appendDirect(v, upper: up, key: (lower == "{" ? "[" : (lower == "}" ? "]" : lower)), cfg: cfg, spell: spell)
            }
        case .none: break
        }
        if applied { raw.append(ch); return true }
        guard isLetter else { return false }
        raw.append(ch)
        appendLetter(lower, upper: up, cfg: cfg)
        return true
    }

    private mutating func undo(replacingLastWith key: Character) {
        letters.removeLast()
        letters.append(Letter(base: key, upper: false))
        literal = true
    }

    private mutating func appendLiteralAndStop(_ key: Character) {
        letters.append(Letter(base: key, upper: false))
        literal = true
    }

    private mutating func appendDirect(_ v: Character, upper: Bool, key: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        let saved = letters
        letters.append(Letter(base: v, upper: upper, origKey: key))
        normalize()
        if spell && !isValid(strict: false, cfg: cfg) { letters = saved; return false }
        if !spell && !parse().ok { letters = saved; return false }
        return true
    }

    private mutating func appendLetter(_ lower: Character, upper: Bool, cfg: EngineConfig) {
        if cfg.quickStart && VN.isVowel(lower) && letters.count == 1 {
            let f = letters[0]
            let second: Character? = f.base == "f" ? "h" : (f.base == "j" ? "i" : (f.base == "w" ? "u" : nil))
            if let s = second {
                letters[0].base = f.base == "f" ? "p" : (f.base == "j" ? "g" : "q")
                letters.append(Letter(base: s, upper: f.upper && upper))
            }
        }
        if cfg.quickEnd && (lower == "g" || lower == "h" || lower == "k") {
            let p = parse()
            if p.ok && p.ne > p.ns && p.ne == letters.count {
                letters.append(Letter(base: lower == "k" ? "c" : "n", upper: upper))
                letters.append(Letter(base: lower == "g" ? "g" : "h", upper: upper))
                return
            }
        }
        letters.append(Letter(base: lower, upper: upper))
        normalize()
    }

    /// "ưo" / "uơ" + ký tự theo sau → "ươ" (tuwong → tương, thuowng → thương).
    private mutating func normalize() {
        let p = parse()
        guard p.ne - p.ns >= 2 else { return }
        for i in p.ns..<(p.ne - 1) {
            let a = letters[i].base, b = letters[i + 1].base
            if (a == "ư" && b == "o") || (a == "u" && b == "ơ"), i + 2 < letters.count {
                letters[i].base = "ư"
                letters[i + 1].base = "ơ"
            }
        }
    }

    private mutating func applyTone(_ t: Int, key: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        let p = parse()
        guard p.ok, p.ne > p.ns else { return false }
        if tone == t {                       // gõ lặp → hoàn tác: "ass" → "as"
            if spell && !isValid(strict: false, cfg: cfg) { return false }
            tone = 0
            appendLiteralAndStop(key)
            return true
        }
        let old = tone
        tone = t
        if spell && !isValid(strict: false, cfg: cfg) { tone = old; return false }
        return true
    }

    private mutating func applyCircumflex(_ target: Character?, key: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        let p = parse()
        guard p.ok, p.ne > p.ns else { return false }
        let hasFinal = p.ne < letters.count
        if hasFinal && !cfg.freeMarking { return false }
        func matches(_ plain: Character) -> Bool { target == nil || target == plain }
        let saved = letters
        // Ứng viên: nguyên âm trơn a/e/o (xét từ cuối); riêng ă + a → â.
        for i in stride(from: p.ne - 1, through: p.ns, by: -1) {
            let b = letters[i].base
            var newBase: Character? = nil
            if (b == "a" || b == "e" || b == "o") && matches(b) {
                newBase = b == "a" ? "â" : (b == "e" ? "ê" : "ô")
            } else if b == "ă" && matches("a") {
                newBase = "â"
            }
            guard let nb = newBase else { continue }
            letters[i].base = nb
            if !spell || isValid(strict: false, cfg: cfg) { return true }
            letters = saved
        }
        // Hoàn tác: "aaa" → "aa" (chỉ khi từ hiện tại còn hợp lệ, tránh "banana" → "banna")
        if spell && !isValid(strict: false, cfg: cfg) { return false }
        for i in stride(from: p.ne - 1, through: p.ns, by: -1) {
            let b = letters[i].base
            if (b == "â" || b == "ê" || b == "ô") && matches(VN.plain(b)) {
                letters[i].base = VN.plain(b)
                appendLiteralAndStop(key)
                return true
            }
        }
        return false
    }

    private mutating func applyHorn(horn: Bool, breve: Bool, key: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        let lower = Character(key.lowercased())
        if let last = letters.last, last.origKey == lower {      // "ww" → "w"
            undo(replacingLastWith: key)
            return true
        }
        let p = parse()
        guard p.ok, p.ne > p.ns else { return false }
        let hasFinal = p.ne < letters.count
        if hasFinal && !cfg.freeMarking { return false }
        let ini = text(0..<p.ns)

        let hornO: Character = "ơ", hornU: Character = "ư", breveA: Character = "ă"
        var candidates: [[(Int, Character)]] = []
        if horn {
            for i in p.ns..<(p.ne - 1) {
                let a = letters[i].base, b = letters[i + 1].base
                if (a == "u" || a == "ư") && b == "o" {
                    // "thuở", "huơ": giữ u; còn lại thành ươ luôn (normalize sẽ nâng cấp khi có ký tự theo sau).
                    let keepU = a == "u" && !hasFinal && i + 2 == p.ne && (ini == "h" || ini == "th")
                    candidates.append(keepU ? [(i + 1, hornO)] : [(i, hornU), (i + 1, hornO)])
                }
            }
        }
        if candidates.isEmpty {
            var iu: Int? = nil, ia: Int? = nil, io: Int? = nil
            for i in p.ns..<p.ne {
                switch letters[i].base {
                case "u": if iu == nil { iu = i }
                case "a": ia = i
                case "o": io = i
                default: break
                }
            }
            if horn, let u = iu, let a = ia, a == u + 1, !hasFinal, p.ne - p.ns == 2 {
                candidates.append([(u, hornU)])                  // ua + w → ưa
            }
            if breve, let a = ia { candidates.append([(a, breveA)]) }
            if horn, let u = iu { candidates.append([(u, hornU)]) }
            if horn, let o = io { candidates.append([(o, hornO)]) }
        }
        let saved = letters
        for c in candidates {
            for (i, b) in c { letters[i].base = b }
            normalize()
            if !spell || isValid(strict: false, cfg: cfg) { return true }
            letters = saved
        }
        // Hoàn tác: "aww" → "aw", "uoww" → "uow"
        if spell && !isValid(strict: false, cfg: cfg) { return false }
        var found = false
        for i in p.ns..<p.ne {
            let b = letters[i].base
            if (horn && (b == "ư" || b == "ơ")) || (breve && b == "ă") {
                letters[i].base = VN.plain(b)
                found = true
            }
        }
        if found { appendLiteralAndStop(key); return true }
        return false
    }

    private mutating func applyDStroke(key: Character, cfg: EngineConfig, spell: Bool) -> Bool {
        guard let first = letters.first, first.base == "d" || first.base == "đ" else { return false }
        if letters.count > 1 {
            let p = parse()
            guard cfg.freeMarking, p.ok, p.ne > p.ns else { return false }
        }
        if first.base == "d" {
            letters[0].base = "đ"
            if spell && letters.count > 1 && !isValid(strict: false, cfg: cfg) { letters[0].base = "d"; return false }
            return true
        }
        letters[0].base = "d"                // "ddd" → "dd"
        appendLiteralAndStop(key)
        return true
    }

    // MARK: - Xoá lùi

    mutating func removeLast(method: InputMethod, modern: Bool) {
        guard !letters.isEmpty else { return }
        if !literal, tonePosition(modern: modern) == letters.count - 1 { tone = 0 }   // xoá chữ mang dấu → mất dấu
        letters.removeLast()
        if letters.isEmpty { self = Word(); return }
        if literal {
            raw = letters.map { $0.upper ? Character(String($0.base).uppercased()) : $0.base }
        } else {
            if !letters.contains(where: { VN.isVowel($0.base) }) { tone = 0 }
            raw = canonicalKeys(method: method)
        }
    }

    /// Chuỗi phím chuẩn tắc sinh ra từ hiện tại (dùng sau khi xoá lùi).
    func canonicalKeys(method: InputMethod) -> [Character] {
        var out: [Character] = []
        let vni = method == .vni
        let k6: Character = "6", k7: Character = "7", k8: Character = "8", k9: Character = "9"
        let kw: Character = "w", kd: Character = "d"
        func up(_ c: Character) -> Character { Character(String(c).uppercased()) }
        for l in letters {
            if let k = l.origKey {
                var key = k
                if l.upper {
                    if k == "[" { key = "{" } else if k == "]" { key = "}" } else { key = up(k) }
                }
                out.append(key)
                continue
            }
            let p = VN.plain(l.base)
            out.append(l.upper ? up(p) : p)
            switch l.base {
            case "â", "ê", "ô": out.append(vni ? k6 : p)
            case "ơ", "ư": out.append(vni ? k7 : kw)
            case "ă": out.append(vni ? k8 : kw)
            case "đ": out.append(vni ? k9 : kd)
            default: break
            }
        }
        if tone != 0 {
            let telex: [Character] = ["s", "f", "r", "x", "j"]
            let digits: [Character] = ["1", "2", "3", "4", "5"]
            out.append(vni ? digits[tone - 1] : telex[tone - 1])
        }
        return out
    }

    // MARK: - Đặt dấu thanh & xuất

    func tonePosition(modern: Bool) -> Int? {
        guard tone != 0 else { return nil }
        let p = parse()
        let n = p.ne - p.ns
        guard n > 0 else { return nil }
        // Ưu tiên nguyên âm có mũ/móc/trăng cuối cùng (ươ → ơ, uyê → ê, ưa → ư…).
        for i in stride(from: p.ne - 1, through: p.ns, by: -1) {
            switch letters[i].base {
            case "ă", "â", "ê", "ô", "ơ", "ư": return i
            default: break
            }
        }
        let hasFinal = p.ne < letters.count
        switch n {
        case 1: return p.ns
        case 2:
            if hasFinal { return p.ns + 1 }
            let pair = text(p.ns..<p.ne)
            if pair == "oa" || pair == "oe" || pair == "uy" { return modern ? p.ns + 1 : p.ns }
            return p.ns
        case 3: return hasFinal ? p.ns + 2 : p.ns + 1
        default: return p.ns + 1
        }
    }

    /// Mỗi phần tử là chuỗi đã mã hoá của một chữ cái.
    func render(cfg: EngineConfig) -> [String] {
        // Chữ gõ trước khi hoàn tác vẫn ở dạng (chữ thường + cờ hoa) → phải trả lại chữ hoa ("NOWW" → "NOW", không phải "noW").
        if literal { return letters.map { $0.upper ? String($0.base).uppercased() : String($0.base) } }
        let tp = tonePosition(modern: cfg.modernTone)
        var out: [String] = []
        out.reserveCapacity(letters.count)
        for (i, l) in letters.enumerated() {
            out.append(VN.encode(base: l.base, upper: l.upper, tone: i == tp ? tone : 0, table: cfg.codeTable))
        }
        return out
    }

    /// Văn bản Unicode dựng sẵn của từ (không phụ thuộc bảng mã).
    func unicodeText(cfg: EngineConfig) -> String {
        var c = cfg
        c.codeTable = .unicode
        return render(cfg: c).joined()
    }
}
