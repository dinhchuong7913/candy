# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

Candy là bộ gõ tiếng Việt cho macOS (Apple Silicon, macOS 13+), viết bằng Swift, chạy dạng app menu bar.
Làm lại các nhóm tính năng của EVKey; code viết mới hoàn toàn, không lấy từ source EVKey/OpenKey.
Repo: `github.com/dinhchuong7913/candy`. Bundle ID: `vn.candy.app`. Chủ repo trao đổi bằng tiếng Việt.

## Lệnh thường dùng

```bash
swift run --build-system native EngineSelfTest   # test lõi gõ (phải đạt 100%)
./build.sh                                       # test + build + đóng gói build/Candy.app
./build.sh install                               # như trên, rồi chép vào /Applications và mở
./Tools/make-dmg.sh                              # dist/Candy-<phiên bản>.dmg
./Tools/setup-signing.sh                         # tạo chứng chỉ tự cấp "Candy Local Signing" (một lần / máy)
swiftc -O Tools/make_icons.swift -o /tmp/make_icons && /tmp/make_icons   # sinh lại Resources/AppIcon.icns
open -n -W build/Candy.app --args --typing-test /tmp/ket-qua.txt   # tự kiểm tra gõ đầu-cuối (xem dưới)
swiftc -parse Sources/Candy/*.swift              # chỉ kiểm tra cú pháp phần app (khi không build được, vd. trên Linux)
```

- Không có lint, không có XCTest, không chạy riêng từng ca test được: `EngineSelfTest` luôn chạy toàn bộ
  (vài giây), in `FAIL (dòng N): "phím" → "ra", mong đợi "…"` cho từng ca hỏng và thoát mã 1. Muốn thử nhanh một ca thì
  thêm tạm một dòng `check(...)` rồi chạy lại.
- `build.sh` chạy test trước rồi mới build (test hỏng → dừng); CI (`ci.yml`) chỉ gọi đúng `./build.sh`.
  `build.sh` tự thêm `--build-system native`; ghi đè bằng `BUILD_SYSTEM=<tên>` hoặc `BUILD_SYSTEM=` (dùng mặc định toolchain).

## Cấu trúc

```
Sources/VNEngine/         lõi tiếng Việt — thuần Swift, KHÔNG import Foundation/AppKit, build được trên Linux
  Tables.swift            bảng chữ cái, bảng mã (Unicode, tổ hợp, TCVN3, VNI Windows), Converter
  Word.swift              một âm tiết: parse (phụ âm đầu / vần / phụ âm cuối), chính tả, xử lý phím, đặt dấu, render
  Engine.swift            phiên gõ: diff màn hình → (số xoá lùi, chuỗi gửi), ngắt từ, gõ tắt, khôi phục, lịch sử từ
Sources/EngineSelfTest/   test tự chạy (executable, không dùng XCTest)
Sources/Candy/            app
  main.swift              NSApplication, activation policy .accessory
  InputController.swift   CGEventTap, phím chuyển, gửi phím, nhớ Việt/Anh theo app
  SiteTracker.swift       đọc URL tab trình duyệt (Accessibility → AppleScript qua osascript), nhớ theo trang web
  AppDelegate.swift       status item, menu, xin quyền Accessibility, cửa sổ cài đặt
  StatusIcon.swift        icon menu bar: glyph V / E / ! vẽ thành ảnh template
  SettingsView.swift      cửa sổ cài đặt SwiftUI (các tab) + UIState
  Prefs.swift             struct Prefs (Codable, lưu JSON trong UserDefaults) + SettingsStore + AppInfo (phiên bản, ngày build)
  TypingTest.swift        tự kiểm tra gõ đầu-cuối (cờ --typing-test, rẽ nhánh ngay trong main.swift)
Resources/                Info.plist, AppIcon.icns, Candy.entitlements
Tools/                    script build phụ, cài đặt, icon
.github/workflows/        ci.yml (push/PR), release.yml (tag v*)
docs/RELEASING.md         quy trình phát hành, chữ ký, cách người dùng cài
```

