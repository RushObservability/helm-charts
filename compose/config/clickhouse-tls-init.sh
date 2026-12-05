#!/bin/sh
set -eu
umask 077

server_dir=/var/lib/clickhouse-tls
trust_dir=/var/lib/clickhouse-ca
if [ ! -s "$server_dir/tls.crt" ] || [ ! -s "$server_dir/tls.key" ] || [ ! -s "$server_dir/ca.crt" ]; then
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/ca.key"
    openssl req -new -x509 -key "$tmp/ca.key" -out "$tmp/ca.crt" -days 3650 \
        -subj '/CN=Rush Local ClickHouse CA' -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
        -addext 'keyUsage=critical,keyCertSign,cRLSign'
    openssl genpkey -quiet -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "$tmp/tls.key"
    openssl req -new -key "$tmp/tls.key" -out "$tmp/tls.csr" -subj '/CN=clickhouse'
    cat > "$tmp/server.ext" <<'EXT'
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectAltName=DNS:clickhouse,DNS:localhost,IP:127.0.0.1
EXT
    openssl x509 -req -in "$tmp/tls.csr" -CA "$tmp/ca.crt" -CAkey "$tmp/ca.key" \
        -CAcreateserial -days 3650 -extfile "$tmp/server.ext" -out "$tmp/tls.crt"
    # Publish the leaf last so a retry replaces any incomplete pair.
    rm -f "$server_dir/tls.crt"
    install -m 0444 "$tmp/ca.crt" "$server_dir/ca.crt"
    install -m 0400 -o 101 -g 101 "$tmp/tls.key" "$server_dir/tls.key"
    install -m 0444 "$tmp/tls.crt" "$server_dir/.tls.crt"
    mv "$server_dir/.tls.crt" "$server_dir/tls.crt"
fi
install -m 0444 "$server_dir/ca.crt" "$trust_dir/.ca.crt"
mv "$trust_dir/.ca.crt" "$trust_dir/ca.crt"
