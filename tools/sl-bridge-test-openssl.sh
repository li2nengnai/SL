#!/usr/bin/env bash
set -euo pipefail
umask 077
[[ $# == 2 && "$1" == /* && -x "$1" && "$2" == /*/sl-bridge-private-test-* && -d "$2" && ! -L "$2" ]] || exit 2
ssl="$1"; dir="$2"
[[ "$("$ssl" version)" == 'OpenSSL 3.'* ]] || exit 2
cd "$dir"
[[ "$(pwd -P)" == "$dir" ]] || exit 2
shopt -s nullglob dotglob
initial=(*)
[[ ${#initial[@]} -eq 0 ]] || exit 2
make_root(){
  local stem="$1"
  "$ssl" genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$stem-key.pem"
  "$ssl" req -new -x509 -sha256 -days 1 -key "$stem-key.pem" -out "$stem.pem" -subj '/CN=SL temporary test only' \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' -addext 'subjectKeyIdentifier=hash'
}
make_leaf(){
  local stem="$1" ip="$2" serial="$3"
  "$ssl" genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$stem-key.pem"
  "$ssl" req -new -key "$stem-key.pem" -out "$stem.csr" -subj '/CN=SL temporary fixture'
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
