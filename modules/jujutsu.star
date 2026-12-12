# Jujutsu for each user who enables it: `~/.config/jj/config.toml`, with commits signed by an
# SSH key such as a secret.

load("lib/merge.star", "merge")
load("lib/identity.star", "identity_in_repositories", "own_or_identity")

def who(values: dict[str, typing.Any]) -> dict[str, typing.Any]:
    """jj's settings for an identity's `name`, `email` and `signing_key`."""
    user = {k: values[k] for k in ["name", "email"] if k in values}
    settings = {"user": user} if user else {}
    if "signing_key" in values:
        settings["signing"] = {"behavior": "own", "backend": "ssh", "key": values["signing_key"]}
    if values.get("sign") == False:
        settings["signing"] = {"behavior": "drop"}
    return settings

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        jj = u["programs"]["jujutsu"]
        if not jj["enable"]:
            continue
        chosen ={k: own_or_identity(jj, u, k) for k in ["name", "email", "signing_key"]}
        settings = who({k: v for k, v in chosen.items() if v != None})
        # Under a directory with an identity of its own, jj takes it from a scope for there.
        scopes = [
            {"--when": {"repositories": [directory]}} | who(values)
            for directory, values in identity_in_repositories(u)
        ]
        if jj["delta"]:
            settings = merge(settings, {"ui": {"pager": "delta", "diff-formatter": ":git"}})
            ctx.package("delta", user = user)
        if jj["mergiraf"]:
            settings = merge(settings, {"ui": {"merge-editor": "mergiraf"}})
            ctx.package("mergiraf", user = user)
        settings = merge(settings, jj["settings"])
        scopes += settings.get("--scope", [])
        if scopes:
            settings["--scope"] = scopes
        ctx.file("~/.config/jj/config.toml", formats.toml(settings), user = user)
        ctx.package("jujutsu", user = user)

module(
    name = "jujutsu",
    options = {},
    user_options = {
        "programs.jujutsu": types.record(
            enable = option(
                types.bool,
                default = False,
                doc = "Install Jujutsu and write `~/.config/jj/config.toml`.",
            ),
            name = option(types.str, optional = True, doc = "Instead of `identity.name`."),
            email = option(types.str, optional = True, doc = "Instead of `identity.email`."),
            signing_key = option(
                types.path,
                optional = True,
                runtime = True,
                doc = "Instead of `identity.signing_key`.",
            ),
            delta = option(
                types.bool,
                default = False,
                doc = "Show diffs with delta. Its own options go in git's `settings.delta`.",
            ),
            mergiraf = option(
                types.bool,
                default = False,
                doc = "`jj resolve` resolves conflicts by syntax with mergiraf.",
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
