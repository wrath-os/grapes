# Telling someone when something happens to the machine: a generation didn't boot, an automatic
# upgrade failed, a disk of a pool failed, or on the one that keeps watch over a fleet, a machine is
# silent or not well, or well again. Each event is a target wrath or a module starts;
# every place in `notify.to` gets a unit wanted by the targets of the events it hears, which sends
# the event as JSON.

EVENTS = {
    "boot_failed": "wrath-boot-failed.target",
    "upgrade_failed": "wrath-upgrade-failed.target",
    "disk_failed": "wrath-disk-failed.target",
    "machines_unwell": "wrath-machines-unwell.target",
    "machines_well": "wrath-machines-well.target",
}

# These only happen where `services.fleet` is on, and it leaves what there is to say in
# /run/wrath-fleet/EVENT.json.
OF_A_FLEET = ["machines_unwell", "machines_well"]

SEND = "/etc/wrath/notify.sh"

# Sends an event as JSON: what happened, on which machine, when, and the machine's status, with what
# the fleet service says for its own events. A webhook that can't be reached is tried again for an
# hour or so, since what happened may well be that the network is gone. An event that happens again
# meanwhile starts no second one of these, so this looks for it. Usage:
# notify.sh EVENT webhook URL_FILE | notify.sh EVENT command PROGRAM [ARGS...]
SCRIPT = """#!/bin/sh
set -eu
event=$1
how=$2
shift 2
fleet=/run/wrath-fleet
# What the fleet service left to say of the event $1. It isn't root, so it has no say in the events
# of others, and a link it leaves isn't followed.
left() {
    case $1 in
        machines_*)
            dd if="$fleet/$1.json" iflag=nofollow,nonblock,fullblock bs=1M count=16 2>/dev/null |
                jq -cs '.[0] | objects // {}' 2>/dev/null || echo '{}'
            ;;
        *) echo '{}' ;;
    esac
}
message() {
    {
        printf '%s\\n' "$said"
        /run/system/bin/wrath status --json 2>/dev/null
    } | jq -cs --arg event "$event" --arg machine "$(hostname)" --arg at "$at" \\
        '.[0] + {event: $event, machine: $machine, at: $at, status: .[1]}'
}
send() {
    body=$(message) || return 1
    case $how in
        webhook)
            printf '%s\\n' "$body" | curl -sSf --max-time 60 --retry 5 --retry-connrefused \\
                -H 'Content-Type: application/json' --data-binary @- "$(cat "$1")" >/dev/null
            ;;
        command)
            printf '%s\\n' "$body" | "$@"
            ;;
    esac
}
said=
while true; do
    now=$(left "$event")
    if [ "$now" != "$said" ]; then
        said=$now
        at=$(date -u '+%Y-%m-%d %H:%M:%S')
        waits='60 300 900 3600'
    fi
    if send "$@"; then
        [ "$(left "$event")" != "$said" ] || exit 0
        continue
    fi
    wait=${waits%% *}
    if [ "$how" != webhook ] || [ -z "$wait" ]; then exit 1; fi
    waits=${waits#"$wait"}
    waits=${waits# }
    sleep "$wait"
    # Once nothing is wrong any more there's no use in saying that something was.
    if [ "$event" = machines_unwell ] &&
        [ "$fleet/machines_well.json" -nt "$fleet/machines_unwell.json" ] &&
        left machines_well | jq -e '.unwell == []' >/dev/null; then
        exit 0
    fi
done
"""

place = types.record(
    kind = option(
        types.one_of(["webhook", "command"]),
        required = True,
        doc = "How events get there: posted to `url`, or given to `command`.",
    ),
    url = option(
        types.str,
        optional = True,
        runtime = True,
        doc = "For `webhook`: where the event is posted as JSON. It can be a secret.",
    ),
    command = option(
        types.list(types.str),
        doc = "For `command`: a program and its arguments, given the event as JSON on stdin.",
    ),
    events = option(
        types.set(types.one_of(sorted(EVENTS.keys()))),
        doc = "The events this place hears. Without any, those in `notify.events`.",
    ),
)

def render(ctx: Context) -> None:
    notify = ctx.read("notify")
    if notify["by"] != "machine" or not notify["to"]:
        return
    fleet = ctx.read("services.fleet.enable")
    here = [event for event in EVENTS if fleet or event not in OF_A_FLEET]
    ctx.package("jq")
    ctx.package("curl")
    ctx.file(SEND, SCRIPT, 0o755)
    for name, to in sorted(notify["to"].items()):
        at = "notify.to." + name
        if to["kind"] == "webhook":
            if "url" not in to:
                ctx.error(at + ".url", "a webhook needs the `url` it posts to")
                continue
            url = "/etc/wrath/notify/%s.url" % name
            ctx.file(url, to["url"], 0o400)
            how = ["webhook", url]
        else:
            if not to["command"]:
                ctx.error(at + ".command", "a command needs the program it runs")
                continue
            how = ["command"] + to["command"]
        for event in sorted(to["events"] or notify["events"] or here):
            if event not in here:
                continue
            ctx.unit("wrath-notify-%s-%s.service" % (name, event.replace("_", "-")), {
                "Unit": {
                    "Description": "Tell %s: %s" % (name, event.replace("_", " ")),
                    "Wants": ["network-online.target"],
                    "After": ["network-online.target"],
                },
                "Service": {
                    "Type": "oneshot",
                    "ExecStart": " ".join(["/bin/sh", SEND, event] + how),
                },
                "Install": {"WantedBy": [EVENTS[event]]},
            })

module(
    name = "notify",
    options = {
        "notify": types.record(
            events = option(
                types.set(types.one_of(sorted(EVENTS.keys()))),
                doc = "The events that are sent: `boot_failed`, `upgrade_failed`, `disk_failed`, " +
                      "and from the machine with `services.fleet`, `machines_unwell` and " +
                      "`machines_well`. Without any, all of them.",
            ),
            by = option(
                types.one_of(["machine", "coordinator", "none"]),
                default = "machine",
                doc = "Who sends them: the machine itself, a fleet's coordinator, or nobody. " +
                      "Without a place to send to, `status` and the login notice still say.",
            ),
            to = option(types.map(place), doc = "Where events go, by a name of your choosing."),
        ),
    },
    render = render,
    configurations = ["system"],
)
