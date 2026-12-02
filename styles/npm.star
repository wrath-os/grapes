# Programs in JavaScript, with every package their lock names, each tarball from the registry
# checked against the lock's integrity.
#
# With a package-lock.json, each is unpacked where the lock says it's installed, so npm resolves
# nothing and fetches nothing; npm then only links programs and runs install scripts, offline.
#
# A pnpm-lock.yaml doesn't say where packages go, as pnpm lays them out itself. The tarballs are
# served to it from inside the build, at the registry's paths, and pnpm installs from the lock.

# npm's names for the architectures recipes name.
arch_names = {"x86_64": "x64", "aarch64": "arm64"}

SETUP = """# npm stays offline and quiet, with its cache and settings inside the build.
export HOME=/build/home npm_config_cache=/build/npm-cache npm_config_offline=true
export npm_config_audit=false npm_config_fund=false npm_config_update_notifier=false
"""

REGISTRY = "https://registry.npmjs.org/"

# Where the tarballs wait in the source tree, and a server for them on loopback.
SERVED = "_registry"
SERVE = """# The registry, for the tarballs the lock names and nothing else.
cat > /build/serve.js <<'SERVE'
const fs = require("fs");
require("http").createServer((request, response) => {
  const path = process.cwd() + "/%s" + decodeURIComponent(request.url.split("?")[0]);
  fs.createReadStream(path).on("error", () => {
    response.statusCode = 404;
    response.end();
  }).pipe(response);
}).listen(4873, "127.0.0.1", () => fs.writeFileSync("/build/serving", ""));
SERVE
# pnpm takes every version from the lock, so nothing needs a registry's publish times or another
# pnpm. Its settings are in the environment, so every pnpm a script runs sees them.
export pnpm_config_registry=http://127.0.0.1:4873/ pnpm_config_store_dir=/build/pnpm-store
export pnpm_config_minimum_release_age=0 pnpm_config_manage_package_manager_versions=false
node /build/serve.js &
server=$!
until [ -e /build/serving ]; do sleep 0.1; done
""" % SERVED

def fits(entry: dict[str, typing.Any], key: str, value: str) -> bool:
    """Whether an entry's `os`, `cpu` or `libc` list lets it install where `value` is the
    target's."""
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

def publishing(manifest: dict[str, typing.Any], runner: str) -> str:
    """What builds what a package's users get: its `build`, then what npm runs before publishing.
    Projects build in either, and `prepare` may only set up git hooks."""
    scripts = manifest.get("scripts", {})
    steps = ["build", "prepare", "prepack", "prepublishOnly"]
    return "\n".join(["%s run %s" % (runner, name) for name in steps if name in scripts])

def from_npm(recipe: Recipe, options: dict[str, typing.Any], manifest: dict[str, typing.Any],
             cpu: str) -> tuple[typing.Any, ...]:
    """The script up to installing, and the sources, for a package-lock.json."""
    lock = decode.json(recipe.read(under(options, "package-lock.json")))
    if lock.get("lockfileVersion", 1) < 2:
        fail("package-lock.json version 1 doesn't say where each package goes; npm 7 writes 2")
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
                "into": under(options, path),
                "integrity": entry.get("integrity"),
            })

    lines = [SETUP]
    for path, target in links:
        lines.append("mkdir -p $(dirname %s) && ln -s $PWD/%s %s" % (path, target, path))
    lines.append("npm rebuild --foreground-scripts")
    lines.append(options["build"] or publishing(manifest, "npm"))
    if dev and not options["keep_dev"]:
        lines.append("# What only the build needed.")
        lines.append("rm -rf " + " ".join(dev))
    return lines, sources

def from_pnpm(recipe: Recipe, options: dict[str, typing.Any], manifest: dict[str, typing.Any],
              cpu: str, text: str) -> tuple[typing.Any, ...]:
    """The script up to installing, and the sources, for a pnpm-lock.yaml."""
    documents = decode.yaml(text)

    # pnpm 11 puts its own pin in a document before the project's.
    lock = documents[-1] if type(documents) == "list" else documents
    if not str(lock.get("lockfileVersion", "")).startswith("9"):
        fail("pnpm-lock.yaml is version %s, and pnpm 9 and later write 9" %
             lock.get("lockfileVersion"))
    sources = []
    for key, entry in sorted(lock.get("packages", {}).items()):
        if not fits(entry, "os", recipe.os) or not fits(entry, "cpu", cpu):
            continue
        if not fits(entry, "libc", "glibc"):
            continue
        name, version = key.rsplit("@", 1)
        resolution = entry["resolution"]
        url = resolution.get("tarball", "%s%s/-/%s-%s.tgz" % (
            REGISTRY,
            name,
            name.split("/")[-1],
            version,
        ))
        if "type" in resolution or not url.startswith(REGISTRY):
            fail("%s comes from %s, and only packages from %s are served to pnpm" % (
                key,
                resolution.get("type", url),
                REGISTRY,
            ))
        sources.append({
            "url": url,
            "into": under(options, SERVED + "/" + url.removeprefix(REGISTRY)),
            "integrity": resolution.get("integrity"),
            "file": True,
        })

    lines = [SETUP + SERVE]
    scripts = manifest.get("scripts", {})
    hooks = [name for name in ["preinstall", "install", "postinstall"] if name in scripts]
    if hooks:
        lines.append("# The project's own install hooks are for its developers.")
        lines.append("npm pkg delete " + " ".join(["scripts." + name for name in hooks]))
    lines += [
        "pnpm install --frozen-lockfile",
        options["build"] or publishing(manifest, "pnpm"),
    ]
    member = options["package"]
    if member != ".":
        lines.append("# The program on its own, with what it needs to run.")
        lines.append("pnpm --filter ./%s deploy --prod /build/deployed" % member)
    elif not options["keep_dev"]:
        lines.append("# What only the build needed.")
        lines.append("pnpm prune --prod")
    lines += ["kill $server", "rm -rf " + SERVED]
    if member != ".":
        lines.append("cd /build/deployed")
    return lines, sources

