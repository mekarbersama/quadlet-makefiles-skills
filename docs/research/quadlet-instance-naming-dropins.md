# Podman Quadlet and systemd Naming, Length, and Dash-Prefix Drop-In Rules for Hyphenated Instance Names

Research note for [mekarbersama/quadlet-makefiles-skills#32](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/32) (parent map: [#31 — Multi-instance Quadlet deployments via `AS=<name>`](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/31)).

Every claim below is verified directly against upstream primary sources: `containers/podman` (`v5.5.2`, `v5.6.0`, `v5.8.11`, `v6.0.0`, `v6.1.0`, `v6.2.0`, `v6.2.1`), `containers/common` (`v0.64.1`), `containers/container-libs` (`common/v0.70.0`), `containers/netavark` (`v2.1.0`), `containers/aardvark-dns` (`v2.1.0`), `systemd/systemd` (`v255` and `v263`), RFC 1035 / RFC 1123, and the local contract in `quadlet-makefiles/contract/quadlet-settings.sh`, `quadlet-makefiles/contract/members.sh`, and `quadlet-makefiles/SKILL.md`.

---

## Executive Summary

| Constraint / Mechanism | Governing Primary Source | Exact Rule / Limit | Key Impact on `<app>-<name>` (`AS=<name>`) |
| --- | --- | --- | --- |
| systemd unit name charset | `systemd/src/basic/unit-name.c` (`VALID_CHARS`) | `[A-Za-z0-9:_.\-\\]` (plus one `@` for templates/instances); non-empty prefix + valid type suffix | No spaces or `/` (escaping uses `\xNN`); `-` is valid but triggers hierarchical drop-in truncation. |
| systemd unit name & Linux filename length | `systemd/src/basic/unit-name.h` (`UNIT_NAME_MAX`), Linux `NAME_MAX` | **255 bytes** max for full unit name (including `.service`/`.target`) and for any filename/dir (`*.container.d`, `*.service.d`) | Budget for `<instance>` is at most `255 - len(longest suffix)` (e.g., `243` for `.container.d`, `231` for `-release-check.service.d`). |
| Podman container / pod / volume / network name regex | `common/libnetwork/types/define.go` (`NameRegex`), `netavark/src/network/create_config/validation.rs` | `^[a-zA-Z0-9][a-zA-Z0-9_.-]*$` | Must start with ASCII alphanumeric; no explicit regex length cap in Podman, only filesystem `NAME_MAX` (255 bytes: `250` for `<net>.json`, `251` for `<net>%int`). |
| Podman / aardvark-dns single-label DNS limit | RFC 1035 §2.3.4, RFC 1123 §2.1, `aardvark-dns/src/dns/coredns.rs` | **63 octets** max per DNS label (wire-protocol hard ceiling); 255 octets wire FQDN | Default container name `systemd-<stem>` leaves **at most 55 bytes** for `<stem>` (`<instance>` or `<instance>-<member>`) if containers resolve each other by default container name. |
| Linux container `HostName=` / bridge `InterfaceName=` | Linux `HOST_NAME_MAX`, `IFNAMSIZ` (`netavark` `MAX_INTERFACE_NAME_LEN`) | `HostName=`: **64 bytes** (default is 12-char container ID); `InterfaceName=`: **15 bytes** | Default bridge interface names are auto-assigned (`podmanN`), so custom network names do not hit the 15-byte limit unless `InterfaceName=` is explicitly set. |
| Quadlet truncated dash-prefix drop-ins | `podman/pkg/systemd/parser/unitfile.go` (`GetUnitDropinPaths`) | Splitting unit prefix on `-` searches `<p1>-.<ext>.d/`, `<p1>-<p2>-.<ext>.d/`, ..., plus `<ext>.d/` | **`kunet.container` does NOT read `kunet-.container.d/`**, whereas `kunet-staging.container`, `kunet-app.container`, and `kunet-staging-app.container` **all DO**. |
| systemd native truncated dash-prefix drop-ins | `systemd/src/shared/dropin.c` (`unit_file_expand_dropin_names`) | Same `-` truncation applies to `.service`, `.target`, `.timer`, etc. — **including Quadlet-generated `.service` units** — across `.d/`, `.wants/`, `.requires/`, `.upholds/` | Two drop-in layers apply to every Quadlet container: Quadlet source drop-ins (`*.container.d`) at generator time **and** native systemd drop-ins (`*.service.d`, `*.service.wants`) at unit load time. `quadlet-settings.sh` only sees the first layer. |
| Quadlet generated `.service` collisions | `podman/cmd/quadlet/main.go` (`generateServiceFile`) + `quadlet_common.go` (`SupportedExtensions`) | `generateServiceFile()` writes via `AtomicFileWriter` (atomic rename) with **no collision check** | `AS=network`, `AS=volume`, `AS=pod`, `AS=image`, `AS=build`, `AS=artifact`, or `AS=release-check` can **silently overwrite** or be **silently shadowed by** default `<app>` units. |
| Quadlet default resource naming asymmetry | `podman/pkg/systemd/quadlet/quadlet.go` (`getContainerName` vs `getResourceName` / `GetPodResourceName`) | Containers default to `systemd-%N` (follows `ServiceName=`); networks, volumes, pods default to `systemd-<filename-stem>` (ignores `ServiceName=`) | Overriding `ServiceName=` changes the default container name but **not** default network/volume/pod names; cross-unit references (`Network=x.network`, `Volume=x.volume`, `Pod=x.pod`) always key on the Quadlet filename. |

### Practical Implications for `AS=<name>` Design

1. **Restrict `<name>` to RFC 1123 lowercase DNS label characters (`^[a-z0-9]([a-z0-9-]*[a-z0-9])?$`, or strictly no leading/trailing `-`, no `_`, no `.`, no uppercase, and consider disallowing `--`)**:
   - Guarantees compatibility across systemd unit names, Podman `NameRegex`, DNS labels, URIs/TLS/DB connection strings, and avoids trailing-dash / double-dash drop-in edge cases.
2. **Enforce a conservative combined length check against the 63-byte DNS label ceiling (`systemd-<instance>-<longest-member>` <= 63, i.e., `<instance>-<longest-member>` <= 55)** whenever inter-container communication may rely on default container names or PTR records — and prefer per-instance `.network` units with short role-based `NetworkAlias=<role>` (e.g., `NetworkAlias=db`) so application DNS names remain short and instance-independent.
3. **Reserve/reject `<name>` values that collide with Quadlet implicit service suffixes or deployment member suffixes** (`network`, `volume`, `pod`, `image`, `build`, `artifact`, `release-check`, and every configured member suffix of `<app>`, plus check for existing unit/drop-in conflicts on disk).
4. **Treat `<app>-.container.d/` (and `<app>-.service.d/` / `<app>-.target.d/`) as a first-class bleed-through hazard**:
   - Never seed deployment defaults into dash-prefix directories; warn or guard against operator-owned `<app>-.<ext>.d/` drop-ins leaking `EnvironmentFile=`, `PublishPort=`, `ContainerName=`, `Network=`, `Volume=`, or `[Install]` directives across co-located instances.
   - Recognize that `make config` currently only prints immediate `<unit>.d/*.conf`, while `contract_quadlet_resolve` loads truncated dash-prefix scopes and systemd additionally loads native `<app>-.service.d/` and `<app>-.target.d/`.

---

## 1. systemd Unit Naming, Escaping, and 255-Byte Limits

### 1.1 Valid Characters and Structure

Per `systemd.unit(5)` ([`man/systemd.unit.xml`, `v263`, lines 121–135](https://github.com/systemd/systemd/blob/v263/man/systemd.unit.xml#L121-L135)) and `unit_name_is_valid()` in [`src/basic/unit-name.c`, `v263`, lines 19–112](https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.c#L19-L112):

- A unit name consists of a non-empty **prefix**, an optional `@` (template) or `@<instance>` (instantiated template), and a dot-prefixed **unit type suffix** (`.service`, `.socket`, `.device`, `.mount`, `.automount`, `.swap`, `.target`, `.path`, `.timer`, `.slice`, or `.scope`).
- Allowed characters in the prefix (`VALID_CHARS`, `unit-name.c:19-21`):
  - ASCII letters (`A–Z`, `a–z`)
  - ASCII digits (`0–9`)
  - Colon (`:`), hyphen (`-`), underscore (`_`), dot (`.`), backslash (`\`)
- Additional `@` rules (`unit-name.c:55-105`):
  - A template unit ends its prefix with a single `@` immediately before `.type` (e.g., `foo@.service`); additional `@` characters are forbidden in the prefix (`unit_prefix_is_valid()`).
  - An instantiated unit has `@` followed by a non-empty instance string whose valid charset is `"@" VALID_CHARS` (`unit_instance_is_valid()`).
  - Unit names starting with `.` are ignored as hidden files by systemd (`man/systemd.unit.xml:285-287`: files/directories starting with `.` or ending with `.ignore` are generally ignored).

### 1.2 String Escaping Rules

Per `systemd.unit(5)` ([`man/systemd.unit.xml`, `v263`, lines 300–325](https://github.com/systemd/systemd/blob/v263/man/systemd.unit.xml#L300-L325)) and `do_escape()` / `unit_name_escape()` in [`src/basic/unit-name.c`, `v263`, lines 302–340](https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.c#L302-L340):

- `/` is replaced with `-`.
- `-`, `\`, any character not in `VALID_CHARS`, and a leading `.` are replaced with C-style lowercase hex escapes `\xNN` (e.g., `-` becomes `\x2d`, expanding 1 byte to 4 bytes).
- Note that literal hyphens in hand-named units (like `kunet-staging.service`) are **not** escaped — they are valid raw characters in `VALID_CHARS` — which is why systemd treats every literal `-` as a hierarchical prefix separator for drop-ins (Section 4).

### 1.3 Maximum Length (`UNIT_NAME_MAX` and Filesystem `NAME_MAX`)

- In [`src/basic/unit-name.h`, `v263`, line 6](https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.h#L6):
  ```c
  #define UNIT_NAME_MAX 256
  ```
- `unit_name_is_valid()` checks `if (strlen(n) >= UNIT_NAME_MAX) return false;` ([`unit-name.c:47`](https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.c#L47)). Thus the **maximum valid systemd unit name length is 255 bytes**, including the type suffix (`.service`, `.target`, `.timer`, etc.).
- On standard Linux filesystems (ext4, XFS, Btrfs, tmpfs, overlayfs), the maximum single path component (`NAME_MAX`) is also **255 bytes**. Because drop-in directories append `.d` (and Quadlet source files use longer extensions like `.container` and `.container.d`), filesystem `NAME_MAX` imposes a **tighter** limit on the unit stem than `UNIT_NAME_MAX` alone.
  - Note also [`systemd/src/shared/dropin.c:131-136`](https://github.com/systemd/systemd/blob/v263/src/shared/dropin.c#L131-L136): if a unit name is 254–255 bytes long, its `.d` drop-in directory name (`256–257` bytes) exceeds `NAME_MAX`, triggers `-ENAMETOOLONG`, and systemd silently logs at debug level and skips drop-in lookup for that unit.

#### Concrete Byte Budget by Artifact Type

| Artifact / Filename | Fixed Overhead | Max Stem Length (`NAME_MAX = 255` / `UNIT_NAME_MAX - 1 = 255`) |
| --- | --- | --- |
| `<unit>.target` | 7 bytes | 248 bytes |
| `<unit>.target.d` | 9 bytes | 246 bytes |
| `<unit>.service` | 8 bytes | 247 bytes |
| `<unit>.service.d` | 10 bytes | 245 bytes |
| `<unit>.container` | 10 bytes | 245 bytes |
| `<unit>.container.d` | 12 bytes | **243 bytes** |
| `<unit>.network` / `<unit>.network.d` | 8 / 10 bytes | 247 / 245 bytes |
| `<unit>-network.service` / `.service.d` | 16 / 18 bytes | 239 / 237 bytes |
| `<unit>.volume` / `<unit>.volume.d` | 7 / 9 bytes | 248 / 246 bytes |
| `<unit>-volume.service` / `.service.d` | 15 / 17 bytes | 240 / 238 bytes |
| `<unit>.pod` / `<unit>-pod.service` | 4 / 12 bytes | 251 / 243 bytes |
| `<instance>-release-check.service` | 22 bytes | 233 bytes |
| `<instance>-release-check.service.d` | 24 bytes | **231 bytes** |
| `<unit>.service.requires` / `.wants` | 17 / 14 bytes | 238 / 241 bytes |
| Podman network config `<net>.json` | 5 bytes | 250 bytes (for `NetworkName`, incl. `systemd-` -> 242 bytes for stem) |
| Aardvark-dns internal network file `<net>%int` | 4 bytes | 251 bytes (for `NetworkName`, incl. `systemd-` -> 243 bytes for stem) |
| **Podman/aardvark-dns single-label DNS name `systemd-<stem>`** | **8 bytes** | **55 bytes** (RFC 1035 63-octet label limit; see Section 3) |

For multi-container topologies where `<stem>` is `<app>-<name>-<member>`, the **55-byte DNS label budget** is over 4× tighter than any systemd or filesystem ceiling.

---

## 2. Podman Resource Naming, Length Limits, and Quadlet Defaults

### 2.1 Podman Container, Pod, Volume, and Network Name Validation

Podman validates **all four** resource types against the exact same regular expression:

- **Canonical regex** ([`containers/common/libnetwork/types/define.go`, `v0.64.1`, lines 26–28](https://github.com/containers/common/blob/v0.64.1/libnetwork/types/define.go#L26-L28); identical in `containers/container-libs` `common/v0.70.0` and re-exported in [`containers/podman/libpod/define/config.go`, `v6.2.1`, lines 19–21](https://github.com/containers/podman/blob/v6.2.1/libpod/define/config.go#L19-L21)):
  ```go
  NameRegex = regexp.Delayed("^[a-zA-Z0-9][a-zA-Z0-9_.-]*$")
  ErrInvalidName = fmt.Errorf("names must match [a-zA-Z0-9][a-zA-Z0-9_.-]*: %w", ErrInvalidArg)
  ```
- **Enforcement points in `containers/podman` (`v6.2.1`)**:
  - **Containers**: `WithName()` in [`libpod/options.go:696-712`](https://github.com/containers/podman/blob/v6.2.1/libpod/options.go#L696-L712) (strips a single optional leading `/`, then matches `define.NameRegex`) and `RenameContainer()` in [`libpod/runtime_ctr.go:127-130`](https://github.com/containers/podman/blob/v6.2.1/libpod/runtime_ctr.go#L127-L130).
  - **Volumes**: `WithVolumeName()` in [`libpod/options.go:1581-1595`](https://github.com/containers/podman/blob/v6.2.1/libpod/options.go#L1581-L1595) and rename in [`libpod/runtime_volume.go:130-132`](https://github.com/containers/podman/blob/v6.2.1/libpod/runtime_volume.go#L130-L132).
  - **Pods**: `WithPodName()` in [`libpod/options.go:1919-1934`](https://github.com/containers/podman/blob/v6.2.1/libpod/options.go#L1919-L1934) (and `WithPodHostname()` at [`libpod/options.go:1989-2004`](https://github.com/containers/podman/blob/v6.2.1/libpod/options.go#L1989-L2004) also enforces `define.NameRegex`).
  - **Networks**: `CommonNetworkCreate()` in [`containers/common/libnetwork/internal/util/create.go:24-27`](https://github.com/containers/common/blob/v0.64.1/libnetwork/internal/util/create.go#L24-L27), `loadNetworks()` in [`libnetwork/netavark/network.go:250-253`](https://github.com/containers/common/blob/v0.64.1/libnetwork/netavark/network.go#L250-L253), and Rust-side `validate_name_id()` in [`containers/netavark/src/network/create_config/validation.rs:19-25`](https://github.com/containers/netavark/blob/v2.1.0/src/network/create_config/validation.rs#L19-L25).
- **Important differences vs systemd `VALID_CHARS`**:
  - Podman **rejects** `:` and `\` (valid in systemd unit names, invalid in Podman `NameRegex`).
  - Podman **rejects** names starting with `-`, `_`, or `.` (valid in systemd unit prefixes except leading `.` hidden files, invalid in Podman unless prefixed with `systemd-`, which starts with `s`).
  - Podman **accepts** uppercase letters, `_`, `.`, and trailing `-`, even though those cause DNS/RFC 1123 or drop-in hazards (Sections 3 and 4).
- **Length limits in Podman**:
  - Podman's `NameRegex` itself imposes **no explicit character length limit** on container, pod, volume, or network names.
  - **Implicit filesystem & kernel limits**:
    - **Networks**: Stored on disk as `<networkConfigDir>/<network.Name>.json` ([`common/libnetwork/netavark/config.go:36`](https://github.com/containers/common/blob/v0.64.1/libnetwork/netavark/config.go#L36)) -> `NAME_MAX = 255` caps network names at **250 bytes**; internal networks also create `<aardvarkConfigDir>/<network.Name>%int` ([`netavark/src/dns/aardvark.rs:254-258`](https://github.com/containers/netavark/blob/v2.1.0/src/dns/aardvark.rs#L254-L258)) -> **251 bytes**.
    - **Network interface name (`InterfaceName=`)**: Explicitly capped at **15 bytes** (`MaxInterfaceNameLength = 15` / `MAX_INTERFACE_NAME_LEN = 15`, Linux `IFNAMSIZ - 1`), verified in [`common/libnetwork/internal/util/validate.go:164-179`](https://github.com/containers/common/blob/v0.64.1/libnetwork/internal/util/validate.go#L164-L179) and [`netavark/src/network/create_config/validation.rs:51-77`](https://github.com/containers/netavark/blob/v2.1.0/src/network/create_config/validation.rs#L51-L77). When `InterfaceName=` is omitted on a Quadlet `.network`, netavark/Podman automatically allocates a short bridge device name (`podman1`, `podman2`, ...), so `NetworkName` itself is **not** constrained to 15 bytes.
    - **Volumes**: Local volumes create a directory `<VolumeDir>/<name>` on disk -> `NAME_MAX = 255` caps volume names at **255 bytes**.
    - **Containers & Pods**: Stored in SQLite (`ContainerConfig.Name` / `PodConfig.Name`, [`libpod/sqlite_state_internal.go:146-210`](https://github.com/containers/podman/blob/v6.2.1/libpod/sqlite_state_internal.go#L146-L210)). Note that per [`podman-systemd.unit(5)` (`v6.2.1`, lines 1274–1275)](https://github.com/containers/podman/blob/v6.2.1/docs/source/markdown/podman-systemd.unit.5.md?plain=1#L1274-L1275), **pods and containers cannot share the same name** (e.g., `kunet.pod` and `kunet.container` both default to `systemd-kunet` and conflict).
    - **Container `HostName=`**: When unset, Podman defaults the container's UTS hostname to the 12-character short container ID ([`libpod/container.go:706-750`](https://github.com/containers/podman/blob/v6.2.1/libpod/container.go#L706-L750)). When explicitly set via `HostName=`, Linux `sethostname(2)` (`utsname.nodename[65]`, `HOST_NAME_MAX = 64`) caps it at **64 bytes** (and if DNS-resolved via aardvark-dns, RFC 1035 caps each label at **63 bytes**).

### 2.2 Quadlet Default Service and Resource Name Derivation

Verified against [`containers/podman/pkg/systemd/quadlet/quadlet.go`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet.go) (identical derivation in `v5.8.11` and `v6.2.1`):

| Quadlet File | Default `.service` Name (`GetUnitServiceName`, `quadlet.go:1537-1600`) | Default Podman Resource Name | Follows `ServiceName=` Override? | Override Key |
| --- | --- | --- | --- | --- |
| `<base>.container` | `<base>.service` | `systemd-%N` (expands to `systemd-<service>`) (`getContainerName`, `quadlet.go:958-969`) | **YES** (via `%N`) | `ContainerName=` |
| `<base>@.container` / `<base>@<inst>.container` | `<base>@.service` / `<base>@<inst>.service` | `systemd-%p_%i` (`quadlet.go:962-963`) | **YES** (`%p` reflects `ServiceName=`) | `ContainerName=` |
| `<base>.network` | `<base>-network.service` | `systemd-<base>` (`getResourceName`, `quadlet.go:972-982`) | **NO** (derived from Quadlet filename) | `NetworkName=` |
| `<base>@.network` | `<base>-network@.service` | `systemd-<base>-%i` (`quadlet.go:977-979`) | **NO** | `NetworkName=` |
| `<base>.volume` | `<base>-volume.service` | `systemd-<base>` (`getResourceName`, `quadlet.go:972-982`) | **NO** (derived from Quadlet filename) | `VolumeName=` |
| `<base>@.volume` | `<base>-volume@.service` | `systemd-<base>-%i` (`quadlet.go:977-979`) | **NO** | `VolumeName=` |
| `<base>.pod` | `<base>-pod.service` | `systemd-<base>` (`GetPodResourceName`, `quadlet.go:1602-1611`) | **NO** (derived from Quadlet filename) | `PodName=` |
| `<base>.kube` | `<base>.service` | YAML-defined | N/A | N/A |
| `<base>.image` / `.build` / `.artifact` | `<base>-image.service` / `-build.service` / `-artifact.service` | Image/artifact ref | N/A | N/A |

Notice the **critical asymmetry**:
- For `.container`, `getContainerName()` emits `systemd-%N`, so overriding `ServiceName=foo` automatically renames the default container to `systemd-foo`.
- For `.network`, `.volume`, and `.pod`, `getResourceName()` / `GetPodResourceName()` calls `removeExtension(unit.Filename, "systemd-", "")`, so overriding `ServiceName=foo` renames only the systemd `.service` unit (`foo.service`) and leaves the Podman network/volume/pod named `systemd-<filename-base>`.

### 2.3 Cross-File References (`Network=`, `Volume=`, `Pod=`, `[Unit]` Dependencies)

Verified in [`pkg/systemd/quadlet/quadlet.go`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet.go) (`addNetworks` lines 1855–1890, `handleStorageSource` lines 1978–1990, `handlePod` lines 2254–2274, `translateUnitDependencies` lines 2378–2405) and [`cmd/quadlet/main.go:457-501`](https://github.com/containers/podman/blob/v6.2.1/cmd/quadlet/main.go#L457-L501):

1. **Always keyed by Quadlet source filename**: `unitsInfoMap` is indexed by `unit.Filename` (e.g., `"kunet-staging.network"`, `"kunet-staging-db.volume"`, `"kunet-staging.pod"`). Writing `Network=kunet-staging.network` or `Volume=kunet-staging-db.volume:/var/lib/mysql` looks up `unitsInfoMap["kunet-staging.network"]` — **never** `ServiceName=` and **never** `NetworkName=`/`VolumeName=`.
2. **Automatic dependency & resource-name wiring**:
   - `Network=<file>.network` injects `Requires=<ServiceName>.service` and `After=<ServiceName>.service` into the generated container unit and passes `--network <ResourceName>` (default `systemd-<base>`, or `NetworkName=` if overridden) to `podman run`.
   - `Volume=<file>.volume:<dest>` injects `Requires=<ServiceName>.service` and `After=<ServiceName>.service` and passes `-v <ResourceName>:<dest>`.
   - `Pod=<file>.pod` injects `BindsTo=<ServiceName>.service` and `After=<ServiceName>.service` and passes `--pod <ResourceName>`.
   - `[Unit]` keys (`Wants=`, `Requires=`, `Requisite=`, `BindsTo=`, `PartOf=`, `Upholds=`, `Conflicts=`, `Before=`, `After=`) referencing any supported Quadlet extension (e.g., `After=kunet-staging-db.container`) are translated to `unitInfo.ServiceFileName()` (`kunet-staging-db.service` or its `ServiceName=.service`).
3. **Why `%N` in `VolumeName=` / `NetworkName=` / `PodName=` breaks cross-file references**: As documented in [`podman-systemd.unit(5)` (`v6.2.1`, lines 337–343)](https://github.com/containers/podman/blob/v6.2.1/docs/source/markdown/podman-systemd.unit.5.md?plain=1#L337-L343), Quadlet copies `ResourceName` literally into the referencing container's `ExecStart=`. Systemd then expands `%N` to the *container's* service name instead of the *volume's* (`-volume`) or *network's* (`-network`) service name, so the container tries to attach a nonexistent resource.

---

## 3. Podman / Netavark / Aardvark-DNS Hostname and DNS Label Limits

### 3.1 How DNS Works on a Quadlet `.network`

1. **DNS enabled by default**: `ConvertNetwork()` runs `podman network create --ignore ...` ([`quadlet.go:1040`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet.go#L1040)). Unless `DisableDNS=true`, `Driver=macvlan`, or `IPAMDriver=none`, `podman network create` sets `DNSEnabled: !DisableDNS` = **`true`** ([`cmd/podman/networks/create.go:120`](https://github.com/containers/podman/blob/v6.2.1/cmd/podman/networks/create.go#L120)).
2. **Search domain**: Netavark returns `dns_search_domains: ["dns.podman"]` (`PODMAN_DEFAULT_SEARCH_DOMAIN`, [`netavark/src/network/constants.rs:4`](https://github.com/containers/netavark/blob/v2.1.0/src/network/constants.rs#L4), [`src/network/bridge.rs:270`](https://github.com/containers/netavark/blob/v2.1.0/src/network/bridge.rs#L270)), which Podman writes as `search dns.podman` in the container's `/etc/resolv.conf`.
3. **Registered DNS names per container**:
   - Podman passes `ContainerName` (`getNetworkPodName(c)`: the **pod name** if in a pod network namespace, otherwise `c.Name()`, [`libpod/networking_common.go:58,102-110`](https://github.com/containers/podman/blob/v6.2.1/libpod/networking_common.go#L58)) plus `Aliases`: user-supplied `NetworkAlias=` values, the 12-char short container ID, and any explicit `HostName=` ([`libpod/networking_common.go:77-79,705-713`](https://github.com/containers/podman/blob/v6.2.1/libpod/networking_common.go#L705-L713)).
   - Netavark filters each name through `SafeString::try_from` ([`netavark/src/dns/aardvark.rs:31-44`](https://github.com/containers/netavark/blob/v2.1.0/src/dns/aardvark.rs#L31-L44), [`src/network/bridge.rs:290-296,1212-1217`](https://github.com/containers/netavark/blob/v2.1.0/src/network/bridge.rs#L290-L296)), which rejects only empty strings or names containing `,`, `\n`, or `' '` (logging a warning and dropping the alias).
   - Aardvark-dns parses the network config file, **lowercases** every name/alias ([`aardvark-dns/src/config/mod.rs:342`](https://github.com/containers/aardvark-dns/blob/v2.1.0/src/config/mod.rs#L342)), and indexes them in `name_mappings: HashMap<network_name, HashMap<alias, Vec<IpAddr>>>` ([`src/backend/mod.rs:17`](https://github.com/containers/aardvark-dns/blob/v2.1.0/src/backend/mod.rs#L17)).

### 3.2 Exact 63-Octet DNS Label Limit and Failure Mode

Although neither Podman, netavark, nor `aardvark-dns`'s config parser rejects a container name > 63 bytes at container start, **DNS resolution fails at query time**:

1. **RFC 1035 §2.3.4 / §4.1.4 wire-format hard limit**: Each DNS label is prefixed by a 1-byte length whose two most significant bits (`11xxxxxx`) are reserved for pointer compression; the maximum wire-encodable length of any single label is **63 octets** (total wire name max 255 octets, i.e., 253 text characters).
2. **Client-side failure**: Standard resolvers inside containers (glibc `res_mkquery`, musl, Go `net.Resolver`, Python `getaddrinfo`) cannot encode a single-label hostname > 63 octets and fail immediately before sending a DNS packet.
3. **Server-side PTR failure**: In [`aardvark-dns/src/dns/coredns.rs:436-444`](https://github.com/containers/aardvark-dns/blob/v2.1.0/src/dns/coredns.rs#L436-L444), reverse DNS (`reply_ptr`) parses each stored name with `hickory_proto::rr::Name::from_ascii(format!("{entry}."))`, which enforces RFC 1035 label limits and **silently drops** any entry containing a label > 63 bytes.
4. **Resulting default Quadlet stem budget**:
   - For a container without dots in its name, the default Quadlet container name is `systemd-<stem>` (single DNS label).
   - `len("systemd-") = 8`, leaving **at most 55 characters** for `<stem>` (`<app>-<name>` for single-container, `<app>-<name>-<member>` for multi-container) if the container is ever addressed by its default Quadlet container name over Podman DNS or expected to have a valid PTR record.

### 3.3 Character Hazards in Container DNS Names (`_`, `.`, `-`, Case)

| Character | Podman `NameRegex` | `aardvark-dns` Lookup | RFC 1123 Hostname / Client Parsers | Recommendation for `AS=<name>` |
| --- | --- | --- | --- | --- |
| Underscore `_` | Allowed | Works in wire DNS (RFC 2181 §11) | **Forbidden** by RFC 952/1123 hostnames; rejected by strict URI/URL/HTTP/TLS/DB drivers (e.g., Java `URI`, strict JDBC/PDO/URL parsers). Note: Quadlet templates emit `systemd-%p_%i` with `_`. | **Disallow** in `AS=<name>`. |
| Dot `.` | Allowed | Stored verbatim; `backend.lookup()` matches dotted strings after stripping trailing `.` and `dns.podman.` ([`backend/mod.rs:64-78`](https://github.com/containers/aardvark-dns/blob/v2.1.0/src/backend/mod.rs#L64-L78)), **but** consecutive `..` or trailing `.` are invalid DNS labels (`res_mkquery` / `hickory-proto` reject empty labels). | Splits DNS labels; triggers `ndots:1` absolute-FQDN lookup order; can confuse TLS/cookie domains and shell `${unit%%.*}` stripping. | **Disallow** in `AS=<name>`. |
| Leading / trailing `-` | Leading `-` rejected; trailing `-` allowed | Allowed in wire DNS | **Forbidden** by RFC 1123 §2.1 (labels must begin and end with `[a-zA-Z0-9]`). Trailing `-` also collides with truncated dash-prefix drop-in syntax (`kunet-.container.d`). | **Disallow** leading and trailing `-` (and consider disallowing `--`). |
| Uppercase `A–Z` | Allowed | Case-insensitive (`aardvark-dns` lowercases config and queries) | Case-insensitive in DNS, **case-sensitive** in systemd unit filenames, Linux paths, and Podman container/network/volume names! | **Disallow** uppercase in `AS=<name>` (restrict to lowercase `[a-z0-9-]`). |

### 3.4 Per-Instance Network Isolation + `NetworkAlias=`

Because `aardvark-dns` scopes `name_mappings` per `network_name` ([`src/backend/mod.rs:17,92-104`](https://github.com/containers/aardvark-dns/blob/v2.1.0/src/backend/mod.rs#L17)):
- If `<app>` uses `<app>.network` (`systemd-<app>`) and `<app>-<name>` uses `<app>-<name>.network` (`systemd-<app>-<name>`), the two instances have **completely separate DNS namespaces**.
- Containers in each instance can safely use identical short role aliases (e.g., `NetworkAlias=db`, `NetworkAlias=redis`) without any cross-instance collision, decoupling internal application hostnames (`DB_HOST=db`) from `<instance>` length and naming.
- Conversely, attaching co-located instances to a **shared** Podman network immediately causes DNS collisions on any shared `NetworkAlias=` (aardvark-dns returns **both** instances' IPs in round-robin answers!).

---

## 4. Truncated Dash-Prefix Drop-In Inheritance (Podman 5.x/6.x & User systemd)

### 4.1 Podman Quadlet Drop-In Discovery and Precedence (5.x and 6.x)

Verified in [`pkg/systemd/parser/unitfile.go:950-1007`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/parser/unitfile.go#L950-L1007), [`pkg/systemd/quadlet/unitdirs.go`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/unitdirs.go), and `cmd/quadlet/main.go` across `v5.5.2`, `v5.6.0`, `v5.8.11`, `v6.0.0`, `v6.1.0`, `v6.2.0`, and `v6.2.1`:

1. **Drop-in scopes computed by `GetUnitDropinPaths()`** (`unitfile.go:960-1007`), returned from **most specific** to **broadest**:
   - Exact unit drop-in: `<filename>.d` (e.g., `kunet-staging-app.container.d`)
   - If instantiated template (`<base>@<inst>.<ext>`): base template drop-in `<base>@.<ext>.d`
   - Repeated truncation of `<base>` at every `-` from rightmost to leftmost (`strings.Split(unitName, "-")`, skipped if `len <= 1`):
     - If template or instantiated template: `<prefix>-@.<ext>.d` then `<prefix>-.<ext>.d`
     - If plain unit: `<prefix>-.<ext>.d`
     - *(Note: instance part after `@` is **never** dash-truncated by Quadlet; `unitfile.go:977-980`.)*
   - Top-level type drop-in: `<ext-without-dot>.d` (e.g., `container.d`, `network.d`, `volume.d`, `pod.d`)
2. **Rootless search roots** (`unitdirs.go`, depth-first sorted sibling recursion excluding `*.d` and foreign numeric UID subdirs under shared `users/`):
   - **Podman 5.x** (`v5.8.11/pkg/systemd/quadlet/unitdirs.go:219-241`):
     1. `$XDG_RUNTIME_DIR/containers/systemd`
     2. `$XDG_CONFIG_HOME/containers/systemd` (default `~/.config/containers/systemd`)
     3. `/etc/containers/systemd/users` (non-numeric subdirs)
     4. `/etc/containers/systemd/users/$UID`
   - **Podman 6.0+** (`v6.0.0/pkg/systemd/quadlet/unitdirs.go:226-247`): adds
     5. `/usr/share/containers/systemd/users` (non-numeric subdirs)
     6. `/usr/share/containers/systemd/users/$UID`
   - **Podman 6.2+** (`v6.2.0/cmd/quadlet/main.go:206-231`): after all search roots at each scope, also checks `filepath.Dir(EvalSymlinks(unit.Path))` (the symlink-resolved definition's directory).
3. **Precedence of same-named `.conf` files** (`loadUnitDropins()`):
   - **Podman 5.0–5.5** (`v5.5.2/cmd/quadlet/main.go:358-362`): outer loop = `sourcePaths`, inner loop = `unitDropinPaths`. Search root priority beats scope specificity (a `container.d/10-x.conf` in `$XDG_RUNTIME_DIR` shadows `kunet-staging.container.d/10-x.conf` in `$XDG_CONFIG_HOME`).
   - **Podman 5.6+** (`v5.6.0/cmd/quadlet/main.go:143-147`, `v5.8.11:143-147`, `v6.2.1:216-231`): outer loop = `unitDropinPaths`, inner loop = `sourcePaths`. **Scope specificity always beats search root priority**.
   - **Merge order for distinct filenames**: For every basename `*.conf`, the first directory in the scan order wins; all winning `.conf` files are then **sorted lexicographically by basename** (`sort.Strings`, ASCII/C order) and merged onto the base unit file (`cmd/quadlet/main.go:258-278`). Consequently, **any `.conf` file in a broader scope whose filename does not exist in a narrower scope is merged in full**.
4. **Edge cases in `strings.Split(unitName, "-")`**:
   - A unit with **no dash** (e.g., `kunet.container`) has `len(truncatedParts) == 1`, so it **never** reads `kunet-.container.d/`.
   - Consecutive dashes (`kunet--staging.container`) produce both `kunet--.container.d/` and `kunet-.container.d/`.
   - A trailing dash (`kunet-.container`) searches `kunet-.container.d/` twice (as exact and truncated).

### 4.2 User systemd Native Unit Drop-In Discovery and Precedence

Verified in [`systemd/src/shared/dropin.c`](https://github.com/systemd/systemd/blob/v263/src/shared/dropin.c#L147-L420) (`unit_file_expand_dropin_names`, `unit_file_find_dirs`, `unit_file_find_dropin_dirs`, `unit_file_find_dropin_paths`; identical semantics in `v255` and `v263`) and `systemd.unit(5)` ([`man/systemd.unit.xml:203-250`](https://github.com/systemd/systemd/blob/v263/man/systemd.unit.xml#L203-L250)):

1. **Applies to ALL native units AND all Quadlet-generated `.service` units**:
   - Native units: `<instance>.target`, `<instance>-release-check.service`, `<instance>-<job>.timer`, `<instance>-<job>.service`.
   - Quadlet-generated services: written to `$XDG_RUNTIME_DIR/systemd/generator/<service>.service`, then loaded by user systemd like any other `.service` unit — meaning systemd **also** reads `<service>.service.d/`, truncated `<prefix>-.service.d/`, `service.d/`, and dependency directories `.wants/`, `.requires/`, `.upholds/` across the User Unit Search Path (`~/.config/systemd/user/`, `/etc/systemd/user/`, `$XDG_RUNTIME_DIR/systemd/user/`, `$XDG_RUNTIME_DIR/systemd/generator/`, `/usr/lib/systemd/user/`, etc.).
2. **Prefix truncation algorithm** (`dropin.c:157-238`):
   - Repeatedly finds the last `-` (`strrchr(prefix, '-')`) and truncates immediately after it (`prefix[n+1] = 0`).
   - Stops if there is no `-` (so `kunet.target` and `kunet.service` **never** read `kunet-.target.d/` or `kunet-.service.d/`) or if the only `-` is leading (`n == 0`).
   - Chops a trailing `-` at most once (`chopped = true`).
   - Used not only for `.d/` drop-ins, but also for `.wants/`, `.requires/`, and `.upholds/` dependency directories (`dropin.c:152-154`)!
3. **Precedence difference vs Podman 5.6+**:
   - In `unit_file_find_dirs()` (`dropin.c:298-301`), the outer loop is `lookup_path` and the inner loop is `candidates` (exact -> truncated prefixes). Thus `~/.config/systemd/user/kunet-.service.d/10-x.conf` shadows `/etc/systemd/user/kunet-staging.service.d/10-x.conf`.
   - Top-level type drop-ins (`service.d/`, `target.d/`) are appended **after** all name/prefix directories across all `lookup_path`s (`dropin.c:366-384`), so any name-specific or dash-prefix drop-in in any lookup directory overrides a same-named file in `service.d/` or `target.d/`.
   - As with Quadlet, distinct `.conf` basenames across all matching directories are merged in lexicographic order.

### 4.3 Concrete Worked Examples

#### Example A: Single-Container Deployment (`kunet` vs `AS=staging`)

| Layer | Default Instance: `kunet.container` (generates `kunet.service`) | Named Instance: `kunet-staging.container` (generates `kunet-staging.service`) | Bleed-Through / Asymmetry |
| --- | --- | --- | --- |
| **Quadlet generator drop-ins** (`~/.config/containers/systemd/`, etc.) | 1. `kunet.container.d/`<br>2. `container.d/` | 1. `kunet-staging.container.d/`<br>2. **`kunet-.container.d/`**<br>3. `container.d/` | **Asymmetric**: `kunet-.container.d/` applies to `kunet-staging.container` (and every `AS=<name>`), **NOT** to default `kunet.container`. `container.d/` applies to both. |
| **User systemd drop-ins** (`~/.config/systemd/user/`, etc.) | 1. `kunet.service.d/`<br>2. `service.d/` | 1. `kunet-staging.service.d/`<br>2. **`kunet-.service.d/`**<br>3. `service.d/` | Same asymmetry at the systemd layer (plus `.wants/`, `.requires/`, `.upholds/`). |

#### Example B: Multi-Container Deployment (`kunet` vs `AS=staging`)

Suppose `kunet` has entry target `kunet.target`, app container `kunet-app.container`, worker `kunet-worker.container`, release check `kunet-release-check.service`, and network `kunet.network`.

| Unit Role | Default Instance (`kunet`) | Named Instance (`AS=staging` -> `kunet-staging`) | Shared Prefix Scopes That Bleed Across Instances |
| --- | --- | --- | --- |
| **App container** (Quadlet layer) | `kunet-app.container`:<br>1. `kunet-app.container.d/`<br>2. **`kunet-.container.d/`**<br>3. `container.d/` | `kunet-staging-app.container`:<br>1. `kunet-staging-app.container.d/`<br>2. `kunet-staging-.container.d/`<br>3. **`kunet-.container.d/`**<br>4. `container.d/` | **`kunet-.container.d/`** and `container.d/` apply to **BOTH** default (`kunet-app`, `kunet-worker`) **and** `kunet-staging-*`! |
| **App container** (systemd layer on generated `.service`) | `kunet-app.service`:<br>1. `kunet-app.service.d/`<br>2. **`kunet-.service.d/`**<br>3. `service.d/` | `kunet-staging-app.service`:<br>1. `kunet-staging-app.service.d/`<br>2. `kunet-staging-.service.d/`<br>3. **`kunet-.service.d/`**<br>4. `service.d/` | **`kunet-.service.d/`** and `service.d/` apply to **BOTH** default and `kunet-staging-*`! |
| **Entry target** (native systemd) | `kunet.target`:<br>1. `kunet.target.d/`<br>2. `target.d/` | `kunet-staging.target`:<br>1. `kunet-staging.target.d/`<br>2. **`kunet-.target.d/`**<br>3. `target.d/` | Asymmetric: `kunet-.target.d/` affects `kunet-staging.target` but not `kunet.target`. |
| **Release-check service** (native systemd) | `kunet-release-check.service`:<br>1. `kunet-release-check.service.d/`<br>2. `kunet-release-.service.d/`<br>3. **`kunet-.service.d/`**<br>4. `service.d/` | `kunet-staging-release-check.service`:<br>1. `kunet-staging-release-check.service.d/`<br>2. `kunet-staging-release-.service.d/`<br>3. `kunet-staging-.service.d/`<br>4. **`kunet-.service.d/`**<br>5. `service.d/` | **`kunet-.service.d/`** affects release-check **and** every container `.service` of both instances! |
| **Internal network** (Quadlet layer) | `kunet.network`:<br>1. `kunet.network.d/`<br>2. `network.d/` | `kunet-staging.network`:<br>1. `kunet-staging.network.d/`<br>2. **`kunet-.network.d/`**<br>3. `network.d/` | Asymmetric: `kunet-.network.d/` affects `kunet-staging.network` but not `kunet.network`. |

### 4.4 Local Contract Audit (`quadlet-settings.sh`, `members.sh`, `SKILL.md`)

1. **`quadlet-makefiles/contract/quadlet-settings.sh`** (lines 31–127):
   - Accurately models Podman 5.0–5.5, 5.6–5.8, 6.0–6.1, and 6.2+ Quadlet drop-in roots, precedence, and truncated dash-prefix scopes (`$unit.d`, `${prefix%%@*}@.$extension.d`, `$prefix-@.$extension.d`, `$prefix-.$extension.d`, `$extension.d`).
   - Therefore `contract_quadlet_resolve`, `contract_quadlet_values`, `contract_quadlet_require_value`, and `contract_quadlet_refresh` **already see** any Quadlet directive bleeding in from `<app>-.container.d/` or `container.d/`.
   - **Gap 1 (native systemd drop-in layer)**: `quadlet-settings.sh` intentionally resolves only Quadlet source drop-ins, not native systemd drop-ins (`<app>-.service.d/`, `service.d/`, `<app>-.target.d/`, `<app>-.service.wants/`), which systemd merges after generation.
   - **Gap 2 (`make config` visibility)**: `quadlet-makefiles/SKILL.md` specifies `make config` as printing "installed definitions and their immediate `.conf` drop-ins" (`<unit>.d/*.conf`). Under `AS=<name>`, a directive bleeding in from `<app>-.container.d/` or `<app>-<prefix>-.container.d/` would affect runtime behavior and `contract_quadlet_resolve`, yet remain invisible in `make config` unless `make config` is expanded or warned.
2. **`quadlet-makefiles/contract/members.sh`** (lines 66–81):
   - Correctly models `ServiceName=` overriding the generated `.service` unit name and container `systemd-$service` default (with `systemd-%p_%i` for `@`), while keeping `systemd-$base` for `Pod`, `Network`, and `Volume`, and falling back to `systemctl --user show` specifier expansion when `%` is present.
   - Minor edge case: line 74 handles template `@` defaults only for `Container` (`systemd-%p_%i`), not for template `.network`/`.volume` (`systemd-<base>-%i`).

---

## 5. Collision and Bleed-Through Hazards

### 5.1 Operator `<app>-.container.d/` (and `<app>-<name>-.container.d/`) Bleed-Through

- **Multi-container legacy hazard**: An operator running multi-container `kunet` (`kunet-app.container`, `kunet-worker.container`) may legitimately have created `~/.config/containers/systemd/kunet-.container.d/10-shared.conf` (e.g., setting `EnvironmentFile=`, `LogDriver=`, `PublishPort=`, `Network=`, or `[Install] WantedBy=default.target`). The moment `AS=staging` is deployed (`kunet-staging-app.container`, `kunet-staging-worker.container`), every `.conf` file in `kunet-.container.d/` whose basename is not shadowed in `kunet-staging-app.container.d/` or `kunet-staging-.container.d/` **silently merges into `kunet-staging-*`**.
- **Accumulating vs scalar directives**:
  - Multi-value directives (`EnvironmentFile=`, `PublishPort=`, `Volume=`, `Network=`, `Environment=`, `[Install] WantedBy=`) **accumulate** unless explicitly reset with an empty assignment (`Key=`). For example, a `kunet-.container.d/10-env.conf` with `EnvironmentFile=...` causes `kunet-staging-app.container` to load **two** runtime env files (or causes `SKILL.md`'s seeding logic to skip creating `20-environment.conf` because an `EnvironmentFile=` is already active!).
  - A `[Install] WantedBy=default.target` in `kunet-.container.d/` prevents `make disable` on `kunet-staging` from succeeding (`_contract_quadlet_boot` in `systemd.sh:81` checks loaded `WantedBy`/`RequiredBy`/`UpheldBy` and fails if another drop-in still pulls the unit in).
  - A `ContainerName=` or `ServiceName=` in `kunet-.container.d/` causes every matching container across both instances to claim the **same** Podman container name or generated `.service` filename!
- **Nested hyphenated instance bleed-through**: If an operator deploys `AS=staging` (creating `kunet-staging-.container.d/` for its members) and later deploys `AS=staging-canary` (`kunet-staging-canary-app.container`), then `kunet-staging-.container.d/` **bleeds into `kunet-staging-canary-*`**.

### 5.2 Quadlet Implicit Service-Suffix Collisions (Silent Atomic Overwrite!)

Quadlet appends implicit suffixes to non-container unit types when generating `.service` filenames (`quadlet.go:1560-1589`):
- `<base>.network` -> `<base>-network.service`
- `<base>.volume` -> `<base>-volume.service`
- `<base>.pod` -> `<base>-pod.service`
- `<base>.image` -> `<base>-image.service`
- `<base>.build` -> `<base>-build.service`
- `<base>.artifact` -> `<base>-artifact.service`

In [`cmd/quadlet/main.go:600-662`](https://github.com/containers/podman/blob/v6.2.1/cmd/quadlet/main.go#L600-L662) and [`pkg/systemd/quadlet/quadlet_common.go:5-14`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet_common.go#L5-L14):
- Quadlet sorts units by `SupportedExtensions` (`.artifact`/`.image`: 1 -> `.volume`/`.network`: 2 -> `.build`: 3 -> `.container`/`.kube`: 4 -> `.pod`: 5) and writes each generated `.service` file with `ioutils.NewAtomicFileWriterWithOpts` (`cmd/quadlet/main.go:286-306`), which performs an atomic rename with **zero duplicate-filename check**.
- **Concrete collision**: If default `kunet` defines `kunet.network` (order 2 -> generates `kunet-network.service`), and an operator runs a single-container install with `AS=network` (`kunet-network.container`, order 4 -> generates `kunet-network.service`), `kunet-network.container` **silently overwrites** `kunet-network.service`! Conversely, if default `kunet` defines `kunet.pod` (order 5 -> `kunet-pod.service`), `kunet.pod` **silently overwrites** `kunet-pod.container`'s `kunet-pod.service`!

### 5.3 Member-Suffix Collisions (`AS=app`, `AS=worker`, `AS=db`, `AS=release-check`)

Because `-` is used simultaneously as the separator in `<app>-<name>`, in `<instance>-<member>`, and potentially inside `<name>` or `<member>`:

1. **Direct generated-vs-native unit shadowing (`AS=release-check`)**:
   - In a deployment where `<app>` has native unit `kunet-release-check.service` in `~/.config/systemd/user/`, a single-container `AS=release-check` creates `kunet-release-check.container` -> generates `$XDG_RUNTIME_DIR/systemd/generator/kunet-release-check.service`.
   - Per systemd's User Unit Search Path (`man/systemd.unit.xml:63-81`), `~/.config/systemd/user/` has **strictly higher priority** than `$XDG_RUNTIME_DIR/systemd/generator/`. Systemd silently loads the native `kunet-release-check.service` and **completely ignores** the generated Quadlet service!
2. **Direct container/member filename collision (single-container or mixed topologies)**:
   - If default `<app>` has `kunet-app.container`, `kunet-worker.container`, or `kunet-db.container` (or `kunet-db.volume`), any instance producing `<app>-app.container` / `<app>-db.volume` directly collides on the Quadlet filename and Podman resource name (`systemd-kunet-db`).
3. **Hyphenated member-name ambiguity (multi-container topologies)**:
   - Suppose multi-container `kunet` has members `app`, `worker`, and a hyphenated member `app-worker` (or `db-backup`).
   - Deploying `AS=app` produces `kunet-app-worker.container` — the **exact same filename, service name, drop-in directory, and default container name** as the default instance's `app-worker` member!
   - Even with single-word members (`app`, `worker`, `db`), deploying both `AS=staging` (`kunet-staging-app.container`) and `AS=staging-app` creates `kunet-staging-app.target` alongside `kunet-staging-app.service`, plus `kunet-staging-app-*` inherits `kunet-staging-app-.container.d/` and `kunet-staging-.container.d/`.
4. **Podman pod vs container name collision**:
   - If default `<app>` has `kunet-db.container` (container `systemd-kunet-db`) and `AS=db` has `kunet-db.pod` (pod `systemd-kunet-db`), Podman rejects creation because pods and containers cannot share the same name (`podman-systemd.unit(5):1274-1275`).

### 5.4 Global Podman Resource Collisions (Networks, Volumes, Containers)

All Podman container names, pod names, network names, and volume names are **scoped per Linux user**, not per systemd target or deployment instance:
- Any un-templated / hardcoded `ContainerName=<app>`, `NetworkName=<app>-net`, `VolumeName=<app>-data`, or `PodName=<app>` in a Quadlet template or drop-in collides immediately when `<app>-<name>` is co-located with `<app>`.
- Default Quadlet names (`systemd-<unit-stem>`) are automatically isolated **only** when every Quadlet filename itself is scoped to `<instance>` (e.g., `<instance>.network`, `<instance>-db.volume`, `<instance>-app.container`) and no drop-in overrides the resource name to a fixed string.

---

## 6. Interactions with Template Units (`@`) and Custom `ServiceName=` / `ContainerName=` Overrides

### 6.1 Template Units (`@`)

1. **Default resource names and quirks**:
   - **Containers** (`quadlet.go:962-963`): Default `ContainerName` is `systemd-%p_%i` (contains `_`, which is non-RFC 1123 for strict URI/DNS parsers). Because `%p` and `%i` remain unresolved at generator time, `GetContainerResourceName()` returns `""` (`quadlet.go:986-998`), so another container **cannot** use `Network=<template>.container` (`quadlet.go:1870-1873`).
   - **Networks & Volumes** (`quadlet.go:977-979`):
     ```go
     if strings.Contains(unit.Filename, "@") {
         resourceName = resourceName[:len(resourceName)-1] + "-%i"
     }
     ```
     For a template file `kunet-data@.volume`, this produces `systemd-kunet-data-%i` (intended). **Upstream bug in Podman 5.8.11 and 6.2.1**: for an *explicitly instantiated* file `kunet-data@staging.volume`, `resourceName` is `systemd-kunet-data@staging`, and slicing `[:len-1]` strips the final character `g` instead of `@staging`, producing `systemd-kunet-data@stagin-%i` unless `VolumeName=` / `NetworkName=` is explicitly set!
2. **Podman 6.2+ drop-in auto-instantiation (`loadTemplateInstances`)**:
   - Starting in Podman `v6.2.0` ([`cmd/quadlet/main.go:133-191`](https://github.com/containers/podman/blob/v6.2.0/cmd/quadlet/main.go#L133-L191), [`podman-systemd.unit(5):170-191`](https://github.com/containers/podman/blob/v6.2.1/docs/source/markdown/podman-systemd.unit.5.md?plain=1#L170-L191)), merely creating an **empty** directory `foo@bar.container.d/` in any Quadlet search path automatically instantiates `foo@bar.service` from `foo@.container` (inheriting its `[Install]` directives!). Orphaned drop-in directories left behind after uninstalling an instance would silently re-enable it if a matching `@` template exists.
3. **Quadlet vs systemd template dash-prefix drop-in difference**:
   - For `kunet-staging@1.container`:
     - Quadlet (`unitfile.go:972-996`) searches: `kunet-staging@1.container.d/`, `kunet-staging@.container.d/`, `kunet-@.container.d/`, `kunet-.container.d/`, `container.d/` (does **not** search `kunet-@1.container.d/`).
     - systemd (`dropin.c:157-238`) for the generated `kunet-staging@1.service` searches `kunet-staging@1.service.d/`, `kunet-staging@.service.d/`, `kunet-@.service.d/`, **`kunet-@1.service.d/`**, `kunet-.service.d/`, and `service.d/`.
4. **Why `AS=<name>` should NOT be modeled via systemd `@` templates without explicit care**:
   - Multi-container apps need a native `<instance>.target` + multiple distinct member Quadlets + per-instance `.network`/`.volume` units; `@` template cross-referencing works only when every referenced Quadlet is also a template (`foo-data@.volume`), breaks on explicit `foo@staging.volume` defaults (bug above), embeds `_` in default container names (`systemd-%p_%i`), and requires `DefaultInstance=` or Podman 6.2+ drop-in instantiation for enablement.

### 6.2 Custom `ServiceName=` Overrides

- `getServiceName()` ([`quadlet.go:1590-1599`](https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet.go#L1590-L1599)) returns the `ServiceName=` value verbatim (without appending `.service`, `-network`, `-volume`, `-pod`, or `@`).
- **On templates**: Setting `ServiceName=custom` on `foo@.container` drops the `@`, breaking template semantics unless the value itself ends with `@`.
- **On containers vs non-containers**: Changing `ServiceName=` changes the generated `.service` unit name **and** the default container name (`systemd-%N`), but leaves default `NetworkName`/`VolumeName`/`PodName` unchanged (`systemd-<filename-stem>`).
- **Hazard under `AS=<name>`**:
  - An operator setting a fixed `ServiceName=` in a shared `<app>-.container.d/` drop-in causes all co-located instances to generate the **exact same `<ServiceName>.service`**, silently overwriting each other in `$XDG_RUNTIME_DIR/systemd/generator/`.
  - Even in a unit-specific drop-in, `ServiceName=` changes which unit `make start`/`stop`/`status`/`members` must target and can collide with another instance's generated or native `.service` unit.

### 6.3 Custom `ContainerName=` / `NetworkName=` / `VolumeName=` / `PodName=` Overrides

- Setting a static `<Type>Name=` in `<app>-.container.d/` (or `container.d/`) causes an immediate Podman resource-name collision across co-located instances.
- Setting a `%N`-based `NetworkName=`/`VolumeName=`/`PodName=` breaks cross-unit Quadlet references (`podman-systemd.unit(5):337-343`).
- `quadlet-makefiles/contract/quadlet-settings.sh` already tracks `ContainerName`, `ServiceName`, `PodName`, `NetworkName`, and `VolumeName` as last-wins scalar directives in `_contract_quadlet_effective()` (`quadlet-settings.sh:199-203`), so consumers can explicitly reject or validate them via `contract_quadlet_reject_values` / `contract_quadlet_require_value`.

---

## 7. Primary Sources

### `containers/podman`
- `podman-systemd.unit(5)` (`v6.2.1`): https://github.com/containers/podman/blob/v6.2.1/docs/source/markdown/podman-systemd.unit.5.md (drop-ins, templates, `ServiceName=`, `ContainerName=`, `PodName=`, `NetworkName=`, `VolumeName=`, resource naming caveats)
- `pkg/systemd/parser/unitfile.go` (`v6.2.1`, lines 950–1007): https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/parser/unitfile.go#L950-L1007 (`GetTemplateParts`, `GetUnitDropinPaths`)
- `pkg/systemd/quadlet/quadlet.go` (`v6.2.1` & `v5.8.11`): https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet.go (`getContainerName`, `getResourceName`, `GetContainerResourceName`, `GetUnitServiceName`, `getServiceName`, `GetPodResourceName`, `addNetworks`, `handleStorageSource`, `handlePod`, `translateUnitDependencies`)
- `pkg/systemd/quadlet/quadlet_common.go` (`v6.2.1`): https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/quadlet_common.go (`SupportedExtensions` processing order)
- `pkg/systemd/quadlet/unitdirs.go` (`v5.8.11`, `v6.0.0`, `v6.2.1`): https://github.com/containers/podman/blob/v6.2.1/pkg/systemd/quadlet/unitdirs.go (`getRootlessDirs`, `UnitDirDistro` added in `v6.0.0`)
- `cmd/quadlet/main.go` (`v5.5.2`, `v5.6.0`, `v5.8.11`, `v6.0.0`, `v6.1.0`, `v6.2.0`, `v6.2.1`):
  - `v5.5.2` root-first loop: https://github.com/containers/podman/blob/v5.5.2/cmd/quadlet/main.go#L358-L362
  - `v5.6.0` scope-first loop: https://github.com/containers/podman/blob/v5.6.0/cmd/quadlet/main.go#L143-L147
  - `v6.2.0`/`v6.2.1` `loadTemplateInstances`, `resolvedDir`, `generateServiceFile`: https://github.com/containers/podman/blob/v6.2.1/cmd/quadlet/main.go#L133-L306
- `libpod/define/config.go` (`v6.2.1`, lines 16–22): https://github.com/containers/podman/blob/v6.2.1/libpod/define/config.go#L16-L22 (`NameRegex`, `RegexError`)
- `libpod/options.go` (`v6.2.1`): https://github.com/containers/podman/blob/v6.2.1/libpod/options.go (`WithName`, `WithVolumeName`, `WithPodName`, `WithPodHostname`)
- `libpod/networking_common.go` (`v6.2.1`): https://github.com/containers/podman/blob/v6.2.1/libpod/networking_common.go (`getNetworkOptions`, `getNetworkPodName`, `getExtraNetworkAliases`, `dnsNamesForNetwork`)
- `libpod/container.go` (`v6.2.1`, lines 706–771): https://github.com/containers/podman/blob/v6.2.1/libpod/container.go#L706-L771 (`hostname`, `Hostname`, `NetworkHostname`)
- `cmd/podman/networks/create.go` (`v6.2.1`, lines 83, 120): https://github.com/containers/podman/blob/v6.2.1/cmd/podman/networks/create.go#L83-L124 (`DNSEnabled: !DisableDNS`)

### `containers/common` & `containers/container-libs`
- `libnetwork/types/define.go` (`v0.64.1`): https://github.com/containers/common/blob/v0.64.1/libnetwork/types/define.go (`NameRegex`, `ErrInvalidName`, `MaxInterfaceNameLength = 15`)
- `libnetwork/internal/util/create.go` (`v0.64.1`): https://github.com/containers/common/blob/v0.64.1/libnetwork/internal/util/create.go (`CommonNetworkCreate`)
- `libnetwork/internal/util/validate.go` (`v0.64.1`): https://github.com/containers/common/blob/v0.64.1/libnetwork/internal/util/validate.go#L164-L179 (`ValidateInterfaceName`)
- `libnetwork/netavark/config.go` (`v0.64.1` & `containers/container-libs` `common/v0.70.0`): https://github.com/containers/common/blob/v0.64.1/libnetwork/netavark/config.go#L32-L45 (`<network.Name>.json`)

### `containers/netavark` & `containers/aardvark-dns`
- `netavark/src/network/create_config/validation.rs` (`v2.1.0`): https://github.com/containers/netavark/blob/v2.1.0/src/network/create_config/validation.rs#L12-L77 (`validate_name_id`, `validate_interface_name`)
- `netavark/src/network/constants.rs` (`v2.1.0`): https://github.com/containers/netavark/blob/v2.1.0/src/network/constants.rs (`PODMAN_DEFAULT_SEARCH_DOMAIN = "dns.podman"`, `MAX_INTERFACE_NAME_LEN = 15`)
- `netavark/src/dns/aardvark.rs` (`v2.1.0`): https://github.com/containers/netavark/blob/v2.1.0/src/dns/aardvark.rs (`SafeString`, `%int` internal network filename)
- `netavark/src/network/bridge.rs` (`v2.1.0`): https://github.com/containers/netavark/blob/v2.1.0/src/network/bridge.rs#L270-L350 (`maybe_add_alias`, `AardvarkEntry`)
- `aardvark-dns/src/config/mod.rs` (`v2.1.0`): https://github.com/containers/aardvark-dns/blob/v2.1.0/src/config/mod.rs (`parse_configs`, lowercase normalization)
- `aardvark-dns/src/backend/mod.rs` (`v2.1.0`): https://github.com/containers/aardvark-dns/blob/v2.1.0/src/backend/mod.rs (`DNSBackend`, per-network `name_mappings`, `lookup`)
- `aardvark-dns/src/dns/coredns.rs` (`v2.1.0`): https://github.com/containers/aardvark-dns/blob/v2.1.0/src/dns/coredns.rs#L400-L455 (`reply_ptr` `Name::from_ascii` validation)

### `systemd/systemd` & RFCs
- `systemd.unit(5)` (`v263`): https://github.com/systemd/systemd/blob/v263/man/systemd.unit.xml#L63-L325 (User Unit Search Path, unit name validity, 255-byte limit, truncated dash-prefix drop-ins, `type.d/`, escaping)
- `src/basic/unit-name.h` (`v263`, line 6): https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.h#L6 (`UNIT_NAME_MAX 256`)
- `src/basic/unit-name.c` (`v263`, lines 19–112, 302–340): https://github.com/systemd/systemd/blob/v263/src/basic/unit-name.c#L19-L112 (`VALID_CHARS`, `unit_name_is_valid`, `do_escape`, `unit_name_escape`)
- `src/shared/dropin.c` (`v255` & `v263`): https://github.com/systemd/systemd/blob/v263/src/shared/dropin.c#L115-L420 (`unit_file_expand_dropin_names`, `unit_file_find_dirs`, `unit_file_find_dropin_dirs`, `-ENAMETOOLONG` handling)
- RFC 1035 §2.3.4 (63-octet label limit, 255-octet wire name limit): https://datatracker.ietf.org/doc/html/rfc1035#section-2.3.4
- RFC 1123 §2.1 (hostnames: `[a-zA-Z0-9-]`, must start and end with alphanumeric): https://datatracker.ietf.org/doc/html/rfc1123#section-2.1

### Local Repository Contract
- `quadlet-makefiles/contract/quadlet-settings.sh` (Quadlet drop-in search, Podman 5.x/6.x precedence, scalar vs multi-value resolution)
- `quadlet-makefiles/contract/members.sh` (member service/resource name derivation and specifier fallback)
- `quadlet-makefiles/contract/systemd.sh` (`_contract_quadlet_boot` / `_contract_native_boot` boot-policy verification)
- `quadlet-makefiles/SKILL.md` (`make config`, `make members`, `make enable`/`disable`, drop-in seeding)
