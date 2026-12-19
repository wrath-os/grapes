# A Kubernetes node. A cluster is the machines whose configurations share these options: those in
# `control_planes` run etcd and the API, and any other is a worker. A machine that lists none waits
# to be given a cluster while it runs: one is made with `kube create` and `bootstrap`, and the rest
# are let in with `kube request`, `admit` and `join`.
#
# Every part is a package run by systemd, so a node needs no registry to be one. What depends on the
# machine or the moment, its address, its certificates and joining etcd, is left to the scripts
# beside this module, which are commands too.

# Where the scripts put what units read, remade at every boot, and what they keep.
RUN = "/run/kubernetes"
PKI = "/var/lib/kubernetes/pki"
NODE = RUN + "/node.env"
# The minor versions there are, newest first. The newest one's packages are the defaults, and
# the others are lines of them, such as `kubelet@1.36`.
VERSIONS = ["1.37", "1.36", "1.35"]
KUBELET_CONFIG = "/etc/kubernetes/kubelet.json"
PROXY_CONFIG = "/etc/kubernetes/kube-proxy.json"
FLANNEL_CONFIG = "/etc/kubernetes/flannel.json"
COREFILE = "/etc/kubernetes/Corefile"
BALANCER_CONFIG = "/etc/kubernetes/haproxy.cfg"
ACCESS = "/etc/kubernetes/access.json"
AUDIT = "/etc/kubernetes/audit.json"
NAMES = "/etc/kubernetes/names.json"
CONTAINERD_CONFIG = "/etc/containerd/config.toml"

# What a worker that was let into a cluster joined with. It's there once the machine is in one, and
# no generation changes it.
MEMBERSHIP = "/var/lib/kubernetes/membership.json"

# The kubelet's credentials in the cluster, which what else runs on the node uses too.
KUBECONFIG = "/var/lib/kubelet/kubeconfig"

# Any node reaches the API here, whichever control planes answer.
BALANCER = "127.0.0.1:7445"

KEYS = "kubernetes-control-plane"
JOIN = "kubernetes-node"
BIN = "/run/system/bin/"

# The UDP ports each way of carrying pods' packets between nodes listens on.
TUNNEL_PORTS = {"vxlan": [8472], "wireguard": [51820]}

# How many seconds apart a node says how it is.
REPORT_EVERY = 30

def nth_address(ctx: Context, at: str, cidr: str, n: int) -> str:
    """The address `n` places into an IPv4 prefix."""
    address, _, bits = cidr.partition("/")
    numbers = [int(p) if p.isdigit() else 256 for p in address.split(".") + [bits]]
    if len(numbers) != 5 or max(numbers) > 255 or numbers[4] > 28:
        ctx.error(at, "`%s` isn't an IPv4 prefix such as `10.96.0.0/12`" % cidr)
        return address
    value = 0
    for number in numbers[:4]:
        value = value * 256 + number
    beyond = 1 << (32 - numbers[4])
    value += n - value % beyond
    return ".".join([str((value >> shift) & 255) for shift in [24, 16, 8, 0]])

def binding(
        name: str,
        role: str,
        kind: str,
        subject: str,
        namespace: str = "") -> dict[str, typing.Any]:
    """Gives the user or group `subject` a cluster role, or a role in `namespace`."""
    scope = "" if namespace else "Cluster"
    return {
        "apiVersion": "rbac.authorization.k8s.io/v1",
        "kind": scope + "RoleBinding",
        "metadata": {"name": name} | ({"namespace": namespace} if namespace else {}),
        "roleRef": {
            "apiGroup": "rbac.authorization.k8s.io",
            "kind": scope + "Role",
            "name": role,
        },
        "subjects": [{"apiGroup": "rbac.authorization.k8s.io", "kind": kind, "name": subject}],
    }

def access(roles: dict[str, str], assignable: bool) -> dict[str, typing.Any]:
    """Who may do what in the cluster before anyone says more: nodes join and run their part of
    the network, and `wrath:admins`, whom `kube kubeconfig` signs certificates for, do anything."""
    signing = "system:certificates.k8s.io:certificatesigningrequests:"
    return {"apiVersion": "v1", "kind": "List", "items": [
        {
            "apiVersion": "rbac.authorization.k8s.io/v1",
            "kind": "ClusterRole",
            "metadata": {"name": "wrath:node"},
            "rules": [
                {"apiGroups": [group], "resources": resources, "verbs": verbs}
                for group, resources, verbs in [
                    ("", ["nodes"], ["get", "list", "watch"]),
                    ("", ["nodes/status"], ["get", "patch"]),
                    ("", ["services", "endpoints", "namespaces"], ["list", "watch"]),
                    ("discovery.k8s.io", ["endpointslices"], ["list", "watch"]),
                ]
            ],
        },
        binding("wrath:node", "wrath:node", "Group", "system:nodes"),
        # Nodes say which of them have their turn to upgrade.
        {
            "apiVersion": "rbac.authorization.k8s.io/v1",
            "kind": "Role",
            "metadata": {"name": "wrath:upgrade", "namespace": "kube-system"},
            "rules": [{
                "apiGroups": [""],
                "resources": ["configmaps"],
                "resourceNames": ["wrath-upgrade"],
                "verbs": ["get", "update"],
            }],
        },
        binding("wrath:upgrade", "wrath:upgrade", "Group", "system:nodes", "kube-system"),
        binding("wrath:node-proxier", "system:node-proxier", "Group", "system:nodes"),
        binding("wrath:api-to-kubelet", "system:kubelet-api-admin", "User", "wrath:api-server"),
        binding("wrath:admins", "cluster-admin", "Group", "wrath:admins"),
    ] + [
        binding("wrath:caller:" + caller, role, "Group", "caller:" + caller) | {"metadata": {
            "name": "wrath:caller:" + caller,
            "labels": {"wrath.build/access": ""},
        }}
        for caller, role in sorted(roles.items())
    ] + only_admitted() + probes() + ([] if assignable else [
        # Nodes whose configuration names the cluster join with the token they share.
        binding("wrath:node-join", "system:node-bootstrapper", "Group", "system:bootstrappers"),
        binding("wrath:node-approve", signing + "nodeclient", "Group", "system:bootstrappers"),
    ])}

