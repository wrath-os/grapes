# PAM services, rendered as /etc/pam.d files. Other modules add rules to the stacks; rules are
# placed with `before` and `after` anchors.

rule = types.record(
    name = option(types.str),
    control = option(types.str),
    module = option(types.str),
    args = option(types.list(types.str), optional = True),
)

def stack(doc: str) -> Option:
    return option(types.ordered(rule), doc = doc)

KINDS = ["account", "auth", "password", "session"]

def render(ctx: Context) -> None:
    for service, stacks in ctx.read("security.pam.services").items():
        rules = []
        for kind in KINDS:
            for r in stacks[kind]:
                line = "%s %s %s" % (kind, r["control"], r["module"])
                if "args" in r:
                    line += " " + " ".join(r["args"])
                rules.append(line)
        ctx.file("/etc/pam.d/" + service, lines(rules))

module(
    name = "pam",
    options = {
        "security.pam.services": types.map(types.record(
            account = stack("Rules for whether an account may log in now, such as `pam_unix.so`."),
            auth = stack("Rules for who someone is: a password, a fingerprint or a key."),
            password = stack("Rules for changing a password."),
            session = stack("Rules run as a session starts and ends, such as `pam_systemd.so`."),
        )),
    },
    render = render,
)
