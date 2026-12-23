# Where machines running this configuration upgrade from, and upgrading from there on a timer.
# wrath reads `updates.from` from the running system: `wrath apply` with no configuration given
# fetches the newest commit there.

load("lib/durations.star", "seconds")
load("lib/signers.star", "check_signers")

SCHEMES = ["github:", "https://", "path:"]

# Times of `updates.automatic` too far apart to spread anything by.
SELDOM = ["daily", "weekly", "monthly", "quarterly", "semiannually", "yearly", "annually"]

def own_checks(ctx: Context) -> None:
    """The checks in `updates.checks`, as one command, and a guard that asks it before a reboot."""
    checks = ctx.read("updates.checks")
    if not checks:
        return
    for name, check in sorted(checks.items()):
        path = "updates.checks." + name
        if not name.replace("-", "").isalnum():
            ctx.error(path, "a check's name is letters, digits and `-`")
        within = seconds(ctx, path + ".within", check["within"])
        # A file for each, so the plan names it.
        ctx.file(
            "/etc/wrath/update-checks/%s.json" % name,
            formats.json(check | {"seconds": within}),
        )
    ctx.command(
        "updates check",
        run = "updates/check.sh",
        uses = ["coreutils", "jq", "sed"],
        root = True,
        doc = "Show how each check in `updates.checks` does now.",
    )
    # A Kubernetes node asks them in its own guard: once it has its turn, and before its pods
    # move, which can itself be what a check waits for.
    if not ctx.read("services.kubernetes.enable"):
        ctx.guard([], before = "updates check")

def goes_first(ctx: Context) -> None:
    """A machine with `updates.soak` runs each release that long before it calls it good."""
    soak = ctx.read("updates.soak")
    if not soak:
        return
    if not soak.strip("0secminhd"):
        ctx.error("updates.soak", "a time longer than nothing, such as `2h`")
    seconds(ctx, "updates.soak", soak)
    if not ctx.read("updates.signed_by"):
        ctx.error("updates.soak", "releases are followed once `updates.signed_by` lists keys")
    elif not ctx.read("updates.automatic"):
        ctx.error("updates.soak", "the machine looks how a release does each `updates.automatic`")
    ctx.command(
        "updates health",
        run = "updates/health.sh",
        uses = ["coreutils", "systemd"],
        root = True,
        doc = "Say whether this machine is well, as it has to be before a release is good here.",
    )

def goes_later(ctx: Context) -> None:
    """What a machine with `updates.after` needs to ask the machines it waits for."""
    over = ctx.read("updates.over")
    if over:
        if not over.strip("0secminhd"):
            ctx.error("updates.over", "a time longer than nothing, such as `6h`")
        seconds(ctx, "updates.over", over)
    if not ctx.read("updates.after"):
        if over:
            ctx.error("updates.over", "it spreads machines that wait for those in `updates.after`")
        return
    when = ctx.read("updates.automatic")
    if over and when in SELDOM:
        ctx.warn(
            "updates.over",
            "the machine looks for releases " + when + " only, so it takes them then; `hourly` " +
            "or more often spreads them",
        )
    if not ctx.read("updates.signed_by"):
        ctx.error("updates.after", "releases are followed once `updates.signed_by` lists keys")
    elif not ctx.read("services.starmole.enable"):
        ctx.error("updates.after", "it asks those machines over starmole, which isn't enabled")


