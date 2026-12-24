# The starmole daemon, which joins this machine to a starmole network and offers its services
# there. The key, certificates and what the daemon learns stay in /etc/starmole. With the
# network's `id` set here, config.toml comes from here too, and joining (`starmole join TOKEN`)
# finds it written and leaves it alone. Without one, config.toml is left to `starmole join` and
# editing by hand, for rules and services that change often while trying things; set
# `[network] firewall = false` there, since the system's firewall is nftables.

load("lib/boot_health.star", "boot_health", "gate_boot")
load("lib/merge.star", "merge")

JOIN = "/etc/wrath/starmole-join.sh"

# Joins with the invite install placed, or else one the kernel command line gives as
# `starmole.invite=`, as a network boot hands every installer the same one. The invite goes to
# starmole on its input, so no command line the journal shows has it.
JOIN_SCRIPT = """#!/bin/sh
set -eu
if [ -e /etc/starmole/join ]; then
    exec /run/system/bin/starmole join - < /etc/starmole/join
fi
for word in $(cat /proc/cmdline); do
    case $word in
        starmole.invite=*)
            printf '%s\\n' "${word#starmole.invite=}" | /run/system/bin/starmole join -
            exit
            ;;
    esac
done
echo "no invite in /etc/starmole/join or as starmole.invite= on the kernel command line" >&2
exit 1
"""

# What in config.toml has an option of its own, by where it is there.
OPTIONS = {
    "network.id": "network.id",
    "network.issuer": "network.issuer",
    "network.relays": "network.relays",
    "network.address_lookup": "network.address_lookup",
    "network.port": "network.port",
    "daemon.operators": "operators",
    "allow": "allow",
    "services": "services",
    "peer": "peers",
}

def render(ctx: Context) -> None:
    cfg = ctx.read("services.starmole")
    gate_boot(ctx, cfg, "starmole.service")
    ctx.package("starmole")

    net = cfg["network"]
    check_settings(ctx, cfg["settings"], "id" in net)
    check_sign_in(ctx, cfg, "id" in net)
    if "id" in net:
        ctx.file("/etc/starmole/config.toml", formats.toml(_config(ctx, cfg)))
    ctx.file("/etc/tmpfiles.d/starmole.conf", "d /etc/starmole 0700 root root -\n")
    ctx.unit("starmole.service", {
        "Unit": {
            "Description": "starmole daemon",
            "Wants": ["network-online.target"],
            "After": ["network-online.target"],
        },
        "Service": {
            "ExecStart": "/run/system/bin/starmole daemon",
            # The machine's node key, made the first time; `init` leaves one that exists.
            "ExecStartPre": "/run/system/bin/starmole init",
            "Restart": "on-failure",
            "RestartSec": 2,
            # As for sshd: stopping the daemon stops only the daemon. Sessions end when their
            # connection does; what they left running (tmux, a server) stays.
            "KillMode": "process",
        },
        "Install": {"WantedBy": "multi-user.target"},
    })
    # Joins once, while the machine has no certificate: with the invite `wrath install --join`
    # placed, at the first start of an installed machine, or on an installer with the one its
    # kernel command line gives. It tries again while the daemon starts and the network comes up,
    # for a few minutes.
    ctx.file(JOIN, JOIN_SCRIPT, 0o755)
    ctx.unit("starmole-join.service", {
        "Unit": {
            "Description": "Join the starmole network with the invite install or the boot gave",
            "ConditionPathExists": ["|/etc/starmole/join", "!/etc/starmole/cert"],
            "ConditionKernelCommandLine": "|starmole.invite",
            "Requires": ["starmole.service"],
            "After": ["starmole.service"],
            "StartLimitIntervalSec": 600,
            "StartLimitBurst": 30,
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": "/bin/sh " + JOIN,
            "ExecStartPost": "rm -f /etc/starmole/join",
            "Restart": "on-failure",
            "RestartSec": 10,
        },
        "Install": {"WantedBy": "multi-user.target"},
    })

    if cfg["open_firewall"] and "port" in net:
        ctx.set("networking.firewall.allowed_udp_ports", [net["port"]])

