#!/bin/sh
# Once this node is past an upgrade and well again, lets pods back on it and gives up its turn, so
# the next node can go. A node that isn't keeps its turn, which stops the others. With `--boot`, as
# a unit runs it when the machine starts, it waits for as long as that takes. With `--undo`, the
# upgrade didn't go on, so there's nothing to wait for.
set -eu
mode=${1:-}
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
turn() { kube -n kube-system get configmap wrath-upgrade -o json; }
holder() { echo "$turn" | jq -r '.data.node // ""'; }
overdue() { [ "$mode" != --boot ] && [ "$(date +%s)" -ge "$ends" ]; }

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
ends=$(($(date +%s) + patience)) said=
until turn=$(turn 2>/dev/null); do
    ! overdue || { echo "the API doesn't answer"; exit 1; }
    sleep 5
done
[ "$(holder)" = "$NODE_NAME" ] || done_with
if [ "$mode" = --boot ]; then
    system=$(echo "$turn" | jq -r '.data.system // ""')
    if [ -n "$system" ] && [ "$system" != "$(readlink -f /run/system)" ]; then
        # One that's a generation here, or that `wrath try` switched to, ran, and something is
        # wrong with it. Any other was never switched to, such as when the power went just before.
        for ran in /wrath/system/generations/* /wrath/system/trying; do
            [ "$(readlink -f "$ran")" = "$system" ] || continue
            echo "this node came back from an upgrade with another system than the upgrade's, so" \
                "it keeps its turn and the other nodes wait" >&2
            exit 3
        done
        echo "the upgrade ended before this node switched to its system, so the next one can go" >&2
    fi
fi

until [ "$mode" = --undo ] || why=$(well); do
    [ "$why" = "$said" ] || echo "waiting: $why" >&2
    said=$why
    if overdue; then
        echo "$why, 15 minutes after the upgrade; the other nodes wait for it"
        exit 1
    fi
    sleep 3
done

# `kube upgrade --resume` may have given the turn to another node since, so each try reads it again.
for _ in 1 2 3 4 5; do
    turn=$(turn)
    [ "$(holder)" = "$NODE_NAME" ] || done_with
    # Someone else may have cordoned it before, and has a reason to.
    if [ "$(echo "$turn" | jq -r '.data.cordoned // ""')" = yes ]; then
        kube uncordon "$NODE_NAME" >&2
    fi
    if echo "$turn" | jq 'del(.data.node, .data.since, .data.system, .data.cordoned)' |
        kube replace -f - >/dev/null; then
        # What failed for an upgrade before is over too.
        [ "$mode" = --boot ] ||
            systemctl reset-failed kubernetes-upgraded.service 2>/dev/null || true
        done_with
    fi
    sleep 1
done
echo "giving up this node's turn failed"
exit 1
