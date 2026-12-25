# Quadlet Makefiles

Use the [`quadlet-makefiles` skill](quadlet-makefiles/SKILL.md) to author, review or
operate a standalone Makefile in a dedicated `<app>-make` deployment repository.
It builds commit-tagged releases from a managed application checkout and registers
them on a deployment host with rootless Podman and user systemd Quadlet. The
[glossary](GLOSSARY.md) defines the deployment vocabulary.

## Install and operate

Give your agent the application repository, any existing deployment repository and the
release branch. Follow the deployment README to prepare the deployment host. For a
new deployment, provision the runtime env file outside both repositories at
`${XDG_CONFIG_HOME:-$HOME/.config}/<app>/.env` with mode `0600`. On an existing host,
keep the active `EnvironmentFile=` path. Both `make install` and `make rebuild` require
the deployment user to own and be able to read the file, with no group or other
permissions. Mode `0400` also works.

For a Laravel deployment with a database migration, run the following as the deployment
user after exporting the database (such as with `make db-export` where available). Use
`vapor` or `app` for stacks that expose those dispatchers.

```sh
cd parcel-make
make install
make artisan CMD='migrate'
make start
make probe
make status
make members
```

By default, install requires a stopped deployment and leaves it stopped. A single
container uses its Quadlet-generated service as the entry unit. A group uses a native
target, including when several deployment members share one image. Startup verifies the
selected release's image IDs and effective Quadlet settings. `make probe` checks
application readiness independently.

`make status` reports on the entry unit. `make members` lists deployment members,
including stopped units, and displays the registered image and observed image ID side by
side. `make logs` and `make reset-failed` scope their work to all deployment members.
`make enable` and `make disable` change startup policy and preserve runtime state. `make
config` displays the installed definitions and drop-ins with inline credentials redacted
and leaves runtime env files unopened. Run `make help` to see the available targets and
options.

## Run multiple deployment instances

Omit `AS` for the existing default `parcel`. To run `parcel-staging` alongside it,
provision `${XDG_CONFIG_HOME:-$HOME/.config}/parcel-staging/.env` as above and
configure a distinct host port in the staging container's exact Quadlet drop-in.
Check database and storage destinations before starting. From `parcel-make` with
the default already running, run these commands.

```sh
make install AS=staging
make config AS=staging
make start AS=staging
make probe AS=staging
make probe
```

Both deployment instances share the application checkout, local images and build
generation records. Each has its own registration, units, containers, network,
volumes, runtime env file, boot policy and runtime state. Install reports the
effective port mappings without scanning siblings.

Pass `AS=<name>` on the Make command line each time. Shell exports are ignored.
Empty `AS=` and `AS=default` fail. Shared targets (`repo-clone`, `repo-clean`,
standalone `build`, `daemon-reload`, `help`, `test`) and bare `make` reject the option.
`make -j build install AS=staging` folds the build into one install.

## Prepare or roll back a release

```sh
make repo-clone COMMIT=YOUR_FULL_SHA
make build
make build REBUILD=1
make stop
make install COMMIT=YOUR_FULL_SHA GENERATION=1
make start
make probe
```

For a new source revision, build generation 0 uses the full SHA. Rebuilding appends a
numeric suffix starting at `-1`. An ordinary install selects the source revision online.
Ordinary build and install reuse its latest verified build generation. If any image in
that generation is missing locally, they build the next generation and preserve the
prior record and number. An exact install selects the specified commit and build
generation from local records, including with the Git remote offline and after
`make repo-clean`. Exact selection requires every recorded image to be present and
match its recorded ID. Check schema compatibility before rolling back.

`make rebuild` takes the installed source revision from the owned registration and
runs the equivalent of `make install COMMIT=<installed-sha> REBUILD=1`. It requires an
existing registration, verifies that revision on origin, recreates the application
checkout and materializes its submodules as needed. It builds `latest + 1` for that
revision and registers the new image references and pinned IDs. Supply `UNSAFE` and
`RESTART` as needed. Any supplied `COMMIT`, `GENERATION` or `REBUILD` is rejected,
including an empty value.

Manage unused local images with `podman image rm` or `podman image prune`. A stopped
registration whose containers were removed can lose its images to `podman image prune -a`.
`make repo-clean` removes the application checkout. `make uninstall` requires a stopped
deployment and rejects `UNSAFE=1` and `RESTART=1`. It removes the registration and
reports **Removed** (owned units, managed boot link and completed journal),
**Retained instance resources** (configuration and persistent data) and
**Retained shared resources** (application checkout, local images and build generation records).

## Change a live deployment or restart after a change

`make help` lists `rebuild` under **Release**. It lists `AS=<name>`, `UNSAFE=0|1` and
`RESTART=0|1` under **Options**. The two flags default to `0` and accept only the literal values `0` and `1`.
Use `UNSAFE=0|1` on `install`, `rebuild`, mutating data targets (`db-restore`, `db-clean`,
`storage-restore`, `storage-clean`), and read-only export targets (`db-export`,
`storage-export`), where available. Use `RESTART=0|1` only on `install`, `rebuild`, and
mutating data targets; `db-export`, `storage-export`, and `uninstall` reject `RESTART=1`.

`UNSAFE=1` allows these operations while deployment members are running. It bypasses
only the stopped-unit and stopped-container checks. The instance lock, pending-job
and integrity checks, and interactive clean confirmations still apply. Live `db-export`
and `storage-export` emit a factual stderr warning only when application workloads were
actually active.

With `RESTART=0`, `make install UNSAFE=1` or `make rebuild UNSAFE=1` updates the
registered images while running containers keep their observed images until `make
restart`. A crash-triggered restart or scheduled timer can start a member on a newly
registered image before that cutover. Check schema compatibility, especially when
running manual migrations against the newly registered image while older containers
are active. Check runtime user IDs before installing live when the recipe changes
ownership of persistent directories.

`RESTART=1` restarts the entry unit after a successful operation and cleanup, starting
it if stopped. Failed operations and cancelled confirmations skip the restart. Use
the stack dispatcher for manual migrations as shown above. A live `storage-restore
UNSAFE=1 RESTART=0` swaps directories atomically and reports when `make restart` is
required for active containers to use the newly restored uploads.

## Vendor the contract

Set `revision` to a full Git commit SHA from
[`mekarbersama/quadlet-makefiles-skills`](https://github.com/mekarbersama/quadlet-makefiles-skills).
From that repository, sync and check the consumer deployment checkout.

```sh
bash scripts/sync-contract.sh "$revision" "$consumer_checkout"
bash scripts/sync-contract.sh --check "$revision" "$consumer_checkout"
```

Commit the consumer's `scripts/production-contract/` directory, including `PIN` and
`SHA256SUMS`, and run `make test` in that checkout. It checks vendored contents first
and then runs the public Make conformance suite and the consumer's other disposable
fixtures offline. When updating `PIN`, keep the default fixture and add
`contract_as_entry`, `contract_as_members` and `contract_as_definitions` for mandatory
side-by-side conformance (`contract_as_name` defaults to `staging`). Update both
state hooks to accept an instance name or an empty string and include per-record
lines in `contract_snapshot`. See the [fixture contract](quadlet-makefiles/contract/conformance.sh).

Run the canonical repository's Bash fixture suites from its root.

```sh
set -e
for suite in tests/*.sh; do
    bash "$suite"
done
```

## License

The written material in this repository is licensed under Creative Commons Attribution
4.0 International (CC BY 4.0). See [LICENSE](LICENSE).
