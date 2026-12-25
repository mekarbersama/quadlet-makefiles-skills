---
name: quadlet-makefiles
description: Author, review, or operate a standalone Quadlet deployment Makefile for multi-instance (AS=<name>) deployments and commit-tagged releases on rootless Podman and user systemd.
---

# Quadlet Makefiles

Give operators a dedicated `<app>-make` deployment repository. Its root Makefile is the
entry point on the deployment host. Keep the managed application checkout, such as
`parcel-make/parcel/`, disposable and Git-ignored. Commit the Makefile, helpers,
registration templates, default drop-ins, fixtures and operator README to `<app>-make`. Resolve
helper paths relative to the Makefile. Keep the Dockerfile, build-context ignore rules,
dependencies, lockfiles, assets and local development commands in the application
repository, and link its README to the deployment repository.

Derive the remote, release branch, deployment members, runtime environment, ports,
storage, application commands and readiness response from the application. Document them
in the operator README. The Linux deployment user needs GNU Make, Git and its transport
helpers, Bash, GNU coreutils, GNU findutils, `awk`, `grep`, `sed`, `cmp`, `flock`, local rootless
Podman 5+ with Quadlet, and a running systemd user manager with `systemctl`, `systemd-analyze` and
`journalctl`. Include the application's probe client if needed. Run stack-specific
executables in containers.

Use singular `{object}-{verb}` targets for repository and data operations. Use
bare verbs for top-level actions and the systemd and application entry points below.
Match internal script subcommands to public target names. Remove retired targets and
compatibility aliases, including `clone`, `clean`, `check-contract` and per-command
application wrappers. Declare action targets phony and keep Make expansion free of
mutations so `make -n install` is side-effect-free.

## Report command failures

Preserve raw stderr from every external command the Makefile or its helpers run,
including Git, Podman, `systemctl`, `journalctl`, readiness probes, application
commands, database and storage tools, and coreutils. Skip redundant failure messages
and never guess the cause or suggest speculative fixes such as checking SSH access
after a failed clone.

Add only observed facts, recovery outcomes and verified next steps for deterministic
checks. Report an unexpected readiness response, the result of a rollback or paths
preserved for recovery. If the application checkout is absent during a build, direct
the operator to `make repo-clone`.

Suppress stderr only for intentional capability or existence probes with a handled
fallback, such as terminal width detection or using the original Quadlet definition
path when resolution fails. Never suppress stderr if the failure aborts the operation.

## Target a deployment instance

Omit `AS` to operate the default unnamed **deployment instance** (`<instance>` is
`<app>`). Supply an **instance name** on the Make command line, e.g.
`make install AS=staging`, for `<app>-<name>`. It can run alone or alongside the
default under the same Linux deployment user. Share the application checkout,
local commit-tagged images and immutable build generation records. Isolate each
registration, unit set, container, network, volume, runtime env file and boot policy.

Use the deployment user's XDG configuration, data and state roots (defaulting to
`~/.config`, `~/.local/share` and `~/.local/state`). Keep flat sibling directories.

| Path | Contents |
| --- | --- |
| `<config>/<instance>/.env` | Default runtime env file |
| `<data>/<instance>/` | Persistent application data |
| `<state>/<app>/` | Build generation records and **shared repository lock** |
| `<state>/<instance>/` | Registration journal, runtime state and **instance lock** |

The state directories coincide on the default, with distinct lock files and zero host
migration. Reject symlinked state directories and lock files. Never create a state
directory for a read-only command or a misspelled, unregistered instance on an
operation requiring registration.

### Route and validate AS

Accept `AS=<name>` on `install`, `rebuild`, `uninstall`, `start`, `stop`, `restart`,
`status`, `enable`, `disable`, `reset-failed`, `logs`, `probe`, `config`, `members`,
the stack dispatcher and exposed data targets. Reject it on shared targets
(`repo-clone`, `repo-clean`, standalone `build`, `daemon-reload`, `help`, `test`)
and bare `make AS=<name>`. Apply two guards before locking or changing state.

