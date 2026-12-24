<!-- Made by `wrath dev docs` from the code. Don't edit it by hand. -->

# Options

## A machine's configuration

### accounts

- `security.sudo.minutes`: an integer, default 5. How long sudo remembers a password, in minutes. With 0 it asks every time.
- `security.sudo.per_terminal`: a boolean, default true. Whether a password counts only in the terminal it was typed in. With `false` it counts in all of a user's sessions, also commands over SSH that have no terminal, as long as it's remembered.

### agent

- `agent.allow`: a list of items that are each a table, default []. Who may use the agent, and for what, besides what `provide.people` allows.
- `agent.commands`: a table whose values are each a list of items that are each a string, default {}. Who may run a command a module adds, by its name, besides what `allow` says. Every file and module that says so counts, such as `services.kubernetes.access` for signing in.
- `agent.expose`: one of "remote", "local", "off", default "remote". Where the agent answers: `remote` on this machine and, with starmole running, from other machines; `local` only on this machine; `off` nowhere, so nobody gets packages or a home through it either.
- `agent.provide.build`: one of "yes", "fetched", "system", default "yes". What the agent may do for them: `yes` builds what no cache this machine trusts has, in the sandbox; `fetched` only fetches from those caches; `system` only fetches packages the running system's grapes has.
- `agent.provide.people`: a boolean, default true. Everyone the configuration declares, but system accounts, may get packages and keep a home of their own without sudo.
- `agent.reset_signed_by`: a list of items that are each a string, default []. SSH keys that sign requests to reset or wipe this machine, as `ssh-ed25519 AAAA...` lines. Its agent and base take a request only signed by one of them, from a caller `allow` gives `reset`. With none listed, nothing erases it from the network. They're apart from the keys releases are signed with (`updates.signed_by`), so one that signs releases resets nothing unless it's here too.

### appearance

- `users.<name>.appearance.cursor`: a string, default "Adwaita". The cursor theme.
- `users.<name>.appearance.cursor_size`: an integer from 8 to 256, default 24. The cursor's size in pixels, such as 32 on a high-resolution screen.
- `users.<name>.appearance.dark`: a boolean, optional. Dark rather than light, for programs that follow the desktop's choice.
- `users.<name>.appearance.icons`: a string, default "Adwaita". The icon theme.

### avahi

- `services.avahi.enable`: a boolean, default false. Whether it's on.
- `services.avahi.open_firewall`: a boolean, default true. Open UDP port 5353, which mDNS answers arrive on. Without it only trusted interfaces find anything.
- `services.avahi.publish`: a boolean, default true. Answer for this machine's own name, so others reach it as `<name>.local`.

### base

- `audio.enable`: a boolean, default false. Run PipeWire for users.
- `boot.health.checks`: a list of items that are each a string, default []. Units that must be running, or have finished without failing, for a boot to count as good.
- `boot.health.gateway`: a boolean, default false. The gateway of the default route must answer a ping, whether it's set here or by DHCP, so a change that loses the machine its network goes back to the last good one.
- `boot.health.http`: a list of items that are each a string, default []. URLs that must answer with success.
- `boot.health.no_failed_units`: a boolean, default false. Any failed unit fails the boot.
- `boot.health.ping`: a list of items that are each a string, default []. Hosts that must answer a ping.
- `boot.health.resolve`: a list of items that are each a string, default []. Names that must resolve.
- `boot.health.tcp`: a list of items that are each a string, default []. Addresses as `host:port` that must accept a connection.
- `boot.health.within`: a string, default "15min". How long a boot has to pass its checks before it reboots and uses up a try.
- `boot.kernel_params`: a list of items that are each a string, default []. More options on the kernel's command line, such as `quiet` or `amd_pstate=active`.
- `boot.loader`: one of "systemd-boot", default "systemd-boot". The boot loader, which lists each generation in its menu.
- `boot.reboot_after_panic`: a string, default "10s". Reboot this long after a kernel panic, so the boot uses up a try. Empty to wait.
- `boot.secure_boot`: a boolean, default false. Sign what the machine boots with its own keys, which `wrath secret machine` makes, and enroll them when its firmware is in setup mode.
- `boot.tries`: an integer, optional. How many times the boot loader starts a new generation that doesn't boot well before it starts the last good one instead. 3 without it.
- `boot.watchdog`: a string, optional. Have the hardware watchdog reset a machine that hangs this long, such as `30s`.
- `desktop.autologin`: a string, optional. Start the session for this user at boot without a login.
- `desktop.session`: one of "niri", optional. The graphical session greetd starts.
- `desktop.shell`: one of "noctalia", optional. The desktop shell around the compositor: its bar, launcher, notifications and lock screen.
- `networking.dhcp`: a boolean, default true. Configure every wired interface with DHCP.
- `networking.resolved`: a boolean, default true. Run systemd-resolved for DNS, which `/etc/resolv.conf` points at.

### base-system

- `journal.persistent`: a boolean, default true. Keep the journal on disk, across boots, rather than in memory.
- `networking.hosts`: a table whose values are each a list of items that are each a string, default {}. Names for addresses, by address, as `/etc/hosts` lists them, such as `"fd00::2000" = ["api.cluster.internal"]`. The machine's own name always resolves, without being listed.
- `system.console_autologin`: a string, optional. A user logged in without a password on the screen's consoles, such as `root` on an installer. Anyone at the machine gets that user, so leave it unset elsewhere.
- `system.formats`: a string, optional. The locale for dates and times, numbers, money, paper size and units, when they differ from the language's, such as `sv_SE.UTF-8` for Swedish formats in English.
- `system.id`: a string, default "wrath". The system's id in `/etc/os-release`, lowercase, such as `acme`.
- `system.keymap`: a string, optional. The keyboard layout on the console, such as `sv-latin1`.
- `system.locale`: a string, default "C.UTF-8". The machine's language, and its formats unless `system.formats` says otherwise, such as `en_US.UTF-8`.
- `system.name`: a string, default "wrath". What the system calls itself, in the boot menu and `/etc/os-release`.
- `system.tools`: a boolean, default true. Tools people expect at a prompt, such as `file`, `curl`, `lsof`, `strace` and `man`. Turn it off for a machine kept to the least it runs.

### bluetooth

- `bluetooth.enable`: a boolean, default false. Run BlueZ for the machine's Bluetooth adapters.

### builds

- `builds.<name>.options`: any value, default {}. Values for the options the package's recipe declares, such as `enableTiny`.
- `builds.<name>.package`: a string, optional. The package to start from. Without one, the package with the build's name.
- `builds.<name>.patches`: a list of items that are each a string, default []. Patch files to apply, relative to the configuration.

### claude-code

- `programs.claude-code.enable`: a boolean, default false. Whether it's on.
- `programs.claude-code.project_environments`: a boolean, default true. Run each command in the environment of the wrath project it runs in.
- `programs.claude-code.settings`: any value, default {}. Managed settings for everyone, which their own settings can't override, such as `permissions.deny`.

### disks

