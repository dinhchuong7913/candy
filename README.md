# Candy — bộ gõ tiếng Việt cho macOS (Apple Silicon)

Bộ gõ viết lại từ đầu bằng Swift, làm lại các nhóm tính năng chính của EVKey và làm kỹ hơn một số chỗ (xem bên dưới).
Chạy dạng app menu bar, bắt phím bằng `CGEventTap` (giống EVKey/OpenKey), không cần cài Input Source.

- Yêu cầu: macOS 13 trở lên, chip Apple Silicon (arm64), Xcode hoặc Command Line Tools (`xcode-select --install`).
- Không phụ thuộc thư viện ngoài.

## Build & cài

```bash
./build.sh install      # test lõi gõ → build arm64 → đóng gói → chép vào /Applications → mở
```

Lần đầu mở, macOS hỏi quyền **Accessibility** (System Settings → Privacy & Security → Accessibility → bật Candy).
Chữ trên menu bar là `!` khi chưa có quyền, chữ `V` / `E` khi đã chạy. Nếu bật quyền rồi mà vẫn `!`, thoát và mở lại app.

### Build lại nhiều lần mà không phải cấp lại quyền

macOS gắn quyền Accessibility với **chữ ký** của app. Chữ ký ad-hoc đổi theo từng lần build nên mỗi lần lại bị coi là app mới.
Chạy một lần:

```bash
./Tools/setup-signing.sh                                   # tạo chứng chỉ tự cấp "Candy Local Signing" trong login keychain
tccutil reset Accessibility vn.candy.app && ./build.sh install   # cấp quyền một lần cuối với chữ ký mới
```

Từ đó `./build.sh install` tự ký bằng chứng chỉ này và quyền được giữ nguyên. Không cần tài khoản Apple Developer.

**Có tài khoản Apple Developer** thì không cần script trên: `build.sh` tự tìm chứng chỉ trong keychain theo thứ tự
`Developer ID Application` → `Apple Development` và ký bằng nó. Kiểm tra máy đang có gì:

```bash
security find-identity -v -p codesigning
```

Muốn chỉ định rõ (khi có nhiều chứng chỉ): `SIGN_ID="Apple Development: Ten Ban (XXXXXXXXXX)" ./build.sh install`,
hoặc ghi tên đó vào file `.signing-id` ở thư mục gốc để khỏi gõ lại.

Nên gỡ bộ gõ tiếng Việt có sẵn của macOS / tắt EVKey, OpenKey khi dùng để khỏi xung đột; để bàn phím hệ thống là ABC hoặc U.S.

Người dùng cuối cài bằng một lệnh (thay `OWNER/candy` bằng repo thật; app chưa được Apple notarize nên nên cài theo cách này):

```bash
curl -fsSL https://raw.githubusercontent.com/OWNER/candy/main/Tools/install.sh | CANDY_REPO=OWNER/candy bash
```

Đưa lên GitHub, thêm tính năng, đóng gói DMG và phát hành: xem [docs/RELEASING.md](docs/RELEASING.md).

## Tính năng

