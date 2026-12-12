# The SSH client's settings for each user who enables them: `~/.ssh/config`. Keys come as
# secrets with a `path` in `~/.ssh`.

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

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        ssh = u["programs"]["ssh"]
        if not ssh["enable"]:
            continue
        ctx.file("~/.ssh/config", ssh_config(ssh["includes"], ssh["hosts"]), user = user)
        ctx.package("openssh", user = user)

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
        ),
    },
    render = render,
    configurations = ["system", "home"],
)
