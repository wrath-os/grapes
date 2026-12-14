#!/bin/sh
# Prints a certificate for whoever asks, as kubectl takes one from a program, that ends in 15
# minutes. It has the names the agent knows its caller by, which `services.kubernetes.access` and
# the cluster's own role bindings give roles. Root, as over SSH, is an admin.
set -eu
umask 077
fail() { echo "error: $1" >&2; exit 2; }
[ -e /run/kubernetes/etcdctl.env ] || fail "this machine is in no cluster"
. /run/kubernetes/etcdctl.env
run=/run/kubernetes
# The agent says who calls, root included. Without it, only root runs this, and an agent that
# doesn't say isn't taken for root.
names=${WRATH_CALLER_IS:-}
[ -n "$names" ] || [ -z "${WRATH_CALLER:-}" ] || fail "the agent here doesn't say who asks"
[ -n "$names" ] || names='["root"]'
made=$(mktemp -d)
trap 'rm -rf "$made"' EXIT
# A subject's parts are at most 64 characters. Names with anything else in them aren't made to fit,
# as they'd be another's.
echo "$names" | jq -r '.[] | "caller:" + . | select(test("\\A[A-Za-z0-9:@._-]{1,64}\\z"))' \
    > "$made/names"
if [ "$names" = '["root"]' ]; then
    subject="/O=wrath:admins/CN=$(printf %s "${WRATH_CALLER:-root}@$NODE_NAME" |
        tr -c 'A-Za-z0-9:@._-' . | cut -c1-64)"
else
    [ -s "$made/names" ] || fail "none of your names can be in a certificate: $names"
    # Who it was, for the audit log: the person when there is one.
    who=$(grep -m 1 -e '^caller:user:' -e '^caller:local:' "$made/names" ||
        grep -m 1 '^caller:name:' "$made/names" || head -n 1 "$made/names")
    subject="$(sed 's|^|/O=|' "$made/names" | tr -d '\n')/CN=$who"
fi
cat > "$made/cnf" <<CNF
[leaf]
keyUsage = critical, digitalSignature
extendedKeyUsage = clientAuth
CNF
openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$made/key"
ends=$(($(date +%s) + 900))
openssl x509 -new -extfile "$made/cnf" -extensions leaf \
    -not_before "$(date -u -d '5 minutes ago' +%Y%m%d%H%M%SZ)" \
    -not_after "$(date -u -d "@$ends" +%Y%m%d%H%M%SZ)" \
    -CA "$run/ca.crt" -CAkey "$run/ca.key" -force_pubkey "$made/key" \
    -subj "$subject" -out "$made/crt"
jq -n --rawfile crt "$made/crt" --rawfile key "$made/key" --argjson ends "$ends" '{
    apiVersion: "client.authentication.k8s.io/v1", kind: "ExecCredential", status: {
        expirationTimestamp: ($ends | todate), clientCertificateData: $crt, clientKeyData: $key
    }}' -c
