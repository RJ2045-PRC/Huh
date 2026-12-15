#!/bin/zsh
set -euo pipefail
umask 077
root="${0:A:h:h}"
bundle="${1:A}"
dir="$root/.local-signing"
keychain="$dir/Huh.keychain"
tmp=$(mktemp -d "${TMPDIR:-/tmp}/huh-sign.XXXXXX")
cleanup_signing() {
  if [[ -f "$keychain" ]]; then /usr/bin/security lock-keychain "$keychain" >/dev/null 2>&1 || true; fi
  rm -rf "$tmp"
}
trap cleanup_signing EXIT
if [[ ! -d "$dir" ]]; then
  mkdir -m 700 "$dir"
  /usr/bin/openssl rand -hex 32 | tr -d '\n' > "$dir/unlock"
  swift -suppress-warnings "$root/mac/local-keychain.swift" "$dir" create
  cat > "$tmp/leaf.cnf" <<'CONF'
[req]
prompt=no
distinguished_name=name
x509_extensions=extensions
[name]
CN=Huh Local Development
[extensions]
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature
extendedKeyUsage=critical,codeSigning
subjectKeyIdentifier=hash
CONF
  /usr/bin/openssl req -new -x509 -config "$tmp/leaf.cnf" -newkey rsa:3072 -sha256 -days 3650 \
    -nodes -keyout "$tmp/key.pem" -out "$tmp/cert.pem"
  /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -out "$tmp/leaf.p12" -passout file:"$dir/unlock"
  /usr/bin/security import "$tmp/leaf.p12" -x -P "$(<"$dir/unlock")" -k "$keychain" -T /usr/bin/codesign
  /usr/bin/security set-key-partition-list -S apple-tool: -s -k "$(<"$dir/unlock")" "$keychain" >/dev/null
  /usr/bin/openssl x509 -in "$tmp/cert.pem" -fingerprint -sha1 -noout | cut -d= -f2 | tr -d : > "$dir/identity"
else
  [[ -f "$keychain" && -f "$dir/unlock" && -f "$dir/identity" ]] || {
    print -u2 "本机签名文件不完整，请恢复 .local-signing。已停止构建。"; exit 1
  }
  swift -suppress-warnings "$root/mac/local-keychain.swift" "$dir" unlock
fi
identity="$(<"$dir/identity")"
[[ $identity =~ '^[0-9A-Fa-f]{40}$' ]] || { print -u2 '本机签名证书指纹无效'; exit 1; }
/usr/bin/codesign --force --timestamp=none --keychain "$keychain" --sign "$identity" "$bundle"
/usr/bin/codesign --verify --strict -R="identifier \"local.huh.freeze\" and certificate leaf = H\"$identity\"" "$bundle"
