# What programs that sign a user's work take from the user's identity.

def own_or_identity(
        own: dict[str, typing.Any],
        user: dict[str, typing.Any],
        key: str) -> typing.Any:
    """`key` as a program's own settings give it, else as the user's identity does, or `None`."""
    if key in own:
        return own[key]
    return user["identity"].get(key)
