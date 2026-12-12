# Projects with a `configure` script and a Makefile, as GNU projects ship them.

def exports(options: dict[str, typing.Any]) -> list[str]:
    """The build's variables and compiler flags, each in double quotes so variables in them still
    expand, added to the `-O2` it would have."""
    lines = [
        "export %s=%s" % (name, shell.quoted(value))
        for name, value in options["env"].items()
    ]
    for name, key in [("CFLAGS", "cflags"), ("CXXFLAGS", "cxxflags")]:
        if options[key]:
            if name in options["env"]:
                fail("`%s` and `env.%s` both set %s; say it once" % (key, name, name))
            flags = " ".join(["-O2"] + options[key])
            lines.append("export %s=%s" % (name, shell.quoted(flags)))
    return lines

def ended(text: str) -> str:
    """`text`, ending its last line, so what follows starts on a line of its own."""
    return text if text == "" or text.endswith("\n") else text + "\n"

# `configure` only warns of an option it doesn't have, so a package could be built another way than
# its recipe says. This shows the warning and stops there.
IGNORED = "if grep -s 'WARNING: unrecognized options' config.log; then exit 1; fi"

def build(recipe: Recipe, options: dict[str, typing.Any]) -> dict[str, typing.Any]:
    lines = exports(options) + [
        " ".join(["%s/configure --prefix=$PREFIX" % options["source"]] + options["args"]),
        IGNORED,
        "make -j$NPROC",
        "make install DESTDIR=$DEST",
    ]
    return {
        "script": ended(options["prepare"]) + "".join([line + "\n" for line in lines]) +
                  options["install"],
    }

style(
    name = "autotools",
    files = ["configure"],
    options = {
        "args": option(
            types.list(types.str),
            doc = "Arguments for `configure`, such as `--disable-nls`.",
        ),
        "source": option(types.str, default = ".", doc = "The directory with `configure`."),
        "env": option(types.map(types.str), doc = "Variables the build has."),
        "cflags": option(
            types.list(types.str),
            default = [],
            doc = "Flags for the C compiler, such as `-std=gnu17` for old C, quoted for the shell.",
        ),
        "cxxflags": option(
            types.list(types.str),
            default = [],
            doc = "Flags for the C++ compiler, quoted for the shell.",
        ),
        "prepare": option(types.str, default = "", doc = "Shell lines run before configuring."),
        "install": option(
            types.str,
            default = "",
            doc = "Shell lines run after the install, for what it leaves out.",
        ),
    },
    build = build,
)