## Ràng buộc bắt buộc — đã trả giá mới biết, đừng phá

1. **Không dùng `@State`** (và nên tránh `@StateObject`, `@AppStorage`, `@Environment`, `@Observable`, `#Preview`).
   Với SDK macOS mới, `@State` là macro cần plugin `SwiftUIMacros` chỉ có trong Xcode; máy chủ repo chỉ có
   Command Line Tools → lỗi `external macro implementation type 'SwiftUIMacros.StateMacro' could not be found`.
   State của giao diện đặt trong `UIState` (`@Published`) và đọc qua `@ObservedObject`. `@Binding`, `@Published`,
   `@ObservedObject` dùng được.
2. **Luôn build với `--build-system native`.** Build system mặc định của Swift 6.4 / CLT 27 hỏng khi không có Xcode
   (`Could not initialize build system … Unknown error parsing property list`). Cờ này đang báo deprecated — chấp nhận.
   **Không dùng `--arch`** (ép sang XCBuild, cùng lỗi).
3. **Shell script phải chạy được trên bash 3.2 của macOS** với `set -euo pipefail`:
   - luôn viết `${VAR}`, nhất là khi ngay sau biến là ký tự không phải ASCII (`$APP…` bị hiểu thành tên biến khác);
   - mảng có thể rỗng: `${ARR[@]+"${ARR[@]}"}`;
   - không dùng tính năng bash 4+ (mảng kết hợp, `${var,,}`, `mapfile`).
4. **`swift-tools-version` giữ 5.9** → language mode Swift 5, lỗi concurrency chỉ là cảnh báo. Không thêm dependency ngoài.
5. **Sau khi `pkill` phải chờ tiến trình thoát hẳn rồi mới `open`** (không thì lỗi LaunchServices `-600`).
6. **Lõi gõ không được phụ thuộc AppKit/Foundation.** So sánh chuỗi đã mã hoá bằng `unicodeScalars`, không dùng `==`
   của `String` (tương đương chuẩn tắc làm "á" dựng sẵn bằng "a" + dấu tổ hợp).

## Cách lõi gõ hoạt động (đọc trước khi sửa `Word.swift` / `Engine.swift`)

- `Word` giữ `letters` (chữ gốc viết thường + cờ hoa), `tone` (0–5) cho cả âm tiết, và `raw` (phím thật đã gõ).
  Dấu thanh không gắn vào chữ nào; vị trí tính lúc render (`tonePosition`), nên gõ thêm chữ thì dấu tự dời.
- Mỗi phím: `Engine` render từ trước và sau khi `feed`, lấy tiền tố chung → trả `Output(consume, backspaces, text)`.
  Nếu chỉ là "thêm đúng ký tự vừa gõ" thì cho phím gốc đi qua, không gửi gì.
- Chính tả có hai mức: `isValid(strict: false)` (còn có thể thành từ — dùng để quyết định có áp dấu không) và
  `strict: true` (từ hoàn chỉnh — dùng lúc hết từ để tự khôi phục `raw`). Không kiểm tra luật c/k/g/gh với nguyên âm
  và chấp nhận phụ âm cuối `k`, để `Bắc Kạn`, `Đắk Lắk` không bị khôi phục nhầm.
- Hoàn tác (gõ lặp: `ass` → `as`) chuyển từ sang `literal` — từ đó không biến đổi nữa cho tới hết từ, TRỪ KHI người dùng
  xoá lùi: `reviveLiteral` cho từ "sống lại" nếu phần còn lại gõ lại từ đầu vẫn ra đúng chữ đang hiện (`texx<s` → `té`,
  `nhuwg <<<<uwng` → `nhưng`). Không có bước này thì gõ sai một lần là kẹt không bỏ dấu lại được.
