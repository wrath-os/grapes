# Podman, for containers run by root or rootless by any user. Rootless containers map each user's
# subordinate ids, which accounts gives every user, through setuid newuidmap and newgidmap.

POLICY = {
    "default": [{"type": "insecureAcceptAnything"}],
    "transports": {"docker-daemon": {"": [{"type": "insecureAcceptAnything"}]}},
}

def render(ctx: Context) -> None:
    cfg = ctx.read("programs.podman")
    ctx.package("podman")
    # netavark sets up root containers' networks with nft.
    ctx.package("nftables")
    for name in ["newuidmap", "newgidmap"]:
        ctx.wrapper(name, source = "/run/system/bin/" + name)
    ctx.file("/etc/containers/policy.json", json.encode(POLICY) + "\n", 0o644)
    ctx.file("/etc/containers/registries.conf", formats.toml({
        "unqualified-search-registries": cfg["search_registries"],
    }), 0o644)

module(
    name = "podman",
    options = {
        "programs.podman": types.record(
            search_registries = option(
                types.list(types.str),
                default = ["docker.io"],
                doc = "Registries a short image name such as `alpine` is looked for in, in order.",
            ),
        ),
    },
    render = render,
    enable = False,
)
