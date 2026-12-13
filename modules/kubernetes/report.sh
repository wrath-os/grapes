#!/bin/sh
# Keeps what the agent and the console say of this node, in the directory its unit has for that.
# With EVERY, how many seconds apart it runs.
set -eu
file=$RUNTIME_DIRECTORY/status.json
. /run/kubernetes/node.env
say() { # say HEALTHY MESSAGE
    jq -n --argjson healthy "$1" --arg message "$2" --argjson every "$EVERY" \
        '{healthy: $healthy, message: $message, every: $every}' > "$file.new"
    mv "$file.new" "$file"
    exit 0
}

etcd=
if [ -e /run/kubernetes/etcdctl.env ]; then
    . /run/kubernetes/etcdctl.env
    [ -e "$JOINED" ] || say null "in no cluster yet"
    members=$(etcdctl member list --consistency=s 2>&1) || case $members in
        *learner*) say null "catching up with the other control planes" ;;
        *) say false "etcd doesn't answer here" ;;
    esac
    # How many answer, and how many have a vote. The cluster goes on with more than half.
    all=$(echo "$members" | grep -c ', false$') || true
    up=$(etcdctl endpoint health --cluster 2>&1 | grep -c 'is healthy') || true
    etcd=", $up of $all control planes up"
    [ "$up" -gt $((all / 2)) ] || say false "too few control planes answer here$etcd"
fi
systemctl -q is-active kubelet.service || say false "the kubelet isn't running$etcd"
node=$(timeout 15 kubectl --kubeconfig=/var/lib/kubelet/kubeconfig get node "$NODE_NAME" \
    -o json 2> "$file.error") ||
    say false "can't ask the API about this node$etcd: $(tail -n 1 "$file.error")"
ready=$(echo "$node" | jq -r '.status.conditions[] | select(.type == "Ready")
    | if .status == "True" then "" else .message end')
[ -z "$ready" ] || say false "not ready: $ready$etcd"
if [ -n "$etcd" ] && systemctl -q is-failed kubernetes-snapshot.service; then
    say false "ready$etcd, but saving the cluster's state failed"
fi
say true "ready$etcd"
