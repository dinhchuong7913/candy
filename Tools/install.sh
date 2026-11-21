#!/bin/bash
# Cài (hoặc cập nhật) Candy từ bản phát hành mới nhất trên GitHub — dành cho người dùng cuối.
#
#   curl -fsSL https://raw.githubusercontent.com/OWNER/candy/main/Tools/install.sh | CANDY_REPO=OWNER/candy bash
#
# Vì sao dùng script: Candy không được Apple notarize (không có tài khoản Apple Developer), nên DMG tải bằng trình duyệt
# sẽ bị Gatekeeper chặn. File tải bằng curl không bị gắn cờ "quarantine" nên app mở được ngay.
# Chỉ hoạt động với repo công khai.
set -euo pipefail

REPO="${CANDY_REPO:-OWNER/candy}"
case "${REPO}" in OWNER/*) echo "✗ Chưa đặt repo: chạy với CANDY_REPO=<tài-khoản>/<repo>"; exit 1 ;; esac
if [ "$(uname -m)" != "arm64" ]; then echo "✗ Candy hiện chỉ hỗ trợ máy Apple Silicon."; exit 1; fi

echo "▶ Tìm bản mới nhất của ${REPO}"
URL="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
    | sed -n 's/.*"browser_download_url": *"\([^"]*\.dmg\)".*/\1/p' | head -n 1)"
if [ -z "${URL}" ]; then echo "✗ Không tìm thấy file .dmg trong bản phát hành mới nhất."; exit 1; fi

TMP="$(mktemp -d)"
MOUNT="${TMP}/mnt"
cleanup() {
    hdiutil detach "${MOUNT}" >/dev/null 2>&1 || true
    rm -rf "${TMP}"
}
trap cleanup EXIT

echo "▶ Tải ${URL##*/}"
curl -fL --progress-bar -o "${TMP}/Candy.dmg" "${URL}"
mkdir -p "${MOUNT}"
hdiutil attach "${TMP}/Candy.dmg" -nobrowse -readonly -mountpoint "${MOUNT}" >/dev/null

echo "▶ Cài vào /Applications"
pkill -x Candy 2>/dev/null || true
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
    pgrep -x Candy >/dev/null 2>&1 || break
    sleep 0.2
done
rm -rf /Applications/Candy.app
cp -R "${MOUNT}/Candy.app" /Applications/Candy.app
xattr -dr com.apple.quarantine /Applications/Candy.app 2>/dev/null || true

open /Applications/Candy.app || { sleep 1.5; open /Applications/Candy.app; }
echo "✓ Đã cài Candy. Bật quyền ở System Settings → Privacy & Security → Accessibility."
echo "  (Sau khi cập nhật, nếu Candy hiện dấu ! thì xoá Candy khỏi danh sách Accessibility rồi thêm lại.)"