def probes() -> list[dict[str, typing.Any]]:
    """A pod on each node that only answers pings, and a Service that lists them, so each node can
    tell whether the others' pods answer it. It runs the image that holds a pod's namespaces,
    which every node has."""
    labels = {"app.kubernetes.io/name": "wrath-probe"}
    return [
        {
            "apiVersion": "apps/v1",
            "kind": "DaemonSet",
            "metadata": {"name": "wrath-probe", "namespace": "kube-system", "labels": labels},
            "spec": {
                "selector": {"matchLabels": labels},
                "updateStrategy": {"rollingUpdate": {"maxUnavailable": "100%"}},
                "template": {
                    "metadata": {"labels": labels},
                    "spec": {
                        "containers": [{
                            "name": "probe",
                            "image": "wrath.local/pause:system",
                            "imagePullPolicy": "Never",
                            "resources": {
                                "requests": {"cpu": "1m", "memory": "2Mi"},
                                "limits": {"memory": "16Mi"},
                            },
                            "securityContext": {
                                "allowPrivilegeEscalation": False,
                                "readOnlyRootFilesystem": True,
                                "runAsNonRoot": True,
                                "runAsUser": 65535,
                                "capabilities": {"drop": ["ALL"]},
                            },
                        }],
                        "automountServiceAccountToken": False,
                        "enableServiceLinks": False,
                        "priorityClassName": "system-node-critical",
                        "terminationGracePeriodSeconds": 0,
                        "tolerations": [{"operator": "Exists"}],
                    },
                },
            },
        },
        {
            "apiVersion": "v1",
            "kind": "Service",
            "metadata": {"name": "wrath-probe", "namespace": "kube-system", "labels": labels},
            "spec": {"clusterIP": "None", "selector": labels, "publishNotReadyAddresses": True},
        },
    ]

def only_admitted() -> list[dict[str, typing.Any]]:
    """Keeps a machine that was taken out from adding its node again with the certificate it has."""
    return [
        {
            "apiVersion": "admissionregistration.k8s.io/v1",
            "kind": "ValidatingAdmissionPolicy",
            "metadata": {"name": "gone.wrath.build"},
            "spec": {
                "failurePolicy": "Fail",
                "paramKind": {"apiVersion": "v1", "kind": "ConfigMap"},
                "matchConstraints": {"resourceRules": [{
                    "apiGroups": [""],
                    "apiVersions": ["v1"],
                    "operations": ["CREATE"],
                    "resources": ["nodes"],
                }]},
                "validations": [{
                    "expression": "!has(params.data) || " +
                                  "!(('gone.' + object.metadata.name) in params.data)",
                    "message": "this machine was taken out of the cluster; " +
                               "`wrath kube admit` lets it in again",
                }],
            },
        },
        {
            "apiVersion": "admissionregistration.k8s.io/v1",
            "kind": "ValidatingAdmissionPolicyBinding",
            "metadata": {"name": "gone.wrath.build"},
            "spec": {
                "policyName": "gone.wrath.build",
                "validationActions": ["Deny"],
                "paramRef": {
                    "name": "wrath-machines",
                    "namespace": "kube-system",
                    "parameterNotFoundAction": "Allow",
                },
            },
        },
    ]

def audit() -> dict[str, typing.Any]:
    """What people change, run in pods and read of secrets, and which service accounts read
    secrets, but nothing of what the cluster does by itself."""
    return {
        "apiVersion": "audit.k8s.io/v1",
        "kind": "Policy",
        "omitStages": ["RequestReceived"],
        "rules": [
            {"level": "None", "userGroups": [
                "system:nodes",
                "system:serviceaccounts:kube-system",
            ]},
            {"level": "None", "users": [
                "system:apiserver",
                "system:kube-controller-manager",
                "system:kube-scheduler",
            ]},
            # Running something in a pod is a `get` too, for clients that use a websocket.
            {"level": "Metadata", "resources": [{"group": "", "resources": [
                "secrets",
                "pods/exec",
                "pods/attach",
                "pods/portforward",
                "pods/proxy",
                "services/proxy",
                "nodes/proxy",
            ]}]},
            {"level": "None", "userGroups": ["system:serviceaccounts"]},
            {"level": "None", "verbs": ["get", "list", "watch"]},
            {"level": "Metadata"},
        ],
    }

def unit(
        ctx: Context,
        name: str,
        description: str,
        service: dict[str, typing.Any],
        after: list[str] = [],
        restart_on: list[str] = [],
        part_of: str = "") -> None:
    """A part of the node, started once `kube prepare` has written what it reads. It's started
    again whenever `part_of` is."""
    ctx.unit(name + ".service", {
        "Unit": {
            "Description": description,
            "After": ["kubernetes.service"] + after,
            "Requires": "kubernetes.service",
            "StartLimitIntervalSec": 0,
        } | ({"PartOf": part_of} if part_of else {}),
        "Service": {"Restart": "always", "RestartSec": 3} | service,
        "Install": {"WantedBy": "kubernetes.target"},
    }, restart_on = restart_on)

def command(program: str, flags: dict[str, str]) -> str:
    return " ".join([BIN + program] + ["--%s=%s" % flag for flag in flags.items()])

def certificate(name: str) -> list[str]:
    """systemd's handing over of a certificate `kube prepare` made, and its key."""
    return ["%s.%s:%s/%s.%s" % (name, kind, PKI, name, kind) for kind in ["crt", "key"]]

def from_run(names: list[str]) -> list[str]:
    """systemd's handing over of files `kube prepare` wrote."""
    return ["%s:%s/%s" % (name, RUN, name) for name in names]

# A command that runs once each time the node starts, and again until it works.
ONCE = {"Type": "oneshot", "RemainAfterExit": True, "Restart": "on-failure"}

# What needs only its credentials, its state and the network.
CONFINED = {
    "DynamicUser": True,
    "ProtectSystem": "strict",
    "ProtectHome": True,
    "PrivateDevices": True,
    "PrivateTmp": True,
    "ProtectKernelTunables": True,
    "ProtectKernelModules": True,
    "ProtectKernelLogs": True,
    "ProtectControlGroups": True,
    "ProtectClock": True,
    "ProtectHostname": True,
    "NoNewPrivileges": True,
    "RestrictNamespaces": True,
    "RestrictRealtime": True,
    "RestrictAddressFamilies": ["AF_INET", "AF_INET6", "AF_UNIX"],
    "LockPersonality": True,
    "SystemCallArchitectures": "native",
    "CapabilityBoundingSet": "",
}