- `disks.<name>.devices.at_least`: a string, optional. The smallest size, such as `500G`.
- `disks.<name>.devices.count`: an integer, default 1. How many such disks the machine has.
- `disks.<name>.devices.kind`: one of "nvme", "sata", "virtio", "any", default "any". What kind of disk to look for, when the machine has several kinds.
- `disks.<name>.devices.paths`: a list of items that are each a string, default []. The disks themselves, such as `/dev/disk/by-id/...`, for a machine that isn't a role. Instead of `count`, `kind` and `at_least`.
- `disks.<name>.partitions.<name>.base`: a boolean, default false. Holds base: the machine's own configuration as a live system, a boot menu entry beside its generations that reinstalls it without a USB stick. `wrath install` and each switch write it, so give it room for a live system, such as `8G`. Only on the first disk, with no filesystem, mount or encryption of its own.
- `disks.<name>.partitions.<name>.encrypt`: a boolean, default false. Encrypted with LUKS.
- `disks.<name>.partitions.<name>.format`: one of "vfat", "ext4", "xfs", "btrfs", "swap", optional. A filesystem on just this partition. One on several is under `filesystems`.
- `disks.<name>.partitions.<name>.mount`: an absolute path or one starting with `~/`, optional. Where the system mounts it, such as `/boot`.
- `disks.<name>.partitions.<name>.on`: one of "all", "first", default "all". Whether every one of the disks gets the partition, or only the first.
- `disks.<name>.partitions.<name>.options`: a list of items that are each a string, default []. Mount options, such as `noatime`. The boot partition gets `umask=0077` unless they set a mask of their own.
- `disks.<name>.partitions.<name>.size`: a string, required. Such as `1G`, or `rest` for what's left on the disk.
- `filesystems.<name>.degraded`: one of "boot", "stop", default "boot". With a disk of a RAID missing, boot from the others and say so, or stop until someone boots it by hand.
- `filesystems.<name>.format`: one of "btrfs", "zfs", default "btrfs". With `zfs`, the filesystem is a pool by its name, and its subvolumes are datasets.
- `filesystems.<name>.mount`: an absolute path or one starting with `~/`, optional. Where the system mounts the filesystem's top, apart from its subvolumes.
- `filesystems.<name>.on`: a list of items that are each a string, required. Partitions as `<disk>.<partition>`, on every disk that has them.
- `filesystems.<name>.options`: a list of items that are each a string, default []. Mount options for the filesystem's top, such as `compress=zstd`. Each subvolume has its own.
- `filesystems.<name>.raid`: one of "single", "raid1", default "single". `raid1` keeps a copy on each partition: a mirror, for ZFS.
- `filesystems.<name>.subvolumes.<name>.mount`: an absolute path or one starting with `~/`, optional. Where the system mounts it, such as `/home`.
- `filesystems.<name>.subvolumes.<name>.options`: a list of items that are each a string, default []. Mount options for this subvolume, or dataset, such as `noatime`.
- `image.live`: a boolean, default false. Whether this is the system an image boots: from the image's own root, without the disks, filesystems and kept state the configuration describes, which `wrath install` puts the configured system on. `wrath build --image` sets it.
- `state.path`: an absolute path or one starting with `~/`, optional. A mount to keep things in. With this, `/` is erased at every boot.
- `state.root_size`: a string, default "25%". How much memory `/` can use, as a size or a share of memory.
- `unlock.fido2`: a boolean, default false. Enroll a FIDO2 security key, such as a YubiKey, at install, so its disks unlock when it's plugged in and touched at boot, with its PIN if it has one. Without the key, the passphrase still does. Not along with `tpm2`.
- `unlock.pcrs`: a list of items that are each an integer, default [7]. The TPM measurements unlocking depends on; 7 is the Secure Boot state.
- `unlock.pin`: a boolean, default false. Ask for a PIN along with the TPM at boot, so the disks' key can't be had from the TPM alone. `wrath install` and `wrath unlock enroll` ask for it, or take `$NEWPIN`.
- `unlock.recovery.command`: a list of items that are each a string, default []. A program that takes the recovery keys instead, on its standard input as `NAME KEY` lines, with the machine's name as its argument: a password manager's, a vault's.
- `unlock.recovery.keep`: one of "esp", "print", "none", default "esp". Where the recovery keys go. `esp`: encrypted to `system.secret_recipients` but the machine, on the boot partition, where `wrath unlock recovery-key` reads them with an admin's key, and shown once. `print`: shown once, kept nowhere. `none`: no recovery key.
- `unlock.ssh.authorized_keys`: a list of items that are each a string, default []. Public keys allowed to log in to the initrd and unlock the disks. Without any, the initrd has no SSH.
- `unlock.ssh.port`: an integer, default 2222. The port the initrd's SSH listens on.
- `unlock.tpm2`: a boolean, default false. Enroll the machine's TPM at install, so its disks unlock without a passphrase while the PCRs in `pcrs` stay the same.

### drbd

- `services.drbd.enable`: a boolean, default false. Whether it's on.
- `services.drbd.open_firewall`: a boolean, default true. Open the resources' ports.
- `services.drbd.resources.<name>.device`: a string, required. The replicated disk, such as `/dev/drbd0`.
- `services.drbd.resources.<name>.disk`: a string, required. The disk under it on this machine.
- `services.drbd.resources.<name>.nodes.<name>.address`: a string, required. The address its peers reach it at.
- `services.drbd.resources.<name>.nodes.<name>.id`: an integer from 0 to 31, required. The node's number, from 0 to 31, unique in the resource.
- `services.drbd.resources.<name>.port`: an integer from 1 to 65535, default 7789. The TCP port its nodes talk on.

### etcd

- `services.etcd.enable`: a boolean, default false. Whether it's on.
- `services.etcd.networks`: a list of items that are each a string, default []. The prefixes members' addresses are in, such as `["10.0.0.0/24"]`: which of a machine's addresses it uses, and who may reach it.
- `services.etcd.open_firewall`: a boolean, default true. Let `networks` reach etcd's ports.

### files

- `files.<name>.format`: one of "json", "kdl", "systemd", "toml", optional. What to write `settings` as: `systemd` is `[Section]` and `key=value` lines.
- `files.<name>.group`: a string, optional. The group that owns the file, such as one a service runs as, to let it read it.
- `files.<name>.mode`: an integer, optional. 0644, or 0400 with secrets in the text.
- `files.<name>.owner`: a string, optional. Only for text with secrets; root.
- `files.<name>.restart`: a list of items that are each a string, default []. Services that read this file, restarted when it changes.
- `files.<name>.settings`: any value, optional. The file's contents as TOML, written out in `format`.
- `files.<name>.source`: a file in the configuration, such as `wezterm/wezterm.lua`, optional. The file whose text this is.
- `files.<name>.text`: a string, optional. The file's text, as it's written.
- `users.<name>.files.<name>.format`: one of "json", "kdl", "systemd", "toml", optional. What to write `settings` as: `systemd` is `[Section]` and `key=value` lines.
- `users.<name>.files.<name>.group`: a string, optional. The group that owns the file, such as one a service runs as, to let it read it.
- `users.<name>.files.<name>.hint`: a string, optional. How to see or undo what those files hold, said along with them.
- `users.<name>.files.<name>.mode`: an integer, optional. 0644, or 0400 with secrets in the text.
- `users.<name>.files.<name>.overridden_by`: a list of items that are each a string, optional. Files in your home the program keeps of its own and reads over this one, such as what its settings window saved. A switch that changes this file says so when one of them is there.
- `users.<name>.files.<name>.owner`: a string, optional. Only for text with secrets; root.
- `users.<name>.files.<name>.reload`: a list of items that are each a string, optional. A command run in your session when the file changes, to tell a program already running to read it again, such as `["makoctl", "reload"]`.
- `users.<name>.files.<name>.settings`: any value, optional. The file's contents as TOML, written out in `format`.
- `users.<name>.files.<name>.source`: a file in the configuration, such as `wezterm/wezterm.lua`, optional. The file whose text this is.
- `users.<name>.files.<name>.text`: a string, optional. The file's text, as it's written.

### firefox

- `programs.firefox.policies`: any value, default {}. Firefox's enterprise policies, such as `DisableTelemetry = true` or `ExtensionSettings`, for every user. Updating itself stays off.
- `programs.firefox.settings`: any value, default {}. Firefox's preferences, as `about:config` names them, such as `"browser.startup.homepage" = "https://example.org"`, applied each time it starts. The system's are every user's, and a user's own go over them.
- `users.<name>.programs.firefox.settings`: any value, default {}. Firefox's preferences, as `about:config` names them, such as `"browser.startup.homepage" = "https://example.org"`, applied each time it starts. The system's are every user's, and a user's own go over them.

### firewall

