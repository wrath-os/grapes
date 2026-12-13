#!/bin/sh
# Has a say before an upgrade that restarts this node's parts or the machine. Nodes go one at a
# time: which one has its turn is in the cluster, in the `wrath-upgrade` ConfigMap. Exits with 75 to
# wait, and says why. Once this node has its turn, pods are moved off it if they can't stay.
set -eu
. /run/kubernetes/node.env
wait_for() { echo "$1"; exit 75; }
refuse() { echo "$1"; exit 1; }

# A control plane asks its own API server, and a worker asks as the node it is.
admin=/run/kubernetes/admin.kubeconfig
if [ -e "$admin" ]; then
    . /run/kubernetes/etcdctl.env
    export KUBECONFIG=$admin
    [ -e "$JOINED" ] || exit 0
else
    export KUBECONFIG=/var/lib/kubelet/kubeconfig
    [ -e "$KUBECONFIG" ] || exit 0
fi
server=
kube() { kubectl --request-timeout=15s ${server:+"--server=$server"} "$@"; }

# What's broken on a control plane may be what the upgrade repairs, so without its own API and etcd
# it asks those of another.
if [ -e "$admin" ] && [ -n "$OTHERS" ]; then
    if ! kube get --raw /readyz >/dev/null 2>&1; then
        for url in $(echo "$OTHERS" | tr ',' ' '); do
            server=${url%:*}:6443
            ! kube get --raw /readyz >/dev/null 2>&1 || break
        done
    fi
    etcdctl endpoint health >/dev/null 2>&1 || export ETCDCTL_ENDPOINTS="$OTHERS"
fi

# Versions as their minor number, such as 37.
minor() { sed 's/^[^0-9]*1\.\([0-9]*\).*/\1/'; }
# That of the API server in SYSTEM, where a worker has none.
api_in() { [ ! -e "$1/bin/kube-apiserver" ] || "$1/bin/kube-apiserver" --version | minor; }

