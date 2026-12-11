# Jujutsu for each user who enables it: `~/.config/jj/config.toml`, with commits signed by an
# SSH key such as a secret.

load("lib/merge.star", "merge")
load("lib/identity.star", "own_or_identity")

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        jj = u["programs"]["jujutsu"]
        if not jj["enable"]:
            continue
        settings = {}
        for key in ["name", "email"]:
            chosen = own_or_identity(jj, u, key)
            if chosen != None:
                settings = merge(settings, {"user": {key: chosen}})
        signing_key = own_or_identity(jj, u, "signing_key")
        if signing_key != None:
            settings = merge(settings, {
                "signing": {"behavior": "own", "backend": "ssh", "key": signing_key},
            })
        settings = merge(settings, jj["settings"])
        ctx.file("~/.config/jj/config.toml", formats.toml(settings), user = user)
        ctx.package("jujutsu", user = user)

module(
    name = "jujutsu",
    options = {},
    user_options = {
        "programs.jujutsu": types.record(
            enable = option(types.bool, default = False),
            name = option(types.str, optional = True, doc = "Instead of `identity.name`."),
            email = option(types.str, optional = True, doc = "Instead of `identity.email`."),
            signing_key = option(
                types.path,
                optional = True,
                runtime = True,
                doc = "Instead of `identity.signing_key`.",
            ),
            settings = option(
                types.freeform,
                default = {},
                doc = "Anything else in jj's config, such as `ui.editor`.",
            ),
        ),
    },
    render = render,
    configurations = ["system", "home"],
)
