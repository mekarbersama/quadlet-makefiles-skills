# Data operations

This document is the single source of truth for optional `make db-export`, `make db-restore`,
`make db-clean`, `make storage-export`, `make storage-restore`, and `make storage-clean`
targets in a [Quadlet Makefiles](SKILL.md) deployment repository.

## Topologies and scope

Database targets (`db-export`, `db-restore`, `db-clean`) support two topologies as
first-class patterns:

- **Locally managed databases**: a database container managed by the deployment's
  **registration**.
- **External databases**: a database server outside the deployment's container lifecycle
  that the application connects to through its **effective Quadlet settings** and
  **runtime env file**. Deployments with multiple databases support a primary database
  plus optional named databases selected with `DATABASE=<PREFIX>`.

Storage targets (`storage-export`, `storage-restore`, `storage-clean`) apply only to
locally managed upload trees consisting of the `public/` and `private/` directory pair.

Keep all data-operation implementations, helper scripts, and fixture tests in the consumer
`<app>-make` repository. Do not add data-operation helpers or assertions to the shared
Bash contract modules or conformance suite in `quadlet-makefiles/contract/`.

Bound `db-export` and `storage-export` to on-demand local extraction strictly symmetric
with `db-restore` and `storage-restore`:

- `make db-export` produces an uncompressed plain SQL file accepted directly by
  `make db-restore`.
- `make storage-export` produces a plain directory containing `public/` and `private/`
  accepted directly by `make storage-restore`.
- Out of scope for Makefile data operations: scheduled or recurring backups, retention or
  rotation policies, export encryption, offsite upload or transport, stdout streaming of
  SQL or archive payloads, combined database-plus-storage bundles, and exporting
  non-upload runtime state (such as application or audit logs, log-viewer caches,
  reverse-proxy TLS state, or Passport/signing keys).

## Export CLI, destination guards, and runtime policy

### CLI variables and Make safety

Reuse the exact variable names of the restore targets:

- `make db-export SQL=<path> [DATABASE=<PREFIX>]`
- `make storage-export STORAGE_APP=<path>`

Across all consumers, `unexport` these variables globally and pass raw values into each
target with `private override export <VAR> := $(value <VAR>)` (for `SQL`, `STORAGE_APP`,
and `DATABASE` where exposed). Values containing spaces, `$`, or Make-like syntax must
reach the helper literally without Make expansion. Keep `make -n` completely
side-effect-free.

### Destination validation and output permissions

- Require an explicit, non-empty destination path (`SQL=` or `STORAGE_APP=`). Never fall
  back to a default path.
- Reject any destination that already exists: regular file, directory, symlink (including
  a dangling symlink), or special file.
- Require the destination's parent directory to exist and be writable; never create missing
  ancestor directories.
- Allow relative destination paths and symlinked writable parent directories when their
  canonical target directory is valid.
- Reject trailing slashes on `SQL=`. Normalize trailing slashes on `STORAGE_APP=`, except
  bare `/`, which must be rejected.
- Resolve the canonical parent directory and reject any destination that equals, lies
  inside, or is an ancestor of (including through a symlinked parent):
  - the deployment repository (`<app>-make`),
  - the **application checkout**,
  - the deployment's XDG state directory, or
  - the application's XDG config directory (`${XDG_CONFIG_HOME:-$HOME/.config}/<app>`).
- Write all exported files and directories owned by the deployment user (`$EUID:$EGID`,
  never subordinate rootless UIDs), clearing any inherited setgid bit or foreign parent
  group. Enforce strict owner-only modes: `0600` on files and `0700` on directories.
- Run non-interactively without requiring a TTY or confirmation prompt. On success, print
  the exported destination path on stdout.

### Runtime policy, locking, preflight, and `UNSAFE` / `RESTART`

- Validate `UNSAFE=0|1` and `RESTART=0|1` (default `0`, literal `0` or `1` only) before
  acquiring locks or touching host state. Reject `RESTART=1` on `db-export` and
  `storage-export` (matching `uninstall`).
- Acquire and hold the deployment mutation lock (`deploy.lock` via `flock`) for the full
  duration of the export.
- Work offline after `make repo-clean` without an **application checkout**.
- Run full data-maintenance preflight under the lock: local rootless Podman 5.6+,
  reachable user systemd manager, no unresolved pending **registration**, no pending
  systemd jobs on **deployment members** (enforced even under `UNSAFE=1`), owned and
  loaded unit definitions, verified **effective Quadlet settings** and **runtime env file**
  ownership/permissions (`0600` or `0400`, owned by the deployment user, no group or other
  bits), and verified local **release** image IDs.
