#!/usr/bin/env bash
# 本地测试用的稳定签名身份。
# ad-hoc 签名的 designated requirement 只包含 cdhash，代码一改就会让系统权限失效；
# 自签名证书的 designated requirement 包含固定证书哈希，重建后 TCC 授权仍然有效。

LOCAL_SIGN_DIR="${BUILD_DIR:-$(cd "$(dirname "$0")/.." && pwd)/build}/signing"
LOCAL_SIGN_KEYCHAIN="$LOCAL_SIGN_DIR/local.keychain-db"
LOCAL_SIGN_CERT="$LOCAL_SIGN_DIR/cert.pem"
LOCAL_SIGN_KEY="$LOCAL_SIGN_DIR/key.pem"
LOCAL_SIGN_P12="$LOCAL_SIGN_DIR/identity.p12"
LOCAL_SIGN_PASSWORD="swiftouch"
LOCAL_SIGN_NAME="Swiftouch Local Developer"

setup_local_signing() {
  mkdir -p "$LOCAL_SIGN_DIR"

  if [ ! -f "$LOCAL_SIGN_CERT" ] || [ ! -f "$LOCAL_SIGN_KEY" ]; then
    openssl req -x509 -newkey rsa:2048 \
      -keyout "$LOCAL_SIGN_KEY" -out "$LOCAL_SIGN_CERT" \
      -days 3650 -nodes \
      -subj "/CN=$LOCAL_SIGN_NAME" \
      -addext "extendedKeyUsage=codeSigning" \
      -addext "keyUsage=digitalSignature" >/dev/null 2>&1
  fi

  if [ ! -f "$LOCAL_SIGN_P12" ]; then
    openssl pkcs12 -export -legacy \
      -inkey "$LOCAL_SIGN_KEY" -in "$LOCAL_SIGN_CERT" \
      -out "$LOCAL_SIGN_P12" -passout "pass:$LOCAL_SIGN_PASSWORD" >/dev/null 2>&1
  fi

  if [ ! -f "$LOCAL_SIGN_KEYCHAIN" ]; then
    security create-keychain -p "$LOCAL_SIGN_PASSWORD" "$LOCAL_SIGN_KEYCHAIN" >/dev/null 2>&1
  fi
  security unlock-keychain -p "$LOCAL_SIGN_PASSWORD" "$LOCAL_SIGN_KEYCHAIN" >/dev/null 2>&1
  security import "$LOCAL_SIGN_P12" \
    -k "$LOCAL_SIGN_KEYCHAIN" -P "$LOCAL_SIGN_PASSWORD" \
    -T /usr/bin/codesign >/dev/null 2>&1 || true
  security set-key-partition-list \
    -S apple-tool:,apple:,codesign: -s \
    -k "$LOCAL_SIGN_PASSWORD" "$LOCAL_SIGN_KEYCHAIN" >/dev/null 2>&1

  LOCAL_SIGN_IDENTITY="$(openssl x509 -in "$LOCAL_SIGN_CERT" -noout -fingerprint -sha1 \
    | sed 's/.*=//; s/://g')"
  export LOCAL_SIGN_IDENTITY
  export LOCAL_SIGN_KEYCHAIN
}
