#!/bin/sh
# Has a say before a switch that restarts etcd, or a reboot. A member goes when no other has the
# turn, which is a key in etcd itself, and every other is well. What it prints last is why it waits.
set -eu
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki turn=wrath/turn
# There while an upgrade is under way, with the process that runs it, so `etcd-upgraded.service`
# leaves the turn alone. Before a reboot it's empty, as that ends with the boot.
going=/run/wrath-etcd-upgrade
[ -e "$state/assignment.json" ] || exit 0
. "$state/etcd.env"
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
own=https://$NODE_IP:2379
healthy() { ETCDCTL_ENDPOINTS=$1 etcdctl --command-timeout=5s endpoint health >/dev/null 2>&1; }
not_yet() { echo "$1"; exit 75; }

# What's wrong here may be what the upgrade repairs, so without its own etcd it asks another.
others=$(grep -vxF "$own" "$state/members" 2>/dev/null || true)
ask=
for at in "$own" $others; do
    if healthy "$at"; then
        ask=$at
        break
    fi
done
if [ -z "$ask" ]; then
    # The only member has nobody to wait for.
    [ -n "$others" ] || [ ! -s "$state/members" ] || exit 0
    not_yet "etcd doesn't answer here or on another member"
fi
export ETCDCTL_ENDPOINTS=$ask
members=$(etcdctl member list) || not_yet "etcd doesn't say who its members are"
[ "$(echo "$members" | wc -l)" -gt 1 ] || exit 0

mine="$NODE_NAME $(date -u +%Y-%m-%dT%H:%M:%SZ)"
taken=
# Has the unit see to the turn if this upgrade ends early, and gives it back now when it doesn't go
# on. A turn kept from an upgrade that didn't work out stays until this member is well.
ends() {
    if [ "$1" != 0 ]; then
        rm -f "$going" "$state/upgrading"
        [ -z "$taken" ] || printf 'value("%s") = "%s"\n\ndel %s\n\n\n' "$turn" "$mine" "$turn" |
            etcdctl txn >/dev/null 2>&1 || true
    fi
    [ "$1" = 0 ] && [ ! -s "$going" ] ||
        systemctl start --no-block etcd-upgraded.service 2>/dev/null || true
}
trap 'ends $?' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM HUP
if [ "${WRATH_REBOOT:-}" = yes ]; then
    # What it has to come back with.
    readlink -f "$WRATH_SYSTEM" > "$state/upgrading"
    : > "$going"
else
    rm -f "$state/upgrading"
    echo "$PPID" > "$going"
fi
systemctl stop etcd-upgraded.service 2>/dev/null || true
# From here it may have the turn also when the answer gets lost.
taken=1
said=$(printf 'create("%s") = "0"\n\nput %s "%s"\n\nget %s\n\n' "$turn" "$turn" "$mine" "$turn" |
    etcdctl txn 2>/dev/null) || not_yet "etcd doesn't say whose turn it is"
if [ "$(echo "$said" | head -n 1)" != SUCCESS ]; then
    taken=
    holder=$(echo "$said" | tail -n 1)
    [ "${holder%% *}" = "$NODE_NAME" ] ||
        not_yet "${holder%% *} is upgrading, since ${holder#* }"
fi

while IFS=, read -r _ _ name _ at learner; do
    if [ -z "$name" ] || [ "$learner" != false ]; then
        not_yet "${name:-a new member} is still joining"
    fi
    [ "$name" = "$NODE_NAME" ] || healthy "$at" </dev/null || not_yet "etcd isn't well on $name"
done <<ALL
$(echo "$members" | sed 's/, /,/g')
ALL
