# nginx instances, each with its own config file and unit. Sites become server blocks.

load("lib/boot_health.star", "boot_health", "gate_boot")

site = types.record(
    domains = option(
        types.set(types.str),
        doc = "The names the site answers to, such as `example.org`.",
    ),
    root = option(types.path, optional = True, doc = "A directory of files to serve."),
    proxy = option(
        types.str,
        optional = True,
        doc = "A server to pass requests to instead, such as `http://127.0.0.1:3000`.",
    ),
)

instance = types.record(
    enable = option(types.bool, default = False, doc = "Run this instance."),
    port = option(types.port, default = 80, doc = "The port its sites listen on."),
    open_firewall = option(
        types.bool,
        default = False,
        doc = "Open `port` in the firewall, so other machines reach it.",
    ),
    boot_health = boot_health(),
    sites = types.map(site),
)

def server(port: int, s: dict[str, typing.Any]) -> str:
    out = [
        "  server {",
        "    listen %d;" % port,
        "    server_name " + " ".join(s["domains"]) + ";",
    ]
    if "root" in s:
        out.append("    root " + s["root"] + ";")
    if "proxy" in s:
        out.append("    location / { proxy_pass " + s["proxy"] + "; }")
    out.append("  }")
    return "\n".join(out)

def render(ctx: Context) -> None:
    ports = []
    for name, cfg in ctx.read("services.nginx").items():
        if not cfg["enable"]:
            continue
        gate_boot(ctx, cfg, "nginx-%s.service" % name)
        servers = [server(cfg["port"], s) for s in cfg["sites"].values()]
        path = "/etc/nginx/%s.conf" % name
        ctx.package("nginx")
        logs = "/var/log/nginx/" + name
        run = "/run/nginx-" + name
        temporary = [
            "  %s_temp_path %s/%s;" % (kind, run, kind)
            for kind in ["client_body", "proxy", "fastcgi", "uwsgi", "scgi"]
        ]
        ctx.file(path, lines([
            "pid %s/nginx.pid;" % run,
            "error_log %s-error.log;" % logs,
            "events {}",
            "http {",
            "  access_log %s-access.log;" % logs,
        ] + temporary + servers + ["}"]))
        ctx.unit("nginx-%s.service" % name, {
            "Unit": {"Description": "nginx (%s)" % name, "After": "network.target"},
            "Service": {
                "ExecStart": "nginx -c %s -g 'daemon off;'" % path,
                "ExecReload": "nginx -c %s -s reload" % path,
                "Restart": "on-failure",
                "RuntimeDirectory": "nginx-%s" % name,
                "LogsDirectory": "nginx",
                "PrivateTmp": "yes",
                # The master binds the port, hands its temporary directories to the workers, which
                # run as nobody, and signals them. Nothing else needs root's powers or the rest of
                # the system.
                "CapabilityBoundingSet": [
                    "CAP_NET_BIND_SERVICE",
                    "CAP_SETUID",
                    "CAP_SETGID",
                    "CAP_CHOWN",
                    "CAP_DAC_OVERRIDE",
                    "CAP_KILL",
                ],
                "NoNewPrivileges": True,
                "ProtectSystem": "strict",
                "ProtectHome": "read-only",
                "PrivateDevices": True,
                "ProtectKernelTunables": True,
                "ProtectKernelModules": True,
                "ProtectKernelLogs": True,
                "ProtectControlGroups": True,
                "ProtectClock": True,
                "ProtectHostname": True,
                "RestrictNamespaces": True,
                "RestrictRealtime": True,
                "RestrictSUIDSGID": True,
                "LockPersonality": True,
                "MemoryDenyWriteExecute": True,
                "RestrictAddressFamilies": ["AF_UNIX", "AF_INET", "AF_INET6"],
                "SystemCallArchitectures": "native",
            },
            "Install": {"WantedBy": "multi-user.target"},
        }, restart_on = [path])
        if cfg["open_firewall"]:
            ports.append(cfg["port"])
    if ports:
        ctx.set("networking.firewall.allowed_tcp_ports", ports)

module(
    name = "nginx",
    options = {"services.nginx": types.map(instance)},
    render = render,
)
