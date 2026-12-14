#!/bin/sh
# Joins the cluster that answered this machine's request, and waits until it has this node, and for
# a control plane, until its etcd has a vote. With `--created FILE`, as `kube create` calls it, the
# answer is this machine's own, and there's nothing to wait for yet.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
state=/var/lib/kubernetes kubelet=/var/lib/kubelet
[ ! -e "$state/assignment.json" ] ||
    fail "this machine is in \`$(jq -r .cluster "$state/assignment.json")\` already"
created=
[ "${1:-}" != --created ] || { created=1; shift; }
[ "$#" -eq 1 ] || fail "it takes what \`wrath kube admit\` printed on a control plane"
[ -s "$state/node.key" ] || fail "this machine hasn't asked yet, with \`wrath kube request\`"
bad="that isn't what \`wrath kube admit\` prints"
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
if [ -n "$created" ]; then
    cp "$1" "$made/answer"
else
    echo "$1" | base64 -d 2>/dev/null > "$made/answer" || fail "$bad"
fi
part=worker
[ "$(jq -r .control_plane "$WRATH_INPUT")" != true ] || part=control-plane
jq -e --arg part "$part" '.kind == "kubernetes" and .part == $part
    and all(.cluster, .name, .address, .ca, .crt; strings) and (.peers | length > 0)
    and all(.peers | to_entries[]; (.key | test("^[a-z0-9-]+$")) and (.value | test("^[0-9.]+$")))
    ' "$made/answer" >/dev/null 2>&1 || fail "$bad"
jq -j .ca "$made/answer" > "$made/ca"
jq -j .crt "$made/answer" > "$made/crt"
openssl verify -CAfile "$made/ca" "$made/crt" >/dev/null 2>&1 || fail "$bad"
[ "$(openssl x509 -in "$made/crt" -noout -pubkey)" = \
    "$(openssl pkey -in "$state/node.key" -pubout)" ] ||
    fail "that answer was made for another machine, or for an older request of this one"
if [ "$part" = control-plane ] && [ -z "$created" ]; then
    jq -j '.keys // ""' "$made/answer" | base64 -d 2>/dev/null |
        age -d -i "$state/node.age" > "$state/keys.json.new" 2>/dev/null ||
        fail "the cluster's keys in that answer aren't encrypted to this machine"
    [ "$(jq -j '."ca.crt"' "$state/keys.json.new")" = "$(cat "$made/ca")" ] || fail "$bad"
    mv "$state/keys.json.new" "$state/keys.json"
fi

# As the kubelet keeps it, so it renews this one as it would its own.
mkdir -p "$kubelet/pki"
cat "$made/crt" "$state/node.key" > "$kubelet/pki/kubelet-client-joined.pem"
ln -sfn kubelet-client-joined.pem "$kubelet/pki/kubelet-client-current.pem"
jq .peers "$made/answer" > "$state/control-planes.json.new"
mv "$state/control-planes.json.new" "$state/control-planes.json"
jq 'del(.crt, .keys)' "$made/answer" > "$state/assignment.json.new"
mv "$state/assignment.json.new" "$state/assignment.json"
rm -f "$state/node.key" "$state/node.age"
systemctl start kubernetes.service
[ -z "$created" ] || exit 0
name=$(jq -r .name "$made/answer") tries=0
export KUBECONFIG=$kubelet/kubeconfig
until why=$(kubectl --request-timeout=5s get node "$name" 2>&1); do
    tries=$((tries + 1))
    [ "$tries" -lt 150 ] || fail "the cluster doesn't have $name yet: $(echo "$why" | tail -n 1); \
\`journalctl -u kubelet\` may say why"
    sleep 1
done
tries=0
until [ "$part" = worker ] || systemctl -q is-active etcd-promote.service; do
    tries=$((tries + 1))
    [ "$tries" -lt 300 ] || fail "etcd on $name has no vote yet; \`journalctl -u etcd\` may say why"
    sleep 1
done
echo "$name joined $(jq -r .cluster "$made/answer")"
