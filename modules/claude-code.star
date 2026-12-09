# Claude Code for everyone on the machine. Its commands run in the environment of the wrath project
# they run in, as a shell with wrath's hook would: a hook in its managed settings, which every
# user's own settings add to rather than replace.

# Each command Claude Code runs evaluates the project's environment first, in its own directory.
PROJECT_HOOK = {"hooks": {"SessionStart": [{"hooks": [{
    "type": "command",
    "command": "echo 'eval \"$(wrath shell --export posix)\"' >> \"$CLAUDE_ENV_FILE\"",
}]}]}}

def render(ctx: Context) -> None:
    cfg = ctx.read("programs.claude-code")
    ctx.package("claude-code")
    # A file of its own, which Claude Code adds to the managed settings, keeps the hook whatever
    # hooks `settings` has.
    if cfg["project_environments"]:
        ctx.file(
            "/etc/claude-code/managed-settings.d/50-wrath-projects.json",
            formats.json(PROJECT_HOOK),
            0o644,
        )
    if cfg["settings"]:
        ctx.file("/etc/claude-code/managed-settings.json", formats.json(cfg["settings"]), 0o644)

module(
    name = "claude-code",
    options = {
        "programs.claude-code": types.record(
            project_environments = option(
                types.bool,
                default = True,
                doc = "Run each command in the environment of the wrath project it runs in.",
            ),
            settings = option(
                types.freeform,
                default = {},
                doc = "Managed settings for everyone, which their own settings can't override, " +
                      "such as `permissions.deny`.",
            ),
        ),
    },
    render = render,
    enable = False,
)
