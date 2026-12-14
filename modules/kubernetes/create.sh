#!/bin/sh
# Begins a new cluster on this machine, which its configuration makes a control plane, and prints
# its keys encrypted to the people named, for the day every control plane is gone. `kube bootstrap`
# then starts it. With `--keys`, it has the keys of a cluster that's lost, to start it again from a
# snapshot.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
usage="it takes the cluster's name, and \`--keys-for\` with an age or SSH public key for each \
person who keeps a copy of its keys"
state=/var/lib/kubernetes run=/run/kubernetes
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
cluster= sealed=
: > "$made/people"
while [ "$#" -gt 0 ]; do
    case $1 in
        --keys-for) [ -n "${2:-}" ] || fail "$usage"; echo "$2" >> "$made/people"; shift 2 ;;
        --keys) [ -n "${2:-}" ] || fail "$usage"; sealed=$2; shift 2 ;;
        -*) fail "$usage" ;;
        *) [ -z "$cluster" ] || fail "$usage"; cluster=$1; shift ;;
    esac
done
[ -n "$cluster" ] || fail "$usage"
case $cluster in
    -* | *[!a-z0-9-]*) fail "a cluster's name has lowercase letters, digits and dashes" ;;
esac
[ -s "$made/people" ] || [ -n "$sealed" ] ||
    fail "$usage; without a copy, its snapshots are no good"
# Says so when it's in a cluster already, and makes what the rest starts from.
/run/system/bin/wrath kube request | base64 -d | jq -r .request > "$made/request"
name=$(jq -r .name "$made/request") address=$(jq -r .address "$made/request")
[ ! -e /var/lib/etcd/member/wal ] ||
    fail "etcd here has a cluster's data already, in /var/lib/etcd"

if [ -n "$sealed" ]; then
    echo "$sealed" | base64 -d 2>/dev/null |
        age -d -i "$state/node.age" > "$made/keys" 2>/dev/null ||
        fail "those keys aren't encrypted to this machine"
else
    echo "making $cluster's keys" >&2
    mkdir "$made/new"
    jq -n --arg cluster "$cluster" '{cluster: $cluster}' > "$made/input"
    (cd "$made/new" && WRATH_INPUT=$made/input "${0%/*}/kube-keys")
    # Its machines each have a certificate, so there's no token that lets any machine in.
    jq 'del(.token)' "$made/new/kubernetes-control-plane" > "$made/keys"
fi
jq -e '[."ca.crt", ."ca.key", ."etcd-ca.key", .encryption] | all(strings)' "$made/keys" \
    >/dev/null 2>&1 || fail "those aren't a cluster's keys"
if [ -s "$made/people" ]; then
    age -a -R "$made/people" "$made/keys" > "$made/copy" 2> "$made/why" ||
        fail "the keys can't be encrypted to them: $(tail -n 1 "$made/why")"
fi

jq -j '."ca.crt"' "$made/keys" > "$made/ca.crt"
jq -j '."ca.key"' "$made/keys" > "$made/ca.key"
"${0%/*}/kube-sign" "$name" "$state/node.key" "$made" > "$made/crt"
jq -c --arg cluster "$cluster" --arg by "${WRATH_CALLER:-root}" --rawfile ca "$made/ca.crt" \
    --rawfile crt "$made/crt" '{
        kind: "kubernetes", cluster: $cluster, part: "control-plane", name, address, host,
        peers: {(.name): .address}, by: $by, at: (now | todate), ca: $ca, crt: $crt
    }' "$made/request" > "$made/answer"
install -m 600 "$made/keys" "$state/keys.json.new"
mv "$state/keys.json.new" "$state/keys.json"
"${0%/*}/kube-join" --created "$made/answer" >&2
[ ! -s "$made/people" ] || cat "$made/copy"
echo "$cluster has its keys on $name; \`wrath kube bootstrap\` there starts it" >&2
