# Files declared directly in the configuration, for anything no module renders: system files
# under `files`, and files in a user's home under `files` in `users/<name>.toml`. A file is its
# `text`, a `source` file kept beside the configuration, or `settings` written in a `format`,
# so a program's configuration can be written as TOML. A system file with a secret in it, as
# `${secret.api-token}`, is filled in on the machine and readable only by its owner.

FORMATS = {
    "json": formats.json,
    "kdl": formats.kdl,
    "systemd": formats.systemd,
    "toml": formats.toml,
}

fields = {
    "text": option(
        types.str,
        optional = True,
        runtime = True,
        doc = "The file's text, as it's written.",
    ),
    "source": option(
        types.file,
        optional = True,
        doc = "The file whose text this is.",
    ),
    "format": option(
        types.one_of(sorted(FORMATS.keys())),
        optional = True,
        doc = "What to write `settings` as: `systemd` is `[Section]` and `key=value` lines.",
    ),
    "settings": option(
        types.freeform,
        optional = True,
        runtime = True,
        doc = "The file's contents as TOML, written out in `format`.",
    ),
    "mode": option(types.int, optional = True, doc = "0644, or 0400 with secrets in the text."),
    "owner": option(types.str, optional = True, doc = "Only for text with secrets; root."),
    "group": option(
        types.str,
        optional = True,
        doc = "The group that owns the file, such as one a service runs as, to let it read it.",
    ),
}

file = types.record(
    restart = option(
        types.set(types.str),
        doc = "Services that read this file, restarted when it changes.",
    ),
    **fields
)

def contents(ctx: Context, at: list[str], f: dict[str, typing.Any]) -> typing.Any:
    """What the file described by `f`, at the option path `at`, holds."""
    given = [field for field in ["text", "source", "settings"] if field in f]
    if len(given) > 1:
        ctx.error(at, "a file has one of `text`, `source` and `settings`, not %s" % " and ".join(
            ["`%s`" % field for field in given],
        ))
    if "text" in f:
        return f["text"]
    if "source" in f:
        return f["source"]
    if "settings" not in f:
        ctx.error(at, "a file needs `text`, `source`, or `settings` and a `format`")
    if "format" not in f:
        ctx.error(at + ["settings"], "`settings` need a `format` to be written in")
    return FORMATS[f["format"]](f["settings"])

def render(ctx: Context) -> None:
    for path, f in ctx.read("files").items():
        at = ["files", path]
        if not path.startswith("/"):
            ctx.error(at, "`%s` is not an absolute path" % path)
        ctx.file(
            path,
            contents(ctx, at, f),
            f.get("mode"),
            owner = f.get("owner"),
            group = f.get("group"),
        )
        for service in sorted(f["restart"]):
            ctx.restart(service, on = [path])
    for user, u in ctx.read("users").items():
        for path, f in u["files"].items():
            at = ["users", user, "files", path]
            if not path.startswith("~/"):
                ctx.error(at, "`%s` doesn't start with `~/`" % path)
            text = contents(ctx, at, f)
            # A file in a home is its owner's settings, unless it has secrets in it.
            setting = type(text) == "string"
            reload = f.get("reload")
            if reload == []:
                ctx.error(at + ["reload"], "`reload` is a command, and this one is empty")
            for over in f.get("overridden_by", []):
                if not over.startswith("~/"):
                    ctx.error(at + ["overridden_by"], "`%s` doesn't start with `~/`" % over)
            if "hint" in f and "overridden_by" not in f:
                ctx.error(at + ["hint"], "a hint goes with `overridden_by`")
            ctx.file(path, text, f.get("mode"), user = user, setting = setting, reload = reload,
                     overridden_by = f.get("overridden_by"), hint = f.get("hint"))

module(
    name = "files",
    options = {"files": types.map(file)},
    user_options = {"files": types.map(types.record(
        reload = option(
            types.list(types.str),
            optional = True,
            doc = "A command run in your session when the file changes, to tell a program "
                  + "already running to read it again, such as `[\"makoctl\", \"reload\"]`.",
        ),
        overridden_by = option(
            types.list(types.str),
            optional = True,
            doc = "Files in your home the program keeps of its own and reads over this one, " +
                  "such as what its settings window saved. A switch that changes this file " +
                  "says so when one of them is there.",
        ),
        hint = option(
            types.str,
            optional = True,
            doc = "How to see or undo what those files hold, said along with them.",
        ),
        **fields
    ))},
    render = render,
    configurations = ["system", "home"],
)
