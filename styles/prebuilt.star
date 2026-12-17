# Programs as their projects build them for other distributions, such as browsers, which take an
# hour or more and their own toolchains to compile. The build is copied whole into a directory of
# its own and its programs pointed at our loader and libraries.
#
# Each program gets our loader, and its own directory and the recipe's dependencies' libraries as
# an old-style run path (DT_RPATH), which the loader also uses for the libraries the program
# loads, and those load, when they have no run path of their own. A dependency's directory stays
# only when it holds a library the build needs or names, or one those need, so the build tools
# every recipe has don't come along to the machine. Libraries are left as built unless a recipe
# names them for the programs' run path: Mozilla's pack their relocations with code of their own
# that breaks when a tool moves their sections.

PATCH = """loader=$WRATH_LOADER
needed() { readelf -d "$1" 2>/dev/null | sed -n 's/.*Shared library: \\[\\(.*\\)\\]/\\1/p'; }
dirs=$(printf '%s\\n' $WRATH_LINK_FLAGS | sed -n 's/^-Wl,-rpath,//p')
wanted=$(find "$app" -type f | while read -r file; do
    [ "$(head -c 4 "$file" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
    needed "$file"
    grep -aoE 'lib[A-Za-z0-9_+.-]*\\.so(\\.[0-9]+)*' "$file" || true
done | sort -u)
while :; do
    more=$(for dir in $dirs; do for lib in $wanted; do
        if [ -e "$dir/$lib" ]; then needed "$dir/$lib"; fi
    done; done)
    next=$(printf '%s\\n' $wanted $more | sort -u)
    [ "$next" = "$wanted" ] && break
    wanted=$next
done
kept=$(for dir in $dirs; do for lib in $wanted; do
    if [ -e "$dir/$lib" ]; then echo "$dir"; break; fi
done; done | paste -sd: -)
rpath='$ORIGIN'${kept:+:$kept}
find "$app" -type f | while read -r file; do
    [ "$(head -c 4 "$file" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
    readelf -l "$file" | grep -q 'program interpreter' || continue
    chmod u+w "$file"
    patchelf --set-interpreter "$loader" --force-rpath --set-rpath "$rpath" "$file"
done
"""

# Programs built elsewhere bind every function as they start, so a library or function missing
# here is a program that won't start on the machine. The loader resolves each program as it would
# start, with only its own run path, and each library, as `ldd -r` does, with the build's
# directory and the run path the programs give the libraries they load. A Node addon, `*.node`,
# takes Node's own functions from the program that loads it, so those are left out.
CHECK = """missing=$(find "$app" -type f \\( -name '*.so' -o -name '*.so.*' -o -perm -u+x \\) |
  sort | while read -r file; do
    [ "$(head -c 4 "$file" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
    path="$app:$(dirname "$file"):$rpath"
    readelf -l "$file" | grep -q 'program interpreter' && path=
    LD_LIBRARY_PATH="$path" LD_TRACE_LOADED_OBJECTS=1 LD_WARN=yes \\
      LD_BIND_NOW=yes "$loader" "$file" 2>&1 | grep -E 'not found|undefined symbol' |
      sed "s#^#${file#$app/}: #" |
      grep -vE '\\.node: undefined symbol: (napi_|node_api_|uv_)' || true
  done)
if [ -n "$missing" ]; then
  echo "programs here would fail to start, missing:" >&2
  printf '%s\\n' "$missing" >&2
  exit 1
fi
"""

# A Debian package is an ar archive around a tarball of its files, which are unpacked in its place.
DEB = """deb=%s
member=$(ar t "$deb" | grep "^data.tar")
ar p "$deb" "$member" > "$member"
tar -xf "$member"
rm "$deb" "$member"
"""

def build(recipe: Recipe, options: dict[str, typing.Any]) -> dict[str, typing.Any]:
    lib = options["dir"] or recipe.id
    script = DEB % shell.quoted(options["deb"]) if options["deb"] else ""
    lines = [
        "app=$DEST$PREFIX/lib/" + lib,
        "mkdir -p $app $DEST$PREFIX/bin",
        "cp -r %s/. $app/" % shell.quoted(options["from"] or "."),
    ]
    lines += ["rm -rf $app/" + path for path in options["remove"]]
    script += "".join([line + "\n" for line in lines]) + PATCH
    for path in options["libraries"]:
        file = "$app/" + shell.quoted(path)
        script += "chmod u+w %s\npatchelf --set-rpath \"$rpath\" %s\n" % (file, file)
    script += CHECK
    exports = "".join([
        "export %s=%s\n" % (name, shell.quoted(value))
        for name, value in sorted(options["env"].items())
    ])
    for name, path in sorted(options["programs"].items()):
        bin = "$DEST$PREFIX/bin/" + name
        if exports:
            script += "printf '#!/bin/sh\\n%sexec %%s \"$@\"\\n' \"$PREFIX/lib/%s/%s\" > %s\n" % (
                exports.replace("\n", "\\n"),
                lib,
                path,
                bin,
            )
            script += "chmod +x %s\n" % bin
        else:
            script += "ln -s ../lib/%s/%s %s\n" % (lib, path, bin)
    deps = ["patchelf"] + (["xz", "zstd"] if options["deb"] else [])
    return {"script": script + options["install"], "deps": deps}

style(
    name = "prebuilt",
    options = {
        "dir": option(
            types.str,
            default = "",
            doc = "The directory under `lib` the build goes in; the recipe's id when empty.",
        ),
        "programs": option(
            types.map(types.str),
            default = {},
            doc = "Commands to put in `bin`, each the path of its program in the build, such " +
                  "as `{ zen = \"zen\" }`.",
        ),
        "env": option(
            types.map(types.str),
            default = {},
            doc = "Variables each command starts its program with, which makes the commands " +
                  "small scripts instead of links.",
        ),
        "deb": option(
            types.str,
            default = "",
            doc = "A Debian package among the sources, by the name it's put under, whose " +
                  "files are unpacked in its place first.",
        ),
        "from": option(
            types.str,
            default = "",
            doc = "The directory of the source the build is in, such as `usr/lib/slack` in a " +
                  "Debian package; the whole source when empty.",
        ),
        "libraries": option(
            types.list(types.str),
            default = [],
            doc = "Libraries in the build with a run path of their own, such as " +
                  "`[\"libcef.so\"]`, which get the programs' instead: with their own, the " +
                  "loader looks for what they need only there.",
        ),
        "remove": option(
            types.list(types.str),
            default = [],
            doc = "Paths in the build to leave out, such as its own updater.",
        ),
        "install": option(
            types.str,
            default = "",
            doc = "Shell lines run after, with `$app` the build's directory: desktop files, " +
                  "icons and policies.",
        ),
    },
    build = build,
)
