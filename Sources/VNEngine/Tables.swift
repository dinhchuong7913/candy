// Tables.swift — bảng chữ cái, bảng mã và các hàm mã hoá ký tự tiếng Việt.

public enum InputMethod: Int, Codable, CaseIterable, Sendable {
    case telex = 0, vni, simpleTelex
}

public enum CodeTable: Int, Codable, CaseIterable, Sendable {
    case unicode = 0, unicodeCompound, tcvn3, vniWindows
}

/// Thanh điệu: 0 ngang, 1 sắc, 2 huyền, 3 hỏi, 4 ngã, 5 nặng.
enum VN {
    static let toneRows: [Character: [Character]] = [
        "a": Array("aáàảãạ"), "ă": Array("ăắằẳẵặ"), "â": Array("âấầẩẫậ"),
        "e": Array("eéèẻẽẹ"), "ê": Array("êếềểễệ"), "i": Array("iíìỉĩị"),
        "o": Array("oóòỏõọ"), "ô": Array("ôốồổỗộ"), "ơ": Array("ơớờởỡợ"),
        "u": Array("uúùủũụ"), "ư": Array("ưứừửữự"), "y": Array("yýỳỷỹỵ"),
    ]
    static let vowels = Set<Character>("aăâeêioôơuưy")
    static let combining: [Unicode.Scalar?] = [nil, "\u{0301}", "\u{0300}", "\u{0309}", "\u{0303}", "\u{0323}"]

    @inline(__always) static func isVowel(_ c: Character) -> Bool { vowels.contains(c) }

    /// Bỏ dấu mũ/móc/trăng: â→a, ơ→o, đ→d…
    static func plain(_ c: Character) -> Character {
        switch c {
        case "ă", "â": return "a"
        case "ê": return "e"
        case "ô", "ơ": return "o"
        case "ư": return "u"
        case "đ": return "d"
        default: return c
        }
    }

    // VNI Windows: chữ gốc + ký tự dấu.
    static let vniRows: [Character: [String]] = [
        "a": ["a", "aù", "aø", "aû", "aõ", "aï"],
        "ă": ["aê", "aé", "aè", "aú", "aü", "aë"],
        "â": ["aâ", "aá", "aà", "aå", "aã", "aä"],
        "e": ["e", "eù", "eø", "eû", "eõ", "eï"],
        "ê": ["eâ", "eá", "eà", "eå", "eã", "eä"],
        "i": ["i", "í", "ì", "æ", "ó", "ò"],
        "o": ["o", "où", "oø", "oû", "oõ", "oï"],
        "ô": ["oâ", "oá", "oà", "oå", "oã", "oä"],
        "ơ": ["ô", "ôù", "ôø", "ôû", "ôõ", "ôï"],
        "u": ["u", "uù", "uø", "uû", "uõ", "uï"],
        "ư": ["ö", "öù", "öø", "öû", "öõ", "öï"],
        "y": ["y", "yù", "yø", "yû", "yõ", "î"],
    ]

    // TCVN3 (ABC): 1 byte / ký tự, hiển thị bằng font .Vn*
    static let tcvnRows: [Character: [UInt32]] = [
        "a": [0x61, 0xB8, 0xB5, 0xB6, 0xB7, 0xB9],
        "ă": [0xA8, 0xBE, 0xBB, 0xBC, 0xBD, 0xC6],
        "â": [0xA9, 0xCA, 0xC7, 0xC8, 0xC9, 0xCB],
        "e": [0x65, 0xD0, 0xCC, 0xCE, 0xCF, 0xD1],
        "ê": [0xAA, 0xD5, 0xD2, 0xD3, 0xD4, 0xD6],
        "i": [0x69, 0xDD, 0xD7, 0xD8, 0xDC, 0xDE],
        "o": [0x6F, 0xE3, 0xDF, 0xE1, 0xE2, 0xE4],
        "ô": [0xAB, 0xE8, 0xE5, 0xE6, 0xE7, 0xE9],
        "ơ": [0xAC, 0xED, 0xEA, 0xEB, 0xEC, 0xEE],
        "u": [0x75, 0xF3, 0xEF, 0xF1, 0xF2, 0xF4],
        "ư": [0xAD, 0xF8, 0xF5, 0xF6, 0xF7, 0xF9],
        "y": [0x79, 0xFD, 0xFA, 0xFB, 0xFC, 0xFE],
    ]
    static let tcvnUpper: [Character: UInt32] = [
        "ă": 0xA1, "â": 0xA2, "ê": 0xA3, "ô": 0xA4, "ơ": 0xA5, "ư": 0xA6,
    ]

