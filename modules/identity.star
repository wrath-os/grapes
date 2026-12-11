# Who a user is to the programs that sign their work, set once: git and Jujutsu take the name,
# email and signing key from here unless their own settings say otherwise.

def render(ctx: Context) -> None:
    pass

module(
    name = "identity",
    options = {},
    user_options = {
        "identity": types.record(
            name = option(types.str, optional = True, doc = "The name commits are made under."),
            email = option(types.str, optional = True),
            signing_key = option(
                types.path,
                optional = True,
                runtime = True,
                doc = "An SSH private key, or a secret, that signs commits and tags.",
            ),
        ),
    },
    render = render,
    configurations = ["system", "home"],
)