1. In Make, set global `unexport AS`. Only inside `ifeq ($(origin AS),command line)`,
   reject empty `$(value AS)` and inspect `MAKECMDGOALS` at parse time. When both
   `build` and `install` are requested, fold `build` into a recipe-free `build: install`
   so `make -j build install AS=<name>` also runs once. Reject any remaining shared
   goal before any recipe starts. Use pure Make so dry runs stay side-effect-free.
   On instance targets use `private override export AS := $(value AS)` inside that
   conditional. Never expand the supplied text. Ignore built-in `AS = as` and shell exports.
2. At Bash entry call `contract_instance_resolve <app> [suffix ...]` or, on shared
   actions, `contract_instance_reject <target>`. Both capture the input and immediately
   `unset AS`, even on failure, before spawning children. Propagate errors. On success
   the resolver sets `contract_instance` and `contract_instance_name` (empty on default).

Reject explicit `AS=`, exact `AS=default` (advise omission) and any name outside
`^[a-z0-9]+(-[a-z0-9]+)*$`. Never normalize. Pass every managed member and resource
suffix without the leading dash so each named unit stem, including suffixes, stays
within 55 bytes (63 with `systemd-`). Reject exact or hyphen-delimited trailing
matches for `network`, `volume`, `pod`, `image`, `build`, `artifact`, `release-check`,
consumer suffixes and prefixes derived by splitting one consumer suffix before
another. For example, `api-worker` and `worker` also reserve `api` and endings like
`-api`. Otherwise `staging` and `staging-canary` can coexist.

### Order the locks

Use `contract_lock <path> [fd_var]` with an existing parent. For early release pass
a descriptor variable name and call `contract_unlock <fd>` with its value.

- `repo-clone`, `repo-clean` and standalone offline `build` take only the shared repository lock.
- Online `install` and `rebuild` take the instance lock first, then the shared repository
  lock for selection and image preparation. Release the shared repository lock
  immediately after preparation, before registration verification or restart.
- Offline exact `install COMMIT=<sha> GENERATION=<n>` and purely instance-scoped
  mutations take only the instance lock. Hold it through recovery, changes, verification,
  cleanup and any requested restart. Never add a third lock for `daemon-reload`.

## Select a source revision and prepare a release

| Command | Behavior |
| --- | --- |
| `make repo-clone [COMMIT=<full-sha>]` | Create the application checkout or fetch and prune published branch heads from the configured origin. A pin must be a full 40-hex commit SHA reachable from a published origin branch. Detach at the pin or select and fast-forward the configured release branch. Publish a new application checkout only after selection succeeds. |
| `make repo-clean` | Remove only the verified application checkout. An absent application checkout is success. The deployment helpers, registration and local images remain available. |
| `make build [REBUILD=1]` | Prepare a release from the selected HEAD, including a detached pin, without fetching or selecting another source revision. Before looking up images, reject tracked edits, untracked non-ignored files, in-progress Git operations and index flags that hide changes. If the application checkout is absent, direct the operator to `make repo-clone`. Prebuilding leaves the registration and runtime state unchanged. |
| `make install [AS=<name>] [COMMIT=<full-sha>] [REBUILD=1]` | Select the source revision online as in `repo-clone`, prepare the release and register it. An unpinned install after a pin selects the current tip of the configured release branch. |
| `make install [AS=<name>] COMMIT=<full-sha> GENERATION=<n>` | Verify the exact release against its local record and image IDs, then register it. Accept a non-negative build generation, including an explicit `GENERATION=0`, and require `REBUILD=0` or omission of that option. This path works offline and after `repo-clean`, without recreating the application checkout. |
| `make rebuild [AS=<name>]` | Read the installed source revision and run the equivalent of `make install [AS=<name>] COMMIT=<installed-sha> REBUILD=1`. Require an owned registration. Reject supplied `COMMIT`, `GENERATION` and `REBUILD` values, including explicit empty values. |
| `make uninstall [AS=<name>]` | Remove the stopped, owned registration. Reject `UNSAFE=1` and `RESTART=1`. |

Both install forms and `rebuild` accept `UNSAFE=0|1` and `RESTART=0|1`. Under the
instance lock, `rebuild` validates the registration inventory and reads its
source revision even if its old images are missing. Select that revision online,
recreate the application checkout if needed, verify publication on origin and materialize
submodules. Build `latest + 1` for that source revision and register the new references
and full image IDs only for the selected deployment instance. For example,
`make rebuild AS=staging` reads staging's installed source revision and advances
the shared build generation while preserving the default registration.

