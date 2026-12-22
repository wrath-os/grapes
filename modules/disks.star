# A machine's disks: their partitions, which are encrypted, and the filesystems on them, laid out
# by `wrath install`. The booted system unlocks and mounts them by name: each partition is
# labelled `<disk><n>-<partition>`, such as `nvme0-system`, and an encrypted one opens under the
# same name.

device = types.record(
    count = option(types.int, default = 1, doc = "How many such disks the machine has."),
    kind = option(
        types.one_of(["nvme", "sata", "virtio", "any"]),
        default = "any",
        doc = "What kind of disk to look for, when the machine has several kinds.",
    ),
    at_least = option(types.str, optional = True, doc = "The smallest size, such as `500G`."),
    paths = option(
        types.list(types.str),
        doc = "The disks themselves, such as `/dev/disk/by-id/...`, for a machine that isn't a " +
              "role. Instead of `count`, `kind` and `at_least`.",
    ),
)

partition = types.record(
    size = option(types.str, doc = "Such as `1G`, or `rest` for what's left on the disk."),
    format = option(
        types.one_of(["vfat", "ext4", "xfs", "btrfs", "swap"]),
        optional = True,
        doc = "A filesystem on just this partition. One on several is under `filesystems`.",
    ),
    mount = option(
        types.path,
        optional = True,
        doc = "Where the system mounts it, such as `/boot`.",
    ),
    options = option(
        types.list(types.str),
        doc = "Mount options, such as `noatime`. The boot partition gets `umask=0077` unless " +
              "they set a mask of their own.",
    ),
    encrypt = option(types.bool, default = False, doc = "Encrypted with LUKS."),
    on = option(
        types.one_of(["all", "first"]),
        default = "all",
        doc = "Whether every one of the disks gets the partition, or only the first.",
    ),
    base = option(
        types.bool,
        default = False,
        doc = "Holds base: the machine's own configuration as a live system, a boot menu entry " +
              "beside its generations that reinstalls it without a USB stick. `wrath install` " +
              "and each switch write it, so give it room for a live system, such as `8G`. Only " +
              "on the first disk, with no filesystem, mount or encryption of its own.",
    ),
)

disk = types.record(
    devices = option(device, default = {}),
    partitions = option(
        types.map(partition),
        doc = "By name. Fixed sizes come first, by name, and the `rest` last.",
    ),
)

subvolume = types.record(
    mount = option(
        types.path,
        optional = True,
        doc = "Where the system mounts it, such as `/home`.",
    ),
    options = option(
        types.list(types.str),
        doc = "Mount options for this subvolume, or dataset, such as `noatime`.",
    ),
)

filesystem = types.record(
    format = option(
        types.one_of(["btrfs", "zfs"]),
        default = "btrfs",
        doc = "With `zfs`, the filesystem is a pool by its name, and its subvolumes are datasets.",
    ),
    raid = option(
        types.one_of(["single", "raid1"]),
        default = "single",
        doc = "`raid1` keeps a copy on each partition: a mirror, for ZFS.",
    ),
    on = option(
        types.list(types.str),
        required = True,
        doc = "Partitions as `<disk>.<partition>`, on every disk that has them.",
    ),
    mount = option(
        types.path,
        optional = True,
        doc = "Where the system mounts the filesystem's top, apart from its subvolumes.",
    ),
    options = option(
        types.list(types.str),
        doc = "Mount options for the filesystem's top, such as `compress=zstd`. Each " +
              "subvolume has its own.",
    ),
    subvolumes = option(types.map(subvolume)),
    degraded = option(
        types.one_of(["boot", "stop"]),
        default = "boot",
        doc = "With a disk of a RAID missing, boot from the others and say so, or stop until " +
              "someone boots it by hand.",
    ),
)

ssh = types.record(
    port = option(types.int, default = 2222, doc = "The port the initrd's SSH listens on."),
    authorized_keys = option(
        types.list(types.str),
        doc = "Public keys allowed to log in to the initrd and unlock the disks. Without any, " +
              "the initrd has no SSH.",
    ),
)

recovery = types.record(
    keep = option(
        types.one_of(["esp", "print", "none"]),
        default = "esp",
        doc = "Where the recovery keys go. `esp`: encrypted to `system.secret_recipients` but " +
              "the machine, on the boot partition, where `wrath unlock recovery-key` reads them " +
              "with an admin's key, and shown once. `print`: shown once, kept nowhere. `none`: " +
              "no recovery key.",
    ),
    command = option(
        types.list(types.str),
        default = [],
        doc = "A program that takes the recovery keys instead, on its standard input as " +
              "`NAME KEY` lines, with the machine's name as its argument: a password manager's, " +
              "a vault's.",
    ),
)

