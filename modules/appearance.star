# How programs on a desktop look for each user: dark or light, the icons and the cursor. GTK reads
# its settings files, and programs that ask the desktop's portal, such as browsers and libadwaita
# ones, get the same answers from dconf, loaded as the user's session starts.

def gtk_settings(look: dict[str, typing.Any]) -> str:
    settings = [
        "[Settings]",
        "gtk-icon-theme-name=" + look["icons"],
        "gtk-cursor-theme-name=" + look["cursor"],
        "gtk-cursor-theme-size=%d" % look["cursor_size"],
    ]
    if "dark" in look:
        settings.append("gtk-application-prefer-dark-theme=%d" % (1 if look["dark"] else 0))
    return lines(settings)

def interface(look: dict[str, typing.Any]) -> str:
    """The keys of `org.gnome.desktop.interface`, as `dconf load` reads them."""
    keys = [
        "[/]",
        "icon-theme='%s'" % look["icons"],
        "cursor-theme='%s'" % look["cursor"],
        "cursor-size=%d" % look["cursor_size"],
    ]
    if "dark" in look:
        keys.append("color-scheme='%s'" % ("prefer-dark" if look["dark"] else "prefer-light"))
    return lines(keys)

def render(ctx: Context) -> None:
    if not ctx.read("desktop").get("session"):
        return
    ctx.package("adwaita-icon-theme")
    ctx.service_package("dconf")
    for user, u in ctx.read("users").items():
        look = u["appearance"]
        for gtk in ["gtk-3.0", "gtk-4.0"]:
            ctx.file("~/.config/%s/settings.ini" % gtk, gtk_settings(look), user = user,
                     setting = True)
        ctx.file("~/.config/wrath/appearance.ini", interface(look), user = user, setting = True)
        ctx.unit("appearance.service", {
            "Unit": {"Description": "Dark or light, icons and cursor, for programs that ask"},
            "Service": {
                "Type": "oneshot",
                "RemainAfterExit": True,
                "StandardInput": "file:%h/.config/wrath/appearance.ini",
                "ExecStart": "dconf load /org/gnome/desktop/interface/",
            },
            "Install": {"WantedBy": ["default.target"]},
        }, user = user)

module(
    name = "appearance",
    options = {},
    user_options = {
        "appearance": types.record(
            dark = option(
                types.bool,
                optional = True,
                doc = "Dark rather than light, for programs that follow the desktop's choice.",
            ),
            icons = option(types.str, default = "Adwaita", doc = "The icon theme."),
            cursor = option(types.str, default = "Adwaita", doc = "The cursor theme."),
            cursor_size = option(
                types.range(8, 256),
                default = 24,
                doc = "The cursor's size in pixels, such as 32 on a high-resolution screen.",
            ),
        ),
    },
    render = render,
)
