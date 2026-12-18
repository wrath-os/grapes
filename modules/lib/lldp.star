# What a `.network` file says about LLDP, from `networking.lldp`: nothing where networkd's own
# defaults are what's asked for.

def lldp_keys(lldp: dict[str, typing.Any]) -> dict[str, typing.Any]:
    keys = {}
    if lldp["listen"] == "all":
        keys["LLDP"] = True
    elif lldp["listen"] == "off":
        keys["LLDP"] = False
    if lldp["announce"]:
        keys["EmitLLDP"] = "nearest-bridge"
    return keys
