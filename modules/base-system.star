# The base of a system: the programs every system has, how systemd finds
# them, and consoles to log in on.

SYSTEM = "/run/system"
LOCALES = "system-locales"
CERTIFICATES = "/etc/ssl/certs/ca-certificates.crt"
JOURNAL_DIR_CONF = "/etc/tmpfiles.d/journal.conf"
# What programs call the protocols IP carries, with their numbers.
PROTOCOLS = {
    "ip": 0,
    "icmp": 1,
    "igmp": 2,
    "ipencap": 4,
    "tcp": 6,
    "udp": 17,
    "dccp": 33,
    "ipv6": 41,
    "ipv6-route": 43,
    "ipv6-frag": 44,
    "gre": 47,
    "esp": 50,
    "ah": 51,
    "ipv6-icmp": 58,
    "ipv6-nonxt": 59,
    "ipv6-opts": 60,
    "ospf": 89,
    "pim": 103,
    "ipcomp": 108,
    "vrrp": 112,
    "l2tp": 115,
    "sctp": 132,
    "udplite": 136,
    "mpls-in-ip": 137,
}

PACKAGES = [
    "bash",
    "bc",
    "bubblewrap",
    # What tar opens a .tar.bz2 with, as a build's sources do.
    "bzip2",
    "ca-certificates",
    "coreutils",
    "diffutils",
    "findutils",
    "gawk",
    # getent, ldd, locale and iconv.
    "glibc",
    "grep",
    "gzip",
    "hostname",
    "sed",
    "tar",
    "xz",
    # What builds here keep of what they made, for fix-ups to run again on.
    "zstd",
    "iproute2",
    "iputils",
    "kmod",
    "less",
    "openssh",
    "procps",
    "shadow",
    "util-linux",
]

# What people expect at a prompt beyond the base: on unless `system.tools` is off, as on a machine
# kept to the least it runs.
TOOLS = [
    "curl",
    "file",
    "lsof",
    "man-db",
    "pciutils",
    "psmisc",
    "rsync",
    "strace",
    "unzip",
    "usbutils",
    "which",
    "zip",
]

def getty(ctx: Context, unit: str, args: str) -> None:
    ctx.unit(unit + ".d/wrath.conf", {
        "Service": {
            "ExecStart": [
                "",
                "-agetty --login-program %s/bin/login %s - ${TERM}" % (SYSTEM, args),
            ],
        },
    })

# What `system.formats` sets: dates and times, numbers, money, paper size and units.
FORMATS = ["LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_PAPER", "LC_MEASUREMENT"]

def locale_variables(ctx: Context) -> list[tuple[str, ...]]:
    """The variables that select the machine's language and formats."""
    locale = ctx.read("system.locale")
    variables = [("LANG", locale)]
    format_locale = ctx.read("system.formats")
    if format_locale and format_locale != locale:
        variables += [(name, format_locale) for name in FORMATS]
    return variables

def locale_environment(ctx: Context) -> list[tuple[str, ...]]:
    """The locale variables, with the locales they name built when they're needed."""
    variables = locale_variables(ctx)
    built = []
    for _, locale in variables:
        if locale == "C.UTF-8":
            continue
        entry = "%s/%s" % (locale, locale.partition(".")[2] or "ISO-8859-1")
        if entry not in built:
            built.append(entry)
    if built:
        ctx.build(LOCALES, package = "locales", options = {"locales": built})
        ctx.package(LOCALES)
    return variables

def os_release(ctx: Context) -> None:
    """/etc/os-release, which says what the system is called: in the boot menu, to programs that
    check, and to people asking."""
    name = ctx.read("system.name")
    id = ctx.read("system.id")
    plain = id.replace("-", "").replace("_", "").replace(".", "")
    if not plain.isalnum() or id.lower() != id:
        ctx.error("system.id", "an id is lowercase letters, digits, `-`, `_` and `.`")
    if '"' in name or "\\" in name or "\n" in name:
        ctx.error("system.name", "a name can't have quotes, backslashes or line breaks in it")
    ctx.file("/etc/os-release", lines([
        'NAME="%s"' % name,
        "ID=" + id,
        'PRETTY_NAME="%s"' % name,
    ]))

