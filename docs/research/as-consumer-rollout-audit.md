# Research: `kai-book-make` `1c434b7` Adoption Patterns and Seven-Consumer `AS=<name>` Rollout Audit

Research supporting Wayfinder map [mekarbersama/quadlet-makefiles-skills#51](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/51) (resolving [mekarbersama/quadlet-makefiles-skills#52](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/52)).

---

## Primary Sources Inspected

| Repository | Local Path | Inspected Revision | Upstream `origin/main` | Vendored Contract `PIN` |
| --- | --- | --- | --- | --- |
| `mekarbersama/quadlet-makefiles-skills` | worktree at `1c434b7` | `91c533ec..1c434b7c` (`1c434b7c76ab4cda536b6dfaab35907e64c3f4f7`) | `1c434b7c` | Canonical |
| `ptkaw/kai-book-make` (reference baseline) | `/home/dev/Developer/ptkaw/kai-book-make` | `2b9ca7c` (`main`), `origin/research/quadlet-contract-1c434b7-and-siblings` | `2b9ca7c` | `1c434b7c76ab4cda536b6dfaab35907e64c3f4f7` |
| `ptkaw/flight-book-make` | `/home/dev/Developer/ptkaw/flight-book-make` | `a53e182` (`main`) | `a53e182` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptkaw/hotel-book-make` | `/home/dev/Developer/ptkaw/hotel-book-make` | `e2d0fab` (`main`) | `e2d0fab` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptkaw/tbo-client-make` | `/home/dev/Developer/ptkaw/tbo-client-make` | `e942360` (`main`) | `e942360` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptkaw/kanomas-bank-data-system-make` | `/home/dev/Developer/ptkaw/kanomas-bank-data-system-make` | `829fd82` (`main`) | `829fd82` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptkaw/kunet-make` | `/home/dev/Developer/ptkaw/kunet-make` | `148e509` (`main`) | `148e509` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptkwj/kanayafriends-make` | `/home/dev/Developer/ptkwj/kanayafriends-make` | `e105aa7` (`main`, **ahead 13**) | `ef20f45` | `91c533ec2e27005f94965d91cdc8833a6d415719` |
| `ptnia/azkiatours-make` | `/home/dev/Developer/ptnia/azkiatours-make` | `c4dbdcf` (`main`, **ahead 1**) | `5916126` | `91c533ec2e27005f94965d91cdc8833a6d415719` |

All seven outdated consumer repositories were inspected strictly read-only.

---

## Executive Summary & Canonical `1c434b7` Assessment

1. **No blocking runtime bug was found in canonical `quadlet-makefiles-skills` `1c434b7`**, so the seven-repo rollout can target `1c434b7c76ab4cda536b6dfaab35907e64c3f4f7` directly unless `#53` opts to land ergonomic additions first.
2. **One breaking internal format change + ergonomic gap in `1c434b7` affects all seven outdated consumers**:
   - `_contract_quadlet_settings[$def]` changed from 2 tab-delimited columns (`[Section]Key<TAB>Value`) at `91c533e` to **4 columns** (`[Section]Key<TAB>scope<TAB>encoded_path<TAB>Value`) at `1c434b7` (`quadlet-makefiles/contract/quadlet-settings.sh`, L145–L184), and `_contract_quadlet_effective` now requires the `compare` argument to strip `scope<TAB>path<TAB>` (L237–L255).
   - **All seven outdated repos** currently read `_contract_quadlet_settings` directly (stripping only 1 tab) and/or call `_contract_quadlet_effective` without `compare` — blind vendoring of `1c434b7` will silently corrupt parsed `Environment`/`EnvironmentFile` values and settings digests.
   - `kai-book-make` resolved this cleanly via a 28-line `deployment/quadlet-adapter.sh` (`ptkaw/kai-book-make#20`, commit `c1e0a59`). Decision `#53` should choose between standardizing that consumer-side narrow adapter on `1c434b7` vs. adding public `contract_quadlet_effective` / `contract_quadlet_raw_values` functions upstream.
3. **`.pod` Quadlets work cleanly in `1c434b7`'s `quadlet-settings.sh`, but carry a consumer pitfall**:
   - **Four** of the seven outdated repos use `.pod` Quadlets (`kanomas-bank-data-system-make`, `kunet-make`, `kanayafriends-make`, `azkiatours-make`), whereas `kai-book-make` has no `.pod`.
   - `_contract_quadlet_dropins` (L34–L132), `_contract_quadlet_effective` (L245: `[Pod](PodName|ExitPolicy|UserNS)` scalar, `[Pod]PublishPort`/`Network` multi-value), and `contract_quadlet_reject_broader_values` (L301–L322) support `.pod` natively.
   - **Consumer trap**: `PublishPort=` lives under `[Pod]` on `.pod` units (`*-web.pod.d/20-publish-port.conf`), NOT `[Container]`. Copying `kai-book-make`'s `validate_isolation()` without adding `contract_quadlet_reject_broader_values "$pod_file" Pod PublishPort` will silently allow broader `<app>-.pod.d/` or `pod.d/` port inheritance.
4. **Universal `contract_instance_resolve` length-check nuance**:
   - `instance.sh` (L24, L42–L49) puts built-ins `(network volume pod image build artifact release-check)` in `forbidden`, but loops `${#stem} <= 55` only over `'' "$@"` — it does **not** automatically check `release-check` unless the consumer passes it (or another suffix is at least as long).
   - `kanomas-bank-data-system` has a **24-byte** app stem (`kanomas-bank-data-system-release-check` = 38 bytes). Passing `release-check` explicitly constrains `<name>` to **16 bytes** (`staging` = 7 bytes fits at 46/55 bytes); omitting it would permit names whose `release-check` stem exceeds 55 bytes.
5. **Pre-existing Git & issue housekeeping items identified**:
   - `ptkwj/kanayafriends-make` `main` (`e105aa7`) is **13 commits ahead** of `origin/main` (`ef20f45`), containing the merged `db-export`/`storage-export` work (`#21` still open; `#30` real-host acceptance open).
   - `ptnia/azkiatours-make` `main` (`c4dbdcf`) is **1 commit ahead** of `origin/main` (`5916126`, mobile well-known paths + `qpdf` for `#20`; `#20`–`#23` open).
   - `ptkaw/kunet-make` has stale open Wayfinder export issues `#13`–`#15` even though `main` (`dd44fd1`, `2fad078`, `148e509`) already implements and ships `db-export` and `storage-export`.

---

## 1. Canonical Contract Delta (`91c533e..1c434b7`)

Between `91c533e` and `1c434b7` (`git diff --stat 91c533e..1c434b7`: 19 files changed, `+1664/-183`), `mekarbersama/quadlet-makefiles-skills` added ADR-0007 (`docs/adr/0007-support-multiple-deployment-instances.md`), `quadlet-makefiles/DATA-OPERATIONS.md`, `contract/instance.sh`, and major extensions to `checkout.sh`, `quadlet-settings.sh`, `systemd.sh`, `conformance.sh`, `SKILL.md`, and `GLOSSARY.md`.

### 1.1 Vendored Contract Manifest (`quadlet-makefiles/contract/files`)

Now **9 modules** (was 8 at `91c533e`):

| Module | Status vs `91c533e` | Key Public API / Contract Requirements |
| --- | --- | --- |
| `instance.sh` | **NEW** | `contract_instance_resolve <app> [suffix ...]` (L3–L54) and `contract_instance_reject <target>` (L56–L63). Both unconditionally `unset AS` immediately even on failure. Enforces `LC_ALL=C`, lowercase `^[a-z0-9]+(-[a-z0-9]+)*$`, rejects empty `AS=`, `AS=default`, built-in suffixes `(network volume pod image build artifact release-check)`, consumer suffixes, derived split prefixes (`api-v2-worker` + `worker` reserves `api-v2`), and `<= 55` bytes per stem across `'' "$@"`. |
| `checkout.sh` | **MODIFIED** | `contract_lock <path> [fd_var]` (L3–L18) rejects symlinked parent or non-regular/symlinked lock path and optionally writes the allocated FD to `fd_var`. Added `contract_unlock <fd>` (L20–L24, accepts FD `>= 3`) for releasing the shared repository lock immediately after image preparation. |
| `quadlet-settings.sh` | **MODIFIED** | `_contract_quadlet_read_files` (L145–L184) emits 4 columns (`[Section]Key\tscope\tencoded_path\tvalue`) with `scope` in `{definition, exact, broader}`. `contract_quadlet_values <def> <sec> <key> <arr> [base\|exact\|broader]` (L206–L234) adds optional scope filter. `_contract_quadlet_effective [compare]` (L237–L255) strips scope/path only when `compare` is passed; added `[Service]KillMode` (commit `1c434b7`), `[Pod](PodName\|ExitPolicy\|UserNS)`, `[Network](NetworkName\|Driver)`, `[Volume]VolumeName`, and `[*]ServiceName`. `contract_quadlet_refresh` (L259–L276) uses `_contract_quadlet_effective compare` while preserving updated `scope`/`path`. Added `contract_quadlet_reject_broader_values <def> <sec> [<key>...]` (L301–L322; omits keys to reject all surviving broader directives in `<sec>`, matching keys literally). |
| `systemd.sh` | **MODIFIED** | Added `contract_systemd_dropins <unit> <arr>` (L181–L236, ignores dotfiles, respects `/dev/null` masks, honors `CONTRACT_SYSTEMD_SYSTEM_ROOT` and `CONTRACT_SYSTEMD_USER_CONFIG_DIR` for offline tests; otherwise calls `systemd-analyze --user unit-paths`). Added `contract_systemd_reject_prefix_values <unit> <sec> [<key>...]` (L238–L278, matches truncated dash-prefix drop-ins `-\.([^./]+)\.d\/[^/]+$`, literal keys, honors empty reset `Key=`, omit keys to reject all `[Install]`). Added `contract_systemd_check_pending_jobs <unit>...` (L280–L294, member-scoped job matching). |
| `conformance.sh` | **MODIFIED** | Mandatory side-by-side named instance lifecycle (`_contract_check_named`, L181–L238) executed **while default instance stays active** (L103–L106). Requires new fixture vars `contract_as_entry`, `contract_as_members`, `contract_as_definitions` (parallel to `contract_image_names`), optional `contract_as_name` (default `staging`), and 1-arg `contract_boot_state <""\|name>` and `contract_runtime_state <""\|name>`. Tests `_contract_check_as_options` (L253–L276): dry-run with `AS=`, `AS=as` env isolation on `help` and `members`, invalid/reserved/long `AS=` values, every member suffix & `foo-<suffix>`, `AS=` rejection on `repo-clone`, `repo-clean`, `build`, `daemon-reload`, `help`, `test`, bare `make AS=<name>`, and multi-goal `repo-clean install AS=<name>`. Also checks `make help` lists `AS` under `Options` (L88). |
| `generations.sh`, `members.sh`, `help.sh`, `cmd.sh` | Unchanged | Same APIs as `91c533e`. Note `members.sh` L59–L67 already supports `.container`, `.pod`, `.network`, and `.volume`. |

### 1.2 Contract Behavioral Deltas in `SKILL.md`, `DATA-OPERATIONS.md`, and `ADR-0007`

- **Make-layer `AS=` guards (`SKILL.md` L81–L96)**: Global `unexport AS`; inside `ifeq ($(origin AS),command line)` reject empty `$(value AS)`, empty `MAKECMDGOALS`, and any shared goal (`repo-clone`, `repo-clean`, standalone `build`, `daemon-reload`, `help`, `test`); fold `build: install` **only** when `install` is in `MAKECMDGOALS`; export `private override export AS := $(value AS)` on instance targets (and folded `build`). Ignore built-in `AS = as` and shell env `AS`.
- **Flat sibling XDG layout & lock ordering (`SKILL.md` L65–L120; `ADR-0007`)**:
  - `<config>/<instance>/.env`, `<data>/<instance>/`, `<state>/<app>/` (shared generation records + shared repository lock), `<state>/<instance>/` (journal + runtime state + instance lock).
  - Lock order: always **instance lock first**, then **shared repository lock** when both are needed; release shared repository lock immediately after image preparation via `contract_unlock`. Never create `<state>/<instance>` for read-only commands or unregistered named instances.
- **Concrete `<instance>`-prefixed units & `# Instance=<instance>` header (`SKILL.md` L184–L192)**:
  - Render concrete `<instance>`-prefixed definitions (no `@` templates) and update all internal references (`PartOf=`, `Requires=`, `After=`, `StopPropagatedFrom=`, `Pod=`, `Network=`, `Volume=`, `ExecStart=`/`ExecStartPre=`).
  - Write `# Instance=<instance>` alongside the ownership marker; accept missing header **only** on default `<app>` and add `# Instance=<app>` on refresh; reject mismatches everywhere.
- **Drop-in seeding & legacy compatibility (`SKILL.md` L224–L235)**:
  - Legacy `production.env` and `<app>.conf` compatibility applies **only** to default `<app>`.
  - Named instances seed missing `20-*.conf` defaults in exact `<unit>.d/` only, checking `contract_quadlet_values ... exact` before seeding `20-environment.conf` or `20-publish-port.conf`.
  - Reject `ServiceName=`; allow `ContainerName=`, `NetworkName=`, `VolumeName=`, `PodName=` only when absent or equal to the expected instance-scoped name.
- **Two-layer named-instance isolation (`SKILL.md` L294–L308)**:
  - Quadlet layer: `contract_quadlet_reject_broader_values` for `EnvironmentFile`, `PublishPort` (in `[Container]` and `[Pod]` where applicable), and all `[Install]` directives — repeated after `daemon-reload` + `contract_quadlet_refresh`.
  - Native systemd layer: `contract_systemd_reject_prefix_values` on every managed unit (native + generated services) for `[Service] EnvironmentFile ExecStart ExecStartPre` and all `[Install]` directives — repeated after reload.
- **Operations (`SKILL.md` L329–L373)**:
  - `make probe`: strictly read-only; **must require an owned registration and an active application unit for `<instance>`** before probing so a running sibling cannot mask a stopped workload.
  - `make config`: use `contract_quadlet_dropins` (includes dotfiles) and `contract_systemd_dropins` (ignores dotfiles) on every member; repeat shared drop-ins under each affected member with `# <absolute-path>` headings; never open `EnvironmentFile=` targets; redact inline `Environment=` credentials including continued lines.
  - `make uninstall`: 3-group report (**Removed**, **Retained instance resources**, **Retained shared resources**).
  - Dispatchers (`vapor`/`artisan`/`app`/`kanomas-bank`): instance lock only, temporary container `--name <instance>-<role>-<pid>-<nonce>`, ensure `<instance>-network.service` before first start where a managed network exists, cleanup on EXIT/signal.
- **Data operations (`DATA-OPERATIONS.md`)**:
  - Instance-scoped `AS=<name>` on all exposed targets (`db-export`, `db-restore`, `db-clean`, `storage-export`, `storage-restore`, `storage-clean`), holding only `<state>/<instance>/deploy.lock` without creating `<state>/<instance>` if unregistered.
  - Confirmation tokens: **`<instance>/<schema>`** for `db-clean` (L275) and **`<instance>`** for `storage-clean` (L128) for both default and named instances, even under `UNSAFE=1`.
  - Export destination overlap check covers all **5 managed path groups** (L71–L79), including `<state>/<app>` AND `<state>/<instance>`, `<config>/<app>` AND `<config>/<instance>`, unit dirs, and `<data>/<instance>` + writable bind mounts; stdout prints **only the exported destination path** (L86).
  - Include `AS=<name>` in follow-up/retry messages (`make restart AS=<name>`, `systemctl --user stop <instance>-<db>.service`, etc.).

---

## 2. Reference Consumer `ptkaw/kai-book-make` Adoption Patterns (`1c434b7`)

Inspected `ptkaw/kai-book-make` at `2b9ca7c`, its research branch `origin/research/quadlet-contract-1c434b7-and-siblings:docs/research/quadlet-contract-1c434b7-and-siblings.md`, and review-driven hardening issues `#18`–`#23`.

### 2.1 Reusable Patterns to Adopt Across Consumer Rollouts

| Area | Pattern in `kai-book-make` | Primary Source |
| --- | --- | --- |
| **Makefile `AS=` guard & `build` folding** | `unexport AS CMD`; fold `build: install` **only** when `install` is in `MAKECMDGOALS` (putting `build` in `shared` otherwise so `make build rebuild AS=staging` is rejected at parse time while non-`AS` `make repo-clone build` still works); inside `ifeq ($(origin AS),command line)` reject empty `AS`, empty `MAKECMDGOALS`, and any shared/help/test goal; `$(instance) build: private override export AS := $(value AS)`. | `Makefile` L3–L29; issue `#19` (`2fd7370`) |
| **Narrow Quadlet internal adapter** | Confine every reference to private `_contract_quadlet_settings`, `_contract_quadlet_effective`, and 4-column record parsing (`${_qa_line#*$'\t'*$'\t'*$'\t'}`) into a single 28-line `deployment/quadlet-adapter.sh` (`quadlet_effective_settings` calling `_contract_quadlet_effective compare`, and `quadlet_raw_values`) with dedicated unit tests (`tests/quadlet-adapter.sh`). | `deployment/quadlet-adapter.sh` L1–L28; issue `#20` (`c1e0a59`) |
| **Cohesive module decomposition** | Separate `production.sh` (thin entrypoint/dispatcher), `registration.sh`, `journal.sh`, `runtime.sh`, `settings-inventory.sh`, `releases.sh`, `config.sh`, `probe.sh`, `lifecycle.sh`, `vapor.sh`, `quadlet-adapter.sh`, `quadlet-words.sh`, `help.sh`. | `deployment/production.sh` L1–L82; issue `#21` (`7c9aecd`) |
| **Journal encapsulation** | Keep all staging directory variables and `.original`/`.previous`/`.removed`/`.rendered`/`.next`/`.publish` file suffixes private inside `deployment/journal.sh`, exposing `stage_registration_entry`, `publish_definition`, `replace_registration_entry`, `remove_registration_entry`, `remove_managed_boot_link`, `pin_dropin_directory`, `publish_seeded_dropin`. | `deployment/journal.sh` L1–L340; issue `#22` (`4669e59`) |
| **Absent-entry `make stop` journal recovery** | When a pending journal exists during `make stop`, reject a foreign entry file if present, stop the entry unit **only if loaded or active** (`stop_entry_if_loaded`), and always run `recover_pending_registration` so a failed first-time `install` (where rollback already removed the entry file) recovers cleanly. | `deployment/lifecycle.sh` L3–L40; issue `#18` (`b420663`) |
| **Instance-aware `verify-release` hook** | Pass `verify-release <instance> <config_home> <state>` in `ExecStart=` / `ExecStartPre=` (with `systemd_word` quoting), reconstruct `AS`, `XDG_CONFIG_HOME`, `XDG_STATE_HOME`, `shared_state`, call `setup_instance`, and assert `[[ $contract_instance == "$2" ]]` before lock-free `verify_release`. | `deployment/production.sh` L66–L73; `deployment/registration.sh` L53 |
| **Shared `# Image=` parser & commit validator** | Single `validate_commit_option` across checkout & release selection; single `parse_registered_image` using nameref outputs for both `verify_inventory` and `show_members`. | `deployment/releases.sh` L75–L96; issue `#23` (`580291a`) |
| **Config redaction + dual-layer drop-ins** | `show_config` uses `contract_quadlet_dropins` (for Quadlets) AND `contract_systemd_dropins` (for all units); `print_config_file` inspects both space-joined and raw-joined continuations, catches embedded `Environment=` lines as `unterminated_or_ambiguous`, and fails closed. | `deployment/config.sh` L3–L91 |
| **Offline test harness & `AS=` isolation suite** | `tests/fixture.sh` unsets `AS` and exports `CONTRACT_SYSTEMD_SYSTEM_ROOT=$fixture/system` alongside `CONTRACT_QUADLET_SYSTEM_ROOT`; provides `deployment_member_topology <instance> units_ref defs_ref` shared by `tests/contract.sh` and other suites; dedicated `tests/isolation.sh` tests broader Quadlet drop-ins, prefix native drop-ins, sibling exact-drop-in non-leakage, and mid-reload drop-in injection on both layers. | `tests/fixture.sh` L4, L18, L62–L89; `tests/contract.sh` L1–L55; `tests/isolation.sh` L1–L35 |

### 2.2 Caveats When Borrowing from `kai-book-make`

1. **No `.pod` unit**: `kai-book-make/deployment/runtime.sh` L107–L118 only runs `contract_quadlet_reject_broader_values "$file" Container EnvironmentFile PublishPort` and `Install`. Consumers with `.pod` units **must** additionally check `Pod PublishPort` on `.pod` files.
2. **No legacy host compatibility**: As a greenfield repo, `kai-book-make` has no legacy `<app>.conf`, `production.env`, legacy generation records, or legacy container/network/volume names. All seven outdated repos must preserve default-instance legacy compatibility per ADR-0005 and `SKILL.md` L224–L235.
3. **Lock filename convention**: `kai-book-make` uses `<state>/<instance>/instance.lock` + `<state>/kai-book/repository.lock`. Existing consumers with data operations (`DATA-OPERATIONS.md` L100) and existing default hosts use `<state>/<instance>/deploy.lock` (or `deployment.lock` in `azkiatours-make`) — `#53` should lock the convention (`deploy.lock` vs `instance.lock` for instance lock; `repository.lock` in `<state>/<app>/` for shared repo lock).
4. **Minor quirk in `kai-book-make` `build` (`production.sh` L75–L81)**: `if [[ -v COMMIT && ! -v GENERATION ]]; then clone_or_select; fi` allows `make build COMMIT=<sha>` to touch Git online. Existing consumers should keep standalone `make build` strictly offline per `SKILL.md` L130 (rejecting or ignoring online fetch).

---

## 3. Cross-Repository Summary Matrix (All Seven Outdated Consumers)

### 3.1 Git State, Topology, Stem Lengths, and Reserved Suffixes

| Repo | HEAD (`origin/main`) | Open Issues | Topology & Unit Count | App Stem (Bytes) | Longest Managed Suffix (Bytes) | Max `AS=<name>` Len (55B Ceiling) | Consumer Suffixes to Pass to `contract_instance_resolve` | Dispatcher | Data Targets Exposed |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| `ptkaw/flight-book-make` | `a53e182` (in sync) | None | Single `.container` (1 unit) | `flight-book` (11) | none (`0`) | 43 (`55 - 11 - 1`) | _(none — built-ins suffice)_ | `vapor` | None |
| `ptkaw/hotel-book-make` | `e2d0fab` (in sync) | None | Single `.container` (1 unit) | `hotel-book` (10) | none (`0`) | 44 (`55 - 10 - 1`) | _(none — built-ins suffice)_ | `vapor` | None |
| `ptkaw/tbo-client-make` | `e942360` (in sync) | None | Single `.container` (1 unit) | `tbo-client` (10) | none (`0`) | 44 (`55 - 10 - 1`) | _(none — built-ins suffice)_ | `app` (HTTP admin API) | None |
| `ptkaw/kanomas-bank-data-system-make` | `829fd82` (in sync) | None | `.target` + `release-check.service` + `web.pod` + `api.container` + `web.container` (5 units) | `kanomas-bank-data-system` (**24**) | `release-check` (13); Quadlet `web-pod` (7) / `web` (3) | **16** (with `release-check`); 22 (with `web-pod` only) | `release-check web web-pod api` | `kanomas-bank` | None |
| `ptkaw/kunet-make` | `148e509` (in sync) | `#12`, `#13`–`#15` (stale export map) | `.target` + `release-check.service` + `web.pod` + `php`/`caddy`/`ssr`/`worker`/`schedule` `.container` + `schedule.timer` (9 units) | `kunet` (5) | `release-check` (13); Quadlet `schedule` (8) | 35 (with `release-check`) | `release-check web web-pod php caddy ssr worker schedule` (+ `nginx`? see §4.5) | `artisan` | `db-export/restore/clean` (`DATABASE=`), `storage-export/restore/clean` |
| `ptkwj/kanayafriends-make` | `e105aa7` (**ahead 13** vs `ef20f45`) | `#21`, `#30` | `.target` + `release-check.service` + `web.pod` + `php`/`caddy`/`worker`/`schedule` `.container` + `schedule.timer` (8 units) | `kanayafriends` (13) | `release-check` (13); Quadlet `schedule` (8) | 27 (with `release-check`) | `release-check web web-pod php caddy worker schedule` | `artisan` | `db-export/restore/clean` (`DATABASE=`), `storage-export/restore/clean` |
| `ptnia/azkiatours-make` | `c4dbdcf` (**ahead 1** vs `5916126`) | `#20`, `#21`–`#23` | `.target` + `release-check.service` + `app.network` + `mysql-data.volume` + `mysql.container` (+ managed `.service.d/90-azkiatours-cid-cleanup.conf`) + `web.pod` + `php`/`caddy`/`ssr`/`worker`/`schedule` `.container` + `schedule.timer` (12 units + 1 managed drop-in) | `azkiatours` (10) | `mysql-data-volume` (17) / `release-check` (13) / `mysql-data` (10) | 26 (with `mysql-data-volume`) / 30 (with `release-check`) | `release-check app app-network mysql-data mysql-data-volume mysql web web-pod php caddy ssr worker schedule` | `artisan` | `db-restore/clean`, `storage-restore/clean` (no exports in scope) |

> **Suffix-splitting check (`instance.sh` L24–L33)**:
> - Built-in `forbidden` already covers `network`, `volume`, `pod`, `image`, `build`, `artifact`, `release-check`.
> - Passing `web` alongside `web-pod` is **essential** on all four `.pod` repos so `AS=web` cannot shadow `<app>-web.pod`.
> - In `azkiatours-make`, passing `app` alongside `app-network`, `mysql-data` alongside `mysql-data-volume`, and `mysql` prevents `AS=app`, `AS=mysql-data`, and `AS=mysql` collisions. Note `mysql-data` does not end in `-mysql`, so split-prefix derivation adds no false positives (`data` is not a member suffix).
> - In `conformance.sh` (L264–L270), `_contract_check_as_options` tests `AS=<suffix>` and `AS=foo-<suffix>` for every `member` in `contract_members`, which includes `web-pod`, `app-network`, `mysql-data-volume`, `release-check`, `php`, etc. All are rejected when the suffixes above are passed.

### 3.2 Cross-Repo Audit of Contract Gaps vs `1c434b7`

Every one of the seven outdated repos currently fails `1c434b7` on all of the following baseline items (repo-specific deltas follow in §4):

1. **Vendored contract at `91c533e`**: Missing `instance.sh` and `1c434b7` updates to `checkout.sh`, `quadlet-settings.sh`, `systemd.sh`, `conformance.sh`.
2. **Private contract internal coupling (4-column breaking change)**: All seven repos directly access `_contract_quadlet_settings`, `_contract_quadlet_effective` (without `compare`), `_contract_quadlet_dropins`, `_contract_quadlet_read_files`, `_contract_member_resolve_name`, and/or `_contract_verify_generation`.
3. **Makefile `AS=` guard & `build` folding**: None has `unexport AS`, parse-time `$(origin AS)` validation, or `install`-only `build` folding (all seven fold `build` on `$(filter install rebuild,$(MAKECMDGOALS))`, which fails to reject `make build rebuild AS=staging`).
4. **Lock split & location**: None uses `contract_lock <path> <fd_var>` + `contract_unlock` for early shared-lock release, and all seven currently place the source/checkout lock either in `$root/.<app>-source.lock` or `$HOME/.local/state/tbo-client-make.lock` instead of `<state>/<app>/`.
5. **Unit rendering & `# Instance=<instance>` header**: None writes `# Instance=<instance>`, renders `<instance>`-prefixed units/cross-references, or restricts legacy compatibility (`<app>.conf`, `production.env`, etc.) to default `<app>` only.
6. **Two-layer named-instance isolation**: None calls `contract_quadlet_reject_broader_values` or `contract_systemd_reject_prefix_values` (pre- and post-reload), nor member-scoped `contract_systemd_check_pending_jobs`.
7. **`make config` full drop-in discovery**: None uses `contract_quadlet_dropins` + `contract_systemd_dropins` in `show_config` (all seven currently scan only exact `$base.d/*.conf`, missing broader Quadlet drop-ins and native systemd drop-ins).
8. **`make probe` active-unit gate**: None checks `systemctl --user is-active` on the selected instance's serving unit before probing (required by `SKILL.md` L342–L345 so a running sibling cannot mask a stopped workload).
9. **`make uninstall` 3-group report**: None formats the exact 3 groups (**Removed**, **Retained instance resources**, **Retained shared resources**).
10. **Offline test harness**: None sets `CONTRACT_SYSTEMD_SYSTEM_ROOT` in `tests/fixture.sh`, none sets `contract_as_entry`/`contract_as_members`/`contract_as_definitions` or 1-arg `contract_boot_state`/`contract_runtime_state` in `tests/contract.sh` (`tests/conformance.sh`), and none has side-by-side named-instance isolation tests.

---

## 4. Detailed Per-Repository Audit

### 4.1 `ptkaw/flight-book-make` (Single-Container Vapor — Downstream `#54`)

- **Git & Tracker**: `HEAD` = `origin/main` = `a53e182`, `PIN` = `91c533e`, no open issues/PRs. Note untracked/committed `.superpowers/sdd/` directory exists.
- **Units & Naming**: Single Quadlet `deployment/flight-book.container.in` -> `flight-book.container` (`flight-book.service`), 4 default drop-ins in `deployment/flight-book.container.d/` (`20-environment.conf`, `20-logging.conf`, `20-publish-port.conf` -> `127.0.0.1:8080:8080`, `20-restart-policy.conf`). App stem `flight-book` (11 bytes, max `<name>` = 43 bytes). No explicit `ContainerName=` (defaults to `systemd-<instance>`).
- **Makefile (`Makefile` L1–L59)**:
  - Targets: `help`, `repo-clone`, `repo-clean`, `build`, `install`, `rebuild`, `uninstall`, `start`, `stop`, `restart`, `status`, `enable`, `disable`, `daemon-reload`, `reset-failed`, `logs`, `probe`, `config`, `members`, `vapor`, `test`.
  - Exports `BASE_URL`, `UNSAFE ?= 0`, `RESTART ?= 0` globally; `vapor` uses `private override export CMD := $(value CMD)`.
  - `repo-clone`, `repo-clean`, `build`, `install`, `rebuild`, `start`, `stop`, `uninstall`, `restart`, `daemon-reload`, `enable`, `disable`, `reset-failed` all route through `scripts/checkout.sh $@`, which unconditionally acquires **both** `$state/deploy.lock` and `$root/.flight-book-source.lock` (L140–L143) before invoking `deployment/production.sh`!
- **Helpers & Internals**:
  - Ownership marker: `# Managed by FlightBook Makefile.production` (`deployment/production.sh:23`).
  - Legacy compatibility: `deployment/registration.sh:5` (`legacy_dropin=$dropin_dir/flight-book.conf`), `legacy` bare-SHA adoption (`tests/contract.sh:1–35`, `runtime.sh:91`). Must stay restricted to default `flight-book` only.
  - Pre-start verification: `[Service] ExecStartPre=:/usr/bin/env <production.sh> verify-release <unit> <state>` (`runtime.sh:18`, `production.sh:15-19`). Must pass `<instance>` (or derive from `<unit>`) and reconstruct `shared_state=$XDG_STATE_HOME/flight-book` separately from `$state=$XDG_STATE_HOME/$instance`.
  - Private contract accesses (`8` sites): `runtime.sh:101` (`_contract_quadlet_effective` without `compare`), `runtime.sh:367` (`_contract_quadlet_settings` 2-col parse), `runtime.sh:470` (`_contract_quadlet_search_dirs`), `registration.sh:194-195,217,256` (`_contract_quadlet_dropins`/`_contract_quadlet_read_files`/`_contract_quadlet_settings`), `production.sh:75` (`_contract_member_resolve_name`).
  - `make config` (`operations.sh:63-75`): reads only `$unit` and `$unit.d/*.conf`; redacts `FLIGHT_BOOK_API_KEY`, `(DATABASE|DB|MYSQL|MARIADB|PKFARE|JETWIZE|AMADEUS)_*` (except `DATABASE_TYPE`), and credential URLs.
  - `make probe` (`operations.sh:79-115`): probes `GET /ready` expecting HTTP `204`; does **not** check `systemctl --user is-active` or require owned registration when `BASE_URL` is set (`SKILL.md` L342 requires owned registration + active unit even before probing).
  - `make vapor` (`vapor.sh:1-24`): locks `$state/deploy.lock`, runs `podman run --rm` **without** `--name <instance>-vapor-<pid>-<nonce>` or EXIT/signal cleanup trap.
  - `make uninstall` (`registration.sh:350`): prints `Removed <unit>` + `Preserved paths` (needs 3-group format).
- **Tests & Docs**:
  - 12 Bash test files (`tests/contract.sh`, `checkout.sh`, `build.sh`, `install.sh`, `entrypoint.sh`, `registration.sh`, `runtime.sh`, `operations.sh`, `lifecycle.sh`, `releases.sh`, `vapor.sh`) + `tests/fixture.sh` + `tests/host.sh`.
  - **Missing `GLOSSARY.md`** (only `flight-book-make` among all seven lacks `GLOSSARY.md`!). `README.md` has no `AS=<name>` guidance.
- **Concrete Hazards for `#54`**:
  - Splitting `scripts/checkout.sh`'s double-lock (`deploy.lock` + `.flight-book-source.lock`) so `repo-clone`/`repo-clean`/`build` take only `<state>/flight-book/repository.lock`, `daemon-reload` takes no instance lock, service mutations take only `<state>/<instance>/deploy.lock`, and online `install`/`rebuild` take instance lock -> shared repo lock -> `contract_unlock`.
  - `tests/host.sh` fake `systemctl` currently tracks single-instance `$fixture/active` and `$fixture/loaded-boot` files — must become per-unit (`$fixture/active/$unit`, `$fixture/boot/$unit`) for side-by-side `conformance.sh`.

### 4.2 `ptkaw/hotel-book-make` (Single-Container Vapor — Downstream `#54`)

- **Git & Tracker**: `HEAD` = `origin/main` = `e2d0fab`, `PIN` = `91c533e`, no open issues/PRs.
- **Relationship to `flight-book-make`**: Nearly identical single-container Vapor architecture (diff confirms shared lineage), with 4 notable repo-specific differences:
  1. `Makefile` uses `SHELL_ROOT` shell-quoting (L2–L4) and target-specific `probe: private override export BASE_URL := $(value BASE_URL)` (L31–L33), and `scripts/checkout.sh` does not call `contract_clear_git_overrides` at top level (calls inside functions or should match `flight-book-make`).
  2. Default port `127.0.0.1:8084:8080`, `make probe` checks `GET /health` expecting HTTP `200` (with RFC authority validator `valid_probe_authority`, `operations.sh:141-179`).
  3. Richer `make config` redaction (`operations.sh:18-24`): redacts `TBO_*`, `MG_*`, `DOTW_*` (including URLs), `HOTEL_BOOK_API_KEY`, DB credentials, and continued lines.
  4. `registration.sh:49-58,232-239` has stronger TOCTOU `legacy_snapshot()` protection on `hotel-book.conf`; `GLOSSARY.md` exists (`External database`, `Supplier`, `Catalogue sync`) and `docs/adr/0001-explicit-production-exec.md` exists.
- **Units & Naming**: `hotel-book.container` (`hotel-book.service`), stem `hotel-book` (10 bytes, max `<name>` = 44 bytes), ownership marker `# Managed by Hotel Book Makefile.production`.
- **Private contract accesses (`6` sites)**: `runtime.sh:97,364,464`, `registration.sh:247-250`, `production.sh:74`.
- **Concrete Hazards for `#54`**: Same lock-splitting, `verify-release` instance plumbing, `vapor.sh` container naming/cleanup, `probe` active-unit gate, `show_config` dual-layer drop-ins, and per-unit `tests/host.sh` fixture refactor as `flight-book-make`. Both repos can share an almost identical adoption blueprint in `#54`.

### 4.3 `ptkaw/tbo-client-make` (Single-Container Python-Assisted — Downstream `#55`)

- **Git & Tracker**: `HEAD` = `origin/main` = `e942360`, `PIN` = `91c533e`, no open issues/PRs.
- **Units & Naming**:
  - Single Quadlet `deployment/tbo-client.container.in` -> `tbo-client.container` (`tbo-client.service`), default drop-ins in `deployment/tbo-client.container.d/` (`20-publish-port.conf` -> `127.0.0.1:9012:8080`).
  - **CRITICAL NAMING HAZARD**: `deployment/tbo-client.container.in` L12 hardcodes `ContainerName=tbo-client` (NO `systemd-` prefix!).
    - For default `tbo-client`, ADR-0005 preserves `ContainerName=tbo-client` on existing hosts.
    - For named `AS=<name>`, `ContainerName` **must** become `ContainerName=<instance>` (or `systemd-<instance>`, matching `SKILL.md` L291–L292 "absent or exactly the expected instance-scoped resource name") so two instances do not collide on container name `tbo-client`!
  - Ownership marker: `# Managed by TBO Makefile.production`; app stem `tbo-client` (10 bytes, max `<name>` = 44 bytes).
  - Note: TBO Client itself is a Java/Gradle application (`deployment/.containerignore` allowlists `gradlew`, `build.gradle`, `src/main`), while the **deployment helpers** use Python (`admin.py`, `database.py`, `publish_ports.py`, `runtime_env.py`, run either on host `python3` or inside a Python container via `python_helper` in `production.sh:100-130`).
- **Makefile (`Makefile` L1–L48)**:
  - Targets: `help`, `repo-clone`, `repo-clean`, `build`, `install`, `rebuild`, `uninstall`, `start`, `stop`, `restart`, `status`, `enable`, `disable`, `daemon-reload`, `reset-failed`, `logs`, `probe`, `config`, `members`, `app`, `test`.
  - Dispatcher `make app CMD='...'` does **not** launch an application container; it calls `admin.py` over HTTP Basic Auth against the running TBO Client admin API (`client-key-create`, `reference-sync`, `country-sync`, `city-sync`, `hotel-sync` from `deployment/admin-commands.tsv`).
  - `test` runs 10 Bash suites **plus** `python3 -B -m unittest discover -s tests` (`test_admin.py`, `test_probe.py`, `test_sync.py`).
- **Locks, Journal, Helpers & Python Boundary**:
  - **LOCK BUG/HAZARD**: `scripts/checkout.sh` L142–L144 locks `$HOME/.local/state/tbo-client-make.lock` (ignoring `XDG_STATE_HOME` entirely!) as a single global lock for `repo-clone`, `repo-clean`, `build`, `install`, `rebuild`, `start`, `stop`, `uninstall`, and maintenance targets! Under `1c434b7`, this must split into `<XDG_STATE_HOME>/tbo-client/repository.lock` (shared) and `<XDG_STATE_HOME>/<instance>/deploy.lock` (per-instance).
  - `deployment/production.sh` L13–L20: `state=$XDG_STATE_HOME/tbo-client`, `runtime_dir=$config_home/tbo-client`, `config=$runtime_dir/.env`, `registration_journal=$state/registration.pending`.
  - `deployment/release-check.sh` L17: `ExecStartPre=:/usr/bin/env XDG_CONFIG_HOME=... XDG_STATE_HOME=... <production.sh> verify-release` — currently passes **no instance name**! Must pass `<instance>` (and reconstruct `shared_state=$XDG_STATE_HOME/tbo-client`).
  - **Python helpers (`admin.py`, `database.py`, `publish_ports.py`, `runtime_env.py`)**:
    - Good news: None of the 4 Python modules hardcodes `tbo-client` paths! All receive `unit`, `runtime_files` (`paths` + `sources`), `inline_port`, `network_mode`, and `PublishPort` mappings via CLI argv from `production.sh` (`admin_helper` L205–L219, `database.py` via `release-check.sh`).
    - **Subtlety 1**: `admin.py` L160–L171 allows `probe` and `app` when `registration == "unregistered"` if `BASE_URL` is set (`env = ChainMap(os.environ, values)`). Under `1c434b7` `SKILL.md` L342–L345, `make probe` **must require an owned registration and an active `<instance>.service` unit** before probing! That gate belongs in `production.sh` before invoking `admin.py` (and decide in `#55` whether `make app` also requires owned registration + active unit, since it hits the HTTP admin API).
    - **Subtlety 2**: `admin.py` L68 prints `"TBO Client is ready."` and `production.sh` L19–L20 falls back to `$config_home/<instance>/.env` if unregistered — must be `<instance>`-scoped.
    - **Subtlety 3**: `tbo-client-make` has **14** private contract call sites (highest of all 7 repos!): `quadlet-arguments.sh` L35,41,48,52-55,183-186, `registration.sh` L315,388,391 (`_contract_boot_policy`!), `release-check.sh` L27,42,113, `production.sh` L54 (`_contract_member_resolve_name`). Notably `quadlet-arguments.sh:54-55` implements its own pre-`1c434b7` reload diffing instead of `contract_quadlet_refresh`, and `quadlet-arguments.sh:186` parses the old 2-column `_contract_quadlet_settings`.
  - Legacy compatibility: `deployment/registration.sh:7` (`legacy_dropin=$dropin_dir/tbo-client.conf`) and legacy bare-SHA template (`release-check.sh:62`) — restrict to default `tbo-client`.
- **Docs**: `README.md`, `GLOSSARY.md` (already aligned on `Runtime Environment`, `Admin Endpoint`), `docs/adr/0002-runtime-environment-and-endpoint-resolution.md`.
- **Open Design Questions for `#55`**:
  1. `ContainerName=` on named instances (`<instance>` vs omitting `ContainerName=` for `systemd-<instance>` while keeping `tbo-client` on default).
  2. Requiring owned registration + active `<instance>.service` for `make probe` and `make app` (including when `BASE_URL` is passed, and how existing Python unit tests `test_probe.py`/`test_admin.py` adapt).
  3. Whether `production.sh` keeps `scripts/checkout.sh` as a sourced library (like `kai-book-make`) instead of an outer locking wrapper so `tbo-client-make.lock` cleanly splits into `deploy.lock` + `repository.lock`.

### 4.4 `ptkaw/kanomas-bank-data-system-make` (Multi-Container `.pod` + Caddy + API + Web — Downstream `#56`)

- **Git & Tracker**: `HEAD` = `origin/main` = `829fd82`, `PIN` = `91c533e`, no open issues/PRs.
- **Units & Naming (5 units)**:
  - Native: `kanomas-bank-data-system.target` (entry), `kanomas-bank-data-system-release-check.service`.
  - Quadlet: `kanomas-bank-data-system-web.pod` (`kanomas-bank-data-system-web-pod.service`), `kanomas-bank-data-system-api.container`, `kanomas-bank-data-system-web.container`.
  - Default drop-ins: `web.pod.d/20-publish-port.conf` (`127.0.0.1:10100:8080`), `api.container.d/{20-environment,20-logging,20-restart-policy}.conf`, `web.container.d/{20-logging,20-restart-policy}.conf`.
  - **CRITICAL STEM LENGTH CEILING**: App stem `kanomas-bank-data-system` is **24 bytes**.
    - `kanomas-bank-data-system-<name>-release-check` = `39 + len(name)` -> **max `<name>` = 16 bytes** (`55 - 39`).
    - `kanomas-bank-data-system-<name>-web-pod` = `33 + len(name)` -> max 22 bytes.
    - `kanomas-bank-data-system-<name>-web` / `-api` = `29 + len(name)` -> max 26 bytes.
    - Default `contract_as_name=staging` (7 bytes) yields 46 bytes for `release-check` (54 with `systemd-`), comfortably within 55/63 bytes!
    - **Must pass `release-check` explicitly** to `contract_instance_resolve kanomas-bank-data-system release-check web web-pod api` so `instance.sh` enforces the 55-byte ceiling on every managed unit including `release-check`.
  - **CRITICAL EXPLICIT RESOURCE NAMES**:
    - `kanomas-bank-data-system-web.pod` sets `PodName=kanomas-bank-data-system-web` (without `systemd-` prefix!).
    - `kanomas-bank-data-system-api.container` sets `ContainerName=kanomas-bank-data-system-api`.
    - `kanomas-bank-data-system-web.container` sets `ContainerName=kanomas-bank-data-system-web`.
    - With `AS=<name>`, templates must render `PodName=<instance>-web`, `ContainerName=<instance>-api`, `ContainerName=<instance>-web` (or `systemd-<instance>-*` on named instances while preserving `<app>-*` on default). Also `Caddyfile` proxies to `http://127.0.0.1:8081` over pod localhost — **zero cross-instance port conflict** because each `<instance>-web.pod` has its own network namespace!
- **Makefile (`Makefile` L1–L54)**:
  - Already uses clean `shell_quote`, raw `override export` for `COMMIT`/`GENERATION`/`REBUILD`/`UNSAFE`/`RESTART`, `unexport CMD BASE_URL`, `private override export` for `BASE_URL` and `CMD`, and `production.sh` as sole dispatcher.
  - Needs `unexport AS`, `ifeq ($(origin AS),command line)` guard, and `install`-only `build` folding.
- **Helpers & Internals**:
  - Ownership marker: `# Managed by Kanomas Bank Data System` (`production.sh:14`).
  - Locks: currently `lock_host()` takes `$state/deploy.lock` (`production.sh:60-63`) before `scripts/checkout.sh` takes `$root/.kanomas-bank-data-system-source.lock` (`checkout-config.sh:8`). Needs split so `repo-clone`/`repo-clean`/`build` take only `<state>/kanomas-bank-data-system/repository.lock`, online `install`/`rebuild` unlock shared repo lock early via `contract_unlock`, and `daemon-reload` takes no lock.
  - Private contract accesses (`5` sites): `quadlet-words.sh:81,88`, `settings.sh:49,54-55,297`.
  - **`.pod` isolation**: Must call `contract_quadlet_reject_broader_values "$web_pod" Pod PublishPort` AND `Install` on `web.pod`, `Container EnvironmentFile PublishPort` + `Install` on `api`/`web` containers, and `contract_systemd_reject_prefix_values` on all 5 units (`target`, `release-check.service`, `web-pod.service`, `api.service`, `web.service`).
  - `make kanomas-bank` (`deployment/kanomas-bank.sh` L1–L37): runs temporary API container (`--entrypoint /usr/local/bin/kanomas-bank`) **without** `--name <instance>-kanomas-bank-<pid>-<nonce>` or EXIT/signal cleanup trap.
  - `make probe` (`operations.sh:104-160`): probes `GET /api/v1/healthz` AND `GET /` on the Web pod loopback port; does **not** check active state of `<instance>-web.service` / `<instance>-api.service` before probing.
  - `make config` (`operations.sh:68-86`): scans only `$base.d/*.conf`; already has strong continuation-aware redaction (very close to `kai-book-make`, missing only the embedded-`Environment=` ambiguity guard from `kai-book-make` #21).
- **Tests & Docs**:
  - 18 Bash test suites (`tests/conformance.sh`, `tests/doubles/{busctl,journalctl,podman,systemctl}`). `tests/conformance.sh` already lists all 5 `contract_definitions` cleanly!
  - `README.md` + `GLOSSARY.md` + `docs/adr/0001..0002` are well-structured; need `AS=<name>` sections and glossary terms.
- **Open Design Questions for `#56`**:
  1. Confirm passing `release-check` to `contract_instance_resolve` (16-byte `<name>` limit) and document the 16-byte ceiling in `README.md` & `help.sh`.
  2. Confirm `PodName=` / `ContainerName=` pattern for named instances (`<instance>-web` / `<instance>-api` vs omitting on named instances).
  3. Confirm active-unit check in `make probe` (requiring both `<instance>-api.service` and `<instance>-web.service` active, or `<instance>.target` + workloads).

### 4.5 `ptkaw/kunet-make` (Multi-Container `.pod` Laravel + External DBs + Exports — Downstream `#57`)

- **Git & Tracker**: `HEAD` = `origin/main` = `148e509`, `PIN` = `91c533e`.
  - **Open issues**: `#12` (build acceleration — out of scope), plus **stale open Wayfinder export issues `#13`–`#15`** (`Adopt uniform db-export and storage-export`, last updated `2026-12-22`) even though `main` already merged `ab5e895`, `dd44fd1`, `2fad078`, `148e509` implementing `db-export` and `storage-export`.
- **Units & Naming (9 units)**:
  - Native: `kunet.target` (entry), `kunet-release-check.service`, `kunet-schedule.timer`.
  - Quadlet: `kunet-web.pod` (`kunet-web-pod.service`), `kunet-php.container`, `kunet-caddy.container`, `kunet-ssr.container`, `kunet-worker.container`, `kunet-schedule.container`.
  - Default drop-ins: `web.pod.d/20-publish-port.conf` (`127.0.0.1:8080:80` and `127.0.0.1:8443:443`), `caddy.container.d/{20-environment (caddy.env), 20-logging, 20-restart-policy}.conf`, `php`/`worker` `.container.d/{20-environment (.env), 20-logging, 20-restart-policy}.conf`, `schedule.container.d/{20-environment (.env), 20-logging}.conf`, `ssr.container.d/{20-logging, 20-restart-policy}.conf`.
  - **No `.network` Quadlet**: Pod containers share `kunet-web.pod` localhost (`127.0.0.1:9000` FPM, SSR port); `worker` and `schedule` run standalone containers; operators may attach an external Podman network via `[Pod]Network=` drop-in (inherited by `artisan` and `db-*` client containers).
  - **Host state bind mounts**: Currently use systemd specifier `%S/kunet/...` (`%S/kunet/storage/{public,private}`, `%S/kunet/logs`, `%S/kunet/cache/log-viewer`, `%S/kunet/caddy`). For named instances, these **must** become `%S/<instance>/...` (all cleanly isolated inside `<state>/<instance>/`, matching `SKILL.md` L214 "strictly inside this instance's own data or state directory")!
  - **Two runtime env files per instance**: `<config>/<instance>/.env` (PHP/worker/schedule) AND `<config>/<instance>/caddy.env` (Caddy TLS config). Both must be `<instance>`-scoped in seeded `20-environment.conf`!
  - App stem `kunet` (5 bytes, max `<name>` = 35 bytes with `release-check`).
  - **Legacy compatibility**: `production.sh:64,104-120` recognizes legacy `kunet-nginx.container` and pre-marker SHA-256 fingerprints, plus legacy `kunet.conf` drop-ins and legacy `$state/releases/` records (`tests/contract.sh:8-53`). **All legacy compatibility must be restricted to default `kunet` only** (and check whether `nginx` should be reserved or only checked on default).
- **Makefile (`Makefile` L1–L47)**:
  - Exports `CADDY_DNS_MODULE ?= github.com/caddy-dns/cloudflare`; `unexport CMD SQL DATABASE STORAGE_APP` with target-scoped `private override export` for `CMD`, `SQL`, `DATABASE`, `STORAGE_APP`.
  - Needs `unexport AS`, `AS=` parse-time guard, `install`-only `build` folding, and `AS=` routing across all 22 instance targets (including all 6 data targets).
- **Helpers, Data Operations & Internals**:
  - Locks: `lock_host()` uses `$state/deploy.lock` (`production.sh:40-44`) + `scripts/checkout.sh:283` uses `$root/.kunet-source.lock` (must move to `<state>/kunet/repository.lock` and release early with `contract_unlock`).
  - Private contract accesses (`9` sites): `quadlet-words.sh:82,89`, `production.sh:184,303`, `settings.sh:34-35,175,202` (`_contract_verify_generation`), `maintenance.sh:49` (`_contract_member_resolve_name`).
  - **Data operations deltas vs `DATA-OPERATIONS.md` (`1c434b7`)**:
    1. `db-clean` confirmation (`database.sh:322`): currently expects `${connection[DB_HOST]}/${connection[DB_DATABASE]}` -> **`DATA-OPERATIONS.md` L275 requires `<instance>/<schema>`**!
    2. `storage-clean` confirmation (`storage.sh:71`): currently hardcodes `kunet` -> must become `$instance` (`DATA-OPERATIONS.md` L128).
    3. `db-export` & `storage-export` stdout (`database.sh:303`, `storage.sh:148`): **already compliant** (prints only `"$export_dest"`).
    4. Export destination overlap check (`maintenance.sh:95-145`): must cover all **5 managed groups** for both `<state>/kunet` (shared) AND `<state>/<instance>`, `<config>/kunet` AND `<config>/<instance>`, unit dirs, and writable bind mounts from effective Quadlet settings.
    5. Temporary MySQL client container name (`database.sh:236`): currently `kunet-${database_work##*/}` -> must use `<instance>-db-export-<pid>-<nonce>` / `<instance>-<role>-<pid>-<nonce>` (already `<instance>`-prefixed once `$instance` replaces `kunet`).
    6. Retry/warning messages (`make restart`, etc.): must append `AS=$contract_instance_name` when named.
  - `make probe` (`inspection.sh:79-115`): reads `APP_URL` from effective PHP env and curls `https://<authority>/up`; does **not** verify `<instance>-php.service` / `<instance>-caddy.service` are active first!
  - `make config` (`inspection.sh:3-20`): scans only `$base.d/*.conf` and includes `$legacy_unit`; must switch to `contract_quadlet_dropins` + `contract_systemd_dropins` (and omit `$legacy_unit` on named instances).
  - `tests/contract.sh` L64–L66: currently passes only **4** of the 9 definitions in `contract_definitions` — must expand to all 9 for both default and named instances!
- **Open Design Questions for `#57`**:
  1. Confirm `.pod` broader drop-in policy: reject `[Pod]PublishPort` and `[Install]` from broader drop-ins; decide whether `[Pod]Network=` in broader `<app>-.pod.d/` is permitted (for shared external-DB network attachment) or rejected.
  2. Confirm whether `kunet-make` / `kanayafriends-make` keep their no-`.network`-unit topology (relying on `.pod` localhost + optional operator `[Pod]Network=`) vs. adding an instance `.network` unit.
  3. Confirm updating `db-clean` confirmation token from `<host>/<schema>` to canonical `<instance>/<schema>` (displaying `<instance>`, `<schema>`, and `<host>:<port>`).
  4. Confirm whether stale open issues `#13`–`#15` on `ptkaw/kunet-make` should be reconciled/closed as prerequisite housekeeping.

### 4.6 `ptkwj/kanayafriends-make` (Multi-Container `.pod` Laravel + External DBs + Passport Keys + Exports — Downstream `#57`)

- **Git & Tracker**: `HEAD` = `e105aa7`, **`origin/main` = `ef20f45` (local `main` is 13 commits ahead, containing all merged `#21` export work + `91c533e` sync)**. Open issues: `#21` (`Adopt uniform db-export and storage-export` map) and `#30` (`Run real-host acceptance verification for db-export and storage-export`, `ready-for-human`).
- **Units & Naming (8 units — same as `kunet-make` minus `ssr`)**:
  - Native: `kanayafriends.target`, `kanayafriends-release-check.service`, `kanayafriends-schedule.timer`.
  - Quadlet: `kanayafriends-web.pod`, `kanayafriends-php.container`, `kanayafriends-caddy.container`, `kanayafriends-worker.container`, `kanayafriends-schedule.container`.
  - App stem `kanayafriends` (13 bytes, max `<name>` = 27 bytes with `release-check`).
  - **Extra instance-scoped persistent state vs `kunet-make`**:
    - **Passport Keys**: `%S/<instance>/passport/oauth-{private,public}.key` mounted read-only into `php`, `worker`, `schedule` (`check_passport_keys` in `production.sh:95-103` uses `podman unshare` to verify readability under mapped PHP UID). Must be `<instance>`-scoped (`<state>/<instance>/passport/`) and excluded from `storage-export`/`storage-restore`/`storage-clean` and external-DB container bind mounts (`database.sh:117-121`).
    - `proxy_config=$app_config/host-nginx.conf` (`production.sh:17`).
    - Dedicated `deployment/runtime-network.sh` resolves operator-configured `.network` Quadlets on `web.pod` and starts `<net>-network.service` idempotently when absent!
- **Key Deltas Specific to `kanayafriends-make` vs `DATA-OPERATIONS.md` (`1c434b7`)**:
  1. **Export stdout non-compliance**: `database.sh:302` prints `Exported database %s to %s.` and `storage.sh:74` prints `Exported Persistent Uploads to %s.` — **`DATA-OPERATIONS.md` L86 requires printing ONLY the exported destination path on stdout** (unlike `kunet-make`, which already does).
  2. **Export managed-path overlap incomplete**: `maintenance.sh:60` checks only 4 paths (`$root`, `$checkout`, `$state`, `$app_config`) — must expand to all **5 groups** in `DATA-OPERATIONS.md` L71–L79 (adding shared `<state>/kanayafriends`, base `<config>/kanayafriends`, user Quadlet & native systemd unit dirs, and `<data>/<instance>` + writable bind-mount roots).
  3. **`db-clean` confirmation**: `database.sh:269` expects `${connection[DB_HOST]}/${connection[DB_DATABASE]}` -> must become `<instance>/<schema>`. `storage-clean` (`storage.sh:90`) hardcodes `kanayafriends` -> must become `$instance`.
  4. **Hard-link check in `storage-maintenance.sh`**: `kanayafriends-make` commit `7985aac` added hard-link rejection on `storage-export`; keep intact while scoping to `$instance`.
  5. **Private contract accesses (`10` sites)**: `registration.sh:190,232-235`, `quadlet-words.sh:82,89`, `production.sh:216` (`_contract_member_resolve_name`), `settings.sh:46-49,233`, `releases.sh:159` (`_contract_verify_generation`).
  6. **Locks**: `production.sh:63-74` (`$state/deploy.lock`, includes nonblocking shared-lock helper) + `scripts/checkout.sh:7` (`$root/.kanayafriends-source.lock` -> move to `<state>/kanayafriends/repository.lock` with `contract_unlock`).
  7. **`tests/contract.sh`**: already lists all 8 definitions cleanly (L13–L19); needs `contract_as_*` parallel arrays + 1-arg boot/runtime hooks + `CONTRACT_SYSTEMD_SYSTEM_ROOT`.
- **Open Design Questions for `#57`**: Same `.pod` / network / `db-clean` token questions as `kunet-make`, plus confirming export stdout alignment to `DATA-OPERATIONS.md` L86 and pushing the 13 local `main` commits (`ef20f45..e105aa7`) before opening PRs.

### 4.7 `ptnia/azkiatours-make` (Multi-Container `.pod` Laravel + Managed MySQL — Downstream `#58`)

- **Git & Tracker**: `HEAD` = `c4dbdcf`, **`origin/main` = `5916126` (local `main` is 1 commit ahead: mobile `.well-known` Caddy routes + `qpdf`)**. Open issues: `#20` (AzkiaGo mobile activation), `#21`–`#23` (`db-export`/`storage-export` planning — **explicitly out of scope** for map `#51`).
- **Units & Naming (12 units + 1 managed native drop-in)**:
  - Native: `azkiatours.target` (entry), `azkiatours-release-check.service`, `azkiatours-schedule.timer`, **PLUS** managed native drop-in `azkiatours-mysql.service.d/90-azkiatours-cid-cleanup.conf`.
  - Quadlet: `azkiatours-app.network`, `azkiatours-mysql-data.volume`, `azkiatours-mysql.container` (`docker.io/library/mysql@sha256:dda33f32...`), `azkiatours-web.pod`, `azkiatours-php.container`, `azkiatours-caddy.container`, `azkiatours-ssr.container`, `azkiatours-worker.container`, `azkiatours-schedule.container`.
  - App stem `azkiatours` (10 bytes). Longest generated unit stem: `azkiatours-<name>-mysql-data-volume` (`28 + len(name)` -> max `<name>` = **27 bytes**, or **26 bytes** with `mysql-data-volume` passed; `staging` = 7 bytes -> 35/55 bytes).
- **CRITICAL MANAGED-MYSQL & NAMING HAZARDS (Unique to `azkiatours-make`)**:
  1. **Explicit Podman resource names & labels**:
     - `azkiatours-app.network`: `NetworkName=azkiatours-app`, `Label=io.azkiatours.deployment=azkiatours-make`.
     - `azkiatours-mysql-data.volume`: `VolumeName=azkiatours-mysql-data`, `Label=io.azkiatours.deployment=azkiatours-make`.
     - `azkiatours-mysql.container`: `ContainerName=systemd-azkiatours-mysql`, `Network=azkiatours-app.network`, **`NetworkAlias=azkiatours-mysql`**, `Volume=azkiatours-mysql-data.volume:/var/lib/mysql`, `EnvironmentFile="@MYSQL_ENV@"`, `Label=io.azkiatours.deployment=azkiatours-make`.
     - **Label isolation hazard**: `check_mysql_resources()` (`production.sh:182-222`) validates `io.azkiatours.deployment=azkiatours-make` on the container, network, and volume. For `AS=<name>`, each instance gets its own `<instance>-app` network, `<instance>-mysql-data` volume, and `systemd-<instance>-mysql` container — decide in `#58` whether to also include an instance label (e.g., `io.azkiatours.instance=<instance>`) while preserving existing default-host volumes/networks without recreation!
     - **`NetworkAlias=` design choice**: Because each instance has its own isolated `<instance>-app.network`, `NetworkAlias=azkiatours-mysql` on `mysql.container` can either stay `azkiatours-mysql` (so existing `DB_HOST=azkiatours-mysql` configs work unchanged across instances, matching `SKILL.md` L185 "role-based aliases such as `NetworkAlias=db`") OR become `<instance>-mysql`. Keeping role-based `NetworkAlias=azkiatours-mysql` (or supporting both `azkiatours-mysql` and `<instance>-mysql`) is a prime `#58` decision!
  2. **Managed native drop-in `90-azkiatours-cid-cleanup.conf`**:
     - Installed under `$systemd_dir/<instance>-mysql.service.d/90-azkiatours-cid-cleanup.conf` (exact drop-in dir, so NOT blocked by `contract_systemd_reject_prefix_values`).
     - Line 4 invokes `ExecStartPre=/usr/bin/bash "@HELPER@" prepare-mysql-container` with **no instance argument** — must pass `@INSTANCE@`, `@CONFIG@`, `@STATE@` (just like `azkiatours-release-check.service` L6 `verify-release`).
     - Also check `# Instance=<instance>` header on this managed drop-in, and verify `check_mysql_cleanup_loaded()` checks the instance-scoped path!
  3. **Registration journal path**:
     - Currently `$quadlet_dir/.azkiatours-registration.pending` (`production.sh:27`) — living in `<config>/containers/systemd/` instead of `<state>/<instance>/`! Under `1c434b7` (`SKILL.md` L71, L236–L240), moving/scoping per-instance journals to `<state>/<instance>/` (while recovering any legacy `.azkiatours-registration.pending` on default `azkiatours`) prevents cross-instance collision and keeps config dirs clean.
  4. **Locks**:
     - `scripts/deployment-lock.sh` takes a single lock `<state>/azkiatours/deployment.lock` for ALL mutating targets (`repo-clone`, `repo-clean`, `build`, `install`, `rebuild`, `uninstall`, `start`..`disable`, `db-*`, `storage-*`) via `scripts/checkout.sh:304`!
     - Must split into `<state>/azkiatours/repository.lock` (shared) and `<state>/<instance>/deployment.lock` (or `deploy.lock`) with instance-first ordering and early `contract_unlock`.
  5. **Existing data operations (`db-restore`, `db-clean`, `storage-restore`, `storage-clean`)**:
     - `db-clean` confirmation (`restore.sh:27`) currently expects `$database` (bare schema) -> **`DATA-OPERATIONS.md` L275 requires `<instance>/<schema>`**.
     - `storage-clean` confirmation (`restore.sh:139`) hardcodes `azkiatours` -> **`DATA-OPERATIONS.md` L128 requires `<instance>`**.
     - Temporary MySQL start (`maintenance.sh:87-105`): starts/stops `$mysql_unit` (`<instance>-mysql.service`) and verifies `$mysql_container` (`systemd-<instance>-mysql`), `$mysql_network`, `$mysql_volume` — all cleanly parameterizable per `<instance>`! Stop-failure retry message already prints `systemctl --user stop $mysql_unit`.
     - Note `database-maintenance.sh:13` currently uses `MYSQL_ROOT_PASSWORD` / `--user=root` for object inspection & `db-clean` and `$MYSQL_USER` for `db-restore` (remember `#22` in `azkiatours-make` covers managed MySQL credentials for exports separately; `#58` should confirm keeping existing `db-clean`/`db-restore` auth unchanged while scoping to `<instance>` and updating `--socket=/var/run/mysqld/mysqld.sock` if needed).
     - `storage-restore` live warning (`restore.sh:108`) prints `Run make restart` -> must append `AS=<name>` when named.
     - `Makefile` currently does NOT `unexport SQL STORAGE_APP` or use `private override export` for them (`Makefile` L7–L10 only handles `CMD`) — must add `unexport SQL STORAGE_APP` + `private override export` on `db-restore` and `storage-restore` (`DATA-OPERATIONS.md` L59–L62).
  6. **Two runtime env files per instance**: `<config>/<instance>/.env` (`@ENV@`) and `<config>/<instance>/mysql.env` (`@MYSQL_ENV@`). Both must be `<instance>`-scoped.
  7. **Private contract accesses (`7` sites)**: `operations.sh:124-133`, `production.sh:139,153,611,646,672`.
  8. **`tests/conformance.sh` (L17–L26)**: Currently omits `azkiatours-mysql.container` from `contract_definitions` (only lists 11 of 12 definitions; `mysql` has no commit-tagged image so it can be added with `''` in `contract_image_names` so `conformance.sh` verifies its installation and removal on uninstall).
- **Open Design Questions for `#58`**:
  1. `NetworkAlias=` on `<instance>-mysql.container`: keep role-based `azkiatours-mysql` (zero `.env` churn inside isolated `<instance>-app.network`) vs. `<instance>-mysql`.
  2. Managed MySQL resource labels (`io.azkiatours.deployment` + optional `io.azkiatours.instance`) without forcing recreation of existing default-host volume/network.
  3. Registration journal migration from `$quadlet_dir/.azkiatours-registration.pending` to `<state>/<instance>/` (with legacy recovery on default `azkiatours`).
  4. `make probe` active-unit gate (`<instance>-php.service` + `<instance>-caddy.service` + `<instance>-mysql.service`) and keeping `c4dbdcf` pushed/based cleanly.

---

## 5. Summary of Inputs Routed to Downstream Grilling Tickets (`#53`–`#58`)

| Ticket | Key Decisions Sharpened by This Audit |
| --- | --- |
| **`#53` (Shared conventions, PIN, handoff)** | (1) Stay pinned on `1c434b7` with `kai-book-make`'s narrow `quadlet-adapter.sh` vs. adding public `contract_quadlet_effective` / `contract_quadlet_raw_values` upstream first. (2) Standardize instance lock filename (`deploy.lock` vs `instance.lock` / `deployment.lock`) and shared repo lock (`<state>/<app>/repository.lock`). (3) Standardize `Makefile` `AS=` guard + `install`-only `build` folding (`kai-book-make #19`), absent-entry `make stop` journal recovery (`#18`), `verify-release <instance> <config> <state>`, `CONTRACT_SYSTEMD_SYSTEM_ROOT` in fixtures, and 3-group `uninstall` output. (4) Git/issue housekeeping: pushing unpushed `main` commits on `kanayafriends-make` (`+13`) and `azkiatours-make` (`+1`), and reconciling stale `kunet-make` `#13`–`#15`. |
| **`#54` (`flight-book-make`, `hotel-book-make`)** | (1) Refactor `scripts/checkout.sh` out of the double-lock wrapper pattern into a sourced library under `production.sh` (or explicit lock split). (2) Add missing `GLOSSARY.md` to `flight-book-make`. (3) Lock default-only `flight-book.conf`/`hotel-book.conf` + legacy bare-SHA compatibility, `vapor.sh` named temporary container + trap, `probe` active-unit gate, and per-unit `tests/host.sh`. |
| **`#55` (`tbo-client-make`)** | (1) `ContainerName=` on named instances vs. default `tbo-client`. (2) Moving `$HOME/.local/state/tbo-client-make.lock` to XDG `<state>/<app>/repository.lock` + `<state>/<instance>/deploy.lock`. (3) Active-unit + owned-registration gate in `production.sh` ahead of `admin.py` for `probe` (and `app`) + Python unittest updates. (4) Replacing custom reload diffing in `quadlet-arguments.sh` with `contract_quadlet_refresh` + narrow `quadlet-adapter.sh`. |
| **`#56` (`kanomas-bank-data-system-make`)** | (1) Passing `release-check` to `contract_instance_resolve` (locking the 16-byte `<name>` ceiling for the 24-byte `kanomas-bank-data-system` stem). (2) `PodName=`/`ContainerName=` convention on named instances. (3) `.pod` broader drop-in isolation (`Pod PublishPort` + `Install`) and `kanomas-bank.sh` named temporary container + trap. |
| **`#57` (`kunet-make`, `kanayafriends-make`)** | (1) `.pod` broader drop-in isolation (`Pod PublishPort` + `Install`, and policy on broader `[Pod]Network=`). (2) Keeping no-`.network`-unit topology vs. adding `<instance>.network`. (3) Instance-scoping `%S/<instance>/{storage,logs,cache/log-viewer,caddy,passport}` and dual env files (`.env` + `caddy.env`). (4) Data-operation alignment: `<instance>/<schema>` `db-clean` token, `<instance>` `storage-clean` token, 5-group export overlap checks, and fixing `kanayafriends-make` export stdout to print path-only (`DATA-OPERATIONS.md` L86). (5) Expanding `kunet-make/tests/contract.sh` from 4 to all 9 definitions. |
| **`#58` (`azkiatours-make`)** | (1) `NetworkAlias=` on `<instance>-mysql.container` (`azkiatours-mysql` role alias vs `<instance>-mysql`). (2) Resource labels & default-host preservation for `azkiatours-app` network, `azkiatours-mysql-data` volume, and `systemd-azkiatours-mysql` container. (3) Passing `<instance> <config> <state>` to both `verify-release` and `90-azkiatours-cid-cleanup.conf`'s `prepare-mysql-container`. (4) Moving registration journal from `$quadlet_dir/.azkiatours-registration.pending` to `<state>/<instance>/`. (5) Scoping existing `db-restore`/`db-clean`/`storage-restore`/`storage-clean` (tokens `<instance>/<schema>` & `<instance>`, `unexport`/`private override export` for `SQL`/`STORAGE_APP`, including `mysql.container` in `tests/conformance.sh`). |