    private static func str(_ v: UInt32) -> String { String(Character(Unicode.Scalar(v)!)) }

    /// Mã hoá một chữ cái (chữ gốc viết thường + cờ hoa + thanh) sang bảng mã đích.
    static func encode(base: Character, upper: Bool, tone: Int, table: CodeTable) -> String {
        func cased(_ s: String) -> String { upper ? s.uppercased() : s }
        if base == "đ" {
            switch table {
            case .unicode, .unicodeCompound: return upper ? "Đ" : "đ"
            case .tcvn3: return str(upper ? 0xA7 : 0xAE)
            case .vniWindows: return upper ? "Ñ" : "ñ"
            }
        }
        guard let row = toneRows[base] else { return cased(String(base)) }
        switch table {
        case .unicode:
            return cased(String(row[tone]))
        case .unicodeCompound:
            var s = cased(String(base))
            if let mark = combining[tone] { s.unicodeScalars.append(mark) }
            return s
        case .tcvn3:
            if upper && tone == 0 {
                if let u = tcvnUpper[base] { return str(u) }
                return String(base).uppercased()
            }
            return str(tcvnRows[base]![tone])   // TCVN3 không có mã riêng cho chữ hoa có thanh
        case .vniWindows:
            return cased(vniRows[base]![tone])
        }
    }

    struct Info { let base: Character; let upper: Bool; let tone: Int }

    /// Tra ngược: ký tự Unicode → (chữ gốc, hoa, thanh).
    static let info: [Character: Info] = {
        var m: [Character: Info] = [:]
        for (base, row) in toneRows {
            for (t, ch) in row.enumerated() {
                m[ch] = Info(base: base, upper: false, tone: t)
                m[Character(String(ch).uppercased())] = Info(base: base, upper: true, tone: t)
            }
        }
        m["đ"] = Info(base: "đ", upper: false, tone: 0)
        m["Đ"] = Info(base: "đ", upper: true, tone: 0)
        return m
    }()
}

/// Chuyển đổi văn bản giữa các bảng mã.
public enum Converter {
    public static func encode(_ text: String, to table: CodeTable) -> String {
        var out = ""
        for ch in text {
            if !ch.isASCII, let i = VN.info[ch] {
                out += VN.encode(base: i.base, upper: i.upper, tone: i.tone, table: table)
            } else {
                out.append(ch)
            }
        }
        return out
    }

    private static func reverseMap(_ table: CodeTable) -> [[UInt32]: Character] {
        var m: [[UInt32]: Character] = [:]
        // Chữ thường ghi sau để thắng khi trùng mã (TCVN3 dùng chung mã cho chữ hoa có thanh).
        for upper in [true, false] {
            for (ch, i) in VN.info where i.upper == upper {
                let key = VN.encode(base: i.base, upper: i.upper, tone: i.tone, table: table).unicodeScalars.map { $0.value }
                if key.count == 1 && key[0] < 0x80 { continue }
                m[key] = ch
            }
        }
        return m
    }
    private static let tcvnMap = reverseMap(.tcvn3)
    private static let vniMap = reverseMap(.vniWindows)

    public static func decode(_ text: String, from table: CodeTable) -> String {
        let map: [[UInt32]: Character]
        switch table {
        case .unicode, .unicodeCompound: return encode(text, to: .unicode)
        case .tcvn3: map = tcvnMap
        case .vniWindows: map = vniMap
        }
        let s = text.unicodeScalars.map { $0.value }
        var out = String.UnicodeScalarView()
        var i = 0
        while i < s.count {
            if i + 1 < s.count, let c = map[[s[i], s[i + 1]]] {
                out.append(contentsOf: String(c).unicodeScalars); i += 2
            } else if let c = map[[s[i]]] {
                out.append(contentsOf: String(c).unicodeScalars); i += 1
            } else {
                out.append(Unicode.Scalar(s[i])!); i += 1
            }
        }
        return String(out)
    }

    public static func convert(_ text: String, from: CodeTable, to: CodeTable) -> String {
        encode(decode(text, from: from), to: to)
    }

    /// Bỏ toàn bộ dấu tiếng Việt (đầu vào Unicode).
    public static func removeMarks(_ text: String) -> String {
        var out = ""
        for ch in text {
            if !ch.isASCII, let i = VN.info[ch] {
                let p = String(VN.plain(i.base))
                out += i.upper ? p.uppercased() : p
            } else { out.append(ch) }
        }
        return out
    }
}
