# I Will Remember You (Forever)

A shared player ledger and guild planning addon for World of Warcraft Forever, interface 16001. Record encounters, search your runs and loot, discover guild recipes, and plan around your guild's levels, roles, and availability.

Illustrative interface previews with anonymous sample data (not live game screenshots):

[View the guild ledger preview](https://media.forgecdn.net/attachments/2310/247/ledger-png.png)

[View the weekly raid availability preview](https://media.forgecdn.net/attachments/2310/254/availability-png.png)

## Install

Download the addon ZIP attached to the latest [GitHub Release](https://github.com/tiraas-ui/i-will-remember-you/releases/latest). Exit the game and extract the ZIP to a folder.

Copy the extracted `IWillRememberYou` folder into `World of Warcraft\_forever_\Interface\AddOns\`. The resulting folder should contain `IWillRememberYou\IWillRememberYou.toc`. Enable **I Will Remember You (Forever)** in the AddOns list and enter the world. Type `/iwry` or click the pink crying bear on the minimap or in the lower-left corner of the world map to open the ledger. Right-click either bear to open a report.

## Connect your guild

In any guild, a character whose surname is exactly **Member** can advertise the channel's 16-character invite code in their **public guild note**. The note should contain only the code; its usual spaces or hyphens are accepted. On first setup, the addon checks the loaded guild roster and automatically joins that code. The character can be offline. Invalid notes are ignored. Multiple qualifying characters are fine when their valid codes agree; conflicting valid codes require manual selection.

Existing channel choices stay in place. Leaving a channel is remembered, so a later roster update or reload will not reconnect you automatically. To use the note after leaving or when switching channels, select **Use guild note** on the channel setup screen, then **Join channel** or **Switch channel**. Missing, unreadable, ambiguous, or invalid notes leave manual setup available. The addon reads the public note and does not change it.

You can also set up a channel manually:

1. Have one guild member open **Guild channel** and select **Create channel**.
2. Copy the selected invite code and share it in your guild's Discord.
3. Each guildmate installs the addon, opens **Guild channel**, pastes the same code, and selects **Join channel**.

Each code selects a separate ledger within the current guild. Creating a new code starts an empty ledger. **Switch channel** lets you open a different code. Rejoining a previous code on the same installation restores its local history.

## Guildy Stats

Click **Guildy Stats** in the sidebar, or type `/iwry stats`, to select the stats section in the main I Will Remember You window. Its first view lists current guild members, including loaded offline members, with **Has summoned** and **Been summoned** totals. Search by name, click either count heading to sort, and use the page buttons or mouse wheel for larger guilds.

One **accepted summon request from a known guild warlock** credits that warlock and the receiving member. The recipient must be running version 1.6.0 or later and have joined your guild channel when they accept. Their counts persist across reloads and are shared with members using the same channel code. Repeated notifications and repeated syncs do not add another summon. The addon observes acceptance; it does not click Accept or confirm that the recipient arrived.

Tracking starts after installation; there is no historical backfill. Zero means none recorded, not proof that a member has never summoned or been summoned. Unaccepted offers, ritual cast attempts, pet summons, summons from nonmembers or non-warlocks, and requests with unavailable identities are not counted. A summon offered by a warlock through another summoning source can also count: the confirmation API identifies the summoner, not the spell. Guild/channel changes keep stats separate. Future stats can be added to this section.

## Record a report

Open **New report** or enter `/iwry report`. You can also pass a full character name, for example `/iwry report Rowan Ashfall`.

At login the addon creates **IWRY Report** in your in-game macro list. Open `/macro` and drag it onto your action bar. Select another player and press the macro to open a report with their full character name. Its command is `/iwry report @player`. Here `@player` means your selected player target. Targeting yourself, an NPC, or nothing displays a message and preserves your open draft. You choose a category, enter a note, and decide when to save.

The addon prefers a General macro slot and can use a character slot when General is full. Use `/iwry macro` to see its name and location or retry after freeing a slot.

- **Reported player** identifies the player whose conduct you are recording. **Use target** fills in the selected player's full name.
- **Class and roles** describe the reported character. Choose a class, and tick any of **Tank**, **Healer**, and **Damage** that apply. No selected role means **Unknown**. Current or recorded teammates can fill these fields; **Look up** requests an exact `/who` match for class when supported. Roles are never guessed from class, and your manual choices take priority. The selected values are saved with the report. Reports created before 1.5.0 keep **Unknown** rather than receiving guessed historical details.
- **Recent teammates** lets you select someone after leaving an instance. Search by player or instance, then click a row or use the arrow keys and Enter. The addon remembers the 200 most recent distinct dungeon and raid teammates per character, along with their last instance and date. History starts with runs observed after installing this version. Only the player you choose is copied into your report. The teammate list stays on your installation.
- **Affected guild member** defaults to your character. Enter a guildmate's in-game name when reporting on their behalf.
- **Reporting party** is filled in from the character submitting the report.
- **Report type** selects the category list. Positive categories include Helpful teammate, Fair loot, Good leadership, Kept an agreement, Patient mentor, and Teamwork. Negative categories include Loot dispute, Harassment, Griefing, Group abandonment, Trade dispute, and Other.
- **Report note** describes what happened. For example, "Stayed after the run to help our healer finish the dungeon quest."

Select **Save report**. Each report about a player has its own author, note, and status. To add a guild category, open **Guild channel**, choose **Positive** or **Negative** under **Guild categories**, enter the name, and select **Add category**. Members receive it when their ledgers sync.

## Group warnings and tooltips

You get **one Guild ledger warning for the whole party or raid** when the addon first finds a teammate with an open negative report in your guild channel. **Review** opens the ledger for the flagged teammates, and **Dismiss** closes the warning. If another reported player joins later, their tooltip and ledger entries are still available without another popup.

Changing members or leader, zoning, and `/reload` keep the same party's warning history. A newly formed team can trigger a fresh warning even with exactly the same players. A party that has never shown a warning can still prompt when a negative report arrives through guild sync. If a group disbands and reforms while you are offline, the addon relies on the game reporting the new party identity when you return.

Hover over a player to see their guild report counts on the unit tooltip, broken down by open negative, positive, and reconciled. Positive and reconciled entries remain available for reference. Withdrawn entries do not appear in counts or warnings.

## Review and reconcile

Search the ledger by character, class, role, category, or words in a note. Class and roles appear in the report list and details. Select a row to see the affected guild member, reporter, date, and full note. Use the report type and category filters to narrow the list.

Choose **Teamed with** from the **All players** dropdown beside the report count to show reports about people this character has played with. It uses your recent dungeon/raid teammates and saved run participants, including older runs, and works with the search, type, and category filters. Choose **All players** to clear it. Only recorded history counts; guild membership alone does not. Your teammate history stays local. Opening a player or party review resets this filter so their reports remain visible.

On the character who filed the report, select the entry, choose **Reconcile report**, explain the outcome, and select **Save reconciliation**. For example, “Returned the shield to our healer after the run.” Guildmates see the original note alongside the dated reconciliation. This closes that report. Other open negative reports for the same player can still trigger warnings.

If you filed a report in error, select **Withdraw report**, then **Confirm withdrawal** to remove it from the visible ledger.

## Raid availability

Open **Raid availability** to see your guild's recurring weekly schedule. Each guild member has a row with their level, class, primary role, secondary role, and three availability boxes per day, Monday through Sunday. Levels come from the game roster; an unavailable level stays unknown. A member who has never published a schedule appears as unsubmitted. A member who published an empty week appears as unavailable.

Select **My availability**, choose **Tank**, **Healer**, or **Damage** for your primary role, and optionally select a different secondary role. Mark the time blocks you can raid and select **Save availability**. The schedule repeats each week until you update it. Members on the same guild invite receive your latest published availability when they sync. Search the grid by name, class, or role to narrow the roster.

All times use the realm clock. Morning runs from 06:00 to noon, afternoon from noon to 18:00, and evening from 18:00 to 06:00 the following day. Friday evening therefore includes the early hours of Saturday.

Select **Guild overview** at the bottom of the raid page for class, level-band, and primary-role charts. These count characters in the full loaded guild roster, including offline members, independently of the schedule search or page. Unknown levels and unpublished roles have their own counts. Secondary roles are shown separately.

Select **Availability** for an overview of all 21 weekly time blocks. Each block shows how many characters are available and their share of published schedules. Hover over a block for available primary-role counts, unavailable characters, and unpublished schedules. The overview highlights the busiest periods, including ties, and always counts the full loaded guild roster regardless of the schedule search or page. Unpublished schedules are unknown; a published empty week means unavailable.

## What's new

After an update, **What's new** opens once when the world has settled, you are out of combat, and the addon window is closed. The displayed version is remembered across characters and reloads. Open the **What's new** section or use `/iwry news` to read it again. Saved data from an unsupported newer format is left untouched and does not trigger an automatic notice.

## Group and loot history

Open **Group history** and use **Runs**, **Loot history**, or **Item statistics**. New history starts with instance visits observed by this version; old teammate entries cannot reconstruct earlier groups or completions. Search runs by instance, player, or date, and use the time and completion filters. Choose a participant to review their ledger or open a new report.

Runs survive reloads, member replacements, and short trips outside. New parties, instance changes, explicit resets, or over an hour outside start separate records. **Start new run** handles an ambiguous reset. Records stay on this character until you delete them.

Automatic completion requires every boss on a supported required-encounter checklist to have been observed defeated during that run. The initial verified layouts are Ragefire Chasm, the Deadmines, the Stockade, and single-encounter Onyxia's Lair. IDs must resolve against the current client's journal. The multi-boss checklists currently require an English client and normal difficulty. Other layouts, unresolved journal data, and unobserved kills remain **Completion unconfirmed**. **Mark completed** is reversible and clearly labeled as manual.

**Loot history** records actual uncommon (green) or better item receipts for you and observed party or raid players, including nonguild players. Search by item, recipient, instance, item ID, or date; combine rarity, date, and equipment slot filters. Each receipt shows its icon, rarity-coloured name, quantity, recipient, and time, with separate item level and required equip level. Choose a specific slot, all equipment, non-equipment, or unknown slots. Missing item details show **Unknown** until the game's cache supplies them; only recorded items are requested. An item seen in a loot window is evidence of a discovery, but is not itself evidence that a player received it. Rolls and winner announcements do not create duplicate receipts.

Item details that are unavailable initially are resolved when the game supplies them. Unresolved receipts stay associated with their original run. Boss/source attribution requires direct evidence; an item is never assigned to the most recently defeated boss by guesswork.

## Discovered items and observed frequencies

**Item statistics** starts with the guild view and offers **Runs** and **Sources** measurements. The index contains only green-or-better items actually observed by you or participating guildmates. There is no imported item catalog or published drop table.

Examples are **Seen in 4 of 20 recorded kills** and **Seen in 7 of 30 recorded runs**. Kills and runs are recorded independently of item sightings, so a recorded sample with no observed qualifying item still contributes to the denominator. Several copies of an item count once for frequency; actual receipt quantities remain in loot history. Figures are separated by instance, difficulty, and source, with date, outcome, rarity, and personal/guild filters.

These are observed frequencies. Range, disconnected observers, partial runs, restricted game information, and loot collected before it could be seen can affect them. Sample counts and known gaps are displayed. Only closed runs enter these statistics; merely opening a loot window does not create a recorded kill.

Participating guildmates coordinate a shared run identity and merge sightings, so two people recording one event do not count as two kills. Ambiguous identities are excluded from guild totals. Source-unknown items can contribute to a run's frequency without inventing a boss source.

Detailed party rosters and loot recipients remain local. Only minimal run/source/item observations are shared within the current guild invite channel. Deleting personal history does not erase observations already shared with guildmates.

## Guild professions

Open **Guild professions** to search known recipes, crafted items, required materials, professions, or crafters. Filter by profession and online status. Recipe details show output quantities, materials, crafters, skill ranks, and scan dates. The member view includes gathering ranks and members who have not shared yet.

Recipe sharing is limited to professions at **skill 300 or higher**. Each guildmate needs this version, the same guild invite, and must open their own eligible professions to scan them. Complete scans share automatically, including eligible secondary crafting professions. Linked profession windows are not scanned as your own.

For recipes, the reference catalog uses all recipe IDs exposed by the game for that profession, including unlearned recipes. Each recipe receives a permanent position; newly exposed recipes append to the catalog without moving existing positions. A compact binary mask records which recipes the member lacks. Skill 300 is not treated as knowing every recipe: learned status is read from the game.

Masks reference their exact catalog and include observation coverage. Old, shorter masks leave newly appended recipes **Unknown** until a rescan; unscanned, unavailable, or below-300 professions are never shown as missing everything. Different catalog versions are matched by recipe ID rather than interpreting the same bit position as a different recipe. The missing-recipe view identifies gaps and the guildmates who know those recipes.

Cached contributions remain searchable while their owner is offline. An incomplete scan or interrupted transfer preserves the last complete book. Unlearning a profession publishes its removal when the game confirms the new profession list. Recipe knowledge does not claim that a crafter currently owns the materials. The recipe catalog is separate from the loot index, which still contains only items actually found.

Recipe details also show each crafter's **cooldown snapshot** when their game client exposes it. **Ready at snapshot** finds guildmates whose last scan reported the recipe available; **On cooldown at snapshot** means it was unavailable then. A timestamp shows when the information was captured. Older records and unavailable cooldown information remain **Unknown**. Opening the profession refreshes its snapshot. There is no continuous polling or live availability guarantee, and an old cooldown is not automatically changed to ready when time passes.

## How sharing works

The addon stores a copy on each participating installation. It discovers peers over guild addon messages and transfers ledger entries through addon whispers. A member who missed a report or reconciliation can receive it later from an online guildmate who has a copy, even if the original reporter is offline. Reporter attribution on relayed entries relies on those members' saved copies. Keep a character online long enough to complete the first sync of a large ledger.

Sync stops using a peer when the roster marks them offline, removes their name, or the game reports that the whisper target is offline. Queued messages for that session are discarded; a fresh authenticated guild presence message allows the peer to reconnect. Names retained in reports, stats, and history do not by themselves trigger whispers.

Sharing pauses during zone transitions and resumes after player and guild information settles. Large saved inventories prepare gradually in the background. Changing zones within the same guild channel keeps the existing cache, and group members only ask the elected run coordinator for a shared run identity.

Version 1.4.0 adds run and loot history, observed item frequencies, roster levels and charts, and guild recipes. It continues syncing raid availability with 1.3.x and ledger reports with 1.2.0 and later. Recipe and loot-statistics sharing requires 1.4.0 or later. Guildmates on 1.1.x should update to resume syncing. Stored entries, categories, and invite codes carry forward. Reports and categories created before 1.2.0 appear under **Negative**.

Regular guild chat and Discord receive no report text. Members who receive a report have their own copy of it. The ledger records what guildmates report and leaves each player's Blizzard ignore list under their own control.

## Versions and saved data

The ledger sidebar shows the installed addon version. Type `/iwry version` for the version and channel status. When a guildmate on the same invite advertises a newer release, the channel status shows the available version.

There is currently no persistent debug log. When reporting a sync problem, include the version and status from `/iwry version`, the exact error, and whether it happened around a logout, rename, or roster change.

The addon release number and saved-data version are independent. Compatible releases keep the saved-data envelope at `version = 1`. A future release can add optional fields or new event kinds. It must keep the names, types, and meaning of existing fields and leave the original events in place. If a feature needs a different representation, store it separately and continue writing the original fields for older readers. Older readers can then show what they understand and preserve the rest for a later upgrade.

On the wire, 1.2.0 receives the original report fields. Version 1.2.1 peers can also relay unfamiliar data. Each extension snapshot can use up to 2,880 encoded bytes, with up to 4,096 general extension snapshots per channel. Larger extensions stay local, and the original report fields still sync. Version 1.3.0 advertises each member's latest standard raid schedule separately, so repeated edits do not fill that general allowance.

Version 1.4.0 keeps its personal features and shared profession/loot domains separate from those legacy event maps. New domains use bounded, checksum-verified background transfers through the same authenticated peers and rate limiter; ledger and availability transfers have priority. Recipe descriptions are reused across crafters, and incomplete generations do not replace a complete book.

Version 1.5.0 adds optional report class/role fields and profession cooldown snapshots without changing existing report fields or recipe-mask positions. Update guildmates to 1.5.0 to display these additions. Older clients continue to display the information they understand.

Starting with 1.2.1, opening an incompatible saved-data version puts the ledger in read-only mode. You can browse recognizable reports from your active channel. Editing, sync, and group warnings pause until you install a compatible addon. On a local downgrade to 1.1.x, a reconciled negative can appear open because those releases predate reconciliation.

## Development and packaging

Use Lua 5.1 or LuaJIT for the tests in `tests`. From the repository root, run each `tests/*.lua` file with the addon directory `.` as its argument. The release workflow lists all required suites, including inventory work budgets, run coordination, item-event retries, and zone-transition smoke checks. The metadata test optionally accepts an older addon directory as its second argument to test an actual relay implementation.

Run `powershell -File tools/Package.ps1` to create the versioned addon ZIP in `dist`. The packager includes only the TOC, its runtime Lua files, the three required textures, and this README, then verifies every archive entry against the source. Attach the ZIP to the matching GitHub Release.

The **Test and release addon** GitHub Actions workflow runs the committed Lua checks and this packager when the version or release tooling changes on `main`. It publishes the matching tag, changelog notes, and ZIP after validation. It can also be started manually on `main`; existing published assets are preserved.
