# Printing with CUPS: cupsd, started by its socket when a program prints, and avahi to find
# printers on the network. Driverless printers, which speak IPP Everywhere, need no driver:
# `lpadmin -p office -E -v ipp://office.local/ipp/print -m everywhere` adds one, and print
# dialogs list the ones nearby without it. USB printers that speak IPP join them through ipp-usb.
# Printers that only take raster get it from cups-filters. Members of `wheel` administer it.

load("lib/pam.star", "unix_stacks")

STATE = "/var/lib/cups"

# The stock policy: anyone prints, owners manage their jobs, administrators the printers. Each
# entry is the operations, who may, and whether they log in for it.
POLICY = [
    (["Create-Job", "Print-Job", "Print-URI", "Validate-Job"], "", False),
    ([
        "Send-Document", "Send-URI", "Hold-Job", "Release-Job", "Restart-Job", "Purge-Jobs",
        "Set-Job-Attributes", "Create-Job-Subscriptions", "Renew-Subscription",
        "Cancel-Subscription", "Get-Notifications", "Reprocess-Job", "Cancel-Current-Job",
        "Suspend-Current-Job", "Resume-Job", "Cancel-My-Jobs", "Close-Job", "CUPS-Move-Job",
    ], "@OWNER @SYSTEM", False),
    (["CUPS-Get-Document"], "@OWNER @SYSTEM", True),
    ([
        "CUPS-Add-Modify-Printer", "CUPS-Delete-Printer", "CUPS-Add-Modify-Class",
        "CUPS-Delete-Class", "CUPS-Set-Default", "CUPS-Get-Devices",
    ], "@SYSTEM", True),
    ([
        "Pause-Printer", "Resume-Printer", "Enable-Printer", "Disable-Printer",
        "Pause-Printer-After-Current-Job", "Hold-New-Jobs", "Release-Held-New-Jobs",
        "Deactivate-Printer", "Activate-Printer", "Restart-Printer", "Shutdown-Printer",
        "Startup-Printer", "Promote-Job", "Schedule-Job-After", "Cancel-Jobs",
        "CUPS-Accept-Jobs", "CUPS-Reject-Jobs",
    ], "@SYSTEM", True),
    (["Cancel-Job"], "@OWNER @SYSTEM", False),
    (["CUPS-Authenticate-Job"], "@OWNER @SYSTEM", True),
    (["All"], "", False),
]

def policy() -> list[str]:
    out = ["<Policy default>"] + [
        "  %s default" % key
        for key in [
            "JobPrivateAccess", "JobPrivateValues", "SubscriptionPrivateAccess",
            "SubscriptionPrivateValues",
        ]
    ]
    for operations, users, auth in POLICY:
        out.append("  <Limit %s>" % " ".join(operations))
        if auth:
            out.append("    AuthType Default")
        if users:
            out.append("    Require user " + users)
        out += ["    Order deny,allow", "  </Limit>"]
    return out + ["</Policy>"]

def location(path: str, admin: bool) -> list[str]:
    auth = ["  AuthType Default", "  Require user @SYSTEM"] if admin else []
    return ["<Location %s>" % path] + auth + ["  Order allow,deny", "</Location>"]

def render(ctx: Context) -> None:
    ctx.service_package("cups")
    ctx.set("services.avahi.enable", True)
    ctx.enable("cups.socket")
    if ctx.read("services.printing.usb"):
        # udev starts it when a USB printer that speaks IPP is plugged in.
        ctx.service_package("ipp-usb")
    # Filters for printers that don't take PDF, which turn a job into the raster they take.
    ctx.package("cups-filters")
    ctx.file("/etc/sysusers.d/cups.conf", "u lp - \"printing\" /var/spool/cups\n")
    ctx.file("/etc/tmpfiles.d/cups.conf", lines([
        "d %s 0755 root lp - -" % STATE,
        "d %s/ppd 0755 root lp - -" % STATE,
        "d %s/ssl 0700 root lp - -" % STATE,
        "d /var/spool/cups 0710 root lp - -",
        "d /var/spool/cups/tmp 1770 root lp - -",
        "d /var/cache/cups 0770 root lp - -",
        "d /var/log/cups 0755 root lp - -",
    ]))
    ctx.set("security.pam.services.cups", unix_stacks())
    # Settings here, and printers, which `lpadmin` adds, in /var/lib/cups.
    files = "/etc/cups/cups-files.conf"
    ctx.file(files, lines([
        "ServerRoot " + STATE,
        # Filters, backends and their data from every package, CUPS' own and cups-filters'.
        "ServerBin /run/system/lib/cups",
        "DataDir /run/system/share/cups",
        "SystemGroup root wheel",
        "User lp",
        "Group lp",
        "Printcap /run/cups/printcap",
        "AccessLog syslog",
        "ErrorLog syslog",
        "PageLog syslog",
    ]))
    locations = location("/", False)
    for path in ["/admin", "/admin/conf", "/admin/log"]:
        locations += location(path, True)
    conf = "/etc/cups/cupsd.conf"
    ctx.file(conf, lines([
        "LogLevel warn",
        "Listen localhost:631",
        "Listen /run/cups/cups.sock",
        # Printers here aren't shared with the network.
        "Browsing No",
        "DefaultAuthType Basic",
        "WebInterface Yes",
        # Started by its socket, it stops a minute after the last job.
        "IdleExitTimeout 60",
    ] + locations + policy()))
    ctx.restart("cups.service", on = [files, conf])

module(
    name = "printing",
    options = {
        "services.printing": types.record(
            usb = option(
                types.bool,
                default = True,
                doc = "Print to USB printers that speak IPP over USB, as most made since 2015 " +
                      "do, through ipp-usb.",
            ),
        ),
    },
    enable = False,
    render = render,
)