def control_plane(ctx: Context, cfg: dict[str, typing.Any], assignable: bool) -> None:
    ctx.package(versioned("kubernetes-control-plane", cfg.get("version", VERSIONS[0])))
    ctx.package("etcd")
    ctx.package("etcdctl")
    ctx.file(ACCESS, formats.json(access(cfg["access"], assignable)))
    ctx.file(AUDIT, formats.json(audit()))
    unit(ctx, "etcd", "etcd, which holds the Kubernetes cluster's state", CONFINED | {
        "Type": "notify",
        # Until the cluster is there to join, or made, which a person may be a while in doing.
        "TimeoutStartSec": "infinity",
        "ExecStartPre": "+" + BIN + "wrath kube join-etcd",
        "EnvironmentFile": ["-%s/etcd.env" % RUN, NODE],
        "StateDirectory": "etcd",
        "StateDirectoryMode": "0700",
        "LoadCredential": certificate("etcd") + ["ca.crt:%s/etcd-ca.crt" % RUN],
        "ExecStart": command("etcd", {
            "name": "${NODE_NAME}",
            "data-dir": "/var/lib/etcd",
            "listen-client-urls": "https://127.0.0.1:2379,https://${NODE_IP}:2379",
            "advertise-client-urls": "https://${NODE_IP}:2379",
            "listen-peer-urls": "https://${NODE_IP}:2380",
            "cert-file": "%d/etcd.crt",
            "key-file": "%d/etcd.key",
            "trusted-ca-file": "%d/ca.crt",
            "client-cert-auth": "true",
            "peer-cert-file": "%d/etcd.crt",
            "peer-key-file": "%d/etcd.key",
            "peer-trusted-ca-file": "%d/ca.crt",
            "peer-client-cert-auth": "true",
        }),
        # Quorum waits on its disk and its neighbours.
        "Nice": -10,
        "IOSchedulingClass": "best-effort",
        "IOSchedulingPriority": 0,
    })
    unit(ctx, "etcd-promote", "Give this etcd its vote once it has caught up", ONCE | {
        "ExecStart": BIN + "wrath kube join-etcd --promote",
    }, after = ["etcd.service"], part_of = "etcd.service")

    clients = {
        "client-ca-file": "%d/ca.crt",
        "requestheader-client-ca-file": "%d/front-proxy-ca.crt",
    }
    if "behave_as" in cfg:
        clients["emulated-version"] = cfg["behave_as"]
    tokens = {} if assignable else {"token-auth-file": "%d/tokens.csv"}
    unit(ctx, "kube-apiserver", "Kubernetes' API", CONFINED | {
        "Type": "notify",
        "TimeoutStartSec": "infinity",
        "EnvironmentFile": NODE,
        "LoadCredential": (
            certificate("api") + certificate("api-to-kubelet") + certificate("api-to-etcd") +
            certificate("front-proxy") + from_run([
                "ca.crt",
                "etcd-ca.crt",
                "front-proxy-ca.crt",
                "service-accounts.key",
                "service-accounts.pub",
                "encryption.json",
            ] + (["tokens.csv"] if tokens else []))
        ),
        "ExecStart": command("kube-apiserver", clients | {
            "advertise-address": "${NODE_IP}",
            "secure-port": "6443",
            "tls-cert-file": "%d/api.crt",
            "tls-private-key-file": "%d/api.key",
            "etcd-servers": "https://127.0.0.1:2379",
            "etcd-cafile": "%d/etcd-ca.crt",
            "etcd-certfile": "%d/api-to-etcd.crt",
            "etcd-keyfile": "%d/api-to-etcd.key",
            "kubelet-client-certificate": "%d/api-to-kubelet.crt",
            "kubelet-client-key": "%d/api-to-kubelet.key",
            "kubelet-preferred-address-types": "InternalIP,Hostname",
            "proxy-client-cert-file": "%d/front-proxy.crt",
            "proxy-client-key-file": "%d/front-proxy.key",
            "requestheader-allowed-names": "wrath:front-proxy",
            "requestheader-username-headers": "X-Remote-User",
            "requestheader-group-headers": "X-Remote-Group",
            "requestheader-extra-headers-prefix": "X-Remote-Extra-",
            "enable-aggregator-routing": "true",
            "service-account-issuer": "https://kubernetes.default.svc.cluster.local",
            "service-account-signing-key-file": "%d/service-accounts.key",
            "service-account-key-file": "%d/service-accounts.pub",
            "service-cluster-ip-range": cfg["service_cidr"],
            "authorization-mode": "Node,RBAC",
            "enable-admission-plugins": "NodeRestriction",
            "anonymous-auth": "false",
            # As Kubernetes is elsewhere: networks and storage need it. Whoever may make pods can
            # mount the node's files anyway. Pod Security says which namespaces may do either.
            "allow-privileged": "true",
            "encryption-provider-config": "%d/encryption.json",
            "audit-policy-file": AUDIT,
            "audit-log-path": "-",
            "profiling": "false",
        } | tokens),
    }, after = ["etcd.service"], restart_on = [AUDIT])
    for name, description, flags, extra in [
        ("kube-controller-manager", "Kubernetes' controllers", clients | {
            "allocate-node-cidrs": "true",
            "cluster-cidr": cfg["pod_cidr"],
            "service-cluster-ip-range": cfg["service_cidr"],
            "cluster-name": cfg["cluster"],
            "cluster-signing-cert-file": "%d/ca.crt",
            "cluster-signing-key-file": "%d/ca.key",
            # A certificate can't be revoked, so a node's doesn't last long past the node.
            "cluster-signing-duration": "720h",
            "root-ca-file": "%d/ca.crt",
            "service-account-private-key-file": "%d/service-accounts.key",
            "use-service-account-credentials": "true",
            "flex-volume-plugin-dir": "/var/lib/kubelet/volumeplugins",
        }, ["ca.key", "service-accounts.key"]),
        ("kube-scheduler", "Kubernetes' scheduler", clients, []),
    ]:
        unit(ctx, name, description, CONFINED | {
            "LoadCredential": from_run(
                ["ca.crt", "front-proxy-ca.crt", name + ".kubeconfig"] + extra,
            ),
            "ExecStart": command(name, flags | {
                prefix + "kubeconfig": "%%d/%s.kubeconfig" % name
                for prefix in ["", "authentication-", "authorization-"]
            } | {"bind-address": "127.0.0.1", "profiling": "false"}),
        }, after = ["kube-apiserver.service"])
    unit(ctx, "kubernetes-access", "Say who may do what in the Kubernetes cluster", ONCE | {
        "ExecStart": BIN + "wrath kube access",
        "RuntimeDirectory": "kubernetes-access",
    }, after = ["kube-apiserver.service"], restart_on = [ACCESS])
    ctx.unit("kubernetes-approve.service", {
        "Unit": {
            "Description": "Let nodes renew their certificates",
            "Requisite": "kubernetes.service",
            "After": ["kubernetes.service", "kube-apiserver.service"],
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": BIN + "wrath kube approve",
            "LogLevelMax": "notice",
        },
    })
    ctx.unit("kubernetes-approve.timer", {
        "Unit": {
            "Description": "Let nodes renew their certificates, every so often",
            "PartOf": "kubernetes.service",
        },
        "Timer": {"OnActiveSec": 30, "OnUnitActiveSec": 30, "AccuracySec": 5},
        "Install": {"WantedBy": "kubernetes.target"},
    })
    ctx.unit("kubernetes-renew.service", {
        "Unit": {
            "Description": "Replace the Kubernetes certificates about to end",
            "Requisite": "kubernetes.service",
            "After": "kubernetes.service",
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": BIN + "systemctl reload kubernetes.service",
        },
    })
    ctx.unit("kubernetes-renew.timer", {
        "Unit": {"Description": "Replace the Kubernetes certificates about to end, daily"},
        # Control planes set up together aren't all due in the same minute.
        "Timer": {"OnCalendar": "daily", "RandomizedDelaySec": "12h", "Persistent": True},
        "Install": {"WantedBy": "timers.target"},
    })

