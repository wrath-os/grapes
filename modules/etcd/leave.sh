#!/bin/sh
# Takes this machine out of its cluster, which the others have to agree to unless it's the last
# one or `--force` is given. What etcd held is kept aside.
set -eu
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki data=/var/lib/etcd/data
[ -e "$state/assignment.json" ] || fail "this machine is in no cluster"
case $#/${1:-} in
    0/) force= ;;
    1/--force) force=1 ;;
    *) fail "it takes \`--force\` and nothing else" ;;
esac
cluster=$(jq -r .cluster "$state/assignment.json")
. "$state/etcd.env"
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
peer=https://$NODE_IP:2380
if [ -z "$force" ]; then
    hint="\`wrath etcd leave --force\` leaves without them, and \`wrath etcd forget $NODE_NAME\` \
on another member then takes this one out"
    members=$(etcdctl member list) || fail "the cluster can't agree to it now; $hint"
    if [ "$(echo "$members" | wc -l)" -gt 1 ]; then
        members=$(echo "$members" | sed 's/, /,/g')
        id=$(echo "$members" | sed -n "s|^\([0-9a-f]*\),.*,$peer,.*|\1|p")
        ETCDCTL_ENDPOINTS=$(echo "$members" | while IFS=, read -r other _ _ _ at _; do
            [ "$other" = "$id" ] || [ -z "$at" ] || echo "$at"
        done | paste -sd ,)
        export ETCDCTL_ENDPOINTS
        # A turn it still has would hold the others up for good.
        holder=$(etcdctl get wrath/turn --print-value-only) || holder=
        [ "${holder%% *}" != "$NODE_NAME" ] || etcdctl del wrath/turn >/dev/null
        # etcd lets one go only once those it has have been connected for a few seconds.
        tries=0
        until why=$(etcdctl member remove "$id" 2>&1 >/dev/null); do
            tries=$((tries + 1))
            case $why in *"unhealthy cluster"*) ;; *) tries=60 ;; esac
            [ "$tries" -lt 60 ] ||
                fail "the cluster didn't agree to it: $(echo "$why" | tail -n 1); $hint"
            sleep 0.5
        done
    fi
fi
systemctl stop etcd.service
if [ -e "$data" ]; then
    aside=/var/lib/etcd/left-$cluster-$(date -u +%Y%m%dT%H%M%SZ)
    mv "$data" "$aside"
    echo "its data is kept in $aside"
fi
rm -rf "${state:?}/assignment.json" "${state:?}/etcd.env" "${state:?}/pki" "${state:?}/members" \
    "${state:?}/upgrading"
echo "$NODE_NAME left $cluster"
