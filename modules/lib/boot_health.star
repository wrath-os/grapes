# Helpers modules load with `load("lib/boot_health.star", "boot_health", "gate_boot")`, for a
# service that can say a boot is good only once it runs.

def boot_health() -> typing.Any:
    """The `boot_health` option of a service."""
    return option(
        types.bool,
        default = False,
        doc = "A boot counts as good only once this service runs, so a generation where it " +
              "doesn't come up goes back to the last good one.",
    )

def gate_boot(ctx: Context, cfg: dict[str, typing.Any], unit: str) -> None:
    """Adds `unit` to the boot's checks when `cfg` asks for it."""
    if cfg["boot_health"]:
        ctx.set("boot.health.checks", [unit])