def report(ctx: Context, assignable: bool) -> None:
    """Has the node say how it is, where the agent reads it. One that's `assignable` also says when
    it's in no cluster."""
    ctx.unit("kubernetes-report.service", {
        "Unit": {
            "Description": "Say how this Kubernetes node is",
            "After": "kubernetes.service",
        } | ({} if assignable else {"Requisite": "kubernetes.service"}),
        "Service": {
            "Type": "oneshot",
            "ExecStart": BIN + "wrath kube report",
            "Environment": "EVERY=%d" % REPORT_EVERY,
            "RuntimeDirectory": "wrath/status/kubernetes",
            "RuntimeDirectoryPreserve": True,
            "LogLevelMax": "notice",
        },
    })
    ctx.unit("kubernetes-report.timer", {
        "Unit": {
            "Description": "Say how this Kubernetes node is, every so often",
        } | ({} if assignable else {"PartOf": "kubernetes.service"}),
        "Timer": {"OnActiveSec": 5, "OnUnitActiveSec": REPORT_EVERY, "AccuracySec": 5},
        "Install": {"WantedBy": "timers.target" if assignable else "kubernetes.target"},
    })

def upgrades(ctx: Context, controls: bool) -> None:
    """Has nodes take turns at what stops any of their parts. A part that's started with others,
    such as everything with `kubernetes.service`, is here by what it's started with."""
    parts = ["kubernetes", "containerd", "kubelet", "kubernetes-api", "flanneld", "kube-proxy"]
    if controls:
        parts += ["etcd", "kube-apiserver", "kube-controller-manager", "kube-scheduler"]
    ctx.guard(
        [part + ".service" for part in parts],
        before = "kube before-upgrade",
        after = "kube after-upgrade",
    )
    ctx.unit("kubernetes-upgraded.service", {
        "Unit": {
            "Description": "Give up this node's turn to upgrade, once it's well again",
            "Requisite": "kubernetes.service",
            "After": ["kubernetes.service", "kubelet.service"],
        },
        "Service": {
            "ExecStart": BIN + "wrath kube after-upgrade --boot",
            "Restart": "on-failure",
            "RestartSec": "10s",
            # It runs another system than it should, which trying again doesn't change.
            "RestartPreventExitStatus": 3,
        },
        "Install": {"WantedBy": "kubernetes.target"},
    })

def compare(ctx: Context) -> None:
    """Has control planes compare what their etcd holds, now and then, as reading all of it takes
    the disk a while."""
    ctx.unit("kubernetes-compare.service", {
        "Unit": {
            "Description": "Compare this etcd's data with the other control planes'",
            "Requisite": "kubernetes.service",
            "After": ["kubernetes.service", "etcd.service"],
        },
        "Service": {"Type": "oneshot", "ExecStart": BIN + "wrath kube compare"},
    })
    ctx.unit("kubernetes-compare.timer", {
        "Unit": {
            "Description": "Compare this etcd's data with the other control planes', regularly",
            "PartOf": "kubernetes.service",
        },
        # Soon after a start too, which is when a disk's mistakes show.
        "Timer": {
            "OnActiveSec": "2min",
            "OnCalendar": "00/2:00",
            "RandomizedOffsetSec": "1h",
        },
        "Install": {"WantedBy": "kubernetes.target"},
    })

def sign_in(ctx: Context, roles: dict[str, str]) -> None:
    """Lets those `access` names get a certificate through the agent. What it's good for is their
    role in the cluster."""
    for caller in roles:
        kind, _, name = caller.partition(":")
        if kind not in ["tag", "group", "user", "name", "node", "local", "local-group"] or not name:
            ctx.error("services.kubernetes.access", ("`%s` isn't a caller: say who as in " +
                                                     "`agent.allow`, such as `group:ops`") % caller)
        elif len("caller:" + caller) > 64:
            ctx.error(
                "services.kubernetes.access",
                "`%s` is too long for a certificate; use a name, a tag or a group" % caller,
            )
        elif kind == "tag" and roles[caller] == "cluster-admin":
            ctx.warn("services.kubernetes.access", ("whoever hands out the tag of `%s` can do " +
                                                    "anything in the cluster; a group from a " +
                                                    "sign-in you trust is safer") % caller)
    if roles:
        ctx.set("agent.commands", {
            "kube credential": sorted(roles),
            "kube membership": sorted(roles),
        })

def snapshots(ctx: Context, cfg: dict[str, typing.Any]) -> None:
    """Saves the cluster's state on a timer. Each control plane does, as any of them may be the one
    that's lost."""
    if cfg["keep"] < 1:
        ctx.error("services.kubernetes.snapshots.keep", "keep at least one")
    ctx.unit("kubernetes-snapshot.service", {
        "Unit": {
            "Description": "Save the Kubernetes cluster's state",
            "Requisite": "kubernetes.service",
            "After": ["kubernetes.service", "etcd.service"],
            # etcd may be starting, so it has three tries before it has failed.
            "StartLimitIntervalSec": "1h",
            "StartLimitBurst": 3,
        },
        "Service": {
            "Type": "oneshot",
            "ExecStart": BIN + "wrath kube snapshot",
            "Environment": "KEEP=%d" % cfg["keep"],
            "Restart": "on-failure",
            "RestartSec": "1min",
        },
    })
    ctx.unit("kubernetes-snapshot.timer", {
        "Unit": {
            "Description": "Save the Kubernetes cluster's state " + cfg["when"],
            "PartOf": "kubernetes.service",
        },
        "Timer": {
            "OnCalendar": cfg["when"],
            "RandomizedDelaySec": "15m",
            # A machine that was off at the time saves it when it's back.
            "Persistent": True,
        },
        "Install": {"WantedBy": "kubernetes.target"},
    })

def acts_as(cfg: dict[str, typing.Any]) -> str:
    """The version the API acts as, which kubelets and the like mustn't be newer than."""
    return cfg.get("behave_as") or cfg.get("version", VERSIONS[0])

def versioned(package: str, version: str) -> str:
    """`package`, one of Kubernetes' own, at `version`."""
    return package if version == VERSIONS[0] else "%s@%s" % (package, version)