| Nhóm | Có gì |
|---|---|
| Kiểu gõ | Telex, VNI, Telex đơn giản (không `w`→`ư`, không `[` `]`) |
| Bảng mã | Unicode dựng sẵn, Unicode tổ hợp, TCVN3 (ABC), VNI Windows |
| Chuyển Việt/Anh | Phím tắt tuỳ biến (mặc định ⌃⇧, có thể kèm phím chữ), tiếng bíp, bấm menu bar |
| Chính tả | Kiểm tra chính tả, tự khôi phục phím gốc với từ không phải tiếng Việt |
| Bỏ dấu | Kiểu mới/cũ (oà/òa), gõ tự do, gõ lặp để huỷ dấu (`ass`→`as`), `z` xoá dấu |
| Gõ tắt | Bảng gõ tắt, dùng cả khi gõ tiếng Anh, tự viết hoa theo từ tắt, nhập/xuất file `từ_tắt:nội dung` |
| Theo ứng dụng | Chuyển chế độ thông minh (nhớ Việt/Anh từng app), danh sách loại trừ |
| Theo trang web | Trong trình duyệt: nhớ Việt/Anh theo tên miền (hoặc tên miền + đường dẫn) của tab đang mở |
| Phụ âm | Cho phép z w j f; gõ tắt phụ âm đầu (f→ph, j→gi, w→qu) và cuối (g→ng, h→nh, k→ch) |
| Tiện ích | Tự viết hoa đầu câu, công cụ chuyển mã (kèm đổi hoa/thường, bỏ dấu), khởi động cùng macOS |
| Điều khiển Windows từ xa | Trong trình duyệt, khi tab đang mở là phiên remote desktop của Teleport: ⌘ gửi đi như Ctrl (⌘C → Ctrl+C); ⌘Tab, ⌘Space, ⌘` vẫn của macOS |
| Tương thích | Sửa lỗi gợi ý ở trình duyệt/Excel, chế độ gửi từng ký tự |

### Những chỗ được làm kỹ hơn

- **Xoá lùi về từ trước vẫn sửa dấu được**: `tooi␣` ⌫ `s` → `tối`.
- **Khôi phục thông minh hơn**: `banana`, `Windows`, `express`, `server`… trả về nguyên văn; tên riêng như `Đắk Lắk`, `Bắc Kạn` và viết tắt `đc`, `ko` không bị khôi phục nhầm.
- **`ươ` tự hoàn chỉnh**: `tuwong`, `thuowng`, `dduowcj`, `nguoiwf` đều ra đúng; `thuowr` → `thuở`, `quow` → `quơ`.
- **Tạm tắt theo từ**: nhấn ⌃ để tạm tắt chính tả, ⌥ để tạm gõ tiếng Anh — chỉ cho từ đang gõ.
- **Loại trừ nhanh** app đang dùng ngay từ menu bar; cảnh báo khi Secure Input (ô mật khẩu) đang chặn bộ gõ.
- **Sửa lỗi gợi ý chỉ áp cho trình duyệt/Excel**, không ảnh hưởng app khác.
- Lõi gõ tách riêng, có bộ test tự chạy (hơn 38.000 ca, gồm toàn bộ âm tiết hợp lệ × Telex/VNI).

## Icon

- **Menu bar**: chỉ một chữ, không nền — **V** = tiếng Việt, **E** = tiếng Anh, **!** = chưa có quyền Accessibility.
  Chữ được vẽ thành ảnh template cao 13pt cho bằng các icon bên cạnh; chỉnh `glyphHeight` / `weight` trong
  `StatusIcon.swift` nếu muốn to/nhỏ, đậm/nhạt hơn. Muốn hiện thêm tên kiểu gõ thì bật ở Cài đặt → Chung → Menu bar.
- **Icon ứng dụng**: `Resources/AppIcon.icns`, sinh bằng `swiftc -O Tools/make_icons.swift -o /tmp/make_icons && /tmp/make_icons`
  (không cần thư viện ngoài). Sửa màu/hình trong script rồi chạy lại; thêm một đường dẫn `.png` để xuất ảnh xem trước.

## Nhớ Việt/Anh theo trang web

Khi cửa sổ trước mặt là trình duyệt, Candy đọc URL của tab đang mở (khoảng 0,6 giây một lần, trên luồng nền):

- Bạn chuyển Việt/Anh ở trang nào thì Candy nhớ cho trang đó; chuyển tab hoặc mở trang đó lần sau sẽ tự áp lại.
- Trang chưa nhớ thì dùng chế độ đã nhớ cho chính trình duyệt (nếu có), không thì giữ nguyên.
- Menu bar hiện dòng `Trang: github.com — đang nhớ English` để kiểm tra Candy có đọc được URL không.
- Cài đặt → **Trang web**: chọn nhớ theo tên miền hay tên miền + đường dẫn, sửa/xoá/thêm tay từng trang.

Cách đọc URL: Safari đọc qua Accessibility (không cần thêm quyền). Chrome, Edge, Brave, Arc, Vivaldi, Opera, Cốc Cốc
thường phải hỏi qua AppleScript — macOS sẽ hiện hộp thoại xin quyền **Automation** một lần cho mỗi trình duyệt
(quản lý ở System Settings → Privacy & Security → Automation). Firefox không hỗ trợ AppleScript nên chỉ dò qua
Accessibility, có thể không đọc được. Tab ẩn danh vẫn bị đọc URL như tab thường; danh sách trang chỉ lưu cục bộ
trong UserDefaults của app, không gửi đi đâu.

## Cấu trúc mã

```
Sources/VNEngine/        lõi tiếng Việt, thuần Swift, không dính AppKit
  Tables.swift           bảng chữ cái, bảng mã, chuyển mã
  Word.swift             phân tích âm tiết, chính tả, xử lý phím, đặt dấu
  Engine.swift           phiên gõ: so khác màn hình, ngắt từ, gõ tắt, khôi phục, lịch sử từ
Sources/EngineSelfTest/  test: swift run EngineSelfTest
Sources/Candy/          app menu bar
  InputController.swift  event tap, phím chuyển, gửi phím
  SiteTracker.swift      đọc URL tab đang mở của trình duyệt
  StatusIcon.swift       vẽ icon menu bar
Tools/make_icons.swift   sinh AppIcon.icns và ảnh xem trước
  AppDelegate.swift      menu bar, quyền Accessibility
  SettingsView.swift     cửa sổ cài đặt (SwiftUI)
  Prefs.swift            cấu hình (UserDefaults)
```

## Giới hạn đã biết

- Từ tiếng Anh trùng cấu trúc tiếng Việt vẫn bị bỏ dấu như mọi bộ gõ Telex (`of` → `ò`, `test` → `tét`, `data` → `dât`). Nhấn ⌥ trước khi gõ (bật tuỳ chọn) hoặc gõ lặp phím dấu.
- TCVN3 / VNI Windows / Unicode tổ hợp: số lần xoá lùi phụ thuộc cách từng app xử lý ký tự ghép, có app sẽ lệch. Unicode dựng sẵn không bị.
- Chưa có bảng mã CP1258 và các bảng mã cũ khác.
- Ô mật khẩu và app bật Secure Input: macOS chặn mọi bộ gõ kiểu event tap.