Before using an existing application checkout, verify its fixed path, Git root and
directory, expected origin and local ownership marker. Reject foreign paths and
symlinks. Protect local changes, in-progress Git operations, unpublished detached HEADs
and diverged branches when switching. Before deleting, also check ignored and untracked
files, stashes, linked worktrees, local tags, and commits reachable only from local refs
or reflogs. Refresh and prune remote branch refs and verify local tags against the
remote before judging publication. If remote verification fails, `repo-clean` must keep
the application checkout and surface Git's error without assuming the remote is
offline. If any work would be lost, keep the application checkout and identify the
blocker.

Use `localhost/<app>:<tag>` for the main image and `localhost/<app>-<subsystem>:<tag>`
for additional images. A release can supply one image to several deployment members.
Build generation 0 uses the full source SHA as its tag, even with `REBUILD=1`.
Subsequent build generations append the same numeric suffix to every image, starting at
`-1`. `REBUILD=1` reruns the recipe with normal Podman caching. Ordinary build and
install reuse the latest verified build generation even if the current recipe changed.
If any image of the latest generation is missing locally, report it and build the next
generation. Preserve the prior record and reserve its number permanently.

Allowlist build inputs, trace required assets into the final images and keep runtime
secrets out of the build context. During online selection, materialize recorded
submodule revisions for offline builds. Building with the Git remote offline still
requires the recipe's base images and dependencies.

Build under temporary tags and verify each image ID before publishing the complete
release. Pass the SHA-256 digest of the actual deployment build inputs as
`contract_recipe_revision` for each new build. Under the application's XDG state
directory, atomically publish an immutable generation record with the source revision,
build generation, recipe digest and ordered references and IDs. Reuse the selected
record's `contract_record_recipe` for the registration inventory. Keep older generation
records selectable when the digest is absent. Preserve that absence as an empty `#
Recipe=` header for a verified legacy record. Build a new generation to add recorded
provenance. When adopting an older single-image deployment, record the ID of its
existing bare-SHA tag once through the legacy adoption path.

Recover interrupted image publication by removing its temporary tags and verified
partial final tags. Treat other unrecorded tags as uncommitted and keep completed
generations immutable. Report an image ID mismatch and direct the operator to select
that source revision and run `make build REBUILD=1`. Propagate Podman image-store and
inspection errors. Exact selection fails on missing or mismatched images and on a
legacy `.pruned` hard-link marker. Read legacy markers in place and leave them intact.
Report `Reused <tag>` or `Built <tag>` for each image.

Manage local images directly with `podman image rm` or `podman image prune`. A stopped
registration whose containers were removed can lose its images to `podman image prune -a`.

## Choose the entry unit and verify releases before start

Render concrete `<instance>`-prefixed Quadlet and native units and all cross-file
references. Avoid `@` templates. Give each deployment instance its own `.network`
so containers can use role-based aliases such as `NetworkAlias=db`. Alongside the
consumer ownership marker write `# Instance=<instance>` on every managed definition.
Require an exact match before adoption, refresh or removal. Only on the default
accept a missing header and write `# Instance=<app>` on refresh. Reject mismatches
everywhere.

Use the Quadlet-generated service for an application with one registered container. For
multiple containers operated together, use a native user `<instance>.target` and individual
Quadlets, including when members share an image. Temporary build, migration and admin
containers are outside the registration. Give the native target
`WantedBy=default.target` and have it pull in long-running services and timers. Use
`PartOf=` on long-running services and timers for group stop and restart. The timer
starts its one-shot service. When group shutdown must also stop an active
timer-triggered job, use `StopPropagatedFrom=<instance>.target` on that service.

Write one `# Recipe=<digest>` line and one ordered `# Image=<reference> <id>` line per
release image into the installed entry definition. Use the native target definition or,
for a single container, its Quadlet definition. Use the selected release record's digest
and exact local references and full image IDs. Verify inventory syntax, the recorded
recipe digest, image order, configured image names and consistent build generation.
Before workloads start, check actual local IDs and effective Quadlet settings. Keep the
settings needed to detect drift with the registration. Fail on missing or inconsistent
inventory, drift, foreign definitions or an unfinished registration. This verification
uses the installed release and works without the application checkout or Git remote.

