# Keys remapped below every program, the console's too: keyd reads the keyboards and types through
# a virtual one, as each keyboard's file in /etc/keyd says.

def keyboard_file(ids: list[str], settings: dict[str, typing.Any]) -> str:
    out = ["[ids]"] + ids
    for section, keys in sorted(settings.items()):
        out += ["", "[%s]" % section]
        out += ["%s = %s" % (key, value) for key, value in sorted(keys.items())]
    return lines(out)

def render(ctx: Context) -> None:
    keyboards = ctx.read("services.keyd.keyboards")
    if not keyboards:
        return
    ctx.package("keyd")
    paths = []
    for name, keyboard in sorted(keyboards.items()):
        path = "/etc/keyd/%s.conf" % name
        ctx.file(path, keyboard_file(keyboard["ids"], keyboard["settings"]))
        paths.append(path)
    ctx.unit("keyd.service", {
        "Unit": {"Description": "Key remapping"},
        "Service": {"ExecStart": "keyd", "ExecReload": "keyd reload", "Restart": "on-failure"},
        "Install": {"WantedBy": ["multi-user.target"]},
    })
    ctx.reload("keyd.service", on = paths)
    # Typing on the virtual keyboard counts as typing on the laptop's own, so the touchpad still
    # pauses while typing.
    ctx.file("/etc/libinput/local-overrides.quirks", lines([
        "[keyd virtual keyboard]",
        "MatchUdevType=keyboard",
        "MatchName=keyd virtual keyboard",
        "AttrKeyboardIntegration=internal",
    ]))

module(
    name = "keyd",
    options = {
        "services.keyd.keyboards": types.map(types.record(
            ids = option(
                types.list(types.str),
                default = ["*"],
                doc = "Which keyboards, as keyd names them: `*` for every one, or IDs such as " +
                      "`0001:0001` from `keyd monitor`.",
            ),
            settings = option(
                types.freeform,
                default = {},
                doc = "keyd's sections, such as " +
                      "`main.capslock = \"overload(control, esc)\"` for Escape when tapped " +
                      "and Control when held.",
            ),
        )),
    },
    render = render,
)
