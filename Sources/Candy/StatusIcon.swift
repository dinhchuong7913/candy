// StatusIcon.swift — icon menu bar: chỉ một chữ V / E / !, không nền.
// Vẽ từ đường viền glyph thành ảnh template (tự đổi màu theo menu bar sáng/tối) thay vì dùng title dạng text,
// để chữ cao đúng bằng các icon bên cạnh và nằm chính giữa theo chiều dọc.
import Cocoa
import CoreText

enum StatusIcon {
    /// Chiều cao phần mực của chữ (pt). Icon hệ thống trên menu bar cao khoảng 14–16pt → chỉnh số này để to/nhỏ.
    static let glyphHeight: CGFloat = 13
    /// Độ đậm của chữ.
    static let weight: NSFont.Weight = .bold
    /// Chiều cao khung ảnh (pt) — menu bar cao 24pt.
    private static let canvasHeight: CGFloat = 18

    private static var cache: [String: NSImage] = [:]

    static func image(letter: String) -> NSImage {
        if let cached = cache[letter] { return cached }

        // Lấy đường viền glyph ở cỡ 100pt rồi co về đúng chiều cao mong muốn.
        let font = NSFont.systemFont(ofSize: 100, weight: weight) as CTFont
        var chars = Array(letter.utf16)
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        var outline: CGPath? = nil
        if CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count) {
            outline = CTFontCreatePathForGlyph(font, glyphs[0], nil)
        }
        let box = outline?.boundingBoxOfPath ?? CGRect(x: 0, y: 0, width: 70, height: 70)
        let scale = box.height > 0 ? glyphHeight / box.height : 1
        let size = NSSize(width: ceil(box.width * scale) + 2, height: canvasHeight)

        let image = NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext, let glyph = outline else { return false }
            let place = CGAffineTransform(a: scale, b: 0, c: 0, d: scale,
                                          tx: rect.midX - box.midX * scale, ty: rect.midY - box.midY * scale)
            let path = CGMutablePath()
            path.addPath(glyph, transform: place)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.addPath(path)
            ctx.fillPath()
            return true
        }
        image.isTemplate = true
        cache[letter] = image
        return image
    }
}