For a native target, require a one-shot release-check service and order workloads after
it with `Requires=` and `After=`. Ensure a later restart verifies again. For a
single-container Quadlet, use `[Service] ExecStartPre=` to run the same verification.
The hook must be able to run while a synchronous `systemctl start` holds the instance
lock. Keep this pre-start verification independent of the application readiness
probe.

## Register or unregister the release

Keep the **runtime env file** outside both repositories. For new deployments and
newly seeded `20-environment.conf` drop-ins, default `EnvironmentFile=` to the expanded
path `${XDG_CONFIG_HOME:-$HOME/.config}/<instance>/.env`. Document how the deployment user
provisions it with mode `0600`. On existing deployment hosts, preserve active
`EnvironmentFile=` paths.

1. Verify local rootless Podman 5+ and a running user manager. Check pending jobs with `contract_systemd_check_pending_jobs <unit>...` for only this instance's deployment members. Block on matching jobs or query failure. Require stopped deployment units and containers unless `UNSAFE=1` is allowed for this operation. Derive writable mount ownership from the runtime identity and rootless user-namespace mapping. Verify ownership markers and loaded unit identities before changing definitions. Require writable host bind mounts to resolve strictly inside this instance's own data or state directory. Shared read-only files such as TLS CA bundles are allowed. Reuse retained volumes and directories on reinstall of the same instance. Refuse cross-layer shadowing (e.g. a native unit masking a generated service), conflicts, foreign definitions and symlinked definitions.
2. Stage owned definitions beside their destinations under `${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd/` for Quadlets and `${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/` for native units. Include the release inventory on the entry definition and the exact local `Image=` tag and `Pull=never` on application containers. Refresh owned definitions on every install, including image cache hits. Put operator settings in the adjacent drop-in directories.
3. Limit legacy `production.env` and `<app>.conf` compatibility to the default deployment instance. On the default, for a container with a readable legacy `<app>.conf`, preserve it and skip all four numbered defaults. Treat an unreadable or dangling legacy entry as an error. For all other containers seed the missing `20-environment.conf`, `20-logging.conf`, `20-publish-port.conf` and `20-restart-policy.conf` independently in exact `<unit>.d/` only. Skip the environment or port default when exact drop-ins already set `EnvironmentFile=` or `PublishPort=`, respectively. On the default also skip the environment default for any active `EnvironmentFile=` path. Publish complete files with atomic create-if-absent semantics, verify readability and preserve operator files such as `10-boot.conf`. To change the port, edit the active mapping in its existing file. Additional `PublishPort=` values accumulate unless reset. On the default, if the legacy entry appears during publication or reload, fail and preserve it.
4. Before changing registration, durably record the transaction intent and before-images or prior absence of affected owned definitions, the managed boot link and any default drop-ins to be created. Use private persistent state in `<state>/<instance>/` and retain the staged identities and contents needed to distinguish deployment changes from operator edits. Atomically publish the registration journal and flush it and its recovery data before mutating the host. Recover pending registration under the instance lock before a new registration operation needs Git or starts changing files.
5. Publish or remove the owned definitions, validate effective Quadlet settings for registration, and reload with `systemctl --user daemon-reload`. For install and rebuild, require `LoadState=loaded`, the correct `SourcePath` for generated services and `FragmentPath` for native units, then refresh and revalidate effective settings and image IDs. For uninstall, verify the owned definitions were removed. Mark completion durably after verification. Report the entry unit, installed paths, selected images and resulting runtime state. In the install summary print effective `PublishPort=` mappings. Operators allocate distinct ports. Never scan siblings.
6. On registration failure or interruption, recover the prior registration or its prior absence. Preserve running deployment members during live rollback. Restore only transaction-owned changes, including any managed boot link. When undoing a seeded default, capture the directory entry before checking that its identity and contents still match what the deployment created. Preserve operator edits and replacements. Restore entries without overwriting newer files. Retain and report the journal and backups if recovery collides or fails. Reload the user manager after restoring the registration, and report a failed recovery reload with `systemctl --user daemon-reload` as the retry command.

For both default and named deployments, have `make uninstall` report three groups by actual path or
resource name. Leave sibling registrations and resources untouched.

