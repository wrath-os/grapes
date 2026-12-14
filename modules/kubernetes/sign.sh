#!/bin/sh
# Prints a node's certificate: for its name, its key or the public half of it, and a directory with
# the cluster's `ca.crt` and `ca.key`. It ends in 30 days, as it can't be revoked, and the kubelet
# renews it well before.
set -eu
umask 077
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
cat > "$made/cnf" <<CNF
[leaf]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = clientAuth
CNF
openssl pkey -in "$2" -pubout -out "$made/pub" 2>/dev/null || cp "$2" "$made/pub"
openssl x509 -new -extfile "$made/cnf" -extensions leaf \
    -not_before "$(date -u -d '1 hour ago' +%Y%m%d%H%M%SZ)" \
    -not_after "$(date -u -d '30 days' +%Y%m%d%H%M%SZ)" \
    -CA "$3/ca.crt" -CAkey "$3/ca.key" -force_pubkey "$made/pub" \
    -subj "/O=system:nodes/CN=system:node:$1"
