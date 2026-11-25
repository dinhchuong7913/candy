// Bộ test tự chạy cho lõi gõ: `swift run EngineSelfTest`
import VNEngine
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

var failures = 0
var total = 0

/// Mô phỏng màn hình: áp dụng kết quả engine như ứng dụng thật sẽ nhận.
/// Trong chuỗi phím: "<" = xoá lùi, "~" = ESC (khôi phục phím gốc).
func type(_ keys: String, _ setup: (Engine) -> Void = { _ in }, vietnamese: Bool = true) -> String {
    let e = Engine()
    setup(e)
    var screen: [Unicode.Scalar] = []
    func apply(_ o: Engine.Output, typed: Unicode.Scalar?) {
        precondition(o.backspaces <= screen.count, "xoá quá số ký tự trên màn hình: \(keys)")
        screen.removeLast(o.backspaces)
        screen.append(contentsOf: o.text.unicodeScalars)
        if !o.consume, let t = typed { screen.append(t) }
    }
    for k in keys {
        if k == "<" {
            let o = e.handleBackspace()
            if o.consume { apply(o, typed: nil) } else if !screen.isEmpty { screen.removeLast() }
        } else if k == "~" {
            if let o = e.restoreRawKeys() { apply(o, typed: nil) }
        } else {
            apply(e.handleChar(k, vietnamese: vietnamese), typed: k.unicodeScalars.first!)
        }
    }
    var s = String.UnicodeScalarView(); s.append(contentsOf: screen)
    return String(s)
}

func check(_ keys: String, _ expected: String, _ setup: @escaping (Engine) -> Void = { _ in }, vietnamese: Bool = true, line: Int = #line) {
    total += 1
    let got = type(keys, setup, vietnamese: vietnamese)
    if !got.unicodeScalars.elementsEqual(expected.unicodeScalars) {
        failures += 1
        print("FAIL (dòng \(line)): \"\(keys)\" → \"\(got)\", mong đợi \"\(expected)\"")
    }
}

// ───────────── Gõ sai rồi xoá lùi gõ lại: từ literal phải bỏ dấu lại được ─────────────
check("texx", "tex")
check("texx<s", "té")
check("texx<<<tes", "té")
check("ass", "as")
check("ass<<af", "à")
check("nhuwg ", "nhuwg ")                 // từ sai chính tả → khôi phục phím gốc
check("nhuwg <<<<uwng", "nhưng")         // xoá lùi về từ đã khôi phục rồi gõ lại
check("nhuwg <<<<ung", "nhung")
check("aaa<", "a")
check("aaa<a", "â")

// ───────────── Hoàn tác dấu phải giữ chữ hoa ─────────────
check("NOWW", "NOW")
check("Noww", "Now")
check("noWW", "noW")
check("ASS", "AS")
check("AAA", "AA")
check("DDD", "DD")
check("Ddd", "Dd")
check("TEXX", "TEX")
check("NOWW ", "NOW ")
check("TEXX<S", "TÉ")                     // xoá lùi rồi gõ lại: từ sống lại vẫn giữ chữ hoa
check("NOWW<<<<nOW", "nƠ")

