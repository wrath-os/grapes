#!/bin/sh
# Keeps what the agent and the console say of this node, in the directory its unit has for that.
# With EVERY, how many seconds apart it runs.
set -eu
file=$RUNTIME_DIRECTORY/status.json
say() { # say HEALTHY MESSAGE
    jq -n --argjson healthy "$1" --arg message "$2" --argjson every "$EVERY" \
        '{healthy: $healthy, message: $message, every: $every}' > "$file.new"
    mv "$file.new" "$file"
    exit 0
}

[ -e /run/kubernetes/node.env ] || say null "in no cluster, and free to join one"
. /run/kubernetes/node.env
etcd=
if [ -e /run/kubernetes/etcdctl.env ]; then
    . /run/kubernetes/etcdctl.env
    [ -e "$JOINED" ] || say null "in no cluster yet"
    [ ! -e "$DIFFERS" ] || say false "etcd here had other data than the rest, so it's stopped; \
it needs theirs"
    members=$(etcdctl member list --consistency=s 2>&1) || case $members in
        *learner*) say null "catching up with the other control planes" ;;
        *) say false "etcd doesn't answer here" ;;
    esac
    case $(etcdctl alarm list 2>/dev/null) in
        *NOSPACE*) say false "etcd is out of space, so nothing in the cluster can change" ;;
    esac
    ! systemctl -q is-failed kubernetes-compare.service ||
        say false "control planes' etcds have different data, and no half agrees"
    # How many answer, and how many have a vote. The cluster goes on with more than half.
    all=$(echo "$members" | grep -c ', false$') || true
    up=$(etcdctl endpoint health --cluster 2>&1 | grep -c 'is healthy') || true
    etcd=", $up of $all control planes up"
    [ "$up" -gt $((all / 2)) ] || say false "too few control planes answer here$etcd"
fi
# Control planes come and go, and a machine that was let in reaches those there are now. This
# comes before what the node says of itself: a new one isn't ready yet, and the control plane it
# came in by may go soon.
planes=/var/lib/kubernetes/control-planes.json
if [ -e "$planes" ] && now=$(timeout 15 kubectl --kubeconfig=/var/lib/kubelet/kubeconfig get nodes \
    -l node-role.kubernetes.io/control-plane -o json | jq -S '[.items[] | {
        key: .metadata.name,
        value: (.status.addresses[] | select(.type == "InternalIP") | .address)
    }] | from_entries') &&
    [ "$now" != "{}" ] && [ "$now" != "$(jq -S . "$planes")" ]; then
    echo "$now" > "$planes.new"
    mv "$planes.new" "$planes"
    /run/system/bin/wrath kube prepare
    # A control plane reaches its own API, whichever others there are.
    [ -n "$etcd" ] || systemctl --no-block try-restart kubernetes-api.service
fi

systemctl -q is-active kubelet.service || say false "the kubelet isn't running$etcd"
node=$(timeout 15 kubectl --kubeconfig=/var/lib/kubelet/kubeconfig get node "$NODE_NAME" \
    -o json 2> "$file.error") ||
    say false "can't ask the API about this node$etcd: $(tail -n 1 "$file.error")"
ready=$(echo "$node" | jq -r '.status.conditions[] | select(.type == "Ready")
    | if .status == "True" then "" else .message end')
[ -z "$ready" ] || say false "not ready: $ready$etcd"

# `kube upgrade` writes in the cluster when it asked every node to upgrade. Each starts what its
# timer would, and notes on itself how that went, with when it was asked as its name: nodes' clocks
# aren't the same.
kube() { kubectl --request-timeout=10s --kubeconfig=/var/lib/kubelet/kubeconfig "$@"; }
unit=wrath-upgrade.service
asked=$(kube -n kube-system get configmap wrath-upgrade -o json 2>/dev/null |
    jq -r '.data.asked // ""') || asked=
seen=/var/lib/kubernetes/asked # when it was asked, and when that was seen here
if [ -n "$asked" ]; then
    # One that runs already may have an older configuration, so it's asked again after that.
    if [ "$(head -n 1 "$seen" 2>/dev/null)" != "$asked" ] && [ -e "/etc/systemd/system/$unit" ] &&
        [ "$(systemctl show -P SubState "$unit")" != start ]; then
        mkdir -p "${seen%/*}"
        printf '%s\n%s\n' "$asked" "$(date -u '+%Y-%m-%d %H:%M:%S')" > "$seen"
        systemctl start --no-block "$unit"
    fi
    outcome=
    if [ ! -e "/etc/systemd/system/$unit" ]; then
        outcome='{"kind": "failed", "message": "it has no `updates.automatic`"}'
    elif [ "$(head -n 1 "$seen" 2>/dev/null)" = "$asked" ]; then
        outcome=$(jq --arg since "$(tail -n 1 "$seen")" \
            'select(.at >= $since) | {kind, message}' /wrath/system/upgrade.json 2>/dev/null) ||
            outcome=
    fi
    [ -n "$outcome" ] || outcome='{"kind": "running"}'
    note=$(echo "$outcome" | jq -c --arg asked "$asked" '. + {asked: $asked}')
    noted=$(echo "$node" | jq -r '.metadata.annotations["wrath.build/upgrade"] // ""')
    if [ "$note" != "$noted" ]; then
        kube annotate --overwrite node "$NODE_NAME" "wrath.build/upgrade=$note" >/dev/null || true
    fi
fi

if systemctl -q is-failed kubernetes-upgraded.service; then
    say false "ready$etcd, but not with the system it was upgraded to, so it keeps its turn"
fi
if [ -n "$etcd" ] && systemctl -q is-failed kubernetes-snapshot.service; then
    say false "ready$etcd, but saving the cluster's state failed"
fi
say true "ready$etcd"
