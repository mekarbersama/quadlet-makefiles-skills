# MySQL 8.4 `mysqldump` Flags and Privileges for Non-Root MySQL and MariaDB Round-Trip Exports

Research note for [mekarbersama/quadlet-makefiles-skills#20](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/20) (parent map: [#19 — Uniform `db-export` and `storage-export` contract across Quadlet deployment Makefiles](https://github.com/mekarbersama/quadlet-makefiles-skills/issues/19)).

## Executive Summary & Recommended Invocation

Every claim below is verified against the MySQL 8.4 Reference Manual, MySQL 8.4 source code (`mysql/mysql-server` branch `8.4`), MariaDB Server source code (`MariaDB/server` branches `10.11` and `11.4`), `docker-library/mysql` `8.4`, and the existing `db-restore` implementations in `ptkaw/kunet-make`, `ptkwj/kanayafriends-make`, and `ptnia/azkiatours-make`.

### Canonical `mysqldump` 8.4 command (external TCP MySQL 8.4 or MariaDB)

Used by ephemeral MySQL 8.4 client containers (`docker.io/library/mysql@sha256:dda33f32f0a2dce4cdbf3ffc3ea4db2a99d8f3fa4f22ad41986995f5b9fa46e5`) with password passed via `MYSQL_PWD` in the container environment:

```bash
dump_args=(
    mysqldump
    --no-defaults
    --no-login-paths
    --protocol=TCP
    --host="$DB_HOST"
    --port="$DB_PORT"
    --user="$DB_USERNAME"
    --default-character-set=utf8mb4
    --single-transaction
    --quick
    --hex-blob
    --routines
    --events
    --triggers
    --no-tablespaces
    --set-gtid-purged=OFF
    --column-statistics=0
)
if [[ -n $MYSQL_ATTR_SSL_CA ]]; then
    dump_args+=(--ssl-mode=VERIFY_CA --ssl-ca="$MYSQL_ATTR_SSL_CA")
fi
exec "${dump_args[@]}" -- "$DB_DATABASE"
```

### Canonical `mysqldump` 8.4 command (managed local MySQL 8.4 over Unix socket)

Inside the managed MySQL 8.4 container (`azkiatours-make`), where `docker-library/mysql` configures `socket=/var/run/mysqld/mysqld.sock` in `/etc/my.cnf` and symlinks the RPM default `/var/lib/mysql/mysql.sock` to it:

```sh
MYSQL_PWD=$MYSQL_PASSWORD exec mysqldump \
    --no-defaults --no-login-paths \
    --protocol=SOCKET --socket=/var/run/mysqld/mysqld.sock \
    --user="$MYSQL_USER" \
    --default-character-set=utf8mb4 \
    --single-transaction --quick --hex-blob \
    --routines --events --triggers \
    --no-tablespaces --set-gtid-purged=OFF --column-statistics=0 \
    -- "$database"
```

*(Using `--user="$MYSQL_USER"` matches `db-restore`'s non-root account and fails early if foreign-definer routines exist; using `--user=root` with `MYSQL_PWD=$MYSQL_ROOT_PASSWORD` can export foreign-definer routines, though restoring them as `$MYSQL_USER` still fails unless foreign `DEFINER` clauses are adjusted. See [DEFINER Clauses](#definer-clauses-views-triggers-routines-and-events).)*

### Flag summary at a glance

| Flag / Argument | Status | Purpose |
| --- | --- | --- |
| `--no-defaults` | Required (must be 1st) | Ignores `/etc/my.cnf`, `/etc/mysql/conf.d/*`, `~/.my.cnf` so host/image defaults cannot alter dump semantics. |
| `--no-login-paths` | Required (must precede non-default options) | Ignores `.mylogin.cnf` (which `--no-defaults` alone still reads). |
| `--protocol=TCP` / `--protocol=SOCKET` | Required | Explicit transport matching `db-restore` (and `--socket=/var/run/mysqld/mysqld.sock` when combining `--no-defaults` with `--protocol=SOCKET` in `docker.io/library/mysql:8.4`). |
| `--default-character-set=utf8mb4` | Recommended (explicit) | Guarantees `utf8mb4` connection and `SET NAMES utf8mb4` header regardless of build defaults. |
| `--single-transaction` | Required | Consistent InnoDB snapshot without `LOCK TABLES` privilege; disables `--lock-tables` from `--opt`. |
| `--quick` | Explicit (included in `--opt`) | Streams rows instead of buffering entire tables in memory. |
| `--hex-blob` | Recommended | Hex-encodes `BINARY`/`VARBINARY`/`BLOB`/`BIT`/spatial values (`0x...`) for safe text round-trips. |
| `--routines` | Required | Exports stored procedures and functions (off by default). |
| `--events` | Required | Exports Event Scheduler events (off by default). |
| `--triggers` | Explicit (enabled by default) | Exports table triggers; explicit for self-documentation. |
| `--no-tablespaces` | Required | Skips `INFORMATION_SCHEMA.FILES`, eliminating the global `PROCESS` privilege requirement. |
| `--set-gtid-purged=OFF` | Required | Prevents `FLUSH TABLES WITH READ LOCK` (`RELOAD`/`FLUSH_TABLES`), `SET @@SESSION.SQL_LOG_BIN=0`, and `SET @@GLOBAL.GTID_PURGED=...`; clean no-op against MariaDB servers when using the MySQL 8.4 client. |
| `--column-statistics=0` | Required | Prevents `ERROR 1109` (`Unknown table 'COLUMN_STATISTICS'`) on MariaDB 11.x (and stderr warning on MariaDB 10.x) and suppresses MySQL histogram `ANALYZE TABLE` DDL. |
| `-- "$DB_DATABASE"` (no `--databases`) | Required | Dumps all objects in the single schema **without** `CREATE DATABASE` or `USE` statements, keeping the dump portable across schema names for `db-restore`. |
| `--ssl-mode=VERIFY_CA --ssl-ca=...` | Conditional | Added when `MYSQL_ATTR_SSL_CA` is set; exact parity with `db-restore`. |

---

## Existing Consumer Baseline (`db-restore` and Manual Backup Snippets)

### How `db-restore` connects and validates input

All three consumer repositories import uncompressed dumps into an **existing, verified-empty schema** using the non-root application account:

- **`ptkaw/kunet-make`** (`deployment/database-maintenance.sh`, `deployment/database.sh`):
  - Connects with `mysql --no-defaults --no-login-paths --protocol=TCP --host="$DB_HOST" --port="$DB_PORT" --user="$DB_USERNAME" --database="$DB_DATABASE" --batch --skip-column-names --raw --binary-mode --local-infile=0`, appending `--ssl-mode=VERIFY_CA --ssl-ca="$MYSQL_ATTR_SSL_CA"` when `MYSQL_ATTR_SSL_CA` is non-empty, and passing the password via `--env MYSQL_PWD`.
  - Validates the dump file on the host (`validate_database_dump`): must be a readable, **non-empty** (`-s`) regular file whose first 6 bytes do not match compressed archive magic headers (gzip, compress, bzip2, xz, zip, zstd, lz4, lzip, 7z, rar).
- **`ptkwj/kanayafriends-make`** (`deployment/database-maintenance.sh`, `deployment/database.sh`):
  - Identical `mysql` flags, TLS flags, `MYSQL_PWD` passing, and non-empty uncompressed dump validation.
- **`ptnia/azkiatours-make`** (`deployment/database-maintenance.sh`, `deployment/restore.sh`):
  - Runs the empty-schema check and `db-clean` as `root` over `--protocol=SOCKET` with `--default-character-set=utf8mb4 --binary-mode --batch --raw --skip-column-names`.
  - Runs `db-restore` as the **non-root app account** (`$MYSQL_USER`):
    ```sh
    MYSQL_PWD=$MYSQL_PASSWORD exec mysql --user="$MYSQL_USER" --protocol=SOCKET \
        --database="$database" --binary-mode --local-infile=0
    ```
  - Validates the dump file with `[[ -f ${SQL:-} && -r $SQL && -s $SQL ]]`.

### Compatibility of `mysql --binary-mode --local-infile=0` with `mysqldump` output

In MySQL 8.4 `client/mysql.cc` (lines 2030–2038) and the [MySQL 8.4 `mysql` Client Options manual](https://dev.mysql.com/doc/refman/8.4/en/mysql-command-options.html#option_mysql_binary-mode):

- `--binary-mode` disables `\r\n` -> `\n` translation, permits ASCII `\0`, and disables all `mysql` client commands **except `\C` and `DELIMITER`** in non-interactive mode.
- Because `DELIMITER` remains enabled under `--binary-mode`, the `DELIMITER ;;` / `DELIMITER ;` blocks emitted by `mysqldump --routines`, `--events`, and `--triggers` execute cleanly through `db-restore`.
- `--local-infile=0` disables `LOAD DATA LOCAL INFILE`, which `mysqldump` SQL output never emits.

### Gaps in existing README manual backup snippets

1. **`ptkaw/kunet-make/README.md`** (lines 253–256) already uses `--no-defaults --no-login-paths --protocol=TCP --single-transaction --routines --events --no-tablespaces --set-gtid-purged=OFF` and bare `-- "$db_name"`, **but omits `--column-statistics=0`** (which fails against MariaDB 11.x and warns against MariaDB 10.x), `--hex-blob`, and explicit `--default-character-set=utf8mb4`.
2. **`ptnia/azkiatours-make/README.md`** (lines 134–137) passes **`--databases "$MYSQL_DATABASE"`**, which embeds `CREATE DATABASE /*!32312 IF NOT EXISTS*/ \`azkiatours\` ...;` and `USE \`azkiatours\`;` in the dump (breaking restores into differently named schemas or under restricted accounts). It also omits `--no-defaults --no-login-paths`, `--column-statistics=0`, `--hex-blob`, and `--default-character-set=utf8mb4`, and runs as `--user=root`.
3. **`ptkwj/kanayafriends-make/README.md`** currently has no manual backup snippet.

---

## Single-Schema Selection: Bare `-- "$db_name"` vs `--databases`

In MySQL 8.4 `client/mysqldump.cc`:

- `main()` (lines 6553–6562) checks `if (argc > 1 && !opt_databases)` for table-subset mode; when a **single bare database name** is passed (`argc == 1`, `!opt_databases`), it takes the `else` branch and calls `dump_databases(argv)` -> `dump_all_tables_in_db(*db)`, dumping all tables, views, triggers, events, and routines in that schema.
- `init_dumping()` (lines 4985–5003) emits `CREATE DATABASE` (via `init_dumping_tables()`, unless `--no-create-db` is set) and `USE \`db\`;` **only when `opt_databases || opt_alldbs` is true**:
  ```cpp
  if (opt_databases || opt_alldbs) {
      ...
      init_func(qdatabase);
      fprintf(md_result_file, "\nUSE %s;\n", qdatabase);
  }
  ```
- See also [MySQL 8.4 `mysqldump` — `--databases`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_databases) and [`--no-create-db`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_no-create-db).

### Why bare `-- "$db_name"` is required for `db-restore` round-trips

1. **No `CREATE DATABASE` or `USE` statements**: `db-restore` already connects with `--database="$DB_DATABASE"` and expects dumps that stay within the selected schema (preserving the target schema's charset, collation, and grants).
2. **Schema-name portability**: A dump taken from schema `prod_app` restores cleanly into `staging_app` or a disposable verification schema. With `--databases`, even adding `--no-create-db` still emits `USE \`prod_app\`;`, which either fails with `ERROR 1044 (42000): Access denied` or silently writes into `prod_app` if the user has access to both schemas!
3. **Option terminator `--`**: `mysqldump` enables `my_getopt_use_args_separator = true` (`client/mysqldump.cc:1183`), so passing `-- "$db_name"` prevents any schema name starting with `-` from being parsed as a flag.

### Caveat: `ALTER DATABASE` collation switches for stored programs

When dumping a trigger (`mysqldump.cc:3725`), event (`mysqldump.cc:2647`), or routine (`mysqldump.cc:2851`), `switch_db_collation()` (`mysqldump.cc:1414–1453`) compares the stored program's recorded `Database Collation` against the schema's current default collation. If they differ, `mysqldump` emits:

```sql
ALTER DATABASE `source_db` CHARACTER SET ... COLLATE ... ;
```

before creating the object and restores it afterward. As noted in the [MySQL 8.4 `mysqldump` manual](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html), reloading such a dump requires the `ALTER` privilege on `source_db` (and references `source_db` by name). This only occurs when a schema's default collation was altered after creating a routine, event, or trigger.

---

## Flag-by-Flag Primary-Source Analysis

### `--no-defaults` and `--no-login-paths`

- **Primary sources**: [MySQL 8.4 Option Files](https://dev.mysql.com/doc/refman/8.4/en/option-files.html); `mysys/my_default.cc` lines 42–52.
- Both options are handled by `load_defaults()` and **must appear first** on the command line.
- Crucially, `--no-defaults` alone skips `/etc/my.cnf`, `/etc/mysql/conf.d/*`, and `~/.my.cnf`, **but still reads `~/.mylogin.cnf`** (`my_default.cc:44–45`: *"no options are read, except for the ones provided in the login file"*). Pairing `--no-defaults --no-login-paths` disables all option and login-path files.
- **Socket-path detail for managed MySQL (`docker.io/library/mysql:8.4`)**:
  - In `docker-library/mysql` (`8.4/Dockerfile.oracle`, lines 76–81), the Oracle RPM compiles the default socket path as `/var/lib/mysql/mysql.sock`, and the Dockerfile rewrites `/etc/my.cnf` to `socket=/var/run/mysqld/mysqld.sock` under `[mysqld]` and `[client]`.
  - During startup, `docker-entrypoint.sh` (`mysql_socket_fix()`, lines 109–119) also creates a symlink `/var/lib/mysql/mysql.sock -> /var/run/mysqld/mysqld.sock`.
  - When combining `--no-defaults --no-login-paths` with `--protocol=SOCKET` inside the managed container, pass `--socket=/var/run/mysqld/mysqld.sock` explicitly so the command does not depend on `/etc/my.cnf` or the entrypoint symlink.

### `--single-transaction`

- **Primary sources**: [MySQL 8.4 `mysqldump` — `--single-transaction`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_single-transaction); `client/mysqldump.cc` lines 1237, 5059–5122, 5641–5672.
- Executes `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` and `START TRANSACTION /*!40100 WITH CONSISTENT SNAPSHOT */`, and automatically sets `lock_tables = false` (`mysqldump.cc:1237`), overriding `--lock-tables` (from `--opt`).
- Consequently, the dumping account **does not need the `LOCK TABLES` privilege** (nor does `dump_routines_for_db()` attempt `LOCK TABLES mysql.proc READ`, `mysqldump.cc:2784`).
- Uses `SAVEPOINT sp` / `ROLLBACK TO SAVEPOINT sp` / `RELEASE SAVEPOINT sp` around each table (`mysqldump.cc:5059–5122`) to release metadata locks incrementally.
- Consistency applies to transactional storage engines (InnoDB); concurrent DDL (`ALTER TABLE`, `DROP TABLE`, `RENAME TABLE`, `TRUNCATE TABLE`) during an active dump can cause failure or inconsistency—reinforcing the deployment contract default of stopped workloads unless `UNSAFE=1` is explicitly set.
- **Interaction with GTID**: Without `--set-gtid-purged=OFF`, when the server has `gtid_mode != OFF`, `mysqldump` executes `FLUSH /*!40101 LOCAL */ TABLES` and `FLUSH /*!40101 LOCAL */ TABLES WITH READ LOCK` before starting the transaction (`mysqldump.cc:6476–6484`, `5594–5599`), which fails for non-root users lacking `RELOAD` or `FLUSH_TABLES`. Setting `--set-gtid-purged=OFF` completely bypasses `do_flush_tables_read_lock()`.

### `--routines`, `--events`, and `--triggers`

- **Primary sources**: [MySQL 8.4 `mysqldump` — `--routines`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_routines), [`--events`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_events), [`--triggers`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_triggers); `client/mysqldump.cc` lines 2567–2700, 2752–2916, 3771–3860, 6007–6037, 6465–6470.
- **`--routines`** (`-R`, off by default): runs `SHOW FUNCTION STATUS WHERE Db = '...'`, `SHOW PROCEDURE STATUS WHERE Db = '...'`, and `SHOW CREATE FUNCTION/PROCEDURE ...`. Must be passed explicitly in MySQL 8.4 because `mysql.proc` no longer exists (definitions live in the data dictionary).
- **`--events`** (`-E`, off by default): runs `SHOW EVENTS` and `SHOW CREATE EVENT ...`.
- **`--triggers`** (enabled by default): runs `SHOW TRIGGERS LIKE ...` and `SHOW CREATE TRIGGER ...` for each table. Passing `--triggers` explicitly is harmless and documents the contract.
- **MariaDB 11.x stderr warning with `--events`** (`mysqldump.cc:6007–6037, 6465–6470`):
  - When `--events` is enabled and `mysql_get_server_version(mysql) >= 80200` (`FIRST_SOURCE_COMMAND_VERSION`), MySQL 8.4 `mysqldump` runs:
    ```sql
    SET @@SESSION.terminology_use_previous = NONE
    ```
  - On **MariaDB 10.11** (which prefixes its handshake version with `5.5.5-`, parsed as `50505 < 80200`), this query is skipped.
  - On **MariaDB 11.x (including 11.4 LTS)** (where `5.5.5-` was removed, so the version parses as `1104xx >= 80200`), MariaDB rejects the unknown system variable. `mysqldump` treats this as **non-fatal**, prints ` Warning: Could not set terminology mode for outputting events. ` to **`stderr`**, and continues dumping normally with exit code `0`.
  - **Contract implication**: `db-export` MUST redirect only `stdout` to the output SQL file (never `2>&1`) and treat exit status `0` as success even if `stderr` contains non-fatal client warnings.

### `--no-tablespaces`

- **Primary sources**: [MySQL 8.4 `mysqldump` overview & `--no-tablespaces`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_no-tablespaces); [Privileges Provided by MySQL — `PROCESS`](https://dev.mysql.com/doc/refman/8.4/en/privileges-provided.html#priv_process); `client/mysqldump.cc` lines 4562–4651, 6555–6560.
- Without `--no-tablespaces`, `mysqldump` calls `dump_tablespaces_for_databases()`, which queries `INFORMATION_SCHEMA.FILES`.
- Since MySQL 8.0.21 (and in MySQL 8.4), querying `INFORMATION_SCHEMA.FILES` requires the global `PROCESS` privilege. Without `--no-tablespaces`, a non-root app user fails with:
  ```text
  mysqldump: Error: 'Access denied; you need (at least one of) the PROCESS privilege(s) for this operation' when trying to dump tablespaces
  ```
- `--no-tablespaces` skips `INFORMATION_SCHEMA.FILES` completely; none of the Laravel schemas use NDB `CREATE TABLESPACE` / `CREATE LOGFILE GROUP` statements.

### `--set-gtid-purged=OFF` (MySQL 8.4 vs MariaDB Behavior)

- **Primary sources**: [MySQL 8.4 `mysqldump` — `--set-gtid-purged`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_set-gtid-purged); `client/mysqldump.cc` lines 5951–5972, 6053–6178, 6474–6484.
- Default value is `AUTO`.
- **Against MySQL 8.4 with `gtid_mode=ON`**:
  - Leaving the default `AUTO` causes two fatal failures for non-root round-trips:
    1. **At dump time**: triggers `FLUSH TABLES WITH READ LOCK` (`mysqldump.cc:6476–6484`), failing without `RELOAD` or `FLUSH_TABLES`.
    2. **At restore time**: emits `SET @@SESSION.SQL_LOG_BIN= 0;` (`mysqldump.cc:6058–6059`) and `SET @@GLOBAL.GTID_PURGED=/*!80000 '+'*/ '...';` (`mysqldump.cc:6100–6114`), both of which fail for a non-root restoring account (requiring `SESSION_VARIABLES_ADMIN`/`SUPER` and `SYSTEM_VARIABLES_ADMIN`/`SUPER`, and also failing on MariaDB targets or MySQL servers with conflicting GTID state).
  - Setting `--set-gtid-purged=OFF` prevents both the `FLUSH TABLES WITH READ LOCK` and the `SQL_LOG_BIN` / `GTID_PURGED` statements.
- **Against MariaDB servers using the MySQL 8.4 `mysqldump` client**:
  - `get_gtid_mode()` runs `SHOW VARIABLES LIKE 'gtid_mode'` (`mysqldump.cc:5958`), which returns 0 rows on MariaDB (`false`).
  - `process_set_gtid_purged()` returns `false` immediately when `opt_set_gtid_purged_mode == SET_GTID_PURGED_OFF` (`mysqldump.cc:6135–6136`).
  - Therefore `--set-gtid-purged=OFF` is **100% safe and a clean no-op when the pinned MySQL 8.4 `mysqldump` client connects to a MariaDB server**.
  - *(Note: the well-known `unknown variable 'set-gtid-purged=OFF'` error occurs only when running MariaDB's own `mariadb-dump` binary, not when using the pinned MySQL 8.4 client image.)*

### `--column-statistics=0` (MySQL 8.4 Doc Mismatch & MariaDB 10.x vs 11.x)

- **Primary sources**: `mysql/mysql-server` `8.4` `client/mysqldump.cc` lines 108, 297–301, 3863–3905, 6526–6531 and `sql-common/client.cc` lines 9292–9307; `MariaDB/server` `10.11` `include/mysql_com.h:63` and `sql/sql_acl.cc:13846–13849`; `MariaDB/server` `11.4` `sql/sql_acl.cc:13834`; [MySQL 8.4 `mysqldump` — `--column-statistics`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_column-statistics).
- **Important MySQL 8.4 documentation bug**: The MySQL 8.4 Reference Manual option table states `Default Value: OFF`, **but `client/mysqldump.cc:300` actually sets `def_value = 1` (enabled by default!)**:
  ```cpp
  {"column-statistics", 0,
   "Add an ANALYZE TABLE statement to regenerate any existing column statistics.",
   &column_statistics, &column_statistics, nullptr, GET_BOOL, NO_ARG, 1, 0, 0,
   nullptr, 0, nullptr},
  ```
- At runtime (`mysqldump.cc:6526–6531`), `mysqldump` disables column statistics only if `mysql_get_server_version(mysql) < 80002` (`FIRST_COLUMN_STATISTICS_VERSION`), where `mysql_get_server_version()` (`sql-common/client.cc:9292–9307`) parses the first three integers of the server's handshake version string:
  - **MariaDB 10.11 LTS (and earlier 10.x)**: `sql/sql_acl.cc:13849` prepends `RPL_VERSION_HACK` (`"5.5.5-"`) unless a custom `--version` is configured. MySQL 8.4 parses `5.5.5-10.11.x-MariaDB` as `50505 < 80002`, auto-disables `column_statistics`, and writes `-- Warning: column statistics not supported by the server.` to `stderr`.
  - **MariaDB 11.x (including 11.4 LTS)** (and MariaDB 10.x configured with a custom `version` string): MariaDB 11.0+ **removed `RPL_VERSION_HACK`** (`11.4/sql/sql_acl.cc:13834` sends `server_version` directly, e.g., `11.4.x-MariaDB`). MySQL 8.4 parses `1104xx >= 80002`, keeps `column_statistics = true`, runs `SELECT COLUMN_NAME, JSON_EXTRACT(HISTOGRAM, ...) FROM information_schema.COLUMN_STATISTICS ...` (`mysqldump.cc:3893–3901`), and **hard-fails** with:
    ```text
    mysqldump: Couldn't execute 'SELECT COLUMN_NAME, JSON_EXTRACT(HISTOGRAM, ...) FROM information_schema.COLUMN_STATISTICS ...': Unknown table 'COLUMN_STATISTICS' in information_schema (1109)
    ```
  - **MySQL 8.4 servers**: disabling column statistics also avoids emitting MySQL-specific `ANALYZE TABLE ... UPDATE HISTOGRAM` statements that are slow on large restores and invalid if loaded onto MariaDB.
- Passing `--column-statistics=0` unconditionally eliminates both the MariaDB 11.x hard failure and the MariaDB 10.x stderr warning.

### `--default-character-set=utf8mb4`, `--hex-blob`, `--quick`, and `--opt`

- **Primary sources**: [MySQL 8.4 `mysqldump` — `--opt`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_opt), [`--quick`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_quick), [`--hex-blob`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_hex-blob), [`--default-character-set`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html#option_mysqldump_default-character-set); `client/mysqldump.cc` lines 4232, 6430.
- **`--opt`** (enabled by default): shorthand for `--add-drop-table --add-locks --create-options --disable-keys --extended-insert --lock-tables --quick --set-charset`. (`--single-transaction` overrides `--lock-tables`, leaving the rest active.)
- **`--quick`**: already enabled by `--opt`; streams rows row-by-row from the server instead of buffering an entire table in client RAM. Passing it explicitly is safe and self-documenting.
- **`--default-character-set=utf8mb4`**: MySQL 8.4 defaults to `utf8mb4` (per the prose of `#option_mysqldump_default-character-set`, despite its legacy summary table listing `utf8`). Passing `--default-character-set=utf8mb4` explicitly guarantees `SET NAMES utf8mb4` in the dump header and matches `azkiatours-make`'s `admin()` helper.
- **`--hex-blob`**: **off by default**. Dumps `BINARY`, `VARBINARY`, `BLOB` types, `BIT`, spatial types, and `BINARY`-charset strings as `0x...` hex literals rather than escaped raw bytes. Strongly recommended for reliable, encoding-safe round-trips (including through `mysql --binary-mode`).
- **Restore-side note on `--add-locks` (part of `--opt`)**: `mysqldump` emits `LOCK TABLES \`t\` WRITE; ... UNLOCK TABLES;` around each table's `INSERT` statements (`mysqldump.cc:4232`). The restoring account therefore needs schema-level `LOCK TABLES` on `db.*` (included in `GRANT ALL ON db.*`). If an external provider ever denies `LOCK TABLES` even on the app schema, `--skip-add-locks` omits those wrappers.

---

## `DEFINER` Clauses (Views, Triggers, Routines, and Events)

- **Primary sources**: `mysql/mysql-server` `8.4` `client/mysqldump.cc` lines 1545–1610, 2677–2683, 6263–6354; [MySQL 8.4 Stored Object Access Control](https://dev.mysql.com/doc/refman/8.4/en/stored-objects-security.html); [MySQL 8.4 Privileges — `SET_ANY_DEFINER` / `ALLOW_NONEXISTENT_DEFINER`](https://dev.mysql.com/doc/refman/8.4/en/privileges-provided.html#priv_set-any-definer); `MariaDB/server` `10.11` & `11.4` `sql/sql_parse.cc:2857–2943` and `sql/privilege.h:62,240–241,306,317`.

### 1. MySQL 8.4 `mysqldump` has no native flag to strip or rewrite `DEFINER`

Searching the entire `client/mysqldump.cc` option table confirms MySQL 8.4 `mysqldump` provides **no** `--skip-definer`, `--no-definer`, or `--set-definer` option. Instead, `cover_definer_clause()` (`mysqldump.cc:1570–1610`) and `get_view_structure()` (`mysqldump.cc:6324–6354`) only wrap the server's `DEFINER` clause in versioned executable comments (`/*!50013 DEFINER=... */`, `/*!50017 DEFINER=... */`, `/*!50020 DEFINER=... */`), which both MySQL 8.4 and MariaDB execute unconditionally.

### 2. What determines the `DEFINER` in the dump (dumping as `root` vs app user)

- The `DEFINER` emitted by `mysqldump` is the account **stored on the object in the server** (typically the account that executed `CREATE VIEW/TRIGGER/PROCEDURE/FUNCTION/EVENT`), **not** the account running `mysqldump`.
- Dumping as `root` does **not** rewrite existing app-owned objects to `DEFINER='root'@'localhost'`.
- However, dumping as the **non-root app user** (`$MYSQL_USER` / `$DB_USERNAME`) has an operational advantage over dumping as `root`: if someone created a stored routine as `root` (or another user) without granting `SHOW_ROUTINE` / `SHOW CREATE ROUTINE`, `mysqldump --routines` as the app user fails loudly at **export time** instead of producing a dump that only fails later during `db-restore`.

### 3. When `db-restore` (as non-root app user) succeeds vs fails

- **Succeeds**: Every view, trigger, routine, and event has a `DEFINER` matching the restoring account's exact `CURRENT_USER()` (`'user'@'host'`). Both MySQL 8.4 (`stored-objects-security.html`) and MariaDB (`sql_parse.cc:2923`) allow any user to specify their own effective `'user'@'host'` as `DEFINER` without special privileges.
- **Fails (foreign `DEFINER`)**: Any object whose `DEFINER` differs from the restoring account's `CURRENT_USER()`—including same username with a different host (e.g., `'kunet'@'10.0.0.5'` restored as `'kunet'@'10.0.0.9'` or `'kunet'@'%'`), or objects created by `'root'@'localhost'` restored as `$MYSQL_USER`:
  - **MySQL 8.4**: requires the dynamic global privilege **`SET_ANY_DEFINER`** (which replaced deprecated `SET_USER_ID` / `SUPER` in MySQL 8.2/8.4), plus **`ALLOW_NONEXISTENT_DEFINER`** if the named definer account does not exist on the target server (and `SYSTEM_USER` if naming an account with `SYSTEM_USER`, such as `root`). Without these, restore fails with `ERROR 1227 (42000): Access denied`.
  - **MariaDB 10.11 LTS**: `PRIV_DEFINER_CLAUSE = SET_USER_ACL | SUPER_ACL` (`10.11/sql/privilege.h:306`) — requires global **`SET USER`** (added in 10.5.2) or `SUPER`.
  - **MariaDB 11.4 LTS (11.0+)**: `PRIV_DEFINER_CLAUSE = SET_USER_ACL` (`11.4/sql/privilege.h:240–241, 317`) — requires global **`SET USER`** (`SUPER` no longer implies `SET USER` as of MariaDB 11.0).

### 4. Design implication for `db-export`

Because MySQL 8.4 `mysqldump` cannot strip `DEFINER` natively, and naive stream filters (`sed 's/DEFINER=[^*]*\*/\*/g'`) risk corrupting literal SQL strings inside `INSERT` rows (for example, application audit logs, migration SQL, or documentation stored in text columns), **`db-export` should emit unmodified `mysqldump` output** and preserve the existing operator contract (documented in `kunet-make/README.md` and `azkiatours-make/README.md`): objects created by the application account round-trip back to the same account cleanly, while cross-account / foreign-`DEFINER` dumps must be adjusted before import (or inspected via `SELECT DISTINCT DEFINER FROM information_schema.{VIEWS,TRIGGERS,ROUTINES,EVENTS}`).

---

## Minimum Server Privileges Matrix (MySQL 8.4 vs MariaDB)

### Export privileges (`mysqldump` with recommended flags)

| Object / Operation | MySQL 8.4 | MariaDB 10.11 LTS (< 11.3) | MariaDB 11.4 LTS (>= 11.3) | Primary Source |
| --- | --- | --- | --- | --- |
| Tables & data (`--single-transaction`) | `SELECT` on `db.*` | `SELECT` on `db.*` | `SELECT` on `db.*` | [MySQL 8.4 `mysqldump`](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html) |
| Views | `SELECT`, `SHOW VIEW` on `db.*` | `SELECT`, `SHOW VIEW` on `db.*` | `SELECT`, `SHOW VIEW` on `db.*` | [SHOW CREATE VIEW](https://dev.mysql.com/doc/refman/8.4/en/show-create-view.html); `MariaDB/server/11.4/sql/sql_view.cc:1608–1620` |
| Triggers (`--triggers`) | `TRIGGER` on `db.*` | `TRIGGER` on `db.*` | `TRIGGER` on `db.*` | [SHOW CREATE TRIGGER](https://dev.mysql.com/doc/refman/8.4/en/show-create-trigger.html); `MariaDB/server/11.4/sql/sql_trigger.cc:556` |
| Events (`--events`) | `EVENT` on `db.*` | `EVENT` on `db.*` | `EVENT` on `db.*` | [SHOW CREATE EVENT](https://dev.mysql.com/doc/refman/8.4/en/show-create-event.html); `MariaDB/server/11.4/sql/events.cc:779` |
| Routines (`--routines`) — **no routines, or account is `DEFINER` of all routines** | Schema-scoped only (`EXECUTE` / `CREATE ROUTINE` / `ALTER ROUTINE` on `db.*`, or being `DEFINER`) | Schema-scoped only (`EXECUTE` / `CREATE ROUTINE` / `ALTER ROUTINE` on `db.*`, or being `DEFINER`) | Schema-scoped only (`EXECUTE` / `CREATE ROUTINE` / `ALTER ROUTINE` on `db.*`, or being `DEFINER`) | [SHOW CREATE PROCEDURE](https://dev.mysql.com/doc/refman/8.4/en/show-create-procedure.html); `MariaDB/server/10.11/sql/sp_head.cc:3090–3091`; `11.4/sql/sp_head.cc:3010–3011` |
| Routines (`--routines`) — **routines with a different `DEFINER`** | Global **`SHOW_ROUTINE`** (`GRANT SHOW_ROUTINE ON *.*`; preferred over global `SELECT ON *.*`) | **`SELECT` on `mysql.proc`** (`GRANT SELECT ON mysql.proc`) | Schema-scoped **`SHOW CREATE ROUTINE`** (`GRANT SHOW CREATE ROUTINE ON db.*`) or `SELECT ON mysql.proc` | [`SHOW_ROUTINE`](https://dev.mysql.com/doc/refman/8.4/en/privileges-provided.html#priv_show-routine); `mysqldump.cc:2822–2835`; `MariaDB/server/10.11/sql/sp_head.cc:3078–3103`; `11.4/sql/sp_head.cc:2995–3023`; `11.4/sql/privilege.h:71,284` |
| `LOCK TABLES` | **Not required** (`--single-transaction`) | **Not required** (`--single-transaction`) | **Not required** (`--single-transaction`) | `mysqldump.cc:1237` |
| `PROCESS` | **Not required** (`--no-tablespaces`) | **Not required** (`--no-tablespaces`) | **Not required** (`--no-tablespaces`) | `mysqldump.cc:6555–6560` |
| `RELOAD` / `FLUSH_TABLES` | **Not required** (`--set-gtid-purged=OFF`) | **Not required** (`--set-gtid-purged=OFF`) | **Not required** (`--set-gtid-purged=OFF`) | `mysqldump.cc:6476–6484` |

### Why foreign-definer routines fail silently into `NULL` and abort `mysqldump`

When an account has `EXECUTE`, `CREATE ROUTINE`, or `ALTER ROUTINE` on `db.*` but is **not** the routine's `DEFINER` and lacks the read-body privilege (`SHOW_ROUTINE` on MySQL 8.4, `SHOW CREATE ROUTINE` on MariaDB 11.3+, or `SELECT ON mysql.proc` on MariaDB), `SHOW CREATE PROCEDURE` / `SHOW CREATE FUNCTION` succeeds with `NULL` in column 3 (`Create Procedure` / `Create Function`). `mysqldump` explicitly detects `row[2] == nullptr` (`client/mysqldump.cc:2822–2835`) and aborts with:

```text
<user> has insufficient privileges to SHOW CREATE PROCEDURE `...`!
```

### Managed MySQL (`docker-library/mysql:8.4`) default grants

`docker-library/mysql` (`8.4/docker-entrypoint.sh:321`) creates the app user with:

```sql
GRANT ALL ON `<MYSQL_DATABASE>`.* TO '$MYSQL_USER'@'%';
```

This grants every schema-level privilege (`SELECT`, `INSERT`, `UPDATE`, `DELETE`, `CREATE`, `DROP`, `REFERENCES`, `INDEX`, `ALTER`, `CREATE TEMPORARY TABLES`, `LOCK TABLES`, `EXECUTE`, `CREATE VIEW`, `SHOW VIEW`, `CREATE ROUTINE`, `ALTER ROUTINE`, `EVENT`, `TRIGGER`) and **zero global privileges**. Thus `$MYSQL_USER` satisfies 100% of export and restore privileges out of the box when all stored objects are owned by `$MYSQL_USER`.

### Restore-side privilege symmetry (`db-restore`)

To reload the dump produced by these flags as the non-root app user, the account needs schema-level privileges on `db.*`:

- `CREATE`, `DROP`, `INSERT`, `INDEX`, `REFERENCES`, `ALTER` (required for `ALTER TABLE` and any `ALTER DATABASE` collation switch), `LOCK TABLES` (required by `--add-locks` from `--opt`, which emits `LOCK TABLES \`t\` WRITE;`), `CREATE VIEW`, `SHOW VIEW`, `TRIGGER`, `CREATE ROUTINE`, `ALTER ROUTINE`, `EXECUTE`, `EVENT`, plus `SELECT` (for `db-restore` empty-check / `db-clean` discovery).

---

## Empty Schema Behavior

Tracing `client/mysqldump.cc` when the target schema has zero tables, views, triggers, routines, and events:

1. `write_header()` (`lines 910–965`) writes the `-- MySQL dump ...` banner and session save/configure statements (`@OLD_CHARACTER_SET_*`, `SET NAMES utf8mb4`, `TIME_ZONE='+00:00'`, `UNIQUE_CHECKS=0`, `FOREIGN_KEY_CHECKS=0`, `SQL_MODE='NO_AUTO_VALUE_ON_ZERO'`, `SQL_NOTES=0`).
2. `dump_all_tables_in_db()` (`lines 5014–5161`): `getTableName(0)` returns `nullptr`; `dump_events_for_db()` writes `-- Dumping events for database '...'` (`lines 2588–2589`); `dump_routines_for_db()` writes `-- Dumping routines for database '...'` (`lines 2775–2777`).
3. `write_footer()` (`lines 967–1004`) restores the saved session variables (`TIME_ZONE`, `SQL_MODE`, `FOREIGN_KEY_CHECKS`, `UNIQUE_CHECKS`, `CHARACTER_SET_*`, `SQL_NOTES`) and writes `-- Dump completed on ...`.

### Round-trip result

- `mysqldump` exits `0` and produces a **non-empty (~1.2–1.5 KB) valid uncompressed SQL file**.
- It passes `db-restore`'s non-empty file validation (`[[ -s $path ]]` in all three consumer repos) and uncompressed magic-byte check.
- Feeding it into `db-restore` succeeds with exit status `0` and leaves the schema empty.
- **Do NOT pass `--compact`**: `--compact` suppresses both `write_header()` and `write_footer()` (`mysqldump.cc:910, 971`), which would yield a 0-byte dump on an empty schema and fail `db-restore`'s `-s` check.

---

## TLS / SSL Flags and Credential Passing (`MYSQL_PWD`)

### TLS / SSL (`--ssl-mode`, `--ssl-ca`)

- **Primary source**: [MySQL 8.4 Command Options for Connecting to the Server — `--ssl-mode`](https://dev.mysql.com/doc/refman/8.4/en/connection-options.html#option_general_ssl-mode).
- MySQL 8.4 clients default to `--ssl-mode=PREFERRED` (encrypted TCP if supported by the server; unencrypted on Unix sockets).
- When `MYSQL_ATTR_SSL_CA` is configured (in `kunet-make` and `kanayafriends-make`, resolved from the PHP environment and bind-mounted into the ephemeral client container), pass:
  ```bash
  --ssl-mode=VERIFY_CA --ssl-ca="$MYSQL_ATTR_SSL_CA"
  ```
  This matches `deployment/database-maintenance.sh` verbatim (`VERIFY_CA` requires TLS and verifies the server certificate chain against the configured CA file).
- Over local Unix socket (`--protocol=SOCKET` in `azkiatours-make`), TLS is unnecessary and not used by `PREFERRED`.

### Credential passing (`MYSQL_PWD`)

- **Primary sources**: [MySQL 8.4 Environment Variables — `MYSQL_PWD`](https://dev.mysql.com/doc/refman/8.4/en/environment-variables.html); `sql-common/client.cc:6430`.
- When no `-p`/`--password` argument is supplied, MySQL 8.4 clients read `getenv("MYSQL_PWD")` without emitting a CLI password warning to `stderr`.
- Passing `MYSQL_PWD` into an isolated single-tenant rootless Podman container via `--env MYSQL_PWD` (inheriting the variable from the shell environment rather than passing `--env MYSQL_PWD=value` in `argv`, matching `kunet-make/deployment/database.sh:234–237` and `kanayafriends-make/deployment/database.sh:257–261`) or from inside the managed container (`MYSQL_PWD=$MYSQL_PASSWORD exec mysqldump ...`, matching `azkiatours-make/deployment/database-maintenance.sh:34`) keeps passwords out of host `argv`/`ps` listings and avoids temporary password files on disk.

---

## Primary Sources

1. **MySQL 8.4 Reference Manual**:
   - [`mysqldump` — A Database Backup Program](https://dev.mysql.com/doc/refman/8.4/en/mysqldump.html)
   - [Privileges Provided by MySQL](https://dev.mysql.com/doc/refman/8.4/en/privileges-provided.html) (`PROCESS`, `FLUSH_TABLES`, `SHOW_ROUTINE`, `SET_ANY_DEFINER`, `ALLOW_NONEXISTENT_DEFINER`)
   - [Stored Object Access Control](https://dev.mysql.com/doc/refman/8.4/en/stored-objects-security.html)
   - [SHOW CREATE PROCEDURE](https://dev.mysql.com/doc/refman/8.4/en/show-create-procedure.html), [SHOW CREATE EVENT](https://dev.mysql.com/doc/refman/8.4/en/show-create-event.html), [SHOW CREATE TRIGGER](https://dev.mysql.com/doc/refman/8.4/en/show-create-trigger.html), [SHOW CREATE VIEW](https://dev.mysql.com/doc/refman/8.4/en/show-create-view.html)
   - [Command Options for Connecting to the Server](https://dev.mysql.com/doc/refman/8.4/en/connection-options.html) (`--ssl-mode`, `--ssl-ca`)
   - [Using Option Files](https://dev.mysql.com/doc/refman/8.4/en/option-files.html) (`--no-defaults`, `--no-login-paths`)
   - [Environment Variables](https://dev.mysql.com/doc/refman/8.4/en/environment-variables.html) (`MYSQL_PWD`)
   - [`mysql` Client Options](https://dev.mysql.com/doc/refman/8.4/en/mysql-command-options.html) (`--binary-mode`, `--local-infile`)
2. **MySQL 8.4 Server Source Code (`mysql/mysql-server`, branch `8.4`)**:
   - `client/mysqldump.cc` (options, `cover_definer_clause`, `switch_db_collation`, `dump_events_for_db`, `dump_routines_for_db`, `dump_triggers_for_table`, `dump_column_statistics_for_table`, `dump_tablespaces`, `init_dumping`, `dump_all_tables_in_db`, `start_transaction`, `do_flush_tables_read_lock`, `get_gtid_mode`, `set_terminology_use_previous_session_value`, `process_set_gtid_purged`, `get_view_structure`, `main`)
   - `client/mysql.cc` (`--binary-mode` handling of `DELIMITER`)
   - `sql-common/client.cc` (`mysql_get_server_version`, `MYSQL_PWD`)
   - `mysys/my_default.cc` (`--no-defaults`, `--no-login-paths`)
3. **MariaDB Server Source Code (`MariaDB/server`, branches `10.11` and `11.4`)**:
   - `sql/sp_head.cc` (`check_show_routine_access`, `sp_head::show_create_routine`)
   - `sql/privilege.h` (`SET_USER_ACL`, `SHOW_CREATE_ROUTINE_ACL`, `PRIV_DEFINER_CLAUSE`, `DB_ACLS`)
   - `sql/sql_parse.cc` (`sp_process_definer`)
   - `sql/sql_acl.cc` & `include/mysql_com.h` (`send_server_handshake_packet`, `RPL_VERSION_HACK` present in `10.11` vs removed in `11.4`)
   - `sql/events.cc`, `sql/sql_trigger.cc`, `sql/sql_view.cc`
4. **Official MySQL 8.4 Container Image (`docker-library/mysql`, `8.4`)**:
   - `8.4/Dockerfile.oracle` (`/etc/my.cnf` socket rewrite to `/var/run/mysqld/mysqld.sock`)
   - `8.4/docker-entrypoint.sh` (`mysql_socket_fix`, `GRANT ALL ON \`<MYSQL_DATABASE>\`.* TO '$MYSQL_USER'@'%'`)
5. **Consumer Deployment Repositories**:
   - `ptkaw/kunet-make`: `deployment/database-maintenance.sh`, `deployment/database.sh`, `README.md`
   - `ptkwj/kanayafriends-make`: `deployment/database-maintenance.sh`, `deployment/database.sh`, `README.md`
   - `ptnia/azkiatours-make`: `deployment/database-maintenance.sh`, `deployment/restore.sh`, `README.md`
