#!/bin/sh
# Gets a node ready to start: which machine it is and at what address, and what it proves that
# with. A control plane makes its own certificates from the cluster's authorities, kept in
# /var/lib/kubernetes/pki and made again when they're a month from ending or say something else
# than they should. The rest goes in /run/kubernetes, anew at every boot. With `--restart`, the
# parts whose certificates changed start again.
set -eu
umask 077
run=/run/kubernetes pki=/var/lib/kubernetes/pki secrets=/run/wrath/secrets
assignment=/var/lib/kubernetes/assignment.json
input() { jq -r "$1" "$WRATH_INPUT"; }
fail() { echo "error: $1" >&2; exit 1; }
put() { # put FILE: replaces a file at once, with what it's given. The report runs this too.
    new=$(mktemp "$1.XXXXXX") && cat > "$new" && mv "$new" "$1"
}
cluster=$(input .cluster) planes=$(input '.control_planes | tojson')
controls=$(input .control_plane) assigned=$(input .assignable)
name=$(tr '[:upper:]' '[:lower:]' < /proc/sys/kernel/hostname)

# A machine that was let into a cluster has what it joined with, and its certificate.
if [ "$assigned" = true ]; then
    admitted=$(jq -r .name "$assignment")
    [ "$admitted" = "$name" ] || fail "this machine is called \`$name\` now, and the cluster let \
it in as \`$admitted\`; \`wrath kube leave --force\`, and join again"
    mkdir -p "$run"
    jq -j .ca "$assignment" | put "$run/ca.crt"
    cluster=$(jq -r .cluster "$assignment") address=$(jq -r .address "$assignment")
    planes=$(cat /var/lib/kubernetes/control-planes.json)
    { cat /etc/kubernetes/haproxy.cfg &&
        jq -r 'to_entries[] | "    server \(.key) \(.value):6443"' \
            /var/lib/kubernetes/control-planes.json; } | put "$run/haproxy.cfg"
    jq --arg server "https://$(input .balancer)" --arg ca "$run/ca.crt" '{
        apiVersion: "v1", kind: "Config", "current-context": .cluster,
        clusters: [{name: .cluster, cluster: {server: $server, "certificate-authority": $ca}}],
        users: [{name: "node", user: {
            "client-certificate": "/var/lib/kubelet/pki/kubelet-client-current.pem",
            "client-key": "/var/lib/kubelet/pki/kubelet-client-current.pem"
        }}],
        contexts: [{name: .cluster, context: {cluster: .cluster, user: "node"}}]
    }' "$assignment" | put /var/lib/kubelet/kubeconfig
fi

mkdir -p "$run" "$pki"
# The cluster this is in and its control planes, as declared or as they are now.
jq -n --arg cluster "$cluster" --argjson planes "$planes" \
    '{cluster: $cluster, control_planes: $planes}' | put "$run/cluster.json"

declared=kubernetes-node
[ "$controls" != true ] || declared="$declared kubernetes-control-plane"
[ "$assigned" != true ] || declared=
for secret in $declared; do
    [ -s "$secrets/$secret" ] ||
        fail "the secret \`$secret\` isn't here; \`wrath secret generate\` makes it"
done

if [ "$assigned" = true ]; then
    :
elif [ "$controls" = true ]; then
    address=$(jq -r --arg name "$name" '.control_planes[$name] // ""' "$WRATH_INPUT")
    [ -n "$address" ] || fail "this machine is called \`$name\`, and \`control_planes\` lists \
$(input '.control_planes | keys | join(", ")')"
else
    # The first address this machine has in a network nodes are in, once it has one.
    tries=0 address=
    until [ -n "$address" ]; do
        for network in $(input '.node_networks[]'); do
            found=$(ip -json -4 address show to "$network" scope global)
            address=$(echo "$found" | jq -r '[.[].addr_info[]?.local][0] // ""')
            [ -z "$address" ] || break
        done
        tries=$((tries + 1))
        [ "$tries" -lt 60 ] ||
            fail "no address here is in \`node_networks\`: $(input '.node_networks | join(", ")')"
        [ -n "$address" ] || sleep 1
    done
fi

printf 'NODE_NAME=%s\nNODE_IP=%s\n' "$name" "$address" | put "$run/node.env"

# kubeconfig NAME SERVER: a kubeconfig carrying all it needs, with the user's fields as it's given
# them. Keys are never among a command's arguments, which anyone on the machine can read.
kubeconfig() {
    jq --arg server "https://$2" --rawfile ca "$run/ca.crt" \
        --arg cluster "$cluster" '{
            apiVersion: "v1", kind: "Config", "current-context": $cluster,
            clusters: [{name: $cluster, cluster: {
                server: $server, "certificate-authority-data": ($ca | @base64)
            }}],
            users: [{name: "node", user: .}],
            contexts: [{name: $cluster, context: {cluster: $cluster, user: "node"}}]
        }' | put "$run/$1.kubeconfig"
}

if [ "$assigned" != true ]; then
    jq -j '."ca.crt"' "$secrets/kubernetes-node" | put "$run/ca.crt"
    jq '{token}' "$secrets/kubernetes-node" | kubeconfig join "$(input .balancer)"
fi
[ "$controls" = true ] || exit 0

# With a clock that's behind, certificates would end before the cluster began.
began=$(date -d "$(openssl x509 -in "$run/ca.crt" -noout -startdate | cut -d= -f2)" +%s)
[ "$(date +%s)" -ge "$began" ] || echo "waiting for the time: the clock says $(date)"
until [ "$(date +%s)" -ge "$began" ]; do
    sleep 1