- `networking.firewall.allow_ping`: a boolean, default true. Answer pings, over IPv4 and IPv6.
- `networking.firewall.allowed_tcp_ports`: a list of items that are each an integer from 1 to 65535, default []. TCP ports open on every interface, such as 443 for a web server.
- `networking.firewall.allowed_udp_ports`: a list of items that are each an integer from 1 to 65535, default []. UDP ports open on every interface, such as 51820 for WireGuard.
- `networking.firewall.clamp_mss`: a list of items that are each a table, default []. TCP connections forwarded out of an interface have their segment size clamped, each as `{ out = ..., mss = ..., family = ... }`, for links with a smaller MTU on the way.
- `networking.firewall.enable`: a boolean, default true. Whether it's on.
- `networking.firewall.forward`: a list of items that are each a table, default []. Forwarding allowed from a zone or interface to another, each as `{ source = ..., to = ... }`; replies are allowed back. With any, everything else forwarded through the machine is dropped, so a container runtime's forwarding needs a pair too.
- `networking.firewall.tables.<name>.file`: a file in the configuration, such as `wezterm/wezterm.lua`, required. The nftables file that defines the table.
- `networking.firewall.transparent_proxies`: a boolean, default false. Accept what the kernel hands to a transparent proxy here, as networks for pods do for their proxies. Only programs with the right to change the network make such a proxy.
- `networking.firewall.trusted_interfaces`: a list of items that are each a string, default []. Interfaces whose traffic is always accepted, such as a VPN's.
- `networking.firewall.zones.<name>.drop_spoofed`: a boolean, default false. Drop packets arriving on the zone's interfaces from private, documentation and other ranges no internet host has, before anything else sees them. For an interface facing the internet with public addresses on the far side.
- `networking.firewall.zones.<name>.interfaces`: a list of items that are each a string, default []. The interfaces in the zone; globs like `br*` work. Without any, every interface.
- `networking.firewall.zones.<name>.sources`: a list of items that are each a string, default []. Prefixes the zone's ports are open to, such as `2001:db8:100::/56`. Without any, every source.
- `networking.firewall.zones.<name>.tcp`: a list of items that are each any value, default []. TCP ports open in the zone: numbers, or ranges such as `"30000-32767"`.
- `networking.firewall.zones.<name>.udp`: a list of items that are each any value, default []. UDP ports open in the zone, as `tcp` is.

### fleet

- `services.fleet.enable`: a boolean, default false. Whether it's on.
- `services.fleet.every`: a string, default "30s". How long after one round of asking the next one starts.
- `services.fleet.tell.after`: a string, default "10min". How long a machine or cluster has to be silent or not well before the places in `notify.to` hear `machines_unwell`. They hear `machines_well` once it's over.
- `services.fleet.tell.tags`: a list of items that are each a string, default []. Tell only of machines with one of these tags in starmole, such as to leave laptops out, and of clusters. Without any, of every machine that has answered before.
- `services.fleet.viewers`: a list of items that are each a string, default []. Who may see the page of how the machines are, by starmole's selectors such as `group:admins`: in its console, or with `starmole open NAME/wrath-fleet --port 8000`. They see every machine's line, also of one that wouldn't answer them itself. Without any there's no page.

### fonts

- `fonts.emoji`: a string, default "Noto Color Emoji". The face programs get when they ask for `emoji`, and for emoji in any text. Its package goes in `packages`.
- `fonts.monospace`: a string, default "JetBrainsMono Nerd Font". The face programs get when they ask for `monospace`, for terminals and code. Its package goes in `packages`.
- `fonts.sans`: a string, default "Inter". The face programs get when they ask for `sans-serif`, which most text is. Its package goes in `packages`.
- `fonts.serif`: a string, default "DejaVu Serif". The face programs get when they ask for `serif`. Its package goes in `packages`.

### foreign

- `programs.foreign.enable`: a boolean, default false. Run dynamically linked programs built for other distributions.
- `programs.foreign.libraries`: a list of items that are each a string, default []. Packages whose libraries they find, beside glibc's, the C++ runtime, zlib, OpenSSL, curl and, with a desktop, its graphics and sound.

### fprintd

- `services.fprintd.enable`: a boolean, default false. Log in and use sudo with a fingerprint, tried before the password. `fprintd-enroll` records one.

### fwupd

- `services.fwupd.enable`: a boolean, default false. Whether it's on.
- `services.fwupd.esp`: an absolute path or one starting with `~/`, default "/boot". Where the EFI system partition is mounted, which UEFI capsules go on.
- `services.fwupd.refresh`: a boolean, default false. Fetch the list of firmware updates from the LVFS every day.

### ghostty

- `programs.ghostty.settings`: any value, default {}. Ghostty's settings, such as `font-size = 12` or `keybind = ["ctrl+t=new_tab"]`. The system's are every user's, and a user's own go over them.
- `users.<name>.programs.ghostty.settings`: any value, default {}. Ghostty's settings, such as `font-size = 12` or `keybind = ["ctrl+t=new_tab"]`. The system's are every user's, and a user's own go over them.

### git

- `users.<name>.programs.git.attributes`: a list of items that are each a string, default []. Attributes for every repository, such as `* merge=mergiraf`.
- `users.<name>.programs.git.delta`: a boolean, default false. Show diffs with delta. Its own options go in `settings.delta`.
- `users.<name>.programs.git.email`: a string, optional. Instead of `identity.email`.
- `users.<name>.programs.git.enable`: a boolean, default false. Install git and write `~/.config/git/config`.
- `users.<name>.programs.git.ignores`: a list of items that are each a string, default []. Patterns every repository ignores.
- `users.<name>.programs.git.includes`: a list of items that are each a table, default []. Settings that apply only where a `condition` holds, each as `{ condition = "gitdir:~/work/", settings = { ... } }`.
- `users.<name>.programs.git.lfs`: a boolean, default false. Large files with Git LFS.
- `users.<name>.programs.git.mergiraf`: a boolean, default false. Resolve merge conflicts by syntax with mergiraf, where it knows the language.
- `users.<name>.programs.git.name`: a string, optional. Instead of `identity.name`.
- `users.<name>.programs.git.settings`: any value, default {}. Anything else, as `section.key` or `section.subsection.key`.
- `users.<name>.programs.git.signing_key`: an absolute path or one starting with `~/`, optional. Instead of `identity.signing_key`.

### identity

- `users.<name>.identity.email`: a string, optional. The email commits are made under.
- `users.<name>.identity.name`: a string, optional. The name commits are made under.
- `users.<name>.identity.repositories.<name>.email`: a string, optional. The email used there.
- `users.<name>.identity.repositories.<name>.name`: a string, optional. The name used there.
- `users.<name>.identity.repositories.<name>.sign`: a boolean, optional. `false` to sign nothing there.
- `users.<name>.identity.repositories.<name>.signing_key`: an absolute path or one starting with `~/`, optional. The key that signs there, such as a work key.
- `users.<name>.identity.signing_key`: an absolute path or one starting with `~/`, optional. An SSH private key, or a secret, that signs commits and tags.

### jujutsu

- `users.<name>.programs.jujutsu.delta`: a boolean, default false. Show diffs with delta. Its own options go in git's `settings.delta`.
- `users.<name>.programs.jujutsu.email`: a string, optional. Instead of `identity.email`.
- `users.<name>.programs.jujutsu.enable`: a boolean, default false. Install Jujutsu and write `~/.config/jj/config.toml`.
- `users.<name>.programs.jujutsu.mergiraf`: a boolean, default false. `jj resolve` resolves conflicts by syntax with mergiraf.
- `users.<name>.programs.jujutsu.name`: a string, optional. Instead of `identity.name`.
- `users.<name>.programs.jujutsu.settings`: any value, default {}. Anything else in jj's config, such as `ui.editor`.
- `users.<name>.programs.jujutsu.signing_key`: an absolute path or one starting with `~/`, optional. Instead of `identity.signing_key`.

### kernel

