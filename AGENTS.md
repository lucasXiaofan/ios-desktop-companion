# Desktop Companion agent instructions

## Keep the dashboard changelog current

For every product, behavior, UI, configuration, script, or code change in this repository:

1. Update `CODEBASE_INDEX.md` in the same change.
2. Add a newest-first entry under `## 0. Change log` with the local date, time, and timezone.
3. Briefly describe the user-visible outcome and important behavior, not just implementation details.
4. Include repository-relative code/script references in backticks. Add `:line` when there is a useful primary entry point, for example `apps/macos/Sources/DesktopCompanion/AppDelegate.swift:100`.
5. Update the Feature index when the change adds a feature or materially changes an existing expectation or ownership boundary.

The macOS dashboard continuously reads this index and turns valid repository-relative references into links that open in VS Code. Keep references accurate and never use absolute machine-specific paths in the index.

## Verification

- Run `swift build --package-path apps/macos` after macOS Swift changes.
- Run `PYTHONPATH=core python3 -m unittest discover -s core/tests -v` after Python core changes.
- Preserve unrelated user changes; this directory may not always be a Git worktree.
