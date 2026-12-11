# Smart cards and security keys, such as a YubiKey for GnuPG or SSH: pcscd, started by its socket
# when a program first asks, with the driver for USB readers. As pcscd's own polkit rules say, the
# user at the machine may use the cards; `users` may from anywhere.

RULES = "/etc/polkit-1/rules.d/50-pcscd.rules"

def render(ctx: Context) -> None:
    ctx.service_package("pcsc-lite")
    # The reader driver, and its udev rules, which hand readers to pcscd.
    ctx.service_package("ccid")
    ctx.enable("pcscd.socket")
    users = ctx.read("services.pcscd.users")
    if users:
        ctx.file(RULES, lines([
            "polkit.addRule(function (action, subject) {",
            "  if (action.id.indexOf(\"org.debian.pcsc-lite.\") == 0 &&",
            "      %s.indexOf(subject.user) >= 0) {" % json.encode(users),
            "    return polkit.Result.YES;",
            "  }",
            "});",
        ]))

module(
    name = "pcscd",
    options = {
        "services.pcscd": types.record(
            users = option(
                types.set(types.str),
                doc = "Users who may use cards from outside a session at the machine too, such " +
                      "as over SSH or from a service of theirs like a GnuPG agent systemd starts.",
            ),
        ),
    },
    enable = False,
    render = render,
)
