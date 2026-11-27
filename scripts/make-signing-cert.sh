#!/usr/bin/env bash
# Create a self-signed code-signing identity in the login keychain so that every rebuild of
# tuggler.app keeps the same designated requirement (and therefore the same TCC grants).
#
# Run this yourself: it modifies your login keychain and asks for your password once
# (to trust the certificate for code signing). It is idempotent.
#
# GUI alternative: Keychain Access -> Certificate Assistant -> Create a Certificate...
#   Name: tuggler-dev, Identity Type: "Self-Signed Root", Certificate Type: "Code Signing".
#
# Remove later with: security delete-identity -c tuggler-dev
set -euo pipefail

NAME="${TUGGLER_SIGN_IDENTITY:-tuggler-dev}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if [[ "$NAME" == "-" ]]; then
  echo "error: TUGGLER_SIGN_IDENTITY must be a real identity name, not '-' (ad-hoc)." >&2
  exit 1
fi

if /usr/bin/security find-identity -v -p codesigning | grep -qF "\"$NAME\""; then
  echo "Identity '$NAME' already exists and is valid; nothing to do."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
chmod 700 "$WORK"

trust_and_verify() {
  echo "Trusting the certificate for code signing (you will be asked for your password)..."
  /usr/bin/security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$WORK/cert.pem"

  if ! /usr/bin/security find-identity -v -p codesigning | grep -qF "\"$NAME\""; then
    echo "error: identity '$NAME' is not listed as a valid code-signing identity." >&2
    exit 1
  fi
  echo "Code-signing identity '$NAME' is ready."
}

# A previous run may have imported the identity and then failed at the trust step: it is listed
# without -v but is not valid. Only the trust step is missing then.
if /usr/bin/security find-identity -p codesigning | grep -qF "\"$NAME\""; then
  echo "Identity '$NAME' exists but is not trusted; re-running the trust step."
  /usr/bin/security find-certificate -c "$NAME" -p "$KEYCHAIN" > "$WORK/cert.pem"
  trust_and_verify
  exit 0
fi

cat > "$WORK/openssl.cnf" <<EOF
[req]
distinguished_name = dn
prompt = no
[dn]
CN = $NAME
[codesign]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
  -subj "/CN=$NAME" -config "$WORK/openssl.cnf" -extensions codesign \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem"

PW="$(/usr/bin/openssl rand -hex 16)"
PW="$PW" /usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -name "$NAME" -passout env:PW -out "$WORK/tuggler.p12"

# The passphrase is visible in the process list for the duration of this call only.
/usr/bin/security import "$WORK/tuggler.p12" -k "$KEYCHAIN" -P "$PW" -T /usr/bin/codesign

# The temp directory (with the private key) is removed by the EXIT trap.
trust_and_verify