def render(ctx: Context) -> None:
    for package in PACKAGES:
        ctx.package(package)
    if ctx.read("system.tools"):
        for package in TOOLS:
            ctx.package(package)
    os_release(ctx)
    # device-mapper's udev rules, which tools such as cryptsetup wait on.
    ctx.service_package("device-mapper")

    # Services find the system's programs, as a login shell does.
    path = "PATH=/run/wrath/wrappers/bin:%s/bin" % SYSTEM
    locales = locale_environment(ctx)
    ctx.file("/etc/systemd/system.conf.d/wrath.conf", formats.systemd({
        "Manager": {
            "ManagerEnvironment": path,
            "DefaultEnvironment": [path, "SSL_CERT_FILE=" + CERTIFICATES] +
                                  ["%s=%s" % item for item in locales],
        },
    }))
    ctx.file("/etc/locale.conf", lines(["%s=%s" % item for item in locale_variables(ctx)]))
    keymap = ctx.read("system.keymap")
    if keymap:
        ctx.file("/etc/vconsole.conf", "KEYMAP=%s\n" % keymap)
        ctx.restart("systemd-vconsole-setup.service", on = ["/etc/vconsole.conf"])
    # Nothing is enabled behind the configuration's back, on a first boot or any other.
    ctx.file("/etc/systemd/system-preset/00-wrath.preset", "ignore *\n")
    # The kernel loads the modules it needs with this. The kernel's addresses and its log stay
    # with root, which keeps them from an attack's first steps, and its compiled BPF is hardened.
    # `kernel.sysctl` sets any of these otherwise.
    ctx.file("/etc/sysctl.d/50-wrath.conf", lines([
        "kernel.modprobe = %s/bin/modprobe" % SYSTEM,
        "kernel.kptr_restrict = 1",
        "kernel.dmesg_restrict = 1",
        "net.core.bpf_jit_harden = 2",
    ]))
    ctx.unit("modprobe@.service.d/wrath.conf", {
        "Service": {"ExecSearchPath": SYSTEM + "/bin"},
    })
    # Device nodes for modules not loaded yet, such as /dev/btrfs-control, from the list the
    # booted kernel's modules come with.
    ctx.unit("kmod-static-nodes.service.d/wrath.conf", {
        "Unit": {
            "ConditionFileNotEmpty": [
                "",
                "/run/system-booted/kernel-modules/lib/modules/%v/modules.devname",
            ],
        },
    })

    # Certificate authorities where programs look for them: Debian's and Arch's path, which curl,
    # wget and Go use, the shorter one some others use, and Fedora's, for programs built there.
    # OpenSSL's own directory is in its package, so it's pointed at them too.
    certificates = SYSTEM + "/share/ca-certificates/ca-certificates.crt"
    ctx.file("/etc/tmpfiles.d/ca-certificates.conf", lines([
        "L+ %s - - - - %s" % (path, certificates)
        for path in [CERTIFICATES, "/etc/ssl/cert.pem", "/etc/pki/tls/certs/ca-bundle.crt"]
    ]))

    # The journal on disk, where it lasts across boots and journald keeps each user's messages in
    # a file of their own, which `journalctl --user` reads. Without the directory, journald keeps
    # everything in memory.
    if ctx.read("journal.persistent"):
        # Without copy-on-write, which btrfs would otherwise do on every write to a journal file.
        ctx.file(JOURNAL_DIR_CONF, lines([
            "d /var/log/journal 2755 root systemd-journal - -",
            "h /var/log/journal - - - - +C",
        ]))
        ctx.restart("systemd-journal-flush.service", on = [JOURNAL_DIR_CONF])
        # The journal moves to disk before tmpfiles runs at boot, so the directory is made first.
        ctx.unit("journal-directory.service", {
            "Unit": {
                "Description": "The journal's directory on disk",
                "DefaultDependencies": "no",
                "After": "systemd-remount-fs.service",
                "Before": "systemd-journal-flush.service",
                "RequiresMountsFor": "/var/log",
            },
            "Service": {
                "Type": "oneshot",
                "ExecStart": SYSTEM + "/systemd/bin/systemd-tmpfiles --create " + JOURNAL_DIR_CONF,
            },
            "Install": {"WantedBy": "systemd-journal-flush.service"},
        })

    hosts = [("127.0.0.1", ["localhost"]), ("::1", ["localhost"])]
    hosts += sorted(ctx.read("networking.hosts").items())
    ctx.file("/etc/hosts", "".join([
        "%s %s\n" % (address, " ".join(names))
        for address, names in hosts
    ]))
    # nft writes a protocol's number where it finds no name, and kube-proxy, which reads what nft
    # writes, then takes its own rules for someone else's.
    ctx.file("/etc/protocols", lines([
        "%s %d %s" % (name, number, name.upper())
        for name, number in PROTOCOLS.items()
    ]))
    # With avahi, `.local` names are asked over mDNS, and one it doesn't find isn't asked of DNS.
    mdns = ["mdns_minimal", "[NOTFOUND=return]"] if ctx.read("services.avahi.enable") else []
    ctx.file("/etc/nsswitch.conf", lines([
        "passwd: files systemd",
        "group: files systemd",
        "shadow: files",
        " ".join(["hosts: files myhostname"] + mdns + ["dns"]),
    ]))
    # Login shells, and the service managers of users' sessions, find the system's programs and
    # what they ship, such as D-Bus services and desktop files.
    environment = [
        # A home of the user's own comes before what the system gives them.
        ("PATH", "/run/wrath/wrappers/bin:${HOME}/.local/state/wrath/home/current/bin:" +
                 "%s/users/${USER}/bin:%s/bin" % (SYSTEM, SYSTEM)),
        ("XDG_DATA_DIRS", SYSTEM + "/share"),
        ("XDG_CONFIG_DIRS", "/etc/xdg"),
        # GLib programs find modules such as dconf's, which keeps their settings.
        ("GIO_EXTRA_MODULES", SYSTEM + "/lib/gio/modules"),
        ("SSL_CERT_FILE", CERTIFICATES),
    ] + locales
    ctx.file(
        "/etc/profile",
        "".join(["export %s=%s\n" % (name, value) for name, value in environment]) +
        # What a user's `environment` sets, for login shells; systemd reads environment.d itself.
        "if [ -r \"$HOME/.config/wrath/session.sh\" ]; then\n" +
        "  . \"$HOME/.config/wrath/session.sh\"\n" +
        "fi\n" +
        # An interactive bash loads a wrath project's environment at each prompt.
        "case \"${BASH_VERSION:-}:$-\" in\n" +
        "  ?*:*i*) eval \"$(wrath shell --hook bash)\" ;;\n" +
        "esac\n",
        next_login = True,
    )
    ctx.file(
        "/etc/pam/environment",
        "".join([
            "%s DEFAULT=%s\n" % (
                name,
                value.replace("${USER}", "@{PAM_USER}").replace("${HOME}", "@{HOME}"),
            )
            for name, value in environment
        ]),
        next_login = True,
    )
    ctx.file(
        "/etc/environment.d/10-wrath.conf",
        "".join(["%s=%s\n" % (name, value) for name, value in environment]),
        next_login = True,
    )

    # Only on the screen's consoles: the serial one stays a login, as anything can be wired to it.
    autologin = ctx.read("system.console_autologin")
    console = "--noreset --noclear"
    if autologin:
        console += " --autologin " + autologin
    getty(ctx, "getty@.service", console)
    getty(ctx, "serial-getty@.service", "--noreset --noclear --keep-baud 115200,57600,38400,9600")