def node(
        ctx: Context,
        cfg: dict[str, typing.Any],
        controls: bool,
        assignable: bool,
        dns: str) -> None:
    for package in [
        "containerd",
        "runc",
        "cni-plugins",
        "kubernetes-pause",
        versioned("kubelet", acts_as(cfg)),
        "haproxy",
        "coredns",
        "crictl",
        versioned("kubectl", acts_as(cfg)),
    ]:
        ctx.package(package)
    ctx.file(CONTAINERD_CONFIG, formats.toml({
        "version": 3,
        "plugins": {
            "io.containerd.cri.v1.images": {
                "pinned_images": {"sandbox": "wrath.local/pause:system"},
                "registry": {"config_path": "/etc/containerd/certs.d"},
            },
            "io.containerd.cri.v1.runtime": {
                "cni": {
                    "bin_dirs": ["/run/system/libexec/cni", "/opt/cni/bin"],
                    "conf_dir": "/etc/cni/net.d",
                },
                "containerd": {"runtimes": {"runc": {
                    "runtime_type": "io.containerd.runc.v2",
                    "options": {"SystemdCgroup": True},
                }}},
            },
        },
    }))
    ctx.file("/etc/crictl.yaml", formats.json({
        "runtime-endpoint": "unix:///run/containerd/containerd.sock",
    }))
    unit(ctx, "containerd", "Runs containers for Kubernetes", {
        "Type": "notify",
        "ExecStart": BIN + "containerd",
        # The image that holds a pod's namespaces comes from the system instead of a registry.
        "ExecStartPost": [
            BIN + "ctr --namespace k8s.io images import /run/system/share/kubernetes/pause.tar",
            BIN + "ctr --namespace k8s.io images label wrath.local/pause:system " +
            "io.cri-containerd.image=managed io.cri-containerd.pinned=pinned",
        ],
        # Containers go on while it restarts.
        "KillMode": "process",
        "Delegate": True,
        "OOMScoreAdjust": -999,
        "LimitNOFILE": 1048576,
        "TasksMax": "infinity",
    }, restart_on = [CONTAINERD_CONFIG])

    workloads = cfg.get("workloads", not controls or len(cfg["control_planes"]) == 1)
    ctx.file(KUBELET_CONFIG, formats.json({
        "apiVersion": "kubelet.config.k8s.io/v1beta1",
        "kind": "KubeletConfiguration",
        "authentication": {
            "anonymous": {"enabled": False},
            "webhook": {"enabled": True},
            "x509": {"clientCAFile": RUN + "/ca.crt"},
        },
        "authorization": {"mode": "Webhook"},
        "cgroupDriver": "systemd",
        "containerRuntimeEndpoint": "unix:///run/containerd/containerd.sock",
        "clusterDomain": "cluster.local",
        "clusterDNS": [dns],
        # What systemd-resolved found, since its own address is this machine's loopback.
        "resolvConf": "/run/systemd/resolve/resolv.conf",
        "rotateCertificates": True,
        "failSwapOn": False,
        "volumePluginDir": "/var/lib/kubelet/volumeplugins",
        # Pods are told before the machine goes down, those the cluster needs last.
        "shutdownGracePeriod": "60s",
        "shutdownGracePeriodCriticalPods": "20s",
        "registerWithTaints": [] if workloads else [
            {"key": "node-role.kubernetes.io/control-plane", "effect": "NoSchedule"},
        ],
    } | cfg["kubelet"]))
    flags = {"config": KUBELET_CONFIG}
    joins = {}
    if not assignable:
        flags["bootstrap-kubeconfig"] = "%d/join.kubeconfig"
        joins["LoadCredential"] = from_run(["join.kubeconfig"])
    flags |= {
        "kubeconfig": KUBECONFIG,
        "cert-dir": "/var/lib/kubelet/pki",
        "hostname-override": "${NODE_NAME}",
        "node-ip": "${NODE_IP}",
    }
    if cfg["labels"]:
        labels = sorted(cfg["labels"].items())
        flags["node-labels"] = ",".join(["%s=%s" % label for label in labels])
    unit(ctx, "kubelet", "Runs the pods Kubernetes gives this node", {
        "Type": "notify",
        "EnvironmentFile": NODE,
        "StateDirectory": "kubelet",
        "ExecStart": command("kubelet", flags),
        # It has started once the cluster knows it, which is when what uses its credentials can.
        "ExecStartPost": (
            BIN + "bash -c 'until [ -e /var/lib/kubelet/pki/kubelet-client-current.pem ]; do " +
            "sleep 0.5; done'"
        ),
        # Pods are containerd's, and go on while it restarts.
        "KillMode": "process",
        "OOMScoreAdjust": -999,
        "TimeoutStartSec": "infinity",
    } | joins, after = ["containerd.service", "kubernetes-api.service"],
        restart_on = [KUBELET_CONFIG])

    # A control plane uses its own API server: a kubelet can't be newer than the one it asks, and
    # while control planes upgrade, another's may be older. A worker's are added by `kube prepare`,
    # from the control planes its node knows of.
    servers = ["    server here 127.0.0.1:6443"] if controls else []
    ctx.file(BALANCER_CONFIG, lines([
        "defaults",
        "    mode tcp",
        "    timeout connect 2s",
        # Connections live as long as someone watches something; keepalives find the dead.
        "    timeout client 24h",
        "    timeout server 24h",
        "    option clitcpka",
        "    option srvtcpka",
        "    default-server check inter 2s fall 2 rise 1 on-marked-down shutdown-sessions",
        "listen api",
        "    bind " + BALANCER,
    ] + servers))
    balancer = {"ExecStart": "%shaproxy -Ws -f %s" % (BIN, BALANCER_CONFIG)}
    if not controls:
        balancer = {
            "ExecStart": BIN + "haproxy -Ws -f %d/haproxy.cfg",
            "LoadCredential": from_run(["haproxy.cfg"]),
        }
    unit(ctx, "kubernetes-api", "Reaches a control plane that answers, from this node", CONFINED | {
        "Type": "notify",
    } | balancer, restart_on = [BALANCER_CONFIG])

    # Pods ask the node they're on, which answers on the address every node gives DNS.
    ctx.file("/etc/systemd/network/30-kube-dns.netdev", formats.systemd({
        "NetDev": {"Name": "kube-dns", "Kind": "dummy"},
    }))
    ctx.file("/etc/systemd/network/30-kube-dns.network", formats.systemd({
        "Match": {"Name": "kube-dns"},
        "Link": {"RequiredForOnline": "no"},
        "Network": {"Address": dns + "/32", "LinkLocalAddressing": "no"},
    }))
    ctx.file(COREFILE, lines([
        ". {",
        "    bind " + dns,
        "    errors",
        "    kubernetes cluster.local in-addr.arpa ip6.arpa {",
        "        kubeconfig " + KUBECONFIG,
        "        fallthrough in-addr.arpa ip6.arpa",
        "    }",
        "    forward . 127.0.0.53",
        "    cache 30",
        "}",
    ]))
    unit(ctx, "kubernetes-dns", "Answers pods' DNS on this node", {
        "ExecStart": "%scoredns -conf %s" % (BIN, COREFILE),
        "ProtectSystem": "strict",
        "PrivateTmp": True,
        "NoNewPrivileges": True,
        "CapabilityBoundingSet": ["CAP_NET_BIND_SERVICE"],
    }, after = ["kubelet.service"], restart_on = [COREFILE])

