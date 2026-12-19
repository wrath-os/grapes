# Wifi with iwd. `iwctl` joins networks, and iwd remembers them in /var/lib/iwd. networkd gives
# wireless interfaces their addresses, as it does wired ones.

NETWORK = "/etc/systemd/network/80-wireless.network"

def render(ctx: Context) -> None:
    cfg = ctx.read("networking.wireless")
    ctx.package("iwd")
    ctx.service_package("iwd")
    ctx.enable("iwd.service")
    # The radio rules for each country, which the kernel loads before it lets a radio send.
    ctx.set("hardware.firmware", ["wireless-regdb"])
    if "country" in cfg:
        ctx.set("boot.kernel_params", ["cfg80211.ieee80211_regdom=" + cfg["country"]])
    settings = {
        "General": {"EnableNetworkConfiguration": False},
        "Network": {"NameResolvingService": "systemd"},
    }
    # Some cards stop passing packets after a while in power saving, while still connected.
    if not cfg["power_save"]:
        settings["DriverQuirks"] = {"PowerSaveDisable": "*"}
    ctx.file("/etc/iwd/main.conf", formats.systemd(settings))
    ctx.restart("iwd.service", on = ["/etc/iwd/main.conf"])
    ctx.file(NETWORK, formats.systemd({
        "Match": {"Type": "wlan"},
        "Network": {"DHCP": "yes", "IgnoreCarrierLoss": "3s"},
        # The configuration names the machine, so the network doesn't.
        "DHCPv4": {"UseHostname": False},
        # A network the machine is online through, as a wired one is: waiting for the network
        # waits for either. Booting doesn't wait for it.
        "Link": {"RequiredForOnline": "routable"},
    }))
    ctx.reload("systemd-networkd.service", on = [NETWORK])

module(
    name = "wireless",
    options = {
        "networking.wireless": types.record(
            country = option(
                types.str,
                optional = True,
                doc = "The country whose radio rules apply, such as `SE`.",
            ),
            power_save = option(
                types.bool,
                default = True,
                doc = "Whether the card saves power between packets. Turn it off for a card " +
                      "that stays connected but stops passing traffic after a while.",
            ),
        ),
    },
    enable = False,
    render = render,
)
