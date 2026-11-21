# Phát triển & phát hành Candy

## Đưa mã nguồn lên GitHub (làm một lần)

```bash
cd Candy
git init -b main
git add .
git commit -m "Candy 1.2.0"
```

Tạo repo rồi đẩy lên — bằng GitHub CLI (`brew install gh && gh auth login`):

```bash
gh repo create candy --private --source=. --push      # đổi --private thành --public nếu muốn công khai
```

hoặc tạo repo trống trên github.com rồi:

```bash
git remote add origin git@github.com:<tài-khoản>/candy.git
git push -u origin main
```

`.gitignore` đã loại `.build/`, `build/`, `dist/`, `.signing-id`. Không commit file `.p12`, mật khẩu hay khoá ký.
Repo công khai nên có file `LICENSE` (GitHub có sẵn mẫu MIT, Apache-2.0, GPL khi bấm *Add file → Create new file → LICENSE*).

## Thêm tính năng

```bash
git switch -c ten-tinh-nang
# … sửa code …
swift run --build-system native EngineSelfTest     # test lõi gõ; thêm ca test mới vào Sources/EngineSelfTest/main.swift
./build.sh install                                 # build + cài + chạy thử trên máy
git commit -am "Mô tả thay đổi" && git push -u origin ten-tinh-nang
```

Mở pull request: workflow **CI** tự chạy test và build thử. Gộp vào `main` khi xanh.

Lõi gõ (`Sources/VNEngine`) không phụ thuộc AppKit — thay đổi về bỏ dấu/chính tả nên kèm ca test.
Phần app (`Sources/Candy`) không dùng `@State` của SwiftUI (xem ghi chú ở `UIState`): state của giao diện đặt trong `UIState`.

## Ra bản mới

1. Tăng `CFBundleShortVersionString` (vd. `1.3.0`) và `CFBundleVersion` trong `Resources/Info.plist`, commit.
2. Gắn tag trùng phiên bản và đẩy lên:

   ```bash
   git tag v1.3.0 && git push origin main v1.3.0
   ```

3. Workflow **Release** build, đóng gói `Candy-1.3.0.dmg` và tạo GitHub Release kèm file đó.

Tạo DMG ngay trên máy (không qua GitHub): `./Tools/make-dmg.sh` → `dist/Candy-<phiên bản>.dmg`.

## Chữ ký khi KHÔNG có tài khoản Apple Developer

Không có tài khoản Apple Developer (trả phí) thì không có chứng chỉ *Developer ID* và không notarize được. Hệ quả và cách xử lý:

| Việc | Hệ quả | Cách xử lý |
|---|---|---|
| Build trên máy mình | Chữ ký ad-hoc đổi mỗi lần build → mất quyền Accessibility | Chạy `./Tools/setup-signing.sh` một lần (chứng chỉ tự cấp, miễn phí) |
| Người khác tải DMG bằng trình duyệt | Gatekeeper chặn vì app chưa notarize | Cài bằng `Tools/install.sh` (tải qua `curl`, không bị gắn cờ quarantine) |
| Người dùng cập nhật bản mới | Bản ad-hoc có chữ ký khác → phải cấp lại quyền Accessibility | Ký mọi bản phát hành bằng cùng một chứng chỉ tự cấp (mục dưới) |

### Giữ cùng chữ ký giữa các bản phát hành (tuỳ chọn, nên làm)

1. Trên máy mình: `./Tools/setup-signing.sh` (nếu chưa chạy).
2. Mở Keychain Access → login → My Certificates → chuột phải **Candy Local Signing** → Export → lưu `candy-signing.p12`, đặt mật khẩu.
3. Thêm 2 secrets cho repo (Settings → Secrets and variables → Actions):

   ```bash
   base64 -i candy-signing.p12 | pbcopy     # dán vào secret MACOS_CERT_P12
   ```

   và `MACOS_CERT_PASSWORD` = mật khẩu vừa đặt. Xoá file `.p12` sau khi xong; **không commit** nó.

Từ đó workflow Release ký bằng chứng chỉ này. Chứng chỉ tự cấp không làm Gatekeeper tin app hơn — nó chỉ giúp macOS nhận ra
các bản cập nhật là cùng một app. Giữ file `.p12` cẩn thận: mất nó thì bản sau lại phải cấp quyền lại một lần.

## Người dùng cài đặt

Điều kiện: máy Apple Silicon, macOS 13 trở lên, repo công khai.

**Cách 1 — một lệnh (khuyên dùng)**, thay `OWNER/candy` bằng repo thật:

```bash
curl -fsSL https://raw.githubusercontent.com/OWNER/candy/main/Tools/install.sh | CANDY_REPO=OWNER/candy bash
```

Script tải DMG mới nhất, chép Candy vào `/Applications` và mở app. Chạy lại lệnh này để cập nhật.
(Trang Release do workflow tạo đã ghi sẵn lệnh với đúng tên repo.)

**Cách 2 — tải DMG bằng tay**: mở DMG, kéo Candy vào Applications, rồi chạy một lần trước khi mở:

```bash
xattr -dr com.apple.quarantine /Applications/Candy.app
```

(hoặc mở app, bị chặn, rồi vào System Settings → Privacy & Security → **Open Anyway**).

Sau khi cài: bật quyền ở System Settings → Privacy & Security → Accessibility.

**Cách 3 — tự build từ source**: `git clone` rồi `./build.sh install` (cần Command Line Tools).

## Về sau, nếu có tài khoản Apple Developer

Tạo chứng chỉ *Developer ID Application*, khi đó `build.sh` tự bật Hardened Runtime và `make-dmg.sh` notarize được
(`NOTARY_PROFILE=... ./Tools/make-dmg.sh`, hoặc thêm 3 secrets `NOTARY_*` trên GitHub). Người dùng tải DMG về là mở được ngay,
không cần `install.sh` hay `xattr` nữa.