// ───────────── Telex cơ bản ─────────────
check("tieengs vieetj", "tiếng việt")
check("Tieengs Vieetj", "Tiếng Việt")
check("TIEENGS VIEETJ", "TIẾNG VIỆT")
check("dduwowngf", "đường")
check("dduowngf", "đường")
check("duongwfd", "đường")
check("nguwowif", "người")
check("nguoiwf", "người")
check("nguowif", "người")
check("tuwong", "tương")
check("thuowng", "thương")
check("huowng", "hương")
check("thuowr", "thuở")
check("huow", "huơ")
check("quow", "quơ")
check("muown", "mươn")
check("ruowuj", "rượu")
check("uwowts", "ướt")
check("muaf", "mùa")
check("muaw", "mưa")
check("cuawr", "cửa")
check("quawn", "quăn")
check("quaan", "quân")
check("hoawcj", "hoặc")
check("quyeets", "quyết")
check("khuyeen", "khuyên")
check("khuya", "khuya")
check("khuyur", "khuỷu")
check("giuwx", "giữ")
check("gif", "gì")
check("ginf", "gìn")
check("giaf", "già")
check("gieengs", "giếng")
check("quas", "quá")
check("quys", "quý")
check("quoocs", "quốc")
check("nghieeng", "nghiêng")
check("yeeu", "yêu")
check("chuyeenj", "chuyện")
check("ddi", "đi")
check("DDi", "Đi")
check("Ddi", "Đi")
check("xooong", "xoong")
check("booong", "boong")
check("w", "ư")
check("W", "Ư")
check("tw", "tư")
check("nhw", "như")
check("[", "ơ")
check("]", "ư")
check("m]a", "mưa")
check("{", "Ơ")
check("t[s", "tớ")
check("aw", "ă")
check("awa", "â")
check("oaf", "oà")
check("hoaf", "hoà")
check("hoaf", "hòa") { $0.config.modernTone = false }
check("thuyr", "thuỷ")
check("thuyr", "thủy") { $0.config.modernTone = false }
check("hoanf", "hoàn")
check("toans", "toán")
check("tosan", "toán")
check("khoer", "khoẻ")
check("uoongs", "uống")
check("ngoeof", "ngoèo")
check("ngoaif", "ngoài")
check("khuyru", "khuỷu")
check("mias", "mía")
check("nghiax", "nghĩa")
check("luaj", "lụa")
check("cuar", "của")
check("tooi", "tôi")
check("raats", "rất")
check("ddepj", "đẹp")
check("nhuwngx", "những")
check("xin chaof casc banj", "xin chào các bạn")
check("khoong cos gif quys hown ddoocj laapj tuwj do", "không có gì quý hơn độc lập tự do")
check("truowngf", "trường")
check("uwowng", "ương")
check("dduwowcj", "được")
check("dduowcj", "được")
check("gias", "giá")
check("gieets", "giết")
check("quar", "quả")
check("thees", "thế")
check("laf", "là")
check("lafz", "la")
check("as", "á")
check("asf", "à")

check("giuwowngf", "giường")
check("nguyeenx", "nguyễn")
check("Nguyeenx Vawn A", "Nguyễn Văn A")
check("kyx thuaatj", "kỹ thuật")
check("uwa", "ưa")
check("rieeng", "riêng")
check("ddaau", "đâu")
check("khuyeens mais", "khuyến mái")
check("nguwowfi", "người")
check("hoir", "hỏi")
check("ngax", "ngã")
check("nawngj", "nặng")
check("oong af", "ông à")
check("did ", "đi ")
check("data ", "dât ")

// ───────────── Hoàn tác (gõ lặp) ─────────────
check("ass", "as")
check("aaa", "aa")
check("aww", "aw")
check("ddd", "dd")
check("ww", "w")
check("[[", "[")
check("uww", "uw")
check("tanss", "tans")
check("busss", "buss")
check("ooo", "oo")
check("eee", "ee")
check("uoww", "uow")

// ───────────── Chính tả & tự khôi phục ─────────────
check("user ", "user ")
check("what ", "what ")
check("we ", "we ")
check("wow ", "wow ")
check("Windows ", "Windows ")
check("banana ", "banana ")
check("pains ", "pains ")
check("fix ", "fix ")
check("file ", "file ")
check("class ", "class ")
check("express ", "express ")
check("string ", "string ")
check("server ", "server ")
check("google.", "google.")
check("ddc ", "đc ")
check("ko ", "ko ")
check("DDawsk Lawsk ", "Đắk Lắk ")
check("Bawcs Kanj ", "Bắc Kạn ")
check("toft ", "toft ")
check("user ", "ủe ") { $0.config.autoRestore = false }
check("tieesng ", "tiếng ")
check("tisnh ", "tính ")
check("was", "ứa") { $0.config.spellCheck = false }