- Require stopped application **deployment members** and containers by default
  (`UNSAFE=0`).
- Under `UNSAFE=1`, allow execution while application workloads are active, and emit a
  concise factual warning on stderr only when application workloads were actually active.
  Stay silent on stderr when workloads were actually stopped despite `UNSAFE=1`.
- Re-check runtime state both immediately before launching the dump or copy and
  immediately before atomically publishing the final output. Under `UNSAFE=0`, if an
  application workload started out of band, abort, discard staged output, and fail without
  publishing.

## Storage operations

### Mutating storage targets (`storage-restore`, `storage-clean`)

Scope `storage-restore` and `storage-clean` to the deployment's locally managed `public/`
and `private/` upload tree. Require explicit interactive confirmation for destructive
`storage-clean` (even under `UNSAFE=1`). Publish restored uploads with an atomic directory
swap using `mv -T`. For a live `storage-restore UNSAFE=1 RESTART=0`, warn that active
containers retain their previous bind-mounted directories and require `make restart` to
observe the restored uploads.

### `storage-export` mechanics

1. **Host staging**: Under `umask 077`, create a private staging directory (`$stage`)
   beside `$dest` in the validated parent directory. Normalize `$stage` on the host with
   `chmod =0700` and `chgrp -h` to the deployment user's primary GID (`$EGID`), clearing
   any inherited setgid bit or foreign parent group.
2. **Source validation**: Require the deployment's state directory, uploads directory,
   `public/`, and `private/` to exist as real directories (not missing and not symlinks).
   Allow empty `public/` and/or `private/` directories (exporting both empty directories
   at mode `0700`); fail without synthesizing missing directories.
3. **Pre-copy and post-copy tree guards**:
   - Before and after copying, reject any non-regular, non-directory entry (symlinks,
     FIFOs, sockets, device nodes) beneath `public/` or `private/` with
     `find -P ... -xdev ! -type f ! -type d -print -quit`.
   - Before and after copying, reject nested mount points beneath `public/` or `private/`
     by parsing `/proc/self/mountinfo` directly in Bash (do not require `findmnt`).
   - Record the `dev:ino` identity of the source directories before copying and verify it
     remains unchanged after copying so a concurrent directory swap aborts the export.
4. **Session-isolated rootless copy**: Run `podman unshare` strictly for copying and
   normalizing inside `$stage`, with working directory `$stage` and session isolation:
   `setsid --wait podman unshare setsid --wait ...`. Copy `public/` and `private/` with
   `cp -RPx --no-preserve=ownership,mode --preserve=timestamps` to preserve file and
   directory modification timestamps (`mtime`) while stripping subordinate ownership, ACLs,
   xattrs, hard-link grouping, and SELinux labels. Normalize copied directories to
   `=0700`, files to `=0600`, and ownership inside the user namespace with
   `chown -hRP -- 0:0` (mapping to host `$EUID:$EGID`).
5. **Atomic publication**: Re-check runtime state immediately before publication. Defer
   `HUP`/`INT`/`TERM` only across the atomic rename, publish with
   `mv -nT -- "$stage" "$dest"`, and verify that `$stage` is absent (catching concurrent
   destination creation races where `mv -nT` leaves `$stage` in place).
6. **Signal handling and cleanup**: On error or `HUP`/`INT`/`TERM`, forward `TERM` to the
   isolated helper process group, wait for `podman unshare` to exit before touching
   `$stage`, and remove only `$stage` with `rm -rf --one-file-system` (never delete
   `$dest`). Preserve raw stderr from all external commands, report any retained `$stage`
   path on stderr if cleanup fails, and exit with a failing status (or `128 + signal` when
   terminated by signal).

## Database operations

### Locally managed databases

Execute `db-export`, `db-restore`, and `db-clean` inside the deployment's managed MySQL
container via `podman exec` over its local Unix socket:
`--protocol=SOCKET --socket=/var/run/mysqld/mysqld.sock`. Pass
`--socket=/var/run/mysqld/mysqld.sock` explicitly because `--no-defaults` overrides
`/etc/my.cnf` in `mysql:8.4`.

