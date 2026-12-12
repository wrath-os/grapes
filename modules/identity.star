# Who a user is to the programs that sign their work, set once: git and Jujutsu take the name,
# email and signing key from here unless their own settings say otherwise.

def render(ctx: Context) -> None:
    for user, u in ctx.read("users").items():
        for path, there in u["identity"]["repositories"].items():
            if there.get("sign") == False and there.get("signing_key") != None:
                ctx.error(
                    "users.%s.identity.repositories.\"%s\".sign" % (user, path),
                    "`sign = false` with a signing key: say one or the other",
                )

module(
    name = "identity",
    options = {},
    user_options = {
        "identity": types.record(
            name = option(types.str, optional = True, doc = "The name commits are made under."),
            email = option(types.str, optional = True, doc = "The email commits are made under."),
            signing_key = option(
                types.path,
                optional = True,
                runtime = True,
                doc = "An SSH private key, or a secret, that signs commits and tags.",
            ),
            repositories = option(
                types.map(types.record(
                    name = option(types.str, optional = True, doc = "The name used there."),
                    email = option(types.str, optional = True, doc = "The email used there."),
                    signing_key = option(
                        types.path,
                        optional = True,
                        runtime = True,
                        doc = "The key that signs there, such as a work key.",
                    ),
                    sign = option(
                        types.bool,
                        optional = True,
                        doc = "`false` to sign nothing there.",
                    ),
                )),
                default = {},
                doc = "Another identity for repositories under a directory, such as `~/work`: " +
                      "what it sets there, the rest as above. git and Jujutsu read it.",
            ),
        ),
    },
    render = render,
    configurations = ["system", "home"],
)
