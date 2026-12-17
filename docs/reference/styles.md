<!-- Made by `wrath dev docs` from the code. Don't edit it by hand. -->

# Build styles

A recipe picks a style with a table named after it, such as `[package.cargo]`, which holds its options. Without one, the files at the top of the source pick it.

## autotools

Projects with a `configure` script and a Makefile, as GNU projects ship them.

Picked by `configure`.

- `args`: a list of items that are each a string, default []. Arguments for `configure`, such as `--disable-nls`.
- `cflags`: a list of items that are each a string, default []. Flags for the C compiler, such as `-std=gnu17` for old C, quoted for the shell.
- `cxxflags`: a list of items that are each a string, default []. Flags for the C++ compiler, quoted for the shell.
- `env`: a table whose values are each a string, default {}. Variables the build has.
- `install`: a string, default "". Shell lines run after the install, for what it leaves out.
- `prepare`: a string, default "". Shell lines run before configuring.
- `source`: a string, default ".". The directory with `configure`.

## cargo

Programs in Rust, built by Cargo with every crate its Cargo.lock names: each crate from the registry fetched and checked against the lock's hash, and each repository the lock takes crates from at the commit it pins. Nothing is resolved: a project without a lock can't use this style.

Picked by `Cargo.lock`, `Cargo.toml`.

- `default_features`: a boolean, default true. Whether the default features are on.
- `env`: a table whose values are each a string, default {}. Variables the build has, such as `LIBCLANG_PATH` for bindgen.
- `features`: a list of items that are each a string, default []. Cargo features to build with.
- `install`: a string, default "". Shell lines run after the programs are installed, for files beyond them.
- `lock`: a string, default "Cargo.lock". The lock, in the source, or one of the recipe's own `files`, such as `locks/zram-generator.Cargo.lock`, for a project that ships none.
- `packages`: a list of items that are each a string, default []. The workspace's packages to build, as `cargo build -p`. All of them when empty.
- `programs`: a list of items that are each a string, optional. The programs from `target/release` it installs, by default the one named like the recipe. An empty list installs none, for an `install` that does.
- `vendor_only`: a boolean, default false. Only fetch and vendor the lock's crates, for a project another build tool builds, such as Meson calling Cargo; `install` builds it.

## cmake

Projects built with CMake and Ninja, configured with the `-D` options a recipe gives.

Picked by `CMakeLists.txt`.

- `args`: a list of items that are each a string, default []. Arguments for `cmake`, such as `-DBUILD_TESTING=OFF`.
- `cflags`: a list of items that are each a string, default []. Flags for the C compiler, such as `-std=gnu17` for old C, quoted for the shell.
- `cxxflags`: a list of items that are each a string, default []. Flags for the C++ compiler, quoted for the shell.
- `env`: a table whose values are each a string, default {}. Variables the build has.
- `install`: a string, default "". Shell lines run after the install, for what it leaves out.
- `prepare`: a string, default "". Shell lines run before configuring.
- `source`: a string, default ".". The directory with `CMakeLists.txt`.

## go

Programs in Go, built from the modules their go.sum names, each fetched from the module proxy into a proxy of files the build points GOPROXY at. Go checks each against the go.sum itself.

Picked by `go.sum`, `go.mod`.

- `before`: a string, default "". Shell lines run at the top of the source before the build, such as putting assets where the program embeds them.
- `dir`: a string, default ".". The module's directory in the source, for a repository with several, such as `server`. Its go.sum names what's fetched, and the build runs there.
- `env`: a table whose values are each a string, default {}. Variables the build has.
- `install`: a string, default "". Shell lines run after the programs are built, for files beyond them.
- `ldflags`: a string, default "". Flags for the linker, such as `-X main.Version=v1.2.1`.
- `packages`: a list of items that are each a string, default ["."]. The packages to build, such as `./cmd/age`, each a program in `bin`.
- `tags`: a list of items that are each a string, default []. Build tags, such as `no_btrfs`.

## meson

Projects built with Meson and Ninja, configured with the `-D` options a recipe gives, which are checked against those the project declares before anything builds.

Picked by `meson.build`.

- `args`: a list of items that are each a string, default []. Arguments for `meson setup`, such as `-D docs=disabled`.
- `cflags`: a list of items that are each a string, default []. Flags for the C compiler, such as `-std=gnu17` for old C, quoted for the shell.
- `cxxflags`: a list of items that are each a string, default []. Flags for the C++ compiler, quoted for the shell.
- `env`: a table whose values are each a string, default {}. Variables the build has.
- `install`: a string, default "". Shell lines run after the install, for what it leaves out.
- `keep`: a list of items that are each a string, default []. The directories of the install that stay, such as `share/gir-1.0`, for a package that builds part of another again; empty keeps everything.
- `prepare`: a string, default "". Shell lines run before the setup.
- `source`: a string, default ".". The directory with `meson.build`.

