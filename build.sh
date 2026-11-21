#!/bin/bash
# Build Candy.app cho Apple Silicon.
#   ./build.sh            → build/Candy.app
#   ./build.sh install    → build xong chép vào /Applications và mở luôn
# Để không phải cấp lại quyền Accessibility sau mỗi lần build: chạy ./Tools/setup-signing.sh MỘT lần,
# hoặc dùng chứng chỉ sẵn có:  SIGN_ID="Apple Development: Ten Ban (XXXXXXXXXX)" ./build.sh install
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Candy.app"

# Swift 6.4 / Command Line Tools 27 mặc định dùng build system mới (Swift Build); khi máy chỉ có CLT (không có Xcode)
# nó hỏng ngay lúc khởi tạo: "Could not initialize build system … Unknown error parsing property list"
# (swiftlang/swift-package-manager#10561). Build system "native" của SwiftPM thì chạy được.
# Muốn dùng mặc định của toolchain: BUILD_SYSTEM= ./build.sh
FLAGS=()
if [ -n "${BUILD_SYSTEM-native}" ]; then FLAGS=(--build-system "${BUILD_SYSTEM-native}"); fi

echo "▶ Chạy test lõi gõ…"
swift run -c release ${FLAGS[@]+"${FLAGS[@]}"} EngineSelfTest

echo "▶ Build bản release ($(uname -m))…"
swift build -c release ${FLAGS[@]+"${FLAGS[@]}"} --product Candy
BIN="$(swift build -c release ${FLAGS[@]+"${FLAGS[@]}"} --show-bin-path)/Candy"
file "${BIN}" | grep -q arm64 || echo "⚠︎ Binary không phải arm64 — bạn đang chạy Terminal qua Rosetta?"

echo "▶ Đóng gói ${APP}…"
rm -rf "${APP}"
mkdir -p "${APP}/Contents/MacOS" "${APP}/Contents/Resources"
cp "${BIN}" "${APP}/Contents/MacOS/Candy"
cp Resources/Info.plist "${APP}/Contents/Info.plist"
cp Resources/AppIcon.icns "${APP}/Contents/Resources/AppIcon.icns"
# Chữ ký — chỉ chữ ký CỐ ĐỊNH mới giữ được quyền Accessibility qua các lần build. Thứ tự chọn:
#   1. biến SIGN_ID   2. file .signing-id   3. chứng chỉ Apple trong keychain (Developer ID Application → Apple Development)
#   4. chứng chỉ tự cấp "Candy Local Signing" (Tools/setup-signing.sh)   5. ad-hoc
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
pick() { echo "${IDENTITIES}" | sed -n "s/.*\"\($1[^\"]*\)\".*/\1/p" | head -n 1; }
if [ -z "${SIGN_ID:-}" ] && [ -f .signing-id ]; then SIGN_ID="$(head -n 1 .signing-id)"; fi
if [ -z "${SIGN_ID:-}" ]; then SIGN_ID="$(pick "Developer ID Application: ")"; fi
if [ -z "${SIGN_ID:-}" ]; then SIGN_ID="$(pick "Apple Development: ")"; fi
if [ -z "${SIGN_ID:-}" ] && security find-certificate -c "Candy Local Signing" >/dev/null 2>&1; then SIGN_ID="Candy Local Signing"; fi
if [ -n "${SIGN_ID:-}" ]; then
    echo "▶ Ký bằng: ${SIGN_ID}"
    case "${SIGN_ID}" in
        "Developer ID Application:"*)
            # Bản phát hành: Hardened Runtime + timestamp là điều kiện để Apple notarize.
            codesign --force --options runtime --timestamp --entitlements Resources/Candy.entitlements \
                --sign "${SIGN_ID}" --identifier vn.candy.app "${APP}" ;;
        *)
            codesign --force --sign "${SIGN_ID}" --identifier vn.candy.app "${APP}" ;;
    esac
else
    echo "▶ Ký ad-hoc (mỗi lần build phải cấp lại quyền Accessibility — xem README, mục build lại nhiều lần)"
    codesign --force --sign - --identifier vn.candy.app "${APP}"
fi

echo "✓ Xong: ${APP}"

if [ "${1:-}" = "install" ]; then
    # Tắt bản đang chạy và CHỜ nó thoát hẳn — mở lại ngay khi tiến trình cũ còn đang tắt thì `open` báo lỗi -600.
    pkill -x Candy 2>/dev/null || true
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
        pgrep -x Candy >/dev/null 2>&1 || break
        sleep 0.2
    done
    rm -rf /Applications/Candy.app
    cp -R "${APP}" /Applications/Candy.app
    if ! open /Applications/Candy.app 2>/dev/null; then
        sleep 1.5
        open /Applications/Candy.app
    fi
    echo "✓ Đã cài vào /Applications và khởi chạy."
fi
