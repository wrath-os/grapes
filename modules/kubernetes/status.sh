#!/bin/sh
# Shows this node and, from a control plane, the cluster's nodes and etcd's members.
set -eu
if [ ! -e /run/kubernetes/node.env ]; then
    echo "in no cluster, and free to join one"
    exit 0
fi
. /run/kubernetes/node.env
echo "$NODE_NAME at $NODE_IP"
systemctl list-units --all --plain --no-legend --output=json \
    'kube*.service' etcd.service containerd.service flanneld.service |
    jq -r '.[] | select(.active != "active")
        # These run now and then, or once.
        | select(.active == "failed" or (.unit | IN("kubernetes.service",
            "kubernetes-compare.service",
            "kubernetes-renew.service", "kubernetes-report.service",
            "kubernetes-snapshot.service", "kubernetes-upgraded.service") | not))
        | "  \(.unit) is \(.active) (\(.sub))"'
[ -e /run/kubernetes/admin.kubeconfig ] || exit 0
. /run/kubernetes/etcdctl.env
if [ ! -e "$JOINED" ]; then
    echo "  in no cluster yet: it joins one that another control plane has," \
        "or \`wrath kube bootstrap\` makes one"
    exit 0
fi
echo
echo etcd
etcdctl member list | sed 's/, /,/g' | while IFS=, read -r _ _ name peer _ learner; do
    [ "$learner" = true ] && vote="catching up" || vote=votes
    printf '  %s\t%s\t%s\n' "${name:-not started}" "$peer" "$vote"
done
echo
kubectl --kubeconfig=/run/kubernetes/admin.kubeconfig get nodes -o wide
