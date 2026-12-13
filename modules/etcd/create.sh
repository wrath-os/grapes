#!/bin/sh
# Makes a cluster of one: the authority its members prove themselves with, this machine's own
# certificate, and an etcd that others can then be admitted to.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/etcd-member pki=/var/lib/etcd-member/pki
[ "$#" -eq 1 ] || fail "name the cluster to make, such as \`prod\`"
case $1 in
    '' | -* | *[!a-z0-9-]*) fail "\`$1\` isn't a name of letters, digits and dashes" ;;
esac
cluster=$1
request=$(/run/system/bin/wrath etcd request)
request=$(echo "$request" | base64 -d)
name=$(echo "$request" | jq -r .name) address=$(echo "$request" | jq -r .address)
openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$pki/ca.key"
# From an hour ago, for a machine whose clock is behind.
from=$(date -u -d '1 hour ago' +%Y%m%d%H%M%SZ) to=$(date -u -d '10 years' +%Y%m%d%H%M%SZ)
openssl req -x509 -new -key "$pki/ca.key" -subj "/CN=etcd $cluster" \
    -not_before "$from" -not_after "$to" \
    -addext 'keyUsage=critical,keyCertSign' -out "$pki/ca.crt"
cat > "$pki/leaf" <<CNF
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature, keyAgreement
extendedKeyUsage = serverAuth, clientAuth
subjectAltName = DNS:$name, DNS:localhost, IP:127.0.0.1, IP:$address
CNF
echo "$request" | jq -r .csr |
    openssl x509 -req -CA "$pki/ca.crt" -CAkey "$pki/ca.key" -extfile "$pki/leaf" \
        -not_before "$from" -not_after "$to" -out "$pki/node.crt" 2>/dev/null
# The token gives every cluster an id of its own, also one by the name of an older one.
cat > "$state/etcd.env" <<ENV
NODE_NAME=$name
NODE_IP=$address
ETCD_INITIAL_CLUSTER_STATE=new
ETCD_INITIAL_CLUSTER_TOKEN=$cluster-$(date +%s)
ETCD_INITIAL_CLUSTER=$name=https://$address:2380
ETCD_INITIAL_ADVERTISE_PEER_URLS=https://$address:2380
ENV
jq -n --arg cluster "$cluster" --arg by "${WRATH_CALLER:-root}" \
    '{kind: "etcd", cluster: $cluster, part: "member", peers: {}, by: $by,
        at: (now | todate)}' > "$state/assignment.json.new"
mv "$state/assignment.json.new" "$state/assignment.json"
systemctl start etcd.service
export ETCDCTL_CACERT=$pki/ca.crt ETCDCTL_CERT=$pki/node.crt ETCDCTL_KEY=$pki/node.key
tries=0
until etcdctl endpoint health >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 60 ] || fail "etcd doesn't answer yet; \`journalctl -u etcd\` says why"
    sleep 0.5
done
echo "made the cluster $cluster, with $name in it"