def render(ctx: Context) -> None:
    own_checks(ctx)
    goes_first(ctx)
    goes_later(ctx)
    source = ctx.read("updates.from")
    if source and not any([source.startswith(scheme) for scheme in SCHEMES]):
        ctx.error(
            "updates.from",
            "machines upgrade from `github:owner/repo//dir`, an `https://` archive or `path:DIR`",
        )
    signed_by = ctx.read("updates.signed_by")
    if signed_by and not source:
        ctx.error("updates.signed_by", "following releases needs `updates.from` to follow")
    check_signers(ctx, "updates.signed_by", signed_by, "releases")
    signatures = ctx.read("updates.signatures")
    if signed_by and (signatures < 1 or signatures > len(signed_by)):
        ctx.error(
            "updates.signatures",
            "%d signatures can't come from the %d keys `updates.signed_by` lists" % (
                signatures,
                len(signed_by),
            ),
        )
    halted_by = ctx.read("updates.halted_by")
    if halted_by and not signed_by:
        ctx.error("updates.halted_by", "releases are followed once `updates.signed_by` lists keys")
    check_signers(ctx, "updates.halted_by", halted_by, "halts")
    releases = ctx.read("updates.releases")
    if releases and not signed_by:
        ctx.error("updates.releases", "releases are followed once `updates.signed_by` lists keys")
    if releases and not any([releases.startswith(scheme) for scheme in ["github:", "path:"]]):
        ctx.error(
            "updates.releases",
            "releases are kept at `github:owner/repo/branch` or `path:DIR`",
        )
    when = ctx.read("updates.automatic")
    if not when:
        return
    if not source:
        ctx.error("updates.automatic", "upgrading on its own needs `updates.from` to upgrade from")
        return
    service = {
        "Unit": {
            "Description": "Upgrade from " + source,
            "Wants": ["network-online.target"],
            "After": ["network-online.target"],
            # What notifiers hang on (`[notify]`).
            "OnFailure": ["wrath-upgrade-failed.target"],
        },
        "Service": {
            "Type": "oneshot",
            # The running system's own wrath, which a switch moves on with it.
            "ExecStart": "/run/system/bin/wrath apply --automatic",
            # What it ends with when a module's guard says not to go on yet. Going straight to
            # the next try, it hasn't failed in between.
            "RestartForceExitStatus": 75,
            "RestartSec": "2min",
            "RestartMode": "direct",
            # What it builds waits for what the machine is for.
            "CPUWeight": 20,
            "IOWeight": 20,
        },
    }
    if ctx.read("updates.clean"):
        # Once it worked, what only old generations used goes, so a machine that upgrades on
        # its own doesn't fill its disk.
        service["Service"]["ExecStartPost"] = "/run/system/bin/wrath clean --yes --keep %d" % (
            ctx.read("updates.keep"),
        )
    ctx.unit("wrath-upgrade.service", service)
    ctx.unit("wrath-upgrade-failed.target", {
        "Unit": {"Description": "An automatic upgrade failed"},
    })
    ctx.unit("wrath-upgrade.timer", {
        "Unit": {"Description": "Upgrade from " + source + " " + when},
        "Timer": {
            "OnCalendar": when,
            # Machines on one repository don't all fetch at once, and each keeps its own time.
            "RandomizedDelaySec": "1h",
            "FixedRandomDelay": True,
            # A machine that was off at the time upgrades when it's back.
            "Persistent": True,
        },
        "Install": {"WantedBy": ["timers.target"]},
    })

