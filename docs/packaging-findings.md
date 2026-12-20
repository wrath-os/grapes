# Packaging findings

What went wrong while writing and moving recipes, what each recipe did about it, and what the
tool could do so the next recipe doesn't hit it. Add to it as things come up: one entry per kind
of problem, with the recipes that showed it. When something is done about one, say so in its
status, and move it to the end once it's prevented for every recipe.

Each entry: what happened, what we did then, what would prevent it, and where it belongs: a
style (Starlark), the builder (Rust), or the recipe.

## Open

### gcc alone can't build programs outside a build

- **Seen in:** building wrath with grapes' Rust in `wrath shell`, for working on wrath on a wrath
  machine. `gcc` found no `stdio.h`, linked for `/lib64/ld-linux-x86-64.so.2`, and there was no
  `cc`, which cargo links with.
- **What happened:** builds get glibc's headers and start files from their view and the loader
  and run paths from the compiler wrapper. A person's shell has neither, and gcc's `libgcc_s.so`
  link script is in its development output.
- **What we did:** a `cc` package: `cc`, `gcc`, `c++`, `g++` and `cpp` as scripts that add
  glibc's headers, start files and loader, binutils, and run paths for libc and gcc's
  libraries, with a `libgcc_s.so` script of its own.
- **What would prevent it:** nothing more; the package is the fix. Libraries from other
  packages, through pkg-config, still need `PKG_CONFIG_PATH` and run paths in a shell.

### A static archive linked in place of the shared library

- **Seen in:** swtpm against libtpms: `relocation R_X86_64_PC32 against symbol ... can not be used
  when making a shared object; recompile with -fPIC`.
- **What happened:** libtpms installed `libtpms.a` and `libtpms.so`. The split puts the archive
  in the development output and the shared library in the library output, and the linker took
  the archive.
- **What we did:** libtpms is configured with `--disable-static`.
- **What would prevent it:** the autotools style passing `--disable-static` unless a recipe asks
  for archives, or the link view putting the library output first.

### A Python program that isn't on the index

- **Seen in:** awscli2. The AWS CLI v2 is released only as a source archive on GitHub, with no
  `uv.lock`, and its build backend imports the CLI, and so all its dependencies, to index its
  commands for completion.
- **What happened:** the python style reads the lock from the first source and installs the
  project from it, so the lock has to come from grapes; a lock whose project is the archive
  can't be the first source. The style's cleanup of `uv_cache.json` and bytecode runs before
  anything a recipe installs after it.
- **What we did:** a virtual project beside the recipe with the CLI's dependencies and its
  backend's `flit_core`, the archive as a second source, and `install` lines that build the
  CLI with uv, the lock's packages on `PYTHONPATH` and `PYTHONDONTWRITEBYTECODE=1`, then repeat
  the cleanup and write the launchers from upstream's scripts.
- **What would prevent it:** a python style option naming a directory to build as the project
  after the lock's packages are installed, with them on its path and the same cleanup after.
- **Belongs in:** the python style.
- **Status:** open.

### `runs` given a program that runs others by name

- **Seen in:** awscli2, whose help pages go through `groff`: `groff: error: couldn't exec troff`.
- **What happened:** `runs = ["groff"]` puts only `groff` on the CLI's PATH. Started by name from
  that PATH, groff looked for `troff` and `grotty` there too and found neither, though groff run
  by its full path finds them beside it.
- **What we did:** `runs = ["groff", "troff", "grotty"]`.
- **What would prevent it:** `runs` taking a package's helpers along with the program it names,
  or groff finding its helpers in its own directory however it's started.
- **Belongs in:** wrath's recipe format, or the groff recipe.
- **Status:** open.

### A library needs a private library from a subdirectory of lib

- **Seen in:** libpulse, found building pamixer: linking failed with hundreds of undefined `pa_`
  symbols. Browsers that load libpulse at run time had the same hole.
- **What happened:** `libpulse.so` needs `libpulsecommon-17.0.so`, which PulseAudio installs in
  `lib/pulseaudio`. The split puts only what's right in `lib` in the library output, so the
  private library went to the main output. What links or loads libpulse gets the library output
  alone and never finds it.
- **What we did:** libpulse's install moves `libpulsecommon` into `lib`.
- **What would prevent it:** `build --check` resolving each library in the library output from
  that output alone, as what links it sees it; "every program finds its libraries" passed here.
  Better still, the split keeping what a library's `NEEDED` entries name with it, but that
  changes the split and so rebuilds everything.
- **Status:** the check is built: "its libraries find theirs from the library output".

### patchelf damages programs that carry their code inside them

- **Seen in:** claude-code, a program Bun compiles with its JavaScript packed into an ELF section.
  After `patchelf --set-interpreter` it said it was damaged and its embedded program couldn't be
  read.
- **What happened:** patchelf moves sections to make room for the longer interpreter path, and
  the program finds its packed code by an offset that no longer holds. Bun itself has nothing
  packed, so its recipe can patch it.
- **What we did:** the program stays as downloaded, and `claude` starts it through our loader.
- **What would prevent it:** `build --check` running every program in `bin`, so a damaged one
  shows up even without a smoke test; the prebuilt style starting such programs through the
  loader when asked.
- **Belongs in:** the builder.
- **Status:** worked around in libpulse.

### gettext's rules for XML files are split from the library that reads them

- **Seen in:** zathura and pavucontrol, whose metainfo files `msgfmt` translates.
- **What happened:** `msgfmt` said "cannot locate ITS rules". The rules in
  `share/gettext-0.26/its` went to gettext's programs output, and `libgettextsrc`, in the library
  output, looks for them beside itself; its path to them is put together at run time, so the split
  didn't see the reference.
- **What we did:** each sets `GETTEXTDATADIRS` to the programs output's copy.
- **What would prevent it:** keeping `share/gettext-*` with gettext's library. That rebuilds
  everything that uses gettext.

### A package's copy of a system-wide cache

- **Seen in:** GTK 4, which runs `update-mime-database` when shared-mime-info is there, and GTK 3
  with compiled GSettings schemas.
- **What happened:** the system failed on `share/mime/XMLnamespaces` coming from two packages.
- **What we did:** GTK 4's install removes everything in `share/mime` but `packages`.
- **What would prevent it:** the system leaving out a package's copy of what an index makes, or
  the build saying which package made one, and that the system makes it.

### Unit directories from systemd's pkg-config file

- **Seen in:** Waybar, polkit, and any project that asks `systemd.pc` where units go.
- **What happened:** the answer is systemd's own store path, so the install fails, and pkgconf
  doesn't take a `PKG_CONFIG_SYSTEMD_*` override from the environment there.
- **What we did:** a `prepare` line puts `$PREFIX/lib/systemd/user` in place of the lookup.
- **What would prevent it:** systemd's `.pc` giving its directories relative to `${prefix}`, and
  builds defining `prefix` as their own when they read it.

### Zip archives

- **Seen in:** fmt, which releases a `.zip`.
- **What happened:** listing the source with tar failed.
- **What we did:** used the forge's tarball of the tag.
- **What would prevent it:** reading and unpacking zips, by their first bytes.
- **Status:** fixed: the fetcher unpacks a zip as it does a tarball, known by its first bytes.

### No desktop OpenGL library

- **Seen in:** imv 5, which links `gl`, or `opengl` on a system with libglvnd.
- **What happened:** mesa is built with EGL and GLES but without GLX, so it installs no `libGL`
  or `libOpenGL`, and imv's configure stopped.
- **What we did:** left imv out for now.
- **What would prevent it:** libglvnd, with mesa as its vendor. That rebuilds mesa and the whole
  desktop, and the EGL vendor files need a place in the system the loader reads.

### Option names drift between releases

- **Seen in:** libsecret 0.21 (`gir` became `introspection`), libical 4 (`SHARED_ONLY` removed,
  most options renamed with a `LIBICAL_` prefix).
- **What happened:** the build failed at configure, one option at a time, after a full fetch and
  setup.
- **What we did:** read the options from the source archive and renamed them in the recipe.
- **What would prevent it:** the meson style reads `meson.options` (or `meson_options.txt`) from
  the source at plan time, with `recipe.read`, and refuses a `-D name` the project doesn't declare,
  naming the ones it does. The autotools style passes `--enable-option-checking=fatal`. CMake can't
  be checked before it runs; the cmake style passes `--warn-unused-cli`, and a warning about an
  unused variable fails the build.
- **Belongs in:** the styles.
- **Status:** meson done: the style reads `meson.options` or `meson_options.txt` and refuses an
  undeclared `-D`, naming the options the project has, when the recipe is styled. Autotools and
  CMake wait for the next full rebuild, since their flags change every script.

### A configure script finds a compiler that isn't the wrapper

- **Seen in:** libqalculate, whose configure looks for a compiler for the build machine
  (`CC_FOR_BUILD`) by the full target name, `x86_64-pc-linux-gnu-gcc`.
- **What happened:** the compiler it found links programs that can't run in the sandbox, so
  configure stopped with "cannot run C compiled programs".
- **What we did:** set `CC_FOR_BUILD` and `CXX_FOR_BUILD` in the recipe's `env`.
- **What would prevent it:** the wrapper also answers to the target-named compilers
  (`x86_64-pc-linux-gnu-gcc`, `-g++`, `-cc`), so whatever name a build looks for, it gets the
  wrapper.
- **Belongs in:** the builder, in the wrapper and the toolchain.
- **Status:** fixed: the wrapper answers to the target-named compilers, and libqalculate's `env` is
  gone.

### A build tool is missing, and only configure says so

- **Seen in:** fuzzel (scdoc, for its man pages), tomlplusplus (cmake, to write CMake package
  files), libsndfile (python, which configure insists on).
- **What happened:** each failed at configure with its own message, and the fix was always one
  word in `extra_deps`.
- **What we did:** added the tool to `extra_deps`.
- **What would prevent it:** when a build fails, the builder matches the end of the log against a
  short table of known messages (`Program 'X' not found`, `no suitable Python interpreter`,
  `Dependency "X" not found`) and says "add `X` to `extra_deps`", naming the recipe that provides
  it.
- **Belongs in:** the builder.
- **Status:** done: a failed build ends with a hint naming the recipe that has the missing
  program, pkg-config module or header, or saying none built so far has it.

### Headers include what the library's .pc file doesn't name

- **Seen in:** libqalculate, whose headers include `gmp.h` and `mpfr.h`.
- **What happened:** noctalia failed to compile partway through with `gmp.h: No such file`.
- **What we did:** `propagates = ["gmp-lib", "mpfr"]` in libqalculate's recipe.
- **What would prevent it:** after a build, the builder already reads the package's `.pc` files.
  It also scans the headers it installed for `#include <...>`, and when one comes from a
  dependency the `.pc` doesn't require, it propagates that dependency or warns that it should be.
- **Belongs in:** the builder, beside what `requires.rs` does now.
- **Status:** checked: a build that installs a header including what its package doesn't bring
  along fails, naming the dependency to propagate. It warned first, and every case its log showed
  was real.

### A package of only headers is split away from its own path

- **Seen in:** stb.
- **What happened:** output splitting moved `include/` to the dev output, so `$WRATH_DEP_stb`
  pointed at an empty directory.
