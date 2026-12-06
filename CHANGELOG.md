# Changelog

All notable changes to MoxieTracker are documented here.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Feature summary

Formerly the TOC's `## X-ReleaseNotes` line (#56).

Shows the current character's Artisan Moxie, Shard of Dundun, Unalloyed Abundance and Fused Vitality, plus whether the Abundant Offerings weekly quest is done, in a compact panel docked to the top-right of the crafting window, appearing automatically when that window opens and hiding again when it closes. Moxie is tracked for all eleven professions, and rows appear only for the professions the character actually has; Shard of Dundun, Unalloyed Abundance and Fused Vitality always show even at zero. Currencies are matched by ID rather than by name, so the addon works on any client locale, and Fused Vitality is counted across bags, bank and reagent bank. Each count is coloured against its own thresholds - Shard of Dundun green at 6 and red at 7-8, Unalloyed Abundance green at 800 or more, Moxie green at 600 or more, Fused Vitality green at 20 or more, yellow otherwise - and the Abundant Offerings row, just beneath Shard of Dundun, reads a green Done once this character has turned it in for the week or a yellow Not done until then. Hovering a line shows the same tooltip as the default currency UI. Any row can be hidden from the options panel. A second window lists unspent profession Knowledge for every character that has logged in, name in white and a per-profession breakdown in green indented beneath it, building up automatically as you play each character; a character with nothing unspent is left off the list. A third window tracks Crafter's Concentration the same way, with a projected time until each profession reaches its cap that keeps counting even for an offline character. All three windows are independently movable and remember their own positions from the options panel; each of the two roster windows can mute individual characters or just one of their professions, and either window can be turned off entirely. The order characters are listed in, shared by both rosters, defaults to alphabetical and can be customized with Up/Down buttons on its own options page; a character not yet placed in a custom order is appended alphabetically after the ones that are. Configure under Options > AddOns > MoxieTracker or with /moxie (alias /moxietracker); /moxie help lists every command. Source, issues and release notes: https://github.com/Tharavol/MoxieTracker

## [1.11.3] - 2026-12-06

