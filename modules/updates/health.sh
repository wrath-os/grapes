#!/bin/sh
# Says whether the running system is well, as it has to be all the time `updates.soak` says before
# a release is good here: no unit failed, and what `boot.health` and `updates.checks` check. It ends
# with 1 otherwise, and the last line printed is why.
set -eu
system=/run/system

unwell() {
    echo "$1"
    exit 1
}

failed=$(systemctl list-units --failed --plain --no-legend) || unwell "systemctl doesn't answer"
[ -z "$failed" ] || unwell "${failed%% *} failed"
if [ -e /etc/wrath/boot-health.json ]; then
    said=$(PATH=$system/bin ONLY_LOOK=1 /bin/sh /etc/wrath/boot-health.sh 10 \
        /etc/wrath/boot-health.json 2>&1) ||
        unwell "$(printf '%s\n' "$said" | tail -n 1)"
fi
if [ -d "$system/etc/wrath/update-checks" ]; then
    said=$("$system/bin/wrath" updates check 2>/dev/null) ||
        unwell "$(printf '%s\n' "$said" | tail -n 1)"
fi
echo "no unit failed, and every check passes"
