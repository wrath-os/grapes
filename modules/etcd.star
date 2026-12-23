# A machine that can be a member of an etcd cluster. Its configuration says nothing of which: that's
# given to it while it runs, by the commands beside this module, and kept in STATE, which no
# generation changes. So any number of machines have one configuration and are built before anyone
# knows what they're for. This is a trial of how clusters are made; the commands may change.

BIN = "/run/system/bin/"

# What a member is part of, and what it proves that with. It's there once the machine is a member.
STATE = "/var/lib/etcd-member"

# How many seconds apart a member says how it is.
REPORT_EVERY = 15

def commands(ctx: Context, cfg: dict[str, typing.Any]) -> None:
    """The scripts beside this module, each `etcd NAME`."""

    def script(name: str, uses: list[str], doc: str) -> None:
        ctx.command(
            "etcd " + name,
            run = "etcd/%s.sh" % name,
            uses = ["coreutils", "etcdctl", "jq", "sed", "systemd"] + uses,
            input = {"networks": cfg["networks"]},
            root = True,
            doc = doc,
        )

    script("create", ["openssl"], "Make a new cluster, by the name you give, of this machine.")
    script(
        "request",
        ["iproute2", "openssl"],
        "Print what a member of a cluster needs to let this machine in. It holds no secret.",
    )
    script(
        "admit",
        ["openssl"],
        "Let in the machine that made a request, and print what it joins with, for it alone.",
    )
    script("join", ["openssl"], "Join the cluster whose member answered this machine's request.")
    script(
        "leave",
        [],
        "Take this machine out of its cluster, keeping its data aside. `--force` asks nobody.",
    )
    script("forget", [], "Take a machine that's gone for good out of the cluster, by its name.")
    script("report", ["etcd"], "Keep what others see of this machine, or print it with `--show`.")
    script(
        "before-upgrade",
        ["grep"],
        "Take this member's turn to restart, or say why it waits. A switch runs it.",
    )
    script("after-upgrade", [], "Give up this member's turn once its etcd is well again.")
    script("status", [], "Show which cluster this machine is in, and how it and the others are.")

def render(ctx: Context) -> None:
    cfg = ctx.read("services.etcd")
    if not cfg["networks"]:
        ctx.error(
            "services.etcd.networks",
            "say what networks members reach each other on, such as `[\"10.0.0.0/24\"]`",
        )
    ctx.package("etcd")
    ctx.package("etcdctl")
    pki = STATE + "/pki/"
    flags = {
        "name": "${NODE_NAME}",
        "data-dir": "/var/lib/etcd/data",
        "listen-client-urls": "https://127.0.0.1:2379,https://${NODE_IP}:2379",
        "advertise-client-urls": "https://${NODE_IP}:2379",
        "listen-peer-urls": "https://${NODE_IP}:2380",
        "cert-file": "%d/node.crt",
        "key-file": "%d/node.key",
        "trusted-ca-file": "%d/ca.crt",
        "client-cert-auth": "true",
        "peer-cert-file": "%d/node.crt",
        "peer-key-file": "%d/node.key",
        "peer-trusted-ca-file": "%d/ca.crt",
        "peer-client-cert-auth": "true",
    }
    ctx.unit("etcd.service", {
        "Unit": {
            "Description": "etcd, as a member of a cluster",
            "Wants": "network-online.target",
            "After": "network-online.target",
            "ConditionPathExists": STATE + "/assignment.json",
            "StartLimitIntervalSec": 0,
        },
        "Service": {
            # It's only ready once enough members are, which the boot doesn't wait for.
            "Type": "exec",
            "Restart": "always",
            "RestartSec": 2,
            "EnvironmentFile": STATE + "/etcd.env",
            "StateDirectory": "etcd",
            "StateDirectoryMode": "0700",
            "LoadCredential": [f + ":" + pki + f for f in ["node.crt", "node.key", "ca.crt"]],
            "ExecStart": " ".join([BIN + "etcd"] + ["--%s=%s" % flag for flag in flags.items()]),
            "DynamicUser": True,
            "ProtectSystem": "strict",
            "ProtectHome": True,
            "PrivateDevices": True,
            "PrivateTmp": True,
            "NoNewPrivileges": True,
            "RestrictAddressFamilies": ["AF_INET", "AF_INET6", "AF_UNIX"],
            "CapabilityBoundingSet": "",
            # Members wait on each other's disks.
            "Nice": -10,
        },
        "Install": {"WantedBy": "multi-user.target"},
    })
    ctx.unit("etcd-report.service", {
        "Unit": {"Description": "Say how this etcd member is"},
        "Service": {
            "Type": "oneshot",
            "ExecStart": BIN + "wrath etcd report",
            "Environment": "EVERY=%d" % REPORT_EVERY,
            "RuntimeDirectory": "wrath/status/etcd",
            "RuntimeDirectoryPreserve": True,
            "LogLevelMax": "notice",
        },
    })
    ctx.unit("etcd-report.timer", {
        "Unit": {"Description": "Say how this etcd member is, every so often"},
        "Timer": {"OnActiveSec": 5, "OnUnitActiveSec": REPORT_EVERY, "AccuracySec": 1},
        "Install": {"WantedBy": "timers.target"},
    })
    if cfg["open_firewall"]:
        ctx.set("networking.firewall.zones", {"etcd": {
            "sources": cfg["networks"],
            "tcp": ["2379-2380"],
        }})
    commands(ctx, cfg)
    # One member at a time, whatever restarts it.
    ctx.guard(["etcd.service"], before = "etcd before-upgrade", after = "etcd after-upgrade")
    ctx.unit("etcd-upgraded.service", {
        "Unit": {
            "Description": "Give up this etcd member's turn to restart, once it's well again",
            "After": "etcd.service",
            "ConditionPathExists": STATE + "/assignment.json",
        },
        "Service": {
            "ExecStart": BIN + "wrath etcd after-upgrade --boot",
            "Restart": "on-failure",
            "RestartSec": "10s",
        },
        "Install": {"WantedBy": "multi-user.target"},
    })

module(
    name = "etcd",
    options = {
        "services.etcd": types.record(
            networks = option(
                types.list(types.str),
                doc = "The prefixes members' addresses are in, such as `[\"10.0.0.0/24\"]`: " +
                      "which of a machine's addresses it uses, and who may reach it.",
            ),
            open_firewall = option(
                types.bool,
                default = True,
                doc = "Let `networks` reach etcd's ports.",
            ),
        ),
    },
    enable = False,
    render = render,
)