// ───────────── Xoá lùi ─────────────
check("vieetj<", "việ")
check("vieetj<<", "vi")
check("vieetj<<j", "vị")
check("vieetj<<<j", "vj")
check("hoanf<", "hoà")
check("hoanf<", "hòa") { $0.config.modernTone = false }
check("toans<", "tóa") { $0.config.modernTone = false }
check("ddi<<", "")
check("ddi<<a", "a")
check("tooi <s", "tối")
check("tooi  <<f", "tồi")
check("chao<<<<xin", "xin")
check("ass<", "a")
check("ass<s", "á")                     // xoá lùi rồi gõ lại = gõ mới, không còn kẹt ở literal
check("ddd<a", "da")
check("user <", "user")
check("user <s", "users")
check("tieengs.<<<", "tiế")

// ───────────── ESC khôi phục ─────────────
check("tieengs~", "tieengs")
check("tieengs~ ", "tieengs ")

// ───────────── VNI ─────────────
let vni: (Engine) -> Void = { $0.config.method = .vni }
check("tie61ng vie65t", "tiếng việt", vni)
check("d9u7o7ng2", "đường", vni)
check("duong972", "đường", vni)
check("ngu7o7i2", "người", vni)
check("nguoi72", "người", vni)
check("a8", "ă", vni)
check("a6", "â", vni)
check("o7", "ơ", vni)
check("u7", "ư", vni)
check("a11", "a1", vni)
check("a66", "a6", vni)
check("d99", "d9", vni)
check("hoa2", "hoà", vni)
check("to6i 2024 ", "tôi 2024 ", vni)
check("phong2 101", "phòng 101", vni)
check("a10", "a", vni)
check("vie65t<<5", "vị", vni)

// ───────────── Telex đơn giản ─────────────
let simple: (Engine) -> Void = { $0.config.method = .simpleTelex }
check("w", "w", simple)
check("[", "[", simple)
check("uw", "ư", simple)
check("tuwj", "tự", simple)
check("web ", "web ", simple)

// ───────────── Tuỳ chọn ─────────────
check("fa", "pha") { $0.config.quickStart = true }
check("jaf", "già") { $0.config.quickStart = true }
check("was", "quá") { $0.config.quickStart = true }
check("bag", "bang") { $0.config.quickEnd = true }
check("bah", "banh") { $0.config.quickEnd = true }
check("sask", "sách") { $0.config.quickEnd = true }
check("bana", "bana") { $0.config.freeMarking = false }
check("dungd", "dungd") { $0.config.freeMarking = false }
check("chaof. ban", "chào. Ban") { $0.config.autoCapitalize = true }
check("ok\nban", "ok\nBan") { $0.config.autoCapitalize = true }
check("zas ", "zá ") { $0.config.allowZWJF = true }
check("zas ", "zas ")

// ───────────── Gõ tắt ─────────────
let mac: (Engine) -> Void = { $0.macros = ["vn": "Việt Nam", "ko": "không", "->": "→", "dc": "được"] }
check("vn ", "Việt Nam ", mac)
check("Vn ", "Việt Nam ", mac)
check("VN ", "VIỆT NAM ", mac)
check("ko, dc.", "không, được.", mac)
check("Ko ", "Không ", mac)
check("-> ", "→ ", mac)
check("vnx ", "vnx ", mac)
check("vn ", "vn ") { $0.macros = ["vn": "Việt Nam"]; $0.config.macroEnabled = false }
check("vn ", "Việt Nam ", mac, vietnamese: false)
check("tieengs ", "tieengs ", mac, vietnamese: false)

