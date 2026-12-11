#!/bin/sh
# Runs the machine's backups now, or only those named, and waits for each to end.
set -eu
if [ "$#" -eq 0 ]; then
    set -- $(jq -r '.backups[]' "$WRATH_INPUT")
fi
for name; do
    if ! jq -e --arg name "$name" '.backups | index($name)' "$WRATH_INPUT" >/dev/null; then
        echo "error: there's no backup \`$name\`; there are: $(jq -r '.backups | join(", ")' "$WRATH_INPUT")" >&2
        exit 2
    fi
    echo "backing up $name"
    systemctl start --wait "restic-backup-$name.service"
done
