# Support multiple deployment instances via `AS=<name>`

Every consumer accepts `AS=<name>` on the Make command line for operations on one **deployment instance**. Omission selects the existing unnamed `<app>`. A named `<app>-<name>` can run alone or alongside it under the same deployment user. Share the **application checkout**, local images and immutable **build generation** records. Each `<instance>` owns its **registration**, units, containers, networks, volumes, **runtime env files** and runtime state.

Render concrete Quadlet and native units prefixed with `<instance>`. Require **instance names** to match `^[a-z0-9]+(-[a-z0-9]+)*$` and reserve the exact name `default`. Limit every managed unit stem to 55 bytes so `systemd-<stem>` fits the 63-byte RFC 1035 DNS label limit. Reject names matching `<suffix>` or ending in `-<suffix>` for reserved suffixes (`network`, `volume`, `pod`, `image`, `build`, `artifact`, `release-check`), consumer member and resource suffixes, and prefixes that combine with another suffix to form a managed suffix. Require `# Instance=<instance>` alongside the ownership marker, accepting a missing header only on the default and adding it on refresh. For named instances, reject broader Quadlet `EnvironmentFile=`, `PublishPort=` or `[Install]` settings that survive exact overrides, and reject truncated dash-prefix native systemd drop-ins supplying `EnvironmentFile=`, `ExecStart=`, `ExecStartPre=` or `[Install]` settings.

Keep shared records and the **shared repository lock** in `<state>/<app>/` and the journal, runtime state and **instance lock** in `<state>/<instance>/`. These sibling XDG paths coincide for the default, preserving existing hosts. Acquire the **instance lock** first whenever both locks are needed. Online `install` and `rebuild` release the **shared repository lock** immediately after image preparation. Offline exact `install COMMIT=<sha> GENERATION=<n>` needs only the **instance lock**. Check pending jobs only for the selected **deployment members**.

Ship shared helpers in `instance`, `checkout`, `quadlet-settings` and `systemd`. Require every consumer to run side-by-side `AS=<name>` verification in `contract_conformance`, exercising the named lifecycle while the default stays active with its definitions and boot policy intact.

## Considered Options

- **Separate `<app>-<name>-make` repositories or image namespaces.** Independent copies duplicate maintenance or builds for identical releases.
- **Use `@` templates.** Templates reduce repetition but complicate ownership and cross-unit references for generated resources.
- **Accept shell exports or normalize relaxed names.** Assembler settings could select a deployment unintentionally, and distinct inputs could resolve to the same resources.
- **Serialize all operations, nest state or add a third lock for `daemon-reload`.** Broad serialization blocks unrelated work, nesting complicates compatibility with existing paths, and another lock adds ordering constraints without protecting registration ownership.
- **Make `AS=` conformance optional or add fleet targets.** Optional checks leave isolation unverified, and fleet operations would expand a single invocation beyond one independently managed **deployment instance**.