def under(options: dict[str, typing.Any], path: str) -> str:
    """Where `path` of the project is in the source, which is `dir` below its top."""
    return path if options["dir"] == "." else options["dir"] + "/" + path

def copied(manifest: dict[str, typing.Any], app: str) -> str:
    """The line copying what npm would publish, as package.json's `files` lists it, with the
    installed packages; everything when it lists none, or excludes some with `!`. As npm does,
    a name may start with `/`, the `main` file and the `bin` scripts always go along, and one
    the build didn't make, such as a license copied in only when publishing, is left out."""
    files = manifest.get("files", [])
    if not files or any([name.startswith("!") for name in files]):
        return "cp -r . %s/" % app
    always = ["package.json", "node_modules"] + list(programs(manifest).values())
    if "main" in manifest:
        always.append(manifest["main"])
    names = []
    for name in always + files:
        name = name.removeprefix("./").strip("/")
        if name not in names:
            names.append(name)
    return "for name in %s; do if [ -e \"$name\" ]; then cp -r --parents \"$name\" %s/; fi; done" % (
        " ".join(names),
        app,
    )

def build(recipe: Recipe, options: dict[str, typing.Any]) -> dict[str, typing.Any]:
    manifest = decode.json(recipe.read(under(options, "package.json")))
    cpu = arch_names.get(recipe.arch, recipe.arch)
    member = options["package"]
    pnpm_lock = recipe.read(under(options, "pnpm-lock.yaml"), default = None)
    if pnpm_lock == None:
        if member != ".":
            fail("`package` names a member of a pnpm workspace, and this project locks with npm")
        lines, sources = from_npm(recipe, options, manifest, cpu)
        deps = ["node"]
    else:
        lines, sources = from_pnpm(recipe, options, manifest, cpu, pnpm_lock)
        deps = ["node", "pnpm"]
        if member != ".":
            manifest = decode.json(recipe.read(under(options, member + "/package.json")))
    if options["dir"] != ".":
        lines.insert(0, "cd " + options["dir"])
    if options["assets"]:
        share = "$DEST$PREFIX/share/" + recipe.id
        lines.append("mkdir -p %s && cp -r %s/. %s/" % (share, options["assets"], share))
    else:
        app = "$DEST$PREFIX/lib/" + recipe.id
        lines.append("mkdir -p %s $DEST$PREFIX/bin" % app)
        lines.append(copied(manifest, app))
        for name, script in sorted(programs(manifest).items()):
            script = script.removeprefix("./")
            lines.append("chmod +x %s/%s" % (app, script))
            lines.append("ln -s ../lib/%s/%s $DEST$PREFIX/bin/%s" % (recipe.id, script, name))
    return {
        "script": "\n".join(lines) + "\n" + options["install"],
        "deps": deps,
        "sources": sources,
    }

style(
    name = "npm",
    locks = ["package-lock.json", "pnpm-lock.yaml"],
    files = ["package.json"],
    options = {
        "build": option(
            types.str,
            default = "",
            doc = "Shell lines that build the program once its packages are in place; by " +
                  "default, its `build` and then the scripts npm runs before publishing.",
        ),
        "dir": option(
            types.str,
            default = ".",
            doc = "The project's directory in the source, such as `web/ui`, where its lock is " +
                  "and the build runs.",
        ),
        "assets": option(
            types.str,
            default = "",
            doc = "A directory the build makes, such as `static`, installed in `share/<id>` in " +
                  "place of a program, for a web interface another package serves or embeds.",
        ),
        "package": option(
            types.str,
            default = ".",
            doc = "The member of a pnpm workspace that is the program, such as `server`; the " +
                  "whole workspace is built, and that member installed with what it needs.",
        ),
        "keep_dev": option(
            types.bool,
            default = False,
            doc = "Keep the packages only the build needs, which are removed after it " +
                  "otherwise; a workspace member is always installed without them.",
        ),
        "install": option(
            types.str,
            default = "",
            doc = "Shell lines run after the program is installed, for files beyond it.",
        ),
    },
    build = build,
)