Authenticate with the configured non-root application credentials (`$MYSQL_USER` and
`$MYSQL_PASSWORD` via container-scoped `MYSQL_PWD`). Match `MYSQL_DATABASE` against
**effective Quadlet settings** and reject system schemas (`mysql`, `information_schema`,
`performance_schema`, `sys`).

Reuse an already active database container without stopping it. When the database
container is stopped, start it temporarily under the deployment mutation lock and stop it
in `EXIT` cleanup after atomic publication. If the post-publish stop fails, preserve the
committed SQL export, report the failure, and print the retry command.

### External databases

Run `db-export`, `db-restore`, and `db-clean` against an **external database** through an
ephemeral, digest-pinned `mysql:8.4` LTS client container pulled on demand and retained on
`make uninstall`.

Resolve connection settings from **effective Quadlet settings** and the **runtime env
file**, supporting primary and optional named databases via `DATABASE=<PREFIX>`. Reject
`DB_URL`, `DB_SOCKET`, system schemas (`mysql`, `information_schema`,
`performance_schema`, `sys`), and invalid or colliding `DATABASE=<PREFIX>` selectors.

Inherit the deployment's effective network settings and non-storage, non-secret bind
mounts (including TLS CA mounts such as `MYSQL_ATTR_SSL_CA`) while excluding uploads,
logs, caches, and signing keys. Connect with
`--protocol=TCP --host="$DB_HOST" --port="$DB_PORT" --user="$DB_USERNAME"`, passing the
password via container-scoped `MYSQL_PWD`. Append
`--ssl-mode=VERIFY_CA --ssl-ca="$MYSQL_ATTR_SSL_CA"` whenever `MYSQL_ATTR_SSL_CA` is
non-empty.

### Canonical MySQL 8.4 `mysqldump` invocation and grants

Invoke `mysqldump` directly with `exec mysqldump` and these exact single-schema round-trip
flags:

```sh
exec mysqldump \
  --no-defaults --no-login-paths \
  --default-character-set=utf8mb4 \
  --single-transaction --quick --hex-blob \
  --routines --events --triggers \
  --no-tablespaces --set-gtid-purged=OFF --column-statistics=0 \
  ... \
  -- "$db_name"
```

- Pass `--protocol=SOCKET --socket=/var/run/mysqld/mysqld.sock --user="$MYSQL_USER"` for
  locally managed MySQL, or `--protocol=TCP --host="$DB_HOST" --port="$DB_PORT"
  --user="$DB_USERNAME"` (plus `--ssl-mode=VERIFY_CA --ssl-ca="$MYSQL_ATTR_SSL_CA"` when
  configured) for **external databases**.
- Never pass `--databases` (which emits `CREATE DATABASE`/`USE`) and never pass
  `--compact` (which omits headers and breaks empty-schema gating).
- Emit raw `mysqldump` output with no `DEFINER` rewriting or stream filtering.
- Authenticate with the configured non-root application credentials via container-scoped
  `MYSQL_PWD` (never on argv, with no separate backup-credential variables or prompts).
  Minimum schema-scoped grants on `db.*` are `SELECT`, `SHOW VIEW`, `TRIGGER`, and `EVENT`
  (plus `EXECUTE`, `CREATE ROUTINE`, or `ALTER ROUTINE`, or being `DEFINER`, for
  application-owned routines). Foreign-definer routines additionally require
  routine-viewing grants (`SHOW_ROUTINE ON *.*` on MySQL 8.4; `SHOW CREATE ROUTINE ON
  db.*` or `SELECT ON mysql.proc` on MariaDB 11.3+; `SELECT ON mysql.proc` on older
  MariaDB).

### `db-export` staging, publication, and cleanup

1. **Host staging**: Under `umask 077`, create a host-owned staging file (`$stage`) beside
   `$dest` in the validated parent directory, normalized to `=0600` and primary GID
   (`$EGID`). Do not bind-mount the destination directory into the container and do not
   use `podman unshare`.
2. **Stdout-only capture**: Redirect only `stdout` from `podman exec` or `podman run` to
   the host `$stage` file while preserving raw `stderr` on the terminal (never `2>&1`, so
   non-fatal server notices such as MariaDB 11.x `--events` warnings neither corrupt the
   SQL file nor falsely fail the export).
3. **Output gating**: Judge dump success strictly by exit status `0` plus a regular,
   non-symlink, non-empty staged file (`-f "$stage" && ! -L "$stage" && -s "$stage"`).
   Allow empty schemas (without `--compact`, `mysqldump` writes valid SQL headers and
   footers) and do not parse SQL comment footers.
