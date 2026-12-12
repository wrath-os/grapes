# The starmole daemon, which joins this machine to a starmole network and offers its services
# there. The key, certificates and what the daemon learns stay in /etc/starmole. With the
# network's `id` set here, config.toml comes from here too, and joining (`starmole join TOKEN`)
# finds it written and leaves it alone. Without one, config.toml is left to `starmole join` and
# editing by hand, for rules and services that change often while trying things; set
# `[network] firewall = false` there, since the system's firewall is nftables.

load("lib/boot_health.star", "boot_health", "gate_boot")

def render(ctx: Context) -> None:
    cfg = ctx.read("services.starmole")
    gate_boot(ctx, cfg, "starmole.service")
    ctx.package("starmole")

    net = cfg["network"]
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

    if cfg["open_firewall"] and "port" in net:
        ctx.set("networking.firewall.allowed_udp_ports", [net["port"]])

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
        callers = {r["from"]: True for r in agent["allow"] if not r["from"].startswith("local")}
        if callers:
            allow.append({
                "from": sorted(callers.keys()),
                "caps": ["service:wrath", "service:wrath-ui"],
            })
    if allow:
        config["allow"] = allow
    if cfg["services"]:
        config["services"] = cfg["services"]
    if cfg["peers"]:
        config["peer"] = cfg["peers"]
    operators = cfg.get("operators")
    if operators == None:
        operators = [user for user, u in ctx.read("users").items() if "wheel" in u["extra_groups"]]
    if operators:
        config["daemon"] = {"operators": sorted(operators)}
    return config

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
                types.list(types.record(
                    name = option(types.str),
                    node = option(types.str),
                    caps = option(types.list(types.str)),
                    addrs = option(types.list(types.str)),
                )),
                doc = "Machines known by node id, without certificates.",
            ),
            operators = option(
                types.list(types.str),
                optional = True,
                doc = "Who may use the daemon besides root. Defaults to the users in `wheel`.",
            ),
            open_firewall = option(types.bool, default = True, doc = "Open `network.port`."),
            boot_health = boot_health(),
        ),
    },
    enable = False,
    render = render,
)
