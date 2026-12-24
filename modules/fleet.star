# The machine that keeps watch over the others: it asks each one starmole knows how it is, through
# its agent, and remembers what changed. It holds no key and changes nothing, so machines are as
# they were without it. The machines let it read, with `[agent] allow` on each. It has a user of its
# own, which starmole.star makes one of the daemon's operators: only they may open streams.

load("lib/durations.star", "seconds")

def render(ctx: Context) -> None:
    cfg = ctx.read("services.fleet")
    if not ctx.read("services.starmole.enable"):
        ctx.error(
            "services.fleet.enable",
            "the machines are asked over starmole, so it needs `services.starmole.enable = true`",
        )
        return
    if "id" not in ctx.read("services.starmole.network"):
        ctx.warn(
            "services.fleet.enable",
            "starmole's config.toml is kept by hand, so it can't ask anyone until \"wrath-fleet\" is " +
            "among `operators` under `[daemon]` there",
        )
    every = seconds(ctx, "services.fleet.every", cfg["every"])
    ctx.package("wrath-fleet")
    ctx.file(
        "/etc/sysusers.d/wrath-fleet.conf",
        "u wrath-fleet - \"keeps watch over the machines\" /var/lib/wrath-fleet\n",
    )
    ctx.unit("wrath-fleet.service", {
        "Unit": {
            "Description": "Ask the fleet's machines how they are",
            "Wants": "starmole.service",
            "After": "starmole.service",
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": "/run/system/bin/wrath-fleet ask --wrath /run/system/bin/wrath",
            # starmole looks for its own files under HOME before it asks the machine's.
            "Environment": ["PATH=/run/system/bin", "HOME=/var/lib/wrath-fleet"],
            "TimeoutStartSec": "10min",
            "StateDirectory": "wrath-fleet",
            "StateDirectoryMode": "0700",
            "RuntimeDirectory": "wrath-fleet",
            "RuntimeDirectoryPreserve": True,
            "User": "wrath-fleet",
            "ProtectSystem": "strict",
            "ProtectHome": True,
            "PrivateDevices": True,
            "PrivateTmp": True,
            "NoNewPrivileges": True,
            "RestrictSUIDSGID": True,
            "RestrictAddressFamilies": "AF_UNIX",
            "CapabilityBoundingSet": "",
            # What changed is in the journal, and not that it asked.
            "SyslogLevel": "notice",
            "LogLevelMax": "notice",
        },
    })
    ctx.unit("wrath-fleet.timer", {
        "Unit": {"Description": "Ask the fleet's machines how they are, every so often"},
        "Timer": {"OnActiveSec": 5, "OnUnitInactiveSec": every, "AccuracySec": 1},
        "Install": {"WantedBy": "timers.target"},
    })
    for verb, doc in [
        ("status", "Show how every machine and cluster is, and since when."),
        ("changes", "Show what happened to the machines, or to the one you name."),
    ]:
        ctx.command(
            "fleet " + verb,
            run = "fleet/fleet.sh",
            uses = ["jq", "wrath-fleet"],
            input = {"verb": verb},
            root = True,
            doc = doc,
        )

module(
    name = "fleet",
    options = {
        "services.fleet": types.record(
            every = option(
                types.str,
                default = "30s",
                doc = "How long after one round of asking the next one starts.",
            ),
        ),
    },
    enable = False,
    render = render,
)
