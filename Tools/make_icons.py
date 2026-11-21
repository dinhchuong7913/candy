#!/usr/bin/env python3
"""Sinh icon cho Candy: Resources/AppIcon.icns và ảnh xem trước.
Chạy lại khi muốn đổi màu/hình:  python3 Tools/make_icons.py   (cần: pip install pillow)
Icon menu bar chỉ là chữ V / E, đặt trong Sources/Candy/AppDelegate.swift.
"""
import io, os, struct, sys
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FONT_CANDIDATES = [
    "/usr/share/fonts/truetype/google-fonts/Poppins-Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Rounded Bold.ttf",
    "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
    "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
]
FONT = next((f for f in FONT_CANDIDATES if os.path.exists(f)), None)
PINK_TOP, PINK_BOTTOM, PINK_DEEP = (255, 132, 184), (226, 48, 138), (214, 36, 126)


def font(size):
    return ImageFont.truetype(FONT, size) if FONT else ImageFont.load_default()


def caption_font(size):
    """Font có đủ dấu tiếng Việt cho chú thích trong ảnh xem trước."""
    for f in ["/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", "/System/Library/Fonts/Supplemental/Arial Bold.ttf"]:
        if os.path.exists(f):
            return ImageFont.truetype(f, size)
    return font(size)


def centered_text(draw, center, text, fnt, fill):
    l, t, r, b = draw.textbbox((0, 0), text, font=fnt)
    draw.text((center[0] - (l + r) / 2, center[1] - (t + b) / 2), text, font=fnt, fill=fill)


def app_icon(size=1024):
    s = 2                                   # vẽ gấp đôi rồi thu nhỏ cho mịn
    n = 1024 * s
    img = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    # nền bo góc kiểu macOS, chuyển màu dọc
    grad = Image.new("RGBA", (n, n))
    gd = ImageDraw.Draw(grad)
    for y in range(n):
        k = y / (n - 1)
        gd.line([(0, y), (n, y)], fill=tuple(round(a + (b - a) * k) for a, b in zip(PINK_TOP, PINK_BOTTOM)) + (255,))
    mask = Image.new("L", (n, n), 0)
    ImageDraw.Draw(mask).rounded_rectangle([100 * s, 100 * s, 924 * s, 924 * s], radius=185 * s, fill=255)
    img.paste(grad, (0, 0), mask)

    # giấy gói hai đầu (nghiêng), thân kẹo tròn, chữ đứng thẳng
    wrap = Image.new("RGBA", (n, n), (0, 0, 0, 0))
    wd = ImageDraw.Draw(wrap)
    c, R = 512 * s, 190 * s
    for sign in (-1, 1):
        tip = c + sign * (R - 40 * s)
        far = c + sign * (R + 150 * s)
        wd.polygon([(tip, c), (far, c - 125 * s), (far - sign * 40 * s, c), (far, c + 125 * s)], fill=(255, 226, 239, 255))
        wd.polygon([(tip, c), (far, c - 125 * s), (far - sign * 40 * s, c)], fill=(255, 255, 255, 255))
    wrap = wrap.rotate(22, resample=Image.BICUBIC, center=(c, c))
    img = Image.alpha_composite(img, wrap)
    d = ImageDraw.Draw(img)
    d.ellipse([c - R, c - R, c + R, c + R], fill=(255, 255, 255, 255))
    d.ellipse([c - R + 14 * s, c - R + 14 * s, c + R - 14 * s, c + R - 14 * s], outline=(255, 205, 226, 255), width=8 * s)
    centered_text(d, (c - 6 * s, c + 34 * s), "V", font(215 * s), PINK_DEEP + (255,))
    # dấu sắc nhỏ phía trên — gợi ý "bỏ dấu tiếng Việt"
    a, b = (c + 30 * s, c - 92 * s), (c + 68 * s, c - 124 * s)
    d.line([a, b], fill=PINK_DEEP + (255,), width=24 * s)
    for q in (a, b):
        d.ellipse([q[0] - 12 * s, q[1] - 12 * s, q[0] + 12 * s, q[1] + 12 * s], fill=PINK_DEEP + (255,))
    return img.resize((size, size), Image.LANCZOS)


def write_icns(path, base):
    kinds = [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024),
             ("ic11", 32), ("ic12", 64), ("ic13", 256), ("ic14", 512)]
    chunks = b""
    for kind, px in kinds:
        buf = io.BytesIO()
        base.resize((px, px), Image.LANCZOS).save(buf, format="PNG")
        data = buf.getvalue()
        chunks += kind.encode() + struct.pack(">I", len(data) + 8) + data
    with open(path, "wb") as f:
        f.write(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)


def preview(path, icon):
    img = Image.new("RGB", (560, 560), (245, 244, 240))
    big = icon.resize((480, 480), Image.LANCZOS)
    img.paste(big, (40, 40), big)
    img.save(path)


if __name__ == "__main__":
    icon = app_icon()
    os.makedirs(os.path.join(ROOT, "Resources"), exist_ok=True)
    write_icns(os.path.join(ROOT, "Resources", "AppIcon.icns"), icon)
    preview(sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "icon-preview.png"), icon)
    print("OK")
