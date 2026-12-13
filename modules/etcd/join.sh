#!/bin/sh
# Joins the cluster that answered this machine's request, and waits until it has a vote there.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
[ ! -e "$state/assignment.json" ] ||
    fail "this machine is in \`$(jq -r .cluster "$state/assignment.json")\` already"
[ "$#" -eq 1 ] || fail "it takes what \`wrath etcd admit\` printed on a member of the cluster"
bad="that isn't what \`wrath etcd admit\` prints"
answer=$(echo "$1" | base64 -d 2>/dev/null | jq -ce 'select(.cluster and .initial and .crt)' \
    2>/dev/null) || fail "$bad"
get() { echo "$answer" | jq -r ".$1"; }
cluster=$(get cluster) name=$(get name) address=$(get address) initial=$(get initial)
# These end up in paths, and in a file that the other commands source as root.
case $cluster in '' | -* | *[!a-z0-9-]*) fail "$bad" ;; esac
case $name in '' | -* | *[!a-z0-9-]*) fail "$bad" ;; esac
case $address in '' | *[!0-9.]*) fail "$bad" ;; esac
case $initial in *[!a-z0-9._:/=,-]*) fail "$bad" ;; esac
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
get ca > "$made/ca.crt"
get crt > "$made/node.crt"
get key > "$made/key"
openssl cms -decrypt -binary -in "$made/key" -inform PEM -inkey "$pki/node.key" \
    -recip "$made/node.crt" -out "$made/ca.key" 2>/dev/null ||
    fail "that answer was made for another machine, or for an older request of this one"
openssl verify -CAfile "$made/ca.crt" "$made/node.crt" >/dev/null
mv "$made/ca.crt" "$made/ca.key" "$made/node.crt" "$pki/"

peer=https://$address:2380
cat > "$state/etcd.env" <<ENV
NODE_NAME=$name
NODE_IP=$address
ETCD_INITIAL_CLUSTER_STATE=existing
ETCD_INITIAL_CLUSTER=$initial
ETCD_INITIAL_ADVERTISE_PEER_URLS=$peer
ENV
jq -n --arg cluster "$cluster" --arg initial "$initial" --arg name "$name" \
    --arg by "${WRATH_CALLER:-root}" '{kind: "etcd", cluster: $cluster, part: "member",
        peers: ($initial | split(",") | map(capture("^(?<key>[^=]*)=https://(?<value>.*):2380$"))
            | from_entries | del(.[$name])),
        by: $by, at: (now | todate)}' > "$state/assignment.json.new"
others=$(jq -r '[.peers[] | "https://\(.):2379"] | join(",")' "$state/assignment.json.new")
mv "$state/assignment.json.new" "$state/assignment.json"
systemctl start etcd.service

# It gets its vote once it has caught up, which the others decide.
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
export ETCDCTL_ENDPOINTS=$others
tries=0
while true; do
    line=$(etcdctl member list 2>/dev/null | sed 's/, /,/g' |
        sed -n "s|^\([0-9a-f]*\),.*,$peer,.*,\([a-z]*\)\$|\1 \2|p")
    [ "${line#* }" != false ] || break
    [ -z "$line" ] || etcdctl member promote "${line% *}" >/dev/null 2>&1 || true
    tries=$((tries + 1))
    [ "$tries" -lt 240 ] || fail "it has no vote in $cluster yet, and \`journalctl -u etcd\` says \
why; if the cluster's members changed since it let this machine in, \`wrath etcd leave --force\` \
and ask again"
    sleep 0.25
done
echo "$name joined $cluster"
