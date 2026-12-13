#!/bin/sh
# Prints who this machine is, its address and a key it made, for a member to sign. The key itself
# stays here. Asking again says the same, unless the address changed.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
[ ! -e "$state/assignment.json" ] ||
    fail "this machine is in \`$(jq -r .cluster "$state/assignment.json")\` already"
name=$(tr '[:upper:]' '[:lower:]' < /proc/sys/kernel/hostname)
case $name in
    '' | -* | *[!a-z0-9-]*)
        fail "a hostname here has letters, digits and dashes only, unlike \`$name\`" ;;
esac
address=
for network in $(jq -r '.networks[]' "$WRATH_INPUT"); do
    found=$(ip -json -4 address show to "$network" scope global)
    address=$(echo "$found" | jq -r '[.[].addr_info[]?.local][0] // ""')
    [ -z "$address" ] || break
done
[ -n "$address" ] ||
    fail "no address here is in \`networks\`: $(jq -r '.networks | join(", ")' "$WRATH_INPUT")"
mkdir -p "$pki"
[ -s "$pki/node.key" ] || {
    openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$pki/node.key.new"
    mv "$pki/node.key.new" "$pki/node.key"
}
csr=$(openssl req -new -key "$pki/node.key" -subj "/CN=$name")
jq -nc --arg name "$name" --arg address "$address" --arg csr "$csr" '$ARGS.named' | base64 -w0
echo
