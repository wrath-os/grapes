# Firmware updates: fwupd, which D-Bus starts when `fwupdmgr` asks, and a timer that fetches the
# LVFS's list of updates. `fwupdmgr get-updates` shows what's new and `fwupdmgr update` installs
# it; administrators in `wheel` update the machine's own firmware without a password.

# The settings fwupd reads after its own, where it keeps the ones changed with `fwupdmgr`.
CONFIG = "/var/etc/fwupd/fwupd.conf"

def render(ctx: Context) -> None:
    cfg = ctx.read("services.fwupd")
    ctx.service_package("fwupd")
    if cfg["refresh"]:
        ctx.enable("fwupd-refresh.timer")
    # It finds the EFI system partition through a disk service the system doesn't run, so it's
    # told where it is, to put UEFI capsules there.
    ctx.file(CONFIG, formats.systemd({"fwupd": {"EspLocation": cfg["esp"]}}))
    # Its own settings, which it may write, are in its package and can't be written; the paths
    # firmware goes through are.
    ctx.unit("fwupd.service.d/wrath.conf", {
        "Service": {
            "ReadWritePaths": ["", "-" + cfg["esp"], "-/sys/firmware/efi/efivars"],
            # The system's systemd filters no system calls, so fwupd, which checks that the
            # filter its unit asks for works, isn't told there is one.
            "UnsetEnvironment": "FWUPD_SYSCALL_FILTER",
        },
    })

module(
    name = "fwupd",
    options = {
        "services.fwupd": types.record(
            esp = option(
                types.path,
                default = "/boot",
                doc = "Where the EFI system partition is mounted, which UEFI capsules go on.",
            ),
            refresh = option(
                types.bool,
                default = False,
                doc = "Fetch the list of firmware updates from the LVFS every day.",
            ),
        ),
    },
    enable = False,
    render = render,
)
