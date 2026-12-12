#!/bin/sh
# Makes a cluster's keys: its three certificate authorities, for the API, etcd and the API's
# extensions, the key service accounts' tokens are signed with, the one Secrets are encrypted
# with in etcd, and the token nodes join with. Control planes get all of it; every node gets the
# authority's certificate and the token.
set -eu
cluster=$(jq -r .cluster "$WRATH_INPUT")

cat > openssl.cnf <<'CNF'
[req]
distinguished_name = name
[name]
[ca]
basicConstraints = critical, CA:TRUE
keyUsage = critical, digitalSignature, keyCertSign, cRLSign
subjectKeyIdentifier = hash
CNF

key() {
    openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$1"
}

authority() { # authority FILE NAME
    key "$1.key"
    openssl req -new -x509 -config openssl.cnf -extensions ca -days 7300 \
        -key "$1.key" -subj "/CN=$2" -out "$1.crt"
}

authority ca "$cluster"
authority etcd-ca "$cluster etcd"
authority front-proxy-ca "$cluster front proxy"
key service-accounts.key
openssl pkey -in service-accounts.key -pubout -out service-accounts.pub
openssl rand -base64 32 > encryption
openssl rand -hex 32 > token

jq -n --rawfile encryption encryption --rawfile token token \
    --rawfile ca_crt ca.crt --rawfile ca_key ca.key \
    --rawfile etcd_crt etcd-ca.crt --rawfile etcd_key etcd-ca.key \
    --rawfile front_crt front-proxy-ca.crt --rawfile front_key front-proxy-ca.key \
    --rawfile accounts_key service-accounts.key --rawfile accounts_pub service-accounts.pub '{
        "ca.crt": $ca_crt, "ca.key": $ca_key,
        "etcd-ca.crt": $etcd_crt, "etcd-ca.key": $etcd_key,
        "front-proxy-ca.crt": $front_crt, "front-proxy-ca.key": $front_key,
        "service-accounts.key": $accounts_key, "service-accounts.pub": $accounts_pub,
        encryption: ($encryption | rtrimstr("\n")), token: ($token | rtrimstr("\n"))
    }' > kubernetes-control-plane
jq '{"ca.crt", token}' kubernetes-control-plane > kubernetes-node