// ───────────── Bảng mã ─────────────
check("tieengs", "tie\u{302}\u{301}ng".replacingScalars()) { $0.config.codeTable = .unicodeCompound }
check("vieetj<<j", "vi\u{323}") { $0.config.codeTable = .unicodeCompound }
check("ddaays", "ñaáy") { $0.config.codeTable = .vniWindows }
check("dduwowngf", "ñöôøng") { $0.config.codeTable = .vniWindows }
check("vieetj<", "vieä") { $0.config.codeTable = .vniWindows }
check("vieetj<<", "vi") { $0.config.codeTable = .vniWindows }
check("tieengs", "ti\u{D5}ng") { $0.config.codeTable = .tcvn3 }
check("DDaats", "\u{A7}\u{CA}t") { $0.config.codeTable = .tcvn3 }

extension String {
    /// "ê" dựng sẵn + dấu thanh tổ hợp (đúng dạng Unicode tổ hợp của bộ gõ).
    func replacingScalars() -> String {
        var v = String.UnicodeScalarView()
        var it = unicodeScalars.makeIterator()
        var prev: Unicode.Scalar? = nil
        while let s = it.next() {
            if s.value == 0x302, prev?.value == 0x65 { v.removeLast(); v.append("\u{EA}") } else { v.append(s) }
            prev = s
        }
        return String(v)
    }
}

// ───────────── Chuyển mã ─────────────
func eq(_ a: String, _ b: String, line: Int = #line) {
    total += 1
    if !a.unicodeScalars.elementsEqual(b.unicodeScalars) { failures += 1; print("FAIL (dòng \(line)): \"\(a)\" ≠ \"\(b)\"") }
}
let sample = "Trường Đại học Bách khoa Hà Nội — kỹ thuật, ngữ nghĩa, quyển sổ, ỉ ĩ ị ỵ"
for t in [CodeTable.vniWindows, .unicodeCompound] {
    eq(Converter.convert(Converter.convert(sample, from: .unicode, to: t), from: t, to: .unicode), sample)
}
eq(Converter.convert(Converter.convert("trường đại học, kỹ thuật ngữ nghĩa", from: .unicode, to: .tcvn3), from: .tcvn3, to: .unicode),
   "trường đại học, kỹ thuật ngữ nghĩa")
eq(Converter.removeMarks("Đường Trường Sơn"), "Duong Truong Son")

