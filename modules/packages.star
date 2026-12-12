# Packages for everyone on the machine, or for a project's shell. A user's own packages go under
# `packages` in `users/<name>.toml`.

def render(ctx: Context) -> None:
    for package in ctx.read("packages"):
        ctx.package(package)

module(
    name = "packages",
    options = {
        "packages": option(
            types.set(types.str),
            doc = "Packages for everyone on the machine, or in the project's shell, such as " +
                  "`ripgrep`. `wrath search` finds them.",
        ),
    },
    render = render,
    configurations = ["system", "project"],
)
