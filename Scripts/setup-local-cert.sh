#!/bin/zsh
set -euo pipefail

CERT_NAME="Luma Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

print_trust_instructions() {
  cat <<'EOF'

Son adım (yalnızca bir kez):
1. Anahtar Zinciri Erişimi (Keychain Access) uygulamasını açın.
2. "Oturum" (login) → "Sertifikalarım" bölümünde "Luma Local Dev" sertifikasına çift tıklayın.
3. "Güven" (Trust) bölümünü açın ve "Kod İmzalama" (Code Signing) ayarını "Her Zaman Güven" (Always Trust) yapın.
4. Pencereyi kapatıp macOS şifrenizi girin.

Bu ayardan sonra gelecekteki derlemeler aynı imza kimliğini kullanacağı için Erişilebilirlik (TCC) izni sıfırlanmaz.
EOF
}

if security find-certificate -c "$CERT_NAME" "$KEYCHAIN" >/dev/null 2>&1; then
  echo "\"$CERT_NAME\" sertifikası $KEYCHAIN içinde zaten mevcut."
  if security find-identity -v -p codesigning | grep -Fq "\"$CERT_NAME\""; then
    echo "Kod imzalama kimliği güvenilir ve kullanıma hazır."
  else
    print_trust_instructions
  fi
  exit 0
fi

OPENSSL_BIN="/usr/bin/openssl"
if [[ ! -x "$OPENSSL_BIN" ]]; then
  OPENSSL_BIN="$(command -v openssl)"
fi

TMP_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT INT TERM

cat > "$TMP_DIR/openssl.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3_codesign
prompt = no

[dn]
CN = Luma Local Dev

[v3_codesign]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

"$OPENSSL_BIN" req -x509 -newkey rsa:2048 -nodes -sha256 -days 3650 \
  -keyout "$TMP_DIR/luma.key" \
  -out "$TMP_DIR/luma.crt" \
  -config "$TMP_DIR/openssl.cnf" 2>/dev/null

P12_PASS="$("$OPENSSL_BIN" rand -hex 16)"

"$OPENSSL_BIN" pkcs12 -export \
  -inkey "$TMP_DIR/luma.key" \
  -in "$TMP_DIR/luma.crt" \
  -out "$TMP_DIR/luma.p12" \
  -name "$CERT_NAME" \
  -passout "pass:$P12_PASS"

security import "$TMP_DIR/luma.p12" \
  -k "$KEYCHAIN" \
  -P "$P12_PASS" \
  -T /usr/bin/codesign

echo "\"$CERT_NAME\" sertifikası oluşturuldu ve $KEYCHAIN anahtar zincirine eklendi."
print_trust_instructions
