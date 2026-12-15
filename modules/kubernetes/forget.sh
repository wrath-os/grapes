#!/bin/sh
# Takes a machine that won't be back out of the cluster: its node, and its vote in etcd.
set -eu
fail() { echo "error: $1" >&2; exit 2; }
[ -e /run/kubernetes/etcdctl.env ] || fail "this machine is in no cluster"
. /run/kubernetes/etcdctl.env
[ "$#" -eq 1 ] || fail "name the machine to forget, as \`wrath kube status\` shows it"
case $1 in
    '' | -*) fail "\`$1\` isn't a machine's name" ;;
esac
[ "$1" != "$NODE_NAME" ] || fail "run this on another control plane than the one to forget"
# A member that never started has no name, only its address.
peer=$(jq -r --arg name "$1" '.control_planes[$name] // "" | "https://\(.):2380"' \
    /var/lib/kubernetes/membership.json)
members=$(etcdctl member list)
echo "$members" | sed 's/, /,/g' | while IFS=, read -r id _ name at _; do
    if [ "$name" = "$1" ] || { [ -z "$name" ] && [ "$at" = "$peer" ]; }; then
        etcdctl member remove "$id"
    fi
done
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
# One that was let in can't come back with the certificate it has.
tries=0
until kubectl -n kube-system get configmap wrath-machines -o json |
    jq --arg name "$1" --arg assigned "$ASSIGNED" '(.data["machine." + $name]
            // if $assigned == "1" then {at: (now | todate)} | tojson else null end) as $entry
        | if $entry then .data["gone." + $name] = $entry | del(.data["machine." + $name])
          else . end' | kubectl replace -f - >/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -lt 5 ] || fail "writing down that $1 is gone failed"
    sleep 1
done
kubectl delete node --ignore-not-found -- "$1"