def check_settings(ctx: Context, settings: dict[str, typing.Any], written: bool) -> None:
    if settings and not written:
        ctx.error(
            "services.starmole.settings",
            "config.toml is kept by hand until `services.starmole.network.id` is set, " +
            "so these would go nowhere",
        )
    network = settings.get("network")
    if type(network) == "dict" and "firewall" in network:
        ctx.error(
            ["services", "starmole", "settings", "network", "firewall"],
            "the system's firewall is nftables, which starmole can't open; set " +
            "`services.starmole.network.port`, which opens it",
        )
    for place, name in OPTIONS.items():
        section, _, key = place.partition(".")
        given = settings.get(section)
        if given != None and (not key or type(given) != "dict" or key in given):
            at = place.split(".") if type(given) == "dict" else [section]
            ctx.error(
                ["services", "starmole", "settings"] + at,
                "this has an option of its own, `services.starmole.%s`" % name,
            )

def check_sign_in(ctx: Context, cfg: dict[str, typing.Any], written: bool) -> None:
    sign_in = cfg["sign_in"]
    if sign_in["addrs"] and "node" not in sign_in:
        ctx.error(
            ["services", "starmole", "sign_in", "addrs"],
            "these are the auth service's; set `services.starmole.sign_in.node` to say which it is",
        )
    if written:
        return
    given = []
    if "node" in sign_in:
        given.append(["sign_in", "node"])
    if "sign_in_service" in cfg:
        given.append(["sign_in_service"])
    for option in given:
        ctx.error(
            ["services", "starmole"] + option,
            "signing in is set in config.toml, which is kept by hand until " +
            "`services.starmole.network.id` is set",
        )

def _config(ctx: Context, cfg: dict[str, typing.Any]) -> dict[str, typing.Any]:
    net = cfg["network"]
    network = {
        "relays": net["relays"],
        "address_lookup": net["address_lookup"],
        # The system's firewall is nftables, opened in render; starmole's own rules are iptables.
        "firewall": False,
    }
    for key in ["id", "issuer", "port"]:
        if key in net:
            network[key] = net[key]
    config = {"network": network}
    allow = [_rule(rule) for rule in cfg["allow"]]
    # Whoever `agent.allow` names on another machine may reach the agent, so that one list says
    # who may do what. starmole reads the same `tag:`, `group:`, `user:`, `name:` and `node:`.
    agent = ctx.read("agent")
    if agent["expose"] == "remote":
        named = [rule["from"] for rule in agent["allow"]]
        for some in agent["commands"].values():
            named.extend(some)
        callers = {caller: True for caller in named if not caller.startswith("local")}
        if callers:
            allow.append({
                "from": sorted(callers.keys()),
                "caps": ["service:wrath", "service:wrath-ui"],
            })
    if ctx.read("services.fleet.enable"):
        viewers = ctx.read("services.fleet")["viewers"]
        if viewers:
            allow.append({"from": viewers, "caps": ["service:wrath-fleet"]})
    if allow:
        config["allow"] = allow
    if cfg["services"]:
        config["services"] = cfg["services"]
    if cfg["peers"]:
        config["peer"] = cfg["peers"]
    sign_in = cfg["sign_in"]
    if "node" in sign_in:
        config["credential"] = {
            "helper": "/run/system/bin/wrath machines sign-in --prove",
            "renew": True,
            "service": {"node": sign_in["node"], "kinds": ["wrath"], "addrs": sign_in["addrs"]},
        }
    if "sign_in_service" in cfg:
        verify = "/run/system/bin/wrath -C %s machines sign-in --verify" % cfg["sign_in_service"]
        config["exchange"] = {"ttl": "1d", "verifiers": {"wrath": verify}}
    operators = cfg.get("operators")
    if operators == None:
        operators = [user for user, u in ctx.read("users").items() if "wheel" in u["extra_groups"]]
    daemon = {}
    if operators:
        daemon["operators"] = sorted(operators)
    # The fleet service asks the other machines' agents through the daemon, and nothing else.
    if ctx.read("services.fleet.enable"):
        daemon["open"] = {"wrath-fleet": ["wrath"]}
    if daemon:
        config["daemon"] = daemon
    return merge(config, cfg["settings"])

def _rule(rule: dict[str, typing.Any]) -> dict[str, typing.Any]:
    out = {"from": rule["from"], "caps": rule["caps"]}
    if rule["as"]:
        out["as"] = rule["as"]
    return out

