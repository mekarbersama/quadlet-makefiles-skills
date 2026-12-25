# Keep `production` identifiers for existing consumers and hosts

This skill and repository were renamed from `authoring-production-makefiles` to `quadlet-makefiles`, and the domain framing became environment-agnostic. However, the vendored contract directory (`scripts/production-contract/`), the managed Quadlet boot policy drop-in (`90-production-boot.conf`), and its ownership header (`# Managed by the production Makefile boot policy`) remain unchanged. On named **deployment instances**, `90-production-boot.conf` and its ownership header apply unchanged per `<instance>`, while legacy `production.env` and `<app>.conf` compatibility remains limited to the default unnamed **deployment instance**.

Renaming `scripts/production-contract/` would break existing consumer Makefiles and fixtures until migrated, and renaming `90-production-boot.conf` or its ownership header would break boot-policy ownership detection on already-deployed hosts. Keep these identifiers fixed in the contract, and have the skill instruct agents to ask the operator before applying breaking migrations to existing consumers or hosts (such as migrating an existing `production.env` file to `.env`).

## Considered Options

- **Rename `scripts/production-contract/` and `90-production-boot.conf` to match `quadlet-makefiles`.** Removes the naming mismatch at the cost of a breaking migration across every consumer repository and live deployment host, plus dual-name detection logic in `scripts/sync-contract.sh` and `contract/systemd.sh`.
- **Support both names and migrate lazily on next install/sync.** Avoids a flag-day break at the cost of carrying permanent dual-path compatibility and edge-case recovery logic for a purely cosmetic rename.