module(
    name = "updates",
    options = {
        "updates.from": option(
            types.str,
            optional = True,
            doc = "Where machines running this configuration upgrade from, such as " +
                  "`github:owner/repo//dir`. `wrath apply` with no configuration given " +
                  "fetches the newest commit there.",
        ),
        "updates.automatic": option(
            types.str,
            optional = True,
            doc = "When to upgrade from `updates.from` on its own, as a systemd calendar time " +
                  "such as `daily`, spread over an hour so machines don't all fetch at once.",
        ),
        "updates.switch": option(
            types.one_of(["auto", "now", "boot"]),
            default = "auto",
            doc = "What an automatic upgrade does: `now` switches, `boot` makes it the " +
                  "system booted next, and `auto` switches when every change takes effect " +
                  "live or at the next login, and otherwise waits for the next boot.",
        ),
        "updates.reboot": option(
            types.bool,
            default = False,
            doc = "Whether the machine reboots when an automatic upgrade has changes that wait " +
                  "for a boot. Modules with a say in it, such as Kubernetes, have it first.",
        ),
        "updates.soak": option(
            types.str,
            optional = True,
            doc = "For machines that go first: how long a release has to run here, with " +
                  "no failed unit and everything well, before it's good, such as `2h` or " +
                  "`1d`. Until then the machine takes no newer one, unless something is wrong. A reboot starts the " +
                  "time over. `wrath status` says how it's going, and so does the agent to " +
                  "those allowed `get:release`.",
        ),
        "updates.after": option(
            types.set(types.str),
            default = [],
            doc = "Machines that go first, by name, such as `[\"test-1\", \"test-2\"]`. This one " +
                  "takes a release on its own once more than half of them answer and none that " +
                  "does says it isn't good. They need `updates.soak`, and `get:release` in " +
                  "`agent.allow` for this machine. An urgent release doesn't wait.",
        ),
        "updates.over": option(
            types.str,
            optional = True,
            doc = "How long to spread the machines with `updates.after` over, such as `6h`, from " +
                  "when the last of those that go first called a release good. Each has a place of " +
                  "its own in that time, another one for each release. An urgent release goes to " +
                  "all of them at once.",
        ),
        "updates.checks": option(
            types.map(types.record(
                run = option(
                    types.str,
                    required = True,
                    doc = "A shell command, run as root with the new system's programs. It exits " +
                          "with 0 to go on, 75 for not yet and anything else for no, and the " +
                          "last line it prints says why. It may run many times, so it should " +
                          "change nothing. One that takes over a minute counts as not yet.",
                ),
                within = option(
                    types.str,
                    default = "30min",
                    doc = "How long it may say not yet before the upgrade fails, such as `30min` " +
                          "or `2h`. The next upgrade asks again.",
                ),
            )),
            doc = "Checks of your own, by name, that have to pass before the machine reboots for " +
                  "an automatic upgrade. A Kubernetes node also asks them before it restarts " +
                  "its parts, once it's its turn.",
        ),
        "updates.token": option(
            types.path,
            optional = True,
            runtime = True,
            doc = "A GitHub token that can read `updates.from`, and the private sources its " +
                  "lock pins, such as `{ secret = \"github-token\" }`. Without it, upgrades " +
                  "use `GH_TOKEN` or the token `gh` is logged in with.",
        ),
        "updates.clean": option(
            types.bool,
            default = True,
            doc = "Whether an automatic upgrade that worked then removes older generations, " +
                  "keeping `updates.keep`, and what only they used, as `wrath clean` does.",
        ),
        "updates.keep": option(
            types.int,
            default = 3,
            doc = "How many generations before the current one an automatic upgrade keeps " +
                  "when it cleans.",
        ),
        "updates.signed_by": option(
            types.list(types.str),
            default = [],
            doc = "SSH keys that sign releases this machine follows, as `ssh-ed25519 AAAA...` " +
                  "lines. With any listed, the machine applies only releases signed by " +
                  "`updates.signatures` of them, instead of the newest commit.",
        ),
        "updates.signatures": option(
            types.int,
            default = 1,
            doc = "How many of the keys in `updates.signed_by` must sign a release before " +
                  "this machine applies it. Roles can differ: test machines may take what CI " +
                  "signed, production what a person signed too.",
        ),
        "updates.halted_by": option(
            types.list(types.str),
            default = [],
            doc = "SSH keys that halt releases, as `ssh-ed25519 AAAA...` lines: this machine " +
                  "passes over a release one of them halted. Those in `updates.signed_by` can " +
                  "too. These sign nothing else, so they suit people on call and monitoring.",
        ),
        "updates.releases": option(
            types.str,
            optional = True,
            doc = "Where releases are kept, when not on the `wrath-releases` branch of the " +
                  "GitHub repository `updates.from` names: `github:owner/repo/branch` or " +
                  "`path:DIR`.",
        ),
        "updates.release_warn": option(
            types.int,
            default = 30,
            doc = "After how many days without a new release a machine says so at login, " +
                  "since where releases are kept may be holding them back.",
        ),
        "updates.build": option(
            types.bool,
            default = True,
            doc = "Whether an automatic upgrade builds what no cache has. With `false` it " +
                  "waits, and upgrades once a cache has everything, which suits a machine " +
                  "that builds slowly or can't build at all.",
        ),
    },
    render = render,
    configurations = ["system"],
)
