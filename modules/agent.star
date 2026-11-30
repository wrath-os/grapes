# wrath's agent, which answers another machine's wrath on a socket the starmole daemon offers
# as the `wrath` service. systemd starts one agent for each connection, and `agent.allow` says
# which callers may use which verbs.

AGENT_SOCKET = "/run/wrath-agent.sock"

def render(ctx: Context) -> None:
    cfg = ctx.read("agent")
    rules = [{"from": rule["from"], "verbs": rule["verbs"]} for rule in cfg["allow"]]
    ctx.file("/etc/wrath/agent.json", formats.json({"allow": rules}))
    ctx.unit("wrath-agent.socket", {
        "Unit": {"Description": "wrath agent"},
        "Socket": {
            "ListenStream": AGENT_SOCKET,
            "Accept": True,
            "SocketMode": "0600",
        },
        "Install": {"WantedBy": "sockets.target"},
    })
    ctx.unit("wrath-agent@.service", {
        "Unit": {
            "Description": "wrath agent for a caller",
            # A switch the agent runs can change this unit; restarting it would stop that
            # switch halfway.
            "X-RestartIfChanged": "false",
        },
        "Service": {
            "ExecStart": "/run/system/bin/wrath agent --front starmole",
            "StandardInput": "socket",
            "StandardOutput": "socket",
            "StandardError": "journal",
        },
    })
    ctx.set("services.starmole.services", {
        "wrath": {"connect": AGENT_SOCKET, "identity": True},
    })

module(
    name = "agent",
    options = {
        "agent": types.record(
            allow = option(
                types.list(types.record(**{
                    "from": option(
                        types.str,
                        doc = "Who: `tag:`, `group:`, `user:`, `name:` or `node:`.",
                    ),
                    "verbs": option(types.list(types.str), doc = "What they may do, or `*`."),
                })),
                doc = "Who may use the agent, and for what. Nobody may by default.",
            ),
        ),
    },
    enable = False,
    render = render,
)
