#!/bin/sh
# Says how this machine is as a member, in the fields every kind of cluster has: which cluster,
# whether it votes, who it thinks leads and which members it reaches. It asks this machine's own
# etcd, which answers also when too few members are left for anything else.
set -eu
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
version=$(etcd --version | sed -n 's/^etcd Version: //p')
more='{}'
say() { # say HEALTHY MESSAGE, with the fields in `more`
    said=$(jq -n --argjson healthy "$1" --arg message "$2" --arg version "$version" \
        --argjson every "${EVERY:-0}" --argjson more "$more" \
        '{healthy: $healthy, message: $message, version: $version} + $more
            + (if $every > 0 then {every: $every} else {} end)')
    if [ "${show:-}" ]; then
        echo "$said"
    else
        echo "$said" > "$RUNTIME_DIRECTORY/status.json.new"
        mv "$RUNTIME_DIRECTORY/status.json.new" "$RUNTIME_DIRECTORY/status.json"
    fi
    exit 0
}
case ${1:-} in
    '') show= ;;
    --show) show=1 ;;
    *) echo "error: it takes \`--show\` and nothing else" >&2; exit 2 ;;
esac

[ -e "$state/assignment.json" ] || say null "in no cluster, and free to join one"
. "$state/etcd.env"
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
more=$(jq -c --arg name "$NODE_NAME" '{cluster, part, name: $name, by, at}' \
    "$state/assignment.json")
members=$(etcdctl --command-timeout=3s member list --consistency=s -w json 2>&1) ||
    case $members in
        *learner*)
            more=$(echo "$more" | jq -c '.votes = false')
            say null "catching up with the others"
            ;;
        *) say false "etcd doesn't answer here" ;;
    esac
# Where the others are, for an upgrade while this etcd is down.
if [ -z "${show:-}" ]; then
    echo "$members" | jq -r '.members[].clientURLs[0] // empty' > "$state/members.new"
    mv "$state/members.new" "$state/members"
fi
# One member at a time is asked, so each gets a short while.
all=$(echo "$members" | jq -r '[.members[].clientURLs[0] // empty] | join(",")')
answers=$(ETCDCTL_ENDPOINTS=$all etcdctl --command-timeout=1s endpoint status -w json \
    2>/dev/null) || true
more=$(jq -nc --argjson is "$more" --argjson members "$members" --argjson answers "${answers:-[]}" '
    ($members.members | map({key: "\(.ID)", value: (.name // "never started")})
        | from_entries) as $names
    | ($members.members | map(select(.name == $is.name))[0]) as $me
    | ($answers | map(select(.Status.header.member_id == $me.ID))[0].Status) as $mine
    | $is + {
        votes: ($me.isLearner | not),
        leader: (($mine.leader // 0) | if . == 0 then null else $names["\(.)"] end),
        members: ($names | [.[]] | sort),
        sees: ($answers | map($names["\(.Status.header.member_id)"]) | sort),
        details: {"database size": "\(($mine.dbSizeInUse // 0) / 1024 | round) KB"}
    }')
count=$(echo "$more" | jq -r '"\(.sees | length) of \(.members | length) members answer"')
if [ "$(echo "$more" | jq -r .leader)" = null ]; then
    say false "$count, too few to go on"
elif [ "$(echo "$more" | jq '(.sees | length) < (.members | length)')" = true ]; then
    say false "$count"
fi
say true "$count"
