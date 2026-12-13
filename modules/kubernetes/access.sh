#!/bin/sh
# Applies who may do what in the cluster, which nodes need before they can join, and marks this
# machine as a control plane once it has.
set -eu
. /run/kubernetes/etcdctl.env
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kubectl apply --server-side --force-conflicts --field-manager=wrath -f /etc/kubernetes/access.json
# Whose turn it is to upgrade.
kubectl -n kube-system get configmap wrath-upgrade >/dev/null 2>&1 ||
    kubectl -n kube-system create configmap wrath-upgrade
until kubectl get node "$NODE_NAME" >/dev/null 2>&1; do
    sleep 2
done
kubectl label --overwrite node "$NODE_NAME" node-role.kubernetes.io/control-plane=