- **What we did:** `whole = true` in stb's recipe.
- **What would prevent it:** a package whose only content would go to its dev output stays whole,
  or builds get a `$WRATH_INC_<name>` that points where its headers went.
- **Belongs in:** the builder, in output splitting.
- **Status:** fixed: a package with only headers stays whole, and stb's `whole` is gone.

### Quoting compiler flags in TOML

- **Seen in:** bc and procps (`CC`, `CFLAGS` with spaces), libsndfile (`-std=gnu17`).
- **What happened:** `env` exports values as they are, so a value with spaces needs shell quotes
  inside the TOML string: `"'-O2 -std=gnu17'"`.
- **What we did:** quoted by hand.
- **What would prevent it:** every style takes `cflags` and `cxxflags` as lists, and quotes them
  itself.
- **Belongs in:** the styles.
- **Status:** fixed: the autotools, meson and cmake styles take `cflags` and `cxxflags` lists. Every
  style now quotes `env` values too, so a recipe never quotes them itself.

### GCC 15 compiles C23 by default

- **Seen in:** libsndfile, whose ALAC code defines its own `bool`; unzip, whose K&R
  declarations such as `struct tm *localtime();` now mean no arguments.
- **What happened:** `bool`, `true` and `false` are keywords in C23, and `()` declares no
  arguments where it used to mean any, so the code didn't compile.
- **What we did:** `-std=gnu17` for that recipe.
- **What would prevent it:** nothing general; old C code needs it said per recipe. With the
  `cflags` option above, it's one line. Worth noting so the next one is recognised quickly.
- **Belongs in:** the recipe.
- **Status:** known; one line now, `cflags = ["-std=gnu17"]`.

### A Rust project's repository has no lock, but its published crate does

- **Seen in:** cargo-c.
- **What happened:** the cargo style found no `Cargo.lock` in the GitHub archive. The crate on
  crates.io has one, since crates with programs publish their lock, but its version carries build
  metadata (`0.10.26+cargo-0.100.0`) that the release tag doesn't.
- **What we did:** took the source from `static.crates.io` with the full version.
- **What would prevent it:** a cargo style option, `crates_io = true`, that takes the source from
  the registry by the recipe's id and version, so the recipe doesn't spell the URL.
- **Belongs in:** the cargo style.
- **Status:** open.

### A file moves inside a project that has no releases

- **Seen in:** stb, where `stb_image_resize2.h` moved into `deprecated/` at the commit we took.
- **What happened:** the recipe installed every header at the top, so the one noctalia needed was
  missing, and the error looked like a search path problem.
- **What we did:** copied it from `deprecated/` too.
- **What would prevent it:** a `smoke` line for the headers its users need, so the recipe
  fails where the file is missing and not two packages later.
- **Belongs in:** the recipe.
- **Status:** fixed for stb, whose smoke checks the headers its users need.

### Reading a project's real options takes digging

- **Seen in:** libsecret, libical, noctalia.
- **What happened:** each time, the options had to be read by hand from the source archive in the
  store.
- **What would prevent it:** `wrath info <package>`, which would list a project's options from
  `meson.options`, `configure --help` or the CMake cache, for whoever writes or updates a recipe.
- **Belongs in:** the builder's tools.
- **Status:** open.

### A build tool calls another, which reads its configuration from elsewhere

- **Seen in:** librsvg, whose Meson build runs Cargo and cargo-c from its build directory.
- **What happened:** Cargo looks for `.cargo/config.toml` from where it runs, which isn't the
  source, so the vendored crates weren't found.
- **What we did:** the cargo style's `vendor_only` writes the configuration to `$CARGO_HOME` too,
  with absolute paths and `offline = true`.
- **Status:** done, for Cargo. Other tools that nest the same way will need the same.

### Machines without a supported GPU

- **Seen in:** noctalia in the VM tests.
- **What happened:** Mesa had only the AMD driver, so EGL failed to start without an AMD GPU and
  the shell exited.
- **What we did:** added softpipe, which draws without a GPU.
- **Status:** done.

### A build tool that runs another doesn't bring it