def flannel(ctx: Context, cfg: dict[str, typing.Any]) -> None:
    ctx.package("flannel")
    ctx.package("flannel-cni-plugin")
    # It makes its rules with nft, and also looks for rules it once made with iptables, and doesn't
    # start without it.
    ctx.package("nftables")
    ctx.package("iptables")
    ctx.file(FLANNEL_CONFIG, formats.json({
        "Network": cfg["pod_cidr"],
        "EnableNFTables": True,
        "Backend": {"Type": cfg["tunnel"]},
    }))
    ctx.file("/etc/cni/net.d/10-flannel.conflist", formats.json({
        "name": "flannel",
        "cniVersion": "1.0.0",
        "plugins": [
            {"type": "flannel", "delegate": {"hairpinMode": True, "isDefaultGateway": True}},
            {"type": "portmap", "capabilities": {"portMappings": True}, "backend": "nftables"},
        ],
    }))
    unit(ctx, "flanneld", "Carries pods' packets between nodes", {
        "EnvironmentFile": NODE,
        "ExecStart": command("flanneld", {
            "kube-subnet-mgr": "true",
            "kubeconfig-file": KUBECONFIG,
            "net-config-path": FLANNEL_CONFIG,
            "iface": "${NODE_IP}",
            "ip-masq": "true",
        }),
        "Environment": "PATH=/run/system/bin",
    }, after = ["kubelet.service"], restart_on = [FLANNEL_CONFIG])

def kube_proxy(ctx: Context, cfg: dict[str, typing.Any]) -> None:
    ctx.package(versioned("kube-proxy", acts_as(cfg)))
    ctx.package("nftables")
    ctx.file(PROXY_CONFIG, formats.json({
        "apiVersion": "kubeproxy.config.k8s.io/v1alpha1",
        "kind": "KubeProxyConfiguration",
        "mode": "nftables",
        "clusterCIDR": cfg["pod_cidr"],
        "clientConnection": {"kubeconfig": KUBECONFIG},
        "healthzBindAddress": "127.0.0.1:10256",
    }))
    unit(ctx, "kube-proxy", "Gives Kubernetes services their addresses on this node", {
        "EnvironmentFile": NODE,
        "ExecStart": command("kube-proxy", {
            "config": PROXY_CONFIG,
            "hostname-override": "${NODE_NAME}",
        }),
        "Environment": "PATH=/run/system/bin",
    }, after = ["kubelet.service"], restart_on = [PROXY_CONFIG, "/etc/protocols"])

def leftovers(ctx: Context, cfg: dict[str, typing.Any]) -> None:
    """Clears what flannel or kube-proxy left once the node goes without them, before pods start:
    flannel's interfaces hold the ports a network installed in the cluster wants, and
    kube-proxy's rules would still answer for services."""
    clear = []
    if cfg["network"] != "flannel":
        ctx.package("iproute2")
        links = ["flannel.1", "flannel-wg", "cni0"]
        clear += ["-%sip link delete %s" % (BIN, link) for link in links]
    if cfg["services"] != "kube-proxy":
        ctx.package("nftables")
        clear += ["-%snft delete table %s kube-proxy" % (BIN, family) for family in ["ip", "ip6"]]
    if not clear:
        return
    ctx.unit("kubernetes-leftovers.service", {
        "Unit": {
            "Description": "Clear what the node's own pod network or service proxy left",
            "Before": ["containerd.service", "kubelet.service"],
        },
        "Service": {"Type": "oneshot", "RemainAfterExit": True, "ExecStart": clear},
        "Install": {"WantedBy": "kubernetes.target"},
    })

def open_firewall(ctx: Context, cfg: dict[str, typing.Any], controls: bool) -> None:
    flannel = cfg["network"] == "flannel"
    ctx.set("networking.firewall.zones", {
        "kubernetes-nodes": {
            "sources": cfg["node_networks"],
            "tcp": [10250],
            "udp": TUNNEL_PORTS[cfg["tunnel"]] if flannel else [],
        },
        "kubernetes-pods": {"sources": [cfg["pod_cidr"]], "tcp": [53, 10250], "udp": [53]},
    })
    # A network installed in the cluster, such as Cilium, may pass pods' traffic through a proxy.
    if not flannel:
        ctx.set("networking.firewall.transparent_proxies", True)
    if controls:
        ctx.set("networking.firewall.allowed_tcp_ports", [6443])
        ctx.set("networking.firewall.zones", {"kubernetes-etcd": {
            # Which machines are control planes isn't known here when they're let in while they
            # run. etcd answers only those with a certificate that control planes make.
            "sources": sorted(cfg["control_planes"].values()) or cfg["node_networks"],
            "tcp": ["2379-2380"],
        }})

