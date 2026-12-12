#!/bin/sh
# Saves the cluster's state, as etcd has it, under a name or the time, and says where. Secrets in it
# are encrypted with a key that's in the configuration's `kubernetes-control-plane` secret.
set -eu
umask 077
. /run/kubernetes/etcdctl.env
name=${1:-$(date -u +%Y-%m-%dT%H%M%SZ)}
case $name in
    .* | -* | */*) echo "error: \`$name\` isn't a name for a file" >&2; exit 2 ;;
esac
file=/var/lib/kubernetes/snapshots/$name.db
mkdir -p "${file%/*}"
etcdctl snapshot save "$file" >&2
echo "$file"