unlock = types.record(
    tpm2 = option(
        types.bool,
        default = False,
        doc = "Enroll the machine's TPM at install, so its disks unlock without a passphrase " +
              "while the PCRs in `pcrs` stay the same.",
    ),
    pcrs = option(
        types.list(types.int),
        default = [7],
        doc = "The TPM measurements unlocking depends on; 7 is the Secure Boot state.",
    ),
    fido2 = option(
        types.bool,
        default = False,
        doc = "Enroll a FIDO2 security key, such as a YubiKey, at install, so its disks unlock " +
              "when it's plugged in and touched at boot, with its PIN if it has one. Without " +
              "the key, the passphrase still does. Not along with `tpm2`.",
    ),
    pin = option(
        types.bool,
        default = False,
        doc = "Ask for a PIN along with the TPM at boot, so the disks' key can't be had from the " +
              "TPM alone. `wrath install` and `wrath unlock enroll` ask for it, or take " +
              "`$NEWPIN`.",
    ),
    ssh = option(
        ssh,
        default = {},
        doc = "Unlock over SSH in the initrd, with the machine's initrd key.",
    ),
    recovery = option(
        recovery,
        default = {},
        doc = "A recovery key for each encrypted disk, made at install and by " +
              "`wrath unlock recovery`, which unlocks it wherever a passphrase is asked for.",
    ),
)

UNITS = {"K": 1024, "M": 1024 * 1024, "G": 1024 * 1024 * 1024, "T": 1024 * 1024 * 1024 * 1024}

def size_of(text: str) -> int | None:
    """Bytes in a size such as `512M`, or None when it isn't one."""
    if len(text) < 2 or text[-1] not in UNITS or not text[:-1].isdigit():
        return None
    return int(text[:-1]) * UNITS[text[-1]]

def laid_out(partitions: dict[str, dict[str, typing.Any]]) -> list[dict[str, typing.Any]]:
    """The partitions in the order they go on the disk, each with its `name`."""
    named = [dict(p, name = name) for name, p in sorted(partitions.items())]
    return [p for p in named if p["size"] != "rest"] + [p for p in named if p["size"] == "rest"]

def count_of(devices: dict[str, typing.Any]) -> int:
    return len(devices["paths"]) or devices["count"]

def device_path(p: dict[str, typing.Any], label: str) -> str:
    """Where a partition is once booted: an encrypted one is opened under its label."""
    if p["encrypt"]:
        return "/dev/mapper/" + label
    return "/dev/disk/by-partlabel/" + label

def mount_options(p: dict[str, typing.Any]) -> list[str]:
    """A partition's mount options. The boot partition is root's alone unless they say otherwise,
    as the boot loader's random seed is there."""
    options = p["options"]
    masked = any([o.split("=")[0] in ["umask", "fmask", "dmask"] for o in options])
    if p.get("format") == "vfat" and p.get("mount") == "/boot" and not masked:
        return options + ["umask=0077"]
    return options

def grow_root(ctx: Context) -> None:
    """A system without disks of its own boots from an image, whose root is no bigger than what's
    on it. Its partition and filesystem grow to fill the disk at boot, which does nothing once
    they have. A partition laid out by hand that repart can't fit, such as one ending off its
    4K grain, keeps its size, and its filesystem still grows to fill it. The definitions stay out
    of /etc/repart.d, where systemd's own repart unit would try them on every boot and fail
    once the root fills its disk. systemd mounts an image's /boot by itself, and checks it first
    if there's a program to do it with: one damaged by lost power turns read-only otherwise, and
    the system can't be changed after that."""
    ctx.package("dosfstools")
    ctx.file("/etc/grow-root/50-root.conf", formats.systemd({
        "Partition": {"Type": "linux-generic"},
    }))
    ctx.unit("grow-root.service", {
        "Unit": {
            "Description": "Grow the root to fill its disk",
            "ConditionVirtualization": "!container",
            # Base boots from a partition of an installed disk, which stays the size it is.
            "ConditionKernelCommandLine": "!wrath.base",
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": [
                "-/run/system/systemd/bin/systemd-repart --dry-run=no --definitions=/etc/grow-root",
                "/run/system/systemd/lib/systemd/systemd-growfs /",
            ],
        },
        "Install": {"WantedBy": "multi-user.target"},
    })