- **Removed** — only the selected instance's owned definitions, managed boot link and completed journal.
- **Retained instance resources** — drop-ins, runtime env files, persistent volumes, directories and **external databases**.
- **Retained shared resources** — application checkout, local images and build generation records.

### Opt in to live changes or restart after success

Export `UNSAFE` and `RESTART` with defaults of `0`. Require the exact values `0` or
`1`, rejecting empty and invalid values before host mutations. `UNSAFE=0|1` applies to
`install`, `rebuild`, mutating data targets (`db-restore`, `db-clean`, `storage-restore`,
`storage-clean`), and read-only export targets (`db-export`, `storage-export`).
`RESTART=0|1` applies only to `install`, `rebuild`, and mutating data targets;
`db-export`, `storage-export`, and `uninstall` reject `RESTART=1`.

- `UNSAFE=1` skips only the stopped-unit and stopped-container checks. Keep `flock`,
  pending systemd job checks, ownership and symlink checks, conflict detection,
  effective Quadlet validation, image ID verification and interactive confirmations. Live
  `db-export` and `storage-export` emit a factual stderr warning only when application
  workloads were actually active.
- `RESTART=1` (mutating targets only) runs `systemctl --user restart <entry>` while
  holding the instance lock after the primary operation commits and its cleanup
  succeeds. Finish the registration journal and release locks needed by pre-start
  verification before invoking systemd. Wait for temporary database maintenance cleanup
  before restarting. Start the entry if it was stopped. Skip the restart on failure or
  cancelled confirmation. Propagate a failed restart and leave the committed changes in
  place.
- With `RESTART=0`, live install and rebuild report that running deployment members
  keep their previous observed images until `make restart`. A failure-triggered restart
  or scheduled timer can start a member on the newly registered image before that
  cutover. Check compatibility with the shared schema and runtime UID or mount
  ownership changes before registering live.

### Validate effective Quadlet settings

Use `contract_quadlet_resolve` on each installed Quadlet definition. The resolver
searches for the specific unit, matching template and truncated dash-prefix scopes, then
type-wide drop-ins like `container.d`. For the same filename, Podman 5.6+ prioritizes
scope specificity before search order. Earlier Podman 5 releases prioritize search
order first. The search visits the runtime, configuration, shared administrator and
matching administrator UID directories in that order. Podman 6+ also searches shared
distribution and matching distribution UID directories. Shared roots exclude other
UIDs' subtrees. Podman 6.2+ checks the resolved definition's directory after the normal
roots at each scope. Surviving `.conf` files apply in filename order. The resolver handles
comments and backslash continuations.
An empty assignment clears earlier values of that directive. An explicit
`[Container] Entrypoint=` is retained because it can clear the image entrypoint.

Validate the resulting values rather than checking only the template or adjacent files.
Use `contract_quadlet_require_value` for a single required value and
`contract_quadlet_reject_values` for forbidden directives. Check that application
containers use the selected registered images and `Pull=never`, and validate runtime
configuration, ports, resources and ownership as appropriate.

Reject `ServiceName=`. Allow `ContainerName=`, `NetworkName=`, `VolumeName=` and
`PodName=` only when absent or exactly the expected instance-scoped resource name.

For named instances, validate both layers and report offending file paths.
Both rejection helpers match keys literally. Omit the keys to reject all
surviving inherited directives in the section, as required for `[Install]`.

- Query `contract_quadlet_values <definition> <section> <key> <array> [scope]`
  with `exact` for exact drop-ins or `broader` for inherited values. Use
  `contract_quadlet_reject_broader_values <definition> <section> [<key>...]`
  to reject surviving `EnvironmentFile=`, `PublishPort=` and all `[Install]`
  directives from truncated `<prefix>-.<ext>.d/`, template or type-wide
  `<ext>.d/` drop-ins. Exact overrides or empty resets must remove inherited
  values completely. A second port mapping alone leaves the first active.
- For native units and generated services use
  `contract_systemd_reject_prefix_values <unit> <section> [<key>...]` to reject
  `EnvironmentFile=`, `ExecStart=`, `ExecStartPre=` and all `[Install]` directives
  supplied by truncated native `<prefix>-.<type>.d/` drop-ins. This restriction
  leaves exact and type-wide native drop-ins and benign shared settings available.

