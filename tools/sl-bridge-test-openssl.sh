#!/usr/bin/env bash
set -euo pipefail
umask 077
# This compatibility gate is for disposable, loopback-only test certificates.
# It does not select Apple/Node TLS, production certificate tooling, or IPA signing.
probe() {
  local cli="$1" version req x509 gen
  [[ "$cli" == /* && -x "$cli" ]] || return 1
  version="$("$cli" version 2>/dev/null)" || return 1
  case "$version" in 'OpenSSL 1.1.1w '*|'OpenSSL 3.'*) ;; *) return 1 ;; esac
  req="$("$cli" req -help 2>&1 || true)"
  x509="$("$cli" x509 -help 2>&1 || true)"
  gen="$("$cli" genpkey -help 2>&1 || true)"
  [[ "$req" == *-addext* && "$req" == *-config* && "$req" == *-subj* &&
     "$x509" == *-extfile* && "$x509" == *-set_serial* && "$x509" == *-outform* &&
     "$gen" == *-pkeyopt* && "$gen" == *-algorithm* ]] || return 1
  printf '%s\n' "$version"
}
[[ $# == 2 ]] || exit 2
if [[ "$1" == --probe ]]; then probe "$2"; exit $?; fi
[[ "$2" == /*/sl-bridge-private-test-* && -d "$2" && ! -L "$2" ]] || exit 2
ssl="$1"; dir="$2"
probe "$ssl" >/dev/null || exit 2
cd "$dir"
[[ "$(pwd -P)" == "$dir" ]] || exit 2
shopt -s nullglob dotglob
initial=(*)
[[ ${#initial[@]} -eq 0 ]] || exit 2
printf '%s\n' '[req]' 'distinguished_name=req_subject' 'prompt=no' '[req_subject]' 'CN=SL disposable fixture' > req-test.conf
make_root(){
  local stem="$1"
  "$ssl" genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out "$stem-key.pem"
  "$ssl" req -config req-test.conf -new -x509 -sha256 -days 1 -key "$stem-key.pem" -out "$stem.pem" -subj '/CN=SL temporary test only' \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' -addext 'subjectKeyIdentifier=hash'
}
make_leaf(){
  local stem="$1" ip="$2" serial="$3"
  "$ssl" genpkey -algorithm EC -pkeyopt ec_paramgen_curve:prime256v1 -out "$stem-key.pem"
  "$ssl" req -config req-test.conf -new -key "$stem-key.pem" -out "$stem.csr" -subj '/CN=SL temporary fixture'
  printf '%s\n' 'basicConstraints=critical,CA:FALSE' 'keyUsage=critical,digitalSignature' 'extendedKeyUsage=serverAuth' "subjectAltName=IP:$ip" > "$stem.ext"
  "$ssl" x509 -req -in "$stem.csr" -CA root.pem -CAkey root-key.pem -set_serial "$serial" -days 1 \
    -sha256 -extfile "$stem.ext" -out "$stem-leaf.pem"
  "$ssl" x509 -in "$stem-leaf.pem" -outform DER -out "$stem-leaf.der"
  cat "$stem-leaf.pem" root.pem > "$stem-chain.pem"
}
make_root root
make_root untrusted-root
"$ssl" x509 -in root.pem -outform DER -out root.der
make_leaf loopback 127.0.0.1 123
make_leaf incorrect-san 127.0.0.2 124
make_leaf synthetic-tailnet 100.64.0.5 125
make_leaf renewed-tailnet 100.64.0.5 126
