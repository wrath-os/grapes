#!/bin/sh
# Has every node look for a new system now rather than when its timer says, and shows how they get
# on until the last is done. Nodes upgrade themselves and take turns, so stopping this stops
# nothing. With `--resume`, takes the turn from the nodes that didn't get through, or the one it
# names, for the others to go on without them.
set -eu
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kube() { kubectl --request-timeout=15s "$@"; }
turns() { kube -n kube-system get configmap wrath-upgrade -o json; }
# The nodes that have their turn in `$turns`, and whether they failed. One that has had it for an
# hour and a half did, though it can't say so.
having() {
    echo "$turns" | jq -c --argjson now "$(date +%s)" '[.data // {} | to_entries[]
        | select(.key | startswith("turn.")) | {name: .key[5:]} + (.value | fromjson)
        | .failed = (.failed or .at < $now - 5400)]'
}
fail() { echo "error: $1" >&2; exit 1; }
[ -e "$JOINED" ] || fail "this control plane is in no cluster yet"

case $#/${1:-} in
    0/) ;;
    1/--resume | 2/--resume)
        turns=$(turns) || fail "the API doesn't answer"
        having=$(having)
        [ "$having" != "[]" ] || { echo "no node has its turn, so nothing waits for one"; exit 0; }
        # One alone is who the rest wait for, whether or not it says it failed.
        taken=$(echo "$having" | jq -r --arg name "${2:-}" 'if $name != "" then
            map(select(.name == $name)) elif length == 1 then . else map(select(.failed)) end
            | map(.name) | join(" ")')
        if [ -z "$taken" ]; then
            names=$(echo "$having" | jq -r 'map(.name) | join(", ")')
            [ -z "${2:-}" ] || fail "$2 has no turn to take; the nodes that have one: $names"
            fail "no node with a turn failed; name one with \`--resume NODE\`: $names"
        fi
        echo "$turns" | jq --arg taken "$taken" \
            'reduce ($taken | split(" "))[] as $name (.; del(.data["turn." + $name]))' |
            kube replace -f - >/dev/null || fail "the turns changed just now; look again"
        echo "took the turn from $taken, and the other nodes go on; \`kubectl uncordon\` lets" \
            "pods back on a node once it's well"
        exit 0
        ;;
    *) fail "it takes \`--resume\`, with or without a node's name, and nothing else" ;;
esac

asked=$(date -u '+%Y-%m-%d %H:%M:%S')
turns | jq --arg asked "$asked" '.data.asked = $asked' | kube replace -f - >/dev/null ||
    fail "asking the nodes failed; try again"
echo "asked the nodes to upgrade; those that follow no repository on a timer don't"
told=
ends=$(($(date +%s) + 180)) # for nodes to say that they began
idle=$(($(date +%s) + 300)) # for one that waits to go on, while another is stuck
while true; do
    # Each node notes on itself how it got on, as `kube report` sees it. The control plane this
    # runs on may restart too, so a question that isn't answered is asked again.
    if nodes=$(kube get nodes -o json 2>/dev/null) && turns=$(turns 2>/dev/null); then
        [ "$(date +%s)" -lt "$ends" ] && late=false || late=true
        now=$(echo "$nodes" | jq -c --arg asked "$asked" --argjson late "$late" \
            --argjson having "$(having)" '[.items[] | .metadata.name as $name
            | ($having | map(select(.name == $name)) | .[0]) as $turn
            | (.metadata.annotations["wrath.build/upgrade"] // "{}" | fromjson) as $note
            | any(.status.conditions[]; .type == "Ready" and .status == "True") as $ready
            | if $note.asked == $asked and ($note.kind | IN("failed", "held")) then
                ["stuck", "\($name) didn'\''t upgrade: \($note.message)"]
              elif $turn and ($turn.failed | not) then ["goes", "\($name) is upgrading"]
              elif $note.asked != $asked then
                if $late then ["stuck", "\($name) doesn'\''t answer"]
                else ["goes", "\($name) hasn'\''t begun"] end
              elif $turn and $note.kind == "done" then
                ["stuck", "\($name) didn'\''t get through its upgrade"]
              elif $note.kind == "done" then ["done", "\($name) is done"]
              elif $note.kind == "waiting" then ["waits", "\($name) waits: \($note.message)"]
              elif $ready then ["goes", "\($name) is getting its new system"]
              else ["stuck", "\($name) isn'\''t ready"] end]')
        said=$(echo "$now" | jq -r '.[][1]')
        if [ "$said" != "$told" ]; then
            [ -z "$told" ] || echo
            echo "$said"
            told=$said
        fi
        state=$(echo "$now" | jq -r --slurpfile input "$WRATH_INPUT" 'map(.[0])
            | (map(select(. == "stuck")) | length) as $stuck
            | if any(. == "goes") then "goes"
              elif any(. == "waits") and $stuck <= $input[0].upgrades.failed then
                if $stuck == 0 then "goes" else "waits" end
              elif $stuck > 0 then "stuck" else "done" end')
        # Those that wait look again every two minutes, and may go on without one that's stuck. If
        # none has after five, they wait for that one, so it ends here too.
        [ "$state" != goes ] || idle=$(($(date +%s) + 300))
        [ "$state" != waits ] || [ "$(date +%s)" -lt "$idle" ] || state=stuck
        case $state in
            done) exit 0 ;;
            stuck)
                echo "error: not every node upgraded; \`kube health\` says what's wrong, and" \
                    "\`kube upgrade --resume\` goes on without a node that has its turn" >&2
                exit 1
                ;;
        esac
    fi
    sleep 3
done
