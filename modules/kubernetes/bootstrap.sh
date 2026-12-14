#!/bin/sh
# Makes a new cluster that starts on this machine. Only for a cluster that doesn't exist yet: the
# other control planes join it by themselves. With `--from NAME`, it starts with what a snapshot
# has, for a cluster that's lost.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 1; }
case $#/${1:-} in
    0/) snapshot= ;;
    2/--from) snapshot=/var/lib/kubernetes/snapshots/${2%.db}.db ;;
    *) fail "it takes \`--from NAME\`, for a snapshot to start from, and nothing else" ;;
esac
[ -z "$snapshot" ] || [ -s "$snapshot" ] || fail "there's no snapshot $snapshot"
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
[ ! -e "$JOINED" ] || fail "this control plane is in a cluster already"
# One answers for itself even when too few are up for the cluster to.
if [ -n "$OTHERS" ] && ETCDCTL_ENDPOINTS=$OTHERS etcdctl --command-timeout=5s \
    member list --consistency=s >/dev/null 2>&1; then
    fail "another control plane has the cluster, and this one joins it by itself once most of its \
control planes are up"
fi
if [ -z "$snapshot" ]; then
    touch /var/lib/kubernetes/bootstrap
else
    restored=/var/lib/kubernetes/restored
    rm -rf "$restored"
    # The nodes remember what they saw last, which has to be older than what they see now.
    etcdutl snapshot restore "$snapshot" --data-dir="$restored" --name="$NODE_NAME" \
        --initial-cluster="$NODE_NAME=https://$NODE_IP:2380" \
        --initial-cluster-token="$NODE_NAME-$(date +%s)" \
        --initial-advertise-peer-urls="https://$NODE_IP:2380" \
        --bump-revision=1000000000 --mark-compacted 2> "$restored.log" ||
        fail "etcd can't restore it: $(tail -n 1 "$restored.log")"
    chown -R --reference=/var/lib/etcd/ "$restored"
    rm -rf "${JOINED%/*}"
    mv "$restored/member" /var/lib/etcd/
    rm -rf "$restored" "$restored.log"
fi
systemctl start --no-block etcd.service
echo "starting the cluster on $NODE_NAME"
tries=0
until kubectl --kubeconfig=/run/kubernetes/admin.kubeconfig get --raw /readyz >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 150 ] || fail "the API isn't up after five minutes; \
\`journalctl -u etcd -u kube-apiserver\` says why"
    sleep 2
done
echo "the API answers; the other nodes join by themselves"
