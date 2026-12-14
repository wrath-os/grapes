#!/bin/sh
# Approves nodes' requests to renew their own certificates, each for its own name only. Not those of
# a machine that was taken out, which Kubernetes would do: it can't revoke a certificate, and this
# way one ends within 30 days.
set -eu
[ -e /run/kubernetes/etcdctl.env ] ||
    { echo "error: this machine is in no cluster" >&2; exit 2; }
. /run/kubernetes/etcdctl.env
[ -e "$JOINED" ] || exit 0
export KUBECONFIG=/run/kubernetes/admin.kubeconfig
kube() { kubectl --request-timeout=15s "$@"; }
asked=$(kube get certificatesigningrequests -o json | jq -c '.items[]
    | select((.status.conditions // []) == []
        and .spec.signerName == "kubernetes.io/kube-apiserver-client-kubelet"
        and (.spec.username | startswith("system:node:"))
        and any(.spec.groups[]?; . == "system:nodes"))
    | {id: .metadata.name, node: .spec.username[12:], request: .spec.request}')
[ -n "$asked" ] || exit 0
gone=$(kube -n kube-system get configmap wrath-machines -o json |
    jq -c '[.data // {} | keys[] | select(startswith("gone.")) | .[5:]]')
echo "$asked" | while read -r one; do
    get() { echo "$one" | jq -r ".$1"; }
    id=$(get id) node=$(get node)
    # It says the signature is good on a line of its own, before the subject.
    subject=$(get request | base64 -d | openssl req -verify -noout -subject -nameopt RFC2253 \
        2>/dev/null | sed -n '/^subject=/p') || continue
    case $subject in
        "subject=CN=system:node:$node,O=system:nodes" | \
            "subject=O=system:nodes,CN=system:node:$node") ;;
        *) echo "$node asks for a certificate that isn't its own: $subject" >&2; continue ;;
    esac
    if echo "$gone" | jq -e --arg node "$node" 'index($node)' >/dev/null; then
        kube certificate deny "$id"
    else
        kube certificate approve "$id"
    fi
done
