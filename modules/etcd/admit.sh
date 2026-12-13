#!/bin/sh
# Lets a machine in: signs the certificate it asked for, tells the cluster to expect it, and prints
# what it joins with. The authority's key is in that, as any member can admit another, encrypted to
# the key of the machine that asked.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
[ -e "$state/assignment.json" ] || fail "this machine is in no cluster to let another in"
[ "$#" -eq 1 ] || fail "it takes what \`wrath etcd request\` printed on the machine to let in"
request=$(echo "$1" | base64 -d 2>/dev/null | jq -ce 'select(.name and .address and .csr)' \
    2>/dev/null) || fail "that isn't what \`wrath etcd request\` prints"
name=$(echo "$request" | jq -r .name) address=$(echo "$request" | jq -r .address)
case $name in '' | -* | *[!a-z0-9-]*) fail "\`$name\` isn't a machine's name" ;; esac
case $address in '' | *[!0-9.]*) fail "\`$address\` isn't an address" ;; esac
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
peer=https://$address:2380
# Each member as `id,status,name,peer,client,learner`. One that hasn't started has no name.
members() { etcdctl member list | sed 's/, /,/g'; }
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
cat > "$made/leaf" <<CNF
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyAgreement
extendedKeyUsage = serverAuth, clientAuth
subjectAltName = DNS:$name, DNS:localhost, IP:127.0.0.1, IP:$address
CNF
# From an hour ago, for a machine whose clock is behind.
echo "$request" | jq -r .csr | openssl x509 -req -CA "$pki/ca.crt" -CAkey "$pki/ca.key" \
    -not_before "$(date -u -d '1 hour ago' +%Y%m%d%H%M%SZ)" \
    -not_after "$(date -u -d '10 years' +%Y%m%d%H%M%SZ)" \
    -extfile "$made/leaf" -out "$made/crt" 2>/dev/null ||
    fail "the request's signature isn't right"
openssl cms -encrypt -binary -aes256 -in "$pki/ca.key" -outform PEM -out "$made/key" "$made/crt"
all=$(members) || fail "the cluster doesn't answer, so it can't agree to another member"
while IFS=, read -r id _ other at _; do
    if [ -z "$other" ] && [ "$at" = "$peer" ]; then
        # Admitted before, and never started.
        etcdctl member remove "$id" >/dev/null
    elif [ "$other" = "$name" ] || [ "$at" = "$peer" ]; then
        fail "the cluster has \`$other\` at ${at#https://} already; \`wrath etcd forget $other\` \
takes out one that's gone"
    fi
done <<ALL
$all
ALL
# etcd takes another member only once those it has have been connected for a few seconds, and has
# one at a time catch up. It makes an id of the address and the time in seconds, so a machine that's
# forgotten and let in again at once gets the removed one's, and isn't found.
tries=0
until why=$(etcdctl member add "$name" --learner --peer-urls="$peer" 2>&1 >/dev/null); do
    case $why in
        *"unhealthy cluster"* | *"too many learner"* | *"member not found"*) ;;
        *) fail "the cluster didn't take $name: $(echo "$why" | tail -n 1)" ;;
    esac
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || fail "the cluster isn't well enough to take $name; \`wrath etcd \
status\` shows how it is"
    sleep 0.5
done
# NAME=PEER for each, and the new one's name, which it has none of until it starts.
initial=$(members | sed -e "s|^[^,]*,[^,]*,,$peer,.*|$name=$peer|" \
    -e 's|^[^,]*,[^,]*,\([^,]*\),\([^,]*\),.*|\1=\2|' | paste -sd ,)
jq -nc --arg cluster "$(jq -r .cluster "$state/assignment.json")" --arg name "$name" \
    --arg address "$address" --arg initial "$initial" --rawfile ca "$pki/ca.crt" \
    --rawfile crt "$made/crt" --rawfile key "$made/key" '$ARGS.named' | base64 -w0
echo
