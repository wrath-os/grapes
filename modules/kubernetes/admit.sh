#!/bin/sh
# Lets a machine in: checks what `kube request` printed there, signs a certificate for that one
# name, writes down in the cluster which machine it is, and prints what it joins with. With
# `--replace`, the name may have belonged to another machine. A control plane gets the cluster's
# keys too, so it has a command of its own, `kube admit-control-plane`, which fewer people may be
# allowed.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
replace=
[ "${1:-}" != --replace ] || { replace=1; shift; }
[ "$#" -eq 1 ] || fail "it takes what \`wrath kube request\` printed on the machine to let in"
[ -e /run/kubernetes/etcdctl.env ] || fail "this machine is in no cluster"
. /run/kubernetes/etcdctl.env
[ -e "$JOINED" ] || fail "this control plane is in no cluster to let another machine in"
run=/run/kubernetes record=/var/lib/kubernetes/membership.json
export KUBECONFIG=$run/admin.kubeconfig
kube() { kubectl --request-timeout=15s "$@"; }
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
bad="that isn't what \`wrath kube request\` prints"
echo "$1" | base64 -d 2>/dev/null > "$made/sent" || fail "$bad"
jq -je '.request | strings' "$made/sent" > "$made/request" 2>/dev/null || fail "$bad"
jq -je '.signature | strings' "$made/sent" > "$made/signature" 2>/dev/null || fail "$bad"
get() { jq -r ".$1 // \"\"" "$made/request" 2>/dev/null || fail "$bad"; }
name=$(get name) address=$(get address) host=$(get host) runs=$(get runs)
case $name in '' | -* | *[!a-z0-9-]*) fail "\`$name\` isn't a machine's name" ;; esac
case $address in '' | *[!0-9.]*) fail "\`$address\` isn't an address" ;; esac
case ${host#ssh-ed25519 } in '' | "$host" | *[!A-Za-z0-9+/=]*) fail "$bad" ;; esac
case $runs in 1.[0-9][0-9]) ;; *) fail "$bad" ;; esac
part=$(get part) admits=$(jq -r '.admits // "worker"' "$WRATH_INPUT") seal=$(get seal)
case $part/$admits in
    worker/worker) ;;
    control-plane/control-plane) case $seal in age1*) ;; *) fail "$bad" ;; esac ;;
    control-plane/worker)
        fail "$name is a control plane, which \`kube admit-control-plane\` lets in" ;;
    worker/control-plane) fail "$name is a worker, which \`kube admit\` lets in" ;;
    *) fail "$bad" ;;
esac
echo "machine $host" > "$made/signers"
ssh-keygen -q -Y verify -f "$made/signers" -I machine -n wrath-kubernetes -s "$made/signature" \
    < "$made/request" >/dev/null 2>&1 || fail "the request isn't signed by the host key it names"

# What every node has to have the same, as units and firewalls are made from it.
differs=$(jq -rn --slurpfile here "$WRATH_INPUT" --slurpfile there "$made/request" '
    $here[0].shares | to_entries[] | select($there[0].shares[.key] != .value)
    | "`\(.key)` is \($there[0].shares[.key] // "unset") there and \(.value) in the cluster"')
[ -z "$differs" ] || fail "$name isn't set up as this cluster's nodes are: $differs"
acts=$(jq -r .runs "$WRATH_INPUT")
[ "${runs#1.}" -le "${acts#1.}" ] ||
    fail "$name has Kubernetes $runs, newer than the cluster's $acts"
[ "${runs#1.}" -ge $((${acts#1.} - 3)) ] || fail "$name has Kubernetes $runs, too old for $acts"

# Also while it hasn't joined yet, or is away: its name would be good for what it runs.
plane="$name is one of the cluster's control planes; \`wrath kube forget $name\` takes it out first"
! jq -e --arg name "$name" '.control_planes | has($name)' "$record" >/dev/null ||
    fail "$plane"
nodes=$(kube get nodes -o json) || fail "the cluster's API doesn't answer here"
# A cluster that was just made has no list for a moment.
tries=0
until machines=$(kube -n kube-system get configmap wrath-machines -o json 2>"$made/why"); do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] ||
        fail "the cluster has nowhere to write machines down: $(tail -n 1 "$made/why")"
    sleep 1
done
# One that was let in a moment ago may not be in that list yet.
! echo "$machines" | jq -e --arg name "$name" \
    '.data["machine." + $name] // "{}" | fromjson | .part == "control-plane"' >/dev/null ||
    fail "$plane"
known=$(echo "$machines" | jq -r --arg name "$name" \
    '.data["machine." + $name, "gone." + $name] // empty | fromjson | .host' | head -n 1)
there=$(echo "$nodes" | jq -r --arg name "$name" 'any(.items[]; .metadata.name == $name)')
if [ -z "$known" ] && [ "$there" = true ]; then
    fail "the cluster has a $name already, which its configuration put there"
elif [ -n "$known" ] && [ "$known" != "$host" ] && [ -z "$replace" ]; then
    fail "$name was another machine, with another host key; \`--replace\` gives this one its name"
fi
other=$(jq -rn --argjson nodes "$nodes" --argjson machines "$machines" \
    --slurpfile input "$record" --arg name "$name" --arg address "$address" '[
        ($nodes.items[] | {name: .metadata.name, at: .status.addresses[]?.address}),
        ($machines.data // {} | to_entries[] | select(.key | startswith("machine."))
            | {name: .key[8:], at: (.value | fromjson | .address)}),
        ($input[0].control_planes | to_entries[] | {name: .key, at: .value})
    ] | map(select(.at == $address and .name != $name) | .name)[0] // ""')
[ -z "$other" ] || fail "$other has the address $address already"

get key > "$made/pub"
openssl pkey -pubin -in "$made/pub" -noout 2>/dev/null || fail "$bad"
"${0%/*}/kube-sign" "$name" "$made/pub" "$run" > "$made/crt"
: > "$made/keys"
[ "$part" = worker ] ||
    age -r "$seal" /var/lib/kubernetes/keys.json | base64 -w0 > "$made/keys"

# This fails when someone else changed it since it was read, rather than undo what they did.
entry=$(jq -nc --arg address "$address" --arg host "$host" --arg by "${WRATH_CALLER:-root}" \
    --arg part "$part" '{part: $part, address: $address, host: $host, by: $by, at: (now | todate)}')
echo "$machines" | jq --arg name "$name" --arg entry "$entry" \
    '.data["machine." + $name] = $entry | del(.data["gone." + $name])' |
    kube replace -f - >/dev/null || fail "writing $name down failed; try again"
# The control planes here are up to half a minute behind; those let in since are written down.
jq -c --arg name "$name" --arg address "$address" --arg by "${WRATH_CALLER:-root}" \
    --arg part "$part" --arg host "$host" --rawfile ca "$run/ca.crt" \
    --rawfile crt "$made/crt" --rawfile keys "$made/keys" --argjson machines "$machines" '{
        kind: "kubernetes", cluster, part: $part, name: $name, address: $address, host: $host,
        peers: (.control_planes + ($machines.data // {} | with_entries(
            select(.key | startswith("machine.")) | .value |= fromjson
            | select(.value.part == "control-plane") | {key: .key[8:], value: .value.address}))),
        by: $by, at: (now | todate), ca: $ca, crt: $crt, keys: $keys
    }' "$record" | base64 -w0
echo
