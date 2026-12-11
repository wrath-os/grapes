# avahi: names such as `printer.local` for every program, and the DNS-SD that finds printers and
# other machines nearby. systemd-resolved can answer `.local` names too, but programs that browse
# for services, such as CUPS, ask avahi, so resolved leaves mDNS to it.

CONFIG = "/etc/avahi/avahi-daemon.conf"
MDNS_PORT = 5353

def render(ctx: Context) -> None:
    cfg = ctx.read("services.avahi")
    ctx.service_package("avahi")
    # `.local` names in the system's name lookup; base-system puts it in nsswitch.conf.
    ctx.package("nss-mdns")
    ctx.enable("avahi-daemon.service")
    ctx.file("/etc/sysusers.d/avahi.conf", "u avahi - \"avahi\" /run/avahi-daemon\n")
    ctx.file(CONFIG, formats.systemd({
        "server": {"use-ipv4": "yes", "use-ipv6": "yes"},
        "wide-area": {"enable-wide-area": "no"},
        "publish": {
            "publish-addresses": "yes" if cfg["publish"] else "no",
            "publish-workstation": "no",
            "publish-hinfo": "no",
        },
    }))
    ctx.restart("avahi-daemon.service", on = [CONFIG])
    if ctx.read("networking.resolved"):
        path = "/etc/systemd/resolved.conf.d/avahi.conf"
        ctx.file(path, formats.systemd({"Resolve": {"MulticastDNS": "no"}}))
        ctx.restart("systemd-resolved.service", on = [path])
    # Answers to a lookup come to the multicast group, which the firewall doesn't see as replies.
    if cfg["open_firewall"]:
        ctx.set("networking.firewall.allowed_udp_ports", [MDNS_PORT])

module(
    name = "avahi",
    options = {
        "services.avahi": types.record(
            publish = option(
                types.bool,
                default = True,
                doc = "Answer for this machine's own name, so others reach it as `<name>.local`.",
            ),
            open_firewall = option(
                types.bool,
                default = True,
                doc = "Open UDP port 5353, which mDNS answers arrive on. Without it only " +
                      "trusted interfaces find anything.",
            ),
        ),
    },
    enable = False,
    render = render,
)
