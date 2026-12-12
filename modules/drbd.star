# DRBD: disks replicated over the network to other machines, block by block. Each resource is a
# disk here and its copies on the machines in `nodes`; it comes up at boot as /dev/drbdN, and the
# machine that's primary for it uses it as any disk. Metadata is written once by hand, as a pool
# is made: `drbdadm create-md NAME` on each machine before the resource first comes up.

def res(name: str, r: dict[str, typing.Any]) -> str:
    out = [
        "resource %s {" % name,
        "  device %s;" % r["device"],
        "  disk %s;" % r["disk"],
        "  meta-disk internal;",
    ]
    for host, node in sorted(r["nodes"].items()):
        out += [
            "  on %s {" % host,
            "    node-id %d;" % node["id"],
            "    address %s:%d;" % (node["address"], r["port"]),
            "  }",
        ]
    if len(r["nodes"]) > 1:
        out.append("  connection-mesh { hosts %s; }" % " ".join(sorted(r["nodes"])))
    return "\n".join(out + ["}"]) + "\n"

def render(ctx: Context) -> None:
    cfg = ctx.read("services.drbd")
    ctx.set("kernel.module_packages", ["drbd-kmod"])
    ctx.set("kernel.modules", ["drbd"])
    ctx.service_package("drbd-utils")
    ctx.file("/etc/drbd.conf", 'include "drbd.d/*.res";\n')
    hostname = ctx.read("system.hostname")
    ports = []
    for name, r in sorted(cfg["resources"].items()):
        at = "services.drbd.resources." + name
        if hostname not in r["nodes"]:
            ctx.error(
                at + ".nodes",
                "this machine, `%s`, isn't among the resource's nodes" % hostname,
            )
            continue
        ids = [node["id"] for node in r["nodes"].values()]
        if len(ids) != len({i: True for i in ids}):
            ctx.error(at + ".nodes", "each node needs an `id` of its own")
        ctx.file("/etc/drbd.d/%s.res" % name, res(name, r))
        ctx.enable("drbd@%s.target" % name)
        ports.append(r["port"])
    if ports and cfg["open_firewall"]:
        ctx.set("networking.firewall.allowed_tcp_ports", ports)

node = types.record(
    id = option(
        types.range(0, 31),
        required = True,
        doc = "The node's number, from 0 to 31, unique in the resource.",
    ),
    address = option(types.str, required = True, doc = "The address its peers reach it at."),
)

module(
    name = "drbd",
    options = {
        "services.drbd": types.record(
            resources = option(
                types.map(types.record(
                    device = option(
                        types.str,
                        required = True,
                        doc = "The replicated disk, such as `/dev/drbd0`.",
                    ),
                    disk = option(
                        types.str,
                        required = True,
                        doc = "The disk under it on this machine.",
                    ),
                    port = option(
                        types.port,
                        default = 7789,
                        doc = "The TCP port its nodes talk on.",
                    ),
                    nodes = option(
                        types.map(node),
                        doc = "The machines it's replicated on, by hostname, this one among them.",
                    ),
                )),
                doc = "Replicated disks, by a name of your choosing.",
            ),
            open_firewall = option(types.bool, default = True, doc = "Open the resources' ports."),
        ),
    },
    enable = False,
    render = render,
)
