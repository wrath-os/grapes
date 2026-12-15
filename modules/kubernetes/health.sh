#!/bin/sh
# Says whether the whole cluster is well, and what isn't. With `--wait`, until it is, or for 15
# minutes.
set -eu
case $#/${1:-} in
    0/ | 1/--wait) ;;
    *) echo "error: it takes \`--wait\` and nothing else" >&2; exit 2 ;;
esac
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kube() { kubectl --request-timeout=15s "$@"; }

# What's wrong, a line each.
wrong() {
    [ -e "$JOINED" ] || { echo "this control plane is in no cluster yet"; return; }
    nodes=$(kube get nodes -o json 2>/dev/null) ||
        { echo "the API doesn't answer on this control plane"; return; }
    members=$(etcdctl member list -w json 2>/dev/null) ||
        { echo "etcd doesn't answer on this control plane"; return; }
    etcdctl alarm list -w json 2>/dev/null | jq -r --argjson members "$members" '.alarms[]?
        | select(.alarm == 1) | .memberID as $id
        | ($members.members[] | select(.ID == $id) | .name) as $name
        | "etcd on \($name) is out of space"'
    for plane in $(jq -r '.control_planes | to_entries[] | "\(.key)=\(.value)"' \
        /var/lib/kubernetes/membership.json); do
        name=${plane%%=*} address=${plane#*=}
        state=$(echo "$members" | jq -r --arg name "$name" '[.members[] | select(.name == $name)
            | if .isLearner then "learner" else "member" end][0] // "none"')
        case $state in
            none) echo "$name isn't among etcd's members" ;;
            learner) echo "etcd on $name is catching up" ;;
            *) ETCDCTL_ENDPOINTS=https://$address:2379 etcdctl endpoint health >/dev/null 2>&1 ||
                echo "etcd isn't healthy on $name" ;;
        esac
        kube --server="https://$address:6443" get --raw /readyz >/dev/null 2>&1 ||
            echo "the API isn't ready on $name"
    done
    echo "$nodes" | jq -r '.items[] | .metadata.name as $name
        | (.status.conditions[] | select(.type == "Ready" and .status != "True")
            | "\($name) isn'\''t ready: \(.message)"),
          (select(.spec.unschedulable) | "\($name) takes no new pods")'
    kube -n kube-system get configmap wrath-upgrade -o json 2>/dev/null |
        jq -r --argjson now "$(date +%s)" '.data // {} | to_entries[]
            | select(.key | startswith("turn.")) | {name: .key[5:]} + (.value | fromjson)
            | if .failed or .at < $now - 5400
                then "\(.name) didn'\''t get through its upgrade, which began \(.since)"
                else "\(.name) is upgrading, since \(.since)" end' || true
}

ends=$(($(date +%s) + 900))
until found=$(wrong) && [ -z "$found" ]; do
    if [ "${1:-}" != --wait ] || [ "$(date +%s)" -ge "$ends" ]; then
        echo "$found"
        exit 1
    fi
    sleep 5
done
echo "the cluster is well"
kube get nodes -o json | jq -r '[.items[].status.nodeInfo.kubeletVersion] | group_by(.)[]
    | "\(length) \(if length == 1 then "node runs" else "nodes run" end) Kubernetes \(.[0])"'
jq -r 'select(.behave_as != "") | "control planes are on \(.version) and can go back to " +
    "\(.behave_as), until `behave_as` is taken out"' "$WRATH_INPUT"
