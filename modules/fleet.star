# The machine that keeps watch over the others: it asks each one starmole knows how it is, through
# its agent, and remembers what changed. It holds no key and changes nothing, so machines are as
# they were without it. The machines let it read, with `[agent] allow` on each. It has a user of its
# own, which starmole.star lets open the machines' agents through the daemon, and nothing else.

load("lib/durations.star", "seconds")

PAGE_SOCKET = "/run/wrath-fleet-page.sock"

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
            "starmole's config.toml is kept by hand, so it can't ask anyone until that has " +
            "`wrath-fleet = [\"wrath\"]` under `[daemon.open]`",
        )
    every = seconds(ctx, "services.fleet.every", cfg["every"])
    tell = cfg["tell"]
    asking = ["/run/system/bin/wrath-fleet", "ask", "--wrath", "/run/system/bin/wrath"]
    asking += ["--tell-after", str(seconds(ctx, "services.fleet.tell.after", tell["after"]))]
    for tag in tell["tags"]:
        if not tag or not all([c.isalnum() or c in "-_." for c in tag.elems()]):
            ctx.error("services.fleet.tell.tags", "a tag in starmole, such as `server`")
        asking.append("--tell-tag=" + tag)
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
            "ExecStart": " ".join(asking),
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
    # What there is to tell is in a file for each event, whose target `notify` hangs on. The service
    # may start nothing itself.
    for event, what in [
        ("machines-unwell", "Machines of the fleet are silent or not well"),
        ("machines-well", "Machines of the fleet are well again"),
    ]:
        name = "wrath-" + event
        ctx.unit(name + ".path", {
            "Unit": {"Description": "Notice when wrath-fleet has something to tell"},
            "Path": {"PathChanged": "/run/wrath-fleet/%s.json" % event.replace("-", "_")},
            "Install": {"WantedBy": "paths.target"},
        })
        ctx.unit(name + ".service", {
            "Unit": {"Description": "Start what tells of it"},
            "Service": {
                "Type": "oneshot",
                "ExecStart": "/run/system/bin/systemctl start --no-block %s.target" % name,
            },
        })
        ctx.unit(name + ".target", {
            "Unit": {"Description": what},
        })
    if cfg["viewers"]:
        _page(ctx)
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

def _page(ctx: Context) -> None:
    """What `viewers` see over starmole: one process answers each connection from what the service
    keeps, and can open no connection itself. starmole.star lets the viewers in."""
    ctx.unit("wrath-fleet-page.socket", {
        "Unit": {"Description": "The page of how the fleet's machines are"},
        "Socket": {
            "ListenStream": PAGE_SOCKET,
            "Accept": True,
            "SocketMode": "0600",
            "MaxConnections": 32,
        },
        "Install": {"WantedBy": "sockets.target"},
    })
    ctx.unit("wrath-fleet-page@.service", {
        "Unit": {
            "Description": "The page of how the fleet's machines are, for a viewer",
            # A viewer who hangs up or never asks is no failed unit, which would have this machine
            # say it isn't well.
            "CollectMode": "inactive-or-failed",
        },
        "Service": {
            "ExecStart": "/run/system/bin/wrath-fleet page",
            "StandardInput": "socket",
            "StandardOutput": "socket",
            "StandardError": "journal",
            "RuntimeMaxSec": "30s",
            "User": "wrath-fleet",
            "ProtectSystem": "strict",
            "ProtectHome": True,
            "PrivateDevices": True,
            "PrivateNetwork": True,
            "PrivateTmp": True,
            "NoNewPrivileges": True,
            "RestrictSUIDSGID": True,
            "RestrictAddressFamilies": "none",
            "CapabilityBoundingSet": "",
        },
    })
    ctx.set("services.starmole.services", {"wrath-fleet": {"connect": PAGE_SOCKET}})

module(
    name = "fleet",
    options = {
        "services.fleet": types.record(
            every = option(
                types.str,
                default = "30s",
                doc = "How long after one round of asking the next one starts.",
            ),
            tell = types.record(
                after = option(
                    types.str,
                    default = "10min",
                    doc = "How long a machine or cluster has to be silent or not well before " +
                          "the places in `notify.to` hear `machines_unwell`. They hear " +
                          "`machines_well` once it's over.",
                ),
                tags = option(
                    types.set(types.str),
                    doc = "Tell only of machines with one of these tags in starmole, such as " +
                          "to leave laptops out, and of clusters. Without any, of every " +
                          "machine that has answered before.",
                ),
            ),
            viewers = option(
                types.list(types.str),
                doc = "Who may see the page of how the machines are, by starmole's selectors " +
                      "such as `group:admins`: in its console, or with `starmole open " +
                      "NAME/wrath-fleet --port 8000`. They see every machine's line, also of " +
                      "one that wouldn't answer them itself. Without any there's no page.",
            ),
        ),
    },
    enable = False,
    render = render,
)