- Từ `literal` vẫn giữ `letters` ở dạng chữ thường + cờ hoa → mọi chỗ đọc `letters` của từ literal (`render`, dựng lại
  `raw` khi xoá lùi, `reviveLiteral`) phải tự trả lại chữ hoa theo cờ `upper`; quên thì `NOWW` ra `noW` (lỗi đã sửa ở 1.3.1).
- `ưo` / `uơ` + ký tự theo sau tự thành `ươ` (`normalize`); `uow` giữ `uơ` khi phụ âm đầu là `h`/`th` và chưa có gì theo sau.
- Xoá lùi: sửa trực tiếp `letters`, dựng lại `raw` bằng `canonicalKeys`; xoá chữ đang mang dấu thì mất dấu.
- Bảng mã không phải Unicode dựng sẵn: đơn vị xoá lùi tính theo scalar; riêng Unicode tổ hợp trong app `com.apple.*`
  tính theo cụm (`clusterBackspace`).

Thay đổi hành vi gõ **phải kèm ca test** trong `Sources/EngineSelfTest/main.swift`
(`check("phím gõ", "kết quả")`; trong chuỗi phím `<` là xoá lùi, `~` là ESC; ca cần cấu hình khác mặc định thì truyền
closure: `check("a1", "á") { $0.config.method = .vni }`, gõ ở chế độ Anh thì thêm `vietnamese: false`).
Bài test khứ hồi duyệt mọi âm tiết hợp lệ × Telex/VNI — nếu thêm vần mới vào `Word.nuclei` thì thêm vào bảng `rhymes` của test.

## Cách phần app hoạt động

- Bắt phím: `CGEvent.tapCreate(.cgSessionEventTap, .headInsertEventTap, .defaultTap)`; cần quyền Accessibility.
  Run loop source của tap nằm trên **luồng riêng** `vn.candy.event-tap` (QoS userInteractive), KHÔNG phải luồng chính —
  luồng chính bận thì phím không trễ và tap không bị macOS tắt vì quá hạn. Callback C gọi `InputController.shared.handle`.
  Ký tự lấy bằng `keyboardGetUnicodeString`.
- Hai luồng dùng chung `engine`, `state` (`KeyState` — ảnh chụp `Prefs` + cờ theo app trước mặt), `pendingMods`,
  `keySinceModifier` → mọi chỗ đụng tới phải giữ `InputController.lock` (NSLock, không đệ quy). Luồng bắt phím không
  đọc/ghi `SettingsStore`: đọc `state`, còn ghi thì `DispatchQueue.main.async` (`commitMode`). Không gán `store.prefs`
  khi đang giữ `lock` (sink `apply` sẽ khoá lại → treo). Thêm tuỳ chọn mà đường xử lý phím cần đọc: thêm vào `KeyState`
  và gán trong `apply`.
- `eventSource` đặt `localEventsSuppressionInterval = 0` và cho phép mọi sự kiện thật trong lúc "suppression" — để phím
  thật gõ ngay sau sự kiện Candy tự phát không bị macOS nuốt. Đừng bỏ.
- Gửi phím: `CGEvent` bàn phím với `keyboardSetUnicodeString`, phát bằng `tapPostEvent(proxy)`; sự kiện tự phát mang
  `eventSourceUserData = marker` để bỏ qua. Sự kiện post trong callback đi trước sự kiện gốc được trả về.
- `Engine` không biết gì về bàn phím/app: `InputController` chỉ gọi `handleChar`, `handleBackspace`, `restoreRawKeys` (ESC),
  `disableSpellCheckForCurrentWord` (⌃), `disableVietnameseForCurrentWord` (⌥), `reset`, rồi phát `Output` nhận về.
- `SiteTracker` dò URL bằng `Timer` 0,6 giây, chỉ khi app trước mặt là trình duyệt; báo trang đổi về `InputController`.
- Candy **đứng ngoài** (reset + cho phím đi qua, icon `!`) khi nguồn nhập của macOS không phải bàn phím thường
  (`refreshInputSource`: Telex của Apple, VietTelex, tiếng Nhật…) — hai bộ gõ cùng xử lý một phím thì mất/xoá chữ.
  Phím tự lặp (giữ phím, trừ xoá lùi) cũng reset + đi qua.
