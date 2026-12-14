#!/bin/sh
# Prints a kubeconfig for whoever asks, with a certificate that ends in hours. It's named after
# the caller the agent saw, which is who the cluster's audit log says did something.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
case $#/${1:-} in
    0/) hours=12 ;;
    2/--hours) hours=$2 ;;
    *) fail "it takes \`--hours N\`, for how long it works, and nothing else" ;;
esac
case $hours in
    [1-9] | [1-9][0-9] | 1[0-6][0-9]) ;;
    *) fail "\`--hours\` takes a number up to 169, about a week" ;;
esac
[ -e /run/kubernetes/etcdctl.env ] || fail "this machine is in no cluster"
. /run/kubernetes/etcdctl.env
run=/run/kubernetes
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
# A certificate's name is at most 64 characters.
who=$(printf %s "${WRATH_CALLER:-root@$NODE_NAME}" | tr '/=+\n' '....' | cut -c1-64)
cat > "$made/cnf" <<CNF
[leaf]
keyUsage = critical, digitalSignature
extendedKeyUsage = clientAuth
CNF
openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$made/key"
openssl x509 -new -extfile "$made/cnf" -extensions leaf \
    -not_before "$(date -u -d '5 minutes ago' +%Y%m%d%H%M%SZ)" \
    -not_after "$(date -u -d "$hours hours" +%Y%m%d%H%M%SZ)" \
    -CA "$run/ca.crt" -CAkey "$run/ca.key" -force_pubkey "$made/key" \
    -subj "/O=wrath:admins/CN=$who" -out "$made/crt"
endpoint=$(jq -r .endpoint "$WRATH_INPUT")
endpoint=${endpoint:-$NODE_IP}
case $endpoint in
    *:*) ;;
    *) endpoint=$endpoint:6443 ;;
esac
jq --arg server "https://$endpoint" --arg who "$who" \
    --rawfile crt "$made/crt" --rawfile key "$made/key" '
        .clusters[0].cluster.server = $server
        | .users = [{name: $who, user: {
            "client-certificate-data": ($crt | @base64), "client-key-data": ($key | @base64)
        }}]
        | .contexts[0].context.user = $who
    ' "$run/admin.kubeconfig"
