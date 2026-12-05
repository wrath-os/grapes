# wrath's agent. People on the machine get packages through it without sudo, on a socket anyone
# can reach, and with starmole, another machine's wrath reaches it as the `wrath` service.
# systemd starts one agent for each connection, and `agent.allow` says which callers may use
# which verbs.

STARMOLE_SOCKET = "/run/wrath-agent.sock"
LOCAL_SOCKET = "/run/wrath-agent-local.sock"

def front(
        ctx: Context,
        name: str,
        socket: str,
        mode: str,
        opened: str,
        socket_extra: dict,
        service_extra: dict) -> None:
    ctx.unit(name + ".socket", {
        "Unit": {"Description": "wrath agent (%s)" % opened},
        "Socket": {
            "ListenStream": socket,
            "Accept": True,
            "SocketMode": mode,
        } | socket_extra,
        "Install": {"WantedBy": "sockets.target"},
    })
    ctx.unit(name + "@.service", {
        "Unit": {
            "Description": "wrath agent for a caller (%s)" % opened,
            # A switch the agent runs can change this unit; restarting it would stop that
            # switch halfway.
            "X-RestartIfChanged": "false",
        },
        "Service": {
            "ExecStart": "/run/system/bin/wrath agent --front " + opened,
            "StandardInput": "socket",
            "StandardOutput": "socket",
            "StandardError": "journal",
        } | service_extra,
    })

def render(ctx: Context) -> None:
    cfg = ctx.read("agent")
    rules = [{"from": rule["from"], "verbs": rule["verbs"]} for rule in cfg["allow"]]
    if cfg["provide"]["people"]:
        for name, u in sorted(ctx.read("users").items()):
            if not u["system"]:
                rules.append({"from": "local:" + name, "verbs": ["hello", "provide", "store"]})
    ctx.file("/etc/wrath/agent.json", formats.json({
        "allow": rules,
        "provide": {"build": cfg["provide"]["build"]},
    }))
    # What people ask for waits for what the machine itself is doing.
    nice = {"Nice": 10, "CPUWeight": 20, "IOWeight": 20}
    front(ctx, "wrath-agent-local", LOCAL_SOCKET, "0666", "local", {"MaxConnections": 16}, nice)
    if ctx.read("services.starmole.enable"):
        front(ctx, "wrath-agent", STARMOLE_SOCKET, "0600", "starmole", {}, {})
        ctx.set("services.starmole.services", {
            "wrath": {"connect": STARMOLE_SOCKET, "identity": True},
        })

module(
    name = "agent",
    options = {
        "agent": types.record(
            allow = option(
                types.list(types.record(**{
                    "from": option(
                        types.str,
                        doc = "Who: another machine by `tag:`, `group:`, `user:`, `name:` or " +
                              "`node:`, someone on this one by `local:` or `local-group:`.",
                    ),
                    "verbs": option(types.list(types.str), doc = "What they may do, or `*`."),
                })),
                doc = "Who may use the agent, and for what, besides what `provide.people` allows.",
            ),
            provide = types.record(
                people = option(
                    types.bool,
                    default = True,
                    doc = "Everyone the configuration declares, but system accounts, may get " +
                          "packages and keep a home of their own without sudo.",
                ),
                build = option(
                    types.one_of(["yes", "fetched", "system"]),
                    default = "yes",
                    doc = "What the agent may do for them: `yes` builds what no cache this " +
                          "machine trusts has, in the sandbox; `fetched` only fetches from " +
                          "those caches; `system` only fetches packages the running system's " +
                          "grapes has.",
                ),
            ),
        ),
    },
    render = render,
)