done

keys=$secrets/kubernetes-control-plane
[ "$assigned" != true ] || keys=/var/lib/kubernetes/keys.json
for file in $(jq -r 'keys[] | select(contains("."))' "$keys"); do
    jq -j --arg file "$file" '.[$file]' "$keys" | put "$run/$file"
done
[ "$assigned" = true ] ||
    jq -r '"\(.token),system:bootstrap:wrath,wrath,\"system:bootstrappers\""' "$keys" |
        put "$run/tokens.csv"
jq '{
    apiVersion: "apiserver.config.k8s.io/v1", kind: "EncryptionConfiguration",
    resources: [{resources: ["secrets"], providers: [
        {secretbox: {keys: [{name: "wrath", secret: .encryption}]}}, {identity: {}}
    ]}]
}' "$keys" | put "$run/encryption.json"

# certificate NAME AUTHORITY SUBJECT USAGE [NAMES]: a key and a year's certificate, unless the one
# that's there will do. What was made stays listed until a run with `--restart` has it used.
changed=$run/changed
certificate() {
    at=$pki/$1 authority=$run/$2 wanted="$3 $4 ${5:-}"
    if [ "$(cat "$at.wanted" 2>/dev/null)" = "$wanted" ] &&
        openssl x509 -in "$at.crt" -noout -checkend 2592000 >/dev/null 2>&1 &&
        openssl verify -CAfile "$authority.crt" "$at.crt" >/dev/null 2>&1; then
        return
    fi
    rm -f "$at.wanted"
    cat > "$run/leaf.cnf" <<CNF
[leaf]
basicConstraints = critical, CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = $4
${5:+subjectAltName = $5}
CNF
    openssl genpkey -quiet -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$at.key"
    # From an hour ago, for a peer whose clock is behind.
    openssl x509 -new -extfile "$run/leaf.cnf" -extensions leaf \
        -not_before "$(date -u -d '1 hour ago' +%Y%m%d%H%M%SZ)" \
        -not_after "$(date -u -d '365 days' +%Y%m%d%H%M%SZ)" \
        -CA "$authority.crt" -CAkey "$authority.key" -force_pubkey "$at.key" \
        -subj "$3" -out "$at.crt"
    echo "$wanted" > "$at.wanted"
    echo "made the certificate for $1"
    echo "$1" >> "$changed"
}

endpoint=$(input .endpoint) endpoint=${endpoint%:*}
case $endpoint in
    '') people= ;;
    *[!0-9.]*) people=",DNS:$endpoint" ;;
    *) people=",IP:$endpoint" ;;
esac
names=DNS:kubernetes,DNS:kubernetes.default,DNS:kubernetes.default.svc
names=$names,DNS:kubernetes.default.svc.cluster.local,DNS:localhost,DNS:$name
names=$names,IP:127.0.0.1,IP:$(input .api_address),IP:$address$people
certificate api ca /CN=kube-apiserver serverAuth "$names"
certificate api-to-kubelet ca /CN=wrath:api-server clientAuth
certificate api-to-etcd etcd-ca /CN=kube-apiserver clientAuth
certificate front-proxy front-proxy-ca /CN=wrath:front-proxy clientAuth
certificate etcd etcd-ca "/CN=$name" "serverAuth, clientAuth" \
    "DNS:$name,DNS:localhost,IP:127.0.0.1,IP:$address"
certificate kube-controller-manager ca /CN=system:kube-controller-manager clientAuth
certificate kube-scheduler ca /CN=system:kube-scheduler clientAuth
# What this machine's own commands use. It's root's alone, who has the authority's key anyway.
certificate admin ca "/O=system:masters/CN=wrath:$name" clientAuth

for user in kube-controller-manager kube-scheduler admin; do
    jq -n --rawfile crt "$pki/$user.crt" --rawfile key "$pki/$user.key" \
        '{"client-certificate-data": ($crt | @base64), "client-key-data": ($key | @base64)}' |
        kubeconfig "$user" 127.0.0.1:6443
done
# etcd makes JOINED in one go when it's in a cluster. What it makes before that may be from a try
# that failed, and says nothing. DIFFERS is beside it, so it goes when the data does.
cat > "$run/etcdctl.env" <<ENV
export ETCDCTL_CACERT=$run/etcd-ca.crt ETCDCTL_CERT=$pki/etcd.crt ETCDCTL_KEY=$pki/etcd.key
export ETCDCTL_ENDPOINTS=https://127.0.0.1:2379 NODE_NAME=$name NODE_IP=$address
JOINED=/var/lib/etcd/member/wal DIFFERS=/var/lib/etcd/member/differs
ASSIGNED=$([ "$assigned" != true ] || echo 1)
OTHERS=$(jq -r --arg name "$name" \
    '[.control_planes | del(.[$name])[] | "https://\(.):2379"] | join(",")' "$run/cluster.json")
ENV

[ "${1:-}" = --restart ] && [ -e "$changed" ] || exit 0
while read -r part; do
    case $part in
        api | api-to-* | front-proxy) echo kube-apiserver.service ;;
        etcd | kube-*) echo "$part.service" ;;
    esac
done < "$changed" | sort -u | while read -r unit; do
    # They start after `kubernetes.service`, whose reload runs this, so there's no waiting for them.
    systemctl --no-block try-restart "$unit"
done
rm "$changed"
