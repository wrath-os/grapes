# The SSH client's settings for each user who enables them: `~/.ssh/config`, and the agent that
# keeps their keys for the session. Keys come as secrets with a `path` in `~/.ssh`.

def value(v: typing.Any) -> str:
    if type(v) == "bool":
        return "yes" if v else "no"
    return str(v)

def host_lines(pattern: str, settings: dict[str, typing.Any]) -> list[str]:
    """A `Host` block, or a `Match` one when the pattern starts with `Match `. A list repeats its
    setting, in order, as several `IdentityFile`s."""
    out = [pattern if pattern.startswith("Match ") else "Host " + pattern]
    for key, v in sorted(settings.items()):
        for item in (v if type(v) == "list" else [v]):
            out.append("  %s %s" % (key, value(item)))
    return out

def ssh_config(includes: list[str], hosts: dict[str, typing.Any]) -> str:
    out = ["Include " + include for include in includes]

    # ssh takes the first value it finds for each setting, so `*` comes after every other host.
    for pattern, settings in sorted(hosts.items(), key = lambda item: (item[0] == "*", item[0])):
        if out:
            out.append("")
        out += host_lines(pattern, settings)
    return lines(out)

# Where each agent listens, under the user's runtime directory. Sessions and services get it as
# `SSH_AUTH_SOCK` from environment.d; an SSH login keeps the agent it forwarded.
SOCKETS = {
    "openssh": "${XDG_RUNTIME_DIR}/ssh-agent",
    "gpg": "${XDG_RUNTIME_DIR}/gnupg/S.gpg-agent.ssh",
}

def agent_unit(agent: str) -> dict[str, typing.Any]:
    """The user service that runs `agent`, from the user's first session until their last."""
    if agent == "openssh":
        service = {
            "ExecStartPre": "rm -f %t/ssh-agent",
            "ExecStart": "ssh-agent -D -a %t/ssh-agent",
        }
        about = "OpenSSH's agent"
    else:
        # gpg-agent leaves its sockets in the runtime directory, where gpgconf finds them. It asks
        # for passphrases with pinentry-auto, on the terminal or in a dialog, which it needs by its
        # whole path; systemd takes `$$` for a dollar.
        start = ("exec gpg-agent --daemon --enable-ssh-support " +
                 "--pinentry-program \"$$(command -v pinentry-auto)\"")
        service = {
            "Type": "forking",
            "ExecStart": "sh -c '%s'" % start,
            "ExecStop": "gpgconf --kill gpg-agent",
        }
        about = "GnuPG's agent, which keeps SSH keys too"
    return {
        "Unit": {"Description": about},
        "Service": service,
        "Install": {"WantedBy": ["default.target"]},
    }

def render_agent(ctx: Context, user: str, ssh: dict[str, typing.Any]) -> None:
    agent = ssh["agent"]
    socket = ssh.get("agent_socket")
    if agent != "none":
        if socket != None:
            ctx.error(
                ["users", user, "programs", "ssh", "agent_socket"],
                "`agent_socket` is for an agent another program runs; " +
                "with `agent = \"%s\"` wrath runs one, so say one or the other" % agent,
            )
        ctx.unit("ssh-agent.service", agent_unit(agent), user = user)
        if agent == "gpg":
            ctx.package("gnupg", user = user)
            ctx.package("pinentry", user = user)
        socket = SOCKETS[agent]
    if socket != None:
        # environment.d expands variables and not `~`.
        if socket.startswith("~/"):
            socket = "${HOME}" + socket[1:]
        # Before the user's own `environment`, in 60-wrath.conf, so theirs wins.
        ctx.file(
            "~/.config/environment.d/50-ssh-agent.conf",
            "SSH_AUTH_SOCK=%s\n" % socket,
            user = user,
            next_login = True,
        )

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        ssh = u["programs"]["ssh"]
        if not ssh["enable"]:
            continue
        ctx.file("~/.ssh/config", ssh_config(ssh["includes"], ssh["hosts"]), user = user)
        ctx.package("openssh", user = user)
        render_agent(ctx, user, ssh)

module(
    name = "ssh-client",
    options = {},
    user_options = {
        "programs.ssh": types.record(
            enable = option(types.bool, default = False, doc = "Write `~/.ssh/config`."),
            hosts = option(
                types.map(types.freeform),
                default = {},
                doc = "Settings for each `Host` pattern, such as `\"*\".ServerAliveInterval = " +
                      "15`, or a `Match` line. `*` comes last, since ssh takes the first value " +
                      "it finds.",
            ),
            includes = option(
                types.list(types.str),
                doc = "Files ssh reads first, such as `~/.ssh/config.d/*.conf`.",
            ),
            agent = option(
                types.one_of(["none", "openssh", "gpg"]),
                default = "none",
                doc = "The agent that keeps keys unlocked for the session, which `SSH_AUTH_SOCK` " +
                      "points at: OpenSSH's `ssh-agent`, or `gpg-agent`, which also has the " +
                      "keys on an OpenPGP card or YubiKey.",
            ),
            agent_socket = option(
                types.str,
                optional = True,
                doc = "The socket of an agent another program runs, such as a password " +
                      "manager's, for `SSH_AUTH_SOCK`.",
            ),
        ),
    },
    render = render,
    configurations = ["system", "home"],
)