4. **Atomic publication**: Re-check runtime state immediately before publication. Defer
   `HUP`/`INT`/`TERM` only across the atomic rename, publish with
   `mv -nT -- "$stage" "$dest"`, and verify `$stage` is absent.
5. **Signal handling and cleanup**: On error, out-of-band start, or `HUP`/`INT`/`TERM`,
   terminate and remove the ephemeral container or exec process and remove only `$stage`
   (never delete an existing `$dest`). Report any retained `$stage` path on stderr if
   cleanup fails, and exit with a failing status (or `128 + signal`).

### Mutating database targets (`db-clean`, `db-restore`)

Require explicit interactive confirmation for destructive `db-clean` (even under
`UNSAFE=1`). Ensure `db-restore` accepts the exact plain SQL file produced by `db-export`
(for example via `mysql --binary-mode --local-infile=0`) so routines, events, triggers,
and empty schemas round-trip cleanly.

## Verification and testing

### Consumer offline disposable fixtures (`make test`)

Wire behavior-based offline disposable fixture tests into the consumer's `make test`
without coupling to prescribed test filenames. Cover every exposed data target:

- **Shared CLI, destination, lock, preflight, `UNSAFE`, and `RESTART` guards**: literal
  passing of `SQL=`, `STORAGE_APP=`, and `[DATABASE=]` (spaces, `$`, Make-like syntax);
  side-effect-free `make -n`; rejection of empty, existing, symlinked, and
  dangling-symlink destinations; rejection of missing parents; relative paths and
  symlinked writable parents; trailing-slash rejection on `SQL=` vs. normalization
  (except `/`) on `STORAGE_APP=`; forbidden overlap rejection against the deployment
  repository, **application checkout**, XDG state directory, and XDG config directory;
  `$EUID:$EGID` ownership, `0600`/`0700` modes, and stdout path output; non-interactive
  execution; offline execution after `make repo-clean`; `deploy.lock` serialization; full
  preflight checks (including pending systemd jobs under `UNSAFE=1`); pre-launch and
  pre-publish runtime-state re-checks; `UNSAFE=1` live-export stderr warning only when
  workloads were active; and pre-lock rejection of `RESTART=1` and invalid `UNSAFE` or
  `RESTART` values.
- **`storage-export` mechanics and fixture round-trip**: `storage-export` →
  `storage-clean` → `storage-restore` round-trip, empty `public/` and `private/` handling,
  missing or symlinked source rejection, non-regular/non-directory entry rejection,
  `/proc/self/mountinfo` nested-mount rejection, `dev:ino` stability failure, `mtime`
  preservation and permission/ownership normalization, atomic `mv -nT` destination-race
  handling, and signal/error cleanup that removes `$stage` while preserving `$dest`.
- **`db-export` mechanics and fixture round-trip**: `db-export` → `db-clean` →
  `db-restore` round-trip for the consumer's topology (locally managed MySQL socket and
  temporary start/stop lifecycle including post-publish stop failure preserving `$dest`,
  or **external database** digest-pinned `mysql:8.4` container, network and TLS CA mount
  inheritance, and `DATABASE=<PREFIX>`/`DB_URL`/`DB_SOCKET`/system-schema rejection),
  canonical `mysqldump` flags and container-scoped `MYSQL_PWD`, stdout-only capture with
  raw stderr preservation, empty-schema acceptance, atomic `mv -nT` race handling, and
  signal/error container, exec, and stage cleanup.

### Conditional real-host acceptance

If real-host acceptance is in scope, use a disposable rootless Podman and user-systemd
host to verify:

- real rootless `storage-export` → `storage-clean` → `storage-restore` round-trip
  (confirming subordinate UID normalization to `$EUID:$EGID`, `0600`/`0700` modes, and
  `mtime` preservation),
- real non-root MySQL or MariaDB `db-export` → `db-clean` → `db-restore` round-trip
  (including an empty schema and routines, triggers, or events where used), and
- real `UNSAFE=0`, `UNSAFE=1`, and `RESTART=1` gating against running and stopped
  **deployment members**.

Report fixture and real-host results separately.

### Canonical repository scope

`quadlet-makefiles-skills` adds no new test files for consumer-owned data operations. Its
existing standalone Bash contract and vendoring test suites verify the shared contract
modules and confirm zero `PIN` or `SHA256SUMS` drift.
