# rbw, the Bitwarden client, for each user who enables it: rbw and pinentry, and
# `~/.config/rbw/config.json`. The password is asked for with pinentry-auto on a desktop, on
# rbw's terminal when it has one and in a dialog otherwise, and on the terminal elsewhere.

def render(ctx: Context) -> None:
    desktop = "session" in ctx.read("desktop")
    for user, u in ctx.read("users").items():
        rbw = u["programs"]["rbw"]
        if not rbw["enable"]:
            continue
        settings = {"pinentry": "pinentry-auto" if desktop else "pinentry-curses"}
        settings.update(rbw["settings"])
        ctx.file("~/.config/rbw/config.json", formats.json(settings), user = user, setting = True)
        ctx.package("rbw", user = user)
        ctx.package("pinentry", user = user)

module(
    name = "rbw",
    options = {},
    user_options = {
        "programs.rbw": types.record(
            enable = option(
                types.bool,
                default = False,
                doc = "Install rbw and pinentry, and write rbw's settings.",
            ),
            settings = option(
                types.freeform,
                default = {},
                doc = "rbw's settings, such as `email`, `base_url` and `lock_timeout`. " +
                      "`pinentry` defaults to `pinentry-auto` on a desktop and " +
                      "`pinentry-curses` elsewhere.",
            ),
        ),
    },
    render = render,
)
