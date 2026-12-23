#!/bin/sh
# Gives up this member's turn once its etcd is well again, so the next one can go. With `--boot`, as
# `etcd-upgraded.service` runs it, it waits for as long as that takes.
set -eu
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki turn=wrath/turn
going=/run/wrath-etcd-upgrade
counted=/sys/firmware/efi/efivars/LoaderBootCountPath-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f
case ${1:-} in
    '') boot= ;;
    --boot) boot=1 ;;
    *) echo "error: it takes \`--boot\` and nothing else" >&2; exit 2 ;;
esac
if [ -n "$boot" ]; then
    # An upgrade under way gives the turn up itself, unless it ends before it gets to that.
    while pid=$(cat "$going" 2>/dev/null); do
        [ -n "$pid" ] || exit 0
        kill -0 "$pid" 2>/dev/null || break
        sleep 3
    done
    # A boot that turns out bad reboots without asking, so the turn is kept until this one is good.
    while [ -e "$counted" ] && ! systemctl -q is-active boot-complete.target; do
        sleep 3
    done
    to=$(cat "$state/upgrading" 2>/dev/null || true)
    if [ -n "$to" ] && [ "$to" != "$(readlink -f /run/system)" ]; then
        for made in /wrath/system/generations/*; do
            [ "$(readlink -f "$made")" = "$to" ] || continue
            echo "this member came back from an upgrade with another system than the upgrade's, so \
it keeps its turn and the others wait; \`wrath etcd after-upgrade\` lets them go"
            exit 0
        done
    fi
fi
rm -f "$going" "$state/upgrading"
[ -e "$state/assignment.json" ] || exit 0
# It goes on trying, however this ends.
[ -n "$boot" ] || systemctl start --no-block etcd-upgraded.service 2>/dev/null || true
. "$state/etcd.env"
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
export ETCDCTL_ENDPOINTS=https://$NODE_IP:2379

# Gives it up, or fails when etcd isn't well here.
give_up() {
    etcdctl --command-timeout=5s endpoint health >/dev/null 2>&1 || return 1
    holder=$(etcdctl get "$turn" --print-value-only 2>/dev/null) || return 1
    [ "${holder%% *}" = "$NODE_NAME" ] || return 0
    printf 'value("%s") = "%s"\n\ndel %s\n\n\n' "$turn" "$holder" "$turn" |
        etcdctl txn >/dev/null 2>&1
}
tries=0
until give_up; do
    # It may have left the cluster meanwhile.
    [ -e "$state/assignment.json" ] || exit 0
    tries=$((tries + 1))
    if [ -z "$boot" ] && [ "$tries" -ge 100 ]; then
        echo "etcd isn't well here since the upgrade, so it keeps its turn and the others wait"
        exit 1
    fi
    sleep 3
done