For both forms of `make install` and for `make rebuild`, resolve the runtime env file
from the **effective Quadlet settings** after overrides and resets. Check each active
`EnvironmentFile=` path, including custom paths. Require the deployment user to own
and be able to read the file. Reject any group or other permission bits. Accept
`0600` and `0400`, and reject modes such as `0640` and `0644`. Fail registration if
the required file is missing or fails validation, even with `UNSAFE=1`.

Keep validation snapshots in the same shell across the reload. Afterward, use
`contract_quadlet_refresh`. It compares the last surviving assignment for known scalars and ordered
surviving values for multi-value and unfamiliar directives. A comment or shadowed scalar
change can leave effective settings equivalent. A changed effective setting aborts
registration and triggers rollback while retaining operator edits. Revalidate the
refreshed values before committing. Refresh preserves origin scope even when values
compare equal. Repeat both isolation checks after reload.

### Upgrade or roll back

When reviewing or upgrading an existing deployment repository or host, ask the
**deployment operator** for approval before applying any breaking consumer or host
migration, including moving an existing `production.env` to `.env`.

Use the current deployment account and inspect site settings before the first upgrade.
Merge active port mappings, env directives and boot policy into the adjacent operator
drop-ins before install replaces owned definitions. Keep a readable legacy `<app>.conf`
intact and reconcile overrides so each intended port is published once.

Run `make stop` and then install the desired release. Use `make config` to check the
retained site settings. Export the database (such as with `make db-export` where exposed) before running any
migrations through the application dispatcher. Then run `make start` and `make probe`
separately. To roll back, verify the older release supports the current schema and use
its exact `COMMIT` and `GENERATION`. For example, these commands prepare two build
generations for a new source revision, then register the first.

```sh
make repo-clone COMMIT=YOUR_FULL_SHA
make build
make build REBUILD=1
make stop
make install COMMIT=YOUR_FULL_SHA GENERATION=0
make start
make probe
```

## Operate the registered release

These commands run from `<app>-make`, including after `make repo-clean`. Add
`AS=<name>` to each instance command when operating a named deployment instance.
Only `daemon-reload` in this table is shared. New named instances start disabled at
boot until explicitly enabled.

| Command | Behavior |
| --- | --- |
| `make start`, `make stop`, `make restart`, `make status` | Invoke user systemd on the entry unit alone. Use the separate member inventory for unit-by-unit status. |
| `make daemon-reload` | Reload the deployment user's systemd manager. |
| `make enable`, `make disable` | Change boot policy idempotently while preserving runtime state. For a native target, manage the owned startup link at `default.target.wants/<instance>.target` and preserve operator-authored links. For a generated service, manage the `90-production-boot.conf` Quadlet `[Install]` drop-in marked `# Managed by the production Makefile boot policy` and reload. Preserve operator-authored files and report a conflict if a separate policy still enables the unit. On reload failure recover the previous managed policy and report the retry command. |
| `make reset-failed` | Reset failure state and start-rate counters for the entry unit and every other deployment member, including timers, timer-triggered services and release-check units. |
| `make logs` | Show the latest 100 user-journal entries across the entry unit and all other deployment members, and follow until interrupted. |
| `make probe` | Keep this strictly read-only. Require an owned registration and an active application unit for `<instance>` before probing so a running sibling cannot mask a stopped workload. Derive exactly one endpoint from this instance's effective Quadlet settings, port or proxy route and runtime configuration. Map wildcard binds `0.0.0.0` and `::` to `127.0.0.1` and `::1` respectively. Fail on missing, duplicate or ambiguous mappings. Bound the request and verify the application's expected response. |
| `make config` | Print installed definitions and applicable `.conf` drop-ins in deterministic merge order. Use `contract_quadlet_dropins <definition> <array>` (include dotfiles) and `contract_systemd_dropins <unit> <array>` (ignore dotfiles) for native units and generated services. Repeat shared files under each affected member with a `# <absolute-path>` heading per file. Read the definitions and drop-ins directly and leave referenced runtime env files unopened, even when missing. Redact an entire inline `Environment=` assignment containing a database credential such as `DB_PASSWORD`, a credential-bearing connection URL such as `DB_URL`, or a stack-specific runtime secret. Redact all continued lines of the assignment. |
| `make members` | Print a tab-separated inventory with `UNIT`, `ACTIVE`, `ENABLEMENT`, `PODMAN RESOURCE`, `REGISTERED IMAGE` and `OBSERVED IMAGE ID`. Include stopped members and use `-` for unavailable or inapplicable fields. Resolve Podman resource names using effective Quadlet settings and user-systemd specifier expansion when needed. Inspect full image IDs for existing containers, including stopped containers. Show the registered image separately from the observed image. |