- `hardware.firmware`: a list of items that are each a string, default []. Packages with firmware for the kernel, such as `linux-firmware`.
- `hardware.microcode`: one of "amd", "intel", optional. Update the CPU's microcode early in boot, for this make of CPU.
- `kernel.blacklist`: a list of items that are each a string, default []. Modules never loaded on their own.
- `kernel.initrd_modules`: a list of items that are each a string, default []. Loaded early, for what's needed to reach the disks.
- `kernel.module_options`: a table whose values are each a string, default {}. Options by module, as `modprobe` takes them.
- `kernel.module_packages`: a list of items that are each a string, default []. Packages of modules built for this kernel outside it, such as `zfs-kmod`. A kernel they don't build for is never applied.
- `kernel.modules`: a list of items that are each a string, default []. Loaded at every boot.
- `kernel.package`: a string, default "linux". The kernel and its modules, such as `linux-latest`.
- `kernel.sysctl`: a table whose values are each any value, default {}. Kernel settings by name, such as `vm.swappiness`. `kernel.yama.ptrace_scope = 0` lets a debugger attach to any of your programs, not only those it started.

### keyd

- `services.keyd.keyboards.<name>.ids`: a list of items that are each a string, default ["*"]. Which keyboards, as keyd names them: `*` for every one, or IDs such as `0001:0001` from `keyd monitor`.
- `services.keyd.keyboards.<name>.settings`: any value, default {}. keyd's sections, such as `main.capslock = "overload(control, esc)"` for Escape when tapped and Control when held.

### kubernetes

- `services.kubernetes.access`: a table whose values are each a string, default {}. Who may use the cluster through `wrath cluster login`, each with one of its cluster roles, such as `{ "group:dev" = "view" }`. Callers are named as in `agent.allow`. Other ways to sign in aren't affected.
- `services.kubernetes.behave_as`: one of "1.37", "1.36", "1.35", optional. The minor version before `version`, for control planes to act as after an upgrade. Nodes' kubelets stay at it, nothing new is stored, and the cluster can go back to it. Take it out to finish the upgrade.
- `services.kubernetes.cluster`: a string, default "kubernetes". The cluster's name, as kubeconfigs call it.
- `services.kubernetes.control_plane`: a boolean, optional. Whether this is a control plane, for a role, whose machines' names aren't known here. Otherwise its hostname says.
- `services.kubernetes.control_planes`: a table whose values are each a string, default {}. The machines that run etcd and the API, by hostname, each with the address the others reach it at. One, or three to lose one and go on. Without any, this machine is given a cluster while it runs, with `wrath cluster`.
- `services.kubernetes.enable`: a boolean, default false. Whether it's on.
- `services.kubernetes.endpoint`: a string, optional. A name or an address people reach the API at, for kubeconfigs. A control plane's own address without one.
- `services.kubernetes.kubelet`: any value, default {}. Settings for the kubelet's own configuration, such as `maxPods = 200`.
- `services.kubernetes.labels`: a table whose values are each a string, default {}. Labels the node joins with.
- `services.kubernetes.network`: one of "flannel", "none", default "flannel". What connects pods: `flannel`, or `none` for one you install in the cluster, such as Cilium.
- `services.kubernetes.node_networks`: a list of items that are each a string, default []. The prefixes nodes' addresses are in, such as `["10.0.0.0/24"]`: which of a machine's addresses its node uses, and who the firewall lets reach what only nodes talk to.
- `services.kubernetes.open_firewall`: a boolean, default true. Open the API's port to everyone, and what nodes say to each other to `node_networks`.
- `services.kubernetes.pod_cidr`: a string, default "10.244.0.0/16". Where pods' addresses come from. Each node gets a part of it.
- `services.kubernetes.service_cidr`: a string, default "10.96.0.0/12". Where services' addresses come from. DNS has the tenth.
- `services.kubernetes.services`: one of "kube-proxy", "none", default "kube-proxy". What gives services their addresses on each node: `kube-proxy`, or `none` for a network that does it itself, such as Cilium in place of kube-proxy.
- `services.kubernetes.snapshots.keep`: an integer, default 7. How many of those to keep. Ones you make yourself stay.
- `services.kubernetes.snapshots.when`: a string, default "daily". When control planes save the cluster's state in `/var/lib/kubernetes/snapshots`, as a systemd calendar time.
- `services.kubernetes.tunnel`: one of "vxlan", "wireguard", default "vxlan". How flannel carries packets between nodes. `wireguard` encrypts them, for nodes that reach each other over a network that isn't yours.
- `services.kubernetes.upgrades.failed`: an integer, default 0. How many workers may have failed to upgrade before the rest wait. They count among the `workers` that go at once until they're well.
- `services.kubernetes.upgrades.workers`: an integer, default 1. How many workers may upgrade at once. Control planes always go one at a time, with no worker beside them.
- `services.kubernetes.version`: one of "1.37", "1.36", "1.35", optional. The minor version of Kubernetes, the same on every node. A cluster of several has to say, and a machine on its own gets the newest. It goes up one at a time, and never down, unless `behave_as` has kept the way back.
- `services.kubernetes.workloads`: a boolean, optional. Whether any pod may run on this node. Control planes are kept for the cluster's own unless there's only one.

### mime

- `mime.defaults`: a table whose values are each a string, default {}. The program that opens each type, by its desktop entry, such as `{ "text/html" = "firefox.desktop", "x-scheme-handler/https" = "firefox.desktop" }`. A package the system has must ship each entry.

### network

