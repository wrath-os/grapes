#!/bin/sh
# Prints what a control plane needs to let this machine into its cluster: who it is, its address,
# what it's set up for, and a key to sign. The machine's host key signs all of it, so a cluster
# knows the machine when it's installed again. The keys themselves stay here.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/kubernetes host=/etc/ssh/ssh_host_ed25519_key
[ ! -e "$state/assignment.json" ] ||
    fail "this machine is in \`$(jq -r .cluster "$state/assignment.json")\` already"
# The key says who the machine is, also where SSH doesn't run. Installing one gives it the key
# its configuration has; one that has none makes it here, once.
if [ ! -s "$host" ]; then
    mkdir -p "${host%/*}"
    ssh-keygen -q -t ed25519 -N '' -C "" -f "$host" </dev/null ||
        fail "this machine has no host key at $host, and can't make one"
fi
name=$(tr '[:upper:]' '[:lower:]' < /proc/sys/kernel/hostname)
case $name in
    '' | -* | *[!a-z0-9-]*)
        fail "a hostname here has letters, digits and dashes only, unlike \`$name\`" ;;
esac
address=
for network in $(jq -r '.node_networks[]' "$WRATH_INPUT"); do
    address=$(ip -json -4 address show to "$network" scope global |
        jq -r '[.[].addr_info[]?.local][0] // ""')
    [ -z "$address" ] || break
done
[ -n "$address" ] || fail "no address here is in \`node_networks\`: \
$(jq -r '.node_networks | join(", ")' "$WRATH_INPUT")"
mkdir -p "$state"
part=worker seal=
if [ "$(jq -r .control_plane "$WRATH_INPUT")" = true ]; then
    # What the cluster's keys are encrypted to on their way here.
    part=control-plane
    [ -s "$state/node.age" ] || {
        age-keygen -o "$state/node.age.new" 2>/dev/null
        mv "$state/node.age.new" "$state/node.age"
    }
    seal=$(age-keygen -y "$state/node.age")
fi
[ -s "$state/node.key" ] || {
    openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$state/node.key.new"
    mv "$state/node.key.new" "$state/node.key"
}
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
openssl pkey -in "$state/node.key" -pubout -out "$made/pub"
jq -c --arg name "$name" --arg address "$address" --rawfile key "$made/pub" \
    --arg host "$(ssh-keygen -y -f "$host" | cut -d' ' -f1,2)" \
    --arg part "$part" --arg seal "$seal" '{
        name: $name, part: $part, address: $address, key: $key, host: $host, seal: $seal, runs,
        shares
    }' \
    "$WRATH_INPUT" > "$made/request"
ssh-keygen -q -Y sign -f "$host" -n wrath-kubernetes "$made/request" 2>/dev/null
jq -nc --rawfile request "$made/request" --rawfile signature "$made/request.sig" '$ARGS.named' |
    base64 -w0
echo