module(
    name = "starmole",
    options = {
        "services.starmole": types.record(
            network = types.record(
                id = option(
                    types.str,
                    optional = True,
                    doc = "What `starmole net init` printed. " +
                          "Without it, config.toml is kept by hand.",
                ),
                issuer = option(
                    types.str,
                    optional = True,
                    doc = "The node id that renews this machine's certificate.",
                ),
                relays = option(
                    types.list(types.str),
                    default = ["default"],
                    doc = "`default` for the public relays, or URLs of your own. Empty turns " +
                          "relaying off.",
                ),
                address_lookup = option(
                    types.bool,
                    default = True,
                    doc = "Publish and look up addresses. Without it, peers need `addrs`.",
                ),
                port = option(types.port, optional = True, doc = "UDP port to listen on."),
            ),
            allow = option(
                # `from` and `as` are words Starlark keeps for itself.
                types.list(types.record(**{
                    "from": option(types.list(types.str), doc = "Selectors such as `tag:admin`."),
                    "caps": option(types.list(types.str)),
                    "as": option(types.list(types.str), doc = "Local users sessions run as."),
                })),
                doc = "What members may do here.",
            ),
            services = option(
                types.map(types.record(
                    connect = option(types.str, doc = "`IP:PORT` or a Unix socket's path."),
                    identity = option(
                        types.bool,
                        default = False,
                        doc = "Start each connection with a line saying which machine calls.",
                    ),
                )),
                doc = "What this machine offers by name.",
            ),
            peers = option(
                types.list(types.record(**{
                    "name": option(types.str),
                    "node": option(types.str),
                    "caps": option(types.list(types.str)),
                    "as": option(
                        types.list(types.str),
                        optional = True,
                        doc = "Local users its sessions run as.",
                    ),
                    "addrs": option(types.list(types.str)),
                    "ipv4": option(
                        types.str,
                        optional = True,
                        doc = "Its IPv4 address on the tunnel.",
                    ),
                    "routes": option(
                        types.list(types.str),
                        optional = True,
                        doc = "Subnets behind it this machine may route to.",
                    ),
                    "forward": option(
                        types.list(types.str),
                        optional = True,
                        doc = "Local forwards through it, always on, such as " +
                              "`8250:localhost:8250`.",
                    ),
                    "socks": option(
                        types.str,
                        optional = True,
                        doc = "A SOCKS5 proxy through it, always on, at `PORT` or `ADDR:PORT`.",
                    ),
                })),
                doc = "Machines known by node id, without certificates.",
            ),
            sign_in = option(
                types.record(
                    node = option(
                        types.str,
                        optional = True,
                        doc = "The node id of the auth service to get this machine's " +
                              "certificate from by its identity, the SSH host key the fleet's " +
                              "repository has the public half of. The daemon signs in by itself " +
                              "when it has no certificate, and again before the one it got " +
                              "ends, so a machine just installed, reset with `--install` or " +
                              "off for longer than a certificate lasts joins with no invite. " +
                              "Once it has learned the network's policy, that says where the " +
                              "auth service is.",
                    ),
                    addrs = option(
                        types.list(types.str),
                        doc = "`IP:PORT` addresses to reach it at, needed without " +
                              "`network.address_lookup`.",
                    ),
                ),
                doc = "Sign in to starmole by this machine's identity.",
            ),
            sign_in_service = option(
                types.path,
                optional = True,
                doc = "Be the auth service machines sign in at by their identity, checked " +
                      "against the fleet's configuration at this path, such as `/etc/wrath`, " +
                      "with `machines.toml` and each machine's identity. Whoever holds the " +
                      "network key names this machine one with `starmole net auth add NAME " +
                      "--kinds wrath --names PATTERN --tags ROLES --max-ttl 1d`: a machine " +
                      "signing in gets its name and its role as its tag. It holds no key that " +
                      "decrypts secrets.",
            ),
            operators = option(
                types.list(types.str),
                optional = True,
                doc = "Who may use the daemon besides root. Defaults to the users in `wheel`.",
            ),
            settings = option(
                types.freeform,
                default = {},
                doc = "Anything else starmole's config.toml takes, such as " +
                      "`tun = { enable = true }` or what `expose` lets others forward to.",
            ),
            open_firewall = option(types.bool, default = True, doc = "Open `network.port`."),
            boot_health = boot_health(),
        ),
    },
    enable = False,
    render = render,
)
