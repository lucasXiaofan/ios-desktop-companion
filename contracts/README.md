# Reward adapter protocol

The core grants provider-scoped inventory items. It never imports executable third-party plugins and never edits a game installation.

The original `challenge-v1.schema.json` is retained for migration. Version 2
separates reusable `challenge-definition-v2` items from immutable-snapshot
`challenge-run-v2` executions. Lifecycle events form the append-only challenge
log, while reward grants remain in the provider-neutral inventory ledger.

An integration has three pieces:

1. A provider manifest matching `reward-provider-v1.schema.json`.
2. Inventory exported by the core using `reward-inventory-v1.schema.json`.
3. A user-approved loadout matching `game-loadout-v1.schema.json`, consumed by a separate game mod/adapter.

IDs have different jobs:

- `provider_id` globally identifies the game/integration.
- `item_id` is the stable companion-side ID.
- `external_id` is the adapter’s current game-side symbol.
- `grant.id` proves how an item was earned.

Adding a game does not require changing the focus engine. Add a provider manifest, map its catalog, and write an external adapter that consumes `game-loadout` version 1.

Adapters must fail closed: unknown provider, version, item, profile, slot, or external ID means preserve the game’s original state and report an error.
