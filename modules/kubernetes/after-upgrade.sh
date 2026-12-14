#!/bin/sh
# Once this node is past an upgrade and well again, lets pods back on it and gives up its turn, so
# the next node can go. A node that isn't keeps its turn and says there that it failed, which stops
# the others, unless more may fail. With `--boot`, as a unit runs it when the machine starts, it
# waits for as long as that takes. With `--undo`, the upgrade didn't go on, so there's nothing to
# wait for.
set -eu
mode=${1:-}
[ -e /run/kubernetes/node.env ] || exit 0
. /run/kubernetes/node.env
admin=/run/kubernetes/admin.kubeconfig
if [ -e "$admin" ]; then
    . /run/kubernetes/etcdctl.env
    export KUBECONFIG=$admin
    [ -e "$JOINED" ] || exit 0
else
    export KUBECONFIG=/var/lib/kubelet/kubeconfig
    [ -e "$KUBECONFIG" ] || exit 0
fi
kube() { kubectl --request-timeout=15s "$@"; }
turns() { kube -n kube-system get configmap wrath-upgrade -o json; }
# This node's turn, if it has one.
mine() { echo "$turns" | jq -ce --arg turn "turn.$NODE_NAME" '.data[$turn] // "" | fromjson?'; }
# change JQ: changes the turns, where this node's is `$turn`. Others may change theirs meanwhile, so
# each try reads them again. Once `kube upgrade --resume` took this one's, nothing needs changing.
change() {
    for _ in 1 2 3 4 5; do
        if turns=$(turns); then
            mine >/dev/null || return 0
            ! echo "$turns" | jq --arg turn "turn.$NODE_NAME" "$1" |
                kube replace -f - >/dev/null 2>&1 || return 0
        fi
        sleep 1
    done
    return 1
}
failed=
# Says in the cluster that this node didn't get through, once.
fails() {
    [ -z "$failed" ] || return 0
    ! change '.data[$turn] |= (fromjson | .failed = true | tojson)' || failed=yes
}
# Seconds since the machine started, as its clock may be set right after that.
uptime() { cut -d. -f1 /proc/uptime; }
late() { [ "$(uptime)" -ge "$ends" ]; }

# Whether everything here runs as it should, and if not, what doesn't.
well() {
    for unit in containerd kubelet kubernetes-api flanneld kube-proxy etcd kube-apiserver \
        kube-controller-manager kube-scheduler; do
        # Which of them there are depends on the node.
        [ -e "/etc/systemd/system/$unit.service" ] || continue
        systemctl -q is-active "$unit.service" || { echo "$unit isn't running"; return 1; }
    done
    curl -sf --max-time 5 http://127.0.0.1:10248/healthz >/dev/null ||
        { echo "the kubelet isn't well"; return 1; }
    if [ -n "${JOINED:-}" ]; then
        kube get --raw /readyz >/dev/null 2>&1 || { echo "the API isn't ready"; return 1; }
        etcdctl endpoint health --cluster >/dev/null 2>&1 ||
            { echo "etcd isn't healthy on every control plane"; return 1; }
    fi
    # What the cluster knows of a node can be from before it restarted.
    version=$(/run/system/bin/kubelet --version | cut -d' ' -f2)
    kube get node "$NODE_NAME" -o json 2>/dev/null | jq -e --arg version "$version" \
        --arg boot "$(cat /proc/sys/kernel/random/boot_id)" '.status
            | .nodeInfo.kubeletVersion == $version and .nodeInfo.bootID == $boot
            and any(.conditions[]; .type == "Ready" and .status == "True")' >/dev/null ||
        { echo "the cluster doesn't have this node as ready"; return 1; }
}

# However this ends without giving up the turn, the unit goes on trying.
[ "$mode" = --boot ] || trap 'systemctl start --no-block kubernetes-upgraded.service' EXIT
done_with() { trap - EXIT; exit 0; }
[ "$mode" = --undo ] && patience=60 || patience=900
ends=$(($(uptime) + patience)) said=
until turns=$(turns 2>/dev/null); do
    [ "$mode" = --boot ] || ! late || { echo "the API doesn't answer"; exit 1; }
    sleep 5
done
mine=$(mine) || done_with
if [ "$mode" = --boot ]; then
    system=$(echo "$mine" | jq -r '.system // ""')
    if [ -n "$system" ] && [ "$system" != "$(readlink -f /run/system)" ]; then
        # One that's a generation here, or that `wrath try` switched to, ran, and something is
        # wrong with it. Any other was never switched to, such as when the power went just before.
        for ran in /wrath/system/generations/* /wrath/system/trying; do
            [ "$(readlink -f "$ran")" = "$system" ] || continue
            echo "this node came back from an upgrade with another system than the upgrade's, so" \
                "it keeps its turn and the other nodes wait" >&2
            fails
            # With anything but 3, its unit tries again.
            [ -n "$failed" ] || exit 1
            exit 3
        done
        echo "the upgrade ended before this node switched to its system, so the next one can go" >&2
    fi
fi

# The API may have been away for long, and this node can't be well without it.
[ "$mode" != --boot ] || ends=$(($(uptime) + patience))
until [ "$mode" = --undo ] || why=$(well); do
    [ "$why" = "$said" ] || echo "waiting: $why" >&2
    said=$why
    if late; then
        fails
        if [ "$mode" != --boot ]; then
            echo "$why, 15 minutes after the upgrade, so it keeps its turn"
            exit 1
        fi
    fi
    sleep 3
done

turns=$(turns)
mine=$(mine) || done_with
# Someone else may have cordoned it before, and has a reason to.
if [ "$(echo "$mine" | jq .cordoned)" = true ]; then
    kube uncordon "$NODE_NAME" >&2
fi
change 'del(.data[$turn])' || { echo "giving up this node's turn failed"; exit 1; }
# What failed for an upgrade before is over too.
[ "$mode" = --boot ] || systemctl reset-failed kubernetes-upgraded.service 2>/dev/null || true
done_with
