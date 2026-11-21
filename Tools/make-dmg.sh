#!/bin/bash
# Đóng gói bản phát hành: dist/Candy-<phiên bản>.dmg (kéo Candy vào Applications là cài xong).
#
#   ./Tools/make-dmg.sh
#
# Không có tài khoản Apple Developer: DMG chỉ ký ad-hoc / chứng chỉ tự cấp → không notarize được.
#   Người dùng cài bằng Tools/install.sh (tải qua curl nên không bị Gatekeeper chặn) — xem docs/RELEASING.md.
# Có tài khoản Apple Developer (tuỳ chọn, về sau): ký "Developer ID Application" + notarize để tải về là mở được:
#   xcrun notarytool store-credentials candy-notary --apple-id <email> --team-id <TEAMID> --password <app-specific-password>
#   NOTARY_PROFILE=candy-notary ./Tools/make-dmg.sh
set -euo pipefail
cd "$(dirname "$0")/.."

./build.sh

APP="build/Candy.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="dist/Candy-${VERSION}.dmg"

echo "▶ Tạo ${DMG}"
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE}"' EXIT
cp -R "${APP}" "${STAGE}/Candy.app"
ln -s /Applications "${STAGE}/Applications"
mkdir -p dist
rm -f "${DMG}"
hdiutil create -volname "Candy ${VERSION}" -srcfolder "${STAGE}" -ov -format UDZO "${DMG}" >/dev/null

# Chứng chỉ đã ký app (rỗng nếu ad-hoc / không phải Developer ID).
DEV_ID="$(codesign -dvv "${APP}" 2>&1 | sed -n 's/^Authority=\(Developer ID Application: .*\)$/\1/p' | head -n 1)"

if [ -z "${DEV_ID}" ]; then
    echo "ℹ︎ App không ký bằng Developer ID (không notarize)."
    echo "  Người dùng nên cài bằng Tools/install.sh; nếu tải DMG bằng trình duyệt thì phải gỡ cờ quarantine:"
    echo "    xattr -dr com.apple.quarantine /Applications/Candy.app"
else
    codesign --force --timestamp --sign "${DEV_ID}" "${DMG}"
    if [ -n "${NOTARY_PROFILE:-}" ]; then
        echo "▶ Notarize (keychain profile: ${NOTARY_PROFILE})"
        xcrun notarytool submit "${DMG}" --keychain-profile "${NOTARY_PROFILE}" --wait
        xcrun stapler staple "${DMG}"
    elif [ -n "${NOTARY_APPLE_ID:-}" ] && [ -n "${NOTARY_TEAM_ID:-}" ] && [ -n "${NOTARY_PASSWORD:-}" ]; then
        echo "▶ Notarize (Apple ID)"
        xcrun notarytool submit "${DMG}" --apple-id "${NOTARY_APPLE_ID}" --team-id "${NOTARY_TEAM_ID}" \
            --password "${NOTARY_PASSWORD}" --wait
        xcrun stapler staple "${DMG}"
    else
        echo "⚠︎ Đã ký Developer ID nhưng CHƯA notarize (thiếu NOTARY_PROFILE) → máy khác vẫn bị Gatekeeper cảnh báo."
    fi
fi

echo "✓ Xong: ${DMG}"
shasum -a 256 "${DMG}"
