#!/bin/sh
# Takes this machine out of its cluster: moves its pods to other nodes, gives up its vote if it's a
# control plane, stops what's left, and removes what it had of the cluster, its keys too. With
# `--force`, it doesn't wait for pods to move. With `--erase`, the last control plane goes as well,
# and the cluster with it. Snapshots stay.
set -eu
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/kubernetes
# Nothing else changes the node meanwhile, such as `kube prepare` writing back what this removes.
exec 9> /run/kubernetes.lock
flock 9
[ -e "$state/membership.json" ] || fail "this machine is in no cluster"
force= erase=
case $#/${1:-} in
    0/) ;;
    1/--force) force=1 ;;
    1/--erase) force=1 erase=1 ;;
    *) fail "it takes \`--force\` or \`--erase\`, and nothing else" ;;
esac
cluster=$(jq -r .cluster "$state/membership.json") name=$(jq -r .name "$state/membership.json")
export KUBECONFIG=/var/lib/kubelet/kubeconfig
OTHERS= JOINED=/var/lib/etcd/member/wal
controls=$(jq -r 'select(.part == "control-plane") | 1' "$state/membership.json")
if [ -n "$controls" ]; then
    [ ! -e /run/kubernetes/etcdctl.env ] || . /run/kubernetes/etcdctl.env
    # etcd knows best which others there are. The list in OTHERS is up to half a minute behind, and
    # is what's left to go by when etcd doesn't run here.
    if [ -e "$JOINED" ] && members=$(etcdctl --command-timeout=10s member list -w json); then
        OTHERS=$(echo "$members" | jq -r --arg at "https://$NODE_IP:2380" '[.members[]
            | select((.peerURLs | index($at) | not) and (.isLearner | not)) | .clientURLs[]?]
            | join(",")')
    fi
    [ -n "$OTHERS$erase" ] || [ ! -e "$JOINED" ] || fail "$name is $cluster's only control plane; \
\`wrath kube leave --erase\` ends the cluster and what's in it"
fi
if [ -z "$force" ]; then
    hint="\`wrath kube leave --force\` leaves without waiting"
    kubectl cordon "$name" >&2 || fail "the cluster can't keep new pods off $name; $hint"
    ends=$(($(date +%s) + 600))
    while true; do
        # A DaemonSet's pods and the node's own stay with it.
        pods=$(kubectl get pods -A --field-selector="spec.nodeName=$name" -o json | jq -c '.items[]
            | select(.status.phase != "Succeeded" and .status.phase != "Failed")
            | select(any(.metadata.ownerReferences[]?;
                .controller and (.kind | IN("DaemonSet", "Node"))) | not)
            | {apiVersion: "policy/v1", kind: "Eviction",
                metadata: {namespace: .metadata.namespace, name: .metadata.name}}')
        [ -n "$pods" ] || break
        [ "$(date +%s)" -lt "$ends" ] || fail "not all pods moved off $name in 10 minutes; $hint"
        echo "$pods" | while read -r pod; do
            at=$(echo "$pod" | jq -r '.metadata | "\(.namespace)/pods/\(.name)"')
            echo "$pod" | kubectl create -f - --raw "/api/v1/namespaces/$at/eviction" \
                >/dev/null 2>&1 || true
        done
        sleep 3
    done
fi
if [ -n "$controls" ] && [ -z "$erase" ] && [ -e "$JOINED" ]; then
    # Its API closes first: without etcd it would take connections it can't answer, for a while.
    systemctl stop kube-apiserver.service
    stay() { systemctl start kube-apiserver.service; fail "$1"; }
    id=$(ETCDCTL_ENDPOINTS=$OTHERS etcdctl --command-timeout=10s member list | sed 's/, /,/g' |
        sed -n "s|^\([0-9a-f]*\),.*,https://$NODE_IP:2380,.*|\1|p") ||
        stay "the other control planes' etcd doesn't answer, so $name can't give up its vote"
    [ -z "$id" ] || ETCDCTL_ENDPOINTS=$OTHERS etcdctl member remove "$id" >&2 ||
        stay "etcd doesn't let $name go, as too few control planes would be left"
fi
systemctl stop kubelet.service
# Pods go on without the kubelet, so they're stopped on their own.
crictl rmp --all --force >/dev/null 2>&1 || echo "some pods didn't stop; a reboot ends them" >&2
systemctl stop kubernetes.service kubernetes.target
# The next cluster gives this node other addresses for its pods.
for link in cni0 flannel.1 flannel-wg; do
    ip link delete "$link" 2>/dev/null || true
done
[ -z "$controls" ] || rm -rf /var/lib/etcd/member "$state/pki" "$state/keys.json"
rm -rf /var/lib/cni /run/flannel /run/kubernetes
rm -rf /var/lib/kubelet/pki /var/lib/kubelet/kubeconfig /var/lib/kubelet/cpu_manager_state \
    /var/lib/kubelet/memory_manager_state
rm -f "$state/membership.json" "$state/asked" "$state/bootstrap"
[ -z "$erase" ] || { echo "$name left $cluster, which is gone"; exit 0; }
echo "$name left $cluster; \`wrath kube forget $name\` on a control plane takes out its name"
