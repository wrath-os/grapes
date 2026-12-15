# Programs a configuration writes settings for without a module of their own (decision 0027): for
# each, the files it reads, by the option they're set under. `file` is where a user's goes, under
# ~/.config. `system`, when the program reads one, is where the system-wide one goes; a program
# without it takes settings only for users, and one with no `file` only for the system. A program
# with a module of its own, such as git, isn't here: the module owns its files.
#
# A format is "toml", "json" or "kdl", as `formats` writes them, "ini", or "flags" for a program
# that reads its command line arguments from a file. `reload`, when a running program can be told
# to read its file again, is what `ctx.file` takes for it, for the file in a home.

SETTINGS = {
    "alacritty": {
        "settings": {
            "file": "alacritty/alacritty.toml",
            "system": "/etc/xdg/alacritty/alacritty.toml",
            "format": "toml",
        },
    },
    # Its arguments, as bat reads them from its config file: `theme = "ansi"` is `--theme=ansi`.
    "bat": {
        "settings": {"file": "bat/config", "format": "flags"},
    },
    "direnv": {
        "settings": {"file": "direnv/direnv.toml", "format": "toml"},
    },
    "fuzzel": {
        "settings": {
            "file": "fuzzel/fuzzel.ini",
            "system": "/etc/xdg/fuzzel/fuzzel.ini",
            "format": "ini",
        },
    },
    # gh reads YAML, which JSON is. Its login stays in `hosts.yml`, which gh writes itself.
    "gh": {
        "settings": {"file": "gh/config.yml", "format": "json"},
    },
    "helix": {
        # A running helix reads its settings again on SIGUSR1.
        "settings": {
            "file": "helix/config.toml",
            "format": "toml",
            "reload": {"signal": "USR1", "program": "hx"},
        },
        "languages": {"file": "helix/languages.toml", "format": "toml"},
    },
    # niri's KDL: `true` is a flag and `false` leaves a node out, so a value zellij wants as
    # `false` is written as an argument, `pane_frames = [false]`.
    "zellij": {
        "settings": {"file": "zellij/config.kdl", "format": "kdl"},
    },
    # Chromium's enterprise policies: `policies` it enforces, `recommended` it starts from and
    # lets each user change. It has no file of settings a user could own.
    "chromium": {
        "policies": {
            "system": "/etc/chromium/policies/managed/wrath.json",
            "format": "json",
        },
        "recommended": {
            "system": "/etc/chromium/policies/recommended/wrath.json",
            "format": "json",
        },
    },
}
