# Changelog

## 1.5.0 — 2026-12-01

- Added the reported character's class and roles to the Guild Ledger, report details, and search. New reports have a class dropdown and independent Tank, Healer, and Damage checkboxes; older reports show Unknown.
- Fill class and roles from observed teammates when available. The Look up button can retrieve class through an exact `/who` result. Manual choices take priority, stale replies are ignored, and roles are never guessed from class.
- Added profession recipe cooldown snapshots to guild sharing. Recipe details show each crafter's recorded state and snapshot time. Ready at snapshot filters to crafters whose latest scan reported the recipe available.
- Cooldowns refresh during profession scans, with no continuous polling, live countdowns, or automatic promotion of expired snapshots to ready. Missing API data and older snapshots remain Unknown. Existing skill-300+ sharing rules still apply.
- Kept existing saved reports, recipe masks, and older-client relay compatibility. Added regression coverage for form controls, identity lookup, snapshots, filtering, and shared data validation.
- Added a manifest-based release packager that verifies every ZIP entry and excludes previews, saved data, development tools, and Git metadata.

Validation: Lua 5.1 compilation and 15 regression/integration suites passed (3,693 checks), including actual older-client report and profession relays. In-game rendering and live server responses still require checking in the WoW client.
