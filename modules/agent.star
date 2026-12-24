# wrath's agent. People on the machine get packages through it without sudo, on a socket the
# `users` group reaches, and with starmole, another machine's wrath reaches it as the `wrath`
# service, and the starmole console shows its page as `wrath-ui`.
# systemd starts one agent for each connection, and `agent.allow` says which callers may use
# which verbs; starmole lets the callers it names on other machines reach the agent.

load("lib/signers.star", "check_signers")

STARMOLE_SOCKET = "/run/wrath-agent.sock"
BLOCK_SOCKET = "/run/wrath-agent-block.sock"
LOCAL_SOCKET = "/run/wrath-agent-local.sock"

# What a rule may allow. `push` is every verb that runs a system the caller chooses. `install`,
# on a live system, is being sent a system and installing it onto the disks. `reset` is taking a
# signed request to erase the disks through base.
GRANTS = [
    "facts", "status", "plan", "logs", "dmesg", "units", "bundle", "follow", "reboot", "push",
    "provide", "store", "install", "reset", "*",
]
PUSHING = ["have", "send", "apply", "keep", "rollback", "operation"]

def check_grants(ctx: Context, rules: list[typing.Any], remote: bool) -> None:
    for rule in rules:
        for verb in rule["verbs"]:
            if verb in PUSHING:
                ctx.error("agent.allow", ("`%s` comes with `push`, which allows every verb " +
                                          "that runs a system the caller chooses") % verb)
            elif verb not in GRANTS and not (
                verb.partition(":")[0] in ["command", "get"] and verb.partition(":")[2]
            ):
                ctx.error("agent.allow", ("there's no `%s` to allow; a rule allows %s, or " +
                                          "`command:NAME` for a command a module adds, or " +
                                          "`get:KIND` for what its services say") % (
                    verb,
                    ", ".join(["`%s`" % grant for grant in GRANTS]),
                ))
            elif remote and verb in ["push", "install", "*"] and rule["from"].startswith("tag:"):
                ctx.warn("agent.allow", ("`%s` gets `%s`, so whoever hands out that tag can " +
                                         "run any system here; name nodes, or a group from a " +
                                         "sign-in you trust") % (rule["from"], verb))
            elif remote and verb == "reset" and rule["from"].startswith("tag:"):
                ctx.warn("agent.allow", ("`%s` gets `reset`, so whoever hands out that tag can " +
                                         "pass on a signed request to erase this machine's " +
                                         "disks; name nodes, or a group from a sign-in you " +
                                         "trust") % rule["from"])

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
            # One caller hanging up isn't something wrong with the machine.
            "CollectMode": "inactive-or-failed",
        },
        "Service": {
            "ExecStart": "/run/system/bin/wrath agent --front " + opened,
            "StandardInput": "socket",
            "StandardOutput": "socket",
            "StandardError": "journal",
        } | service_extra,
    })

def in_users(caller: str, users: dict[str, typing.Any]) -> bool:
    """Whether a rule's `from` names only callers in the `users` group, or callers from another
    machine, whom the local socket never sees."""
    if caller.startswith("local-group:"):
        return caller == "local-group:users"
    if caller.startswith("local:"):
        name = caller.removeprefix("local:")
        return name == "root" or (name in users and users[name]["group"] == "users")
    return True

def render(ctx: Context) -> None:
    cfg = ctx.read("agent")
    users = ctx.read("users")
    expose = cfg["expose"]
    remote = ctx.read("services.starmole.enable") and expose == "remote"
    check_grants(ctx, cfg["allow"], remote)
    check_signers(ctx, "agent.reset_signed_by", cfg["reset_signed_by"], "reset requests")
    if expose == "off":
        if cfg["allow"]:
            ctx.warn("agent.allow", "`agent.expose` is \"off\", so no rule lets anyone in")
        return
    if not remote:
        for rule in cfg["allow"]:
            if not rule["from"].startswith("local"):
                ctx.warn("agent.allow", ("`%s` is on another machine, which reaches the agent " +
                                         "only with `expose = \"remote\"` and starmole " +
                                         "running") % rule["from"])
    rules = [{"from": rule["from"], "verbs": rule["verbs"]} for rule in cfg["allow"]]
    for command, callers in sorted(cfg["commands"].items()):
        rules.extend([{"from": caller, "verbs": ["command:" + command]} for caller in callers])
    if cfg["provide"]["people"]:
        for name, u in sorted(users.items()):
            if not u["system"]:
                rules.append({"from": "local:" + name, "verbs": ["hello", "provide", "store"]})
    ctx.file("/etc/wrath/agent.json", formats.json({
        "allow": rules,
        "provide": {"build": cfg["provide"]["build"]},
    }))
    # What people ask for waits for what the machine itself is doing.
    nice = {"Nice": 10, "CPUWeight": 20, "IOWeight": 20}
    # The socket is for those the rules let in, all in the `users` group as people are unless
    # they say otherwise. Only when one isn't does anyone else on the machine reach it, and the
    # agent turns away whoever no rule names. Root reaches it either way.
    local = {"MaxConnections": 16}
    mode = "0666"
    if all([in_users(rule["from"], users) for rule in rules]):
        local["SocketGroup"] = "users"
        mode = "0660"
    front(ctx, "wrath-agent-local", LOCAL_SOCKET, mode, "local", local, nice)
    if remote:
        # Whoever may read facts may have the TPM prove it's the one they show, with tpm2-tools.
        if any([v in ["facts", "*"] for rule in rules for v in rule["verbs"]]):
            ctx.package("tpm2-tools")
        front(ctx, "wrath-agent", STARMOLE_SOCKET, "0600", "starmole", {}, {})
        front(ctx, "wrath-agent-block", BLOCK_SOCKET, "0600", "block", {"MaxConnections": 16}, nice)
        ctx.set("services.starmole.services", {
            "wrath": {"connect": STARMOLE_SOCKET, "identity": True},
            "wrath-ui": {"connect": BLOCK_SOCKET, "identity": True},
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
                    "verbs": option(
                        types.list(types.str),
                        doc = "What they may do: read `facts`, which lets them have the TPM " +
                              "prove itself too, `status`, `plan`, `logs`, `dmesg`, `units` " +
                              "or a `bundle` of them; `follow` to catch up as upgrading would; " +
                              "`reboot`; `provide` and `store`; `push` to run any system they " +
                              "send; `command:NAME` to run a command a module adds; `get:KIND` " +
                              "to read how its services say they are, such as `get:kubernetes`; " +
                              "or `*`.",
                    ),
                })),
                doc = "Who may use the agent, and for what, besides what `provide.people` allows.",
            ),
            commands = option(
                types.map(types.set(types.str)),
                doc = "Who may run a command a module adds, by its name, besides what `allow` " +
                      "says. Every file and module that says so counts, such as " +
                      "`services.kubernetes.access` for signing in.",
            ),
            reset_signed_by = option(
                types.list(types.str),
                default = [],
                doc = "SSH keys that sign requests to reset or wipe this machine, as " +
                      "`ssh-ed25519 AAAA...` lines. Its agent and base take a request only " +
                      "signed by one of them, from a caller `allow` gives `reset`. With none " +
                      "listed, nothing erases it from the network. They're apart from the keys " +
                      "releases are signed with (`updates.signed_by`), so one that signs " +
                      "releases resets nothing unless it's here too.",
            ),
            expose = option(
                types.one_of(["remote", "local", "off"]),
                default = "remote",
                doc = "Where the agent answers: `remote` on this machine and, with starmole " +
                      "running, from other machines; `local` only on this machine; `off` " +
                      "nowhere, so nobody gets packages or a home through it either.",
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