module(
    name = "base-system",
    options = {
        "system.locale": option(
            types.str,
            default = "C.UTF-8",
            doc = "The machine's language, and its formats unless `system.formats` says " +
                  "otherwise, such as `en_US.UTF-8`.",
        ),
        "system.formats": option(
            types.str,
            optional = True,
            doc = "The locale for dates and times, numbers, money, paper size and units, when " +
                  "they differ from the language's, such as `sv_SE.UTF-8` for Swedish formats " +
                  "in English.",
        ),
        "system.keymap": option(
            types.str,
            optional = True,
            doc = "The keyboard layout on the console, such as `sv-latin1`.",
        ),
        "system.console_autologin": option(
            types.str,
            optional = True,
            doc = "A user logged in without a password on the screen's consoles, such as `root` on " +
                  "an installer. Anyone at the machine gets that user, so leave it unset elsewhere.",
        ),
        "system.tools": option(
            types.bool,
            default = True,
            doc = "Tools people expect at a prompt, such as `file`, `curl`, `lsof`, `strace` and " +
                  "`man`. Turn it off for a machine kept to the least it runs.",
        ),
        "journal.persistent": option(
            types.bool,
            default = True,
            doc = "Keep the journal on disk, across boots, rather than in memory.",
        ),
        "system.name": option(
            types.str,
            default = "wrath",
            doc = "What the system calls itself, in the boot menu and `/etc/os-release`.",
        ),
        "system.id": option(
            types.str,
            default = "wrath",
            doc = "The system's id in `/etc/os-release`, lowercase, such as `acme`.",
        ),
        "networking.hosts": option(
            types.map(types.list(types.str)),
            doc = "Names for addresses, by address, as `/etc/hosts` lists them, such as " +
                  "`\"fd00::2000\" = [\"api.cluster.internal\"]`. The machine's own name " +
                  "always resolves, without being listed.",
        ),
    },
    render = render,
)
