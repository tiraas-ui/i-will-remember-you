# Changelog

## 1.7.0 — 2026-12-08

- Added an **Availability** overview inside Raid availability, with counts and proportional bars for all 21 weekly realm-time periods, primary-role breakdowns, and the busiest periods including ties.
- The overview uses the full loaded guild roster, including offline characters. Unpublished schedules remain separate from unavailable periods, and secondary roles never double-count an available character.
- Added **What's new** in the main window, shown once per update after world entry and out of combat. The seen version persists across characters and reloads; the notes remain available from the sidebar and `/iwry news`.
- Confirmed the installed client matches Blizzard's latest Forever version **1.60.1, build 71309** on December 8. Interface **16001** remains current; no compatibility change was needed.
- Preserved existing schedules, reports, summon stats, history, and sharing formats.

Validation: All runtime Lua compiled under Lua 5.1. All twelve release suites passed (1,695 checks), including 499 availability distribution checks and 369 full-addon integration checks covering overview navigation, scope changes, one-time notes, combat deferral, reloads, alternate characters, and read-only data. Existing raid availability (496 checks) and guild overview UI (658 checks) regressions also passed. Live in-game rendering remains to be checked.

## 1.6.3 — 2026-12-06

- Stop endless run-coordination echoes between group members. Only the elected coordinator answers requests for a shared run identity.
- Stop failed or unrelated item-cache notifications from continuously restarting profession scans. Retry only relevant successful lookups, with bounded retries and a fresh opportunity when the profession is reopened.
- Pause sync, inventory preparation, and profession work during zone transitions. Resume after the world settles, preserving the current scope and caches when guild and player identity are unchanged. Coalesce roster notifications received while loading.
- Prepare large shared inventories and their final hashes across frames instead of validating every saved recipe in one callback. Keep completed snapshots available while newer generations are prepared, and cancel pending work on genuine scope changes.
- Preserve saved reports, summon stats, history, and the existing sharing protocol.

Validation: Lua 5.1 compilation and all eleven release suites passed (1,142 checks), including network echo termination, bounded inventory work, SHA compatibility, item-event retries, and zone transitions. Existing shared transport, authentication, profession, run, and loot regressions also passed. A native-bit Lua harness reduced the measured cold sync tick from about 2.5 seconds to 1 millisecond; background preparation callbacks peaked at 8 milliseconds. The reported in-game hard lock still requires a live hearth/zone-change check.

## 1.6.2 — 2026-12-06

- Stop syncing to guildmates once the roster marks them offline or removes their old name, including after a rename. Historical reports, stats, and saved data remain intact.
- When the game reports an offline whisper target, discard that peer's queued messages and pending sync instead of retrying each packet. Other guildmates can continue syncing; fresh authenticated presence allows the unavailable peer to reconnect.
- Refresh reply addresses from authenticated presence and clear messages belonging to replaced sessions. These changes address repeated offline-player errors caused by stale sync peers; they do not suppress game chat errors.
- Document `/iwry version` as the available sync-status check; the addon has no persistent debug log.

Validation: Lua 5.1 compilation and all eight release suites passed (970 checks), including 46 peer-lifecycle checks covering offline targets, roster removal, renaming, queued retries, unaffected peers, and reconnection. Existing authentication, shared sync, and storage regressions also passed. Live server behavior still needs an in-game check.

## 1.6.1 — 2026-12-05

- Integrated **Guildy Stats** into the main I Will Remember You window as a regular sidebar section, using the shared header, selected-tab styling, and close controls.
- `/iwry stats` selects the section. Its search, sortable counts, eight-row pagination, and coverage text fit the existing content area. Switching sections clears search focus; returning refreshes the latest counts.
- Existing summon counts and guild sharing remain unchanged.

Validation: Lua 5.1 compilation and all seven release test suites passed, including 289 addon UI smoke checks and 91 summon-stat checks. Live rendering remains to be checked in game.