- Tự kiểm tra đầu-cuối (`TypingTest.swift`, cờ `--typing-test <file>`): mở cửa sổ riêng, phát phím tầng HID ở nhiều tốc độ
  (60 → 0 ms, có gõ chồng phím), so với kết quả lõi gõ tính ra, ghi báo cáo rồi thoát. Cần thoát Candy đang chạy trước
  (hai tap cùng lúc) và bản build phải có quyền Accessibility. Chiếm focus ~30 giây.
- Nhật ký gỡ lỗi: menu → "Ghi nhật ký gõ phím (gỡ lỗi)" (`Prefs.debugLog`) → `~/Library/Logs/Candy/keys.log`, mỗi phím một
  dòng (mã phím, cờ, tự lặp, độ trễ, lý do reset / kết quả engine) cùng các mốc APP / IME / MOUSE / TAP-DISABLED.
- "Sửa lỗi gợi ý" (ký tự rỗng U+202F + xoá thêm một lần) chỉ áp khi ô nhập đang focus **thật sự có đoạn bôi đen**
  (`hasSelection`, hỏi `AXSelectedTextRange`, giới hạn 50 ms trên luồng bắt phím). Áp vô điều kiện thì ở ô nhập web không
  nhận U+202F, lần xoá thêm ăn mất một chữ thật (`naf` → còn `à`) — đây là lỗi "mất chữ" đã bắt được qua `keys.log`.
- Sự kiện mang ký tự Unicode (`sendUnits`) phải dùng mã phím KHÔNG trùng phím thật đang giữ (`heldKeys`, `carrierKeys`).
  Trước đây luôn dùng mã 0 (= phím `a`): gõ nhanh `a` rồi phím dấu khi `a` chưa nhả thì app họ Chromium (Edge, Chrome,
  VS Code) coi sự kiện là phím tự lặp và bỏ → mất ký tự có dấu. Đây là nguyên nhân chính của lỗi "mất chữ khi gõ nhanh"
  (đối chiếu `keys.log`: 100% lần mất chữ trùng lúc `a` còn giữ). `--typing-test` trong NSTextView KHÔNG bắt được lỗi này.
- Reset engine khi: click chuột, phím di chuyển, có ⌘/⌃, đổi app, đổi trang web **làm đổi chế độ Việt/Anh**
  (URL đổi mà chế độ giữ nguyên thì không reset — tránh hỏng từ đang gõ). `SiteTracker` hụt URL 3 lần liền mới coi là rời trang.
