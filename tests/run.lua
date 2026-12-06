-- Headless tests for the pure logic exposed on MoxieTracker's addon-private
-- `ns` table (see MoxieTracker_Config.lua and #12). Run with:
-- lua5.1 tests/run.lua
-- Exits non-zero on any failure so CI catches a regression here the same way
-- it catches a luacheck or syntax failure.

local stub = dofile("tests/stub.lua")
local fixtures = stub.install()

-- Loads every Lua file MoxieTracker.toc lists, in order, against a shared ns
-- -- mirrors exactly how the client loads a multi-file addon (#14), and
-- stays correct automatically as files are added or reordered later.
local function LoadAddonFiles(tocPath, addonName, ns)
    local toc = assert(io.open(tocPath, "r"))
    for line in toc:lines() do
        local file = line:match("^%s*(.-)%s*$")
        if file ~= "" and not file:match("^##") then
            local chunk = assert(loadfile(file))
            chunk(addonName, ns)
        end
    end
    toc:close()
end

local ns = {}
LoadAddonFiles("MoxieTracker.toc", "MoxieTracker", ns)
-- What the ADDON_LOADED handler does in the client.
ns.InitSavedVariables()

-- ns._learnedProfessionsCache (see ns.IsProfessionLearned) is module state
-- that survives across every `do...end` scenario below, unlike the stub's
-- own fixtures -- fixtures.reset() cannot reach it, since stub.lua is
-- loaded before ns exists. Wrapped here instead of touching every existing
-- fixtures.reset() call site: several scenarios reuse the same character
-- name (e.g. "Alaria-Stormrage"), and without this a later scenario could
-- silently inherit an earlier one's cached learned-profession set.
local originalFixturesReset = fixtures.reset
fixtures.reset = function()
    originalFixturesReset()
    ns.InitSavedVariables()
    ns._learnedProfessionsCache = {}
end

local failures = 0
local count = 0

local function check(name, condition, detail)
    count = count + 1
    if not condition then
        failures = failures + 1
        print(string.format("FAIL: %s%s", name, detail and (" -- " .. detail) or ""))
    end
end

local function assertEqual(name, actual, expected)
    check(name, actual == expected, string.format("expected %s, got %s", tostring(expected), tostring(actual)))
end

-- Colour codes from MoxieTracker.lua. Not exposed on ns (they are formatting
-- constants, not logic), so this is the one place the test file must agree
-- with the addon on their literal values.
local GREEN = "|cff33ff33"
local YELLOW = "|cffffd200"
local RED = "|cffff3333"
local WHITE = "|cffffffff"

-- Finds a tracked entry by name so tests read naturally; CollectTracked's own
-- sort order is not what is under test here.
local function findByName(tracked, name)
    for _, entry in ipairs(tracked) do
        if entry.name == name then
            return entry
        end
    end
    return nil
end

--------------------------------------------------------------------------
-- 1. Dedupe and hidden-row precedence (MoxieTracker.lua ~334-364).
-- An entry is marked seen before the hidden check, so a hidden row cannot
-- re-enter through a later pass that identifies it a different way.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCurrency(3376, "Shard of Dundun", 5)
    -- Same currency, reachable a second time through the keyword-fallback
    -- pass, but with a link that fails to resolve -- exactly the case the
    -- name-based dedupe backstop exists for.
    fixtures.setCurrencyList({
        { id = 3376, name = "Shard of Dundun", quantity = 5, noLink = true },
    })
    MoxieTrackerDB.hidden = { ["currency:3376"] = true }

    local visible = ns.CollectTracked(false)
    check("hidden row excluded from the default view", findByName(visible, "Shard of Dundun") == nil)

    local withHidden = ns.CollectTracked(true)
    local matches = 0
    for _, entry in ipairs(withHidden) do
        if entry.name == "Shard of Dundun" then
            matches = matches + 1
        end
    end
    assertEqual("hidden row appears exactly once with includeHidden", matches, 1)

    local entry = findByName(withHidden, "Shard of Dundun")
    check("hidden row is flagged hidden", entry ~= nil and entry.hidden == true)
end

--------------------------------------------------------------------------
-- 1b. Dedupe across two ID-bearing passes (always-shown vs. bag item), no
-- hidden rows involved -- a plain double-count would be a visible bug.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCurrency(3377, "Unalloyed Abundance", 900)
    fixtures.setCurrencyList({
        { id = 3377, name = "Unalloyed Abundance", quantity = 900 },
    })

    local tracked = ns.CollectTracked(false)
    local matches = 0
    for _, entry in ipairs(tracked) do
        if entry.name == "Unalloyed Abundance" then
            matches = matches + 1
        end
    end
    assertEqual("currency found by ID and by keyword list is not duplicated", matches, 1)
end

--------------------------------------------------------------------------
-- 2. EntryKey stability. These are persisted SavedVariables keys, so their
-- exact shape matters -- a change here silently orphans a user's hidden rows.
--------------------------------------------------------------------------
do
    assertEqual("currency key form", ns.EntryKey(3376, nil, "Shard of Dundun"), "currency:3376")
    assertEqual("item key form", ns.EntryKey(nil, 245345, "Fused Vitality"), "item:245345")
    assertEqual("name-fallback key form", ns.EntryKey(nil, nil, "Some Currency"), "name:some currency")
    assertEqual("name-fallback key is lowercased", ns.EntryKey(nil, nil, "MiXeD CaSe"), "name:mixed case")
    assertEqual("currency ID takes precedence over item ID", ns.EntryKey(3376, 245345, "x"), "currency:3376")
    assertEqual("quest key form", ns.EntryKey(nil, nil, "Abundant Offerings", 89507), "quest:89507")
end

--------------------------------------------------------------------------
-- 2b. Weekly quest rows (#53): always listed, status from per-character
-- completion, fallback name while uncached, hideable, and pinned directly
-- below Shard of Dundun despite the alphabetical sort.
--------------------------------------------------------------------------
do
    fixtures.reset()

    local quest = findByName(ns.CollectTracked(), "Abundant Offerings")
    check("quest row listed with its fallback name while uncached", quest ~= nil)
    check("uncached quest row reads as not completed", quest ~= nil and quest.completed == false)
    assertEqual("quest row carries its persisted key", quest and quest.key, "quest:89507")

    fixtures.setQuest(89507, "Abundant Offerings (localized)", false)
    check("quest row uses the client's title once cached",
        findByName(ns.CollectTracked(), "Abundant Offerings (localized)") ~= nil)

    fixtures.setQuest(89507, "Abundant Offerings", true)
    quest = findByName(ns.CollectTracked(), "Abundant Offerings")
    check("completed quest row reads as completed", quest ~= nil and quest.completed == true)

    local doneColor, doneText = ns.GetQuestStatus({ completed = true })
    assertEqual("completed quest status color", doneColor, GREEN)
    assertEqual("completed quest status text", doneText, "Done")
    local openColor, openText = ns.GetQuestStatus({ completed = false })
    assertEqual("open quest status color", openColor, YELLOW)
    assertEqual("open quest status text", openText, "Not done")

    MoxieTrackerDB.hidden = { ["quest:89507"] = true }
    check("hidden quest row excluded from the default view",
        findByName(ns.CollectTracked(), "Abundant Offerings") == nil)
    quest = findByName(ns.CollectTracked(true), "Abundant Offerings")
    check("hidden quest row listed and flagged with includeHidden", quest ~= nil and quest.hidden == true)
end

do
    fixtures.reset()
    fixtures.setLearnedProfessions(101)
    fixtures.setOpenProfession(101, Enum.Profession.Alchemy)
    fixtures.closeProfession()
    fixtures.setCurrency(3256, "Artisan Alchemist's Moxie", 50)
    fixtures.setCurrency(3376, "Shard of Dundun", 5)
    fixtures.setCurrency(3377, "Unalloyed Abundance", 900)
    fixtures.setItem(245345, "Fused Vitality", 3)
    fixtures.setQuest(89507, "Abundant Offerings", false)

    local names = {}
    for _, entry in ipairs(ns.CollectTracked()) do
        table.insert(names, entry.name)
    end
    assertEqual("tracked row order with the quest pinned below Shard of Dundun", table.concat(names, " | "),
        "Artisan Alchemist's Moxie | Fused Vitality | Shard of Dundun | Abundant Offerings | Unalloyed Abundance")

    -- The pin reads its anchor's name by ID, so it holds while that row is hidden.
    MoxieTrackerDB.hidden = { ["currency:3376"] = true }
    names = {}
    for _, entry in ipairs(ns.CollectTracked()) do
        table.insert(names, entry.name)
    end
    assertEqual("quest keeps its slot while Shard of Dundun is hidden", table.concat(names, " | "),
        "Artisan Alchemist's Moxie | Fused Vitality | Abundant Offerings | Unalloyed Abundance")
end

--------------------------------------------------------------------------
-- 3. Colour thresholds.
--------------------------------------------------------------------------
do
    -- Shard of Dundun: green only at 6, red at 7-8, yellow otherwise.
    assertEqual("Shard of Dundun below threshold", ns.GetQuantityColor({ currencyID = 3376, quantity = 5 }), YELLOW)
    assertEqual("Shard of Dundun at green", ns.GetQuantityColor({ currencyID = 3376, quantity = 6 }), GREEN)
    assertEqual("Shard of Dundun at red (cap side)", ns.GetQuantityColor({ currencyID = 3376, quantity = 7 }), RED)
    assertEqual("Shard of Dundun at red (max)", ns.GetQuantityColor({ currencyID = 3376, quantity = 8 }), RED)

    -- Unalloyed Abundance: green at 800+.
    assertEqual("Unalloyed Abundance below threshold",
        ns.GetQuantityColor({ currencyID = 3377, quantity = 799 }), YELLOW)
    assertEqual("Unalloyed Abundance at threshold", ns.GetQuantityColor({ currencyID = 3377, quantity = 800 }), GREEN)

    -- Fused Vitality (item, not currency): green at 20+.
    assertEqual("Fused Vitality below threshold", ns.GetQuantityColor({ itemID = 245345, quantity = 19 }), YELLOW)
    assertEqual("Fused Vitality at threshold", ns.GetQuantityColor({ itemID = 245345, quantity = 20 }), GREEN)

    -- Moxie, matched by ID: green at 600+.
    assertEqual("Moxie by ID below threshold", ns.GetQuantityColor({ currencyID = 3256, quantity = 599 }), YELLOW)
    assertEqual("Moxie by ID at threshold", ns.GetQuantityColor({ currencyID = 3256, quantity = 600 }), GREEN)

    -- Moxie reached only through the keyword fallback (no ID match): same
    -- threshold, matched by name instead.
    assertEqual("Moxie by name below threshold",
        ns.GetQuantityColor({ name = "Future Artisan Moxie", quantity = 599 }), YELLOW)
    assertEqual("Moxie by name at threshold",
        ns.GetQuantityColor({ name = "Future Artisan Moxie", quantity = 600 }), GREEN)

    -- Anything untracked and uncolored falls back to plain white.
    assertEqual("unknown currency has no color rule",
        ns.GetQuantityColor({ currencyID = 9999, name = "Doubloons", quantity = 1 }), WHITE)
end

--------------------------------------------------------------------------
-- 4. Threshold overrides. MoxieTrackerDB.thresholds lets the options panel
-- move these three cutoffs; Shard of Dundun is deliberately not among them
-- (its rule is a fixed band tied to the currency's actual in-game cap).
--------------------------------------------------------------------------
do
    MoxieTrackerDB.thresholds = { unalloyedAbundance = 900, moxie = 700, fusedVitality = 30 }

    assertEqual("Unalloyed Abundance respects override, below",
        ns.GetQuantityColor({ currencyID = 3377, quantity = 899 }), YELLOW)
    assertEqual("Unalloyed Abundance respects override, at",
        ns.GetQuantityColor({ currencyID = 3377, quantity = 900 }), GREEN)

    assertEqual("Moxie respects override, below", ns.GetQuantityColor({ currencyID = 3256, quantity = 699 }), YELLOW)
    assertEqual("Moxie respects override, at", ns.GetQuantityColor({ currencyID = 3256, quantity = 700 }), GREEN)

    assertEqual("Fused Vitality respects override, below",
        ns.GetQuantityColor({ itemID = 245345, quantity = 29 }), YELLOW)
    assertEqual("Fused Vitality respects override, at",
        ns.GetQuantityColor({ itemID = 245345, quantity = 30 }), GREEN)

    -- Old default (600) must no longer apply once overridden.
    assertEqual("Moxie override replaces the default, not adds to it",
        ns.GetQuantityColor({ currencyID = 3256, quantity = 600 }), YELLOW)

    MoxieTrackerDB.thresholds = {}
    assertEqual("clearing thresholds falls back to the default",
        ns.GetQuantityColor({ currencyID = 3256, quantity = 600 }), GREEN)
end

--------------------------------------------------------------------------
-- 5. Slash command dispatch (cross-addon slash command standard, #37).
--------------------------------------------------------------------------
do
    fixtures.reset()

    -- The stub's generic StubObject fabricates plain functions for any
    -- unconfigured field, which ns.Refresh*Options cannot survive indexing
    -- further (it is UI wiring, not the pure logic this suite targets).
    -- Forcing IsShown() false on all three options pages (#41) keeps every
    -- handler below off that path.
    ns.generalPanel.IsShown = function() return false end
    ns.thresholdsPanel.IsShown = function() return false end
    ns.charactersPanel.IsShown = function() return false end
    ns.characterProfessionsPanel.IsShown = function() return false end
    ns.concentrationPanel.IsShown = function() return false end
    ns.concentrationProfessionsPanel.IsShown = function() return false end

    local originalPrint = print
    local printedLines

    local function dispatch(msg)
        printedLines = {}
        print = function(line) table.insert(printedLines, line) end
        SlashCmdList["MOXIETRACKER"](msg)
        print = originalPrint
    end

    local function firstLineHas(needle)
        return printedLines[1] ~= nil and printedLines[1]:find(needle, 1, true) ~= nil
    end

    fixtures.clearOpenedCategory()
    dispatch("")
    check("bare command opens the options panel (S2)", fixtures.openedCategory() ~= nil)

    fixtures.clearOpenedCategory()
    dispatch("options")
    check("options opens the same way as bare", fixtures.openedCategory() ~= nil)

    dispatch("bogus")
    check("an unknown command names what was unrecognised (S4)", firstLineHas("Unknown command: bogus"))
    check("an unknown command falls back to the full help list", #printedLines > 1)

    dispatch("help")
    check("help prints no 'unknown command' line", not firstLineHas("Unknown command"))
    check("help prints the same list an unknown command falls back to", #printedLines > 1)

    MoxieTrackerDB.debugLogging = false
    dispatch("debug")
    assertEqual("bare debug toggles the current state", MoxieTrackerDB.debugLogging, true)
    dispatch("debug")
    assertEqual("bare debug toggles back", MoxieTrackerDB.debugLogging, false)

    dispatch("debug on")
    assertEqual("debug on sets the state explicitly", MoxieTrackerDB.debugLogging, true)
    dispatch("debug off")
    assertEqual("debug off sets the state explicitly", MoxieTrackerDB.debugLogging, false)

    MoxieTrackerDB.debugLogging = true
    dispatch("debug maybe")
    assertEqual("an invalid debug value is rejected instead of applied (S12)", MoxieTrackerDB.debugLogging, true)
    check("an invalid debug value is reported", firstLineHas("expected 'on', 'off' or 'dump'"))

    dispatch("debug dump")
    check("debug dump still prints the diagnostic block, not lost in the rename", #printedLines > 3)

    dispatch("reset")
    check("bare reset prints usage instead of doing nothing", firstLineHas("Usage: /moxie reset"))

    MoxieTrackerDB.hidden = { ["currency:9999"] = true }
    ns.SetCharacterMuted("Borin-Stormrage", true)
    ns.SetConcentrationProfessionMuted("Borin-Stormrage", "Alchemy", true)
    MoxieTrackerDB.hideMoxie = true
    MoxieTrackerDB.hideKnowledgeWindow = true
    MoxieTrackerDB.hideConcentrationWindow = true
    MoxieTrackerDB.thresholds = { moxie = 700 }
    MoxieTrackerDB.hideConcentrationUnderThreshold = true
    MoxieTrackerDB.debugLogging = true
    ns.frame.pinned = true
    dispatch("reset settings")
    assertEqual("reset settings clears hidden rows", next(MoxieTrackerDB.hidden), nil)
    assertEqual("reset settings clears muted knowledge characters", next(MoxieTrackerDB.mutedCharacters), nil)
    assertEqual("reset settings clears muted knowledge professions", next(MoxieTrackerDB.mutedProfessions), nil)
    assertEqual("reset settings clears muted concentration characters",
        next(MoxieTrackerDB.mutedConcentrationCharacters), nil)
    assertEqual("reset settings clears muted concentration professions",
        next(MoxieTrackerDB.mutedConcentrationProfessions), nil)
    assertEqual("reset settings clears the master Moxie toggle", MoxieTrackerDB.hideMoxie, nil)
    assertEqual("reset settings clears the Knowledge Points window toggle", MoxieTrackerDB.hideKnowledgeWindow, nil)
    assertEqual("reset settings clears the Concentration window toggle", MoxieTrackerDB.hideConcentrationWindow, nil)
    assertEqual("reset settings clears threshold overrides", next(MoxieTrackerDB.thresholds), nil)
    assertEqual("reset settings clears the Concentration under-threshold display toggle",
        MoxieTrackerDB.hideConcentrationUnderThreshold, nil)
    assertEqual("reset settings clears debug logging", MoxieTrackerDB.debugLogging, nil)
    assertEqual("reset settings unpins the panel, but does not move it (S9 split)", ns.frame.pinned, false)

    ns.SetOffset("main", 99, 99)
    dispatch("reset position")
    check("reset position reports what it did", firstLineHas("position reset"))
    assertEqual("reset position clears the saved offset, reset settings does not touch it",
        MoxieTrackerDB.windows.main, nil)

    dispatch("status")
    check("status prints a multi-line settings summary", #printedLines >= 3)

    dispatch("version")
    check("version prints the addon version", firstLineHas("v0.0.0-test"))

    -- Unchanged, addon-specific command (kept as-is per #37's deviation list).
    -- "pin" is not exercised here: flipping it true drives RefreshVisibility
    -- into the full render path, which needs real font-string metrics the
    -- generic frame stub cannot fabricate -- a stub-fidelity gap, not
    -- something this change touches.
    dispatch("showall")
    check("showall still works", firstLineHas("every row is visible again"))
end

--------------------------------------------------------------------------
-- 6. Knowledge points roster (#38).
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    -- Only three of the eleven professions have any unspent Knowledge; the
    -- other eight are never learned, matching a character who hasn't
    -- touched those professions.
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setOpenProfession(101, Enum.Profession.Mining, 0)
    fixtures.setOpenProfession(102, Enum.Profession.Tailoring, 0)
    fixtures.setLearnedProfessions(100, 101, 102)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 3) -- Alchemy
    fixtures.setCurrency(3158, "Mining Knowledge", 5)  -- Mining
    fixtures.setCurrency(3160, "Tailoring Knowledge", 2) -- Tailoring

    assertEqual("unspent knowledge sums across every tracked profession",
        ns.CollectUnspentKnowledge(), 10)

    local byProfession = ns.CollectUnspentKnowledgeByProfession()
    assertEqual("per-profession breakdown excludes professions at 0", #byProfession, 3)
    assertEqual("per-profession breakdown is name-sorted", byProfession[1].name, "Alchemy")
    assertEqual("per-profession breakdown carries each profession's own points", byProfession[1].points, 3)
    assertEqual("per-profession breakdown, second entry", byProfession[2].name, "Mining")
    assertEqual("per-profession breakdown, third entry", byProfession[3].name, "Tailoring")
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 7)

    local key, name = ns.GetCharacterKey()
    assertEqual("character key includes the realm", key, "Alaria-Stormrage")
    assertEqual("character key also returns the bare name", name, "Alaria")

    ns.SnapshotKnowledge()
    assertEqual("snapshot records the current character under its key",
        MoxieTrackerDB.knowledge[key].points, 7)
    assertEqual("snapshot records the display name", MoxieTrackerDB.knowledge[key].name, "Alaria")
    assertEqual("snapshot records the per-profession breakdown",
        #MoxieTrackerDB.knowledge[key].professions, 1)
    assertEqual("the saved breakdown's profession is named",
        MoxieTrackerDB.knowledge[key].professions[1].name, "Alchemy")
end

--------------------------------------------------------------------------
-- 6a. Durable learned-professions fallback (#46). GetProfessions() is
-- confirmed to go dark at logout in the real client; ns._learnedProfessionsCache
-- covers that within a session, but a character whose session-local cache
-- was never warmed before its own logout used to write a permanently empty
-- Knowledge `professions` breakdown, silently dropping that character from
-- the Character Professions options page forever.
-- MoxieTrackerDB.learnedProfessions is the cross-session fallback tier that
-- fixes that -- once a live read has ever succeeded, the answer survives a
-- session where neither the live read nor the session-local cache do.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Borin", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)

    check("Alchemy reads as learned on a live read", ns.IsProfessionLearned(Enum.Profession.Alchemy))
    local key = ns.GetCharacterKey()
    check("the live read is persisted to SavedVariables",
        MoxieTrackerDB.learnedProfessions and MoxieTrackerDB.learnedProfessions[key]
            and MoxieTrackerDB.learnedProfessions[key][Enum.Profession.Alchemy] == true)

    -- Simulate the API going dark (e.g. at logout) with no session-local
    -- cache either -- only the persisted fallback is left to answer from.
    fixtures.setLearnedProfessions()
    ns._learnedProfessionsCache = {}
    check("still reads as learned via the persisted fallback when both the live read and the session cache miss",
        ns.IsProfessionLearned(Enum.Profession.Alchemy))
end

do
    fixtures.reset()

    -- A different character's login already snapshotted some points.
    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = { name = "Borin", points = 12 },
    }

    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 4)

    local roster = ns.CollectKnowledgeRoster()
    assertEqual("roster includes both the current and a previously-seen character", #roster, 2)
    assertEqual("roster is sorted by name", roster[1].name, "Alaria")
    assertEqual("the current character's entry is always present", roster[1].points, 4)
    assertEqual("a saved character's entry carries over", roster[2].name, "Borin")
    assertEqual("a saved character's points come from storage, not live currency", roster[2].points, 12)
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    -- The current character's own saved snapshot is stale (5); live currency
    -- has since changed (9). The roster must report the live value, not the
    -- stale one -- the whole point of not waiting for the next login.
    MoxieTrackerDB.knowledge = {
        ["Alaria-Stormrage"] = { name = "Alaria", points = 5 },
    }
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 9)

    local roster = ns.CollectKnowledgeRoster()
    assertEqual("the current character's roster entry is live, not the stale snapshot",
        roster[1].points, 9)
end

--------------------------------------------------------------------------
-- 6b. Zero-point trained professions stay visible for muting (#42
-- follow-up). ns.CollectUnspentKnowledgeByProfession() filters zero-point
-- professions out for the floating window's own display, but that same
-- filtering used to be baked into the shared collector, so the Character
-- Professions options page (which lists a profession specifically to offer
-- muting it, whether or not it currently has unspent points) never saw a
-- trained profession sitting at 0 -- the exact bug reported: "the list on
-- character professions seems very short." ns.CollectKnowledgeByProfession()
-- is now the zero-inclusive source of truth; the unspent-only collector is a
-- thin >0 filter over it.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setOpenProfession(101, Enum.Profession.Mining, 0)
    fixtures.setLearnedProfessions(100, 101)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 3) -- Alchemy: has unspent points
    fixtures.setCurrency(3158, "Mining Knowledge", 0)  -- Mining: trained, but 0 unspent

    local byProfession = ns.CollectKnowledgeByProfession()
    assertEqual("the zero-inclusive collector lists every trained profession", #byProfession, 2)
    assertEqual("first entry is name-sorted", byProfession[1].name, "Alchemy")
    assertEqual("second entry is the zero-point one", byProfession[2].name, "Mining")
    assertEqual("the zero-point profession really does carry 0", byProfession[2].points, 0)

    local unspentOnly = ns.CollectUnspentKnowledgeByProfession()
    assertEqual("the display-only filter still excludes the zero-point profession", #unspentOnly, 1)
    assertEqual("...leaving only the one with unspent points", unspentOnly[1].name, "Alchemy")

    ns.SnapshotKnowledge()
    local key = ns.GetCharacterKey()
    local saved = MoxieTrackerDB.knowledge[key].professions
    assertEqual("a fresh snapshot persists the zero-point profession too", #saved, 2)

    local roster = ns.CollectKnowledgeProfessionRoster()
    local names = {}
    for _, row in ipairs(roster) do
        names[row.professionName] = true
    end
    check("the options-panel roster offers the zero-point profession for muting",
        names["Mining"] == true)
end

--------------------------------------------------------------------------
-- 7. Muted characters (#38 follow-up). A muted character is dropped from
-- the roster everywhere except the options panel's own list, which needs
-- to keep showing it (unchecked) to offer un-muting it.
--------------------------------------------------------------------------
do
    fixtures.reset()

    assertEqual("a character starts unmuted", ns.IsCharacterMuted("Borin-Stormrage"), false)
    ns.SetCharacterMuted("Borin-Stormrage", true)
    assertEqual("SetCharacterMuted(true) marks the character muted",
        ns.IsCharacterMuted("Borin-Stormrage"), true)
    ns.SetCharacterMuted("Borin-Stormrage", false)
    assertEqual("SetCharacterMuted(false) clears it again", ns.IsCharacterMuted("Borin-Stormrage"), false)
end

do
    fixtures.reset()
    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = { name = "Borin", points = 12 },
    }
    ns.SetCharacterMuted("Borin-Stormrage", true)

    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)
    fixtures.setCurrency(3150, "Alchemy Knowledge", 4)

    local roster = ns.CollectKnowledgeRoster()
    assertEqual("a muted character is excluded from the default roster", #roster, 1)
    assertEqual("the unmuted current character remains", roster[1].name, "Alaria")

    local withMuted = ns.CollectKnowledgeRoster(true)
    assertEqual("includeMuted=true keeps the muted character listed", #withMuted, 2)
    local borin
    for _, entry in ipairs(withMuted) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("the muted character's entry is flagged muted", borin ~= nil and borin.muted == true)
    check("the unmuted character's entry is not flagged muted",
        withMuted[1].name == "Alaria" and withMuted[1].muted == false)
end

--------------------------------------------------------------------------
-- 7b. Muted characters, Concentration (#40). The exact same whole-character
-- mute as Knowledge's above, just against Concentration's own independent
-- mutedConcentrationCharacters table -- muting a character's Concentration
-- must never touch their Knowledge mute state, and vice versa.
--------------------------------------------------------------------------
do
    fixtures.reset()

    assertEqual("a character starts unmuted", ns.IsConcentrationCharacterMuted("Borin-Stormrage"), false)
    ns.SetConcentrationCharacterMuted("Borin-Stormrage", true)
    assertEqual("SetConcentrationCharacterMuted(true) marks the character muted",
        ns.IsConcentrationCharacterMuted("Borin-Stormrage"), true)
    ns.SetConcentrationCharacterMuted("Borin-Stormrage", false)
    assertEqual("SetConcentrationCharacterMuted(false) clears it again",
        ns.IsConcentrationCharacterMuted("Borin-Stormrage"), false)

    -- The two rosters mute independently.
    ns.SetCharacterMuted("Borin-Stormrage", true)
    assertEqual("muting Knowledge does not mute Concentration",
        ns.IsConcentrationCharacterMuted("Borin-Stormrage"), false)
    ns.SetConcentrationCharacterMuted("Borin-Stormrage", true)
    assertEqual("muting Concentration does not un-mute Knowledge",
        ns.IsCharacterMuted("Borin-Stormrage"), true)
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    fixtures.setLearnedProfessions(100)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(5000, "Alchemy Concentration", 250, 1000, 600000)

    MoxieTrackerDB.concentration = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            professions = { Alchemy = { quantity = 100, maxQuantity = 1000, rechargeMS = 600000,
                lastUpdated = 1000000 } },
        },
    }
    ns.SetConcentrationCharacterMuted("Borin-Stormrage", true)

    local roster = ns.CollectConcentrationRoster()
    assertEqual("a muted character is excluded from the default roster", #roster, 1)
    assertEqual("the unmuted current character remains", roster[1].name, "Alaria")

    local withMuted = ns.CollectConcentrationRoster(true)
    assertEqual("includeMuted=true keeps the muted character listed", #withMuted, 2)
    local borin
    for _, entry in ipairs(withMuted) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("the muted character's entry is flagged muted", borin ~= nil and borin.muted == true)
end

--------------------------------------------------------------------------
-- 8. Per-profession breakdown on the roster (the "show it indented per
-- profession" follow-up to #38).
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 0)
    fixtures.setOpenProfession(101, Enum.Profession.Tailoring, 0)
    fixtures.setLearnedProfessions(100, 101)
    fixtures.setCurrency(3153, "Engineering Knowledge", 2) -- Engineering
    fixtures.setCurrency(3160, "Tailoring Knowledge", 2)   -- Tailoring

    local roster = ns.CollectKnowledgeRoster()
    assertEqual("the current character's roster entry carries its breakdown", #roster[1].professions, 2)
    assertEqual("current character total still sums the breakdown", roster[1].points, 4)
    assertEqual("breakdown entry is name-sorted, first", roster[1].professions[1].name, "Engineering")
    assertEqual("breakdown entry is name-sorted, second", roster[1].professions[2].name, "Tailoring")
end

do
    fixtures.reset()

    -- A character saved before the per-profession breakdown existed: only
    -- `points` and `name`, no `professions` field. Must not error, and must
    -- still report its total.
    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = { name = "Borin", points = 9 },
    }
    fixtures.setCharacter("Alaria", "Stormrage")

    local roster = ns.CollectKnowledgeRoster()
    local borin
    for _, entry in ipairs(roster) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("a pre-breakdown character entry still appears", borin ~= nil)
    check("its professions field is absent rather than fabricated", borin ~= nil and borin.professions == nil)
    assertEqual("its total still comes through", borin and borin.points, 9)
end

--------------------------------------------------------------------------
-- 9. Per-character profession muting (options panel follow-up to #38).
-- Finer-grained than character muting: hides one profession's points for
-- one character without dropping the whole character from the roster.
--------------------------------------------------------------------------
do
    fixtures.reset()

    assertEqual("a profession starts unmuted",
        ns.IsKnowledgeProfessionMuted("Borin-Stormrage", "Mining"), false)
    ns.SetKnowledgeProfessionMuted("Borin-Stormrage", "Mining", true)
    assertEqual("SetKnowledgeProfessionMuted(true) marks it muted",
        ns.IsKnowledgeProfessionMuted("Borin-Stormrage", "Mining"), true)
    assertEqual("a different profession for the same character is unaffected",
        ns.IsKnowledgeProfessionMuted("Borin-Stormrage", "Tailoring"), false)
    assertEqual("the same profession for a different character is unaffected",
        ns.IsKnowledgeProfessionMuted("Alaria-Stormrage", "Mining"), false)
    ns.SetKnowledgeProfessionMuted("Borin-Stormrage", "Mining", false)
    assertEqual("SetKnowledgeProfessionMuted(false) clears it again",
        ns.IsKnowledgeProfessionMuted("Borin-Stormrage", "Mining"), false)
end

do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 0)
    fixtures.setOpenProfession(101, Enum.Profession.Tailoring, 0)
    fixtures.setLearnedProfessions(100, 101)
    fixtures.setCurrency(3153, "Engineering Knowledge", 2) -- Engineering
    fixtures.setCurrency(3160, "Tailoring Knowledge", 3)   -- Tailoring

    local key = ns.GetCharacterKey()
    ns.SetKnowledgeProfessionMuted(key, "Engineering", true)

    local roster = ns.CollectKnowledgeRoster()
    assertEqual("a muted profession is dropped from the live breakdown", #roster[1].professions, 1)
    assertEqual("the remaining profession is the unmuted one", roster[1].professions[1].name, "Tailoring")
    assertEqual("the character's total excludes the muted profession's points", roster[1].points, 3)
end

do
    fixtures.reset()

    -- A different character's stored snapshot has two professions; one is
    -- muted after the fact, without that character logging in again.
    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            points = 15,
            professions = {
                { name = "Alchemy", points = 6 },
                { name = "Mining", points = 9 },
            },
        },
    }
    ns.SetKnowledgeProfessionMuted("Borin-Stormrage", "Mining", true)

    fixtures.setCharacter("Alaria", "Stormrage")

    local roster = ns.CollectKnowledgeRoster()
    local borin
    for _, entry in ipairs(roster) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("the stored character still appears", borin ~= nil)
    assertEqual("its muted profession is dropped without a new login", borin and #borin.professions, 1)
    assertEqual("its remaining profession is the unmuted one", borin and borin.professions[1].name, "Alchemy")
    assertEqual("its total is re-summed from what's left, not the stored total", borin and borin.points, 6)
end

do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setCurrency(3153, "Engineering Knowledge", 2)

    -- A pre-breakdown legacy entry (no `professions` field) can't be filtered
    -- by profession -- nothing to check it against -- so it must pass
    -- through untouched rather than erroring.
    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = { name = "Borin", points = 9 },
    }

    local roster = ns.CollectKnowledgeRoster()
    local borin
    for _, entry in ipairs(roster) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("a pre-breakdown entry is unaffected by profession muting",
        borin ~= nil and borin.professions == nil and borin.points == 9)
end

do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 0)
    fixtures.setOpenProfession(101, Enum.Profession.Tailoring, 0)
    fixtures.setLearnedProfessions(100, 101)
    fixtures.setCurrency(3153, "Engineering Knowledge", 2)
    fixtures.setCurrency(3160, "Tailoring Knowledge", 3)

    MoxieTrackerDB.knowledge = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            points = 4,
            professions = { { name = "Mining", points = 4 } },
        },
    }
    ns.SetKnowledgeProfessionMuted("Tharavol-Stormrage", "Engineering", true)
    ns.SetCharacterMuted("Borin-Stormrage", true)

    local list = ns.CollectKnowledgeProfessionRoster()
    assertEqual("a fully muted character contributes no rows", #list, 2)
    assertEqual("rows are sorted by character then profession", list[1].professionName, "Engineering")
    check("a muted profession is listed but flagged muted",
        list[1].characterName == "Tharavol" and list[1].muted == true)
    check("an unmuted profession is listed and flagged unmuted",
        list[2].professionName == "Tailoring" and list[2].muted == false)
end

--------------------------------------------------------------------------
-- 9b. Per-profession muting, Concentration (#40). Mirrors 9 above against
-- Concentration's own independent mutedConcentrationProfessions table.
--------------------------------------------------------------------------
do
    fixtures.reset()

    assertEqual("a profession starts unmuted",
        ns.IsConcentrationProfessionMuted("Borin-Stormrage", "Mining"), false)
    ns.SetConcentrationProfessionMuted("Borin-Stormrage", "Mining", true)
    assertEqual("SetConcentrationProfessionMuted(true) marks it muted",
        ns.IsConcentrationProfessionMuted("Borin-Stormrage", "Mining"), true)
    assertEqual("a different profession for the same character is unaffected",
        ns.IsConcentrationProfessionMuted("Borin-Stormrage", "Tailoring"), false)
    assertEqual("the same profession for a different character is unaffected",
        ns.IsConcentrationProfessionMuted("Alaria-Stormrage", "Mining"), false)
    ns.SetConcentrationProfessionMuted("Borin-Stormrage", "Mining", false)
    assertEqual("SetConcentrationProfessionMuted(false) clears it again",
        ns.IsConcentrationProfessionMuted("Borin-Stormrage", "Mining"), false)
end

do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 5000)
    fixtures.setLearnedProfessions(100, 200)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(5000, "Engineering Concentration", 200, 1000, 600000)
    fixtures.setOpenProfession(200, Enum.Profession.Tailoring, 6000)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(6000, "Tailoring Concentration", 300, 1000, 600000)

    local key = ns.GetCharacterKey()
    ns.SetConcentrationProfessionMuted(key, "Engineering", true)

    local roster = ns.CollectConcentrationRoster()
    assertEqual("a muted profession is dropped from the live roster", #roster[1].professions, 1)
    assertEqual("the remaining profession is the unmuted one", roster[1].professions[1].name, "Tailoring")

    local withMuted = ns.CollectConcentrationRoster(true)
    assertEqual("includeMuted=true keeps both professions listed", #withMuted[1].professions, 2)
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    -- A different character's stored snapshot has two professions; one is
    -- muted after the fact, without that character logging in again.
    MoxieTrackerDB.concentration = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            professions = {
                Alchemy = { quantity = 100, maxQuantity = 1000, rechargeMS = 600000, lastUpdated = 1000000 },
                Mining = { quantity = 200, maxQuantity = 1000, rechargeMS = 600000, lastUpdated = 1000000 },
            },
        },
    }
    ns.SetConcentrationProfessionMuted("Borin-Stormrage", "Mining", true)

    local roster = ns.CollectConcentrationRoster()
    local borin
    for _, entry in ipairs(roster) do
        if entry.name == "Borin" then
            borin = entry
        end
    end
    check("the stored character still appears", borin ~= nil)
    assertEqual("its muted profession is dropped without a new login", borin and #borin.professions, 1)
    assertEqual("its remaining profession is the unmuted one", borin and borin.professions[1].name, "Alchemy")
end

do
    fixtures.reset()
    fixtures.setCharacter("Tharavol", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 5000)
    fixtures.setLearnedProfessions(100)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(5000, "Engineering Concentration", 200, 1000, 600000)

    MoxieTrackerDB.concentration = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            professions = { Mining = { quantity = 50, maxQuantity = 1000, rechargeMS = 600000,
                lastUpdated = 1000000 } },
        },
    }
    ns.SetConcentrationProfessionMuted("Tharavol-Stormrage", "Engineering", true)
    ns.SetConcentrationCharacterMuted("Borin-Stormrage", true)

    local list = ns.CollectConcentrationProfessionRoster()
    assertEqual("a fully muted character contributes no rows", #list, 1)
    assertEqual("the remaining row is the unmuted character's profession", list[1].professionName, "Engineering")
    check("a muted profession is listed but flagged muted",
        list[1].characterName == "Tharavol" and list[1].muted == true)
end

--------------------------------------------------------------------------
-- 10. Per-window offsets (#40). Main keeps a numeric default; Knowledge and
-- Concentration have none here -- ns.GetOffset returns nil,nil for them
-- until dragged, since their fallback is a live frame anchor the UI file
-- owns, not a number this file's tests can see.
--------------------------------------------------------------------------
do
    fixtures.reset()

    local mainX, mainY = ns.GetOffset("main")
    check("main has a numeric default offset", type(mainX) == "number" and type(mainY) == "number")

    local knowledgeX, knowledgeY = ns.GetOffset("knowledge")
    assertEqual("knowledge has no numeric default before being dragged", knowledgeX, nil)
    assertEqual("knowledge has no numeric default before being dragged (y)", knowledgeY, nil)

    ns.SetOffset("knowledge", 12, -34)
    local x, y = ns.GetOffset("knowledge")
    assertEqual("a stored offset is returned once set", x, 12)
    assertEqual("a stored offset is returned once set (y)", y, -34)

    ns.ClearOffset("knowledge")
    local clearedX = ns.GetOffset("knowledge")
    assertEqual("clearing the offset removes it again", clearedX, nil)

    -- Each window's offset is independent.
    ns.SetOffset("main", 1, 2)
    ns.SetOffset("knowledge", 3, 4)
    ns.SetOffset("concentration", 5, 6)
    local mx = ns.GetOffset("main")
    local kx = ns.GetOffset("knowledge")
    local cx = ns.GetOffset("concentration")
    assertEqual("main's offset is unaffected by the others", mx, 1)
    assertEqual("knowledge's offset is unaffected by the others", kx, 3)
    assertEqual("concentration's offset is unaffected by the others", cx, 5)
end

do
    -- Pre-#40 SavedVariables migration: a single top-level offsetX/offsetY
    -- becomes windows.main, and the old fields are dropped.
    fixtures.reset()
    MoxieTrackerDB.offsetX, MoxieTrackerDB.offsetY = 7, -8

    ns.MigrateWindowOffset()

    assertEqual("the old offsetX field is dropped after migration", MoxieTrackerDB.offsetX, nil)
    assertEqual("the old offsetY field is dropped after migration", MoxieTrackerDB.offsetY, nil)
    local x, y = ns.GetOffset("main")
    assertEqual("the migrated value is readable as the main window's offset", x, 7)
    assertEqual("the migrated value is readable as the main window's offset (y)", y, -8)
end

--------------------------------------------------------------------------
-- 10b. Anchor side (#47). A window dragged to rest on the crafting frame's
-- left side needs to track the frame's TOPLEFT, not its TOPRIGHT -- see
-- ns.ComputeAnchorSide's own comment in the Config file for why (the
-- crafting frame resizes across its own tabs, confirmed live in-game).
--------------------------------------------------------------------------
do
    check("clearly right of the frame reads as right",
        ns.ComputeAnchorSide(500, 600, 0, 300) == "right")
    check("clearly left of the frame reads as left",
        ns.ComputeAnchorSide(0, 100, 300, 600) == "left")
    check("touching the frame's left edge exactly still reads as left (window's right == frame's left)",
        ns.ComputeAnchorSide(0, 300, 300, 600) == "left")
    check("overlapping, window center left of the frame's center reads as left",
        ns.ComputeAnchorSide(0, 250, 200, 600) == "left")
    check("overlapping, window center right of the frame's center reads as right",
        ns.ComputeAnchorSide(350, 700, 200, 600) == "right")
    check("an exact center tie defaults to right, same as every offset meant before \"left\" existed",
        ns.ComputeAnchorSide(200, 400, 100, 500) == "right")
end

--------------------------------------------------------------------------
-- 10c. ns.GetOffset/ns.SetOffset carry a side (#47). A stored side survives
-- a 2-arg SetOffset call (the options panel's manual X/Y edit boxes never
-- pass one) instead of silently reverting a left-docked window to "right";
-- an offset that has never had a side set at all still reads as "right",
-- so nothing changes for every offset saved before "left" existed.
--------------------------------------------------------------------------
do
    fixtures.reset()

    ns.SetOffset("concentration", -900, -50, "left")
    local x, y, side = ns.GetOffset("concentration")
    assertEqual("a stored left offset's x is returned", x, -900)
    assertEqual("a stored left offset's y is returned", y, -50)
    assertEqual("a stored left offset's side is returned", side, "left")

    -- The options panel's Position row commits x/y only.
    ns.SetOffset("concentration", -950, -60)
    local _, _, sideAfter2ArgCommit = ns.GetOffset("concentration")
    assertEqual("a 2-arg SetOffset preserves the previously stored side", sideAfter2ArgCommit, "left")

    ns.SetOffset("knowledge", 10, -20)
    local _, _, defaultSide = ns.GetOffset("knowledge")
    assertEqual("an offset that never had a side set reads as right", defaultSide, "right")

    local _, _, mainSide = ns.GetOffset("main")
    assertEqual("main's numeric default also reads as right", mainSide, "right")
end

--------------------------------------------------------------------------
-- 11. Duration formatting (#40).
--------------------------------------------------------------------------
do
    assertEqual("nil seconds reads as at cap", ns.FormatDuration(nil), "at cap")
    assertEqual("zero seconds reads as at cap", ns.FormatDuration(0), "at cap")
    assertEqual("negative seconds reads as at cap", ns.FormatDuration(-5), "at cap")
    assertEqual("under a minute rounds down to 0m", ns.FormatDuration(30), "0m")
    assertEqual("whole minutes", ns.FormatDuration(120), "2m")
    assertEqual("hours and minutes", ns.FormatDuration(3 * 3600 + 15 * 60), "3h 15m")
    assertEqual("days and hours, minutes dropped", ns.FormatDuration(2 * 86400 + 5 * 3600 + 40 * 60), "2d 5h")
end

--------------------------------------------------------------------------
-- 12. Concentration coloring (#40): per-profession green threshold, red at
-- the real cap (never a hardcoded 1000), yellow otherwise.
--------------------------------------------------------------------------
do
    fixtures.reset()
    assertEqual("below the profession's threshold is yellow",
        ns.GetConcentrationColor("Alchemy", 299, 1000), YELLOW)
    assertEqual("at the profession's default threshold (300) is green",
        ns.GetConcentrationColor("Alchemy", 300, 1000), GREEN)
    assertEqual("at the real cap is red even though it is also above threshold",
        ns.GetConcentrationColor("Alchemy", 1000, 1000), RED)
    assertEqual("an undiscovered currency (maxQuantity 0) has no color rule",
        ns.GetConcentrationColor("Alchemy", 0, 0), WHITE)

    MoxieTrackerDB.thresholds = { ["concentration:Alchemy"] = 500 }
    assertEqual("a per-profession override applies", ns.GetConcentrationColor("Alchemy", 499, 1000), YELLOW)
    assertEqual("a per-profession override applies, at", ns.GetConcentrationColor("Alchemy", 500, 1000), GREEN)
    assertEqual("a different profession is unaffected by another's override",
        ns.GetConcentrationColor("Tailoring", 400, 1000), GREEN)
    MoxieTrackerDB.thresholds = {}
end

--------------------------------------------------------------------------
-- 13. Concentration discovery, snapshot, projection, and roster (#40).
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    -- No profession window open: nothing to discover.
    assertEqual("discovery is a no-op with no profession open", ns.DiscoverConcentrationCurrencyID(), nil)

    -- Alchemy's crafting window is open; skill line 100 resolves to
    -- currency 5000 for the Alchemy enum this environment's stub defines.
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    local professionName, currencyID = ns.DiscoverConcentrationCurrencyID()
    assertEqual("discovery reports the profession name", professionName, "Alchemy")
    assertEqual("discovery reports the currency ID", currencyID, 5000)
    assertEqual("discovery persists the mapping", MoxieTrackerDB.concentrationCurrencyIDs.Alchemy, 5000)

    -- A gathering profession (not in ns.CONCENTRATION_PROFESSIONS) has
    -- nothing to discover, even with a currency ID resolvable.
    fixtures.setOpenProfession(101, Enum.Profession.Mining, 6000)
    assertEqual("a gathering profession's discovery is a no-op", ns.DiscoverConcentrationCurrencyID(), nil)

    -- The expansion filter set to an older expansion (skill line 90, its own
    -- currency 4000) while 100 is newest: the stored ID must not change.
    fixtures.setOpenProfession(90, Enum.Profession.Alchemy, 4000)
    fixtures.setNewestSkillLine(100)
    assertEqual("an older expansion's discovery is a no-op", ns.DiscoverConcentrationCurrencyID(), nil)
    assertEqual("an older expansion keeps the newest ID", MoxieTrackerDB.concentrationCurrencyIDs.Alchemy, 5000)

    -- GetConcentrationCurrencyID is not nilable: 0 means none, and is not stored.
    fixtures.setOpenProfession(102, Enum.Profession.Tailoring, 0)
    assertEqual("a currency ID of 0 is a no-op", ns.DiscoverConcentrationCurrencyID(), nil)
    assertEqual("a currency ID of 0 is not stored", MoxieTrackerDB.concentrationCurrencyIDs.Tailoring, nil)

    -- The crafting window's skill-line selection replaces a stale ID at once,
    -- without waiting for a currency or bag event. The tracker window is hidden
    -- so the callback skips rendering, which the stub frames cannot measure.
    ns.frame.IsShown = function() return false end
    MoxieTrackerDB.concentrationCurrencyIDs.Tailoring = 3048
    fixtures.setOpenProfession(2918, Enum.Profession.Tailoring, 3168)
    fixtures.triggerEventRegistry("Professions.ProfessionSelected")
    assertEqual("ProfessionSelected rediscovers the current ID",
        MoxieTrackerDB.concentrationCurrencyIDs.Tailoring, 3168)
    ns.frame.IsShown = nil
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    fixtures.setLearnedProfessions(100)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(5000, "Alchemy Concentration", 250, 1000, 600000) -- 600000ms = 10 minutes/point
    fixtures.setServerTime(1000000)

    local live = ns.CollectConcentrationForProfession("Alchemy")
    assertEqual("live read reports the current quantity", live.quantity, 250)
    assertEqual("live read reports the real cap", live.maxQuantity, 1000)
    assertEqual("live read reports the recharge interval", live.rechargeMS, 600000)

    ns.SnapshotConcentration()
    local key = ns.GetCharacterKey()
    local saved = MoxieTrackerDB.concentration[key].professions.Alchemy
    assertEqual("snapshot records the quantity", saved.quantity, 250)
    assertEqual("snapshot records the cap", saved.maxQuantity, 1000)
    assertEqual("snapshot records the recharge interval", saved.rechargeMS, 600000)
    assertEqual("snapshot records the server-time timestamp", saved.lastUpdated, 1000000)
end

do
    -- Projection: 10 minutes (600s) per point, starting at 250/1000, 3000
    -- seconds elapsed = 5 points regenerated.
    local snapshot = { quantity = 250, maxQuantity = 1000, rechargeMS = 600000, lastUpdated = 1000000 }
    fixtures.reset()
    fixtures.setServerTime(1000000 + 3000)

    local current, secondsUntilCap = ns.ProjectConcentration(snapshot)
    assertEqual("projection advances by elapsed time / recharge interval", current, 255)
    assertEqual("time until cap reflects the remaining points at the same rate",
        secondsUntilCap, (1000 - 255) * 600)

    -- Already at cap: no further growth, zero seconds remaining.
    fixtures.setServerTime(1000000 + 1000000)
    local cappedCurrent, cappedSeconds = ns.ProjectConcentration(snapshot)
    assertEqual("projection never exceeds the cap", cappedCurrent, 1000)
    assertEqual("time until cap is zero once capped", cappedSeconds, 0)

    -- No recharge interval known (undiscovered currency): nothing to
    -- project, and no crash from dividing by zero.
    fixtures.setServerTime(1000000 + 3000)
    local staticCurrent, staticSeconds = ns.ProjectConcentration({ quantity = 5, maxQuantity = 0, rechargeMS = 0,
        lastUpdated = 1000000 })
    assertEqual("no recharge interval means no projected growth", staticCurrent, 5)
    assertEqual("no recharge interval means no time-until-cap either", staticSeconds, nil)
end

do
    -- Roster: current character live (not projected), another character's
    -- entry projected forward from its stored snapshot.
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    fixtures.setLearnedProfessions(100)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(5000, "Alchemy Concentration", 250, 1000, 600000)
    fixtures.setServerTime(1000000)

    MoxieTrackerDB.concentration = {
        ["Borin-Stormrage"] = {
            name = "Borin",
            professions = {
                Alchemy = { quantity = 100, maxQuantity = 1000, rechargeMS = 600000, lastUpdated = 1000000 - 6000 },
            },
        },
    }

    local roster = ns.CollectConcentrationRoster()
    assertEqual("roster includes both the current and a previously-seen character", #roster, 2)
    assertEqual("roster is sorted by name", roster[1].name, "Alaria")

    local alaria, borin
    for _, entry in ipairs(roster) do
        if entry.name == "Alaria" then
            alaria = entry
        elseif entry.name == "Borin" then
            borin = entry
        end
    end

    assertEqual("the current character's entry is live, not projected", alaria.professions[1].current, 250)
    -- Borin: 6000 seconds elapsed at 600s/point = 10 points regenerated.
    assertEqual("an offline character's entry is projected forward from its snapshot",
        borin.professions[1].current, 110)
end

--------------------------------------------------------------------------
-- 14. ns.IsProfessionLearned, and the bug it exists to prevent: a
-- Concentration currency ID discovered via a DIFFERENT character (they're
-- known account-wide, see ns.DiscoverConcentrationCurrencyID) must not be
-- attributed to a character who never trained that profession, even though
-- C_CurrencyInfo.GetCurrencyInfo happily returns a valid 0-quantity struct
-- for it regardless. Reported live in-game: a Tharavol with only
-- Engineering and Tailoring showed an "Alchemy: 0/1000" row it should
-- never have had.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)

    assertEqual("not learned when the character has no matching profession slot",
        ns.IsProfessionLearned(Enum.Profession.Alchemy), false)

    fixtures.setLearnedProfessions(100)
    assertEqual("learned once a profession slot resolves to that skill line",
        ns.IsProfessionLearned(Enum.Profession.Alchemy), true)
    assertEqual("a different, unlearned profession still reports false",
        ns.IsProfessionLearned(Enum.Profession.Tailoring), false)

    -- Multiple learned professions, not just the first slot.
    fixtures.setOpenProfession(200, Enum.Profession.Tailoring, 7000)
    fixtures.setLearnedProfessions(100, 200)
    assertEqual("a profession in a later slot is still found", ns.IsProfessionLearned(Enum.Profession.Tailoring),
        true)
end

do
    -- The actual reported bug: Alaria has Engineering and Tailoring, but
    -- Alchemy's currency ID is already known account-wide (some other
    -- character opened it). Alchemy must not appear for Alaria at all --
    -- not even at 0 -- in either the live roster or a fresh snapshot.
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    fixtures.setLearnedProfessions(200, 300) -- Engineering, Tailoring -- not Alchemy
    ns.DiscoverConcentrationCurrencyID() -- learns Alchemy's currency ID account-wide, as another character would
    fixtures.setCurrency(5000, "Alchemy Concentration", 0, 1000, 600000)

    fixtures.setOpenProfession(200, Enum.Profession.Engineering, 6000)
    ns.DiscoverConcentrationCurrencyID()
    fixtures.setCurrency(6000, "Engineering Concentration", 400, 1000, 600000)

    local roster = ns.CollectConcentrationRoster()
    assertEqual("only the current, learned-profession character is on the roster", #roster, 1)
    assertEqual("only the profession actually learned appears, not every discovered ID",
        #roster[1].professions, 1)
    assertEqual("the profession that does appear is the one actually learned",
        roster[1].professions[1].name, "Engineering")

    ns.SnapshotConcentration()
    local key = ns.GetCharacterKey()
    local saved = MoxieTrackerDB.concentration[key].professions
    check("a fresh snapshot excludes a profession the character never learned", saved.Alchemy == nil)
    check("a fresh snapshot still includes a profession the character does have", saved.Engineering ~= nil)
end

--------------------------------------------------------------------------
-- 15. Moxie profession gating (#41 follow-up): the same account-wide
-- currency-ID leak #40 fixed for Concentration also applies to Moxie's
-- Pass 2 in ns.CollectTracked -- GetCurrencyInfo returns a valid nonzero
-- quantity for any profession's Moxie currency any character on the
-- account has ever earned, not just ones the CURRENT character has
-- trained. Reported live in-game: a character showed both their own
-- profession's Moxie and a second profession's Moxie they never had.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setCurrency(3256, "Artisan Alchemist's Moxie", 60) -- Alchemy
    fixtures.setCurrency(3259, "Artisan Engineer's Moxie", 120) -- Engineering

    -- Neither profession learned yet: neither Moxie currency should appear,
    -- even though both report a nonzero quantity.
    local tracked = ns.CollectTracked()
    check("no Moxie row before any profession is learned",
        findByName(tracked, "Artisan Alchemist's Moxie") == nil
        and findByName(tracked, "Artisan Engineer's Moxie") == nil)

    -- Alaria has only learned Engineering; Alchemy's currency became known
    -- account-wide because some other character earned it -- the exact leak
    -- scenario this fix exists to prevent.
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 0)
    fixtures.setLearnedProfessions(100)

    local trackedAfter = ns.CollectTracked()
    check("only the learned profession's Moxie appears",
        findByName(trackedAfter, "Artisan Engineer's Moxie") ~= nil
        and findByName(trackedAfter, "Artisan Alchemist's Moxie") == nil)
end

--------------------------------------------------------------------------
-- 15b. Moxie profession gating, Pass 4 (#42 follow-up). Pass 2's
-- IsProfessionLearned gate above only covers currencies reached through
-- GetCurrencyInfo(id); Pass 4's keyword fallback walks the full currency
-- list independently and, before this fix, had no gate of its own -- so a
-- profession's Moxie that Pass 2 correctly excluded reappeared anyway once
-- it showed up in the currency list (which happens account-wide, the same
-- way Pass 2's leak did). Reported live in-game as "orphaned" Moxie rows in
-- the General options page's tracked-currency list.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    -- Mining's Moxie currency (3264) is visible in the account-wide currency
    -- list -- some other character earned it -- but Alaria has never trained
    -- Mining. Pass 2 already excludes it by ID; this drives it through the
    -- keyword-fallback path instead, which used to have no such exclusion.
    fixtures.setCurrencyList({
        { id = 3264, name = "Artisan Miner's Moxie", quantity = 80 },
    })
    fixtures.setOpenProfession(100, Enum.Profession.Engineering, 0)
    fixtures.setLearnedProfessions(100)

    local tracked = ns.CollectTracked()
    check("an untrained profession's Moxie does not leak through the keyword fallback",
        findByName(tracked, "Artisan Miner's Moxie") == nil)
end

--------------------------------------------------------------------------
-- 15c. Master "Show Moxie" toggle and the General page's Moxie exclusion
-- (#43). MoxieTrackerDB.hideMoxie hides every Moxie row from the live
-- tracker regardless of any individual profession's own hidden state; the
-- General options page's tracked-currency list no longer lists Moxie rows
-- at all (they moved to the Moxie Professions page), independent of the
-- master toggle.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")
    fixtures.setCurrency(3256, "Artisan Alchemist's Moxie", 60) -- Alchemy
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 0)
    fixtures.setLearnedProfessions(100)

    local tracked = ns.CollectTracked()
    check("Moxie shows by default", findByName(tracked, "Artisan Alchemist's Moxie") ~= nil)

    MoxieTrackerDB.hideMoxie = true
    local hiddenByMaster = ns.CollectTracked()
    check("the master toggle hides Moxie from the live tracker regardless of the per-profession pick",
        findByName(hiddenByMaster, "Artisan Alchemist's Moxie") == nil)

    local hiddenByMasterIncludeHidden = ns.CollectTracked(true)
    check("the master toggle hides Moxie even when includeHidden is requested",
        findByName(hiddenByMasterIncludeHidden, "Artisan Alchemist's Moxie") == nil)

    MoxieTrackerDB.hideMoxie = nil
    local generalList = ns.CollectTracked(true, true)
    check("the General page's excludeMoxie argument drops Moxie rows even though the master toggle is off",
        findByName(generalList, "Artisan Alchemist's Moxie") == nil)
end

--------------------------------------------------------------------------
-- 16. ns.IsProfessionLearned survives a logout-time API dropout (#40
-- follow-up). Confirmed empirically, not from documentation: GetProfessions()
-- returns nil for all six slots by the time PLAYER_LOGOUT fires, even for a
-- character whose profession was confirmed live moments earlier in the same
-- session -- caught via a debug trace written into SavedVariables from
-- ns.SnapshotConcentration (a chat print during logout is not reliably
-- seen). That made ns.SnapshotConcentration silently write an empty
-- professions table for any character whose currency ID was already known
-- from a different character, since ns.IsProfessionLearned had nothing to
-- fall back to but "false". ns._learnedProfessionsCache exists so a
-- confirmed-live result survives the dropout.
--------------------------------------------------------------------------
do
    fixtures.reset()
    fixtures.setCharacter("Macuahuitl", "Proudmoore")
    fixtures.setOpenProfession(100, Enum.Profession.Alchemy, 5000)
    fixtures.setLearnedProfessions(100)
    fixtures.setCurrency(5000, "Alchemy Concentration", 155, 1000, 600000)
    ns.DiscoverConcentrationCurrencyID()

    -- Confirmed live, same as the real session: the API is working and
    -- reports Alchemy learned.
    assertEqual("learned while the API is live", ns.IsProfessionLearned(Enum.Profession.Alchemy), true)

    -- The logout-time dropout: GetProfessions() now reports nothing at all,
    -- for every slot, the way it was observed to during PLAYER_LOGOUT.
    fixtures.setLearnedProfessions()
    check("with no prior warm call, a dropout with no cache correctly reports not-learned for a new character",
        ns.IsProfessionLearned(Enum.Profession.Tailoring) == false)
    assertEqual("a dropout falls back to the cached live result instead of reporting false",
        ns.IsProfessionLearned(Enum.Profession.Alchemy), true)

    -- The scenario that was actually broken: SnapshotConcentration, called
    -- from PLAYER_LOGOUT, must still record Alchemy using the cached result.
    ns.SnapshotConcentration()
    local key = ns.GetCharacterKey()
    local saved = MoxieTrackerDB.concentration[key].professions
    check("a snapshot taken during the dropout still records the profession confirmed live earlier",
        saved.Alchemy ~= nil and saved.Alchemy.quantity == 155)
end

do
    -- ns.WarmLearnedProfessionsCache (PLAYER_ENTERING_WORLD) populates the
    -- cache without needing any prior ns.IsProfessionLearned call for a
    -- specific profession.
    fixtures.reset()
    fixtures.setCharacter("Helegwath", "Proudmoore")
    fixtures.setOpenProfession(200, Enum.Profession.Engineering, 6000)
    fixtures.setLearnedProfessions(200)

    ns.WarmLearnedProfessionsCache()
    fixtures.setLearnedProfessions() -- simulate the dropout immediately after

    assertEqual("WarmLearnedProfessionsCache alone is enough to survive a dropout",
        ns.IsProfessionLearned(Enum.Profession.Engineering), true)
end

--------------------------------------------------------------------------
-- 15. "Hide Concentration values under threshold" display filter (#48).
--------------------------------------------------------------------------
do
    fixtures.reset()
    assertEqual("below the profession's default threshold (300) is below",
        ns.IsConcentrationBelowThreshold("Alchemy", 299), true)
    assertEqual("at the profession's default threshold is not below",
        ns.IsConcentrationBelowThreshold("Alchemy", 300), false)

    MoxieTrackerDB.thresholds = { ["concentration:Alchemy"] = 500 }
    assertEqual("a per-profession override applies", ns.IsConcentrationBelowThreshold("Alchemy", 499), true)
    assertEqual("a different profession is unaffected by another's override",
        ns.IsConcentrationBelowThreshold("Tailoring", 400), false)
    MoxieTrackerDB.thresholds = {}
end

--------------------------------------------------------------------------
-- 17. Character order (#51). ns.SortRosterByCharacterOrder is pure (takes
-- the order as a parameter), so it needs no MoxieTrackerDB stubbing at all.
--------------------------------------------------------------------------
do
    local roster = {
        { key = "Charlie-Realm", name = "Charlie" },
        { key = "Alaria-Realm", name = "Alaria" },
        { key = "Bram-Realm", name = "Bram" },
    }
    ns.SortRosterByCharacterOrder(roster, nil)
    assertEqual("no custom order falls back to alphabetical, first", roster[1].name, "Alaria")
    assertEqual("no custom order falls back to alphabetical, second", roster[2].name, "Bram")
    assertEqual("no custom order falls back to alphabetical, third", roster[3].name, "Charlie")
end

do
    local roster = {
        { key = "Charlie-Realm", name = "Charlie" },
        { key = "Alaria-Realm", name = "Alaria" },
        { key = "Bram-Realm", name = "Bram" },
    }
    ns.SortRosterByCharacterOrder(roster, { "Charlie-Realm", "Alaria-Realm", "Bram-Realm" })
    assertEqual("a full custom order is followed exactly, first", roster[1].name, "Charlie")
    assertEqual("a full custom order is followed exactly, second", roster[2].name, "Alaria")
    assertEqual("a full custom order is followed exactly, third", roster[3].name, "Bram")
end

do
    local roster = {
        { key = "Charlie-Realm", name = "Charlie" },
        { key = "Alaria-Realm", name = "Alaria" },
        { key = "Bram-Realm", name = "Bram" },
        { key = "Dara-Realm", name = "Dara" },
    }
    -- Only Bram is listed; everyone else falls back to alphabetical, appended
    -- after Bram -- this is what lets a brand new alt keep showing up without
    -- ever needing to be added to a saved order by hand.
    ns.SortRosterByCharacterOrder(roster, { "Bram-Realm" })
    assertEqual("a listed character sorts first regardless of name", roster[1].name, "Bram")
    assertEqual("unlisted characters fall back to alphabetical, first", roster[2].name, "Alaria")
    assertEqual("unlisted characters fall back to alphabetical, second", roster[3].name, "Charlie")
    assertEqual("unlisted characters fall back to alphabetical, third", roster[4].name, "Dara")
end

do
    fixtures.reset()
    fixtures.setCharacter("Alaria", "Stormrage")

    MoxieTrackerDB.knowledge = { ["Bram-Stormrage"] = { name = "Bram" } }
    MoxieTrackerDB.concentration = { ["Charlie-Stormrage"] = { name = "Charlie" } }

    local known = ns.CollectKnownCharacters()
    assertEqual("known characters union both rosters plus the current character", #known, 3)
    assertEqual("known characters default to alphabetical, first", known[1].name, "Alaria")
    assertEqual("known characters default to alphabetical, second", known[2].name, "Bram")
    assertEqual("known characters default to alphabetical, third", known[3].name, "Charlie")

    MoxieTrackerDB.knowledge = {}
    MoxieTrackerDB.concentration = {}
end

print(string.format("%d checks, %d failure(s)", count, failures))
if failures > 0 then
    os.exit(1)
end
