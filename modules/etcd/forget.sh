#!/bin/sh
# Takes a machine that won't be back out of the cluster, so it doesn't count any more. One that was
# let in and never joined has no name there, and goes by its address.
set -eu
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
[ -e "$state/assignment.json" ] || fail "this machine is in no cluster"
[ "$#" -eq 1 ] && [ -n "$1" ] || fail "name the machine to forget"
. "$state/etcd.env"
[ "$1" != "$NODE_NAME" ] && [ "$1" != "$NODE_IP" ] ||
    fail "\`wrath etcd leave\` takes this machine itself out"
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
members=$(etcdctl member list)
id=$(echo "$members" | sed 's/, /,/g' | while IFS=, read -r id _ name peer _; do
    if [ "$name" = "$1" ] || [ "$peer" = "https://$1:2380" ]; then echo "$id"; fi
done)
[ -n "$id" ] || fail "there's no member \`$1\`"
# Nobody waits for one that won't be back.
name=$(echo "$members" | sed -n "s/^$id, [^,]*, \([^,]*\),.*/\1/p")
holder=$(etcdctl get wrath/turn --print-value-only) || holder=
[ -z "$name" ] || [ "${holder%% *}" != "$name" ] || etcdctl del wrath/turn >/dev/null
# etcd lets one go only once those that answer have been connected for a few seconds.
tries=0
until why=$(etcdctl member remove "$id" 2>&1 >/dev/null); do
    tries=$((tries + 1))
    case $why in *"unhealthy cluster"*) ;; *) tries=60 ;; esac
    [ "$tries" -lt 60 ] || fail "the cluster didn't agree to it: $(echo "$why" | tail -n 1)"
    sleep 0.5
done
echo "forgot $1"
echo "It still has the cluster's keys. If somebody else may have them now, make a new cluster."
