#!/bin/sh
# Has every node look for a new system now rather than when its timer says, and shows how they get
# on until the last is done. Nodes upgrade themselves and take turns, so stopping this stops
# nothing. With `--resume`, takes the turn from a node that didn't come back, for the others to go
# on without it.
set -eu
. /run/kubernetes/etcdctl.env
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kube() { kubectl --request-timeout=15s "$@"; }
turn() { kube -n kube-system get configmap wrath-upgrade -o json; }
fail() { echo "error: $1" >&2; exit 1; }
[ -e "$JOINED" ] || fail "this control plane is in no cluster yet"

case $#/${1:-} in
    0/) ;;
    1/--resume)
        turn=$(turn) || fail "the API doesn't answer"
        holder=$(echo "$turn" | jq -r '.data.node // ""')
        [ -n "$holder" ] || { echo "no node has the turn, so nothing waits for one"; exit 0; }
        echo "$turn" | jq 'del(.data.node, .data.since, .data.system, .data.cordoned)' |
            kube replace -f - >/dev/null || fail "the turn changed just now; look again"
        echo "took the turn from $holder, and the other nodes go on; \`kubectl uncordon $holder\`" \
            "lets pods back on it once it's well"
        exit 0
        ;;
    *) fail "it takes \`--resume\` and nothing else" ;;
esac

asked=$(date -u '+%Y-%m-%d %H:%M:%S')
turn | jq --arg asked "$asked" '.data.asked = $asked' | kube replace -f - >/dev/null ||
    fail "asking the nodes failed; try again"
echo "asked the nodes to upgrade; those that follow no repository on a timer don't"
told=
ends=$(($(date +%s) + 180)) # for nodes to say that they began
while true; do
    # Each node notes on itself how it got on, as `kube report` sees it. The control plane this
    # runs on may restart too, so a question that isn't answered is asked again.
    if nodes=$(kube get nodes -o json 2>/dev/null) && turn=$(turn 2>/dev/null); then
        [ "$(date +%s)" -lt "$ends" ] && late=false || late=true
        now=$(echo "$nodes" | jq -c --arg asked "$asked" --argjson late "$late" \
            --argjson turn "$turn" '[.items[] | .metadata.name as $name
            | (.metadata.annotations["wrath.build/upgrade"] // "{}" | fromjson) as $note
            | any(.status.conditions[]; .type == "Ready" and .status == "True") as $ready
            | if $note.asked == $asked and ($note.kind | IN("failed", "held")) then
                ["stuck", "\($name) didn'\''t upgrade: \($note.message)"]
              elif $turn.data.node == $name then ["goes", "\($name) is upgrading"]
              elif $note.asked != $asked then
                if $late then ["stuck", "\($name) doesn'\''t answer"]
                else ["goes", "\($name) hasn'\''t begun"] end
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
        # Those that wait may wait for one that's stuck, so that ends it too.
        case $(echo "$now" | jq -r 'map(.[0]) | if any(. == "goes") then "goes"
            elif any(. == "stuck") then "stuck"
            elif any(. == "waits") then "goes" else "done" end') in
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
