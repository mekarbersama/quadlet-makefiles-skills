# Make live mutations and restarts explicit

Release registration and data operations require stopped deployment members by default.
Offer `UNSAFE=1` on `install`, `rebuild`, mutating data targets (`db-restore`,
`db-clean`, `storage-restore`, `storage-clean`), and read-only export targets
(`db-export`, `storage-export`) for operators who accept live execution; live exports
emit a factual stderr warning when workloads are active. Keep the **instance lock**,
member-scoped pending job checks, ownership and integrity checks, and destructive clean
confirmations. Uninstall always requires a stopped deployment.

Live registration lets operators prepare the release and run a manual migration before
cutover. Running members keep their observed image, while a crash restart or scheduled
timer can start a member on the newly registered image. A live storage restore can
atomically replace an upload directory while active containers keep their original
bind mounts until restart. These workflows depend on schema and runtime identity
compatibility.

Offer `RESTART=1` only on mutating operations (`install`, `rebuild`, `db-restore`,
`db-clean`, `storage-restore`, `storage-clean`) to start or restart the entry unit after
the change commits and cleanup succeeds. Read-only export targets (`db-export`,
`storage-export`) reject `RESTART=1`, matching `uninstall`, because exporting does not
mutate application state and should not restart workloads. `RESTART=1` works for stacks
that migrate on startup, such as TBO Client with Liquibase, and for releases that require
no migration. Keep manual migrations on the existing stack dispatcher. A `MIGRATE=1` flag
or a `make migrate` target would duplicate stack-specific migration commands and place
migration timing inside a generic deployment operation.
