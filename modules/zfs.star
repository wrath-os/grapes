# ZFS: its kernel module, built for the system's kernel, and its tools. Pools on the machine's
# disks are imported and their filesystems mounted at boot; each pool in `pools` is scrubbed and
# trimmed on a schedule. ZED watches the pools: a disk that fails or goes missing is logged, and
# starts wrath-disk-failed.target, which `notify` sends on.

PERIODS = ["weekly", "monthly", "off"]

def render(ctx: Context) -> None:
    cfg = ctx.read("zfs")
    ctx.set("kernel.module_packages", ["zfs-kmod"])
    ctx.set("kernel.modules", ["zfs"])
    ctx.service_package("zfs")
    for unit in ["zfs-import-scan.service", "zfs-mount.service", "zfs-import.target",
                 "zfs.target", "zfs-volume-wait.service", "zfs-volumes.target",
                 "zfs-zed.service"]:
        ctx.enable(unit)
    ctx.unit("wrath-disk-failed.target", {
        "Unit": {"Description": "A disk of a pool failed or went missing"},
    })
    # A pool imported with a disk already gone says so in its health, and ZED hears nothing of it.
    ctx.unit("wrath-pool-health.service", {
        "Unit": {
            "Description": "Check the pools are whole once they're imported",
            "After": ["zfs-import.target", "zfs-mount.service"],
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": "/bin/sh -c 'zpool list -H -o health | grep -qvx ONLINE && " +
                         "systemctl start --no-block wrath-disk-failed.target || true'",
        },
        "Install": {"WantedBy": ["multi-user.target"]},
    })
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
