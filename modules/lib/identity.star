# What programs that sign a user's work take from the user's identity.

def own_or_identity(
        own: dict[str, typing.Any],
        user: dict[str, typing.Any],
        key: str) -> typing.Any:
    """`key` as a program's own settings give it, else as the user's identity does, or `None`."""
    if key in own:
        return own[key]
    return user["identity"].get(key)

def identity_in_repositories(user: dict[str, typing.Any]) -> list[typing.Any]:
    """Each directory with an identity of its own, as `(directory, values)`, where `values` holds
    only what that directory sets of `name`, `email`, `signing_key` and `sign`."""
    return [
        (directory, {k: v for k, v in values.items() if v != None})
        for directory, values in sorted(user["identity"]["repositories"].items())
    ]
