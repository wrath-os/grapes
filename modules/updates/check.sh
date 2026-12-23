#!/bin/sh
# Runs the checks in `updates.checks`: 0 when all pass, 75 when one says not yet, and 1 when one
# says no. The last line printed is why. Before an upgrade, `WRATH_SYSTEM` is the system it's to,
# and a check that has said not yet for longer than its `within` counts as a no. Run by hand, it
# only shows how each one does.
set -eu
system=${WRATH_SYSTEM:-/run/system}
since=/run/wrath-update-checks
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
waits=""
refused=""

# Whether check $1 has said not yet for longer than $2 seconds. It counts from the first time it
# said so for this system, by a clock nobody sets, and only while it's asked every few minutes: a
# Kubernetes node may wait long for its turn in between.
too_long() {
    mkdir -p "$since"
    read -r now _ </proc/uptime
    now=${now%.*}
    read -r began last for_system 2>/dev/null <"$since/$1" || for_system=""
    if [ "$for_system" != "$system" ] || [ $((now - last)) -gt 600 ]; then
        began=$now
    fi
    echo "$began $now $system" >"$since/$1"
    [ $((now - began)) -gt "$2" ]
}

for check in "$system"/etc/wrath/update-checks/*.json; do
    name=$(basename "$check" .json)
    run=$(jq -r .run "$check")
    code=0
    timeout -k 5 60 env -u WRATH_INPUT "PATH=$system/bin" /bin/sh -c "$run" \
        </dev/null >"$work/said" || code=$?
    said=$(sed '/^[[:space:]]*$/d' "$work/said" | tail -n 1)
    case $code in
        0) said=${said:-passes} ;;
        75) said=${said:-not yet} ;;
        124 | 137) code=75 said="it didn't answer in a minute" ;;
        *) said=${said:-it ended with $code} ;;
    esac
    if [ "$code" = 75 ] && [ -n "${WRATH_SYSTEM:-}" ] &&
        too_long "$name" "$(jq .seconds "$check")"; then
        code=1
        said="$said, for longer than $(jq -r .within "$check")"
    fi
    case $code in
        0)
            [ -z "${WRATH_SYSTEM:-}" ] || rm -f "$since/$name"
            [ -n "${WRATH_SYSTEM:-}" ] || echo "check $name: $said"
            ;;
        75) waits="${waits}check $name: $said
" ;;
        *) refused="${refused}check $name: $said
" ;;
    esac
done

printf '%s%s' "$waits" "$refused"
if [ -n "$refused" ]; then
    # The upgrade fails, and the next one counts from the start.
    [ -z "${WRATH_SYSTEM:-}" ] || rm -rf "$since"
    exit 1
fi
[ -z "$waits" ] || exit 75
