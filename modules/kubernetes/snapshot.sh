#!/bin/sh
# Saves the cluster's state, as etcd has it, under a name or the time, and says where. Secrets in it
# are encrypted with a key that's in the configuration's `kubernetes-control-plane` secret.
# With KEEP, as the timer runs it, only that many of the timer's own stay.
set -eu
umask 077
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
if [ -n "${KEEP:-}" ] && [ ! -e "$JOINED" ]; then
    echo "in no cluster yet, so there's nothing to save"
    exit 0
fi
name=${1:-${KEEP:+scheduled-}$(date -u +%Y-%m-%dT%H%M%SZ)}
case $name in
    .* | -* | */*) echo "error: \`$name\` isn't a name for a file" >&2; exit 2 ;;
esac
file=/var/lib/kubernetes/snapshots/$name.db
mkdir -p "${file%/*}"
etcdctl snapshot save "$file" >&2
echo "$file"
[ -n "${KEEP:-}" ] || exit 0
# Their names sort by when they were made.
ls "${file%/*}"/scheduled-*Z.db | head -n "-$KEEP" | while read -r old; do rm -- "$old"; done
