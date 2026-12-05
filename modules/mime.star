# Which program opens each kind of file and link by default, for everyone on the machine. A
# user's own choices, as programs write them to ~/.config/mimeapps.list, come first.

DEFAULTS = "/etc/xdg/mimeapps.list"

def render(ctx: Context) -> None:
    defaults = ctx.read("mime.defaults")
    if not defaults:
        return
    lines = ["[Default Applications]"]
    for kind in sorted(defaults):
        lines.append("%s=%s" % (kind, defaults[kind]))
    ctx.file(DEFAULTS, "\n".join(lines) + "\n")

module(
    name = "mime",
    options = {
        "mime.defaults": option(
            types.map(types.str),
            doc = "The program that opens each type, by its desktop entry, such as " +
                  "`{ \"text/html\" = \"firefox.desktop\", \"x-scheme-handler/https\" = " +
                  "\"firefox.desktop\" }`.",
        ),
    },
    render = render,
    configurations = ["system"],
)
