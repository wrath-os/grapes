#!/bin/sh
# Shows what `wrath etcd report` says, for people.
set -eu
/run/system/bin/wrath etcd report --show | jq -r '
    if .cluster == null then .message else
        "\(.name) in \(.cluster), since \(.at) by \(.by)",
        "  \(.message)",
        (. as $r | .members // [] | .[] | "  \(.)\(
            if IN($r.sees[]) | not then "  no answer"
            elif . == $r.leader then "  leads" else "" end)")
    end'
