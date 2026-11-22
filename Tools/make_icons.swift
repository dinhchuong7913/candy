// make_icons.swift — sinh Resources/AppIcon.icns (viên kẹo trắng mang chữ V có dấu sắc trên nền hồng, kiểu icon macOS: nét mềm, chuyển sắc, đổ bóng) bằng CoreGraphics.
// Không cần thư viện ngoài. Chạy lại khi muốn đổi màu/hình:
//   swiftc -O Tools/make_icons.swift -o /tmp/make_icons && /tmp/make_icons [ảnh-xem-trước.png]
// Icon menu bar chỉ là chữ V / E / !, vẽ trong Sources/Candy/StatusIcon.swift — không liên quan tới file này.
import AppKit

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

/// Vẽ icon trong hệ toạ độ 1024 × 1024, gốc trên-trái, trục y hướng xuống. `k` = số pixel thật trên một đơn vị
/// (bóng đổ của CoreGraphics tính theo pixel thiết bị, không theo hệ toạ độ đang vẽ).
func drawIcon(_ ctx: CGContext, k: CGFloat) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    func gradient(_ stops: [(CGFloat, CGColor)]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: stops.map { $0.1 } as CFArray, locations: stops.map { $0.0 })!
    }

    // Nền bo góc kiểu macOS: hồng chuyển sắc, sáng ở trên.
    let plate = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.addPath(plate); ctx.clip()
    ctx.drawLinearGradient(gradient([(0, rgb(255, 150, 196)), (1, rgb(232, 44, 132))]),
                           start: CGPoint(x: 0, y: 100), end: CGPoint(x: 0, y: 924), options: [])
    ctx.drawRadialGradient(gradient([(0, rgb(255, 255, 255, 0.38)), (1, rgb(255, 255, 255, 0))]),
                           startCenter: CGPoint(x: 400, y: 190), startRadius: 0,
                           endCenter: CGPoint(x: 400, y: 190), endRadius: 620, options: [])
    ctx.restoreGState()

    let R: CGFloat = 196       // bán kính thân kẹo
    let E: CGFloat = 372       // đầu giấy gói cách tâm
    let H: CGFloat = 138       // nửa bề rộng đầu giấy gói
    let deep = rgb(214, 36, 126)

    ctx.saveGState()
    ctx.addPath(plate); ctx.clip()
    ctx.translateBy(x: 512, y: 512)
    ctx.setLineJoin(.round)
    ctx.setLineCap(.round)
    // Cả viên kẹo đổ một bóng mềm xuống nền.
    ctx.setShadow(offset: CGSize(width: 0, height: -20 * k), blur: 42 * k, color: rgb(120, 0, 60, 0.38))
    ctx.beginTransparencyLayer(auxiliaryInfo: nil)

    // Giấy gói hai đầu, nghiêng 22° (vẽ bên phải rồi lật sang trái): trắng, ngả hồng dần về phía thân kẹo,
    // mép ngoài lượn sóng mềm thay cho hình tam giác nhọn.
    ctx.saveGState()
    ctx.rotate(by: -22 * .pi / 180)
    for sx: CGFloat in [1, -1] {
        ctx.saveGState()
        ctx.scaleBy(x: sx, y: 1)
        let p = CGMutablePath()
        p.move(to: CGPoint(x: R - 34, y: -40))
        p.addQuadCurve(to: CGPoint(x: E, y: -H), control: CGPoint(x: R + 80, y: -46))
        p.addQuadCurve(to: CGPoint(x: E - 8, y: -H * 0.36), control: CGPoint(x: E + 30, y: -H * 0.70))
        p.addQuadCurve(to: CGPoint(x: E - 8, y: H * 0.36), control: CGPoint(x: E + 34, y: 0))
        p.addQuadCurve(to: CGPoint(x: E, y: H), control: CGPoint(x: E + 30, y: H * 0.70))
        p.addQuadCurve(to: CGPoint(x: R - 34, y: 40), control: CGPoint(x: R + 80, y: 46))
        p.closeSubpath()

        ctx.addPath(p); ctx.clip()
        ctx.drawLinearGradient(gradient([(0, rgb(255, 204, 226)), (0.5, rgb(255, 242, 248)), (1, rgb(255, 255, 255))]),
                               start: CGPoint(x: R - 34, y: 0), end: CGPoint(x: E + 20, y: 0), options: [.drawsAfterEndLocation])
        // nửa dưới ngả hồng — giữ ý hai mảng sáng/tối của icon cũ
        ctx.setFillColor(rgb(255, 150, 196, 0.34))
        ctx.move(to: CGPoint(x: R - 40, y: 0)); ctx.addLine(to: CGPoint(x: E + 80, y: 0))
        ctx.addLine(to: CGPoint(x: E + 80, y: H + 60)); ctx.addLine(to: CGPoint(x: R - 40, y: H + 60))
        ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.restoreGState()

    // Thân kẹo trắng, có khối nhẹ, vòng viền hồng nhạt bên trong.
    let ball = CGRect(x: -R, y: -R, width: 2 * R, height: 2 * R)
    ctx.saveGState()
    ctx.addEllipse(in: ball); ctx.clip()
    ctx.drawRadialGradient(gradient([(0, rgb(255, 255, 255)), (0.70, rgb(255, 250, 253)), (1, rgb(255, 222, 236))]),
                           startCenter: CGPoint(x: -50, y: -70), startRadius: 0,
                           endCenter: .zero, endRadius: R * 1.02, options: [.drawsAfterEndLocation])
    ctx.restoreGState()
    ctx.setStrokeColor(rgb(255, 196, 222))
    ctx.setLineWidth(8)
    ctx.addEllipse(in: ball.insetBy(dx: 20, dy: 20)); ctx.strokePath()

    // Chữ V (SF Rounded) đứng thẳng + dấu sắc — "bỏ dấu tiếng Việt".
    let base = NSFont.systemFont(ofSize: 250, weight: .bold)
    let font = base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 250) } ?? base
    var ch: [UniChar] = Array("V".utf16)
    var glyph: [CGGlyph] = [0]
    CTFontGetGlyphsForCharacters(font, &ch, &glyph, 1)
    if let g = CTFontCreatePathForGlyph(font, glyph[0], nil) {
        let box = g.boundingBoxOfPath
        ctx.saveGState()
        ctx.translateBy(x: -8, y: 40)                  // tâm chữ, hơi thấp hơn tâm kẹo để chừa chỗ cho dấu
        ctx.scaleBy(x: 1, y: -1)                       // đường nét của font có trục y hướng lên
        ctx.translateBy(x: -box.midX, y: -box.midY)
        ctx.addPath(g); ctx.setFillColor(deep); ctx.fillPath()
        ctx.restoreGState()
    }
    ctx.setStrokeColor(deep)
    ctx.setLineWidth(27)
    ctx.move(to: CGPoint(x: 34, y: -92)); ctx.addLine(to: CGPoint(x: 74, y: -126)); ctx.strokePath()

    ctx.endTransparencyLayer()
    ctx.restoreGState()
}

func render(_ px: Int) -> Data {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.translateBy(x: 0, y: CGFloat(px))
    ctx.scaleBy(x: CGFloat(px) / 1024, y: -CGFloat(px) / 1024)
    drawIcon(ctx, k: CGFloat(px) / 1024)
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

let fm = FileManager.default
let iconset = fm.temporaryDirectory.appendingPathComponent("Candy-\(ProcessInfo.processInfo.processIdentifier).iconset")
try? fm.removeItem(at: iconset)
try fm.createDirectory(at: iconset, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] {
    try render(pt).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt).png"))
    try render(pt * 2).write(to: iconset.appendingPathComponent("icon_\(pt)x\(pt)@2x.png"))
}
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try tool.run(); tool.waitUntilExit()
try? fm.removeItem(at: iconset)
guard tool.terminationStatus == 0 else { print("iconutil lỗi"); exit(1) }
if CommandLine.arguments.count > 1 {
    try render(512).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
}
print("OK: \(out.path)")
