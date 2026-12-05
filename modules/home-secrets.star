# Secrets for a home of its own, kept encrypted with age next to its configuration. Each home has
# a key of its own on each machine, which `wrath secret recipients` prints; its owner's wrath
# decrypts the secrets with it, into `$XDG_RUNTIME_DIR/wrath/secrets`, when the home switches and
# at each login. A system's secrets are under `secrets` in the system configuration instead.

secret = types.record(
    file = option(
        types.str,
        optional = True,
        doc = "The encrypted file, relative to the configuration. Defaults to " +
              "`secrets/<name>.age`.",
    ),
    mode = option(types.int, default = 0o400),
    path = option(
        types.str,
        optional = True,
        doc = "Another place in the home to link the decrypted file from, such as `~/.netrc`.",
    ),
)

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        secrets = u["secrets"]
        for name, s in secrets.items():
            ctx.secret(
                name,
                file = s.get("file", "secrets/%s.age" % name),
                owner = user,
                mode = s["mode"],
                path = s.get("path"),
            )
        # `wrath secret edit` encrypts with it.
        if secrets:
            ctx.package("age", user = user)

module(
    name = "home-secrets",
    options = {},
    user_options = {
        "secrets": types.map(secret),
        "secret_recipients": option(
            types.list(types.str),
            doc = "Public keys `wrath secret` encrypts to: this home's key on each machine, " +
                  "which `wrath secret recipients` prints there, and yours.",
        ),
    },
    render = render,
    configurations = ["home"],
)