### Application and data commands

Expose exactly one dispatcher for the stack, `make artisan CMD='...'`, `make vapor
CMD='...'` or `make app CMD='...'`. Export raw `CMD` as a target-specific environment
value with `private override export CMD := $(value CMD)`. Pass it to
`contract_parse_cmd` and invoke the stack executable with the resulting argument array.
The parser supports single and double quotes and backslash escapes, passes shell and
Make expansions, substitutions, metacharacters and globs literally, and rejects unclosed
quotes and trailing backslashes.

Hold only the instance lock and support offline use after `repo-clean`. Before
launch, verify the selected instance's registration ownership, check for an
unresolved registration journal, validate effective Quadlet settings and runtime
env file permissions, and match the local image ID to the registered image ID.
Refuse launch if any check fails or recovery is pending. Before first start, ensure `<instance>-network.service`
is running idempotently. Strip `PublishPort=` mappings. Run the command in a
temporary container named `<instance>-<role>-<pid>-<nonce>` using the
verified registered image and the registration's runtime configuration. Support
running and stopped registrations. Remove the temporary container on success,
failure or interruption. Pass a TTY only when both stdin and stdout are
terminals. Preserve the framework's production confirmation prompts for migrations
and check schema compatibility before migrating a live release. Operators can use the
same dispatcher for routes and other admin commands.

Expose optional `make db-export`, `make db-restore`, and `make db-clean` for locally
managed databases and **external databases** (including optional named databases), and
expose optional `make storage-export`, `make storage-restore`, and `make storage-clean`
only for locally managed `public` and `private` uploads. Keep those implementations in the
consumer. Read [DATA-OPERATIONS.md](DATA-OPERATIONS.md) whenever authoring, reviewing, or
operating `db-export`, `db-restore`, `db-clean`, `storage-export`, `storage-restore`, or
`storage-clean`.

### Help and development

Use `make help` as the default target. List public targets and their options under
**Release**, **Service**, **Application & Data**, **Options**, and **Development**, in
that order. Put `rebuild` under **Release** and list exposed data targets (`db-export`,
`db-restore`, `db-clean`, `storage-export`, `storage-restore`, `storage-clean`) under
**Application & Data**. Under **Options**, list `AS=<name>` once with its accepted
format, unnamed default and target scope. Document `UNSAFE=0|1` (including `db-export`
and `storage-export`) separately from `RESTART=0|1` (mutating targets only) with their
defaults and scopes, document `SQL` and `STORAGE_APP` (for export and restore) and
`[DATABASE]` (for `db-export`, `db-restore`, and `db-clean`) where exposed, and include
accepted values and defaults for `COMMIT`, `GENERATION`, `REBUILD`, and `CMD`. Remove
the retired `image-prune` target and `DRY_RUN` option. Use the help module to align and
wrap entries to stdout's terminal width even if stdin is redirected. Fall back to 80
columns and use a 60-column minimum.

## Vendor and verify the contract

Use the versioned Bash modules in `quadlet-makefiles/contract/`. Keep
application recipes, registration journaling, templates, readiness and data operations
in the consumer.

| Module | Integration |
| --- | --- |
| `instance.sh` | Resolve and validate instance names, reject AS on shared targets and unset AS. |
| `checkout.sh` | Validate lock paths, acquire locks and release by descriptor. Verify application checkout identity, publication and safe cleanup. |
| `generations.sh` | Prepare and verify images, record recipe provenance and select exact releases. |
| `systemd.sh` | Entry unit lifecycle actions, boot policy, logging, failure reset, native drop-in discovery, prefix isolation and member-scoped pending jobs. |
| `quadlet-settings.sh` | Enumerate drop-ins, resolve and validate values by scope and detect changes across reload. |
| `members.sh` | List verified deployment members and registered and observed images. |
| `help.sh` | Detect output width and format grouped help entries. |
| `cmd.sh` | Parse raw dispatcher input into an argument array. |
| `conformance.sh` | Exercise public Make targets side by side while the default remains active during the named lifecycle. |