def commands(
        ctx: Context,
        cfg: dict[str, typing.Any],
        input: dict[str, typing.Any],
        controls: bool,
        assignable: bool) -> None:
    """The scripts beside this module, each `kube NAME`. Workers have few of them."""
    tools = ["coreutils", "jq", "openssl", versioned("kubectl", acts_as(cfg)), "sed", "systemd"]

    def program(
            name: str,
            uses: list[str],
            doc: str,
            operation: bool = False,
            extra: dict[str, str] = {}) -> None:
        """A command `wrath-kube` has, by the same name."""
        ctx.command(
            "kube " + name,
            run = "kubernetes/kube.sh",
            uses = [versioned("kubectl", acts_as(cfg)), "systemd", "wrath-kube"] + uses,
            input = input | extra | {"verb": name},
            root = True,
            operation = operation,
            doc = doc,
        )

    def script(
            name: str,
            uses: list[str],
            doc: str,
            operation: bool = False,
            run: str = "",
            extra: dict[str, str] = {}) -> None:
        ctx.command(
            "kube " + name,
            run = "kubernetes/%s.sh" % (run or name),
            uses = tools + uses,
            input = input | extra,
            root = True,
            operation = operation,
            doc = doc,
        )

    program(
        "prepare",
        ["iproute2"],
        "Write what this node's parts start from, and replace certificates about to end.",
    )
    program(
        "status",
        ["etcdctl", "iputils"],
        "Show this node, and from a control plane the cluster's nodes and etcd. `--json` gives " +
        "the fields the agent reads.",
    )
    program(
        "report",
        ["etcdctl", "iputils"],
        "Keep what the agent and the console say of this node.",
    )
    if controls:
        script(
            "credential",
            ["grep"],
            "Print a certificate for whoever asks that works for 15 minutes, for kubectl.",
        )
    program("membership", [], "Print which cluster this machine is in, and as what, as JSON.")
    program(
        "before-upgrade",
        ["etcdctl"],
        "Wait for this node's turn to upgrade, and move pods off it when they can't stay.",
    )
    program(
        "after-upgrade",
        ["etcdctl"],
        "Let pods back once this node is well, and let the next one upgrade.",
    )
    sealing = ["age"] if controls else []
    if assignable:
        program(
            "request",
            ["iproute2", "openssh"] + sealing,
            "Print what `kube admit` needs on a control plane, to let this machine in.",
        )
        program(
            "leave",
            ["crictl", "iproute2"] + (["etcdctl"] if controls else []),
            "Take this machine out of its cluster, once its pods moved. `--force` doesn't wait.",
        )
        program(
            "join",
            sealing,
            "Join the cluster whose `kube admit` printed what this is given.",
            operation = True,
        )
    if not controls:
        return
    if assignable:
        program(
            "create",
            ["iproute2", "openssh"] + sealing,
            "Begin a cluster here, and print its keys encrypted to whom `--keys-for` names.",
        )
        program("keys", [], "Make a cluster's keys in the directory this runs in, for `create`.")
        program(
            "admit-control-plane",
            ["openssh"] + sealing,
            "Let in a control plane, as `kube admit` does a worker. It gets the cluster's keys.",
            extra = {"admits": "control-plane"},
        )
    program(
        "admit",
        ["openssh"],
        "Let in the worker whose `kube request` printed what this is given. With `--replace`, " +
        "also when its name was another machine's.",
    )
    program("approve", [], "Let nodes renew their certificates, but not those taken out.")
    program(
        "bootstrap",
        ["etcdctl", "etcdutl"],
        "Make a new cluster, starting here, or bring one back with `--from` and a snapshot's name.",
        operation = True,
    )
    program(
        "join-etcd",
        ["etcdctl"],
        "Join the cluster's etcd, as etcd does when it starts with nothing.",
    )
    program(
        "forget",
        ["etcdctl"],
        "Take a machine that's gone for good out of the cluster, by its name.",
    )
    program("access", [], "Apply the access nodes and admins have, as the API does when it starts.")
    program(
        "health",
        ["etcdctl"],
        "Say whether the whole cluster is well, or with `--wait`, wait until it is.",
    )
    program(
        "upgrade",
        [],
        "Have every node upgrade now, in turn, or with `--resume`, go on without one that's stuck.",
    )
    program(
        "hold",
        [],
        "Keep a node, or with none named every node, from taking a turn to upgrade. `--why` " +
        "says why, for those who look.",
    )
    program("release", [], "Let a node, or with none named every node, take a turn again.")
    program(
        "compare",
        ["etcdctl"],
        "Compare etcd's data here with the other control planes', and stop it if it's wrong.",
    )
    program("snapshot", ["etcdctl"], "Save the cluster's state in /var/lib/kubernetes/snapshots.")
    script(
        "kubeconfig",
        [],
        "Print a kubeconfig for you that works for 12 hours, or those `--hours` says.",
    )

def render(ctx: Context) -> None:
    cfg = ctx.read("services.kubernetes")
    planes = cfg["control_planes"]
    # One that lists no control planes is given a cluster while it runs.
    assignable = not planes
    if not cfg["node_networks"]:
        ctx.error(
            "services.kubernetes.node_networks",
            "say what networks the nodes are in, such as `[\"10.0.0.0/24\"]`",
        )
    if len(planes) == 2:
        ctx.warn(
            "services.kubernetes.control_planes",
            "with two control planes, losing either one stops the cluster; one or three do better",
        )
    # A role's machines are only named on the machine, so a role says what they are.
    hostname = ctx.read("system").get("hostname")
    controls = cfg.get("control_plane", hostname in planes)
    if planes and not hostname and "control_plane" not in cfg:
        ctx.error(
            "services.kubernetes.control_planes",
            "this configuration's machines are named only once they run, so say whether they're " +
            "among `control_planes` with `control_plane = true`, or `false` for workers",
        )
    if planes and hostname and controls and hostname not in planes:
        ctx.error(
            "services.kubernetes.control_plane",
            "`%s` isn't in `control_planes`, which says at what address others reach it" % hostname,
        )
    # A cluster of one can take what it gets. With more, they have to agree, and go up together.
    if "version" not in cfg and (len(planes) != 1 or (hostname and not controls)):
        ctx.error(
            "services.kubernetes",
            ("say which Kubernetes the cluster runs, such as `version = \"%s\"`, so an update " +
             "doesn't bring it a newer one before you want it") % VERSIONS[0],
        )
    version = cfg.get("version", VERSIONS[0])
    if "behave_as" in cfg and int(cfg["behave_as"][2:]) != int(version[2:]) - 1:
        ctx.error(
            "services.kubernetes.behave_as",
            ("only the minor version before `version` can be gone back to, which is 1.%d; " +
             "without `behave_as`, the cluster is %s") % (int(version[2:]) - 1, version),
        )
    limits = cfg["upgrades"]
    if limits["workers"] < 1:
        ctx.error("services.kubernetes.upgrades.workers", "at least one has to go at a time")
    elif limits["failed"] < 0 or limits["failed"] >= limits["workers"]:
        ctx.error(
            "services.kubernetes.upgrades.failed",
            "those that failed count among the `workers` that go at once, so fewer than %d can" %
            limits["workers"],
        )
    dns, api = [
        nth_address(ctx, "services.kubernetes.service_cidr", cfg["service_cidr"], n)
        for n in [10, 1]
    ]
    input = {
        "cluster": cfg["cluster"],
        "control_plane": controls,
        "control_planes": planes,
        "assignable": assignable,
        "runs": acts_as(cfg),
        # What every node's units and firewall are made from, so `kube admit` compares them.
        "shares": {
            key: cfg[key]
            for key in ["network", "services", "pod_cidr", "service_cidr", "tunnel"]
        },
        "version": version,
        "behave_as": cfg.get("behave_as", ""),
        "upgrades": limits,
        "node_networks": cfg["node_networks"],
        "api_address": api,
        "endpoint": cfg.get("endpoint", ""),
        "balancer": BALANCER,
    }

    made = []
    if not assignable:
        made = [JOIN] + ([KEYS] if controls else [])
        ctx.set("secrets", {name: {} for name in made})
        ctx.generate(
            [KEYS, JOIN],
            run = "kubernetes/kube.sh",
            uses = ["wrath-kube"],
            input = {"cluster": cfg["cluster"], "verb": "keys"},
        )

    ctx.set("kernel.modules", ["br_netfilter", "overlay"])
    ctx.set("kernel.sysctl", {
        "net.ipv4.ip_forward": "1",
        "net.ipv6.conf.all.forwarding": "1",
        # Between two pods on one node, packets cross a bridge, and services apply there too.
        "net.bridge.bridge-nf-call-iptables": "1",
        "net.bridge.bridge-nf-call-ip6tables": "1",
        "fs.inotify.max_user_instances": "8192",
        "fs.inotify.max_user_watches": "1048576",
    })
    if cfg["open_firewall"]:
        open_firewall(ctx, cfg, controls)

    # The parts of a node have a target of their own, which `kubernetes.service` starts and
    # doesn't wait for: a control plane can wait for its cluster as long as it takes without the
    # machine's boot waiting with it.
    ctx.unit("kubernetes.target", {"Unit": {"Description": "Kubernetes node"}})
    prepare = BIN + "wrath kube prepare"
    paths = ["/run/wrath/secrets/" + name for name in made]
    ctx.unit("kubernetes.service", {
        "Unit": {
            "Description": "Get this machine's Kubernetes node ready to start",
            "Wants": "network-online.target",
            "After": "network-online.target",
        } | ({"ConditionPathExists": MEMBERSHIP} if assignable else {
            # Naming them also starts this again when the cluster's keys change.
            "AssertPathExists": paths,
        }),
        "Service": {
            "Type": "oneshot",
            "RemainAfterExit": True,
            "StateDirectory": "kubernetes",
            "StateDirectoryMode": "0700",
            "ExecStart": prepare,
            "ExecReload": prepare + " --restart",
            # Everything starts now, with the certificates there are.
            "ExecStartPost": [
                BIN + "rm -f %s/changed" % RUN,
                BIN + "systemctl start --no-block kubernetes.target",
            ],
        },
        "Install": {"WantedBy": "multi-user.target"},
    })
    # What certificates say: a change makes those it touches again, and starts only what uses them.
    ctx.file(NAMES, formats.json({
        key: input[key]
        for key in ["cluster", "control_planes", "node_networks", "api_address", "endpoint"]
    }))
    ctx.reload("kubernetes.service", on = [NAMES])
    node(ctx, cfg, controls, assignable, dns)
    report(ctx, assignable)
    if cfg["network"] == "flannel":
        flannel(ctx, cfg)
    if cfg["services"] == "kube-proxy":
        kube_proxy(ctx, cfg)
    leftovers(ctx, cfg)

    upgrades(ctx, controls)
    if controls:
        control_plane(ctx, cfg, assignable)
        snapshots(ctx, cfg["snapshots"])
        sign_in(ctx, cfg["access"])
        compare(ctx)
    commands(ctx, cfg, input, controls, assignable)

