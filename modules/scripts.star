# A project's own commands, from `[scripts]` in `wrath.toml`: each a small `/bin/sh` script first
# on the project's `PATH`, so it runs in every shell, the editor and the agent alike.

NAME_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_."

def render(ctx: Context) -> None:
    for name in ctx.read("scripts").keys():
        plain = all([c in NAME_CHARS for c in name.elems()])
        if not plain or name.startswith(".") or name.startswith("-"):
            ctx.error(
                ["scripts", name],
                "a script's name is a command: letters, digits, `-`, `_` and `.`, " +
                "not starting with `.` or `-`",
            )

module(
    name = "scripts",
    options = {
        "scripts": option(
            types.map(types.str),
            doc = "Commands of the project's own: each runs with `/bin/sh` in the project's " +
                  "environment, its arguments in `\"$@\"`.",
        ),
    },
    render = render,
    configurations = ["project"],
)