# Looks at the cluster's nodes, and whether their versions go with the new one here. Sets `before`
# to what to save the cluster's state as first, if this is the node to do that.
look() {
    nodes=$(kube get nodes -o json) || wait_for "the cluster's API doesn't answer"
    node=$(echo "$nodes" | jq --arg name "$NODE_NAME" '.items[] | select(.metadata.name == $name)')
    # Not in the cluster, so it has nothing in it to disrupt.
    [ -n "$node" ] || exit 0

    new=$("$WRATH_SYSTEM/bin/kubelet" --version | minor)
    now=$(echo "$node" | jq -r .status.nodeInfo.kubeletVersion | minor)
    planes=$(echo "$nodes" | jq -r '.items[]
        | select(.metadata.labels | has("node-role.kubernetes.io/control-plane"))
        | .status.nodeInfo.kubeletVersion' | minor | sort -n)
    oldest=$(echo "$planes" | head -n 1)
    before=
    if [ -e "$admin" ]; then
        [ "$new" -ge "$now" ] ||
            refuse "the cluster runs Kubernetes 1.$now, which can't go back to 1.$new"
        # One that's at the version already, such as after a try that failed, has nothing to skip.
        [ "$new" = "$now" ] || [ "$new" -le $((oldest + 1)) ] ||
            refuse "Kubernetes goes up one minor version at a time, and a control plane still runs \
1.$oldest: go to 1.$((oldest + 1)) before 1.$new"

        # The API server can be a minor version ahead of the one it acts as, which the kubelet has. It
        # can go back as long as no control plane acts as the newer one.
        new_api=$(api_in "$WRATH_SYSTEM")
        now_api=$(api_in /run/system)
        if [ -n "$new_api" ] && [ "$new_api" != "$now_api" ]; then
            # What this one acts as, its kubelet is too, also when the cluster doesn't have that yet.
            apis=$now_api acting="$planes
$(/run/system/bin/kubelet --version | minor)"
            for url in $(echo "$OTHERS" | tr ',' ' '); do
                if ! api=$(kube --server="${url%:*}:6443" get --raw /version); then
                    # It's at least what its kubelet is, so this can be enough to know.
                    [ "$new_api" -le $((oldest + 1)) ] ||
                        wait_for "the API doesn't answer at ${url%:*}:6443"
                    continue
                fi
                apis="$apis
$(echo "$api" | jq -r .gitVersion | minor)"
                acting="$acting
$(echo "$api" | jq -r .emulationMinor)"
            done
            oldest_api=$(echo "$apis" | sort -n | head -n 1)
            [ "$new_api" -le $((oldest_api + 1)) ] ||
                refuse "a control plane still runs Kubernetes 1.$oldest_api: go to \
1.$((oldest_api + 1)) before 1.$new_api"
            newest=$(echo "$acting" | sort -n | tail -n 1)
            [ "$new_api" -gt "$now_api" ] || [ "$new_api" -ge "$newest" ] ||
                refuse "a control plane acts as Kubernetes 1.$newest already, so the cluster can't go \
back to 1.$new_api"
            # The first control plane to run a newer version, or below to act as one, saves what there
            # was before.
            [ "$(echo "$apis" | sort -n | tail -n 1)" -ge "$new_api" ] || before=before-1.$new_api
        fi
        [ -n "$before" ] || [ "$(echo "$planes" | tail -n 1)" -ge "$new" ] ||
            before=before-acting-as-1.$new
    elif [ "$new" -gt "${oldest:-0}" ]; then
        wait_for "control planes go first, and one still runs Kubernetes 1.$oldest"
    fi
}
look

if [ -e "$admin" ] && [ -n "$OTHERS" ]; then
    # Without this one, every other that has a vote has to be there.
    members=$(etcdctl member list -w json) || wait_for "etcd doesn't answer here"
    others=$(echo "$members" |
        jq -r --arg name "$NODE_NAME" '.members[] | select(.name != $name)
            | if .isLearner or (.clientURLs | not) then "joining" else .clientURLs[0] end')
    for url in $others; do
        [ "$url" != joining ] || wait_for "another control plane is still joining"
        ETCDCTL_ENDPOINTS=$url etcdctl endpoint health >/dev/null 2>&1 ||
            wait_for "etcd isn't healthy at $url"
    done
fi

turn() { kube -n kube-system get configmap wrath-upgrade -o json; }
# set_turn JQ [ARGS]: changes the turn, unless another node changed it since `$turn` was read.
set_turn() {
    echo "$turn" | jq "$@" | kube replace -f - >/dev/null
}
# A cluster from before there were turns has nowhere to keep one.
[ ! -e "$admin" ] || turn >/dev/null 2>&1 ||
    kube -n kube-system create configmap wrath-upgrade >/dev/null 2>&1 || true
turn=$(turn) || wait_for "the cluster doesn't say whose turn it is yet"
holder=$(echo "$turn" | jq -r '.data.node // ""')
undo='"$WRATH_SYSTEM/etc/wrath/commands/kube-after-upgrade" --undo >&2 || true'
# Reads the turn again, which `kube upgrade --resume` may have given to another node.
keeps_turn() {
    turn=$(turn) || refuse "the cluster's API doesn't answer"
    [ "$(echo "$turn" | jq -r '.data.node // ""')" = "$NODE_NAME" ] ||
        refuse "someone took this node's turn"
}
if [ "$holder" != "$NODE_NAME" ]; then
    [ -z "$holder" ] ||
        wait_for "$(echo "$turn" | jq -r '"\(.data.node) is upgrading, since \(.data.since)"')"
    set_turn --arg node "$NODE_NAME" --arg since "$(date -u '+%Y-%m-%d %H:%M UTC')" \
        '.data += {node: $node, since: $since}' 2>/dev/null ||
        wait_for "another node took its turn first"
else
    # It has its turn from an upgrade that didn't work out, and this one comes after it. If this
    # one doesn't go on either, the node only gives up the turn once it's well.
    undo='systemctl start --no-block kubernetes-upgraded.service'
    trap "$undo" EXIT
    systemctl stop kubernetes-upgraded.service
    set_turn 'del(.data.system)' || wait_for "the turn changed just now"
fi
# From here, anything but going on gives the turn back.
trap "$undo" EXIT
trap 'exit 1' INT TERM
# Another node may have upgraded between the first look and the turn. None can now.
look

if [ -n "$before" ]; then
    echo "saving the cluster's state as $before" >&2
    /run/system/bin/wrath kube snapshot "$before" >&2 || refuse "saving the cluster's state failed"
fi

# Pods go on while the node's programs restart, but not through a reboot, nor may a kubelet find
# pods of an older minor version. With no other node to go to, they stay and come back with it.
elsewhere=$(echo "$nodes" | jq --arg name "$NODE_NAME" '[.items[]
    | select(.metadata.name != $name and (.spec.unschedulable | not))
    | select(any(.status.conditions[]; .type == "Ready" and .status == "True"))
    | select(any(.spec.taints[]?; .effect == "NoSchedule") | not)] | length')
if [ "$elsewhere" -gt 0 ] && { [ -n "$WRATH_REBOOT" ] || [ "$new" != "$now" ]; }; then
    if [ "$(echo "$node" | jq .spec.unschedulable)" != true ]; then
        keeps_turn
        set_turn '.data.cordoned = "yes"' || refuse "saying that the node is cordoned failed"
        kube cordon "$NODE_NAME" >&2 || refuse "keeping new pods off this node failed"
    fi
    echo "moving pods off $NODE_NAME" >&2
    ends=$(($(date +%s) + 1800)) said=
    while true; do
        # Those a DaemonSet or the node itself has stay, as do those nothing would make again.
        pods=$(kube get pods -A --field-selector="spec.nodeName=$NODE_NAME" -o json) ||
            refuse "asking for this node's pods failed"
        pods=$(echo "$pods" | jq -r '.items[]
            | select(.status.phase != "Succeeded" and .status.phase != "Failed")
            | select(any(.metadata.ownerReferences[]?;
                .controller and (.kind | IN("DaemonSet", "Node") | not)))
            | "\(.metadata.namespace) \(.metadata.name) \(.metadata.deletionTimestamp // "")"')
        [ -n "$pods" ] || break
        stays=
        while read -r namespace name leaving; do
            [ -z "$leaving" ] || continue
            jq -n --arg namespace "$namespace" --arg name "$name" '{
                apiVersion: "policy/v1", kind: "Eviction",
                metadata: {namespace: $namespace, name: $name}
            }' | kube create -f - --raw \
                "/api/v1/namespaces/$namespace/pods/$name/eviction" >/dev/null 2>&1 ||
                stays="$namespace/$name"
        done <<PODS
$pods
PODS
        if [ -n "$stays" ] && [ "$stays" != "$said" ]; then
            echo "$stays can't move yet, as its disruption budget has it" >&2
            said=$stays
        fi
        [ "$(date +%s)" -lt "$ends" ] ||
            refuse "pods didn't move off this node in 30 minutes; the last was \
${stays:-$(echo "$pods" | head -n 1 | cut -d' ' -f1,2 | tr ' ' /)}"
        sleep 3
    done
fi

# What it has to come back with. Without this, it never went on.
keeps_turn
set_turn --arg system "$(readlink -f "$WRATH_SYSTEM")" '.data.system = $system' ||
    refuse "keeping the turn failed"
trap - EXIT
