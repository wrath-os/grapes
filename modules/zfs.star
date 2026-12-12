# ZFS: its kernel module, built for the system's kernel, and its tools. Pools on the machine's
# disks are imported and their filesystems mounted at boot; each pool in `pools` is scrubbed and
# trimmed on a schedule.

PERIODS = ["weekly", "monthly", "off"]

def render(ctx: Context) -> None:
    cfg = ctx.read("zfs")
    ctx.set("kernel.module_packages", ["zfs-kmod"])
    ctx.set("kernel.modules", ["zfs"])
    ctx.service_package("zfs")
    for unit in ["zfs-import-scan.service", "zfs-mount.service", "zfs-import.target",
                 "zfs.target", "zfs-volume-wait.service", "zfs-volumes.target"]:
        ctx.enable(unit)
    for pool in sorted(cfg["pools"]):
        for job in ["scrub", "trim"]:
            if cfg[job] != "off":
                ctx.enable("zfs-%s-%s@%s.timer" % (job, cfg[job], pool))

module(
    name = "zfs",
    options = {
        "zfs": types.record(
            pools = option(
                types.set(types.str),
                doc = "Pools to scrub and trim, by name. Every pool found is imported either way.",
            ),
            scrub = option(
                types.one_of(PERIODS),
                default = "monthly",
                doc = "How often each pool is read through and checked against its checksums.",
            ),
            trim = option(
                types.one_of(PERIODS),
                default = "weekly",
                doc = "How often each pool tells its SSDs which blocks are free.",
            ),
        ),
    },
    enable = False,
    render = render,
)