module(
    name = "kubernetes",
    options = {
        "services.kubernetes": types.record(
            cluster = option(
                types.str,
                default = "kubernetes",
                doc = "The cluster's name, as kubeconfigs call it.",
            ),
            version = option(
                types.one_of(VERSIONS),
                optional = True,
                doc = "The minor version of Kubernetes, the same on every node. A cluster of " +
                      "several has to say, and a machine on its own gets the newest. It goes up " +
                      "one at a time, and never down, unless `behave_as` has kept the way back.",
            ),
            behave_as = option(
                types.one_of(VERSIONS),
                optional = True,
                doc = "The minor version before `version`, for control planes to act as after an " +
                      "upgrade. Nodes' kubelets stay at it, nothing new is stored, and the " +
                      "cluster can go back to it. Take it out to finish the upgrade.",
            ),
            control_planes = option(
                types.map(types.str),
                doc = "The machines that run etcd and the API, by hostname, each with the " +
                      "address the others reach it at. One, or three to lose one and go on. " +
                      "Without any, this machine is given a cluster while it runs, with " +
                      "`wrath cluster`.",
            ),
            control_plane = option(
                types.bool,
                optional = True,
                doc = "Whether this is a control plane, for a role, whose machines' names " +
                      "aren't known here. Otherwise its hostname says.",
            ),
            access = option(
                types.map(types.str),
                doc = "Who may use the cluster through `wrath cluster login`, each with one of " +
                      "its cluster roles, such as `{ \"group:dev\" = \"view\" }`. Callers are " +
                      "named as in `agent.allow`. Other ways to sign in aren't affected.",
            ),
            node_networks = option(
                types.list(types.str),
                doc = "The prefixes nodes' addresses are in, such as `[\"10.0.0.0/24\"]`: which " +
                      "of a machine's addresses its node uses, and who the firewall lets reach " +
                      "what only nodes talk to.",
            ),
            endpoint = option(
                types.str,
                optional = True,
                doc = "A name or an address people reach the API at, for kubeconfigs. A control " +
                      "plane's own address without one.",
            ),
            pod_cidr = option(
                types.str,
                default = "10.244.0.0/16",
                doc = "Where pods' addresses come from. Each node gets a part of it.",
            ),
            service_cidr = option(
                types.str,
                default = "10.96.0.0/12",
                doc = "Where services' addresses come from. DNS has the tenth.",
            ),
            network = option(
                types.one_of(["flannel", "none"]),
                default = "flannel",
                doc = "What connects pods: `flannel`, or `none` for one you install in the " +
                      "cluster, such as Cilium.",
            ),
            services = option(
                types.one_of(["kube-proxy", "none"]),
                default = "kube-proxy",
                doc = "What gives services their addresses on each node: `kube-proxy`, or " +
                      "`none` for a network that does it itself, such as Cilium in place of " +
                      "kube-proxy.",
            ),
            tunnel = option(
                types.one_of(["vxlan", "wireguard"]),
                default = "vxlan",
                doc = "How flannel carries packets between nodes. `wireguard` encrypts them, for " +
                      "nodes that reach each other over a network that isn't yours.",
            ),
            workloads = option(
                types.bool,
                optional = True,
                doc = "Whether any pod may run on this node. Control planes are kept for the " +
                      "cluster's own unless there's only one.",
            ),
            labels = option(types.map(types.str), doc = "Labels the node joins with."),
            upgrades = types.record(
                workers = option(
                    types.int,
                    default = 1,
                    doc = "How many workers may upgrade at once. Control planes always go one at " +
                          "a time, with no worker beside them.",
                ),
                failed = option(
                    types.int,
                    default = 0,
                    doc = "How many workers may have failed to upgrade before the rest wait. " +
                          "They count among the `workers` that go at once until they're well.",
                ),
            ),
            snapshots = types.record(
                when = option(
                    types.str,
                    default = "daily",
                    doc = "When control planes save the cluster's state in " +
                          "`/var/lib/kubernetes/snapshots`, as a systemd calendar time.",
                ),
                keep = option(
                    types.int,
                    default = 7,
                    doc = "How many of those to keep. Ones you make yourself stay.",
                ),
            ),
            kubelet = option(
                types.freeform,
                default = {},
                doc = "Settings for the kubelet's own configuration, such as `maxPods = 200`.",
            ),
            open_firewall = option(
                types.bool,
                default = True,
                doc = "Open the API's port to everyone, and what nodes say to each other to " +
                      "`node_networks`.",
            ),
        ),
    },
    enable = False,
    render = render,
)