## 1.6.0 — 2026-12-05

- Added a separate **Guildy Stats** window, opened from the ledger sidebar or `/iwry stats`, with searchable, sortable **Has summoned** and **Been summoned** columns for current guild members, including loaded offline members and zero counts.
- Count accepted summon requests from known guild warlocks. The recipient records acceptance and credits both members; ritual cast attempts, declined or expired offers, pets, and non-warlock or nonmember sources do not add counts. Acceptance does not confirm arrival.
- Persist and share counts within the existing guild channel. Recipient installation counters merge without duplicating replayed notifications or shared snapshots; guild/channel changes stay separate. Tracking is prospective and requires the recipient to run this version in the channel.
- Keep the collector, shared records, stat definitions, and separate window modular for additional stats. Existing reports, recipes, and history remain compatible.

Validation: all runtime Lua files compile under Lua 5.1; 18 regression/integration suites passed (3,995 checks), including 91 summon-stat checks and 277 complete addon smoke checks. Live summon event ordering and rendering still require an in-game check.

## 1.5.2 — 2026-12-01

- Loot history now shows item icons and rarity-coloured item names, with separate item level, required equip level, and equipment slot details.
- Added a slot filter that works alongside recipient/item search, rarity, date, and run filters. Equipment, non-equipment, and unknown slots are distinguished.
- Fill missing item details from the game's cache using the recorded item link, and refresh when requested item data arrives. Unavailable values remain Unknown; no full item database is imported and loot totals are unchanged.
- Keep selection visible without replacing rarity colours, and reset row styling when switching pages or history views.

Validation: all runtime Lua files compile under Lua 5.1; 17 regression/integration suites passed (3,896 checks), including delayed item data, equipment filters, and complete addon UI smoke coverage. Live in-game rendering remains to be checked.

## 1.5.1 — 2026-12-01

- Discover the guild channel code from public guild notes of characters whose surname is exactly **Member**, in any guild, including offline members in the loaded roster.
- Automatically join a valid discovered code on first setup. Existing channel choices and intentional leaves remain in place across roster updates and reloads.
- Added **Use guild note** to the channel setup and switch screen. The note must contain only a valid invite code; ordinary spaces and hyphens are accepted.
- Ignore invalid notes and accept multiple matching characters when their valid codes agree. Conflicting valid codes leave channel selection to the player.
- Retry discovery when guild information loads or the roster changes. No continuous polling, note editing, officer-note access, or chat output of invite codes.

Validation: all runtime Lua files compile under Lua 5.1; 16 regression/integration suites passed (3,779 checks). Live in-game rendering remains to be checked.

## 1.5.0 — 2026-12-01

- Added the reported character's class and roles to the Guild Ledger, report details, and search. New reports have a class dropdown and independent Tank, Healer, and Damage checkboxes; older reports show Unknown.
- Fill class and roles from observed teammates when available. The Look up button can retrieve class through an exact `/who` result. Manual choices take priority, stale replies are ignored, and roles are never guessed from class.
- Added profession recipe cooldown snapshots to guild sharing. Recipe details show each crafter's recorded state and snapshot time. Ready at snapshot filters to crafters whose latest scan reported the recipe available.
- Cooldowns refresh during profession scans, with no continuous polling, live countdowns, or automatic promotion of expired snapshots to ready. Missing API data and older snapshots remain Unknown. Existing skill-300+ sharing rules still apply.
- Kept existing saved reports, recipe masks, and older-client relay compatibility. Added regression coverage for form controls, identity lookup, snapshots, filtering, and shared data validation.
- Added a manifest-based release packager that verifies every ZIP entry and excludes previews, saved data, development tools, and Git metadata.

Validation: Lua 5.1 compilation and 15 regression/integration suites passed (3,693 checks), including actual older-client report and profession relays. In-game rendering and live server responses still require checking in the WoW client.
