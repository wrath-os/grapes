#!/bin/sh
# Prints which cluster this machine is in, as what, and the control planes it knows of, for
# `wrath cluster`. One that's in none says which part it can have.
set -eu
run=/run/kubernetes record=/var/lib/kubernetes/membership.json
part=worker
[ "$(jq -r .control_plane "$WRATH_INPUT")" != true ] || part=control-plane
if [ -e "$record" ]; then
    server=$(jq -r .endpoint "$WRATH_INPUT") server=${server:-$(jq -r .address "$record")}
    case $server in *:*) ;; *) server=$server:6443 ;; esac
    jq -c --arg server "https://$server" \
        '{cluster, name, part, control_planes, server: $server, ca}' "$record"
else
    jq -nc --arg part "$part" '{cluster: null, part: $part}'
fi