- ⌘ → Ctrl CHỈ khi app trước mặt là trình duyệt VÀ tab đang mở là một phiên remote desktop của Teleport bản web
  (`InputController.remoteDesktopActive`: URL `…/web/cluster/<cụm>/desktops/<máy>…`, tắt được bằng
  `Prefs.cmdAsCtrlTeleportWeb`). Chủ repo đã chốt phạm vi này, nhấn mạnh "phải đang mở remote desktop" — trang Teleport
  khác (đăng nhập, `…/resources`) không đổi; đừng mở rộng sang app / trang khác (bản 1.4.0 có mục menu bật theo app,
  bật nhầm cho Edge làm mất ⌘C ở mọi trang). `SiteTracker.onURLChange` cập nhật `state.cmdAsCtrl`; `commandToControl`
  sửa cờ + mã phím của sự kiện tại chỗ, SAU khi Candy xử lý xong theo phím thật. ⌘Tab / ⌘Space / ⌘` giữ nguyên cho macOS.
  Vì cần URL nên `SiteTracker` chạy cả khi tắt "nhớ theo trang web".
- Nhớ chế độ: toggle khi đang ở trang web đã nhận diện → lưu `siteModes[site]`; còn lại lưu `appModes[bundleID]`.
  Đổi trang: lấy `siteModes[site]`, không có thì `appModes[trình duyệt]`, không có nữa thì giữ nguyên.
- `Prefs` thêm trường mới: chỉ cần khai báo kèm giá trị mặc định — `SettingsStore.load` tự trộn với JSON cũ.
- Không đặt tên action của mục menu là `openSettings`: macOS mới tự gắn icon bánh răng cho mục có action tên đó
  (đang dùng `showCandySettings`).
- Icon menu bar: chỉ chữ **V** / **E** / **!**, không nền, `StatusIcon.glyphHeight = 13` (chủ repo đã chốt — đừng đổi
  sang ô nền hay hình viên kẹo). Icon ứng dụng là viên kẹo trắng mang chữ V có dấu sắc trên nền hồng, kiểu icon macOS
  (vẽ bằng CoreGraphics trong `Tools/make_icons.swift`).

## Chữ ký và phát hành

- Chủ repo **không có tài khoản Apple Developer** → không Developer ID, không notarize.
- `build.sh` chọn chữ ký theo thứ tự: `SIGN_ID` → file `.signing-id` → Developer ID / Apple Development trong keychain →
  chứng chỉ tự cấp "Candy Local Signing" → ad-hoc. Chữ ký ad-hoc đổi mỗi lần build nên mất quyền Accessibility.
- Người dùng cài bằng `Tools/install.sh` (tải qua `curl` nên không bị quarantine) hoặc tải DMG rồi
  `xattr -dr com.apple.quarantine /Applications/Candy.app`.
- Ra bản mới: tăng `CFBundleShortVersionString` + `CFBundleVersion` trong `Resources/Info.plist` (commit đặt tên
  `Candy <phiên bản>`, thân liệt kê thay đổi), rồi hoặc đẩy tag `v<phiên bản>` (workflow Release tự build; tag không khớp
  `CFBundleShortVersionString` thì workflow dừng), hoặc `./Tools/make-dmg.sh` + `gh release create`. Chỉ chọn một cách cho mỗi bản.
- Không commit: `.p12`, token, `.signing-id`, `build/`, `dist/`.

## Quy ước

- Chú thích và chuỗi giao diện viết tiếng Việt; tên định danh tiếng Anh.
- Sửa nhỏ, đúng chỗ; không đổi tên app / bundle ID / khoá UserDefaults (`prefs.v1`) nếu không được yêu cầu.
- Môi trường của Claude thường không có macOS: lõi gõ test được trên Linux, phần `Sources/Candy` chỉ kiểm tra cú pháp
  được (`swiftc -parse`). Khi chưa build/chạy thật trên Mac thì nói rõ điều đó, đừng báo là đã kiểm chứng.

## Chưa kiểm chứng / đã biết còn yếu

- Lỗi "mất chữ khi gõ nhanh" (bản 1.2.0): hai nguyên nhân đã bắt được qua `keys.log` là mã phím vỏ trùng phím đang giữ
  và mẹo "sửa lỗi gợi ý" ăn chữ (xem trên). Bản sửa chưa được chủ repo xác nhận lại bằng gõ thật trong Edge / VS Code.
- `SiteTracker`: đọc URL trên Chrome/Edge/Arc phụ thuộc AppleScript + quyền Automation; Firefox có thể không đọc được.
- TCVN3 / VNI Windows: bảng byte viết theo trí nhớ, mới test khứ hồi nội bộ, chưa đối chiếu font thật.
- Workflow GitHub Actions và việc `codesign` nhận chứng chỉ tự cấp trên runner chưa chạy thật lần nào.
- Từ tiếng Anh trùng cấu trúc tiếng Việt vẫn bị bỏ dấu (`of` → `ò`, `test` → `tét`, `data` → `dât`) — giới hạn chung của Telex.
- Chưa có: bảng mã CP1258, bản universal (x86_64), tự cập nhật trong app.
