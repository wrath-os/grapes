# Programs in JavaScript, with every package their package-lock.json names: each tarball from the
# registry checked against the lock's integrity and unpacked where the lock says it's installed,
# so npm resolves nothing and fetches nothing. npm then only links programs and runs install
# scripts, offline.

# npm's names for the architectures recipes name.
arch_names = {"x86_64": "x64", "aarch64": "arm64"}

SETUP = """# npm stays offline and quiet, with its cache and settings inside the build.
export HOME=/build/home npm_config_cache=/build/npm-cache npm_config_offline=true
export npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
"""

def fits(entry: dict[str, typing.Any], key: str, value: str) -> bool:
    """Whether an entry's `os` or `cpu` list lets it install where `value` is the target's."""
    allowed = entry.get(key, [])
    if not allowed:
        return True
    if "!" + value in allowed:
        return False
    return value in allowed or all([name.startswith("!") for name in allowed])

def programs(manifest: dict[str, typing.Any]) -> dict[str, str]:
    """The commands package.json's `bin` names, each with its script."""
    bin = manifest.get("bin", {})
    if type(bin) == "string":
        return {manifest["name"].split("/")[-1]: bin}
    return bin

def publishing(manifest: dict[str, typing.Any]) -> str:
    """What npm runs before publishing, which builds what a package's users get; or its `build`
    when it has none of those."""
    scripts = manifest.get("scripts", {})
    steps = [name for name in ["prepare", "prepack", "prepublishOnly"] if name in scripts]
    if not steps and "build" in scripts:
        steps = ["build"]
    return "\n".join(["npm run " + name for name in steps])

def build(recipe: Recipe, options: dict[str, typing.Any]) -> dict[str, typing.Any]:
    lock = decode.json(recipe.read("package-lock.json"))
    manifest = decode.json(recipe.read("package.json"))
    if lock.get("lockfileVersion", 1) < 2:
        fail("package-lock.json version 1 doesn't say where each package goes; npm 7 writes 2")
    cpu = arch_names.get(recipe.arch, recipe.arch)
    sources, links, dev = [], [], []
    for path, entry in sorted(lock["packages"].items()):
        if path == "" or not path.startswith("node_modules/") and not entry.get("link"):
            continue
        if not fits(entry, "os", recipe.os) or not fits(entry, "cpu", cpu):
            continue
        if entry.get("dev"):
            dev.append(path)
        if entry.get("link"):
            links.append((path, entry["resolved"]))
        elif "resolved" in entry:
            # Bundled packages come inside the tarball of the one bundling them.
            sources.append({
                "url": entry["resolved"],
                "into": path,
                "integrity": entry.get("integrity"),
            })

    lines = [SETUP]
    for path, target in links:
        lines.append("mkdir -p $(dirname %s) && ln -s $PWD/%s %s" % (path, target, path))
    lines.append("npm rebuild --foreground-scripts")
    lines.append(options["build"] or publishing(manifest))
    if dev and not options["keep_dev"]:
        lines.append("# What only the build needed.")
        lines.append("rm -rf " + " ".join(dev))
    app = "$DEST$PREFIX/lib/" + recipe.id
    lines += ["mkdir -p %s $DEST$PREFIX/bin" % app, "cp -r . %s/" % app]
    for name, script in sorted(programs(manifest).items()):
        script = script.removeprefix("./")
        lines.append("chmod +x %s/%s" % (app, script))
        lines.append("ln -s ../lib/%s/%s $DEST$PREFIX/bin/%s" % (recipe.id, script, name))
    return {
        "script": "\n".join(lines) + "\n" + options["install"],
        "deps": ["node"],
        "sources": sources,
    }

style(
    name = "npm",
    locks = ["package-lock.json"],
    files = ["package.json"],
    options = {
        "build": option(
            types.str,
            default = "",
            doc = "Shell lines that build the program once its packages are in place; by " +
                  "default, the scripts npm runs before publishing, or else `build`.",
        ),
        "keep_dev": option(
            types.bool,
            default = False,
            doc = "Keep the packages only the build needs, which are removed after it otherwise.",
        ),
        "install": option(
            types.str,
            default = "",
            doc = "Shell lines run after the program is installed, for files beyond it.",
        ),
    },
    build = build,
)