- **Seen in:** libnl, libpcap and tmux (bison and flex), mtr (autoconf's autom4te), which all run
  m4 as they work.
- **What happened:** each failed with m4 missing, or with a misleading "flex not found", though
  the tool itself was there.
- **What we did:** listed `m4-final` in each recipe.
- **What would prevent it:** bison, flex and autoconf propagate m4, so whatever uses them has it.
  That rebuilds everything built with them, so it waits for the next rebuild of everything.
- **Belongs in:** those recipes.
- **Status:** fixed: bison, flex and autoconf propagate m4.

### aclocal doesn't look in the build's /usr

- **Seen in:** mtr, whose release has no configure, so the build makes it.
- **What happened:** aclocal searched only automake's own directory, so pkg-config's macros in
  pkgconf's dev output weren't found, and configure failed on `PKG_PROG_PKG_CONFIG`, which the
  hint then called a missing program.
- **What we did:** `ACLOCAL_OPTS="-I /usr/share/aclocal"`, where the build's view has every
  dependency's macros. The hint now says when a name is an unexpanded macro.
- **What would prevent it:** builds have `ACLOCAL_PATH=/usr/share/aclocal`, with the next rebuild
  of everything.
- **Belongs in:** the builder's environment for builds.
- **Status:** fixed: automake's recipe declares `ACLOCAL_PATH` over `share/aclocal` as a search
  path, so a build with automake has every dependency's macros, and mtr's workaround is gone.

### A program fetches more sources as it builds

- **Seen in:** helix, which clones each language's tree-sitter grammar from git while it builds.
- **What happened:** the sandbox has no network, so the grammar step would fail.
- **What we did:** `HELIX_DISABLE_AUTO_GRAMMAR_BUILD`, so helix has themes and queries but no
  grammars, and highlights nothing.
- **What would prevent it:** a style option that reads `languages.toml` and adds each grammar's
  repository and commit as a git source, as the cargo style does for git crates.
- **Belongs in:** a style for helix's grammars, or the cargo style's options.
- **Status:** open.

### cgo programs keep every build dependency in their run path

- **Seen in:** ollama, podman and ipp-usb: their programs' run paths name Go, binutils, gawk, bash
  and, for ollama, shaderc, so each is a runtime reference and in the package's closure.
- **What happened:** cgo links with the compiler wrapper's flags, which give a run path entry for
  every dependency's `lib`, whether the program loads anything from it or not. A build of ollama
  also left `/build/src/...` in the run path of llama.cpp's libraries.
- **What we did:** nothing yet; the programs work, the closures are bigger than they need be.
- **What would prevent it:** the builder dropping run path entries no `NEEDED` library is found
  in, and entries under `/build`, after the install, for every package.
- **Belongs in:** the builder.
- **Status:** open.

### configure insists on intltool when only translations use it

- **Seen in:** libdbusmenu, whose configure checks for intltool, its Perl and XML::Parser, and
  gettext, for the `po` directory alone.
- **What happened:** configure stopped at each in turn.
- **What we did:** the recipe gives configure stand-ins for the intltool scripts and their Perl,
  takes gettext, and leaves `po` out of the build.
- **What would prevent it:** an intltool recipe, with Perl's XML::Parser, when a second project
  needs it; until then the stand-ins are short.
- **Belongs in:** the recipe.
- **Status:** worked around in libdbusmenu.

### Introspection that a project builds whatever its options say

- **Seen in:** ayatana-ido, which needs Vala inside its introspection block, and
  libayatana-appindicator, whose introspection needs GTK 3's, which grapes didn't have.
- **What happened:** CMake stopped at `find_package(Vala REQUIRED)` and the scanner at a missing
  `Gtk-3.0.gir`.
- **What we did:** `prepare` takes the block out of the project's CMake, and a `grep` checks it
  did. Nothing here uses their bindings.
- **What would prevent it:** a Vala recipe, and gtk3-gir, so the block can stay.
- **Belongs in:** the recipes.
- **Status:** worked around; gtk3-gir exists now, for GIMP.

### Typelibs name their libraries without a path

- **Seen in:** GIMP, which runs its Python plug-ins in the build to make its splash: PyGObject
  loaded Pango's typelib, which names `libpango-1.0.so.0`, and Python's run path doesn't have it.
- **What happened:** the plug-in failed to import `Gimp`, and the build stopped.
- **What we did:** GIMP's build sets `LD_LIBRARY_PATH` from its dependencies' run paths, and
  installs `environ/wrath.env`, which GIMP gives its plug-ins: the libraries, typelibs and
  PyGObject they load.
- **What would prevent it:** the `-gir` recipes writing each library's store path into the
  typelib, so any program loading it through introspection finds it.
- **Belongs in:** the `-gir` recipes, or a step every typelib goes through.
- **Status:** worked around in GIMP.

## Prevented

### A plan fetched every recipe's sources

- **Seen in:** applying to the Framework after adding about 50 recipes.
- **What happened:** to make the plan, every styled recipe's source was fetched for its lock, and
  every package's sources for its key, including recipes the configuration never used. With
  nothing printed, it looked hung.
- **What we did:** plans and builds start from what the configuration names and style only the
  recipes they reach; keys come from each recipe's lock, which pins its sources and records what
  its style made, so a plan reads no source at all, and each
  download prints a line.

### Archives with no directory around their files

- **Seen in:** Nerd Fonts, whose release archives hold the font files at the top.
- **What happened:** unpacking stripped the first path component, so every file was dropped.
- **What we did:** the top directory is stripped only when everything in the archive is under one.

### Archives that list their directory without a slash

- **Seen in:** OpenSSH, whose release lists `openssh-10.0p1` before `openssh-10.0p1/...`.
- **What happened:** the check for a top directory wanted a slash on every line, so the source
  was unpacked with its directory around it and `./configure` wasn't found.
- **What we did:** the directory's own entry counts, with or without its slash.

### An archive that holds a file twice

- **Seen in:** fish, whose release has a newer `Cargo.lock` appended after the first.
- **What happened:** reading the lock out of the archive gave both copies one after the other,
  which isn't TOML, while unpacking leaves only the last.
- **What we did:** the lock is read from the last copy, as unpacking leaves it.

### An install outside the prefix

- **Seen in:** wl-clipboard, which installs fish completions where fish's pkg-config file says,
  `/usr/share/fish`, inside the build's read-only `/usr`. Waybar, whose user unit went to
  systemd's own store path, which Python reports as `OSError: [Errno 30]`.
- **What happened:** Meson failed with "Unhandled python OSError" and nothing else to go on.
- **What we did:** a failed build that last installed outside `/store`, or wrote to a read-only
  place, says so and to point that directory's option under the prefix.

### `.pc` lines that go on over several

- **Seen in:** Poppler, whose `Requires.private` ends its lines in backslashes.
- **What happened:** the check of what a `.pc` file requires read `\` as a module.
- **What we did:** a line ending in a backslash is joined to the next, as pkg-config reads it.

### Meson looking for a fallback subproject

- **Seen in:** GTK 4 without `wayland` listed, where Meson tried to fetch it as a subproject.
- **What happened:** the failure said git wasn't found, which doesn't say what's missing.
- **What we did:** the hint reads the dependency from the fallback line and names the recipe that
  has it.

### A sign-in page pinned as a source

- **Seen in:** slurp, whose GitLab archive URL names a project that isn't there. Also
  code.videolan.org, whose bot check answers every archive URL with a page.
- **What happened:** GitLab answered with its sign-in page and a success status, so the page was
  pinned in `sources.lock` and the meson style read it as a project with no options.
- **What we did:** a download that starts as an HTML page is refused and not pinned.

### A project's own `vendor` directory

- **Seen in:** atuin, which keeps a patched crate in `vendor/axoasset`.
- **What happened:** the cargo style vendored crates into `vendor/` too, and Cargo read atuin's
  crate as one of ours and failed for want of its checksum file.
- **What we did:** crates go in `.cargo-vendor/`.

### Data a library refers to was missing from the system

- **Seen in:** fontconfig, whose presets went unused, and libX11, whose compose tables xkbcommon
  couldn't find, so dead keys didn't work in niri.
- **What happened:** splitting moves data a library refers to into the library output, with the
  library, and a system linked only each package's main output into what it shares.
- **What we did:** a system shares the `share` of a package's library output too.

### A helper compiled in by its store path, which can't be setuid

- **Seen in:** Linux-PAM, whose `pam_unix` checks a password for someone who isn't root, such as
  noctalia's lock screen, by running `unix_chkpwd`.
- **What happened:** the helper's path was its copy in the store, which isn't setuid, so it couldn't
  read `/etc/shadow` and every password was refused.
- **What we did:** the recipe points `pam_unix` at the system's setuid wrapper in
  `/run/wrath/wrappers/bin`.
- **What would prevent it:** a check that no package names a store path to a program the system
  wraps setuid.

### A crate from git joined the project's workspace

- **Seen in:** yazi, which patches `ratatui-core` from a fork on GitHub.
- **What happened:** the checkout was under the source, and Cargo makes every path dependency
  inside a workspace a member of it, so the crate inherited yazi's workspace settings in place of
  ratatui's, and one it needed was missing.
- **What we did:** git checkouts go in `git/` beside the source. yazi also patches the crate in
  place of the one from crates.io, and Cargo doesn't patch a patch, so the cargo style reads the
  project's `Cargo.toml` and patches crates.io for those.

### A system library only the lock names

- **Seen in:** atuin, whose lock has `openssl-sys`.
- **What happened:** the build failed at the crate's build script, looking for OpenSSL.
- **What we did:** the cargo style brings the library and pkg-config for each such crate its
  lock names, from a table: `openssl-sys` and `libdbus-sys` so far. gitui also asked for its own
  OpenSSL built from source, which needs Perl; the style sets `OPENSSL_NO_VENDOR` so the system's
  is used.

### Fonts drawn without hinting or fallbacks

- **Seen in:** noctalia and alacritty on the Framework.
- **What happened:** `/etc/fonts/fonts.conf` named the font directory and nothing else, so none of
  fontconfig's presets for antialiasing, hinting and fallbacks applied, and DejaVu was the only
  face.
- **What we did:** the fonts module includes the presets, installs Inter, JetBrainsMono Nerd Font
  and Noto Color Emoji, and sets the generic families, as options.

### Crates from git, fetched as GitHub archives

- **Seen in:** niri's Smithay.
- **What happened:** only GitHub worked, submodules were missing, and an archive's hash could
  change if GitHub changed how it compresses.
- **What we did:** git sources, cloned at the commit from any host and pinned by their files
  (decision 0028).

### Library names written back to back

- **Seen in:** alacritty, whose binary holds `libEGL.so.1libEGL.so` with no NUL between them,
  since Rust's strings have none.
- **What happened:** the run path scan read one long name and dropped Mesa from the run path, so
  EGL couldn't be loaded.
- **What we did:** a name ends after its version numbers.

### No certificate authorities

- **Seen in:** curl and wget on the Framework.
- **What happened:** nothing provided a CA bundle, so every TLS connection failed.
- **What we did:** every system has Mozilla's bundle where programs look for it.

### The compiler in every C++ program's closure

- **Seen in:** shared-mime-info, and through it every system with GTK 3 or 4.
- **What happened:** libstdc++'s headers put their own paths in assertion messages through
  `__FILE__`, so programs referred to gcc's output, and its 251 MiB came with them.
- **What we did:** the compiler wrapper maps gcc's `include` to `/usr/include` in every compile
  (`-fmacro-prefix-map`).

### A library without a SONAME

- **Seen in:** sqlite 3.54, whose new build system leaves the SONAME out unless given
  `--soname=legacy`, and zathura, which linked it.
- **What happened:** zathura recorded `/usr/lib/libsqlite3.so`, the build's path, as a library it
  needs, and couldn't start anywhere else. Nothing noticed until its smoke command ran.
- **What we did:** sqlite builds with `--soname=legacy`, and a build whose programs need a library
  by a path outside the store fails, naming the file and the path.

### Smoke commands nobody ran

- **Seen in:** cliphist, slurp, swayidle, tmux and GTK 4, whose smoke commands used flags the
  programs don't have or needed a display or a locale.
- **What happened:** only the experiments ran smoke commands, so these were never tried.
- **What we did:** `wrath build PKG --check` runs them, and they were fixed.

### A reference to a bare `lib` follows the libraries

- **Seen in:** gobject-introspection, whose `g-ir-scanner` falls back on its prefix's `lib`, joined
  with `gobject-introspection` at run time, for its Python module.
- **What happened:** splitting pointed `<prefix>/lib` at the part with the shared libraries, but
  the Python module stayed in the main part, so the scanner couldn't import itself.
- **What we did:** `whole = true` for the recipe.
- **What would prevent it:** a reference that names a directory both parts have, with nothing
  after it, could point at the main part, or keep the package whole with a note.
- **Belongs in:** splitting.
- **Status:** worked around: such a reference can't be told from a run path, which every program
  has, so the recipe keeps `whole = true`.

### glibc's ldd looks for the loader in lib64

- **Seen in:** gobject-introspection's scanner, which runs `ldd` on a program it builds; and `ldd`
  on every machine, which says "not a dynamic executable" for everything.
- **What happened:** glibc's `ldd` script lists `<prefix>/lib64/ld-linux-x86-64.so.2` in
  `RTLDLIST`, but our glibc installs the loader in `<prefix>/lib`.
- **What we did:** the scanner runs the loader with `--list`, which prints the same.
- **What would prevent it:** fixing `RTLDLIST` in the glibc recipe, with the next change that
  rebuilds everything anyway; and a smoke command such as `bin/ldd bin/ldconfig`.
- **Belongs in:** the glibc recipe.
- **Status:** fixed: glibc's recipe points `RTLDLIST` at the loader it installs, and checks it.

### Two packages with runtime dependencies couldn't share a build

- **Seen in:** Ghostty, which builds with gtk4 and blueprint-compiler.
- **What happened:** each package with `runtime_deps` records them in `lib/wrath/runtime-deps`,
  so a build view with two of them had one file from two packages, which is an error.
- **What we did:** views leave out `lib/wrath`, which builds have no use for.
- **What would prevent it:** nothing more; the view test covers it.
- **Belongs in:** the builder.
- **Status:** fixed.

### Zig links past the compiler wrapper

- **Seen in:** Ghostty, whose program got a run path with GTK's directory alone, so it couldn't
  find freetype.
- **What happened:** the wrapper gives C and C++ programs the run paths of what they're built with;
  `zig build` runs its own linker.
- **What we did:** the zig style sets each ELF file's run path from `WRATH_LINK_FLAGS` after the
  build, and the build trims it as usual.
- **What would prevent it:** the same step in any style whose tool links by itself.
- **Belongs in:** the style.
- **Status:** fixed for zig.

### bzip2 has no pkg-config file

- **Seen in:** Ghostty, which asks pkg-config for `bzip2` when it links freetype from the system.
- **What happened:** bzip2 1.0.8 ships no `.pc`, so Zig didn't find it.
- **What we did:** the recipe writes one for the build.
- **What would prevent it:** bzip2's recipe installing a `bzip2.pc`, as distributions do; it's in
  the toolset, so that waits for a change that rebuilds everything anyway.
- **Belongs in:** the bzip2 recipe.
- **Status:** fixed: bzip2's recipe installs `bzip2.pc`.

### Python packages a build uses are put on its path by hand

- **Seen in:** gobject-introspection and glib's typelibs needing setuptools, as mesa needs mako
  and systemd jinja2.
- **What happened:** a dependency's `site` isn't on `PYTHONPATH` unless the recipe says so, so
  meson didn't find setuptools though the recipe listed it.
- **What we did:** `env = { PYTHONPATH = "$WRATH_DEP_setuptools/site" }`, as the others do.
- **What would prevent it:** the builder adding every dependency's `site` to `PYTHONPATH`, as it
  does for `bin` on `PATH`.
- **Belongs in:** the builder.
- **Status:** fixed: python3's recipe declares `PYTHONPATH` over `site` as a search path, so every
  build with python3 among its dependencies has its dependencies' modules, and the recipes' own are
  gone.

### Prebuilt programs need every library and function they link, used or not

- **Seen in:** Zen's build from its project, on a Wayland-only GTK 3.
- **What happened:** its libraries are linked with `BIND_NOW` against GDK's X11 functions and
  eight X11 extension libraries, so it can't start on a GTK 3 without its X11 backend, even on
  Wayland. GTK 3's X11 backend then needed cairo with Xlib and libepoxy with GLX.
- **What we did:** the X11 libraries, and GTK 3, cairo and libepoxy built with X11 beside Wayland,
  which rebuilt what's above cairo once.
- **What would prevent it:** a check that a prebuilt recipe's every needed library resolves and
  every undefined function is defined by one, at build time, so a missing one is an error
  naming it rather than a program that won't start on the machine.
- **Belongs in:** the builder, for recipes that patch prebuilt programs.
- **Status:** fixed: the prebuilt style resolves every program and library with the loader, and
  fails naming what's missing.

### Mozilla's libraries break when a tool rewrites them

- **Seen in:** Firefox's build from Mozilla; Zen's isn't affected.
- **What happened:** giving every library a run path with patchelf made `libnspr4.so` crash in
  its initializer: Mozilla packs relocations with code of its own ("elfhack") that expects its
  sections where they were.
- **What we did:** the `prebuilt` style changes only programs, giving each an old-style run path
  (DT_RPATH), which the loader also uses for the libraries the program loads. The builder then
  trimmed that to what the launcher itself links, so it now leaves DT_RPATH whole.
- **What would prevent it:** what we did, for every prebuilt recipe.
- **Belongs in:** the `prebuilt` style and the builder.
- **Status:** fixed.

### A package's own path, split by the compiler, defeats content addresses

- **Seen in:** glibc, after a comment in its patch changed: everything above it rebuilt.
- **What happened:** a package is built at a temporary path named by its key, and its address is
  a hash with that path zeroed, so the same content gets the same address. In `ld.so`, `ldconfig`,
  `sln` and `libc.a` the compiler turned a `memcmp` against glibc's own path, in
  `is_trusted_path_normalize`, into 8-byte immediates (`/store/8`, `af5d2d72`), which the builder
  neither zeroes nor rewrites. A new key gave a new temporary path, new immediates and a new
  address, so nothing above glibc was a cache hit. The immediates also keep the temporary path
  after the move, so `ld.so` checks trusted directories against a path that doesn't exist, which
  matters to setuid programs' preloads.
- **What we did:** put the comment back, so glibc's key and output stay as they were.
- **What would prevent it:** building every package at a temporary path named by the package
  alone (`/store/000…0-glibc-2.42`), never by its key, so unchanged content keeps its address
  whatever changed the key; a check that finds 8-byte or longer pieces of the temporary path that
  aren't the whole of it, and names the file; and glibc's trusted-path check built without the
  `memcmp` builtin.
- **Belongs in:** the builder, and glibc's recipe, together with the next change that rebuilds
  everything.
- **Status:** fixed: builds see themselves at a path named by their package (`BUILD_RULES` 11),
  the check writes `logs/split-pieces.txt`, and glibc builds `dl-load.c` without the `memcmp`
  builtin.

### A change to the builder doesn't rebuild what it made

- **Seen in:** the run-path trimming change above.
- **What happened:** every key has `BUILD_RULES`, the version of what the builder does beside
  a recipe, but the run-path change didn't bump it. Firefox's broken output was reused after
  the builder was fixed, and rust-bin kept run paths a fresh build no longer trims.
- **What we did:** removed the two records by hand so they built again, then bumped
  `BUILD_RULES` to 11 with the next change that rebuilds everything.
- **What would prevent it:** the modules that change what a build writes after its recipe
  (run paths, splitting, addressing, fix-ups) saying at their top that a change needs a bump.
- **Belongs in:** the builder.
- **Status:** prevented: what the builder does after a build is a step of its own, keyed by a
  digest of its code, so a change to it fixes every package up again from what its build made,
  without a bump or a rebuild.

### Where a source goes isn't part of the key

- **Seen in:** wrath's recipe, when grapes moved out of wrath's repository.
- **What happened:** adding `into = "modules"` to a source, and taking it out again, both reused
  the package built before, with its modules one directory too deep. A package's key has each
  source's hash, but not `into` or `file`, so moving a source in the tree doesn't build again.
- **What we did:** removed wrath's record by hand so it built again.
- **What would prevent it:** each source's `into` and `file` in the key next to its hash. The
  toolchain's recipes use `into`, so this rebuilds everything: it waits for the next change that
  does.
- **Belongs in:** the builder.
- **Status:** fixed: every recipe field is keyed or said not to change the build, so a new one can't
  be missed.

### A recipe with nothing to build on has no shell

- **Seen in:** the grapes package, which only copies its own files.
- **What happened:** with no dependencies and no `core`, its build's view had no `/bin/sh`, and it
  failed at once with `execvp /bin/sh: No such file or directory`.
- **What we did:** `core = true`, which brings the core tools.
- **What would prevent it:** every build that runs a script has a shell, whatever it lists, or
  loading a recipe with a script and nothing to build on says what to add.
- **Belongs in:** the builder.
- **Status:** open.

### A new release makes a program a feature, and the recipe leaves it out
- **Seen in:** systemd 262, which made libmount and nspawn features. The recipe builds with
  `--auto-features=disabled`, so `systemd-cryptsetup` (which now needs libmount) and
  `systemd-nspawn` weren't built, and nothing failed.
- **What happened:** only the smoke check for `systemd-cryptsetup` noticed; `systemd-nspawn`
  went unnoticed until the two releases' files were compared.
- **What we did:** `-D libmount=enabled` and `-D nspawn=enabled`.
- **What would prevent it:** a version bump that compares what the package installs with what the
  release before installed, and lists programs that went, for a person to say they were meant to.
- **Belongs in:** the tool, with a bump command.
- **Status:** open.

### A recipe's sed stops matching in a new release
- **Seen in:** systemd 262, where swap units run `/usr/sbin/swapon`: the recipe's `sed` for
  `"/sbin/swapon"` matched nothing, so swap on zram failed at boot, and the build didn't notice.
- **What we did:** 262 has `-D swapon-path`, `-D swapoff-path` and `-D agetty-path`, which the recipe
  sets instead of patching the source.
- **What would prevent it:** an option the project has, where it has one; otherwise a substitution
  that fails the build when it changes nothing, rather than a bare `sed -i`.
- **Belongs in:** the recipes, and perhaps a helper the styles give scripts.
- **Status:** open.

### A kernel option is a module that nothing loads
- **Seen in:** linux 7.3 on the Framework Desktop, where `x86_64_defconfig` makes efivarfs a module.
  systemd mounts it before anything loads modules, so `/sys/firmware/efi/efivars` stayed empty,
  and `bootctl` and `wrath unlock enroll` read Secure Boot as off. securityfs wasn't there at
  all, so the firmware's TPM event log couldn't be read.
- **What we did:** `--enable EFIVAR_FS` and `--enable SECURITYFS`, built in, and a scenario step
  that reads both.
- **What would prevent it:** a scenario that checks the filesystems systemd mounts early are
  there, on firmware like the real machines'.
- **Belongs in:** the kernel recipe and the Secure Boot scenarios.
- **Status:** done.

### A kernel option dropped because something it needs is off
- **Seen in:** linux 7.3, where `--module NET_VRF` built no `vrf.ko` because `NET_L3_MASTER_DEV`
  was off, and a VRF failed to come up with "Operation not supported". The same check found
  `MICROCODE_AMD`, which 7.x folded into `MICROCODE`, and `VIRTIO_BLK` asked for both built in
  and as a module.
- **What we did:** enabled the dependency, removed the stale and contradicting options, and made
  the recipe check every option it asks for once `olddefconfig` has run, failing with the names
  it didn't take.
- **What would prevent it:** the check, now in the recipe.
- **Belongs in:** the kernel recipe.
- **Status:** done.

### A program's path written into a unit that isn't installed
- **Seen in:** systemd 262, whose SSH generator writes `/usr/lib/systemd/systemd-ssh-issue` into
  the vsock socket it makes, so a VM reached over vsock logged a missing program.
- **What we did:** a substitution to the package's own path, which fails the build if it changes
  nothing.
- **What would prevent it:** looking for `/usr/lib/<package>/` and `/usr/bin/` in a package's
  programs as well as its unit files, which the recipe already rewrites.
- **Belongs in:** a check after building, beside the one for temporary paths.
- **Status:** fixed for systemd; no check yet.

### A path inside a compressed file can't be rewritten
- **Seen in:** nothing yet; Nix's content-addressed builds hit it with compressed man pages.
- **What happened:** the rewrite that moves a package to its address can't see inside gzip, xz or
  zstd files, so a path in one keeps naming where the package was built.
- **What would prevent it:** looking for the build's path inside compressed files, and leaving
  those files uncompressed.
- **Belongs in:** the builder, beside the rewrite.
- **Status:** checked: a build warns about such a file and logs it in `packed-paths.txt`. A scan
  of every compressed file in the store found none.

### A crate's second program left out
- **Seen in:** rbw 1.15, whose agent `rbw-agent` is a second binary target. The cargo style
  installs only the program named like the recipe, so the build passed without the agent, and
  only a smoke command for it noticed.
- **What we did:** `programs = ["rbw", "rbw-agent"]`.
- **What would prevent it:** the style reading the listed packages' binary targets from
  `cargo metadata` and installing all of them unless `programs` narrows it.
- **Belongs in:** the cargo style.
- **Status:** fixed for rbw; the style still installs one by default.

### A Python program with no style for it
- **Seen in:** rofi-rbw 1.7, built with hatchling, which isn't packaged. The recipe copies the
  module and its one dependency, ConfigArgParse, into `site` and writes a launcher that finds
  them beside itself.
- **What would prevent it:** a style for pure Python projects that reads `pyproject.toml`: the
  modules to copy, the dependencies to pin as further sources, and a launcher per
  `[project.scripts]` entry, with no build backend run.
- **Belongs in:** a Python style.
- **Status:** written by hand for rofi-rbw.

### A tag moved after it was pinned
- **Seen in:** greed 0.4.3, whose tag was pushed again after the recipe pinned its archive, so
  the pinned hash no longer matched what GitHub serves.
- **What we did:** removed the recipe's pins and record from its lock by hand and built again,
  which pinned the new archive. The lock also still held the old version's source, which
  nothing used.
- **What would prevent it:** a command that pins a recipe's sources again after saying what
  changed, so a lock is never edited by hand; and lint dropping pins for sources a recipe no
  longer names.
- **Belongs in:** `wrath update` or `wrath dev lint`.
- **Status:** fixed by hand for greed; no command yet.

### Go workspaces refuse the style's module mode
- **Seen in:** etcd 3.7.4 and kustomize 5.8.3, whose repositories have a `go.work`: go refuses
  `-mod=mod` in workspace mode.
- **What we did:** the go style sets `GOWORK=off` when the source has a `go.work`, and builds
  the module named by its new `dir` option from that module's own `go.sum`.
- **What would prevent it:** done in the style.
- **Belongs in:** the go style.
- **Status:** fixed.

### A style's env values went into the script unquoted
- **Seen in:** containerd 2.4.2, where `GOFLAGS = "-mod=mod -tags=no_btrfs"` became
  `export GOFLAGS=-mod=mod -tags=no_btrfs`, which the shell rejects.
- **What we did:** a `tags` option on the go style, so the recipe sets no `GOFLAGS`.
- **What would prevent it:** styles quoting what they put in a script, with a shared helper,
  since every style that takes `env` has the same line. Changing it rebuilds every package that
  sets `env`, so it waits for a full rebuild.
- **Belongs in:** the styles, together.
- **Status:** fixed: every style quotes what it puts in a script with `shell.quoted`.

### A UI built with npm isn't in the source
- **Seen in:** alertmanager 0.35.1 and prometheus 3.16.0, whose web interfaces are built at
  release time, so `go build` finds nothing to embed.
- **What we did:** `prometheus-web-ui` builds Prometheus's interface from the source's
  `web/ui` pnpm lock with the npm style's `dir` and `assets`; prometheus copies it in with the
  go style's `before` and runs the project's own `compress_assets.sh`. The `/usr` view is links,
  which that script's `find -type f` skips, so the copy dereferences them. The old React
  interface, with a lock of its own, is left out. Alertmanager's main interface is Elm, whose
  compiler and packages come from neither npm nor a lock we read, so it's still left out.
- **What would prevent it:** done for npm-built interfaces; Elm would need a style of its own.
- **Belongs in:** the npm and go styles.
- **Status:** prometheus built; alertmanager waiting on Elm.

### patchelf breaks node before 26
- **Seen in:** nodejs.org's builds of node 24.23.0 and 22.23.5, which segfault at start once
  patchelf sets a run path. Setting only the interpreter works, and node 26 works either way.
  Both older lines have a LOAD segment aligned to 2 MiB for large pages, which patchelf's
  rewrite breaks.
- **What we did:** left `node24` and `node22` out; `node` is 26.
- **What would prevent it:** the prebuilt style checking that each patched program still starts,
  which its loader check doesn't; and node built from source, which needs no patching.
- **Belongs in:** the prebuilt style; a node recipe built from source.
- **Status:** waiting.

### A tool's real program is a second npm package
- **Seen in:** pnpm 12.25.1, whose npm package is a placeholder: its scripts download the native
  program (`@pnpm/exe.linux-x64`) on first use, which the build sandbox refuses.
- **What we did:** fetched both packages and put the program where the placeholder was, next to
  the `dist` it loads.
- **What would prevent it:** an npm style that follows `optionalDependencies` for the target,
  as npm does when installing.
- **Belongs in:** an npm style.
- **Status:** written by hand for pnpm.

### The header check took glibc's headers for a dependency's
- **Seen in:** postgresql 19.0, whose `pg_getopt.h` includes `<getopt.h>`. bash's `.pc` file adds
  `include/bash/builtins`, which has a `getopt.h` of its own, so the check said postgresql had
  to bring bash along.
- **What we did:** the check counts headers at the top of `include` in what every build sees
  (the compilers, glibc, kernel headers and core tools) as found before any dependency.
- **What would prevent it:** done in the builder.
- **Belongs in:** the builder.
- **Status:** fixed.

### Zip archives aren't unpacked
- **Seen in:** bun 1.4.5, published only as a zip.
- **What we did:** fetched it as a file and unzipped it in the script, with `unzip` as a
  dependency.
- **What would prevent it:** the fetcher unpacking zip as it does tarballs.
- **Belongs in:** the fetcher.
- **Status:** fixed: the fetcher unpacks zips, and bun's recipe no longer unzips by hand.

### A Python program reads its own metadata
- **Seen in:** posting 2.11.2, which asks `importlib.metadata` for its own version.
- **What we did:** the python style builds and installs the project with uv, using
  `python-build-backends`, instead of copying its modules, so it has its `dist-info`.
- **What would prevent it:** done in the style: a project is installed the way its own tools
  would install it.
- **Belongs in:** the python style.
- **Status:** fixed.

### Our python lacks sqlite3 and curses
- **Seen in:** posting 2.11.2, which needs `sqlite3`. python3 builds without `_sqlite3`, `_curses`
  and `_gdbm`, as sqlite and ncurses aren't among its dependencies.
- **What we did:** left posting out for now.
- **What would prevent it:** a smoke check in python3's recipe importing every stdlib module it's
  meant to have.
- **Belongs in:** python3's recipe, with the next full rebuild.
- **Status:** fixed: python3 builds with sqlite and ncurses, and its smoke check imports every
  module it should have.

### A Starlark walk ran out of steps and said nothing
- **Seen in:** the python style's walk of a lock's dependencies. Starlark has no while loop, and
  a bound of one step per package ran out when packages were reached more than once, leaving
  flit-core and hatch-vcs out.
- **What we did:** each package and extra is queued once, the bound is the lock's dependency
  edges, and the walk fails if work is left when the steps run out.
- **What would prevent it:** done in the style.
- **Belongs in:** styles.
- **Status:** fixed.

### pnpm reaches past its lock
- **Seen in:** typescript-language-server 6.1.0. With a frozen lock, pnpm 12 still asked the
  registry for metadata: the project's `minimumReleaseAge` needs publish times, and its
  `packageManager` pin makes pnpm look up that pnpm. `pnpm run` then reinstalled from the public
  registry, because settings given as flags to `install` weren't in its view.
- **What we did:** the npm style serves the lock's tarballs on loopback and gives pnpm its
  registry, store, a release age of 0 and no version switching through `pnpm_config_*`
  variables, which every pnpm in the script sees. pnpm ignores `npm_config_registry`, and
  `--config.manage-package-manager-versions` as a flag.
- **What would prevent it:** done in the style.
- **Belongs in:** the npm style.
- **Status:** fixed.

### `prepare` doesn't always build
- **Seen in:** typescript-language-server, whose `prepare` only installs git hooks (husky) and
  whose `build` makes `lib`; dockerfile-language-server builds in `prepublishOnly`.
- **What we did:** the npm style runs `build`, then `prepare`, `prepack` and `prepublishOnly`,
  whichever the project has.
- **What would prevent it:** done in the style.
- **Belongs in:** the npm style.
- **Status:** fixed.

### A project's install hooks install another project
- **Seen in:** bash-language-server 5.8.1, whose root `postinstall` runs
  `pnpm --dir=vscode-client install` for the editor extension, which has a lock of its own; its
  `compile` builds that extension too.
- **What we did:** the npm style drops a pnpm project's own `preinstall`, `install` and
  `postinstall`, which are for its developers; dependencies' scripts still run. The recipe
  builds only the server, and `package = "server"` installs that member with `pnpm deploy`.
- **What would prevent it:** done in the style for hooks; a workspace's program still has to be
  named in the recipe.
- **Belongs in:** the npm style.
- **Status:** fixed.

### uv records when it unpacked each package
- **Seen in:** yt-dlp, which didn't reproduce: uv writes `uv_cache.json` into every
  `.dist-info`, with the time it installed the package, and lists it in `RECORD`. The time is
  the real one even with the clock shifted, so it differs between any two builds.
- **What we did:** the python style deletes those files and their `RECORD` lines; nothing at
  run time reads them.
- **What would prevent it:** done in the style; `wrath dev repro` found it.
- **Belongs in:** the python style.
- **Status:** fixed.

### libfaketime hangs Rust builds
- **Seen in:** fd and ripgrep under `wrath dev repro`: rustc deadlocks as soon as libfaketime is
  preloaded, even built to fake only the clock calls and told to skip rustc and cargo.
- **What we did:** repro runs builds that use `rust-bin` with the real clock. Go doesn't read the
  clock through the C library, so its builds aren't shifted either.
- **What would prevent it:** a second build in a VM whose clock really is a year ahead.
- **Belongs in:** repro.
- **Status:** fixed: repro builds the second time in a VM a year ahead, Rust and Go
  included, and keeps libfaketime only for `--here`.

### A build that downloads what it embeds

- **Seen in:** flux 2.10.1, whose build fetches the manifests of the controllers it embeds, and
  alertmanager 0.35.1, whose web interface is Elm, and Elm's compiler fetches packages as it runs.
- **What happened:** `go build` failed on an `embed` pattern that matched nothing.
- **What we did:** used each project's own release build, a static Go program.
- **What would prevent it:** for flux, a recipe for the manifests with each controller's release
  as a source; for Elm, fetching what `elm.json` locks the way the other styles fetch from their
  locks.
- **Belongs in:** recipes, and an Elm style.
- **Status:** worked around.

### npm publishes more than `files` lists

- **Seen in:** pyright 1.1.414, whose `files` names `/dist`, a `LICENSE.txt` only copied in when
  publishing, and not its `bin` scripts.
- **What happened:** the copy of what npm would publish failed, then the programs were missing.
- **What we did:** the npm style reads `files` as npm does: a leading `/` is the package's top,
  the `main` file and the `bin` scripts always go along, and a name the build didn't make is
  left out.
- **Belongs in:** the npm style.
- **Status:** fixed.

### A program built elsewhere that needs libgcc_s

- **Seen in:** deno 2.9.8, as its project builds it.
- **What happened:** without `gcc` among its dependencies it couldn't find `libgcc_s.so.1`; with
  it, the build failed with "`bin/c++` is provided by both `gcc` and `gcc`", since the toolchain
  already brings gcc into view.
- **What we did:** `{ id = "gcc", view = false }`, which finds its library without its programs.
- **What would prevent it:** the error naming the toolchain as one of the two, and saying
  `view = false`; or the prebuilt style finding gcc's runtime library itself.
- **Belongs in:** the builder's message, then the prebuilt style.
- **Status:** worked around.

### A library's own run path hides the program's

- **Seen in:** Spotify, whose `libcef.so` has `RUNPATH=$ORIGIN`: the loader looked for NSS and
  the rest only in Spotify's directory, and the program didn't start.
- **What happened:** the prebuilt style's check traced every file with `LD_LIBRARY_PATH` set to
  the programs' run path, which found what the loader at run time doesn't, so it passed. The
  smoke caught it.
- **What we did:** programs are traced as they start, without `LD_LIBRARY_PATH`, and the
  prebuilt style's `libraries` gives a named library the programs' run path.
- **What would prevent it:** the check, now: it fails with the libraries the program misses.
- **Belongs in:** the prebuilt style.
- **Status:** prevented for every prebuilt recipe; all of them pass it.

### Node addons take Node's functions from the program

- **Seen in:** Slack, whose `*.node` addons leave `napi_*` functions to Electron, which loads them.
- **What happened:** the prebuilt style's check reported each as an undefined symbol.
- **What we did:** the check leaves out `napi_`, `node_api_` and `uv_` symbols of `*.node` files,
  and still reports their missing libraries: Slack's keymap addon needed libxkbfile.
- **What would prevent it:** the check, now.
- **Belongs in:** the prebuilt style.
- **Status:** prevented.

### Builds published only as Debian packages

- **Seen in:** Slack and Spotify, which publish no tarball for Linux.
- **What happened:** sources unpack tarballs and zips; a `.deb` is an `ar` archive around one.
- **What we did:** the prebuilt style's `deb` names a package fetched as a file and unpacks its
  data in its place, and `from` takes the build from a directory in it, such as `usr/lib/slack`.
- **What would prevent it:** the style, now.
- **Belongs in:** the prebuilt style.
- **Status:** prevented.

## Working on recipes

- Don't edit a set while a build is running from it. Styles load once per process, so a build
  can pair an old style with a new recipe and fail in ways that have nothing to do with either.
- TOML 1.0 has no line breaks inside an inline table: use a sub-table, such as
  `[package.cargo.env]`, for anything longer than a line.
- Starlark's `r"..."` strings don't keep backslashes as Python's do: write `\\` in an ordinary
  string.

### Logs of a build left in the package
- **Seen in:** ruby under `wrath dev repro`: each bundled gem's `mkmf.log` names the compiler's
  temporary files, so the package differed on every build.
- **What we did:** the recipe deletes the `mkmf.log` files after the install.
- **What would prevent it:** a check that warns about build logs (`mkmf.log`, `config.log`) in
  outputs.
- **Belongs in:** lint or fixup.
- **Status:** fixed in the recipe.

### Neovim's API metadata comes out in a different order
- **Seen in:** neovim under `wrath dev repro`: `bin/nvim` embeds API metadata that its build
  generates with LuaJIT, and LuaJIT seeds its string hashing randomly, so the keys come out in
  another order each build.
- **What we did:** the recipe builds a second LuaJIT, used only while building, with a fixed seed.
  A fixed seed alone wasn't enough: tables keyed by tables or functions are ordered by address,
  which changes which strings are made when, and so the order of every table after. Builds now
  run with their memory at the same addresses, which settles that. nvim's own LuaJIT is untouched.
- **What would prevent it:** done in the sandbox, for every build: fixed addresses, and Perl's and
  Python's hash seeds set.
- **Belongs in:** the sandbox and the recipe.
- **Status:** fixed.

### ncurses makes `bool` a macro in C++
- **Seen in:** gdb: `curses.h` defines `bool` as `unsigned char` for C++ code, so gdb's own
  `bool` declarations clash with the ones after the header.
- **What we did:** ncurses gives C++ the compiler's `bool` only when its C++ check finds one
  and the C compiler has none. C23 has one, so it never did. Its recipe now runs the C++ check
  (`--with-cxx`, still without the binding) and tells configure C has no `bool`
  (`cf_cv_cc_bool_type=0`), which changes nothing for C. gdb's `-DNCURSES_ENABLE_STDBOOL_H=1`
  went.
- **What would prevent it:** nothing more; any C++ program with curses now gets it right.
- **Belongs in:** the ncurses recipe.
- **Status:** fixed.

### Plugins that a split puts away from their library
- **Seen in:** graphviz: `libgvc` looks for plugins in `lib/graphviz` beside itself, and the split
  put the plugins in one output and the library in another, so `dot` found no formats.
- **What we did:** `whole = true`, and `dot -c` at install to write the plugin list.
- **What would prevent it:** a check that a package's `lib/<name>/` of shared objects stays with
  its libraries, or a smoke that uses a plugin, as graphviz's now does.
- **Belongs in:** split.
- **Status:** fixed in the recipe.

### Modules found through `.la` files
- **Seen in:** imagemagick: with `--with-modules` it finds its coders by their `.la` files, which
  installs don't keep, so it read no formats at all.
- **What we did:** coders built into the library (no `--with-modules`).
- **What would prevent it:** a smoke that reads and writes a file, not only `-version`.
- **Belongs in:** the recipe.
- **Status:** fixed.

### A program that runs another by name
- **Seen in:** man-db runs `nroff` and `tbl` by name, so `man` failed wherever groff wasn't on
  `PATH`.
- **What we did:** man-db's configure gets each groff program's full path, so the package refers to
  groff and brings it along.
- **What would prevent it:** smokes that do the program's job, run without its dependencies on
  `PATH`, which is how they run.
- **Belongs in:** the recipe.
- **Status:** fixed.

### gdb's gnulib replacements differ between builds
- **Seen in:** gdb under `wrath dev repro`: `rpl_getcwd` and `rpl_strerror_r` in `bin/gdb` and
  `bin/gdbserver` compile to other code in the second build. gnulib's check of getcwd with long
  names answered differently in the VM, but pinning it (`gl_cv_func_getcwd_path_max=yes`) wasn't
  enough. The configure logs interleave under parallel make, which hides the next difference.
- **What we did:** nothing yet; gdb doesn't reproduce.
- **What would prevent it:** every build now keeps what its configure steps found beside its log;
  once gdb is built again here, its results and the VM's are a diff away.
- **Belongs in:** the recipe.
- **Status:** open.

### tar can't open .tar.bz2 without lbzip2
- **Seen in:** `wrath dev repro` of nmap and userspace-rcu: listing their `.tar.bz2` sources in the
  VM failed with `lbzip2: Cannot exec`. tar's configure found lbzip2 where it was built and made it
  the program for `-j`, so on a machine without lbzip2, `tar xjf` fails.
- **What we did:** tar configured with `--with-bzip2=bzip2`, and bzip2 in every system's base
  packages. tar falls back on lbzip2 when bzip2 is missing, so its error names lbzip2 either way.
- **What would prevent it:** nothing more; repro lists `.tar.bz2` sources in the VM.
- **Belongs in:** the tar recipe and the base system.
- **Status:** fixed.

### CMake projects that download what they can't find
- **Seen in:** protobuf: abseil-cpp was only in `propagates`, which gives it to what depends on
  protobuf and not to protobuf itself, so CMake didn't find it and tried to clone it from GitHub.
  The sandbox has no network, so it failed, but only after a misleading fallback.
- **What we did:** abseil-cpp in protobuf's `deps` as well.
- **What would prevent it:** the cmake style setting `FETCHCONTENT_FULLY_DISCONNECTED=ON`, so a
  missing dependency fails as missing; and lint warning when something propagated isn't a dep.
- **Belongs in:** the cmake style and `wrath dev lint`.
- **Status:** worked around.

### Podman finds its helpers by fixed paths
- **Seen in:** podman: it looks for netavark, aardvark-dns and pasta only in its helper
  directories, and for conmon and crun in a list of `/usr` paths before `PATH`.
- **What we did:** podman links each helper into its own `lib/podman`, which is linked in as its
  helper directory, and ships a `containers.conf` naming conmon and crun in the store, read from
  its own `share/containers` before `/etc/containers`.
- **What would prevent it:** nothing general; programs that bake `/usr` paths need them set when
  they're built.
- **Belongs in:** the recipe.
- **Status:** fixed.

### Root containers' networks needed kernel and nftables features
- **Seen in:** podman in a VM: netavark failed to create a veth pair, then to read the ruleset
  (nftables built without JSON), then to add a rule (`ct mark set` without conntrack marks).
- **What we did:** veth, nftables NAT, masquerade and fib, and conntrack marks in the kernel;
  nftables with JSON, through jansson.
- **What would prevent it:** a VM scenario for each program that needs kernel features, which is
  how these showed up.
- **Belongs in:** the kernel recipe and scenarios.
- **Status:** fixed.

### `{version}` in a script stayed as written
- **Seen in:** passt and conmon, whose `pasta --version` and `conmon --version` said `{version}`;
  found when openjdk's configure refused `{version}` as a version string.
- **What we did:** wrath fills in `{version}` in scripts and in what a style makes from its
  options, as it does in sources, leaving a shell's `${version}` alone.
- **What would prevent it:** version smokes that compare the version; passt's and conmon's would
  have caught it.
- **Belongs in:** wrath.
- **Status:** fixed.

### A `.pc` file's comment read as a requirement
- **Seen in:** nettle, whose `hogweed.pc` says `Requires: # nettle`.
- **What we did:** wrath reads `#` to the end of a line as a comment, as pkg-config does.
- **Belongs in:** wrath.
- **Status:** fixed.

### Headers that include something only another compiler sees
- **Seen in:** simde, whose `debug-trap.h` includes `<builtins.h>` under `#elif defined(__xlC__)`,
  which wrath resolved to bash's headers and so asked simde to propagate bash.
- **What we did:** the header check counts only includes outside `#if`, `#elif` and `#else`
  branches; those under `#ifdef` and `#ifndef`, such as include guards, still count.
- **Belongs in:** wrath.
- **Status:** fixed.

### Python build tools that want setuptools as a distribution
- **Seen in:** qemu, whose configure installs its `qemu.qmp` wheel, which needs setuptools and
  wheel visible to pip. Our setuptools is on `PYTHONPATH`, which pip doesn't count.
- **What we did:** qemu's tooling group is trimmed; the build uses none of it.
- **What would prevent it:** setuptools installed with its `dist-info`, once more than one
  project needs it.
- **Belongs in:** the setuptools recipe.
- **Status:** worked around.

### kitty compiles its shaders with Slang
- **Seen in:** kitty 0.51, whose build runs `slangc`, and Slang, whose archives leave out the
  libraries it builds its own copies of as submodules.
- **What we did:** Slang from source with each submodule it needs at the pinned commit.
- **What would prevent it:** a way for a source to say "this archive and its submodules", so the
  commits aren't copied by hand from `.gitmodules`.
- **Belongs in:** wrath's sources.
- **Status:** worked around.

### A lock kept what a style made before wrath changed it
- **Seen in:** slang and kitty, whose locks were recorded before wrath filled in `{version}` in
  what styles make. The style and sources were the same, so the lock looked current, and the
  build refused the new record.
- **What we did:** recorded those locks again.
- **What would prevent it:** what a lock records it was made from including wrath's own changes
  to a style's output, such as a version of that step.
- **Belongs in:** wrath's locks.
- **Status:** worked around.

### A jar can't hold a date before 1980
- **Seen in:** openjdk, whose `jar` refused the 1970 date builds have here.
- **What we did:** openjdk's source date is the earliest a zip can hold.
- **What would prevent it:** nothing general; zip tools that refuse old dates need theirs set.
- **Belongs in:** the recipe.
- **Status:** fixed.

### Meson's install took libraries out of qemu's run path
- **Seen in:** qemu, whose programs couldn't find glib, then libpng. Meson resolves libraries it
  finds through pkg-config to their full paths, adds their directories to the run path to build
  with, and takes those directories out again as it installs, along with the same entries our
  compiler wrapper gave the program.
- **Why only qemu:** our meson recipe already turns this off; qemu builds with the meson it
  carries.
- **What we did:** qemu's LDFLAGS name the wrapper's run path entries, which meson leaves.
- **What would prevent it:** a check after every build that each program finds the libraries it
  needs; the smokes found this one only because they ran the programs.
- **Belongs in:** wrath's checks.
- **Status:** worked around; `--check` now asks the loader about every program in `bin` and
  `libexec` and fails on any library it can't find.

### A style's `env` escapes backslashes
- **Seen in:** qemu, whose `env` value used `printf '%s\n'` inside `$(...)`; the style's quoting
  turned `\n` into `\\n`, so the command found nothing and the build came out unchanged.
- **What we did:** the export is in `prepare`, which is shell as written.
- **What would prevent it:** documenting that `env` values are for variables, not commands.
- **Belongs in:** the style option docs.
- **Status:** worked around.

### A smoke that never ends
- **Seen in:** qemu, whose QMP smoke waited half an hour: qemu doesn't quit when the monitor's
  input ends.
- **What we did:** the smoke asks qemu to quit over QMP, under `timeout`.
- **What would prevent it:** smokes having a time limit of their own, as builds have
  `silent_for`.
- **Belongs in:** wrath's checks.
- **Status:** worked around.

### A program only its owner can run
- **Seen in:** meson, whose zipapp is installed with owner-only execute (0744), so the repro VM's
  second build, run as another user, couldn't start it, and nor could another user here.
- **What we did:** meson's recipe makes it 755.
- **What would prevent it:** the store giving every file its owner can execute to everyone, as
  it settles a build.
- **Belongs in:** wrath's fixups.
- **Status:** fixed in the recipe; the general fix is open.

### Builds that record the machine they ran on
- **Seen in:** php, whose configure puts `uname -a` in its binaries; emacs, which records its host
  and build time unless configured with `--disable-build-details`.
- **What we did:** php's `PHP_UNAME` and `PHP_BUILD_SYSTEM` are set; emacs has the flag.
- **What would prevent it:** the repro VM, which found both; `uname` in the build sandbox saying
  the same thing everywhere would stop the first kind before it starts.
- **Belongs in:** recipes, and maybe the sandbox.
- **Status:** fixed.

### Files packed in the order a directory lists them
- **Seen in:** kitty, which links its base64 codecs in `glob` order, and php's `phar.phar`, which
  packs files in directory order. Both changed between the host and the repro VM.
- **What we did:** kitty's glob is sorted; php's archive tool is left out, the extension stays.
- **What would prevent it:** a build directory whose listing order is the same everywhere, such
  as one filesystem for every build.
- **Belongs in:** the sandbox.
- **Status:** worked around.

### Debug info that changes, stripped but kept in the build id
- **Seen in:** slang, whose libraries matched between builds except for their build ids, which
  the linker works out over debug info that wrath strips afterwards.
- **What we did:** slang builds without debug info.
- **What would prevent it:** working out build ids again once debug info is stripped.
- **Belongs in:** wrath's fixups.
- **Status:** worked around.

### Erlang terms encoded in the order they were built up
- **Seen in:** elixir, whose modules' docs chunks held the same terms with maps in a different
  order from one build to the next.
- **What we did:** `ERL_COMPILER_OPTIONS=deterministic`, which elixir passes on to its chunks.
- **Belongs in:** the recipe, and any other recipe that compiles Erlang or Elixir.
- **Status:** fixed.

### Emacs's dump
- **Seen in:** emacs, whose `.pdmp` came out different on every build: over a million bytes at
  first, from tables laid out by memory address and from the time collecting garbage took.
- **What we did:** the dumping Emacs runs with `setarch -R`, and the dump leaves out
  `gc-elapsed` and `operating-system-release` (the kernel's version), which Emacs sets again as
  it starts. Two values still differ, 8 bytes near the start and 2 near the end, which look like
  a hash or a random seed.
- **What would prevent it:** finding those two; until then emacs doesn't reproduce.
- **Belongs in:** the recipe.
- **Status:** open.

### Repro kept files from earlier runs
- **Seen in:** `work/diffs/emacs`, which held the differing files from each run, so the newest
  had to be picked out by time.
- **What would prevent it:** repro clearing a package's diffs before it writes new ones.
- **Belongs in:** wrath's repro.
- **Status:** fixed: repro clears a package's diffs before it compares it.

### glib's own tests fail in the check sandbox
- **Seen in:** `wrath build glib --check`: 3 of 354 fail. GDateTime's tests find no zones, one
  D-Bus test wants `/etc/machine-id`, which builds don't get, and the X11 autolaunch test
  writes something to stderr it doesn't expect.
- **What we tried:** tzdata as a `check_deps`, which expects tools under `bin/` and fails on a
  package that has only data.
- **What would prevent it:** `check_deps` putting data packages into the view as well, and a
  fixed machine id for check steps only.
- **Belongs in:** wrath's checks.
- **Status:** open.

### A program runs another by name that nothing put on its PATH
- **Seen in:** yazi on the Framework: "Cannot find `file` to detect the file's MIME type". rofi-rbw
  has the same shape with rbw, wtype and wl-copy, and worked only because they were installed.
- **What we tried:** `runtime_deps`, which keeps a package in the closure but puts none of its
  programs on anyone's PATH.
- **What would prevent it:** `runs = ["file"]` in the recipe: each of its programs finds exactly
  those first on its PATH, through a static wrapper, and nothing else of their packages.
- **Belongs in:** wrath's recipe format.
- **Status:** fixed for yazi and rofi-rbw; other recipes that shell out get `runs` as they're found.

### Private libraries in a subdirectory, found through meson's install run path
- **Seen in:** fwupd, whose `fwupdmgr` couldn't load `libfwupdplugin.so` from `lib/fwupd-2.1.10`.
- **What happened:** meson's `install_rpath` puts that directory in the run path when it installs,
  and our meson skips its install-time run path rewrite so it keeps what the compiler wrapper put
  there. "every program finds its libraries" passed all the same; only the smoke test caught it.
- **What we did:** fwupd's install moves its private libraries into `lib`.
- **What would prevent it:** the check resolving each `NEEDED` through the file's own run path,
  as the loader does, and meson keeping both: the wrapper's run path and `install_rpath`.
- **Belongs in:** wrath's checks and the meson recipe.
- **Status:** worked around in fwupd.

### A directory outside the prefix that configure has no option for
- **Seen in:** zfs, which installs initramfs-tools hooks into `/usr/share/initramfs-tools` from
  its Makefile, whatever configure is told.
- **What happened:** the build failed at install with the hint to set the option for that
  directory, and there isn't one. The next path out, `/usr/lib/modules-load.d`, did have one.
- **What we did:** `prepare` points the Makefile's variable at `$(datadir)`, and `install`
  removes what another distribution's initrd would use.
- **What would prevent it:** the hint checking `./configure --help` for an option naming the
  directory, and saying to patch the Makefile when there's none.
- **Belongs in:** wrath's hints.
- **Status:** worked around in zfs.

### Plugins that go in another package's directory
- **Seen in:** libcupsfilters and cups-filters, which install into CUPS' `share/cups` and
  `lib/cups`, as pcsc-lite's drivers go in its `lib/pcsc/drivers`.
- **What happened:** the install failed writing into CUPS' store path.
- **What we did:** libcupsfilters reads CUPS' data from `/run/system/share/cups`, which every
  package's `share` is gathered into, and installs its part under its own prefix; ccid's driver
  goes in `share/pcsc/drivers` for the same reason. The system now gathers `lib/cups` from every
  package as well, file by file, and CUPS' `ServerBin` is `/run/system/lib/cups`, so
  cups-filters installs its filters under its own prefix too.
- **What would prevent it:** a recipe check that names the other package's directory a build
  tried to write into, and the system directory that gathers it, when there is one.
- **Belongs in:** wrath's hints.
- **Status:** fixed for CUPS; `lib/pcsc` isn't gathered yet, since ccid goes in `share`.

### Drivers found by a bare file name, with no library path to find it on
- **Seen in:** libglvnd and Mesa, and NVIDIA's driver: glvnd's EGL reads vendor files whose
  `library_path` is a bare name, GLX dlopens `libGLX_NAME.so.0`, NVIDIA's EGL reads its platform
  files from `/usr/share/egl`, and Mesa's GBM loads `NAME_gbm.so` from its own `lib/gbm`.
- **What happened:** nothing would have been found: there is no global library path, and each
  driver is in a package of its own.
- **What we did:** libglvnd reads vendor files from `/run/system/share/glvnd/egl_vendor.d` and
  loads GLX drivers from links in `/run/system/share/glvnd/glx`; each driver's vendor file names
  its library by full path. GBM also looks in `/run/system/share/gbm`. The nvidia module writes
  NVIDIA's EGL platform files into `/etc/egl`, naming `/run/system/lib`.
- **What would prevent it:** a check that reads a package's JSON under `share/glvnd`,
  `share/vulkan` and `share/egl` and fails on a `library_path` with no directory.
- **Belongs in:** wrath's checks.
- **Status:** fixed for Mesa and NVIDIA.

### A release archive missing the git submodules the build insists on
- **Seen in:** obs-studio, whose plugins' CMake fails without `obs-browser` and `obs-websocket`
  even with `ENABLE_BROWSER=OFF` and `ENABLE_WEBSOCKET=OFF`.
- **What happened:** configure stopped at "Required submodule 'obs-browser' not available".
- **What we did:** `prepare` deletes the two checks from `plugins/CMakeLists.txt`.
- **What would prevent it:** a hint for "submodule ... not available" that points at `.gitmodules`
  and says to add the submodule as a source `into` its path, or to drop the check.
- **Belongs in:** wrath's hints.
- **Status:** worked around in obs-studio.

### One tool version needing headers newer than the shared recipe
- **Seen in:** spirv-llvm-translator, which needs the SPIR-V headers commit its
  `spirv-headers-tag.conf` names, newer than the Vulkan SDK's release the spirv-headers recipe
  pins; and spirv-tools, which generates code from grammar files the headers' install leaves out.
- **What happened:** compile errors for undeclared `OpSubgroupBitcastShuffleINTEL` and the like,
  and a missing `spir-v.xml`.
- **What we did:** both take SPIR-V headers' source as a second source, `into` the directory
  their build reads, at the commit they name.
- **What would prevent it:** a hint for a project with a `*-tag.conf` or `DEPS` file naming a
  commit, saying to pin that commit as a source.
- **Belongs in:** wrath's hints.
- **Status:** worked around in both recipes.

### Kernel options systemd asks for and does without
- **Seen in:** linux, which had neither `CONFIG_MEMCG` nor `CONFIG_CFS_BANDWIDTH`.
- **What happened:** units with `MemoryMax=` and `CPUQuota=` started and had no limits. It showed
  when Kubernetes wouldn't start without them.
- **What we did:** turned them on, with what container networks need.
- **What would prevent it:** `wrath check` reading the settings units use and the kernel's config,
  and saying when a unit asks for a limit its kernel can't keep.
- **Belongs in:** wrath's checks.
- **Status:** fixed in linux.

### A program that takes a date from its sources' age
- **Seen in:** systemd, which takes the newest file in its source tree, or `SOURCE_DATE_EPOCH`, as
  the earliest time the clock can be, and sets the clock to it when it's outside a range around it.
- **What happened:** with a source date of 1, every boot began in 1970 until the time came from
  the network, so certificates weren't valid yet.
- **What we did:** `-D time-epoch=` names a day near the release.
- **What would prevent it:** a hint for a build log that prints an epoch of 1.
- **Belongs in:** wrath's hints.
- **Status:** fixed in systemd. The day wants moving when systemd is updated.

### An option `./configure` doesn't have
- **Seen in:** iptables, given `--disable-legacy`, which it has never had.
- **What happened:** configure warned about an unrecognized option and went on, so `iptables` was
  the old backend. Its smoke command caught it, once someone ran `--check`.
- **What we did:** `install` points the plain names at the nftables program and drops the old one.
- **What would prevent it:** done in the autotools style: a build stops when configure has no such
  option. Eight more recipes passed one.
- **Belongs in:** the autotools style.
- **Status:** fixed.

### A service that runs another program, and reports well without it
- **Seen in:** flannel, which runs `iptables` even when it's told to use nftables, and stopped
  when there was none, while the node it was on went on saying it was ready.
- **What happened:** pods had no network between nodes, and nothing said so but flannel's log.
- **What we did:** packaged iptables with only its nftables backend and put it on flannel's `PATH`.
- **What would prevent it:** a scenario that uses the service instead of asking whether it's up.
- **Belongs in:** the docs on testing modules.
- **Status:** fixed; `native-cluster` sends a request between pods on two nodes.

### A name looked up in a file the system doesn't have
- **Seen in:** nft, which looks up protocols in `/etc/protocols` and writes `6` for `tcp` when
  there's no such file. kube-proxy reads what it writes.
- **What happened:** an hour after it started, kube-proxy read its rules back, didn't recognize
  them and deleted them. Every service that existed then stopped answering until it changed. No
  program logged an error.
- **What we did:** every system has `/etc/protocols`.
- **What would prevent it:** a scenario that does what a service otherwise does after an hour.
  Restarting kube-proxy twice was enough.
- **Belongs in:** the base system.
- **Status:** fixed; `native-kubernetes` restarts it twice.

### A kernel without what a service expects of it
- **Seen in:** linux, whose configuration grew one need at a time. It had no iptables matches, no
  `SNAT` target and no BTF, and of servers' network cards only a few of Intel's and Broadcom's.
- **What happened:** the kubelet logged that it couldn't write its rules and went on, so nodes were
  ready. Cilium started too, but pods couldn't reach the internet, and 37 of its 82 tests failed.
  Its log said why, once a minute. Most servers would have had no network at all.
- **What we did:** compared the configuration with those of kernels that run clusters, and took what
  they have for networks, storage and servers, nearly all as modules. `want` stops the build when
  an option isn't taken, which found six whose dependencies were off.
- **What would prevent it:** a scenario with software that asks more of the kernel than ours does,
  and a list from upstream to check against, such as Cilium's of the options it needs.
- **Belongs in:** the kernel's recipe.
- **Status:** fixed; `native-cilium` runs Cilium's own tests.

### A program with its files packed after its end
- **Seen in:** marksman 2026-02-08, a .NET single-file program: the runtime and the program's
  assemblies are appended to the ELF file.
- **What happened:** the build's `strip --strip-debug` of every ELF file dropped what follows the
  last section, 22 MB down to 12, and the program stopped with "Failure processing application
  bundle". `wrath build` reported success; only `--check`, which runs the smoke commands, showed it.
- **What would prevent it:** a recipe option to leave files unstripped, or a strip that skips an
  ELF file with data past its sections.
- **Belongs in:** the builder.
- **Status:** open; marksman left out.

### A smoke without a UTF-8 locale
- **Seen in:** ansible-core 2.22.1, whose every command stops with "Ansible requires the locale
  encoding to be UTF-8" unless `setlocale` finds one.
- **What happened:** smoke commands run with the package's closure and the seed, which has no
  compiled locales and no `localedef`, so `LC_ALL=C.UTF-8` fails too.
- **What we did:** the smoke imports the modules the commands run, with the python3 they start
  with, and checks the version.
- **What would prevent it:** a `C.UTF-8` locale in the smoke's sandbox, as every system has one.
- **Belongs in:** the builder's smoke runner.
- **Status:** open.

### A project whose default groups are all of them
- **Seen in:** ansible-lint 26.11.1, whose pyproject.toml has `default-groups = "all"` under
  `[tool.uv]`, with docs, lint, test and packaging groups beside `dev`.
- **What happened:** the python style fetches only what the project needs, but its
  `uv export --no-dev` drops only `dev`, so the export asked for argcomplete and the other groups'
  packages, which weren't fetched: "argcomplete was not found in the provided package locations".
- **What would prevent it:** the style exporting with `--no-default-groups`, which matches what
  it fetches.
- **Belongs in:** the python style.
- **Status:** the style exports with `--no-default-groups` now, and ansible-lint builds. It's still
  left out: it runs `ansible` from the `PATH`, and its lock pins ansible-core 2.16 where grapes has
  2.22, so it needs a decision on which ansible-core it checks against.

### A version smoke that passed on `(devel)`
- **Seen in:** golangci-lint, which reads its version from the build information unless its date
  is set too, so `version` said `(devel)` despite `-X main.version`. The smoke passed. swag says
  1.16.4 as 1.16.6, upstream's own slip.
- **What we did:** the recipe sets the date as well, and its smoke greps for `{version}`.
- **What would prevent it:** wrath warning when a `--version` or `version` smoke prints no
  `{version}`.
- **Belongs in:** wrath.
- **Status:** fixed in the recipe.

### Node, Python 3.15, fennel, mdbook and zola built twice come out different
- **Seen in:** `wrath dev repro` of node 22.24.0 and 24.24.0, built from source, where `bin/node`
  differs in most of its bytes, and of python3 3.15.3, where six `.pyc` files differ in size
  (`webbrowser` and a profiler test). go 1.26 and python3 3.12 and 3.14 reproduce. Of the 60
  tools added the same night, 57 reproduce: fennel, mdbook and zola didn't.
- **What happened:** mdbook and zola each take a crate whose build script writes Rust code by
  walking a `HashMap`, which Rust seeds anew in every process, so the code, and the program, come
  out in another order each time: `font-awesome-as-a-crate` (and its `read_dir`, whose order is
  the filesystem's) and `minify-html-common`. fennel was 1.0.0, whose compiler writes pattern
  checks in Lua's table order; 1.6.1 doesn't. Node and Python 3.15 aren't looked into yet; for
  node the V8 snapshot `mksnapshot` writes is the first suspect, for Python 3.15 how
  `compileall` marshals those modules.
- **The fix:** the cargo style's `ORDERED` table makes each such crate's vendored copy keep one
  order, for every recipe whose lock names it; fennel moved to 1.6.1. All three reproduce now.
- **What would prevent it:** the ratchet, which builds changed recipes twice before they land.
- **Belongs in:** grapes' cargo style, per crate; node and Python 3.15 in their recipes.
- **Status:** fixed for fennel, mdbook and zola; open for node and Python 3.15.

### Libraries that carry python, and a whole system, to every program using them
- **Seen in:** `wrath build firefox chromium --check`, whose closures held python3 (74 MiB) through
  glib, and logs/whole.txt, where glib, gtk3, gtk4, gstreamer, gegl, libqalculate and groff stayed
  whole because a file "names its path with the name after the hash cut apart".
- **What happened:** gcc copies a constant path, such as glib's charset.alias or gstreamer's
  `lib`, in overlapping 16-byte pieces, so the package's own path is in the library as
  `…-gstreamer-amer-1.28.9/lib`. The splitter couldn't tell what it named and kept the package
  whole, and a whole glib keeps `glib-mkenums` and the other python scripts beside its library.
- **The fix:** the splitter reads such a path back when one overlap explains it, and the reference
  scanner drops the repeat, so gstreamer splits. glib's piece ends in code, so its recipe moves the
  charset.alias directory, which glibc has no use for, out of the package.
- **What would prevent it:** `--check`'s "runs with", which shows what a package's closure holds.
- **Belongs in:** wrath; glib's recipe.
- **Status:** fixed for glib and gstreamer. gtk3 names its bare prefix, and systemd's libraries its
  unit directories, so both stay whole for now.

### Programs that run what the build found, by the build's path
- **Seen in:** the first full `wrath build --all --check`. flex and bison failed their smoke
  tests ("exec of /usr/bin/m4 failed"). python3 3.14 and 3.15, qt6-base and emacs took in the
  seed, 322 MiB.
- **What happened:** configure looks programs up on the build's path and writes what it finds
  into what it installs. flex and bison found m4 in the view's `/usr/bin`, which a machine doesn't
  have. python3 3.14 recorded `CXX` as the compiler wrapper's full path, qt6-base its compilers in
  `qt.toolchain.cmake`, and emacs the build's path in its dump. The wrapper only builds, and it's
  linked against the seed.
- **The fix:** flex and bison are given m4 from the store (`M4=$WRATH_DEP_m4_final/bin/m4`).
  Fixup turns a compiler recorded through the wrapper into its bare name, and any other mention
  of the wrapper into a path that names nothing.
- **What would prevent it:** `--check`'s smoke tests run outside the build's view, and "runs
  with" fails a package that refers to the seed.
- **Belongs in:** wrath for the wrapper; the recipes for programs that run others.
- **Status:** fixed.

### Test suites that check what the build fixes on purpose
- **Seen in:** the full `wrath build --all --check`. perl failed `op/each.t` and `run/runenv.t`,
  python3 3.12 its sqlite tests.
- **What happened:** every build runs with `PERL_HASH_SEED=0` so its output comes out the same,
  and perl's own tests check that hashes are ordered at random. python3 is built without its test
  modules, and 3.12's sqlite tests import `_testcapi`, one of them.
- **The fix:** perl's check runs its tests without the seed variables, and 3.12's check leaves
  out `test_sqlite3`; its smoke command still imports `sqlite3`.
- **What would prevent it:** checks running without the variables that only make builds
  reproducible. That changes how every step runs, so it waits for a rebuild anyway.
- **Belongs in:** the recipes for now, wrath later.
- **Status:** fixed in the recipes.

### Checks that assume a desktop, a daemon or the build's own names
- **Seen in:** the full `wrath build --all --check`, after the seed leaks were gone.
- **What happened:** pcre2's grep tests run `/bin/echo`, which the view has only in `/usr/bin`.
  e2fsprogs' tests write to `$OUT`, which every build sets to the package. glib's need time
  zones, a machine id and an X server. Slack and Mattermost start Chromium's sandbox before they
  read `--version`, sudo refuses to start without new privileges, and `upower --version` asks
  the daemon. texinfo 7.2 writes `! $file eq ''`, which perl 5.42 warns about, and its tests
  compare the warnings.
- **The fix:** pcre2's check points the tests at `/usr/bin/echo`, e2fsprogs' runs without
  `OUT`, glib's leaves out the three tests. The Electron apps' smoke commands have the loader
  list their libraries, which runs nothing, sudo's runs `visudo` and upower's the daemon's
  `--help`. texinfo's source is fixed before it's
  built. kbd runs its unit tests without valgrind, which has no recipe, and leaves out the
  loadkeys tests that need a console; util-linux leaves out tests the sandbox stops. acl leaves
  out three tests that give another user access: a build's user namespace maps only root and
  build, so the kernel refuses the ACL. libtool leaves out 72, 119 and 172, which need the static
  libraries it's built without.
- **What would prevent it:** a build variable with a name of wrath's own, such as `WRATH_OUT`,
  that no build system uses already.
- **Belongs in:** the recipes; wrath for the variable's name.
- **Status:** fixed.

### Modules built outside the kernel that never load
- **Seen in:** the ZFS scenarios, once the kernel had BTF turned on for Kubernetes' networking.
- **What happened:** `linux-dev` copies the kernel's configuration and runs `make olddefconfig`,
  without pahole, which the kernel builds with. Kconfig quietly dropped `DEBUG_INFO_BTF`, which
  takes 24 bytes out of `struct module`, so zfs, drbd and nvidia's modules were built for a
  layout the kernel doesn't have. Loading them failed with "Invalid relocation target, existing
  value is nonzero" and `Exec format error`.
- **The fix:** `linux-dev` takes the tools `linux` builds with, and fails when its configuration
  comes out different from the kernel's.
- **What would prevent it:** a build that prepares from another's configuration checking it came
  out the same, which `linux-dev` does now; and a module built against it checked against one
  the kernel built. `linux-dev` builds a tiny module and compares where its init and exit
  functions sit in `struct module`, and its vermagic, with the kernel's dummy driver. The size
  of the struct alone doesn't do: it's padded, and 24 bytes less came out the same size.
- **Belongs in:** the recipes.
- **Status:** fixed, and both checks are in `linux-dev`, so every module package is covered.

### Proc macros that generate code in a hash map's order
- **Seen in:** wrath itself, on a three-node lab. A machine upgrading itself built the same
  pinned wrath as the laptop that had applied to it, with the same sources, and got a different
  `bin/wrath`. The switch then restarted every unit that runs wrath, Kubernetes' included.
- **What happened:** `i18n-embed-fl` 0.9, which age 0.11 uses, keeps a `fl!` call's arguments in
  a `HashMap` and generates their inserts in its order, which is random in every compile. In
  age's `EncryptError` display two arguments came out swapped; the rest of the binary matched.
- **The fix:** wrath patches it with 0.10.1's change (a `Vec`, sorted by name) until age moves
  to 0.10. Six rebuilds of age gave two different outputs before, and one after.
- **What would prevent it:** `wrath dev repro` building more than twice: with one call site the
  two builds match half the time, and an unpatched run did. Run it on wrath and Rust packages
  with proc macros as part of releasing; and builds of the same key compared across machines,
  which a cache that receives a build it already has can do.
- **Belongs in:** wrath, and the release checks.
- **Status:** fixed in wrath; the release check isn't there yet.
