-- lua tests/availability_distribution.lua [addon-directory]
local base = ((arg or {})[1] or ".") .. "/"
local checks = 0
local function check(value, message)
    assert(value, message)
    checks = checks + 1
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end
local function equal(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for key, item in pairs(a) do if not equal(item, b[key]) then return false end end
    for key in pairs(b) do if a[key] == nil then return false end end
    return true
end
local function unexpected() error("Distribution must use only its supplied roster") end
local ns = { Data = { Records = unexpected, Player = unexpected, Channel = unexpected } }
setfenv(assert(loadfile(base .. "Availability.lua")), setmetatable({}, { __index = _G }))("IWillRememberYou", ns)
local V = ns.Availability
local function profile(primary, selected, secondary)
    local slots = {}
    for index = 1, 21 do slots[index] = selected and selected[index] and "1" or "0" end
    return { kind = "A", availabilityVersion = 1, revision = 1, classToken = "DRUID",
        primary = primary, secondary = secondary, slots = table.concat(slots) }
end
local function consistent(stats)
    check(stats.total == stats.published + stats.unpublished, "Schedules partition the loaded roster")
    check(#stats.slots == 21, "All 21 realm-time periods must always exist")
    for index, slot in ipairs(stats.slots) do
        check(slot.available + slot.unavailable == stats.published, "Published schedules partition slot " .. index)
        check(slot.available + slot.unavailable + slot.unpublished == stats.total, "Roster totals agree for slot " .. index)
        check(slot.primary.Tank + slot.primary.Healer + slot.primary.Damage == slot.available,
            "Primary roles count each available character exactly once in slot " .. index)
    end
end

local empty = V.Distribution()
check(empty.total == 0 and empty.published == 0 and empty.unpublished == 0 and empty.peak == 0 and #empty.bestSlots == 0,
    "Missing roster has no invented best time or schedules")
check(equal(empty, V.Distribution({})), "Empty and absent rosters agree")
consistent(empty)

local unpublished = V.Distribution({ { name = "Member One" }, { name = "Member Two", online = false } })
check(unpublished.published == 0 and unpublished.unpublished == 2 and unpublished.peak == 0 and #unpublished.bestSlots == 0,
    "Unpublished and offline members must not imply availability")
check(unpublished.slots[1].unavailable == 0 and unpublished.slots[21].unpublished == 2,
    "Missing schedules are distinct from published unavailability")
consistent(unpublished)

local blank = V.Distribution({ { profile = profile("Healer") } })
check(blank.published == 1 and blank.unpublished == 0 and blank.peak == 0 and #blank.bestSlots == 0,
    "An empty published week is a known unavailable schedule, with no best time")
check(blank.slots[1].unavailable == 1 and blank.slots[21].unavailable == 1, "Empty weeks cover both boundaries")
consistent(blank)

local roster = {
    { name = "Member One", profile = profile("Tank", { [1] = true, [3] = true, [21] = true }, "Healer") },
    { name = "Member Two", online = false, profile = profile("Healer", { [3] = true, [4] = true, [21] = true }, "Damage") },
    { name = "Member Three", profile = profile("Damage", { [3] = true, [21] = true }, "Tank") },
    { name = "Member Four", profile = profile("Damage") },
    { name = "Member Five" },
}
local saved = copy(roster)
local mixed = V.Distribution(roster)
check(equal(roster, saved), "Aggregation must not mutate schedules or roster rows")
check(mixed.total == 5 and mixed.published == 4 and mixed.unpublished == 1, "Mixed roster denominator includes all members")
check(mixed.peak == 3 and equal(mixed.bestSlots, { 3, 21 }), "Best periods include all positive ties in weekly order")
check(mixed.slots[1].available == 1 and mixed.slots[1].primary.Tank == 1 and mixed.slots[1].primary.Healer == 0,
    "Monday morning uses slot one and does not count the secondary role")
check(mixed.slots[3].available == 3 and mixed.slots[3].primary.Tank == 1 and mixed.slots[3].primary.Healer == 1
    and mixed.slots[3].primary.Damage == 1, "Monday evening includes offline members and primary roles once each")
check(mixed.slots[4].available == 1 and mixed.slots[4].primary.Healer == 1,
    "Tuesday morning does not bleed into Monday evening")
check(mixed.slots[2].available == 0 and mixed.slots[2].unavailable == 4 and mixed.slots[2].unpublished == 1,
    "Zero-availability periods retain separate unavailable and unpublished counts")
consistent(mixed)

-- Reject malformed and future schedules consistently with the existing roster validator.
local badProfiles = {}
local function invalid(key, value)
    local p = profile("Tank", { [1] = true })
    p[key] = value
    badProfiles[#badProfiles + 1] = { profile = p }
end
invalid("slots", "1")
invalid("slots", string.rep("x", 21))
invalid("slots", { true })
invalid("availabilityVersion", 2)
invalid("revision", 0)
invalid("revision", 1.5)
invalid("revision", math.huge)
invalid("kind", "R")
invalid("classToken", "invalid class")
invalid("classToken", nil)
invalid("primary", "Other")
invalid("secondary", "Tank")
invalid("secondary", "Other")
badProfiles[#badProfiles + 1] = { profile = false }
local invalidStats = V.Distribution(badProfiles)
check(invalidStats.total == #badProfiles and invalidStats.published == 0 and invalidStats.unpublished == #badProfiles,
    "Malformed and future schedules remain unpublished")
check(invalidStats.peak == 0 and #invalidStats.bestSlots == 0, "Invalid schedules cannot create a best period")
consistent(invalidStats)

local legacy = profile("Damage", { [21] = true })
legacy.availabilityVersion = nil
local legacyStats = V.Distribution({ { profile = legacy } })
check(legacyStats.published == 1 and legacyStats.slots[21].available == 1 and legacyStats.bestSlots[1] == 21,
    "The existing versionless availability schema remains recognized")

local fullWeek = {}
for index = 1, 21 do fullWeek[index] = true end
local full = V.Distribution({ { profile = profile("Tank", fullWeek, "Damage") } })
check(full.peak == 1 and #full.bestSlots == 21, "Every period is retained when the whole week ties")
for index = 1, 21 do check(full.bestSlots[index] == index, "Tied periods remain ordered") end
consistent(full)

-- More than a schedule table page; aggregation must never cap totals at the visible rows.
local large = {}
for index = 1, 1000 do
    large[index] = { online = index % 2 == 0,
        profile = index <= 900 and profile(V.Roles[(index - 1) % 3 + 1], { [1] = true, [21] = index <= 300 }) or nil }
end
local big = V.Distribution(large)
check(big.total == 1000 and big.published == 900 and big.unpublished == 100,
    "Full-roster counts are independent of pagination and online status")
check(big.slots[1].available == 900 and big.slots[1].primary.Tank == 300 and big.slots[1].primary.Healer == 300
    and big.slots[1].primary.Damage == 300, "A large period has exact role totals")
check(big.slots[21].available == 300 and big.slots[21].unavailable == 600 and big.slots[21].unpublished == 100,
    "Large partial periods preserve all three populations")
check(big.peak == 900 and equal(big.bestSlots, { 1 }), "A unique busiest period remains unique")
consistent(big)

-- Results are fresh after a schedule edit or roster/scope replacement; old results remain snapshots.
roster[1].profile.slots = string.rep("0", 21)
local changed = V.Distribution(roster)
check(changed.slots[1].available == 0 and changed.slots[3].available == 2 and mixed.slots[1].available == 1,
    "Updates create fresh counts without changing an earlier result")
check(equal(V.Distribution({}), empty), "Clearing the roster never retains prior scope counts")

print("availability_distribution: " .. checks .. " checks passed")