def reset_from_base(ctx: Context) -> None:
    """Base, the live system on a partition of an installed disk, acts on a reset request the
    agent left on the ESP as it starts: it checks it again, erases the data disks and joins
    starmole as a pending machine with the invite that came with it, before starmole starts."""
    ctx.package("cryptsetup")
    ctx.package("util-linux")
    # /boot is an automount systemd unmounts after two idle minutes. Requiring it would stop the
    # unit then, in the middle of an install that takes longer, so it is only wanted.
    ctx.unit("wrath-base.service", {
        "Unit": {
            "Description": "Act on a reset request left for base",
            "ConditionKernelCommandLine": "wrath.base",
            "ConditionPathExists": "/boot/EFI/base/reset/request",
            "WantsMountsFor": "/boot",
            "Before": ["starmole-join.service", "starmole.service"],
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": "/run/system/bin/wrath base",
        },
        "Install": {"WantedBy": "multi-user.target"},
    })

def render(ctx: Context) -> None:
    disks = ctx.read("disks")
    filesystems = ctx.read("filesystems")
    if not disks and not filesystems:
        grow_root(ctx)
        return
    partitions = []
    mounts = []
    bases = []
    used = {}
    # Each partition's devices once booted, one per disk that has it, by `<disk>.<partition>`.
    device_paths = {}
    for name, d in disks.items():
        devices = d["devices"]
        count = count_of(devices)
        if count < 1:
            ctx.error(["disks", name, "devices", "count"], "a disk needs at least one device")
        if "at_least" in devices and size_of(devices["at_least"]) == None:
            ctx.error(["disks", name, "devices", "at_least"], "a size is like `500G`")
        parts = laid_out(d["partitions"])
        rest = [p for p in parts if p["size"] == "rest"]
        if len(rest) > 1:
            ctx.error(["disks", name, "partitions"], "only one partition can take the `rest`")
        for p in parts:
            at = ["disks", name, "partitions", p["name"]]
            if p["size"] != "rest" and size_of(p["size"]) == None:
                ctx.error(at + ["size"], "a size is like `1G`, or `rest`")
            if p["base"]:
                if "format" in p or "mount" in p or p["encrypt"]:
                    ctx.error(at, "base is written whole by wrath, so its partition has no " +
                                  "filesystem, mount or encryption of its own")
                if p["size"] == "rest":
                    ctx.error(at + ["size"], "base needs a fixed size, such as `8G`")
            if ("format" in p) != ("mount" in p) and p.get("format") != "swap":
                ctx.error(at, "a partition with a filesystem needs a mount, and one with a " +
                              "mount needs its filesystem")
            ref = name + "." + p["name"]
            used[ref] = p
            if p["base"]:
                bases.append(ref)
            device_paths[ref] = []
            for n in range(count if p["on"] == "all" and not p["base"] else 1):
                label = "%s%d-%s" % (name, n, p["name"])
                device_paths[ref].append(device_path(p, label))
                partitions.append({
                    "label": label,
                    "disk": name,
                    "device": n,
                    "size": p["size"],
                    "format": p.get("format", ""),
                    "encrypt": p["encrypt"],
                    "base": p["base"],
                })
            if "format" in p:
                mounts.append({
                    "path": p.get("mount", ""),
                    "device": device_paths[ref][0],
                    "format": p["format"],
                    "options": mount_options(p),
                })
    if len(bases) > 1:
        ctx.error(["disks"], "only one partition holds base, not %s" % " and ".join(bases))
    spanning = []
    for name, fs in filesystems.items():
        at = ["filesystems", name]
        members = []
        for ref in fs["on"]:
            if ref not in used:
                ctx.error(at + ["on"], "there's no partition `%s`; partitions are named as " % ref +
                          "`<disk>.<partition>`")
            if used[ref]["base"]:
                ctx.error(at + ["on"], "`%s` holds base" % ref)
            if "format" in used[ref]:
                ctx.error(at + ["on"], "`%s` has a filesystem of its own" % ref)
            members.extend(device_paths[ref])
        if fs["raid"] == "raid1" and len(members) < 2:
            ctx.error(at + ["raid"], "raid1 needs at least two partitions")
        if "mount" in fs and fs["subvolumes"]:
            ctx.error(at + ["mount"], "a filesystem with subvolumes mounts them, not itself")
        degraded = fs["raid"] != "single" and fs["degraded"] == "boot"
        zfs = fs["format"] == "zfs"
        if zfs:
            # A pool is imported with whichever members are there, and its datasets are mounted
            # by name.
            extra = []
            if fs["degraded"] == "stop":
                ctx.error(at + ["degraded"], "a ZFS pool always imports with a member missing")
        else:
            # Booting with a member missing mounts degraded, after waiting for every member;
            # otherwise the mount names each member, so it waits for all of them.
            extra = ["degraded"] if degraded else ["device=" + member for member in members[1:]]
        if "mount" in fs:
            mounts.append({
                "path": fs["mount"],
                "device": name if zfs else members[0],
                "format": fs["format"],
                "options": fs["options"] + extra,
            })
        for sub, s in fs["subvolumes"].items():
            if "mount" in s:
                mounts.append({
                    "path": s["mount"],
                    "device": name + "/" + sub if zfs else members[0],
                    "format": fs["format"],
                    "options": ([] if zfs else ["subvol=" + sub]) + s["options"] + extra,
                })
        spanning.append({
            "name": name,
            "format": fs["format"],
            "raid": fs["raid"],
            "degraded": "boot" if degraded else "stop",
            "members": members,
            "subvolumes": sorted(fs["subvolumes"].keys()),
        })
    state = ctx.read("state")
    state_path = state.get("path", "")
    if state_path:
        mounted = [m["path"] for m in mounts]
        if state_path not in mounted:
            ctx.error("state.path", "nothing is mounted at `%s` to keep things in" % state_path)
        if "/" in mounted:
            ctx.error("state.path", "with `state.path`, `/` is erased at every boot, so it " +
                      "can't be mounted from a disk")
        mounts.append({
            "path": "/",
            "device": "none",
            "format": "tmpfs",
            "options": ["mode=755", "size=" + state["root_size"]],
        })
    paths = [m["path"] for m in mounts if m["path"]]
    seen = {}
    for path in paths:
        if path in seen:
            ctx.error(["filesystems"], "`%s` is mounted twice" % path)
        seen[path] = True
    if "/" not in paths:
        ctx.error(["disks"], "nothing is mounted at `/`")
    # The tools for what's laid out, to look after it once installed.
    formats_used = [p["format"] for p in partitions] + [fs["format"] for fs in spanning]
    unlock = ctx.read("unlock")
    if any([p["encrypt"] for p in partitions]):
        ctx.package("cryptsetup")
        # What the recovery keys are encrypted with, for the admins.
        recovery = unlock["recovery"]
        if recovery["keep"] == "esp" and not recovery["command"]:
            ctx.package("age")
        if unlock["fido2"]:
            # `fido2-token -L` lists the keys plugged in.
            ctx.package("libfido2")
    if unlock["fido2"] and unlock["tpm2"]:
        ctx.error(["unlock", "fido2"], "a disk unlocks with the TPM or a security key, not " +
                                       "both; the passphrase works with either")
    if "btrfs" in formats_used:
        ctx.package("btrfs-progs")
    if "zfs" in formats_used:
        ctx.set("zfs.enable", True)
    if "vfat" in formats_used:
        ctx.package("dosfstools")
    if bases:
        # What switches write base with.
        ctx.package("e2fsprogs")
    # The system an image boots has only the image's root. It still has the tools above, which
    # `wrath install` lays the disks out with, and the checks above, as the configured system.
    if ctx.read("image.live"):
        grow_root(ctx)
        if bases:
            reset_from_base(ctx)
        return
    ctx.base("storage", {
        "unlock": unlock,
        "disks": {
            name: {
                "count": count_of(d["devices"]),
                "kind": d["devices"]["kind"],
                "at_least": d["devices"].get("at_least", ""),
                "paths": d["devices"]["paths"],
            }
            for name, d in disks.items()
        },
        "partitions": partitions,
        "mounts": sorted(mounts, key = lambda m: m["path"]),
        "state": state_path,
        "spanning": spanning,
    })

module(
    name = "disks",
    options = {
        "disks": types.map(disk),
        "filesystems": types.map(filesystem),
        "unlock": option(unlock, default = {}),
        "image.live": option(
            types.bool,
            default = False,
            doc = "Whether this is the system an image boots: from the image's own root, without " +
                  "the disks, filesystems and kept state the configuration describes, which " +
                  "`wrath install` puts the configured system on. `wrath build --image` sets it.",
        ),
        "state.path": option(
            types.path,
            optional = True,
            doc = "A mount to keep things in. With this, `/` is erased at every boot.",
        ),
        "state.root_size": option(
            types.str,
            default = "25%",
            doc = "How much memory `/` can use, as a size or a share of memory.",
        ),
    },
    render = render,
)
