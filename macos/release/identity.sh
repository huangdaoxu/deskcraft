#!/usr/bin/env bash
# 打印 macOS 靠什么认出一个 App 是我们的：标识对，并且是 certificate.pem 这张证书签的。
#   identity.sh com.local.BarDrawer
set -euo pipefail
hash="$(/usr/bin/openssl x509 -in "$(dirname "$0")/certificate.pem" -outform DER | shasum | cut -d' ' -f1)"
echo "identifier \"$1\" and certificate leaf = H\"$hash\""
