#!/bin/sh
# Applies who may do what in the cluster, which nodes need before they can join, and marks this
# machine as a control plane once it has.
set -eu
. /run/kubernetes/etcdctl.env
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kubectl apply --server-side --force-conflicts --field-manager=wrath -f /etc/kubernetes/access.json
# Roles a line of `services.kubernetes.access` gave go when the line does.
jq '[.items[].metadata.name]' /etc/kubernetes/access.json > "$RUNTIME_DIRECTORY/kept"
kubectl get clusterrolebinding -l wrath.build/access -o json |
    jq -r --slurpfile kept "$RUNTIME_DIRECTORY/kept" \
        '.items[].metadata.name | select(. as $name | $kept[0] | index($name) | not)' |
    while read -r old; do kubectl delete clusterrolebinding "$old"; done
# Whose turn it is to upgrade.
kubectl -n kube-system get configmap wrath-upgrade >/dev/null 2>&1 ||
    kubectl -n kube-system create configmap wrath-upgrade
# Which machines were let in, and which were taken out again.
kubectl -n kube-system get configmap wrath-machines >/dev/null 2>&1 ||
    kubectl -n kube-system create configmap wrath-machines
# The one that made the cluster wasn't let in by another.
assignment=/var/lib/kubernetes/assignment.json
if [ -e "$assignment" ]; then
    kubectl -n kube-system get configmap wrath-machines -o json |
        jq --slurpfile mine "$assignment" '($mine[0] | "machine." + .name) as $key
            | if .data[$key] then empty
              else .data[$key] = ($mine[0] | {part, address, host, by, at} | tojson) end' |
        if read -r first; then { echo "$first"; cat; } | kubectl replace -f -; fi
fi
# Clusters made before nodes' renewals were looked at have this, which approves them all.
kubectl delete clusterrolebinding wrath:node-renew --ignore-not-found
until kubectl get node "$NODE_NAME" >/dev/null 2>&1; do
    sleep 2
done
kubectl label --overwrite node "$NODE_NAME" node-role.kubernetes.io/control-plane=
