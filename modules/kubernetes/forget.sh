#!/bin/sh
# Takes a machine that won't be back out of the cluster: its node, and its vote in etcd.
set -eu
. /run/kubernetes/etcdctl.env
fail() { echo "error: $1" >&2; exit 2; }
[ "$#" -eq 1 ] || fail "name the machine to forget, as \`wrath kube status\` shows it"
case $1 in
    '' | -*) fail "\`$1\` isn't a machine's name" ;;
esac
[ "$1" != "$NODE_NAME" ] || fail "run this on another control plane than the one to forget"
# A member that never started has no name, only its address.
peer=$(jq -r --arg name "$1" '.control_planes[$name] // "" | "https://\(.):2380"' "$WRATH_INPUT")
members=$(etcdctl member list)
echo "$members" | sed 's/, /,/g' | while IFS=, read -r id _ name at _; do
    if [ "$name" = "$1" ] || { [ -z "$name" ] && [ "$at" = "$peer" ]; }; then
        etcdctl member remove "$id"
    fi
done
kubectl --kubeconfig=/run/kubernetes/admin.kubeconfig delete node --ignore-not-found -- "$1"