- `networking.devices.<name>.bond.hash`: one of "layer2", "layer2+3", "layer3+4", "encap2+3", "encap3+4", optional. What picks a port for each flow, such as `layer3+4` for addresses and ports.
- `networking.devices.<name>.bond.lacp_rate`: one of "slow", "fast", optional. How often LACP partners talk, for `802.3ad`.
- `networking.devices.<name>.bond.miimon`: a string, optional. Such as `100ms`.
- `networking.devices.<name>.bond.mode`: one of "balance-rr", "active-backup", "balance-xor", "broadcast", "802.3ad", "balance-tlb", "balance-alb", default "active-backup". How the bond spreads traffic: `active-backup` uses one port at a time, `802.3ad` is LACP, which the switch has to speak too.
- `networking.devices.<name>.kind`: one of "bond", "vlan", "bridge", "vrf", "dummy", required. What sort of device.
- `networking.devices.<name>.members`: a list of items that are each a string, default []. For a bond or bridge, what joins it: links, devices, or interface names.
- `networking.devices.<name>.mtu`: an integer, optional. The device's MTU, such as 9000.
- `networking.devices.<name>.on`: a string, optional. For a VLAN, the interface it's on: a device, a link, or an interface name.
- `networking.devices.<name>.sections.<name>`: a table whose values are each a string, default {}. Settings for the `.netdev` file's section of this name, such as `Bridge.STP = "yes"`.
- `networking.devices.<name>.table`: an integer, optional. For a VRF, its routing table.
- `networking.devices.<name>.vlan`: an integer from 1 to 4094, optional. For a VLAN, its id.
- `networking.dns.cache`: one of "yes", "no", "no-negative", optional. Cache answers. `no-negative` caches only names that exist.
- `networking.dns.dns_over_tls`: one of "yes", "no", "opportunistic", optional. Ask over TLS. `opportunistic` falls back to plain DNS where the server has no TLS.
- `networking.dns.dnssec`: one of "yes", "no", "allow-downgrade", optional. Check DNSSEC signatures. `allow-downgrade` checks them where the server supports it.
- `networking.dns.fallback`: a list of items that are each a string, default []. Servers to use when no network provides one.
- `networking.links.<name>.match.driver`: a string, optional. Such as `mlx5_core`.
- `networking.links.<name>.match.mac`: a string, optional. The port's permanent MAC address.
- `networking.links.<name>.match.names`: a list of items that are each a string, default []. Names the kernel gave the ports; globs like `enp*` work.
- `networking.links.<name>.match.path`: a string, optional. Such as `pci-0000:41:00.*`.
- `networking.links.<name>.mtu`: an integer, optional. The ports' MTU, such as 9000.
- `networking.links.<name>.ring_buffers.rx`: an integer, optional. Receive ring entries, such as 4096.
- `networking.links.<name>.ring_buffers.tx`: an integer, optional. Transmit ring entries, such as 4096.
- `networking.links.<name>.sections.<name>`: a table whose values are each a string, default {}. Settings for the `.link` file's section of this name, such as `Link.WakeOnLan = "magic"`.
- `networking.lldp.announce`: a boolean, default false. Tell the switch at the other end of each port this machine's name and which of its ports it is.
- `networking.lldp.listen`: one of "switches", "all", "off", default "switches". Whose LLDP announcements to keep, which `wrath status --hardware` shows for each port: those of `switches` and routers, `all` of them, such as other servers', or none.
- `networking.loopback.addresses`: a list of items that are each a string, default []. Addresses on `lo` besides its own, such as `fd00::1/128` for a service announced over BGP.
- `networking.networks.<name>.accept_ra`: a boolean, optional. Accept IPv6 router advertisements.
- `networking.networks.<name>.addresses`: a list of items that are each a string, default []. Static addresses with their prefix length, such as `2001:db8::10/64`. A machine value works, as `${machine.address}/64`.
- `networking.networks.<name>.dhcp`: one of "yes", "no", "ipv4", "ipv6", default "yes". Which addresses DHCP configures: `no` for an interface with static addresses.
- `networking.networks.<name>.forwarding`: a boolean, optional. Forward packets arriving on this interface, over IPv4 and IPv6.
- `networking.networks.<name>.ignore_carrier_loss`: a string, optional. How long to keep the configuration when the link drops, such as `3s`.
- `networking.networks.<name>.ipv6_privacy`: a boolean, default false. Use temporary IPv6 addresses.
- `networking.networks.<name>.match`: a list of items that are each a string, required. Interface names to configure; globs like `enp*` work.
- `networking.networks.<name>.mtu`: an integer, optional. The interface's MTU, such as 9000.
- `networking.networks.<name>.priority`: an integer from 0 to 99, default 50. Orders the file among others; the first file matching an interface applies.
- `networking.networks.<name>.required_for_online`: a boolean, default true. Whether the machine needs this network to count as online.
- `networking.networks.<name>.routes`: a list of items that are each a table, default []. Static routes, each with `to` (the default route without one), `via`, `table` (a VRF's name, a number or `main`) and `metric`.
- `networking.networks.<name>.rp_filter`: one of "strict", "loose", "off", optional. IPv4 reverse path filtering on this interface. The kernel uses the higher of this and `net.ipv4.conf.all.rp_filter` (off 0, strict 1, loose 2), so `off` needs that off too.
- `networking.networks.<name>.rules`: a list of items that are each a table, default []. Policy routing rules, each with `table` and any of `source`, `to`, `incoming`, `priority` and `family`.
- `networking.networks.<name>.sections.<name>`: a table whose values are each a string, default {}. Settings for the `.network` file's section of this name, such as `Network.LLDP = "yes"`.
- `networking.networks.<name>.vrf`: a string, optional. The VRF device this interface belongs to.

### networkd

- `networking.online`: one of "all", "any", optional. When the machine counts as online, for what waits for the network: once `all` the networks it needs are up, or `any` one of them. The default is `any` with DHCP on every wired interface, and `all` with networks described one by one.

### nginx

- `services.nginx.<name>.boot_health`: a boolean, default false. A boot counts as good only once this service runs, so a generation where it doesn't come up goes back to the last good one.
- `services.nginx.<name>.enable`: a boolean, default false. Run this instance.
- `services.nginx.<name>.open_firewall`: a boolean, default false. Open `port` in the firewall, so other machines reach it.
- `services.nginx.<name>.port`: an integer from 1 to 65535, default 80. The port its sites listen on.
- `services.nginx.<name>.sites.<name>.domains`: a list of items that are each a string, default []. The names the site answers to, such as `example.org`.
- `services.nginx.<name>.sites.<name>.proxy`: a string, optional. A server to pass requests to instead, such as `http://127.0.0.1:3000`.
- `services.nginx.<name>.sites.<name>.root`: an absolute path or one starting with `~/`, optional. A directory of files to serve.

### niri

- `programs.niri.settings`: any value, default {}. niri's settings, over its defaults, written as KDL: a table is a section and `true` a flag such as `prefer-no-csd`. `match = { app-id = "firefox" }` and a bind's `allow-when-locked` are properties, and in a rule `true` is given, as `open-floating true`. A key can carry arguments, such as `'output "eDP-1"'`, and a list of tables or lists repeats a node, such as `spawn-at-startup`.
- `users.<name>.programs.niri.settings`: any value, default {}. niri's settings, over its defaults, written as KDL: a table is a section and `true` a flag such as `prefer-no-csd`. `match = { app-id = "firefox" }` and a bind's `allow-when-locked` are properties, and in a rule `true` is given, as `open-floating true`. A key can carry arguments, such as `'output "eDP-1"'`, and a list of tables or lists repeats a node, such as `spawn-at-startup`.

### noctalia

- `programs.noctalia.settings`: any value, default {}. noctalia's settings, as in its `config.toml`, such as `bar.main.position = "top"`. The system's are every user's, and a user's own go over them.
- `users.<name>.programs.noctalia.settings`: any value, default {}. noctalia's settings, as in its `config.toml`, such as `bar.main.position = "top"`. The system's are every user's, and a user's own go over them.

### notify

- `notify.by`: one of "machine", "coordinator", "none", default "machine". Who sends them: the machine itself, a fleet's coordinator, or nobody. Without a place to send to, `status` and the login notice still say.
- `notify.events`: a list of items that are each one of "boot_failed", "disk_failed", "machines_unwell", "machines_well", "upgrade_failed", default []. The events that are sent: `boot_failed`, `upgrade_failed`, `disk_failed`, and from the machine with `services.fleet`, `machines_unwell` and `machines_well`. Without any, all of them.
- `notify.to.<name>.command`: a list of items that are each a string, default []. For `command`: a program and its arguments, given the event as JSON on stdin.
- `notify.to.<name>.events`: a list of items that are each one of "boot_failed", "disk_failed", "machines_unwell", "machines_well", "upgrade_failed", default []. The events this place hears. Without any, those in `notify.events`.
- `notify.to.<name>.kind`: one of "webhook", "command", required. How events get there: posted to `url`, or given to `command`.
- `notify.to.<name>.url`: a string, optional. For `webhook`: where the event is posted as JSON. It can be a secret.

### nushell

- `users.<name>.programs.nushell.aliases`: a table whose values are each a string, default {}. Aliases by name, such as `{ ll = "ls -l" }`.
- `users.<name>.programs.nushell.enable`: a boolean, default false. Nushell with these settings for a user whose login shell is another.
- `users.<name>.programs.nushell.init`: a string, default "". Lines of Nushell run after the rest, in every Nushell.
- `users.<name>.programs.nushell.settings`: any value, default {}. Nushell's own settings, as in `$env.config`, such as `show_banner = false`.

### nvidia

- `hardware.nvidia.enable`: a boolean, default false. Whether it's on.

### ollama

- `services.ollama.acceleration`: one of "auto", "cpu", "rocm", "vulkan", "cuda", default "auto". Which GPUs to use; `auto` picks what the system's packages support.
- `services.ollama.enable`: a boolean, default false. Whether it's on.
- `services.ollama.environment`: a table whose values are each a string, default {}. More environment variables for the service, such as `OLLAMA_KEEP_ALIVE = "1h"`.
- `services.ollama.host`: a string, default "127.0.0.1". Address to listen on.
- `services.ollama.open_firewall`: a boolean, default false. Open `port` in the firewall, for a `host` other machines reach.
- `services.ollama.port`: an integer from 1 to 65535, default 11434. The port its API listens on.
- `services.ollama.rocm_gfx`: a string, optional. The GPU model ROCm should assume, such as `11.0.0`, when it misdetects one.

### packages

- `packages`: a list of items that are each a string, default []. Packages for everyone on the machine, or in the project's shell, such as `ripgrep`. `wrath search` finds them.

### pam

- `security.pam.services.<name>.account`: a list of items that are each a table, default []. Rules for whether an account may log in now, such as `pam_unix.so`.
- `security.pam.services.<name>.auth`: a list of items that are each a table, default []. Rules for who someone is: a password, a fingerprint or a key.
- `security.pam.services.<name>.password`: a list of items that are each a table, default []. Rules for changing a password.
- `security.pam.services.<name>.session`: a list of items that are each a table, default []. Rules run as a session starts and ends, such as `pam_systemd.so`.

### pcscd

- `services.pcscd.enable`: a boolean, default false. Whether it's on.
- `services.pcscd.users`: a list of items that are each a string, default []. Users who may use cards from outside a session at the machine too, such as over SSH or from a service of theirs like a GnuPG agent systemd starts.

### podman

- `programs.podman.enable`: a boolean, default false. Whether it's on.
- `programs.podman.search_registries`: a list of items that are each a string, default ["docker.io"]. Registries a short image name such as `alpine` is looked for in, in order.

### printing

- `services.printing.enable`: a boolean, default false. Whether it's on.
- `services.printing.usb`: a boolean, default true. Print to USB printers that speak IPP over USB, as most made since 2015 do, through ipp-usb.

### program-settings

- `programs.alacritty.settings`: any value, optional. Written as toml to `/etc/xdg/alacritty/alacritty.toml`, where alacritty reads it.
- `programs.chromium.policies`: any value, optional. Written as json to `/etc/chromium/policies/managed/wrath.json`, where chromium reads it.
- `programs.chromium.recommended`: any value, optional. Written as json to `/etc/chromium/policies/recommended/wrath.json`, where chromium reads it.
- `programs.fuzzel.settings`: any value, optional. Written as ini to `/etc/xdg/fuzzel/fuzzel.ini`, where fuzzel reads it.
- `users.<name>.programs.alacritty.settings`: any value, optional. Written as toml to `alacritty/alacritty.toml`, where alacritty reads it.
- `users.<name>.programs.bat.settings`: any value, optional. Written as flags to `bat/config`, where bat reads it.
- `users.<name>.programs.direnv.settings`: any value, optional. Written as toml to `direnv/direnv.toml`, where direnv reads it.
- `users.<name>.programs.fuzzel.settings`: any value, optional. Written as ini to `fuzzel/fuzzel.ini`, where fuzzel reads it.
- `users.<name>.programs.gh.settings`: any value, optional. Written as json to `gh/config.yml`, where gh reads it.
- `users.<name>.programs.helix.languages`: any value, optional. Written as toml to `helix/languages.toml`, where helix reads it.
- `users.<name>.programs.helix.settings`: any value, optional. Written as toml to `helix/config.toml`, where helix reads it.
- `users.<name>.programs.zellij.settings`: any value, optional. Written as kdl to `zellij/config.kdl`, where zellij reads it.

### rbw

- `users.<name>.programs.rbw.enable`: a boolean, default false. Install rbw and pinentry, and write rbw's settings.
- `users.<name>.programs.rbw.settings`: any value, default {}. rbw's settings, such as `email`, `base_url` and `lock_timeout`. `pinentry` defaults to `pinentry-auto` on a desktop and `pinentry-curses` elsewhere.

### restic

- `services.restic.backups.<name>.environment`: an absolute path or one starting with `~/`, optional. A file of `NAME=value` lines for restic, such as the bucket's `AWS_ACCESS_KEY_ID` and `AWS_SECRET_ACCESS_KEY`, usually a secret.
- `services.restic.backups.<name>.exclude`: a list of items that are each a string, default []. Patterns for what it leaves out, as restic's `--exclude` takes them, such as `node_modules` or `*/target`.
- `services.restic.backups.<name>.initialize`: a boolean, default true. Whether the first backup makes the repository when there's none there yet.
- `services.restic.backups.<name>.password`: an absolute path or one starting with `~/`, required. A file with the repository's password, usually a secret: `{ secret = "restic-password" }`.
- `services.restic.backups.<name>.paths`: a list of items that are each a string, default []. What it copies.
- `services.restic.backups.<name>.repository`: a string, required. Where backups go, as restic names it, such as `s3:https://hel1.your-objectstorage.com/bucket` or `/mnt/backup`.
- `services.restic.backups.<name>.user`: a string, default "root". Who it runs as, who has to be able to read every path.
- `services.restic.backups.<name>.when`: a string, default "hourly". When it runs, as a systemd calendar time.

### secrets

- `secrets.<name>.file`: a string, optional. The encrypted file, relative to the configuration. Defaults to `secrets/<name>.age`.
- `secrets.<name>.group`: a string, optional. Defaults to the owner's group.
- `secrets.<name>.mode`: an integer, default 256. Its permissions, such as `0o440` to let the group read it too.
- `secrets.<name>.owner`: a string, default "root". The user who owns the decrypted file, such as the one a service runs as.
- `secrets.<name>.path`: an absolute path or one starting with `~/`, optional. Another place to link the decrypted file from, such as a key in a home directory.
- `secrets.<name>.recipients`: a list of items that are each a string, optional. Public keys it's encrypted to, instead of everyone in `system.secret_recipients`, to keep it from machines that have other secrets here.
- `system.secret_identities`: a list of items that are each an absolute path or one starting with `~/`, default ["/etc/ssh/ssh_host_ed25519_key"]. Private keys on the machine that decrypt its secrets.
- `system.secret_recipients`: a list of items that are each a string, default []. Public keys `wrath secret` encrypts to: the machine's host key, and the keys of whoever edits its secrets.

### session

- `users.<name>.environment`: a table whose values are each a string, default {}. Variables every session of the user has. Values may refer to others as `$NAME`.

### ssh

- `services.ssh.boot_health`: a boolean, default false. A boot counts as good only once this service runs, so a generation where it doesn't come up goes back to the last good one.
- `services.ssh.enable`: a boolean, default false. Whether it's on.
- `services.ssh.open_firewall`: a boolean, default true. Open `port` in the firewall. Turn it off to reach SSH only over a VPN.
- `services.ssh.password_authentication`: a boolean, default false. Also let people log in with a password.
- `services.ssh.port`: an integer from 1 to 65535, default 22. The port sshd listens on.
- `users.<name>.authorized_keys`: a list of items that are each a string, default []. Public keys that can log in as this user over SSH.

### ssh-client

- `users.<name>.programs.ssh.agent`: one of "none", "openssh", "gpg", default "none". The agent that keeps keys unlocked for the session, which `SSH_AUTH_SOCK` points at: OpenSSH's `ssh-agent`, or `gpg-agent`, which also has the keys on an OpenPGP card or YubiKey.
- `users.<name>.programs.ssh.agent_socket`: a string, optional. The socket of an agent another program runs, such as a password manager's, for `SSH_AUTH_SOCK`.
- `users.<name>.programs.ssh.enable`: a boolean, default false. Write `~/.ssh/config`.
- `users.<name>.programs.ssh.hosts`: a table whose values are each any value, default {}. Settings for each `Host` pattern, such as `"*".ServerAliveInterval = 15`, or a `Match` line. `*` comes last, since ssh takes the first value it finds.
- `users.<name>.programs.ssh.includes`: a list of items that are each a string, default []. Files ssh reads first, such as `~/.ssh/config.d/*.conf`.

### starmole

- `services.starmole.allow`: a list of items that are each a table, default []. What members may do here.
- `services.starmole.boot_health`: a boolean, default false. A boot counts as good only once this service runs, so a generation where it doesn't come up goes back to the last good one.
- `services.starmole.enable`: a boolean, default false. Whether it's on.
- `services.starmole.network.address_lookup`: a boolean, default true. Publish and look up addresses. Without it, peers need `addrs`.
- `services.starmole.network.id`: a string, optional. What `starmole net init` printed. Without it, config.toml is kept by hand.
- `services.starmole.network.issuer`: a string, optional. The node id that renews this machine's certificate.
- `services.starmole.network.port`: an integer from 1 to 65535, optional. UDP port to listen on.
- `services.starmole.network.relays`: a list of items that are each a string, default ["default"]. `default` for the public relays, or URLs of your own. Empty turns relaying off.
- `services.starmole.open_firewall`: a boolean, default true. Open `network.port`.
- `services.starmole.operators`: a list of items that are each a string, optional. Who may use the daemon besides root. Defaults to the users in `wheel`.
- `services.starmole.peers`: a list of items that are each a table, default []. Machines known by node id, without certificates.
- `services.starmole.services.<name>.connect`: a string, required. `IP:PORT` or a Unix socket's path.
- `services.starmole.services.<name>.identity`: a boolean, default false. Start each connection with a line saying which machine calls.
- `services.starmole.settings`: any value, default {}. Anything else starmole's config.toml takes, such as `tun = { enable = true }` or what `expose` lets others forward to.
- `services.starmole.sign_in.addrs`: a list of items that are each a string, default []. `IP:PORT` addresses to reach it at, needed without `network.address_lookup`.
- `services.starmole.sign_in.node`: a string, optional. The node id of the auth service to get this machine's certificate from by its identity, the SSH host key the fleet's repository has the public half of. The daemon signs in by itself when it has no certificate, and again before the one it got ends, so a machine just installed, reset with `--install` or off for longer than a certificate lasts joins with no invite. Once it has learned the network's policy, that says where the auth service is.
- `services.starmole.sign_in_service`: an absolute path or one starting with `~/`, optional. Be the auth service machines sign in at by their identity, checked against the fleet's configuration at this path, such as `/etc/wrath`, with `machines.toml` and each machine's identity. Whoever holds the network key names this machine one with `starmole net auth add NAME --kinds wrath --names PATTERN --tags ROLES --max-ttl 1d`: a machine signing in gets its name and its role as its tag. It holds no key that decrypts secrets.

### state

- `state.directories`: a list of items that are each a string, default []. Kept as they are.
- `state.files`: a list of items that are each a string, default []. Single files to keep, such as `/etc/machine-id`.
- `users.<name>.state.directories`: a list of items that are each a string, default []. Directories in the home to keep, such as `.ssh` or `Documents`.
- `users.<name>.state.files`: a list of items that are each a string, default []. Single files in the home to keep, such as `.zsh_history`.

### syncthing

- `services.syncthing.<name>.cert`: an absolute path or one starting with `~/`, optional. A file with the device's certificate, or a secret.
- `services.syncthing.<name>.config_dir`: an absolute path or one starting with `~/`, optional. Defaults to `.config/syncthing` in the data directory.
- `services.syncthing.<name>.data_dir`: an absolute path or one starting with `~/`, default "/var/lib/syncthing". Its home, where its database is kept.
- `services.syncthing.<name>.devices.<name>.addresses`: a list of items that are each a string, default ["dynamic"]. Where to reach it, such as `tcp://nas.lan:22000`. `dynamic` finds it by discovery.
- `services.syncthing.<name>.devices.<name>.id`: a string, required. The device ID, as Syncthing shows it.
- `services.syncthing.<name>.folders.<name>.devices`: a list of items that are each a string, default []. Names of devices to share with.
- `services.syncthing.<name>.folders.<name>.label`: a string, optional. The name Syncthing shows for it.
- `services.syncthing.<name>.folders.<name>.path`: an absolute path or one starting with `~/`, required. Where the folder is; `~/` is the instance user's home.
- `services.syncthing.<name>.folders.<name>.versioning.params`: a table whose values are each a string, default {}. Settings for the versioning `type`, such as `keep = "10"` for `simple`.
- `services.syncthing.<name>.folders.<name>.versioning.type`: one of "none", "simple", "staggered", "trashcan", "external", default "none". How old versions of changed or deleted files are kept, if at all.
- `services.syncthing.<name>.group`: a string, optional. Defaults to `syncthing` for the default user, else `users`.
- `services.syncthing.<name>.key`: an absolute path or one starting with `~/`, optional. A file with the device's private key, or a secret.
- `services.syncthing.<name>.open_firewall`: a boolean, default false. Open the sync port, 22000, and local discovery's, 21027.
- `services.syncthing.<name>.port`: an integer from 1 to 65535, default 8384. Port of the web interface on localhost.
- `services.syncthing.<name>.user`: a string, default "syncthing". The user it runs as, such as yourself to sync folders in your home.

### system

- `system.hostname`: a string, optional. The machine's hostname. Without one, the machine's name.
- `system.timezone`: a string, default "UTC". The time zone, as tzdata names it, such as `Europe/Stockholm`.

### tailscale

- `services.tailscale.boot_health`: a boolean, default false. A boot counts as good only once this service runs, so a generation where it doesn't come up goes back to the last good one.
- `services.tailscale.enable`: a boolean, default false. Whether it's on.
- `services.tailscale.flags`: a list of items that are each a string, default []. More flags for tailscaled.
- `services.tailscale.interface`: a string, default "tailscale0". The name of the tailnet's interface.
- `services.tailscale.open_firewall`: a boolean, default false. Open the UDP port.
- `services.tailscale.port`: an integer from 1 to 65535, default 41641. UDP port for direct connections.
- `services.tailscale.trust_interface`: a boolean, default false. Accept all traffic arriving over the tailnet.

### time

- `time.servers`: a list of items that are each a string, default []. The time servers it asks, such as `ntp.example.com`. Without any, those the network hands out over DHCP, and then the public NTP pool.
- `time.sync`: a boolean, default true. Whether the clock is set from time servers over the network.

### units

- `units`: a table whose values are each any value, default {}. systemd units by name, each with its sections, such as `Service.ExecStart`. A timer starts with the machine unless it has an `Install` section.

### updates

- `updates.after`: a list of items that are each a string, default []. Machines that go first, by name, such as `["test-1", "test-2"]`. This one takes a release on its own once more than half of them answer and none that does says it isn't good. They need `updates.soak`, and `get:release` in `agent.allow` for this machine. An urgent release doesn't wait.
- `updates.automatic`: a string, optional. When to upgrade from `updates.from` on its own, as a systemd calendar time such as `daily`, spread over an hour so machines don't all fetch at once.
- `updates.build`: a boolean, default true. Whether an automatic upgrade builds what no cache has. With `false` it waits, and upgrades once a cache has everything, which suits a machine that builds slowly or can't build at all.
- `updates.checks.<name>.run`: a string, required. A shell command, run as root with the new system's programs. It exits with 0 to go on, 75 for not yet and anything else for no, and the last line it prints says why. It may run many times, so it should change nothing. One that takes over a minute counts as not yet.
- `updates.checks.<name>.within`: a string, default "30min". How long it may say not yet before the upgrade fails, such as `30min` or `2h`. The next upgrade asks again.
- `updates.clean`: a boolean, default true. Whether an automatic upgrade that worked then removes older generations, keeping `updates.keep`, and what only they used, as `wrath clean` does.
- `updates.from`: a string, optional. Where machines running this configuration upgrade from, such as `github:owner/repo//dir`. `wrath apply` with no configuration given fetches the newest commit there.
- `updates.halted_by`: a list of items that are each a string, default []. SSH keys that halt releases, as `ssh-ed25519 AAAA...` lines: this machine passes over a release one of them halted. Those in `updates.signed_by` can too. These sign nothing else, so they suit people on call and monitoring.
- `updates.keep`: an integer, default 3. How many generations before the current one an automatic upgrade keeps when it cleans.
- `updates.over`: a string, optional. How long to spread the machines with `updates.after` over, such as `6h`, from when the last of those that go first called a release good. Each has a place of its own in that time, another one for each release. An urgent release goes to all of them at once.
- `updates.reboot`: a boolean, default false. Whether the machine reboots when an automatic upgrade has changes that wait for a boot. Modules with a say in it, such as Kubernetes, have it first.
- `updates.release_warn`: an integer, default 30. After how many days without a new release a machine says so at login, since where releases are kept may be holding them back.
- `updates.releases`: a string, optional. Where releases are kept, when not on the `wrath-releases` branch of the GitHub repository `updates.from` names: `github:owner/repo/branch` or `path:DIR`.
- `updates.signatures`: an integer, default 1. How many of the keys in `updates.signed_by` must sign a release before this machine applies it. Roles can differ: test machines may take what CI signed, production what a person signed too.
- `updates.signed_by`: a list of items that are each a string, default []. SSH keys that sign releases this machine follows, as `ssh-ed25519 AAAA...` lines. With any listed, the machine applies only releases signed by `updates.signatures` of them, instead of the newest commit.
- `updates.soak`: a string, optional. For machines that go first: how long a release has to run here, with no failed unit and everything well, before it's good, such as `2h` or `1d`. Until then the machine takes no newer one, unless something is wrong. A reboot starts the time over. `wrath status` says how it's going, and so does the agent to those allowed `get:release`.
- `updates.switch`: one of "auto", "now", "boot", default "auto". What an automatic upgrade does: `now` switches, `boot` makes it the system booted next, and `auto` switches when every change takes effect live or at the next login, and otherwise waits for the next boot.
- `updates.token`: an absolute path or one starting with `~/`, optional. A GitHub token that can read `updates.from`, and the private sources its lock pins, such as `{ secret = "github-token" }`. Without it, upgrades use `GH_TOKEN` or the token `gh` is logged in with.

### user-services

- `users.<name>.services.<name>.autostart`: a boolean, default true. Whether it starts on its own: with the session for a home, with `wrath up` for a project. Otherwise it's started by hand.
- `users.<name>.services.<name>.command`: a list of items that are each a string, required. The program and its arguments. Programs on PATH need no path.
- `users.<name>.services.<name>.description`: a string, optional. What it is, shown in status and logs. Its name without one.
- `users.<name>.services.<name>.environment`: a table whose values are each a string, default {}. Environment variables it runs with, such as `PORT = "8080"`.
- `users.<name>.services.<name>.needs`: a list of items that are each a string, default []. Other services of the same home or project, which start first.
- `users.<name>.services.<name>.ready`: a string, default "started". When it counts as started: `started`, `exit` for a task that runs once, or `tcp:PORT` once something listens there.
- `users.<name>.services.<name>.restart`: one of "on-failure", "always", "never", default "on-failure". When it's started again after it stops.
- `users.<name>.services.<name>.systemd`: any value, default {}. Unit settings only systemd has, by section, such as `Service.Nice`.

### users

- `users.<name>.description`: a string, optional. The user's full name, or what a system account is for.
- `users.<name>.extra_groups`: a list of items that are each a string, default []. Other groups the user is in, such as `wheel` for sudo.
- `users.<name>.group`: a string, default "users". The primary group.
- `users.<name>.home`: an absolute path or one starting with `~/`, optional. The home directory. `/home/<name>` without it, or `/var/empty` for a system account.
- `users.<name>.initial_hashed_password`: a string, optional. The password hash a new account starts with. `passwd` on the machine replaces it.
- `users.<name>.linger`: a boolean, default false. Start the user's services at boot instead of at their first login. Without it, lingering turned on with `loginctl` is turned off again.
- `users.<name>.packages`: a list of items that are each a string, default []. Packages for this user alone, on their PATH, such as `ripgrep`.
- `users.<name>.shell`: a string, optional. The login shell: `bash`, `zsh`, `fish` or `nushell`, which the system then has, or the path of another. Bash when unset.
- `users.<name>.system`: a boolean, default false. An account for a service to run as, which nobody logs in to.
- `users.<name>.uid`: an integer, optional. The user's id, such as 1000, to match another machine's. One is picked without it.

### wireless

- `networking.wireless.country`: a string, optional. The country whose radio rules apply, such as `SE`.
- `networking.wireless.enable`: a boolean, default false. Whether it's on.
- `networking.wireless.power_save`: a boolean, default true. Whether the card saves power between packets. Turn it off for a card that stays connected but stops passing traffic after a while.

### zen

- `programs.zen.policies`: any value, default {}. Zen's enterprise policies, such as `DisableTelemetry = true` or `ExtensionSettings`, for every user. Updating itself stays off.
- `programs.zen.settings`: any value, default {}. Zen's preferences, as `about:config` names them, such as `"browser.startup.homepage" = "https://example.org"`, applied each time it starts. The system's are every user's, and a user's own go over them.
- `users.<name>.programs.zen.settings`: any value, default {}. Zen's preferences, as `about:config` names them, such as `"browser.startup.homepage" = "https://example.org"`, applied each time it starts. The system's are every user's, and a user's own go over them.

### zfs

- `zfs.enable`: a boolean, default false. Whether it's on.
- `zfs.pools`: a list of items that are each a string, default []. Pools to scrub and trim, by name. Every pool found is imported either way.
- `zfs.scrub`: one of "weekly", "monthly", "off", default "monthly". How often each pool is read through and checked against its checksums.
- `zfs.trim`: one of "weekly", "monthly", "off", default "weekly". How often each pool tells its SSDs which blocks are free.

### zram

- `zram.algorithm`: a string, default "zstd". How it compresses, such as `lz4` for speed over size.
- `zram.enable`: a boolean, default false. Whether it's on.
- `zram.size`: a string, default "ram / 2". How big it is, as an expression of `ram`, in megabytes.

### zsh

- `users.<name>.programs.zsh.aliases`: a table whose values are each a string, default {}. Aliases by name, such as `{ ll = "ls -l" }`.
- `users.<name>.programs.zsh.completion`: a boolean, default true. zsh's own completion.
- `users.<name>.programs.zsh.enable`: a boolean, default false. zsh with these settings for a user whose login shell is another.
- `users.<name>.programs.zsh.history`: an integer, default 10000. How many commands it keeps.
- `users.<name>.programs.zsh.init`: a string, default "". Lines run after the rest, in every interactive zsh.
- `users.<name>.programs.zsh.options`: a list of items that are each a string, default []. zsh options to turn on, such as `share_history`.

## A project's `wrath.toml`

### builds

- `builds.<name>.options`: any value, default {}. Values for the options the package's recipe declares, such as `enableTiny`.
- `builds.<name>.package`: a string, optional. The package to start from. Without one, the package with the build's name.
- `builds.<name>.patches`: a list of items that are each a string, default []. Patch files to apply, relative to the configuration.

### environment

- `environment`: a table whose values are each a string, default {}. Variables the project's shell has. Values may refer to others as `$NAME`.

### packages

- `packages`: a list of items that are each a string, default []. Packages for everyone on the machine, or in the project's shell, such as `ripgrep`. `wrath search` finds them.

### project-services

- `services.<name>.autostart`: a boolean, default true. Whether it starts on its own: with the session for a home, with `wrath up` for a project. Otherwise it's started by hand.
- `services.<name>.command`: a list of items that are each a string, required. The program and its arguments. Programs on PATH need no path.
- `services.<name>.description`: a string, optional. What it is, shown in status and logs. Its name without one.
- `services.<name>.environment`: a table whose values are each a string, default {}. Environment variables it runs with, such as `PORT = "8080"`.
- `services.<name>.needs`: a list of items that are each a string, default []. Other services of the same home or project, which start first.
- `services.<name>.ready`: a string, default "started". When it counts as started: `started`, `exit` for a task that runs once, or `tcp:PORT` once something listens there.
- `services.<name>.restart`: one of "on-failure", "always", "never", default "on-failure". When it's started again after it stops.
- `services.<name>.systemd`: any value, default {}. Unit settings only systemd has, by section, such as `Service.Nice`.

### scripts

- `scripts`: a table whose values are each a string, default {}. Commands of the project's own: each runs with `/bin/sh` in the project's environment, its arguments in `"$@"`.