### Fixed
- The Concentration window could show an older expansion's Concentration, usually at its cap of 1000, instead of the current expansion's (#59). Selecting an older expansion in the crafting window's expansion filter replaced the stored Concentration currency for that profession, and the window kept reading it until something rediscovered the current one. Only the newest expansion's skill line is now used, and the currency is rediscovered as soon as the crafting window selects its skill line, on open and on every expansion switch. An affected profession corrects itself the next time its crafting window is opened; other characters' saved values correct themselves at their next logout.

## [1.11.2] - 2026-12-01

### Changed
- Supports World of Warcraft 12.1.7: the TOC Interface is now 120107.

## [1.11.1] - 2026-11-21

### Changed
- `MoxieTrackerDB`'s sub-tables are now created once at `ADDON_LOADED` (and again after `/moxie reset settings`) instead of on demand at each use (#54). Per-character mute tables are still created when first needed.
- Events are registered directly instead of through a `pcall` wrapper, and checks for APIs that always exist on the retail client (`C_Item.RequestLoadItemDataByID`, `C_QuestLog.RequestLoadQuestByID`, `C_TradeSkillUI`, `GetProfessions`, `C_CurrencyInfo.GetCurrencyListSize`, `EventUtil.ContinueOnAddOnLoaded`, `Settings`, `C_Timer`) are gone, along with their fallbacks (#55).
- Source comments trimmed, the options pages' repeated checkbox/list/scroll code factored into shared helpers with an unchanged layout, and the TOC's `## X-ReleaseNotes` line moved into this file (#56).
- Retail only: the TOC declares `AllowLoadGameType: standard`, so World of Warcraft: Forever lists the addon as unavailable for that game type instead of out of date (#58). Forever has no Moxie currencies.

## [1.11.0] - 2026-10-29

### Added
- The main window now shows whether the current character has completed the Abundant Offerings weekly quest (quest 89507) this week, on its own row directly beneath Shard of Dundun (#53): green "Done" once turned in, yellow "Not done" until then. Completion is read per character with `C_QuestLog.IsQuestFlaggedCompleted` -- confirmed in-game that the account-wide `IsQuestFlaggedCompletedOnAccount` reads true on a character that has not done it once any alt has. The row updates the moment the quest is turned in, shows the quest's own tooltip on hover, and can be hidden from the options panel's General page like any other row. `/moxie debug` lists it under "tracked quests".

## [1.10.2] - 2026-09-23

### Fixed
- 1.10.1's fix for #52 didn't hold up in-game: matching the crafting frame's FrameLevel, even resynced on every show, still lost to Mail. Every Blizzard default panel (Mail, Bags, Professions...) sets `toplevel="true"`, which re-raises a panel's FrameLevel above every sibling in its stratum on every mouse click, not just on show -- confirmed live, with Professions and Mail both freshly read at FrameLevel 1 in the same MEDIUM stratum and Mail still drawing on top after being clicked into. No event-driven resync can reliably win a fight against arbitrary mouse clicks elsewhere. The three windows now sit one whole FrameStrata above the crafting frame instead of matching it -- strata beats level unconditionally, so this wins permanently regardless of any click-raising happening at or below that stratum.

## [1.10.1] - 2026-09-23

### Fixed
- The Concentration window (and, less visibly, the main and Knowledge Points windows) could end up layered behind an unrelated default UI panel like Mail even while the crafting window itself stayed correctly on top of it (#52). `HookCraftingFrame` matched all three windows' strata/level to the crafting frame's own only once, at login; Blizzard's default panels re-raise themselves above whatever else was last raised every time they're shown, so the crafting frame's own level kept climbing correctly on each reopen while the addon's one-time snapshot went stale the first time something else got raised afterward. The sync now reruns every time the trackers are actually shown (`ns.RefreshVisibility`), so it can't go stale the same way again. (Superseded by 1.10.2 -- this alone was not sufficient.)

## [1.10.0] - 2026-09-02

### Added
- A "Character Order" options page (#51) sets the order characters are listed in, shared by both the Knowledge Points and Concentration windows -- alphabetical by default. Up/Down buttons next to each character reorder them; the custom order takes effect immediately, and "Reset to alphabetical" clears it. A character not yet placed in a saved custom order -- a brand new alt, or every character before the order is ever touched -- is appended alphabetically after the ones that are, so new characters keep showing up automatically. `/moxie reset settings` now also resets this, and `/moxie status` reports whether a custom order is set.

## [1.9.7] - 2026-09-02

### Fixed
- `docs/HANDOFF.md` claimed the client interface version is a fixed number (120007) that was actually bumped to 120100 back in #34; it now points at the `toc-interface-check.yml` workflow that keeps the TOC's `## Interface` current automatically instead of naming a number that will go stale again the next time Blizzard ships a build.
- Its "Next steps" section still listed a small-resolution panel-clipping concern that `SetClampedToScreen(true)` had already addressed, plus a "clone from GitHub" line that only restated the setup checklist right below it; replaced both with the one next step that had no bullet at all despite the file's own dev notes saying "see Next steps" for it -- re-verifying `OPTIONS_CONTENT_HEIGHT` in-game now that the options scroll region has grown since it was last checked.

### Changed
- `TODO.md` -- a permanent design-rationale doc for the Knowledge Points (#38) and Concentration (#40) currency-discovery work, not an actual to-do list -- is now `docs/CURRENCY_DISCOVERY.md`; the three places pointing at it (two source comments, the README credits line) were updated to match.
- `docs/` (`HANDOFF.md` and the renamed `CURRENCY_DISCOVERY.md`, both developer-facing) no longer ships inside the release archive.

## [1.9.6] - 2026-08-27

### Added
- A "Hide Concentration values under threshold" checkbox on the Thresholds options page (#48), under its own "Concentration" header alongside the per-profession thresholds it governs, beneath Unalloyed Abundance/Moxie/Fused Vitality (#49). When checked, the Concentration window skips a profession's line entirely once its value is below that profession's threshold, instead of always showing the line colored against it; a character with every profession filtered out this way is left off the list too.

### Fixed
- Committing a threshold, muting a Concentration character/profession, or toggling "Show Concentration window"/"Hide Concentration values under threshold" from the options panel could pop the Concentration window up even with no profession open and the panel not pinned (#50). Every other options-panel control that redraws a window already checked `ns.frame:IsShown()` first, matching whether the crafting window is actually open; the six Concentration-specific call sites (one new to #48, the rest predating it since #40/#41) had never had that guard, so they showed the window unconditionally whenever there was roster data to render.

## [1.9.5] - 2026-08-27

### Fixed
- A tracker window dragged to rest on the crafting window's *left* side (most commonly Concentration) could drift under the crafting window and get its text clipped after switching to the Specializations tab (#47). `ProfessionsFrame` itself resizes across its own tabs -- Specializations is visibly wider than Recipes/Crafting Orders, extending mostly leftward -- and every window's saved position was a fixed offset from the frame's TOPRIGHT corner regardless of which side it actually rested on, so a left-docked window's offset stopped clearing the frame's new, wider left edge. A window now remembers which side it was dropped on and tracks that side's corner instead, so a left-docked window holds a constant gap no matter how wide the crafting frame gets on its right/interior side -- matching how a right-docked window (the default for all three) already behaved correctly.

## [1.9.4] - 2026-08-27

### Added
- A "Show Moxie" checkbox on the General options page hides Moxie from the tracker entirely, as a global setting independent of any character (#43). Individual professions' Moxie now has its own "Moxie Professions" page, moved off the General page's flat tracked-currency list, so a profession can be hidden without needing to log into a character who has it -- the visibility choice is account-wide, matching how it already worked under the hood.

### Changed
- The Concentration window no longer shows the "/1000" cap alongside each profession's current value (#44) -- every profession shares the same cap, so it was repeated noise rather than information; the current value and projected time-to-cap remain.
- Reworded several options-panel subtitles (#45): "mute a character ... forever" no longer says "forever" (it read as more permanent than a single checkbox actually is), and every panel's "Choices apply to the whole account." is now "This is a global setting."

### Fixed
- The Character Professions options page could show far fewer professions than a character actually had, even for characters that had logged out since the per-profession breakdown shipped (#46). `GetProfessions()` is confirmed to go dark by the time `PLAYER_LOGOUT` fires; a session-local cache already covered that within a single session, but a character whose cache was never warmed before its own logout that session still wrote a permanently empty breakdown, silently dropping it from the options page for good. Learned professions are now also persisted to SavedVariables the moment a live read ever succeeds, so a later session's dropout falls back to that instead of concluding the character has no professions at all.

## [1.9.3] - 2026-08-26

### Fixed
- A profession's Moxie could still show up as an "orphaned" row in the General options page's tracked-currency list even after #42 (v1.9.2), because Pass 2's `IsProfessionLearned` gate only covered Moxie currencies looked up by ID -- the keyword-fallback pass that scans the full currency list for anything not yet in the known-ID table had no gate of its own, so an untrained profession's Moxie reappeared through that path instead (#42 follow-up).
- The Character Professions options page listed far fewer professions than a character actually had, because the same collector used both for that page and for the floating Knowledge window's live display filtered out any profession sitting at 0 unspent points -- correct for the floating window (nothing to show), wrong for the options page, which needs to offer muting a trained profession before it has earned anything. A trained profession at 0 points now stays visible in storage and in the options page; the floating window's own display keeps filtering zero-point professions out (#42 follow-up).

## [1.9.2] - 2026-08-26

### Fixed
- A character's Moxie row list could show a profession they never trained, e.g. both Alchemist's and Engineer's Moxie for a character who only has one of the two (#42). `C_CurrencyInfo.GetCurrencyInfo` returns a valid nonzero quantity for any profession's Moxie currency once any character on the account has earned it, not just the currently logged-in one -- the same account-wide-currency leak #40 already fixed for Concentration, now also applied to Moxie's row collection.
- Concentration almost never accumulated across characters (#42, #40 follow-up). `GetProfessions()` -- the API `ns.IsProfessionLearned` uses to gate a character's Concentration snapshot -- goes dark by the time `PLAYER_LOGOUT` fires, reporting no profession at all even for a character confirmed live moments earlier in the same session, so a logout only ever recorded real data for a character who happened to freshly discover their own profession's currency ID while its crafting window was open. Every other character silently logged out with an empty Concentration entry. A per-character cache now remembers the last confirmed-live result and falls back to it when the API drops out at logout.

## [1.9.1] - 2026-08-26

### Changed
- The options panel is now six pages instead of one long scroll (#41): a "General" top-level page (login message, window visibility, window positions, tracked currencies), a "Thresholds" page (all eleven color thresholds), and four mute pages -- "Characters", "Character Professions", "Concentration", and "Concentration Professions" -- one per list instead of all four sharing a single "Muting" page. Purely a reorganization -- no settings, thresholds, or mute behavior changed.

## [1.9.0] - 2026-08-26

### Added
- Tracks Crafter's Concentration for every character that has logged in, in its own window below the Knowledge Points window, with a projected time until each profession reaches its cap (#40). Concentration keeps regenerating in real time even while a character is offline, so an alt's row is projected forward from its last login rather than shown stale; the current character's own row stays live. Currency IDs are discovered automatically the first time each profession's crafting window is opened -- there is no fixed list to hardcode, since Concentration is resolved per profession rather than by a static ID.
- Every window (the main tracker, Knowledge Points, and the new Concentration window) is now independently movable and remembers its own position, rather than Knowledge Points always trailing beneath the main window. Undragged windows keep stacking beneath the one above them exactly as before, so nothing moves for existing users until a window is actually dragged.
- Concentration coloring gets its own threshold per crafting profession (default 300, editable in the options panel), separate from Moxie's single shared threshold; a currency at its real cap always renders red regardless of the threshold.
- Concentration gets its own "Concentration" and "Concentration Professions" mute sections in the options panel, mirroring Knowledge's Characters/Character Professions pair exactly -- muting a character's (or one profession's) Concentration never touches their Knowledge mute state, and vice versa.

### Changed
- The options panel's Position section now has one compact row per window (label, X, Y, Reset) instead of a single block for the main window only, with X/Y column labels and Tab/Shift-Tab moving between a row's two fields.
- All eleven color thresholds (Unalloyed Abundance, Moxie, Fused Vitality, and the eight Concentration professions) now live under one "Color thresholds" section with a single reset button, instead of Concentration having its own separate section.

## [1.8.0] - 2026-08-11

### Fixed
- Knowledge is now snapshotted on logout instead of on entering the world. The latter fires on every zone/instance load, not just true login, and could read currency data before it finished syncing from the server, occasionally persisting 0 and clobbering a character's real total until its next login (#38).
- The options panel's row lists (tracked currencies, muted characters, and the new muted professions below) now share a single scroll region instead of two small ones sitting below an un-scrolled Position/Threshold section. A large-enough roster used to overflow past the bottom of the window and draw over the Close button rather than scrolling.

### Added
- A "Character Professions" section in the options panel mutes a single profession's Knowledge for a single character, without muting the whole character (#38 follow-up).

## [1.7.0] - 2026-08-11

### Added
- Tracks unspent profession Knowledge for every character that has logged in, shown in its own window anchored below the main tracker rather than as a section of it, so a long roster doesn't push the currency rows around (#38). The roster grows automatically as you log into each character -- no rescan is needed or possible, since the addon can only see whichever character is currently logged in. The current character's total is always live rather than the last-login snapshot.
- Characters with unspent points in more than one profession show a per-profession breakdown, indented under the character's name, e.g.:
  ```
  Tharavol
      Engineering: 4
      Tailoring: 2
  ```
  A character with points in exactly one profession still gets the same breakdown format, so a count is never ambiguous between "N total" and "N in this profession".
- A "Characters" section in the options panel lets any character be muted out of the Knowledge Points roster permanently, independent of hiding individual currency/item rows.
- A "Show Knowledge Points window" checkbox in the options panel hides the whole window regardless of content.
- A real `IconTexture` (`inv_10_gearcraft_artisansmettle_color2`), replacing the placeholder coin icon.

### Changed
- A character with 0 unspent Knowledge no longer appears in the roster at all, matching how tracked currencies already hide what isn't there.
- Character names render in white with point counts in green (previously the whole line was green).
- `/moxie reset settings` and `/moxie status` now also cover muted characters and the Knowledge Points window's visibility.

## [1.6.0] - 2026-08-11

Adopts the cross-addon slash command standard (#37).

### Changed

- Bare `/moxie` now opens the options panel instead of printing the command list; that list moved to a new `help` command
- `debug` is now a real `on`/`off` logging toggle (bare toggles and reports the new state); the old one-shot diagnostic dump moved to `debug dump` so it isn't lost
- `reset` on its own used to move the panel back to the crafting window's top-right; that's now `reset position`, freeing `reset settings` to restore hidden rows, pin state, thresholds and debug logging to defaults
- Extracted every `print()` call site (about fifteen of them, each hand-writing its own colour prefix) into a single `ns.Print` helper
- An unrecognised command, or a recognised one given a bad argument, now says so instead of silently falling back to the command list

### Added

- `status`, `version`, `help`, and `gui` as an additional alias for the options panel (alongside the existing `options`/`config`)

## [1.5.2] - 2026-08-11

### Changed

- Bump TOC Interface to 120100 for WoW 12.1.0
- Exclude CHANGELOG.md from the packaged zip
- Add X-ReleaseNotes with the addon summary and repository link

## [1.5.1] - 2026-08-07

### Fixed

- Dragging the panel could persist a floating-point offset such as
  `3.9999999999994` (the scale-conversion math in `SaveOffsetFromAnchor` is
  only exact when the panel and the crafting window share the same effective
  scale), which then showed up verbatim in the options panel's offset fields
  and `/moxie debug`. Offsets are now rounded to the nearest whole pixel when
  a drag ends.

### Changed

- MoxieTracker_UI.lua's panel-height numbers (the placeholder height before
  first draw, the first row's top offset, and the empty/all-hidden state's
  height) are now named constants instead of inline literals, matching the
  convention MoxieTracker_Options.lua already uses for its own layout. No
  behavior change.

## [1.5.0] - 2026-08-05

### Added

- A "Position" section in the options panel with horizontal/vertical offset
  fields and a reset button, so the panel's position no longer requires
  dragging or `/moxie reset`. The two fields commit as a pair and revert to
  the last valid value on bad input.
- A "Color thresholds" section in the options panel exposing the Unalloyed
  Abundance, Moxie, and Fused Vitality green-at cutoffs as editable fields,
  stored in `MoxieTrackerDB.thresholds` with a reset button. Shard of Dundun
  is deliberately not included: its rule is a fixed three-band cutoff tied to
  the currency's actual in-game cap of 8, not a single threshold.
- The row-visibility checkbox list now scrolls, using a native
  `UIPanelScrollFrameTemplate`. The Position and Color thresholds sections
  above it already push the fixed header content close to a screen's worth,
  and the keyword fallback can add rows a fixed layout couldn't guarantee fit.

### Changed

- MoxieTracker.lua split into five files along the config / collect / ui /
  options / commands seam (MoxieTracker_Config.lua, _Collect.lua, _UI.lua,
  _Options.lua, _Commands.lua), sharing state through the addon-private `ns`
  table from #12. No behavior change; done now because the Position and Color
  thresholds sections above already roughly doubled the options panel code.
  `tests/run.lua` now loads whichever files MoxieTracker.toc lists, in order,
  instead of a single hardcoded filename.

### Fixed

- The release archive no longer includes `tests/`. It has shipped there since
  v1.4.0 added the test suite; dev-only tooling has no reason to reach an
  installed copy of the addon. CI now fails if it reappears.
- The options panel's row-visibility list rendered nothing at all -- not even
  the "Nothing to configure yet" message. Two compounding causes, both found
  by dumping frame state in-game rather than guessing from screenshots:
  the options panel is a canvas settings category, and one is not guaranteed
  to be resized to fill the available area (`MoxieTrackerOptionsPanel:GetWidth()`
  read back as 0, so the scroll frame's size -- previously anchored to the
  panel's edges -- resolved to zero on one axis at a time as each was fixed);
  and the scroll child was being manually anchored with `SetPoint` before
  `SetScrollChild`, which fights a ScrollFrame's internal child positioning
  and loses, leaving the child (and every row anchored to it) with no
  resolved screen position at all despite reporting a normal size and a true
  Show/IsVisible state. Fixed by giving the scroll frame an explicit size on
  both axes instead of anchoring it to the panel, giving the scroll child a
  size with no `SetPoint` calls of its own, and calling
  `scrollFrame:UpdateScrollChildRect()` after resizing the child each
  refresh, since a ScrollFrame does not reliably recompute its scroll range
  on its own when that happens.

### Removed

- `release.yml` no longer wires `CF_API_KEY`, `WOWI_API_TOKEN`, or
  `WAGO_API_TOKEN` into the packager. None were set, the TOC never declared
  `## X-Curse-Project-ID` the CurseForge path needs, and GitHub Releases is
  the only channel actually in use. Simpler to drop the dead wiring than
  carry secrets and a TOC field for a release path that doesn't exist yet.

## [1.4.0] - 2026-08-05

### Added

- An addon-private `ns` table (`local ADDON_NAME, ns = ...`) now carries the
  ID/color tables and the `EntryKey`, `GetQuantityColor`, and `CollectTracked`
  functions, instead of them being file-locals. No behavior change; this
  makes the pure collection logic reachable from outside MoxieTracker.lua.
- A headless test suite under `tests/`, run with `lua5.1 tests/run.lua` and
  wired into CI. `tests/stub.lua` fakes the WoW API surface the addon touches
  at load; the tests cover the dedupe/hidden-row precedence invariant in
  `CollectTracked`, `EntryKey`'s persisted-key format, and the color
  thresholds.

## [1.3.0] - 2026-08-05

### Added

- The addon version now prints to chat at login and shows in the options panel
  title. A checkbox in the options panel turns the login message off.
- `/moxietracker` is now recognized alongside `/moxie`. `SlashCmdList`
  registration is last-writer-wins, so a shorter alias can be silently taken
  over by another addon; the full-length command is a fallback that survives
  that collision.
- The TOC declares `IconTexture` and `Category` (`Professions`), so the addon
  shows a real icon and groups correctly in the in-game AddOns list.

### Fixed

- `MoxieTrackerDB` is now initialized in an `ADDON_LOADED` handler gated on the
  addon's own name, instead of at file scope before SavedVariables are
  guaranteed to be loaded. Previously a placeholder table created too early
  could be silently discarded when the client installed the real saved data.
- `GET_ITEM_INFO_RECEIVED` now only triggers a redraw when the event's item ID
  is one this addon tracks. It previously rebuilt the whole panel for every
  item entering the client's item cache, which fires continuously while a
  crafting window is open.
- CI now actually runs the `luac5.1 -p` syntax check, a TOC interface-version
  check, and a check that CHANGELOG.md is present in the packaged archive,
  matching what the README and HANDOFF describe.
- HANDOFF.md no longer claims `MoxieTrackerDB` is per-character; it has been
  account-wide since v1.1.0.

## [1.2.0] - 2026-08-02

### Added

- Fused Vitality (item 245345) is now tracked alongside the currencies. It is a
  bag item rather than a currency, so it is read through `C_Item` and refreshed
  on `BAG_UPDATE_DELAYED`; the count covers bags, bank, and reagent bank. Like
  Shard of Dundun it shows even at zero. Its color is green at 20 or more and
  yellow below that.
- An options panel under Options > AddOns > MoxieTracker, also reachable with
  `/moxie options`, with a checkbox per tracked row. Unchecking a row hides it
  from the panel. The choice is stored account-wide in `MoxieTrackerDB.hidden`
  and keyed by currency or item ID, so it survives a locale change.
- `/moxie showall` clears every hidden row at once.

### Changed

- `/moxie debug` also reports tracked items and the currently hidden rows.
- With every row hidden the panel says so rather than showing "No tracked
  currencies", which was indistinguishable from the addon having broken.

## [1.1.1] - 2026-08-01

Packaging and tooling only — no functional changes.

### Changed

- Releases are now built by [BigWigsMods/packager](https://github.com/BigWigsMods/packager) instead of a hand-rolled zip step. The previous workflow copied a hardcoded list of files, so any file added to the addon would have been silently left out of the release until someone remembered to update the list in two places.
- The version in the TOC now comes from the release tag rather than being maintained by hand, so it can no longer disagree with the release it was published under. Versions now carry a leading `v`.
- CI now builds the real release zip on every push and checks its layout, so packaging breakage surfaces before a tag rather than after.

## [1.1.0] - 2026-08-01

### Added

- Artisan Moxie is now matched by currency ID for all eleven professions
  (3256-3266) rather than by name, so it resolves on any client locale.
- `/moxie debug` lists every tracked currency ID with its quantity before
  walking the currency list, so zero-quantity and undiscovered currencies
  appear.
- luacheck linting in CI, with a deliberately narrow `read_globals` list so a
  typo'd API name fails the build.

### Changed

- The panel position is stored account-wide (`## SavedVariables`) instead of
  per character. One placement now applies everywhere.
- The panel adopts the crafting frame's strata and sits ten levels above it.
  At `UIParent`'s default `MEDIUM` strata it drew beneath the crafting window
  and the addon panes docked to it.
- Panel width is measured from the widest rendered row, floored at 240, so long
  names such as "Artisan Leatherworker's Moxie" are no longer clipped.
- Moxie rows appear only for professions the character actually has. Shard of
  Dundun and Unalloyed Abundance still show at zero.

### Removed

- Currency descriptions are no longer matched. Descriptions cross-reference
  each other, so matching them pulled in unrelated currencies.

### Migration

- Requires a full client restart, not a UI reload, because the TOC changed.
- Changing the saved-variable scope orphans the previous per-character files
  under `WTF/Account/<ACCOUNT>/<Realm>/<Character>/SavedVariables/`. The client
  ignores them and they can be deleted. Every character starts from the default
  position until the panel is moved again.

## [1.0.0] - 2026-08-01

First release that loads. The initial scaffold was tagged v1.0.0 but aborted
during load; that tag was removed and reused for this release.

### Fixed

- `SetBackdrop` was called on a plain frame, which has had no such method since
  patch 9.0. The resulting error aborted the rest of the file before any events
  were registered, so the addon never appeared. The panel now uses
  `BackdropTemplate`.
- Currency rows were `FontString`s with `OnEnter`/`OnLeave` handlers, which
  regions do not support. Each row is now a `Frame` wrapping a `FontString`.
- Hover tooltips passed a nil currency ID. `GetCurrencyListInfo` does not return
  one; it is now resolved through `GetCurrencyListLink`.
- `## Interface` was 110000 against a 120007 client, flagging the addon as out
  of date.
- The `WHITE8X8` texture path lost its backslashes to unescaped sequences.
- Optional events are registered defensively, since registering an event the
  client does not know raises an error and would abort the file a second time.
- Release archives contained loose files at the archive root. WoW requires the
  addon to sit in a folder matching the TOC name, so the published archive
  could not be installed.
- The CI "Check Lua syntax" step only grepped for `CreateFrame`, which is why a
  file that aborted on load passed. It now runs `luac5.1 -p`.

### Added

- The panel shows with the crafting window and hides when it closes, driven by
  both `TRADE_SKILL_SHOW`/`CLOSE` and `OnShow`/`OnHide` hooks on
  `ProfessionsFrame`.
- The panel anchors off the crafting window's top-right corner and tracks it.
  Dragging persists an offset normalized through both frames' effective scales.
- Shard of Dundun (3376) and Unalloyed Abundance (3377) are tracked by explicit
  ID so they display even at zero.
- Per-currency quantity colors: Shard of Dundun green at 6 and red at 7-8,
  Unalloyed Abundance green at 800 or more, Moxie green at 600 or more, yellow
  otherwise.
- `/moxie`, `/moxie pin`, `/moxie debug`, and `/moxie reset`.
- The full GPL-3.0 text, replacing a truncated stub that named the license but
  omitted its terms.

[1.11.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.10.2...v1.11.0
[1.10.2]: https://github.com/Tharavol/MoxieTracker/compare/v1.10.1...v1.10.2
[1.10.1]: https://github.com/Tharavol/MoxieTracker/compare/v1.10.0...v1.10.1
[1.10.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.7...v1.10.0
[1.9.7]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.6...v1.9.7
[1.9.6]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.5...v1.9.6
[1.9.5]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.4...v1.9.5
[1.9.4]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.3...v1.9.4
[1.9.3]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.2...v1.9.3
[1.9.2]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.1...v1.9.2
[1.9.1]: https://github.com/Tharavol/MoxieTracker/compare/v1.9.0...v1.9.1
[1.9.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.8.0...v1.9.0
[1.8.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.7.0...v1.8.0
[1.7.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.6.0...v1.7.0
[1.6.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.5.2...v1.6.0
[1.5.1]: https://github.com/Tharavol/MoxieTracker/compare/v1.5.0...v1.5.1
[1.5.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.4.0...v1.5.0
[1.4.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.3.0...v1.4.0
[1.3.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.2.0...v1.3.0
[1.2.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.1.1...v1.2.0
[1.1.1]: https://github.com/Tharavol/MoxieTracker/compare/v1.1.0...v1.1.1
[1.1.0]: https://github.com/Tharavol/MoxieTracker/compare/v1.0.0...v1.1.0
[1.0.0]: https://github.com/Tharavol/MoxieTracker/releases/tag/v1.0.0
