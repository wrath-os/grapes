# Programs in Python, with what their uv.lock names: each wheel from the index fetched and checked
# against the lock's hash, then installed by uv from those files alone, offline. uv reads the lock
# and the markers in it; the style only says which files to fetch.
#
# A dependency without a wheel for the target is built from its sources. A lock doesn't say what
# builds those, so they're built with the backends projects name most, from a package pinned by a
# lock of its own, as is the project. Each of its `[project.scripts]` gets a launcher.

# The python3 recipe's version, as wheel tags spell it.
PYTHON = "313"

# The package with setuptools, hatchling and the other build backends.
BACKENDS = "python-build-backends"

def fits(wheel: str, arch: str) -> bool:
    """Whether a wheel's tags let it install for this python on Linux and `arch`."""
    tags = wheel.removesuffix(".whl").split("-")
    pythons, abi, platforms = tags[-3].split("."), tags[-2], tags[-1].split(".")
    platform = any([
        p == "any" or p.endswith("_" + arch) and (p.startswith("manylinux") or p == "linux_" + arch)
        for p in platforms
    ])
    if abi == "none":
        python = "py3" in pythons or "cp" + PYTHON in pythons
    elif abi == "abi3":
        python = any([p.startswith("cp3") and int(p[3:]) <= int(PYTHON[1:]) for p in pythons])
    else:
        python = abi == "cp" + PYTHON
    return platform and python

def wants(deps: list[dict[str, typing.Any]]) -> list[typing.Any]:
    """Each dependency's name with the extras it asks for."""
    return [(dep["name"], dep.get("extra", [])) for dep in deps]

def closure(lock: dict[str, typing.Any], extras: list[str]) -> list[dict[str, typing.Any]]:
    """The packages the project needs with `extras`, every version the lock has of each, whatever
    the markers say: uv picks among them as it installs."""
    by_name = {}
    root = None
    for package in lock["package"]:
        by_name.setdefault(package["name"], []).append(package)
        if "editable" in package["source"] or "virtual" in package["source"]:
            root = package
    if root == None:
        fail("uv.lock has no package for the project itself")
    wanted = wants(root.get("dependencies", []))
    groups = root.get("optional-dependencies", {})
    for extra in extras:
        if extra not in groups:
            fail("the project has no extra `%s`; it has %s" % (extra, sorted(groups.keys())))
        wanted += wants(groups[extra])
    queued = {}
    found = []

    # Starlark has no while loop. Each dependency with its extras is queued once, so there are
    # at most as many steps as the lock has dependencies, root's and extras' included.
    edges = len(wanted)
    for package in lock["package"]:
        edges += len(package.get("dependencies", []))
        for deps in package.get("optional-dependencies", {}).values():
            edges += len(deps)
    for _ in range(edges + 1):
        if not wanted:
            break
        name, extra = wanted.pop()
        for package in by_name.get(name, []):
            key = (package["name"], package["version"])
            deps = []
            if key not in queued:
                queued[key] = True
                found.append(package)
                deps = package.get("dependencies", [])
            for group in extra:
                if key + (group,) not in queued:
                    queued[key + (group,)] = True
                    deps = deps + package.get("optional-dependencies", {}).get(group, [])
            wanted += wants(deps)
    if wanted:
        fail("uv.lock's dependencies didn't settle within %d steps" % edges)
    return found

def basename(url: str) -> str:
    return url.split("/")[-1]

def virtual(lock: dict[str, typing.Any]) -> bool:
    """Whether the project is only a set of dependencies, with no modules of its own."""
    return any(["virtual" in package["source"] for package in lock["package"]])

def build(recipe: Recipe, options: dict[str, typing.Any]) -> dict[str, typing.Any]:
    lock = decode.toml(recipe.read("uv.lock"))
    project = decode.toml(recipe.read("pyproject.toml"))["project"]
    sources, missing, built = [], [], []
    for package in closure(lock, options["extras"]):
        files = [w for w in package.get("wheels", []) if fits(basename(w["url"]), recipe.arch)]
        if not files and "sdist" in package:
            files = [package["sdist"]]
            built.append(package["name"])
        if not files:
            missing.append("%s %s" % (package["name"], package["version"]))
        for file in files:
            sources.append({
                "url": file["url"],
                "into": "wheels/" + basename(file["url"]),
                "sha256": file["hash"].removeprefix("sha256:"),
                "file": True,
            })
    if missing:
        fail("neither a wheel for this python on Linux and %s nor sources: %s" % (
            recipe.arch,
            ", ".join(missing),
        ))

    site = "$DEST$PREFIX/lib/%s/site" % recipe.id
    extras = "".join([" --extra " + extra for extra in options["extras"]])
    lines = [
        "# uv works from the lock and the fetched files, with nothing else to reach.",
        "export UV_CACHE_DIR=/build/uv-cache UV_NO_CONFIG=1 UV_PYTHON_DOWNLOADS=never",
    ]
    deps = ["python3", "uv"]
    isolation = ""
    project_built = not virtual(lock)
    if built or project_built:
        if built:
            lines.append("# Built from sources: %s." % ", ".join(sorted(built)))
        lines += [
            "export PYTHONPATH=/usr/lib/%s/site" % BACKENDS,
            # A version from git, which a release's archive doesn't have, is the recipe's.
            "export SETUPTOOLS_SCM_PRETEND_VERSION=%s" % recipe.version,
        ]
        deps.append(BACKENDS)
        isolation = " --no-build-isolation"
    install = (
        "uv pip install --offline --no-index --find-links wheels%s " +
        "--python $(command -v python3) --target %s"
    ) % (isolation, site)
    lines += [
        # Only what the project needs is fetched: no group of dependencies, `dev` or any other.
        "uv export --frozen --offline --no-default-groups --no-emit-project%s " % extras +
        "-o /build/requirements.txt",
        install + " --require-hashes -r /build/requirements.txt",
    ]
    if project_built:
        lines.append(install + " --no-deps .")
    lines += [
        "# uv's note of when it unpacked each package, which no program reads.",
        "find %s -name uv_cache.json -delete" % site,
        "sed -i /uv_cache.json/d %s/*.dist-info/RECORD" % site,
    ]
    lines.append("mkdir -p $DEST$PREFIX/bin")
    for name, entry in sorted(project.get("scripts", {}).items()):
        module, function = entry.split(":")
        launcher = "$DEST$PREFIX/bin/" + name
        lines += [
            "cat > %s <<'LAUNCHER'" % launcher,
            "#!/usr/bin/env python3",
            "import sys",
            "sys.path.insert(0, '$PREFIX/lib/%s/site')" % recipe.id,
            "from %s import %s" % (module, function.split(".")[0]),
            "sys.exit(%s())" % function,
            "LAUNCHER",
            # The heredoc is quoted, so the prefix is filled in after.
            "sed -i \"s|\\$PREFIX|$PREFIX|g\" %s" % launcher,
            "chmod +x " + launcher,
        ]
    return {
        "script": "\n".join(lines) + "\n" + options["install"],
        "deps": deps,
        "sources": sources,
    }

style(
    name = "python",
    locks = ["uv.lock"],
    files = ["pyproject.toml"],
    options = {
        "extras": option(
            types.list(types.str),
            doc = "The project's optional groups of dependencies to install, such as `default`.",
        ),
        "install": option(
            types.str,
            default = "",
            doc = "Shell lines run after the program is installed, for files beyond it.",
        ),
    },
    build = build,
)