## npm

Programs in JavaScript, with every package their lock names, each tarball from the registry checked against the lock's integrity.

With a package-lock.json, each is unpacked where the lock says it's installed, so npm resolves nothing and fetches nothing; npm then only links programs and runs install scripts, offline.

A pnpm-lock.yaml doesn't say where packages go, as pnpm lays them out itself. The tarballs are served to it from inside the build, at the registry's paths, and pnpm installs from the lock.

Picked by `package-lock.json`, `pnpm-lock.yaml`, `package.json`.

- `assets`: a string, default "". A directory the build makes, such as `static`, installed in `share/<id>` in place of a program, for a web interface another package serves or embeds.
- `build`: a string, default "". Shell lines that build the program once its packages are in place; by default, its `build` and then the scripts npm runs before publishing.
- `dir`: a string, default ".". The project's directory in the source, such as `web/ui`, where its lock is and the build runs.
- `install`: a string, default "". Shell lines run after the program is installed, for files beyond it.
- `keep_dev`: a boolean, default false. Keep the packages only the build needs, which are removed after it otherwise; a workspace member is always installed without them.
- `package`: a string, default ".". The member of a pnpm workspace that is the program, such as `server`; the whole workspace is built, and that member installed with what it needs.

## prebuilt

Programs as their projects build them for other distributions, such as browsers, which take an hour or more and their own toolchains to compile. The build is copied whole into a directory of its own and its programs pointed at our loader and libraries.

Each program gets our loader, and its own directory and the recipe's dependencies' libraries as an old-style run path (DT_RPATH), which the loader also uses for the libraries the program loads, and those load, when they have no run path of their own. A dependency's directory stays only when it holds a library the build needs or names, or one those need, so the build tools every recipe has don't come along to the machine. Libraries are left as built unless a recipe names them for the programs' run path: Mozilla's pack their relocations with code of their own that breaks when a tool moves their sections.

Never picked by the files, so a recipe names it.

- `deb`: a string, default "". A Debian package among the sources, by the name it's put under, whose files are unpacked in its place first.
- `dir`: a string, default "". The directory under `lib` the build goes in; the recipe's id when empty.
- `env`: a table whose values are each a string, default {}. Variables each command starts its program with, which makes the commands small scripts instead of links.
- `from`: a string, default "". The directory of the source the build is in, such as `usr/lib/slack` in a Debian package; the whole source when empty.
- `install`: a string, default "". Shell lines run after, with `$app` the build's directory: desktop files, icons and policies.
- `libraries`: a list of items that are each a string, default []. Libraries in the build with a run path of their own, such as `["libcef.so"]`, which get the programs' instead: with their own, the loader looks for what they need only there.
- `programs`: a table whose values are each a string, default {}. Commands to put in `bin`, each the path of its program in the build, such as `{ zen = "zen" }`.
- `remove`: a list of items that are each a string, default []. Paths in the build to leave out, such as its own updater.

## python

Programs in Python, with what their uv.lock names: each wheel from the index fetched and checked against the lock's hash, then installed by uv from those files alone, offline. uv reads the lock and the markers in it; the style only says which files to fetch.

A dependency without a wheel for the target is built from its sources. A lock doesn't say what builds those, so they're built with the backends projects name most, from a package pinned by a lock of its own, as is the project. Each of its `[project.scripts]` gets a launcher.

Picked by `uv.lock`, `pyproject.toml`.

- `extras`: a list of items that are each a string, default []. The project's optional groups of dependencies to install, such as `default`.
- `install`: a string, default "". Shell lines run after the program is installed, for files beyond it.

## zig

Programs in Zig, built by `zig build` with every package the project's dependency list names, each fetched into a directory of its own under its Zig package hash, which `--system` builds from with no fetching. Zig reads no lock of its own, so a project that publishes its full list, as `build.zig.zon.json` beside `build.zig.zon`, can use this style.

Picked by `build.zig.zon.json`, `build.zig`.

- `args`: a list of items that are each a string, default []. Arguments for `zig build`, such as `-fno-sys=simdutf` for a library the system doesn't have, which the project then builds its own copy of.
- `deps`: a string, default "build.zig.zon.json". The project's list of every package it builds with, by Zig package hash.
- `env`: a table whose values are each a string, default {}. Variables the build has.
- `install`: a string, default "". Shell lines run after the install, for what it leaves out.
- `prepare`: a string, default "". Shell lines run before the build.
