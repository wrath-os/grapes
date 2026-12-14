#!/bin/sh
# Prints which cluster this machine is in, as what, and the control planes it knows of, for
# `wrath cluster`. One that's in none says which part it can have.
set -eu
run=/run/kubernetes
part=worker
[ "$(jq -r .control_plane "$WRATH_INPUT")" != true ] || part=control-plane
if [ -e "$run/cluster.json" ]; then
    . "$run/node.env"
    server=$(jq -r .endpoint "$WRATH_INPUT") server=${server:-$NODE_IP}
    case $server in *:*) ;; *) server=$server:6443 ;; esac
    jq -c --arg name "$NODE_NAME" --arg part "$part" --arg server "https://$server" \
        --rawfile ca "$run/ca.crt" \
        '{cluster, name: $name, part: $part, control_planes, server: $server, ca: $ca}' \
        "$run/cluster.json"
else
    jq -nc --arg part "$part" '{cluster: null, part: $part}'
fi
