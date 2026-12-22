# Options that list the SSH keys whose signatures the machine takes.

def check_signers(ctx: Context, option: str, keys: list[str], what: str) -> None:
    """Reports the `keys` listed in `option` that can't sign: `what` says what they're for."""
    for key in keys:
        if not (key.startswith("ssh-ed25519 ") or key.startswith("sk-ssh-ed25519@openssh.com ")):
            ctx.error(
                option,
                what + " are signed with ed25519 keys, in a file or on a hardware key: " +
                "`ssh-ed25519 AAAA...` or `sk-ssh-ed25519@openssh.com AAAA...`",
            )
