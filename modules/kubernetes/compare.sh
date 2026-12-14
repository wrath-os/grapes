#!/bin/sh
# Compares what etcd holds here with what it holds on the other control planes. When more than half
# of them agree on something else, what's here is wrong, such as after a disk changed it, and this
# etcd stops until it has their data. etcd's own checks would stop the whole cluster, or keep those
# whose data is right from starting.
set -eu
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
[ -e "$JOINED" ] && [ ! -e "$DIFFERS" ] && [ -n "$OTHERS" ] || exit 0

# Those with a vote, as the rest go on with a majority of them once this one stops.
here=https://$NODE_IP:2379
voters=$(etcdctl member list -w json | jq -r '[.members[]
    | select((.isLearner | not) and .clientURLs) | .clientURLs[0]] | join(",")')
case ,$voters, in *",$here,"*) ;; *) exit 0 ;; esac
export ETCDCTL_ENDPOINTS="$voters"

# `same`, `differs`, `split` when all answer and no half agrees, or `unknown`. They're compared at
# the newest revision all of them have, and only those that compacted up to the same one can be.
verdict() {
    revision=$(etcdctl endpoint status -w json 2>/dev/null |
        jq '[.[].Status.header.revision] | min')
    etcdctl endpoint hashkv --rev="$revision" -w json 2>/dev/null |
        jq -r --arg here "$here" --arg voters "$voters" '
            ($voters | split(",") | length) as $all
            | (.[] | select(.Endpoint == $here) | .HashKV) as $mine
            | [.[].HashKV | select(.compact_revision == $mine.compact_revision) | .hash] as $hashes
            | [$hashes | group_by(.)[] | select(length > $all / 2) | .[0]] as $most
            | if $most == [$mine.hash] then "same"
              elif $most != [] then "differs"
              elif ($hashes | length) == $all then "split"
              else "unknown" end'
}

was=
for _ in 1 2 3 4 5 6; do
    now=$(verdict) || now=unknown
    [ "$now" != same ] || exit 0
    # Twice in a row, as it's a lot to conclude from one look.
    if [ "$now" = "$was" ] && [ "$now" = differs ]; then
        echo "etcd here has other data than most control planes, so it stops"
        touch "$DIFFERS"
        systemctl restart --no-block etcd.service
        exit 0
    fi
    was=$now
    sleep 5
done
[ "$was" != split ] || { echo "control planes have different data, and no half agrees"; exit 1; }
echo "too few control planes answered to compare with"
