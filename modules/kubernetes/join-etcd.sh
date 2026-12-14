#!/bin/sh
# Decides how this machine's etcd starts, when it starts with nothing: as the first member of a
# new cluster, when someone asked for one here with `kube bootstrap` or its configuration has only
# one control plane, or as a learner in the cluster the other control planes have. Until there is
# one, it waits. With `--promote`, gives a learner its vote once it has caught up.
set -eu
. /run/kubernetes/etcdctl.env
asked=/var/lib/kubernetes/bootstrap
peer=https://$NODE_IP:2380

# What the other control planes' etcd says. Why none answers is kept for the message below.
others() {
    ETCDCTL_ENDPOINTS=$OTHERS etcdctl --command-timeout=5s "$@" 2> /run/kubernetes/etcdctl.error
}

# Each member as `id,status,name,peer,client,learner`. One that hasn't started has no name.
members() {
    others member list | sed 's/, /,/g'
}

# The id of the member at this machine's address, with whatever else its line has to match.
mine() {
    members | sed -n "s|^\([0-9a-f]*\),.*,$peer,$1\$|\1|p"
}

if [ "${1:-}" = --promote ]; then
    [ -n "$OTHERS" ] || exit 0
    # Those that have a vote already, and the one that began the cluster, have nothing to do.
    until [ -n "$(mine '.*,false')" ]; do
        id=$(mine '.*,true')
        [ -z "$id" ] || others member promote "$id" >/dev/null || true
        sleep 2
    done
    exit 0
fi

start() { # start STATE MEMBERS: what etcd reads when it has no data
    # The token gives every new cluster an id of its own, so members of one that was here before
    # don't take this one for theirs.
    cat > /run/kubernetes/etcd.env <<ENV
ETCD_INITIAL_CLUSTER_TOKEN=$NODE_NAME-$(date +%s)
ETCD_INITIAL_CLUSTER_STATE=$1
ETCD_INITIAL_CLUSTER=$2
ETCD_INITIAL_ADVERTISE_PEER_URLS=$peer
ENV
    exit 0
}

# What's left of a start that failed would have etcd begin a cluster of its own.
[ -e "$JOINED" ] || rm -rf "${JOINED%/*}"
said=
while true; do
    if [ -e "$DIFFERS" ]; then
        [ -n "$said" ] || echo "its data isn't what most control planes have, so it doesn't start"
        said=1
        sleep 3
        continue
    fi
    # It has a cluster's state, from before or from a snapshot `kube bootstrap` restored.
    if [ -e "$JOINED" ]; then
        rm -f "$asked"
        exit 0
    fi
    # Someone may have asked here, and then made the cluster on another control plane instead.
    if [ -e "$asked" ] && [ -n "$OTHERS" ] && others member list --consistency=s >/dev/null; then
        rm "$asked"
    fi
    # One that was let into a cluster never makes its own, whatever it knows of the others.
    if [ -e "$asked" ] || [ -z "$OTHERS$ASSIGNED" ]; then
        rm -f "$asked"
        echo "starting a new cluster"
        start new "$NODE_NAME=$peer"
    fi
    if [ -n "$OTHERS" ] && others member list >/dev/null; then
        # This machine has no data, so a member with its address or name is one that's gone.
        for id in $(members | sed -n -e "s|^\([0-9a-f]*\),.*,$peer,.*|\1|p" \
            -e "s|^\([0-9a-f]*\),[^,]*,$NODE_NAME,.*|\1|p"); do
            others member remove "$id"
        done
        # One learner at a time: with another catching up, this waits its turn.
        if others member add "$NODE_NAME" --learner --peer-urls="$peer" >/dev/null; then
            # NAME=PEER for each, and this one's name, which it has none of until it starts.
            all=$(members | sed -e "s|^[^,]*,[^,]*,[^,]*,$peer,.*|$NODE_NAME=$peer|" \
                -e 's|^[^,]*,[^,]*,\([^,]*\),\([^,]*\),.*|\1=\2|' | paste -sd ,)
            echo "joining as a learner"
            start existing "$all"
        fi
    fi
    if [ -z "$said" ]; then
        echo "waiting for a cluster to join, or for \`wrath kube bootstrap\` to make one here:" \
            "$(tail -n 1 /run/kubernetes/etcdctl.error)"
        said=1
    fi
    sleep 3
done
