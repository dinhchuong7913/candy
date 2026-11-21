#!/bin/bash
# Tạo MỘT lần chứng chỉ ký mã tự cấp "Candy Local Signing" trong login keychain.
# Từ đó build.sh tự ký bằng chứng chỉ này → chữ ký của Candy.app giống nhau giữa các lần build
# → macOS giữ nguyên quyền Accessibility / Automation, không phải cấp lại.
# Không cần tài khoản Apple Developer. Chứng chỉ chỉ nằm trên máy này, hạn 10 năm.
# Gỡ bỏ: mở Keychain Access → login → xoá mục "Candy Local Signing" (cả certificate và private key).
set -euo pipefail

NAME="Candy Local Signing"
KEYCHAIN="${HOME}/Library/Keychains/login.keychain-db"
OPENSSL=/usr/bin/openssl          # LibreSSL của macOS: xuất .p12 đúng định dạng mà `security import` đọc được

if security find-certificate -c "${NAME}" "${KEYCHAIN}" >/dev/null 2>&1; then
    echo "✓ Đã có chứng chỉ \"${NAME}\" — không cần làm gì thêm."
    exit 0
fi

TMP="$(mktemp -d)"
trap 'rm -rf "${TMP}"' EXIT

cat > "${TMP}/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = ${NAME}
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

echo "▶ Tạo khoá và chứng chỉ…"
"${OPENSSL}" req -x509 -newkey rsa:2048 -nodes -days 3650 -config "${TMP}/cert.cnf" \
    -keyout "${TMP}/key.pem" -out "${TMP}/cert.pem" 2>/dev/null
"${OPENSSL}" pkcs12 -export -inkey "${TMP}/key.pem" -in "${TMP}/cert.pem" -name "${NAME}" \
    -out "${TMP}/identity.p12" -passout pass:candy

echo "▶ Nhập vào login keychain…"
security import "${TMP}/identity.p12" -k "${KEYCHAIN}" -P candy -T /usr/bin/codesign

# Ký thử một file để chắc chắn codesign dùng được chứng chỉ.
try_sign() {
    cp /usr/bin/true "${TMP}/probe"
    codesign --force --sign "${NAME}" "${TMP}/probe" >/dev/null 2>&1
}

echo "▶ Ký thử (nếu macOS hỏi \"codesign wants to access key\", nhập mật khẩu máy và chọn Always Allow)…"
if ! try_sign; then
    echo "▶ codesign chưa nhận chứng chỉ — đánh dấu tin cậy cho việc ký mã (macOS sẽ hỏi mật khẩu)…"
    security add-trusted-cert -r trustRoot -p codeSign -k "${KEYCHAIN}" "${TMP}/cert.pem"
    if ! try_sign; then
        echo "✗ Vẫn không ký được bằng \"${NAME}\". Gửi kết quả lệnh sau để kiểm tra:"
        echo "    security find-identity -p codesigning"
        exit 1
    fi
fi

echo "✓ Xong. Từ giờ ./build.sh sẽ tự ký bằng \"${NAME}\"."
echo "  Lần build kế tiếp cần cấp quyền Accessibility MỘT lần cuối (chữ ký đổi từ ad-hoc sang chứng chỉ này):"
echo "    tccutil reset Accessibility vn.candy.app && ./build.sh install"
