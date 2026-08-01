# Reward, penalty, and streak policy

The companion uses one versioned list of behavior rules in
`configs/rules.sts2.json`. UI text and evaluation both come from these rules;
the dashboard does not maintain a second explanation.

The macOS dashboard's dedicated **Rules** page first explains the condition
model and shows each live measurement as true, false, or waiting. It then shows
which action each rule takes, its live progress, execution steps, and audit
event names. Use Command-2 while the dashboard is focused to open it directly.

A condition has a stable ID, measurement source, comparison operator, resolved
target, and current truth state. A rule composes conditions with an outcome.
This keeps “how the system knows” separate from “what the system does.”

Each rule has the same envelope:

```json
{
  "rule_id": "penalty.focus_restricted_activity",
  "rule_type": "penalty",
  "title": "Restricted activity during focus",
  "description": "...",
  "trigger": {},
  "warning": {},
  "outcome": {},
  "recovery_rule_id": "recovery.clean_focus"
}
```

The MVP ships three rule types:

- `streak`: a qualifying day requires configured focus time, completed sessions,
  and a maximum violation count. Reward items reference this rule by ID and add
  their own required number of consecutive days.
- `penalty`: a restricted desktop/phone event during focus starts a grace-period
  state machine. Warning steps are emitted once; expiry grants one deterministic
  random Curse, with at most one Curse per focus session.
- `recovery`: consecutive clean completed Pomodoros remove one active Curse by
  writing a negative grant to the append-only inventory ledger.

```text
observation/event
  → classify source + category
  → evaluate rule and persisted progress
  → emit warning / grant / removal
  → inventory + progress summary
  → notification, sprite, dashboard, future game adapter
```

Grants are an append-only ledger: positive quantities earn cards/Curses and
negative quantities redeem points or clear Curses. This makes every outcome
auditable and keeps the future Slay the Spire 2 mod independent of monitoring.

Game redemption uses one loadout file. Earned cards selected by the user replace
the profile's ten starter slots. Every active Curse is exported separately as a
`mandatory_items` entry with `application: add-to-starting-deck`; the future mod
must add those cards and must not let them consume or hide a replacement slot.

Phone scope remains privacy-preserving: the user selects apps/sites through
Family Controls, iOS stores opaque tokens, and Device Activity sends only policy
events. The core accepts the same source-neutral event envelope now; real-time
focus schedule synchronization is a later iOS milestone.