// ───────────── Khứ hồi: mọi âm tiết hợp lệ gõ theo phím chuẩn tắc đều ra đúng ─────────────
let initials = ["", "b", "c", "ch", "d", "đ", "g", "gh", "gi", "h", "k", "kh", "l", "m", "n", "ng", "ngh", "nh", "p", "ph", "qu", "r", "s", "t", "th", "tr", "v", "x"]
let rhymes: [(String, [String])] = [
    ("a", ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]), ("ă", ["c", "m", "n", "ng", "p", "t"]), ("â", ["c", "m", "n", "ng", "p", "t"]),
    ("e", ["", "c", "m", "n", "ng", "p", "t"]), ("ê", ["", "ch", "m", "n", "nh", "p", "t"]), ("i", ["", "ch", "m", "n", "nh", "p", "t"]),
    ("o", ["", "c", "m", "n", "ng", "p", "t"]), ("ô", ["", "c", "m", "n", "ng", "p", "t"]), ("ơ", ["", "m", "n", "p", "t"]),
    ("u", ["", "c", "m", "n", "ng", "p", "t"]), ("ư", ["", "c", "m", "n", "ng", "t"]), ("y", [""]),
    ("ai", [""]), ("ao", [""]), ("au", [""]), ("ay", [""]), ("âu", [""]), ("ây", [""]), ("eo", [""]), ("êu", [""]), ("ia", [""]), ("iu", [""]),
    ("iê", ["c", "m", "n", "ng", "p", "t"]), ("oa", ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]), ("oă", ["c", "m", "n", "ng", "t"]),
    ("oe", ["", "n", "t"]), ("oi", [""]), ("ôi", [""]), ("ơi", [""]), ("ua", [""]), ("uâ", ["n", "ng", "t"]), ("uê", ["", "ch", "nh"]),
    ("ui", [""]), ("uô", ["c", "m", "n", "ng", "t"]), ("uơ", [""]), ("uy", ["", "ch", "nh", "t"]), ("ưa", [""]), ("ưi", [""]), ("ưu", [""]),
    ("ươ", ["c", "m", "n", "ng", "p", "t"]), ("iêu", [""]), ("oai", [""]), ("oay", [""]), ("oeo", [""]), ("uây", [""]), ("uôi", [""]),
    ("uya", [""]), ("uyê", ["n", "t"]), ("uyu", [""]), ("ươi", [""]), ("ươu", [""]), ("yêu", [""]),
]
let toneRows: [Character: [Character]] = [
    "a": Array("aáàảãạ"), "ă": Array("ăắằẳẵặ"), "â": Array("âấầẩẫậ"), "e": Array("eéèẻẽẹ"), "ê": Array("êếềểễệ"), "i": Array("iíìỉĩị"),
    "o": Array("oóòỏõọ"), "ô": Array("ôốồổỗộ"), "ơ": Array("ơớờởỡợ"), "u": Array("uúùủũụ"), "ư": Array("ưứừửữự"), "y": Array("yýỳỷỹỵ"),
]
func keys(_ s: String, tone: Int, vni: Bool) -> String {
    var out = ""
    for c in s {
        switch c {
        case "ă": out += vni ? "a8" : "aw"
        case "â": out += vni ? "a6" : "aa"
        case "ê": out += vni ? "e6" : "ee"
        case "ô": out += vni ? "o6" : "oo"
        case "ơ": out += vni ? "o7" : "ow"
        case "ư": out += vni ? "u7" : "uw"
        case "đ": out += vni ? "d9" : "dd"
        default: out.append(c)
        }
    }
    if tone > 0 { out.append(vni ? Character(String(tone)) : Array("sfrxj")[tone - 1]) }
    return out
}
/// Vị trí dấu "chuẩn" (kiểu mới) viết độc lập với engine để đối chiếu.
func expected(_ ini: String, _ nuc: String, _ fin: String, _ tone: Int) -> String {
    var n = Array(nuc)
    if tone > 0 {
        var idx: Int
        if let m = n.lastIndex(where: { "ăâêôơư".contains($0) }) { idx = m }
        else if n.count == 1 { idx = 0 }
        else if n.count == 2 { idx = (!fin.isEmpty || ["oa", "oe", "uy"].contains(nuc)) ? 1 : 0 }
        else { idx = 1 }
        n[idx] = toneRows[n[idx]]![tone]
    }
    return ini + String(n) + fin
}
var syllables = 0
for ini in initials {
    for (nuc, fins) in rhymes {
        if ini == "qu" && nuc.hasPrefix("u") { continue }
        if ini == "gi" && (nuc.hasPrefix("i") || nuc.hasPrefix("y")) { continue }
        if nuc == "uơ" && ini != "h" && ini != "th" { continue }
        if ini == "g" && nuc.count > 1 && nuc.hasPrefix("i") { continue }   // trùng với "gi" + vần
        for fin in fins {
            let stop = ["c", "ch", "p", "t"].contains(fin)
            for tone in 0...5 where !stop || tone == 1 || tone == 5 {
                let want = expected(ini, nuc, fin, tone)
                for isVni in [false, true] {
                    syllables += 1
                    let k = keys(ini + nuc + fin, tone: tone, vni: isVni) + " "
                    let got = type(k) { $0.config.method = isVni ? .vni : .telex }
                    if got != want + " " || got.unicodeScalars.count != want.unicodeScalars.count + 1 {
                        failures += 1
                        if failures < 40 { print("FAIL khứ hồi: \"\(k)\" → \"\(got)\", mong đợi \"\(want) \"") }
                    }
                }
            }
        }
    }
}
total += syllables

print("\(total - failures)/\(total) test đạt (\(syllables) âm tiết khứ hồi)")
if failures > 0 { print("\(failures) test hỏng"); exit(1) }