From a canonical clone, set `revision` to an explicit full canonical Git commit SHA and
`consumer_checkout` to the deployment repository path.

```sh
bash scripts/sync-contract.sh "$revision" "$consumer_checkout"
bash scripts/sync-contract.sh --check "$revision" "$consumer_checkout"
```

Commit the resulting `scripts/production-contract/` files with `PIN` and `SHA256SUMS`. A
standalone consumer runs with its vendored copy. Wire `make test` to run `sha256sum
--check --strict SHA256SUMS` in the vendored directory first, then run public contract
conformance and all other disposable suites, including consumer unit tests. Propagate
test failures. The test target works offline and leaves real host state untouched.

Source the vendored `conformance.sh` in a Bash fixture and call `contract_conformance`
with the inputs described in that file. Use a fresh stopped deployment, a local Git
remote that can be temporarily taken offline, a published pin different from the branch
tip and an initially absent application checkout. Set `contract_fixture`,
`contract_checkout`, `contract_remote` and `contract_sha` for those paths and the pin.
Provide `contract_make` to invoke the real Make entry point. Set `contract_entry` and
list the remaining deployment members in order in `contract_members`. Pair
`contract_definitions` with `contract_image_names`, including the entry definition that
holds the image inventory. Use an empty name for definitions without an application
`Image=` directive. Use distinct image IDs for fixture rebuilds. Record host calls in an
initialized `contract_host_log` using Bash `%q` for each argument and make the journal
double return promptly.

Every fixture must also set `contract_as_entry`, `contract_as_members` and
`contract_as_definitions` for the named deployment instance, following the same
ordering and sharing the same parallel `contract_image_names` array. Optionally set
`contract_as_name` (default `staging`). Keep the default inputs intact. Supply these
read-only observations.

- `contract_boot_state` and `contract_runtime_state` each receive one argument,
  `""` for default or `"$contract_as_name"` for named. Print `enabled` or `disabled`
  for boot and stable managed unit state for runtime, equal after start and restart.
- `contract_stored_image_id REF` prints the local ID for a full reference and fails
  if absent.
- `contract_snapshot` prints stable paths, existence and contents or hashes for the
  application checkout, local image store, deployment state and installed files.
  Include both instances' boot and runtime state and one stable line per build
  generation record containing `<sha>/<generation>` and the record contents or hash.
  Exclude the host log and assertion artifacts.

Keep three levels of verification distinct.

1. Run every canonical `tests/*.sh` Bash suite for shared helpers, public Make
   conformance and vendoring integrity.
2. In consumer offline `make test`, supplement mandatory conformance with disposable
   checks for ownership headers and default compatibility, journal recovery and
   rollback isolation, interrupted image publication, effective settings drift,
   both drop-in layers, exact seeding and legacy files, runtime env file permissions,
   symlink and stray directory prevention, config redaction, uninstall reporting
   and data retention, stopped-instance probe failure and dispatcher isolation.
   Keep data operations and tests consumer-owned. Follow
   [DATA-OPERATIONS.md](DATA-OPERATIONS.md) for both fixture and host checks.
3. When in scope, report real-host acceptance separately. On a disposable rootless
   Podman and user-systemd host run both instances under one deployment user with
   distinct ports. Verify network DNS isolation with identical role aliases,
   independent boot and lifecycle, group restart, timers, observed images,
   `members`, `config`, `logs`, dispatcher and readiness on both. Stop one and
   confirm its probe fails while the other runs. Round-trip named database and
   storage operations where exposed and verify the default remains unaffected.

### Adopt `AS=<name>` in an existing consumer

1. Obtain deployment operator approval before any breaking migration. The default
   `<app>` needs no host migration. Keep existing paths, drop-ins and boot identifiers.
2. Update Make goals, CLI guards, raw exports, build folding and help.
3. Update consumer helpers and scripts for instance selection, lock order, concrete
   units, ownership, registration recovery, isolation, operations and data safeguards.
4. Sync and check the contract, commit the new pin and checksums with the fixture
   changes above, run `make test` and report any in-scope host acceptance separately.
