-- Ideal Reminder System — core engine, display, events, slash commands.
-- Copyright (c) 2026 Thaxtin — MIT License (see LICENSE file).
-- Original code. WoW Forever (mainline API): C_UnitAuras / C_Spell /
-- C_Item / C_Container. No libraries, no external dependencies.
--
-- Combat rule: Forever hides aura details from addons in combat. A scan
-- that comes back unreadable is UNKNOWN — this addon never reports
-- "missing" from an unreadable scan; it falls back to last-known expiry.

BRM = BRM or {}
local BRM = BRM

-- (1.4.0) Global reminder-sound choice (Thaxtin settled
-- 2026-12-27: global, dropdown next to the Sound tick).
-- Short curated list of the game's own sounds, plain
-- names, no shipped audio. Every ID verified against
-- Forever data (irs-sound-list.md, 2026-12-07, rechecked
-- 2026-12-27): 8959 proven live (the previous default),
-- 8960/888/3081/12867 constants table + Wowhead Forever
-- sound pages, 878 Wowhead Forever iQuestComplete page.
-- Bells added 2026-12-27 (Thaxtin): 5274 AuctionWindowOpen,
-- 6555 ShaysBell, 6675 BellTollTribal — each a Wowhead
-- Forever (1.60.1) sound page; 5274 also IDATA's peer pick.
-- SOP §26 (Thaxtin, 2026-12-27): the complete 24
-- live-verified bell list, canonical copy in
-- bell-sounds-forever-verified-2026-12-27.md.
BRM.SOUNDS = {
  { name = "Shay's Bell", id = 6555 },
  { name = "Bell Toll Horde", id = 6595 },
  { name = "Bell Toll Night Elf", id = 6674 },
  { name = "Bell Toll Tribal", id = 6675 },
  { name = "Bell Toll Alliance", id = 7256 },
  { name = "Lordaeron Bell", id = 4225 },
  { name = "Nightmare Bell Open", id = 8156 },
  { name = "Auction Bell", id = 5274 },
  { name = "Alarm Clock 2", id = 12867 },
  { name = "Alarm Clock 3", id = 12889 },
  { name = "Alarm Clock 1", id = 18871 },
  { name = "Ready Check", id = 8960 },
  { name = "Dark Iron Bell Destroy", id = 18279 },
  { name = "Divine Bell Destroyed", id = 34386 },
  { name = "Boralus Church Bell", id = 172713 },
  { name = "Bastion Corrupted Bell", id = 172754 },
  { name = "Bell Chimes Loop", id = 232003 },
  { name = "Buoy Bell", id = 294437 },
  { name = "Alert Bell Ring", id = 316493 },
  { name = "Alert Bell Trill", id = 316712 },
  { name = "Alert Slot Bell", id = 316717 },
  { name = "Alert War3 Bell", id = 316773 },
  { name = "Alert War3 Shimmer Bell", id = 316779 },
  { name = "Alarm Bell Triangle", id = 321009 },
}
-- Default reminder sound: Shay's Bell (Thaxtin,
-- 2026-12-27) — for ALL installs: a one-time migration
-- in SanitizeGlobalDB overwrites any earlier saved
-- soundId once, then later picks stick (they can go
-- change it if they want).
BRM.DEFAULT_SOUND_ID = 6555
function BRM.SoundName(id)
  for _, snd in ipairs(BRM.SOUNDS) do
    if snd.id == id then return snd.name end
  end
  for _, snd in ipairs(BRM.SOUNDS) do
    if snd.id == BRM.DEFAULT_SOUND_ID then return snd.name end
  end
  return BRM.SOUNDS[1].name
end

-- ---------------------------------------------------------------- DB ----
-- IdealReminderSystemDB (account): frame position, scale, locked, sound.
-- IdealReminderSystemCharDB (per character): preset overrides + custom reminders.

-- SanitizeDB-style load pass (pattern: Dyre's Buff Reminders SanitizeDB;
-- closes re-review finding N2, demonstrated in pre-test hardening Check 3).
-- A damaged or hand-edited SavedVariables file must degrade to defaults,
-- never error at login: a non-table root is replaced wholesale, and every
-- field IRS depends on is type-checked and reset to its default when
-- wrong-typed. Valid data passes through untouched. Runs once, on first
-- access through the accessors below; the repaired table is written back
-- to the SV global, so the client persists the repaired shape on logout.
local function SanitizeCharDB(db)
  if type(db) ~= "table" then db = {} end
  if type(db.overrides) ~= "table" then db.overrides = {} end
  for k, v in pairs(db.overrides) do
    if type(v) ~= "table" then db.overrides[k] = nil end
  end
  if type(db.customs) ~= "table" then db.customs = {} end
  for i = #db.customs, 1, -1 do
    if type(db.customs[i]) ~= "table" then
      table.remove(db.customs, i)
    elseif type(db.customs[i].useItemId) ~= "number" then
      -- (1.6.44) A custom buff's linked item (the click uses
      -- it): numbers only, anything else is dropped here so
      -- a damaged file can never arm a nonsense item.
      db.customs[i].useItemId = nil
    end
  end
  -- (1.6.44) The weapon stone the player last used or
  -- summoned through the Firestone / Spellstone slot —
  -- the summon choice when no stone is carried (see
  -- RefreshStones). A create-spell name, or nothing.
  if type(db.lastStone) ~= "string" then db.lastStone = nil end
  -- (1.6.47) The last demon summon IRS saw this character
  -- cast (see BRM.RecordPetSummon): { id = <spellID>,
  -- name = <spell name> }, or nothing. Both fields are
  -- type-checked here so a damaged file can never arm a
  -- nonsense summon on the pet slot.
  if type(db.lastPetSpell) ~= "table" then
    db.lastPetSpell = nil
  elseif type(db.lastPetSpell.id) ~= "number"
     or type(db.lastPetSpell.name) ~= "string" then
    db.lastPetSpell = nil
  end
  -- (1.6.3, Fault 2) Aura spell IDs learned from the player's own
  -- timed auras (see FindAuraForRem): [reminderKey] = { [spellId]
  -- = true }. Forever re-IDs some buffs, so a genuine aura can
  -- carry an ID outside a preset's classic set; learned IDs join
  -- that reminder's accepted set on later evaluations.
  -- (1.5.0) Emergency reminders default OFF (Thaxtin,
  -- 2026-12-31): Forever seals health/mana, so these icons
  -- can remind but never be clicked (probe-proven; every
  -- peer hits the same wall). Opt-in ticks only. One-time
  -- migration flips the five OFF for existing characters
  -- (they never worked sealed); later opt-ins stick.
  if db.emergencyOptInApplied ~= true then
    for _, key in ipairs({ "emg_food", "emg_drink",
        "emg_potion", "emg_healthstone", "emg_manapotion" }) do
      db.overrides[key] = db.overrides[key] or {}
      db.overrides[key].enabled = false
    end
    db.emergencyOptInApplied = true
    db.emergencyManaOptInApplied = true
  elseif db.emergencyManaOptInApplied ~= true then
    -- (desk6) Mana potion joined after the first migration
    -- already ran on test characters: flip it OFF once too.
    db.overrides.emg_manapotion =
      db.overrides.emg_manapotion or {}
    db.overrides.emg_manapotion.enabled = false
    db.emergencyManaOptInApplied = true
  end
  if type(db.learnedIDs) ~= "table" then db.learnedIDs = {} end
  for k, v in pairs(db.learnedIDs) do
    if type(v) ~= "table" then
      db.learnedIDs[k] = nil
    else
      for id, flag in pairs(v) do
        if type(id) ~= "number" or flag ~= true then v[id] = nil end
      end
    end
  end
  return db
end

local function SanitizeGlobalDB(db)
  if type(db) ~= "table" then db = {} end
  if type(db.locked) ~= "boolean" then db.locked = false end
  -- (1.6.21) Sound defaults ON: a reminder addon that appears
  -- silently fails its one job, and most users never open
  -- Settings — for them the defaults ARE the product (John
  -- ran IRS silent for days without knowing the option
  -- existed). The sound fires once per alert, so ON is a
  -- nudge, not a nag. Only fills an unset value: anyone who
  -- chose OFF keeps OFF.
  if type(db.sound) ~= "boolean" then db.sound = true end
  -- (1.4.0) Shay's Bell default for all (Thaxtin,
  -- 2026-12-27): one-time migration overwrites any
  -- earlier saved soundId exactly once; the flag makes
  -- every later pick stick.
  if db.shaysBellDefaultApplied ~= true then
    db.soundId = BRM.DEFAULT_SOUND_ID
    db.shaysBellDefaultApplied = true
  end
  -- Chosen reminder sound: must be one of the curated
  -- IDs, anything else falls back to the default.
  local soundOk = false
  for _, snd in ipairs(BRM.SOUNDS) do
    if db.soundId == snd.id then soundOk = true end
  end
  if not soundOk then db.soundId = BRM.DEFAULT_SOUND_ID end
  if type(db.scale) ~= "number" then db.scale = 1 end
  -- Display settings (1.4.1, Fault 7).
  if db.layout ~= "list" then db.layout = "icons" end
  if type(db.showNames) ~= "boolean" then db.showNames = false end
  -- (1.6.21) Pulse defaults ON, same reasoning as sound
  -- above: out of the box, a missing reminder should be
  -- impossible to miss. Only fills an unset value.
  if type(db.pulseMissing) ~= "boolean" then db.pulseMissing = true end
  if type(db.hideCombat) ~= "boolean" then db.hideCombat = false end
  if type(db.hideResting) ~= "boolean" then db.hideResting = false end
  if type(db.hideTaxi) ~= "boolean" then db.hideTaxi = false end
  if type(db.hideMounted) ~= "boolean" then db.hideMounted = false end
  if type(db.clickCast) ~= "boolean" then db.clickCast = true end
  if type(db.iconSize) ~= "number" then db.iconSize = 36 end
  db.iconSize = math.max(20, math.min(48, db.iconSize))
  if type(db.spacing) ~= "number" then db.spacing = 4 end
  db.spacing = math.max(0, math.min(12, db.spacing))
  if type(db.minimapAngle) ~= "number" then db.minimapAngle = 200 end
  -- (1.6.43) Minimap button visibility (house rule,
  -- 2026-12-05): shown by default; the Settings tick
  -- hides it, and /irs is the way back in.
  if type(db.minimapShow) ~= "boolean" then db.minimapShow = true end
  -- (1.4.0) Vendor chores default OFF — automation at a
  -- merchant is the player's explicit say-so, never the
  -- out-of-box behaviour (every peer defaults ON; IRS is
  -- the deliberate exception). Guild funds is a sub-tick
  -- under auto-repair and means nothing without it.
  if type(db.vendorAutoRepair) ~= "boolean" then
    db.vendorAutoRepair = false
  end
  if type(db.vendorGuildRepair) ~= "boolean" then
    db.vendorGuildRepair = false
  end
  if type(db.vendorAutoSell) ~= "boolean" then
    db.vendorAutoSell = false
  end
  -- Vendor panel collapse (Thaxtin, 2026-12-26):
  -- remembered between merchants and sessions;
  -- expanded out of the box.
  if type(db.vendorPanelCollapsed) ~= "boolean" then
    db.vendorPanelCollapsed = false
  end
  -- Show vendor panel (1.5.0, CurseForge request,
  -- Thaxtin 2026-12-31): shown by default; unticking
  -- hides the panel (and its collapsed strip) at a
  -- merchant entirely. Chores still run — hiding the
  -- panel never switches a chore off.
  if type(db.vendorShowPanel) ~= "boolean" then
    db.vendorShowPanel = true
  end
  -- Options panel size (1.5.0, Feature 1): persisted across
  -- sessions, restored on open; nil = the default 580x560.
  if type(db.panelW) ~= "number" then db.panelW = nil end
  if type(db.panelH) ~= "number" then db.panelH = nil end
  -- (1.6.37) The last version seen at login, account-wide;
  -- nil = fresh install, which adopts silently. (1.2.2)
  -- The what's-new chat line it once gated is deleted
  -- (Jason's ruling, 2026-12-21 — no general chat
  -- chatter, no ticks); the mark still advances silently
  -- so a later discussion starts from sane state.
  if type(db.seenVersion) ~= "string" then db.seenVersion = nil end
  if type(db.point) ~= "string" then db.point = nil end
  if type(db.relPoint) ~= "string" then db.relPoint = nil end
  if type(db.x) ~= "number" then db.x = nil end
  if type(db.y) ~= "number" then db.y = nil end
  return db
end

local charSanitized, globalSanitized = false, false

local function CharDB()
  if not charSanitized then
    IdealReminderSystemCharDB = SanitizeCharDB(IdealReminderSystemCharDB)
    charSanitized = true
  end
  return IdealReminderSystemCharDB
end

local function GlobalDB()
  if not globalSanitized then
    IdealReminderSystemDB = SanitizeGlobalDB(IdealReminderSystemDB)
    globalSanitized = true
  end
  return IdealReminderSystemDB
end

BRM.CharDB = CharDB
BRM.GlobalDB = GlobalDB

-- Test-build tell (SOP section 27): active only in T
-- staging identity — version carries -T or BRM.NAME
-- carries the T prefix. Publish drops both, so the
-- marker (gold load line, red T badges) goes dark.
function BRM.IsTestBuild()
  return (type(BRM.VERSION) == "string"
      and BRM.VERSION:sub(-2) == "-T")
    or (type(BRM.NAME) == "string"
      and BRM.NAME:sub(1, 1) == "T")
end

-- (1.6.47) The standard Warlock demon summons — the ONLY
-- spells the pet re-summon piece learns or arms. Deliberately
-- not the Felguard / Inferno / Ritual of Doom: those are not
-- standard summons on this client.
local DEMON_SUMMON_IDS = {
  [688] = true, -- Summon Imp
  [697] = true, -- Summon Voidwalker
  [712] = true, -- Summon Succubus
  [691] = true, -- Summon Felhunter
}

function BRM.Print(msg)
  print("|cff66ccff" .. BRM.TITLE .. ":|r " .. tostring(msg))
end

-- (1.6.37) The version mark: seenVersion records the last
-- version seen at login, account-wide via GlobalDB. It
-- once gated a what's-new chat line on the first login
-- after an update; (1.2.2) that line is DELETED, with the
-- every-login line, by Jason's ruling of 2026-12-21 —
-- all general chat chatter out, no option ticks (ticks
-- discussable later). The mark itself stays and advances
-- silently: a fresh install adopts the current version,
-- an update moves the mark, nothing prints either way.
function BRM.CheckVersionNote()
  local gdb = GlobalDB()
  if gdb.seenVersion == nil then
    gdb.seenVersion = BRM.VERSION
  elseif gdb.seenVersion ~= BRM.VERSION then
    gdb.seenVersion = BRM.VERSION
  end
end

-- ------------------------------------------------------------ helpers ----

-- (1.6.47) Secret-guard sweep: any value the game hands back is
-- secret until proven plain, and even COMPARING a secret throws
-- on this client (the family rule, 2026-12-14). SpellInfo is the
-- shared spell read, so it now returns a SANITISED copy: the name
-- only when it is a plain string, the numeric fields only when
-- plain numbers; anything secret drops the field (or the whole
-- read, for the name) instead of travelling downstream.
local IsSecretValue = issecretvalue
  and function(v) return issecretvalue(v) == true end
  or function() return false end

local function SpellInfo(nameOrId)
  if not (C_Spell and C_Spell.GetSpellInfo) then return nil end
  local ok, info = pcall(C_Spell.GetSpellInfo, nameOrId)
  if not ok then
    return nil
  end
  if type(info) ~= "table" then return nil end
  local name = info.name
  if IsSecretValue(name) then
    return nil
  end
  if type(name) ~= "string" then return nil end
  local out = { name = name }
  for _, k in ipairs({ "spellID", "iconID", "iconFileID" }) do
    local v = info[k]
    if type(v) == "number" and not IsSecretValue(v) then out[k] = v end
  end
  return out
end

-- Known-check by spell ID (1.4.1): C_SpellBook.IsSpellKnown is the
-- API shipping Forever addons use (Dyre's Buff Reminders' Knows());
-- C_Spell.IsSpellKnown is kept as a fallback. ID-based checks do not
-- depend on name resolution at all.
function BRM.SpellKnownByID(id)
  if not id then return false end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, id)
    if ok then return known == true end
  end
  if C_Spell and C_Spell.IsSpellKnown then
    local ok, known = pcall(C_Spell.IsSpellKnown, id)
    if ok then return known == true end
  end
  return false
end

function BRM.SpellKnownByName(name)
  local info = SpellInfo(name)
  if not info or not info.spellID then return false end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, info.spellID)
    if ok then return known == true end
  end
  if C_Spell and C_Spell.IsSpellKnown then
    local ok, known = pcall(C_Spell.IsSpellKnown, info.spellID)
    if ok then return known and true or false end
  end
  -- Hardening (Forever audit, 2026-11-23): if IsSpellKnown were absent,
  -- failing closed here would silence every gated preset forever. On
  -- Forever, a name lookup only resolves for spells in your spellbook
  -- (the behaviour shipping Forever addons rely on), so a resolved name
  -- is itself the known-test.
  return true
end

-- Name of a spell by ID, via GetSpellInfo(id).name (1.4.2). This
-- is the ONLY sanctioned ID -> name path for click-to-cast: the
-- secure "spell1" attribute on this client generation is name-based,
-- and 1.4.1 could hand it a raw numeric ID (via C_Spell.GetSpellName
-- failing or the ID fallback below), which left Jason's clicks dead
-- in the real client even though the harness saw attributes set.
local function SpellNameByID(id)
  local info = SpellInfo(id)
  return info and info.name or nil
end
BRM.SpellNameByID = SpellNameByID

-- The spell a click should cast for a reminder (1.4.1 rework, 1.4.2
-- name hardening). If the preset carries spell IDs (rem.spells), the
-- cast is the highest rank the character KNOWS, chosen by ID — but
-- the value RETURNED (and later set as the secure attribute) is the
-- spell's NAME STRING, resolved via GetSpellInfo(id).name. If that
-- name genuinely cannot be resolved, fall back to the preset's
-- castList name entries. Name-based resolution (the 1.4.0 path) is
-- kept for presets without IDs. Returns a spell name string or nil —
-- never a numeric ID.
local function FirstKnownSpell(rem)
  if type(rem) ~= "table" then return nil end
  if rem.spells then
    for i = #rem.spells, 1, -1 do
      local id = rem.spells[i]
      if BRM.SpellKnownByID(id) then
        local nm = SpellNameByID(id)
        if nm then return nm end
        break -- known but unnamed: use the castList fallback below
      end
    end
  end
  if not rem.castList then return nil end
  for _, name in ipairs(rem.castList) do
    if BRM.SpellKnownByName(name) then return name end
  end
  return nil
end

-- The spell a click casts for a reminder, honouring the per-
-- character "Casts:" pill choice (1.4.1, Fault 6): a pinned spell
-- (rem.castChoice, set from the Reminders tab) wins when the
-- character knows it; a pinned-but-unknown spell falls back to Auto
-- (FirstKnownSpell — highest known). Exposed for the options pill
-- label and the slot tooltip, which must name the same spell.
function BRM.ResolveCastSpell(rem)
  local pinned = rem.castChoice
  if pinned then
    if rem.spells then
      for _, id in ipairs(rem.spells) do
        if SpellNameByID(id) == pinned and BRM.SpellKnownByID(id) then
          return pinned
        end
      end
    end
    if BRM.SpellKnownByName(pinned) then return pinned end
  end
  return FirstKnownSpell(rem)
end

-- Display name for a resolved spell (a name string since 1.4.2;
-- the numeric branch is defensive only).
function BRM.SpellDisplayName(spell)
  if type(spell) == "number" then
    if C_Spell and C_Spell.GetSpellName then
      local ok, nm = pcall(C_Spell.GetSpellName, spell)
      if ok and nm then return nm end
    end
    return tostring(spell)
  end
  return spell
end
BRM.FirstKnownSpell = FirstKnownSpell

-- (1.3.0) Spell-cooldown quieting: a spell reminder whose
-- cast spell is on its own cooldown stays quiet instead of
-- nagging "missing, click to cast" for a click that cannot
-- work yet (Carol's Elune's Light, 2026-12-05). Probe-proven
-- read (Lab, 2026-12-13): C_Spell.GetSpellCooldown BY SPELL
-- ID answers a table whose isActive flips on cast; the
-- duration field is a SECRET value and is never read here.
-- Name-based reads reported zero while ticking, so the read
-- is by ID only. Fail safe: anything but a plain
-- isActive == true (no API, throw, secret, non-table)
-- answers false and the reminder behaves as before.
local function SpellCooldownActive(rem)
  if not (C_Spell and C_Spell.GetSpellCooldown) then
    return false
  end
  local spell = BRM.ResolveCastSpell(rem)
  if not spell and rem.isCustom and rem.name
     and BRM.SpellKnownByName(rem.name) then
    spell = rem.name
  end
  if not spell then return false end
  local info = SpellInfo(spell)
  if not info or not info.spellID then return false end
  local ok, cd = pcall(C_Spell.GetSpellCooldown, info.spellID)
  if not ok then
    return false
  end
  if type(cd) ~= "table" then return false end
  local active = cd.isActive
  if IsSecretValue(active) then return false end
  return active == true
end
BRM.SpellCooldownActive = SpellCooldownActive

local function FmtTime(sec)
  sec = math.max(0, math.floor(sec + 0.5))
  if sec >= 3600 then return math.floor(sec / 3600) .. "h" end
  if sec >= 60 then return math.floor(sec / 60) .. "m" end
  return sec .. "s"
end
BRM.FmtTime = FmtTime

-- ------------------------------------------------------- aura scanning ----
-- Returns a list of aura tables, or nil when the read is unreliable:
-- an empty read in combat, or any aura whose NAME cannot be read
-- (an unidentifiable aura might be the buff being looked for, so
-- the unit answers "unknown", never a false "missing"). Secret or
-- throwing TIMER fields do not void a scan — see ScanUnitInner.

local IsSecret = issecretvalue and function(v) return issecretvalue(v) == true end
  or function(v) return false end

-- (1.6.47) The sweep's shared helpers, same discipline: a value
-- is used only when plain; anything secret, wrong-typed or
-- unreadable degrades to the caller's safe fallback, silently.
local function SafeNum(v, fallback)
  if type(v) == "number" then
    if not IsSecret(v) then return v end
  end
  return fallback
end
local function SafeCount(v) return SafeNum(v, 0) end
local function SafeItemName(id)
  if not (C_Item and C_Item.GetItemNameByID) then return nil end
  local ok, n = pcall(C_Item.GetItemNameByID, id)
  if not ok then
    return nil
  end
  if type(n) == "string" then
    if IsSecret(n) then
      return nil
    end
    return n
  end
  return nil
end
-- Container reads, sanitised at the source: the slot count and
-- the per-slot fields (ID keyed/compared, name stored/sorted,
-- icon stored, stack counted) are plain values or absent.
local function ContainerSlots(bag)
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return 0
  end
  local ok, n = pcall(C_Container.GetContainerNumSlots, bag)
  return SafeNum(ok and n or nil, 0)
end
local function ContainerInfo(bag, slot)
  if not (C_Container and C_Container.GetContainerItemInfo) then
    return nil
  end
  local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
  if not ok then
    return nil
  end
  if type(info) ~= "table" then return nil end
  local out = {}
  out.itemID = SafeNum(info.itemID, nil)
  if type(info.itemName) == "string" and not IsSecret(info.itemName) then
    out.itemName = info.itemName
  end
  out.iconFileID = SafeNum(info.iconFileID, nil)
  out.stackCount = SafeNum(info.stackCount, 1)
  out.isLocked = info.isLocked == true and not IsSecret(info.isLocked)
  return out
end
-- The .toc version, read the guarded way the panel header uses
-- (HeaderVersion in Options.lua): the .toc is the single source
-- for the build number; BRM.VERSION is the fallback. Shared by
-- the two button tooltips (the 2026-12-14 mirror rule).
function BRM.TocVersion()
  local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata)
    or _G.GetAddOnMetadata
  if getMeta then
    local ok, v = pcall(getMeta, BRM.NAME, "Version")
    if ok and type(v) == "string" and v ~= "" and not IsSecret(v) then
      return v
    end
  end
  return BRM.VERSION
end

-- (1.2.2) The button tooltips' information block (SOP
-- §19): the SAME lines on the minimap button and the
-- Titan button — one builder, so the mirror cannot
-- drift. Label-and-value, no sentences: how many
-- reminders are active right now, and which ones (the
-- holder named where there is one), capped at ten with
-- the overflow counted. The click lines are each
-- button's own and live with the buttons.
function BRM.ButtonTooltipInfoLines()
  -- Gated (sealed-resource) alerts are excluded: the game may
  -- or may not be showing them; Lua cannot know (desk4).
  local alerts = {}
  for _, a in ipairs((BRM.Engine and BRM.Engine.alerts) or {}) do
    if not a.gate then alerts[#alerts + 1] = a end
  end
  local lines = {}
  -- (1.4.0) Colour identity: colours are EMBEDDED in the
  -- shared lines (information cream), never added per
  -- surface, so minimap / Titan / broker render identically.
  if #alerts == 0 then
    lines[#lines + 1] = "|cffebe6d6Active reminders: none|r"
    return lines
  end
  lines[#lines + 1] = "|cffebe6d6Active reminders: "
    .. #alerts .. "|r"
  local shown = math.min(#alerts, 10)
  for i = 1, shown do
    local a = alerts[i]
    local name = (a.rem and (a.rem.label or a.rem.name))
      or "Reminder"
    if a.holder then name = name .. " — " .. a.holder end
    lines[#lines + 1] = "|cffebe6d6  " .. name .. "|r"
  end
  if #alerts > shown then
    lines[#lines + 1] = string.format(
      "|cffebe6d6  …and %d more|r", #alerts - shown)
  end
  return lines
end

-- (1.6.38) Per-aura tolerance. The pre-1.6.38 reader treated
-- ANY unreadable field on ANY aura as a failed scan of the
-- whole unit. Live evidence against that (Razorfen Kraul,
-- 2026-11-29): a party member's Soulstone buff read
-- perfectly — first slot, clean name — yet the party scan
-- reported the stone missing for a whole run, because one
-- of her OTHER buffs carried a secret timer field. On this
-- client, merely READING a secret aura field from tainted
-- code throws (a hand-run probe errored on exactly that
-- read); between the throw and the old guard, her whole
-- list was discarded either way. Each aura now stands or
-- falls alone:
--   - Identity (the name) is judged first. An aura whose
--     name is unreadable — secret, missing, or a read that
--     throws — cannot be identified, and it MIGHT be the
--     very buff being looked for, so it still marks the
--     whole unit unreadable (the scan returns nil): the
--     1.3.2 "unknown, never a false missing" protection,
--     narrowed to identification failures only.
--   - Timer/stack fields are read under a pcall with
--     secret values coerced to 0. The aura is identified
--     and present either way, so it is carried as
--     present-but-untimed, which the matching paths
--     already honour (an in-set ID matches untimed; the
--     name matcher needs no clock at all).
local function ScanUnitInner(unit)
  local out = {}
  local nameFailed = false
  for i = 1, 40 do
    local a = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
    if not a then break end
    local okN, name = pcall(function() return a.name end)
    if not okN or not name or IsSecret(name) then
      nameFailed = true
    else
      local entry = { name = name, stacks = 0, duration = 0,
        expirationTime = 0 }
      pcall(function()
        -- (1.6.47) These three ride along only when plain: the
        -- spellId is keyed and learned into the DB, the icon is
        -- compared and stored, the source is compared — every
        -- one of those throws on a secret value.
        local sid = a.spellId
        entry.spellId = (sid and not IsSecret(sid)) and sid or nil
        local ic = a.icon
        entry.icon = (ic and not IsSecret(ic)) and ic or nil
        local src = a.sourceUnit
        entry.sourceUnit = (src and not IsSecret(src)) and src or nil
        local dur = a.duration
        entry.duration = (dur and not IsSecret(dur)) and dur or 0
        local exp = a.expirationTime
        entry.expirationTime = (exp and not IsSecret(exp)) and exp or 0
        local apps = a.applications
        entry.stacks = (apps and not IsSecret(apps)) and apps or 0
      end)
      out[#out + 1] = entry
    end
  end
  if nameFailed then return nil end
  if InCombatLockdown() and #out == 0 then return nil end
  return out
end

local function ScanUnit(unit)
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
  if not UnitExists(unit) then return nil end
  -- pcall: if the client hands back secret values that error on touch,
  -- treat the whole read as unreadable rather than throwing every tick.
  local ok, res = pcall(ScanUnitInner, unit)
  if ok then return res end
  return nil
end

local function FindAura(auras, names, iconRef)
  if not auras or not names then return nil end
  for _, a in ipairs(auras) do
    for _, n in ipairs(names) do
      if a.name == n then return a end
    end
  end
  if iconRef then
    for _, a in ipairs(auras) do
      if a.icon == iconRef then return a end
    end
  end
  return nil
end

-- (1.6.2, Item C) ID-authoritative aura matching. Forever can
-- leave a HIDDEN, zero-duration aura entry carrying a buff's
-- name — Demon Armor's passive-style component aura is the live
-- case Jason caught: IRS's name-only FindAura latched onto the
-- ghost (its expirationTime is 0, hence 1.4.4's "expiring 0s"),
-- and Fix J's presence rule then counted it satisfied forever,
-- while Buff Reminder Forever, reading by spell ID, correctly
-- flagged the buff missing. Rule: when a reminder declares spell
-- IDs — rem.spells, a custom's rem.spellId, or IDs resolvable
-- from its castList names (the same ID lists icon/cast
-- resolution already uses) — an aura satisfies it ONLY if
-- aura.spellId is in that set; a name match with a foreign ID
-- never satisfies. Among in-set matches a timed entry
-- (expirationTime > 0) is preferred when several exist.
-- Reminders with NO ID list keep name matching unchanged (Well
-- Fed/iconMatch, Sleeping Bag, Camp Benefits, ID-less customs).
--
-- (1.6.3, Fault 2) The 1.6.2 rule overshot: Forever also re-IDs
-- genuine buffs (the same re-IDing seen in potions and camp
-- kits), so the REAL Demon Armor aura carries an ID outside the
-- classic set — Jason cast it and the reminder still read
-- "missing". Refined priority for ID-declaring reminders:
--   (a) an in-set ID match (timed preferred) — unchanged;
--   (b) otherwise a NAME-matched aura with a usable timer
--       (expirationTime > 0) satisfies — a real, standing buff —
--       and its spellId is LEARNED into the per-character DB
--       (cdb.learnedIDs[rem.key]), so later evaluations match
--       it by ID even if its name is reported differently;
--   (c) a name-matched ZERO-duration aura with a foreign ID
--       still never satisfies — the ghost guard stands.
-- Learning happens only inside FindAuraForRem, whose two call
-- sites are both fed by real scans: BuffState (the player's own
-- aura snapshot) for self reminders, and PartyBuffStateScan
-- (that path's own per-unit scans) for party reminders.
local function RemIDSet(rem)
  local set, any = {}, false
  if rem.spellId then set[rem.spellId] = true; any = true end
  -- (1.6.47) Aura-only IDs (war_soulstone's auraIds): the
  -- buff's OWN spell IDs, declared apart from `spells` so
  -- nothing else ever reads them — `spells` also feeds
  -- cast resolution and the icon walk, and the aura's IDs
  -- are not castable spells. Matching by the aura's ID is
  -- name-independent: Thaxtin's live case (2026-12-19) is
  -- the buff present and readable while its reported name
  -- does not match the preset's, so the name-only path
  -- read a covered player as missing.
  if rem.auraIds then
    for _, id in ipairs(rem.auraIds) do set[id] = true; any = true end
  end
  if rem.spells then
    for _, id in ipairs(rem.spells) do set[id] = true; any = true end
  end
  if rem.castList then
    for _, n in ipairs(rem.castList) do
      local info = SpellInfo(n)
      if info and info.spellID then set[info.spellID] = true; any = true end
    end
  end
  -- (1.6.3) Learned IDs join the accepted set.
  local learned = CharDB().learnedIDs[rem.key]
  if learned then
    for id in pairs(learned) do set[id] = true; any = true end
  end
  return set, any
end

local function LearnAuraID(rem, spellId)
  if not rem.key or not spellId then return end
  local cdb = CharDB()
  if type(cdb.learnedIDs) ~= "table" then cdb.learnedIDs = {} end
  local t = cdb.learnedIDs[rem.key]
  if type(t) ~= "table" then t = {}; cdb.learnedIDs[rem.key] = t end
  t[spellId] = true
end

local function FindAuraForRem(rem, auras, iconRef)
  if not auras then return nil end
  local set, any = RemIDSet(rem)
  if not any then
    return FindAura(auras, rem.names or (rem.name and { rem.name }),
      iconRef)
  end
  local untimed = nil
  for _, a in ipairs(auras) do
    if a.spellId and set[a.spellId] then
      if a.expirationTime and a.expirationTime > 0 then return a end
      if not untimed then untimed = a end
    end
  end
  if untimed then return untimed end
  -- (1.6.3, Fault 2, branch b) No in-set aura: accept a
  -- name-matched aura with a usable timer and learn its ID.
  -- Zero-duration name matches fall through to nil (branch c —
  -- the ghost guard).
  local names = rem.names or (rem.name and { rem.name })
  if names then
    for _, a in ipairs(auras) do
      if a.expirationTime and a.expirationTime > 0 then
        for _, n in ipairs(names) do
          if a.name == n then
            LearnAuraID(rem, a.spellId)
            return a
          end
        end
      end
    end
  end
  return nil
end

-- ------------------------------------------------------------- engine ----
-- Effective reminder: preset entry merged with overrides, or a custom.
-- Evaluation result: { rem=, state=, remaining=, holder=, icon=, text= }
-- state: "missing" | "expiring" | "low" | "goal" | "lowstacks"
-- (ok/unknown omitted)

local Engine = {
  playerAuras = nil,          -- last good player scan
  seenThisSession = {},       -- [key] = true once its buff was seen
  partyCache = {},            -- [reminderKey] = { expiry=, holder=, when= }
  itemCache = {},             -- [reminderKey] = { state=, total= } (1.3.0)
  emergencyCache = {},        -- [reminderKey] = { itemId=, name=, icon=, count= } best ladder item in bags (1.6.0)
  useItemCache = {},          -- [reminderKey] = carried granting item for useItem buff presets (1.6.2)
  foodList = nil,             -- distinct Fooddrink items in bags, best first (1.6.0)
  foodTier = {},              -- [itemID] tier cache
  foodInfo = {},              -- [itemID] = {health=, mana=} restore amounts (1.5.0)
  drinkList = nil,            -- plain drinks in bags (1.5.0)
  plainFoodList = nil,        -- plain foods in bags (1.5.0)
  _foodTierUnused = {},              -- [itemID] = 1 | 2 | false (excluded); session cache of tooltip classifications (1.6.2)
  petFoodDiet = {},           -- [itemID] = diet name | false; session cache of pet-food diet lines (1.6.11)
  petFoodDietSig = nil,       -- signature of the diet set petFoodDiet was built against; a new pet clears it (1.6.11)
  petFoodSuggestion = nil,    -- best carried food the current pet eats, resolved with the bag slice (1.6.11)
  petFoodKnown = false,       -- true only when the diet read AND the bag scan both succeeded (1.6.11)
  armedItem = {},             -- [reminderKey] = itemId a click will actually use; only ever written out of combat (1.6.0)
  stoneCache = nil,           -- best carried weapon stones by create spell, + the pick (1.6.44)
  armedStone = nil,           -- the stone entry a weapon click will use; only ever written out of combat (1.6.44)
  weaponCache = {},           -- [hand] = { equipped=, has=, readable=, expireAt= }
  partyResult = {},           -- [reminderKey] = last party scan result (1.3.0)
  wellFedIcon = nil,
  auraIcons = {},             -- [aura name] = icon, learned from scans (1.4.1)
  testUntil = 0,
  alerts = {},                -- current display list
  wasActive = {},             -- [key] = true if shown last evaluate
  lastActiveAt = {},          -- [key] = GetTime() last rebuild it showed
}
BRM.Engine = Engine

-- ---------------------------------------------------- icon resolution ----
-- One resolver for every icon the addon shows for a reminder (the
-- options rows and the reminder bar). 1.4.0 resolved row icons by
-- spell NAME through GetSpellInfo, first castList entry only: on
-- Forever a name lookup resolves only spellbook spells, so every
-- buff preset fell through to the same generic fallback (Jason's
-- retest — Camp Benefits, Well Fed, Demon Armor and Soulstone all
-- wearing one gold icon), while item rows, resolved by ID, were
-- correct. Resolution order now:
--   0. (1.4.2) an explicit item icon (rem.iconItem) — the Sleeping
--      Bag reminder represents the Cozy Sleeping Bag item, not the
--      Well Rested aura, whose own icon is a white mug in Forever;
--   1. the icon the client itself reported for that aura, learned
--      from our own scans (exact for Forever-only auras like Camp
--      Benefits / Well Rested that are not spellbook spells at all);
--   2. the highest rank's texture by spell ID (C_Spell.GetSpellTexture
--      resolves any spell in the database, known or not — Dyre's);
--   3. iconSpell's texture/info (non-castable auras, e.g. Soulstone);
--   4. spell icons by name, trying EVERY castList/names entry.
local function SpellTexture(x)
  if not (C_Spell and C_Spell.GetSpellTexture) then return nil end
  local ok, tex = pcall(C_Spell.GetSpellTexture, x)
  if ok and tex and not IsSecret(tex) then return tex end
  return nil
end

-- (1.6.42) The question-mark fileID. GetItemIconByID returns it —
-- truthy — for items that have no icon of their own on this
-- client (live probe, Jason's Test tab, 2026-12-05: item 54196
-- -> the question-mark fileID, while 13446 -> 134834).
-- 1.6.41's ladder walk
-- accepted it as an icon and stopped at the first rung, so the
-- Emergency: Healing Potion row still showed the question mark
-- in game. Every icon resolution goes through this helper, which
-- treats the question mark as "no icon".
local QUESTION_ICON = 134400
function BRM.ItemIconByID(id)
  if not (C_Item and C_Item.GetItemIconByID) then return nil end
  local ok, icon = pcall(C_Item.GetItemIconByID, id)
  if ok and icon and not IsSecret(icon) and icon ~= QUESTION_ICON then
    return icon
  end
  return nil
end

function BRM.SpellIconFor(rem)
  if rem.iconItem then
    local icon = BRM.ItemIconByID(rem.iconItem)
    if icon then return icon end
  end
  -- (1.6.47) The Firestone / Spellstone row wears the stone
  -- the player actually has: RefreshStones' pick (last-used
  -- stone first, then best rank, Firestone last) carries an
  -- item ID, and that item's own icon is the truthful face
  -- for the slot — a carried Spellstone no longer shows the
  -- Firestone icon (Thaxtin's live notice, 2026-12-19).
  if rem.key == "war_weapon" and rem.stones then
    if Engine.stoneCache and Engine.stoneCache.pick then
      local icon = BRM.ItemIconByID(Engine.stoneCache.pick.itemId)
      if icon then return icon end
    end
    -- (1.6.47) No stone carried: the click SUMMONS, so the
    -- icon follows the summon pick — ConfigureCast's own
    -- rule (the last-used stone's create when known, else
    -- the first known create in the preset's order). Before
    -- this the icon fell through to the Firestone rank list
    -- while the click cast Create Spellstone (Thaxtin,
    -- live, 2026-12-19: "shows firestone but casts
    -- spellstone, then turns to spell stone after stone is
    -- created").
    local summon = nil
    local last = CharDB().lastStone
    if last and BRM.SpellKnownByName(last) then summon = last end
    if not summon then
      for _, s in ipairs(rem.stones) do
        if BRM.SpellKnownByName(s.create) then
          summon = s.create
          break
        end
      end
    end
    if summon then
      local info = SpellInfo(summon)
      if info and (info.iconID or info.iconFileID) then
        return info.iconID or info.iconFileID
      end
    end
  end
  -- (1.4.3) Item reminders resolve through this shared path too
  -- (their first tracked item's icon), so every preset kind has
  -- exactly one resolver — the Engine used to special-case items
  -- after calling this, the rows in Options had their own branch.
  -- (1.6.41) Walk the WHOLE ladder, not just the top entry: the
  -- healing ladder's top ID (54196, one of the unverified
  -- Forever IDs) has no icon on this client, so the Emergency:
  -- Healing Potion row fell through to the fallback and showed
  -- a question mark — while the mana row, whose top ID is a
  -- classic one, showed fine (Jason's gallery screenshot,
  -- 2026-12-05). First entry whose icon resolves wins.
  local ids = {}
  if rem.itemId then ids[#ids + 1] = rem.itemId end
  if rem.items then
    for _, id in ipairs(rem.items) do ids[#ids + 1] = id end
  end
  for _, id in ipairs(ids) do
    local icon = BRM.ItemIconByID(id)
    if icon then return icon end
  end
  if rem.names and Engine.auraIcons then
    for _, n in ipairs(rem.names) do
      local ic = Engine.auraIcons[n]
      if ic then return ic end
    end
  end
  if rem.name and Engine.auraIcons and Engine.auraIcons[rem.name] then
    return Engine.auraIcons[rem.name]
  end
  if rem.spells then
    for i = #rem.spells, 1, -1 do
      local tex = SpellTexture(rem.spells[i])
      if tex then return tex end
    end
  end
  if rem.iconSpell then
    local tex = SpellTexture(rem.iconSpell)
    if tex then return tex end
    local info = SpellInfo(rem.iconSpell)
    if info then return info.iconID or info.iconFileID end
  end
  local candidates = {}
  if rem.castList then
    for _, n in ipairs(rem.castList) do candidates[#candidates + 1] = n end
  end
  if rem.names then
    for _, n in ipairs(rem.names) do candidates[#candidates + 1] = n end
  end
  if rem.name then candidates[#candidates + 1] = rem.name end
  for _, name in ipairs(candidates) do
    local info = SpellInfo(name)
    if info and (info.iconID or info.iconFileID) then
      return info.iconID or info.iconFileID
    end
    local tex = SpellTexture(name)
    if tex then return tex end
  end
  -- (1.4.3) Kind fallbacks, shared with the Reminders rows (which
  -- used to be the ONLY place these existed — the Engine's alert
  -- path never saw them, so a weapon reminder with no spell data
  -- of its own, e.g. Firestone/Spellstone before it gained its
  -- Create Firestone ranks above, rendered a question mark):
  -- weapon reminders use the sharpening-stone texture, pet
  -- reminders the Summon Imp spell texture (688, by ID — Dyre's
  -- pattern; name lookups only resolve spellbook spells).
  if rem.kind == "weapon" then
    return "Interface\\Icons\\INV_Stone_SharpeningStone_01"
  end
  if rem.kind == "pet" then
    local tex = SpellTexture(688)
    if tex then return tex end
  end
  return nil
end

-- (1.6.1) Mana-gated presets (resource = "mana") are only
-- effective for mana users: UnitPowerType("player") == 0. For
-- rage/energy/focus characters the preset is absent entirely —
-- no alert and no Reminders row — the same filtering shape as
-- the class presets. An unreadable power type fails closed
-- (treated as non-mana: the row simply isn't offered).
local MANA_POWER_TYPE = (Enum and Enum.PowerType
  and Enum.PowerType.Mana) or 0
local function PlayerUsesMana()
  if not UnitPowerType then return false end
  local ok, pt = pcall(UnitPowerType, "player")
  return ok and pt == MANA_POWER_TYPE
end

local function GetEffectiveReminders()
  local cdb = CharDB()
  local _, class = UnitClass("player")
  if IsSecret(class) then class = nil end -- compared below
  local list = {}
  for _, p in ipairs(BRM.Presets) do
    if (p.class == "ALL" or p.class == class)
       and (p.resource ~= "mana" or PlayerUsesMana()) then
      local ov = cdb.overrides[p.key] or {}
      local rem = {}
      for k, v in pairs(p) do rem[k] = v end
      rem.isCustom = false
      rem.enabled = ov.enabled
      if rem.enabled == nil then rem.enabled = (p.default ~= false) end
      rem.warn = ov.warn or p.warn or 60
      rem.castChoice = ov.castChoice
      rem.min = ov.min or p.min
      rem.mode = ov.mode or p.mode or "low"
      -- (1.6.36) Shard trim: the cap and its toggle ride the
      -- same override table as min/mode. trim defaults OFF —
      -- only an explicit tick (ov.trim == true) arms it.
      rem.max = ov.max or p.max
      rem.trim = ov.trim == true
      -- (1.6.44) The Firestone / Spellstone click-to-summon
      -- tick: the per-character override wins when set, the
      -- preset's own default (ON for war_weapon) otherwise.
      rem.summon = ov.summon
      if rem.summon == nil then rem.summon = p.summon end
      rem.threshold = ov.threshold or p.threshold or 30
      rem.pinFood = ov.pinFood
      list[#list + 1] = rem
    end
  end
  for i, c in ipairs(cdb.customs) do
    local rem = {}
    for k, v in pairs(c) do rem[k] = v end
    rem.isCustom = true
    rem.customIndex = i
    rem.key = "custom_" .. i
    if rem.enabled == nil then rem.enabled = true end
    rem.warn = rem.warn or 60
    list[#list + 1] = rem
  end
  return list
end
BRM.GetEffectiveReminders = GetEffectiveReminders

local function BuffState(rem, auras)
  -- returns state, remaining, aura  (state nil = ok, "unknown" = no data)
  -- (1.6.3) Carried-item gate (Rose's decision on Jason's
  -- delegation): a buff preset flagged requiresItem applies only
  -- while its granting item is actually in the bags. For the
  -- Sleeping Bag this REPLACES the old trackAfterSeen
  -- session-silence: characters who don't carry a Cozy Sleeping
  -- Bag are never nagged, and characters who do are reminded
  -- from login like any other buff — no seen-this-session
  -- requirement. The carried check rides the useItem cache
  -- (RefreshUseItems, refreshed on the bag-slice rhythm — login,
  -- bag events, combat end — before every Rebuild those events
  -- drive), so there is no second bag scan. Camp Benefits
  -- deliberately has NO requiresItem flag: it alerts regardless
  -- of kit carriage (Jason-tested in 1.6.2); without a kit its
  -- click just can't place a camp.
  if rem.requiresItem and not (Engine.useItemCache
     and Engine.useItemCache[rem.key]) then
    return nil, nil, nil
  end
  if not auras then
    -- Fall back to the session cache: if we saw it with time left, and
    -- that time is still in the future, treat as expiring-soon at worst.
    local cached = Engine.seenExpiry and Engine.seenExpiry[rem.key]
    if cached and cached > GetTime() then
      local rem_sec = cached - GetTime()
      if rem_sec <= (rem.warn or 60) then return "expiring", rem_sec, nil end
      return nil, rem_sec, nil
    end
    return "unknown", nil, nil
  end
  local iconRef = nil
  if rem.iconMatch then iconRef = Engine.wellFedIcon end
  -- (1.6.2, Item C; refined 1.6.3, Fault 2) ID-authoritative
  -- when the reminder declares IDs (customs with a spellId
  -- included); name matching for ID-less reminders, and — since
  -- 1.6.3 — a timed name match also satisfies an ID-declaring
  -- reminder and teaches it the aura's real (re-ID'd) spell ID.
  -- A zero-duration foreign-ID name match never satisfies.
  local aura = FindAuraForRem(rem, auras, iconRef)
  if aura and rem.iconMatch and aura.name == (rem.names and rem.names[1]) then
    Engine.wellFedIcon = aura.icon
  end
  if not aura then
    if rem.trackAfterSeen and not Engine.seenThisSession[rem.key] then
      return nil, nil, nil -- never had it this session: stay silent
    end
    if Engine.scanStale then
      -- Working from a pre-combat snapshot: absence here proves nothing.
      return "unknown", nil, nil
    end
    return "missing", nil, nil
  end
  Engine.seenThisSession[rem.key] = true
  Engine.seenExpiry = Engine.seenExpiry or {}
  -- (1.5.0, Fix J) Presence is ground truth; the clock is not.
  -- Forever can report a PRESENT aura whose expirationTime is
  -- zero/unusable — trusting it made `remaining` <= 0 on every
  -- scan, so the reminder stuck at "expiring 0s" forever after
  -- the buff was cast (Jason's Demon Armor, 1.4.4 test). Only a
  -- usable expiry (in the future) is cached in seenExpiry; a
  -- broken clock never overrules the aura standing right there.
  local usableExpiry = aura.duration and aura.duration > 0
    and aura.expirationTime and aura.expirationTime > GetTime()
  if usableExpiry then
    Engine.seenExpiry[rem.key] = aura.expirationTime
  end
  if rem.minStacks and (aura.stacks or 0) < rem.minStacks
     and aura.duration and aura.duration > 0 then
    return "lowstacks", aura.expirationTime - GetTime(), aura
  end
  if not aura.duration or aura.duration == 0 then
    return nil, nil, aura -- permanent/toggle aura: present is enough
  end
  if not usableExpiry then
    return nil, nil, aura -- present, but its clock is broken: satisfied
  end
  local remaining = aura.expirationTime - GetTime()
  if remaining <= (rem.warn or 60) then return "expiring", remaining, aura end
  return nil, remaining, aura
end

-- Weapon enchants, the Forever way (pattern used by shipping Forever
-- addons): C_Item.GetWeaponEnchantInfo lists every enchant on the slot —
-- temporary enchants (oils, stones, poisons) and imbues count; permanent
-- enchants don't. The classic global is kept only as a guarded fallback;
-- calling it bare would error every tick if it is absent on this client.
local ENCHANT_PERMANENT = Enum and Enum.ItemEnchantType
  and Enum.ItemEnchantType.Permanent or 1

local function WeaponEnchantMS(hand)
  if C_Item and C_Item.GetWeaponEnchantInfo and Enum and Enum.WeaponSlot then
    local slot = hand == "off" and Enum.WeaponSlot.OffHand
      or Enum.WeaponSlot.MainHand
    local ok, list = pcall(C_Item.GetWeaponEnchantInfo, slot)
    if ok and type(list) == "table" then
      local has, exp = false, nil
      for _, e in pairs(list) do
        if type(e) == "table" and e.hasEnchant
           and not IsSecret(e.hasEnchant)
           and not IsSecret(e.enchantType)
           and e.enchantType ~= ENCHANT_PERMANENT then
          has = true
          if type(e.timeLeft) == "number" and not IsSecret(e.timeLeft)
             and e.timeLeft > 0 then
            exp = math.max(exp or 0, e.timeLeft)
          end
        end
      end
      return has, exp, true
    end
  end
  if not GetWeaponEnchantInfo then return nil, nil, false end
  local ok, hasMain, mainExp, _, _, hasOff, offExp =
    pcall(GetWeaponEnchantInfo)
  if not ok then return nil, nil, false end
  -- (1.6.47) The classic fallback's returns are game values too:
  -- truth-testing or returning a secret expiry bare is the same
  -- bite, so both are coerced plain before they travel.
  local function plainBool(v)
    return (v and not IsSecret(v)) and true or false
  end
  local function plainExp(v)
    return (type(v) == "number" and not IsSecret(v)) and v or nil
  end
  if hand == "off" then return plainBool(hasOff), plainExp(offExp), true end
  return plainBool(hasMain), plainExp(mainExp), true
end

-- A fishing pole is not a weapon you can enchant, poison or oil:
-- while one is in the main hand, the weapon reminders don't apply —
-- the same shape as the R1 no-weapon case below (a peer changelog
-- fixed the identical false alert: "a fishing pole no longer counts
-- as a weapon"). Detection is by item class/subclass from
-- C_Item.GetItemInfoInstant (Weapon class, Fishingpole subclass) —
-- instant reads static item data, so it is valid inside the
-- equipment-event read. Any doubt (API absent, no data back, secret
-- values) answers "not a pole": the guard only ever silences a
-- reminder it is sure about, and unknown items stay normal weapons.
-- (1.3.1.)
local WEAPON_CLASS_ID = Enum and Enum.ItemClass
  and Enum.ItemClass.Weapon or 2
local FISHING_POLE_SUBCLASS_ID = Enum and Enum.ItemWeaponSubclass
  and Enum.ItemWeaponSubclass.Fishingpole or 20

local function IsFishingPole(itemID)
  if not itemID or not (C_Item and C_Item.GetItemInfoInstant) then
    return false
  end
  local ok, _, _, _, _, _, classID, subClassID =
    pcall(C_Item.GetItemInfoInstant, itemID)
  if not ok or IsSecret(classID) or IsSecret(subClassID) then
    return false
  end
  return classID == WEAPON_CLASS_ID
    and subClassID == FISHING_POLE_SUBCLASS_ID
end

-- Weapon state is cached per hand and re-read only on events that can
-- change it (equipment / inventory change, a finished cast, a bag
-- change from applying a stone/oil/poison, combat end, login — the
-- event-driven shape shipping Forever peers use). Between reads,
-- WeaponState derives the answer from the cached read + the clock:
-- the same answers the pre-1.3.0 per-second rescan gave, without the
-- API calls. (R2 rework, 1.3.0.)
local function RefreshWeapon(hand)
  local okI, itemID = pcall(GetInventoryItemID, "player",
    hand == "off" and 17 or 16)
  if not okI or IsSecret(itemID) then itemID = nil end
  local c = {
    -- No weapon equipped in the slot at all: the reminder doesn't
    -- apply (the R1 guard, preserved — it now lives in the read).
    equipped = itemID ~= nil,
  }
  if c.equipped and hand == "main" and IsFishingPole(itemID) then
    -- Fishing pole in the main hand (slot 16): not an enchantable
    -- weapon, so the reminder doesn't apply (1.3.1 pole guard).
    c.equipped = false
  end
  if c.equipped then
    local has, expMs, readable = WeaponEnchantMS(hand)
    c.has, c.readable = has, readable
    if has and expMs and expMs > 0 then
      c.expireAt = GetTime() + expMs / 1000
    end
  end
  Engine.weaponCache[hand] = c
end

local function WeaponState(rem)
  local hand = rem.hand or "main"
  local c = Engine.weaponCache[hand]
  if not c or (c.equipped and not c.readable) then
    -- First sight of this hand, or the last read came back unreadable
    -- (transient): read now. An unreadable state is never kept as an
    -- answer, so recovery matches the old rescan behaviour.
    RefreshWeapon(hand)
    c = Engine.weaponCache[hand]
  end
  if not c.equipped then return nil end
  if not c.readable then return nil end -- unknown: never false-alarm
  if not c.has then return "missing", nil end
  if not c.expireAt then
    -- (1.5.0, Fix J) Enchant present, but the client reported no
    -- usable time left for it: presence wins — satisfied. The
    -- pre-1.5.0 code answered "expiring", 0 here (a present
    -- enchant whose clock read zero), the same broken-clock trap
    -- as Fix J's buff case: the alert could never clear while
    -- the enchant stood. When a usable expiry IS reported, the
    -- warn/missing logic below is unchanged.
    return nil
  end
  local remaining = c.expireAt - GetTime()
  if remaining <= 0 then return "missing", nil end
  if remaining <= (rem.warn or 60) then return "expiring", remaining end
  return nil, remaining
end

-- ---------------------------------- item cooldowns (1.6.32) ----
-- Jason's probes (2026-11-28) mapped this client's cooldown
-- doors, and they are NOT the documented ones: C_Item.
-- GetItemCooldown and the global GetItemCooldown are both
-- nil, the global GetContainerItemCooldown is nil, and the
-- item's SPELL carries no cooldown (C_Spell.GetSpellCooldown
-- read zeros while the satchel's cooldown ran). The cooldown
-- lives on the item's SLOT: equipped items answer
-- GetInventoryItemCooldown("player", slot) — the satchel
-- read start / 600 / enabled, live — and bag items answer
-- C_Container.GetItemCooldown(bag, slot). ItemCooldownInfo
-- locates the item (equipment first, then bags 0-4) and
-- reads its slot. Returns found, start, duration; start is
-- nil when the item was found but its cooldown could not
-- be read (callers stay quiet rather than guess).
local function ItemCooldownInfo(itemId)
  if not itemId then return false end
  if GetInventoryItemID and GetInventoryItemCooldown then
    for slot = 1, 19 do
      local ok, id = pcall(GetInventoryItemID, "player", slot)
      if ok and not IsSecret(id) and id == itemId then
        local okc, start, dur = pcall(GetInventoryItemCooldown,
          "player", slot)
        if okc and type(start) == "number" and type(dur) == "number"
           and canaccessvalue(start) and canaccessvalue(dur) then
          return true, start, dur
        end
        return true
      end
    end
  end
  if C_Container and C_Container.GetContainerItemInfo
     and C_Container.GetItemCooldown then
    for bag = 0, 4 do
      local slots = ContainerSlots(bag)
      for slot = 1, slots do
        local info = ContainerInfo(bag, slot)
        if info and info.itemID == itemId then
          local okc, start, dur = pcall(C_Container.GetItemCooldown,
            bag, slot)
          if okc and type(start) == "number"
             and type(dur) == "number"
             and canaccessvalue(start) and canaccessvalue(dur) then
            return true, start, dur
          end
          return true
        end
      end
    end
  end
  return false
end
BRM.ItemCooldownInfo = ItemCooldownInfo

-- Does the item have a use effect at all? (The gate for
-- cooldown watch: an item you cannot use has nothing to
-- watch.) Probed live: the satchel answers this call with
-- its use spell (1309685). The C_Item-namespaced name is
-- tried first, the classic global second — the probe's
-- chain, kept as-is.
local function ItemUseSpell(itemId)
  local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  if not f or not itemId then return nil end
  local ok, name, spellId = pcall(f, itemId)
  if not ok then return nil end
  if spellId and canaccessvalue(spellId) then return spellId end
  if type(name) == "string" and canaccessvalue(name) then
    return name
  end
  return nil
end
BRM.ItemUseSpell = ItemUseSpell

-- (1.6.36) Soul Shard trim. The client's rule (Jason's
-- probe, 2026-11-29): DeleteCursorItem is a protected
-- function — chat-typed code calling it earns an
-- ADDON_ACTION_BLOCKED and the item stays on the cursor.
-- What the shipping Forever shard addons do instead, and
-- what this mirrors: the delete rides a REAL click on a
-- button, one item per click. IRS's button is the Soul
-- Shards bar slot itself while its alert state is "over"
-- (armed via slot.trimKey in ConfigureCast; the click
-- lands in the slot's OnClick hook in MakeDisplay).
-- Guardrails, all Jason's: only item 6265 is ever touched,
-- only the excess above the cap, never in combat, never
-- from a soul bag (its shards count toward the total but
-- are never deleted — the SoulWarden rule), and every
-- outcome is printed, never silent.
local function IsSoulBag(bag)
  if bag == 0 then return false end
  local toInv = ContainerIDToInventoryID
  local inv = toInv and toInv(bag)
  if not inv then return false end
  local id = GetInventoryItemID and GetInventoryItemID("player", inv)
  if not id or not (C_Item and C_Item.GetItemInfoInstant) then
    return false
  end
  local ok, _, _, _, _, _, classID, subClassID =
    pcall(C_Item.GetItemInfoInstant, id)
  if not ok or IsSecret(classID) or IsSecret(subClassID) then
    return false
  end
  local contClass = Enum and Enum.ItemClass
    and Enum.ItemClass.Container
  local soulSub = Enum and Enum.ItemContainerSubclass
    and Enum.ItemContainerSubclass.Soul
  if contClass and soulSub then
    return classID == contClass and subClassID == soulSub
  end
  -- Enum paths unavailable: the classic numbering
  -- (Container class 4, Soul subclass 1) is the fallback.
  return classID == 4 and subClassID == 1
end

local function TrimOneShard(rem)
  if InCombatLockdown() then
    BRM.Print("Can't trim Soul Shards in combat.")
    return
  end
  local numSlots = (C_Container and C_Container.GetContainerNumSlots)
    or GetContainerNumSlots
  local getInfo = C_Container and C_Container.GetContainerItemInfo
  local pickup = C_Container and C_Container.PickupContainerItem
  if not (numSlots and getInfo and pickup
     and CursorHasItem and DeleteCursorItem) then
    BRM.Print("This client doesn't give IRS a way to trim shards.")
    return
  end
  if CursorHasItem() then
    BRM.Print("Your cursor is holding something — shard trim cancelled.")
    return
  end
  local itemId = rem.items and rem.items[1]
  if not itemId then return end
  local total = SafeCount(C_Item and C_Item.GetItemCount
    and C_Item.GetItemCount(itemId, false))
  local max = rem.max or total
  if total <= max then return end -- stale slot; nothing to do
  for bag = 0, 4 do
    if not IsSoulBag(bag) then
      local n = SafeNum(numSlots(bag), 0)
      for s = 1, n do
        local okI, info = pcall(getInfo, bag, s)
        if okI and type(info) == "table"
           and not IsSecret(info.itemID) and info.itemID == itemId then
          pickup(bag, s)
          if CursorHasItem() then
            DeleteCursorItem()
            if not CursorHasItem() then
              BRM.Print("Trimmed a Soul Shard — " .. (total - 1)
                .. " left (max " .. max .. ").")
              BRM.Evaluate()
            else
              -- The delete was refused AFTER the pickup:
              -- the shard is sitting on the cursor and the
              -- player must be told exactly where it went.
              BRM.Print("The game blocked that delete — the shard"
                .. " is on your cursor; click an empty bag slot"
                .. " to put it back.")
            end
          else
            BRM.Print("Couldn't pick up a shard to trim.")
          end
          return
        end
      end
    end
  end
  BRM.Print("No Soul Shards outside your soul bag to trim.")
end
BRM.TrimOneShard = TrimOneShard

local function ItemStateFresh(rem)
  if rem.mode == "cd" then
    -- (1.6.32) Cooldown watch: no counting. The alert is the
    -- cooldown FINISHING (state "ready"); while it ticks the
    -- reminder is quiet and the second return carries the
    -- seconds left. An item neither worn nor bagged cannot
    -- be used at all — that is "missing", as in count mode.
    local found, start, dur = ItemCooldownInfo(rem.itemId)
    if not found then return "missing", 0 end
    if not start then return nil end
    local left = start + dur - GetTime()
    if dur > 0 and left > 0 then return nil, left end
    return "ready", 0
  end
  if not (C_Item and C_Item.GetItemCount) then return nil end
  local total = 0
  if rem.items then
    for _, id in ipairs(rem.items) do
      total = total + SafeCount(C_Item.GetItemCount(id, false))
    end
  elseif rem.itemId then
    total = SafeCount(C_Item.GetItemCount(rem.itemId, false))
  end
  local target = rem.min or 1
  if rem.mode == "goal" then
    -- Farming-goal mode: alert when the count reaches the target. The
    -- alert stays up (quietly — the sound fires once, on first showing,
    -- via the wasActive tracker in Evaluate) until the count drops
    -- below the target again, which re-arms it for the next run.
    if total >= target then return "goal", total end
    return nil, total
  end
  if total < target then return "low", total end
  -- (1.6.36) Over the cap: only a canTrim preset whose trim
  -- toggle is ON ever reports this, and never when the cap
  -- sits below the warn-below target (a contradictory pair
  -- the row's commit clamp already prevents; this is the
  -- belt to its braces). The alert's remaining is the total,
  -- like "low" — PaintSlot derives the excess from rem.max.
  if rem.canTrim and rem.trim and rem.max
     and rem.max >= target and total > rem.max then
    return "over", total
  end
  return nil, total
end

-- Item counts are cached per reminder and recounted only when bags can
-- have changed (BAG_UPDATE_DELAYED, login, an options change via the
-- full Evaluate) — never on a timer. (R2 rework, 1.3.0.)
local function ItemState(rem)
  -- (1.6.32) Cooldown-watch reminders read time itself, so
  -- the bag-event cache below can never hold their state —
  -- a cooldown expiring changes nothing in the bags. They
  -- compute fresh on every rebuild; the 1s ticker drives
  -- the ready transition.
  if rem.mode == "cd" then return ItemStateFresh(rem) end
  local c = Engine.itemCache[rem.key]
  if not c then
    local state, total = ItemStateFresh(rem)
    c = { state = state, total = total }
    Engine.itemCache[rem.key] = c
  end
  return c.state, c.total
end

local function RefreshItems()
  for _, rem in ipairs(GetEffectiveReminders()) do
    if rem.enabled and rem.kind == "item" then
      local state, total = ItemStateFresh(rem)
      Engine.itemCache[rem.key] = { state = state, total = total }
    end
  end
end

-- ------------------------------------- emergency + food (1.6.0) ----
-- Two more bag-driven slices in the R2 shape: they re-read ONLY on
-- bag events, login, and combat end — never on the ticker. The
-- emergency cache holds, per emergency reminder, the best ladder
-- item actually in the bags; the food list holds every distinct
-- Fooddrink item in the bags, best first, for the Well Fed click.

-- The best (first, top-down) ladder entry carried, or nil.
local function BestInLadder(items)
  if not items or not (C_Item and C_Item.GetItemCount) then return nil end
  for _, id in ipairs(items) do
    local n = SafeCount(C_Item.GetItemCount(id, false))
    if n > 0 then
      return {
        itemId = id, count = n,
        name = SafeItemName(id) or ("Item " .. id),
        icon = BRM.ItemIconByID(id),
      }
    end
  end
  return nil
end

local function RefreshEmergency()
  for _, rem in ipairs(GetEffectiveReminders()) do
    if rem.kind == "emergency" then
      Engine.emergencyCache[rem.key] = BestInLadder(rem.items)
    end
  end
end

-- (1.6.2) Buff presets may declare the item that grants them
-- (useItem: one item ID, or a best-first ladder of IDs like the
-- emergency items). The carried item is cached here on the same
-- bag-slice rhythm as the emergency cache; Rebuild arms the
-- buff's bar slot with it so a click USES the item — the Cozy
-- Sleeping Bag (211527) for Well Rested, and a campfire kit for
-- Camp Benefits. Forever evidence for the camp: a camp is placed
-- by USING a Campfire Kit item from the bags (Cooking-crafted;
-- Mobalytics/Icy Veins Forever campfire guides), kits verified
-- in client 1.60.1.71139 data — Expert 279974, Journeyman 279961
-- (Endgame Tools), Basic 279981 (WCLBox Forever DB). Best first:
-- the biggest fire the player carries is the one a click places.
local function RefreshUseItems()
  for _, rem in ipairs(GetEffectiveReminders()) do
    if rem.useItem then
      local ladder = type(rem.useItem) == "table" and rem.useItem
        or { rem.useItem }
      Engine.useItemCache[rem.key] = BestInLadder(ladder)
    end
  end
end


-- Food CANDIDATE classification, the GetItemInfoInstant pattern
-- the fishing-pole guard already uses on this client (and Dyre's
-- Consumables bar uses for ammo): it returns NUMERIC class/subclass
-- IDs. The client's own generated constants (ItemConstants-
-- Documentation) pin them: Enum.ItemClass.Consumable = 0 and
-- Enum.ItemConsumableSubclass.Fooddrink = 5. Food and DRINK share
-- subclass 5 — no class/subclass read can tell them apart, which
-- is why 1.6.0's Auto ranked by level alone and, in Jason's live
-- test, drank a Sweet Nectar (a mana drink) instead of eating.
-- 1.6.2 settles food-vs-drink from the item's own tooltip text
-- (FoodTierFor, below); this subclass read is only the candidate
-- filter that decides what gets tooltip-scanned at all.
local CONSUMABLE_CLASS_ID = Enum and Enum.ItemClass
  and Enum.ItemClass.Consumable or 0
local FOOD_SUBCLASS_ID = Enum and Enum.ItemConsumableSubclass
  and Enum.ItemConsumableSubclass.Fooddrink or 5

local function IsFoodItem(itemID)
  if not itemID or not (C_Item and C_Item.GetItemInfoInstant) then
    return false
  end
  local ok, _, _, _, _, _, classID, subClassID =
    pcall(C_Item.GetItemInfoInstant, itemID)
  if not ok or IsSecret(classID) or IsSecret(subClassID) then
    return false
  end
  return classID == CONSUMABLE_CLASS_ID and subClassID == FOOD_SUBCLASS_ID
end

-- Required level + item level for Auto's ranking, from the full
-- item info (GetItemInfo returns them at positions 5 and 4).
-- Uncached/unknown items rank 0 — they sort last, never error.
local function ItemLevels(itemID)
  if not (C_Item and C_Item.GetItemInfo) then return 0, 0 end
  local ok, _, _, _, itemLevel, minLevel = pcall(C_Item.GetItemInfo, itemID)
  if not ok or IsSecret(itemLevel) or IsSecret(minLevel) then
    return 0, 0
  end
  return minLevel or 0, itemLevel or 0
end
-- (1.6.44) Weapon stones for the Firestone / Spellstone
-- apply flow. The stones are found in the bags BY NAME —
-- any rank of either stone, matched on the name's tail
-- ("Firestone" / "Spellstone", the preset header's own
-- matched-by-name rule) — so no stone item IDs are
-- assumed and Forever's IDs, whatever they are, work.
-- Within a type the best rank wins (highest required
-- level, then item level — the ItemLevels read the food
-- ranking already uses). The PICK across types follows
-- Jason's design point (2026-12-06): a carried stone
-- always wins over summoning; between the two types the
-- stone the player last used or summoned through the
-- slot (CharDB lastStone) wins when carried, else the
-- higher rank, else the Firestone. Refreshed on the
-- bag-slice rhythm, never on the ticker.
local function RefreshStones()
  Engine.stoneCache = nil
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return
  end
  local best = {}
  for bag = 0, 4 do
    local slots = ContainerSlots(bag)
    for slot = 1, slots do
      local info = ContainerInfo(bag, slot)
      if info and info.itemID then
        local name = info.itemName or SafeItemName(info.itemID)
        if type(name) == "string" then
          local create = nil
          if name:sub(-10) == "Spellstone" then
            create = "Create Spellstone"
          elseif name:sub(-9) == "Firestone" then
            create = "Create Firestone"
          end
          if create then
            local minLevel, itemLevel = ItemLevels(info.itemID)
            local cur = best[create]
            if not cur or minLevel > cur.minLevel
               or (minLevel == cur.minLevel
                   and itemLevel > cur.itemLevel) then
              best[create] = {
                itemId = info.itemID, name = name,
                create = create, minLevel = minLevel,
                itemLevel = itemLevel,
              }
            end
          end
        end
      end
    end
  end
  local last = CharDB().lastStone
  local pick = (last and best[last]) or nil
  if not pick then
    for _, create in ipairs({ "Create Firestone",
        "Create Spellstone" }) do
      local e = best[create]
      if e and (not pick or e.minLevel > pick.minLevel) then
        pick = e
      end
    end
  end
  if pick then
    Engine.stoneCache = { pick = pick, byCreate = best }
  end
end
BRM.RefreshStones = RefreshStones

-- (1.6.47) The carried Soulstone: the conjured item in the
-- bags, found by EXACT rank name. A name-tail match also
-- caught quest items ending in "Soulstone" ("Amberhall's
-- Soulstone", Thaxtin live 2026-12-27) and armed the
-- reminder click with the quest item — exact names only.
-- The party scan reads the
-- BUFF on a person; this is the other half of the
-- reminder's world — a stone made but not yet used. Before
-- this read existed, that state rendered as "Missing" and
-- the slot offered a conjure the game refuses (Thaxtin,
-- live, 2026-12-19: a stone in his bags and on his action
-- bar, and the slot still offering Create Soulstone).
local SOULSTONE_NAMES = {
  ["Minor Soulstone"] = true, ["Lesser Soulstone"] = true,
  ["Soulstone"] = true, ["Greater Soulstone"] = true,
  ["Major Soulstone"] = true, ["Master Soulstone"] = true,
  ["Demonic Soulstone"] = true,
}
local function RefreshSoulstone()
  Engine.soulstoneCache = nil
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return
  end
  for bag = 0, 4 do
    local slots = ContainerSlots(bag)
    for slot = 1, slots do
      local info = ContainerInfo(bag, slot)
      if info and info.itemID then
        local name = info.itemName or SafeItemName(info.itemID)
        if type(name) == "string" and SOULSTONE_NAMES[name] then
          Engine.soulstoneCache = { itemId = info.itemID, name = name }
          return
        end
      end
    end
  end
end
BRM.RefreshSoulstone = RefreshSoulstone


-- (1.6.2) Food tiers, from the item's own tooltip text, read once
-- per distinct item per session through a hidden scanning
-- tooltip over the item's actual bag slot (SetBagItem — the
-- reliable route; the line FontStrings are the standard
-- <name>TextLeft<i> regions of a GameTooltipTemplate frame):
--   tier 1 — a line promises "Well Fed": a true buff food.
--   tier 2 — a line restores HEALTH, no Well Fed mention: plain
--            food (the bread/cheese class).
--   excluded (nil) — everything else in the subclass: mana-only
--            drinks like Sweet Nectar, alcohol, and anything the
--            scan could not confirm. Excluded items never enter
--            the food list, so Auto can never pick one and the
--            Food: menu never shows one.
-- Every read is pcall-guarded. If the bag-slot read yields no
-- classification, a hyperlink read gets one more chance (the
-- same item text by another door); anything still unconfirmed
-- is excluded — a scan error can never arm a drink.
local scanTip, SCANTIP_NAME = nil, "IdealReminderSystemScanTip"

local function ScanTipLines()
  local lines = {}
  if not scanTip then return lines end
  local n = 0
  local ok, c = pcall(scanTip.NumLines, scanTip)
  if ok and type(c) == "number" then n = c end
  for i = 1, n do
    local fs = _G[SCANTIP_NAME .. "TextLeft" .. i]
    if fs and type(fs.GetText) == "function" then
      local okT, txt = pcall(fs.GetText, fs)
      if okT and type(txt) == "string" then
        lines[#lines + 1] = txt
      end
    end
  end
  return lines
end

-- (1.6.35) A scan counts as READ only when the tooltip carried
-- the item's real text. At login, or right after an item lands
-- in the bags, the client may not have its details yet: the
-- tooltip then shows nothing at all, or a "Retrieving item
-- information..." placeholder. Remembering that blank as
-- "not food" poisoned the item for the whole session — Jason's
-- sagefish (2026-11-29): two Well Fed fish in his bags while
-- the Well Fed slot insisted there was no suitable food, and
-- only a /reload (a fresh session cache) ever cured it. Unread
-- scans are not cached now; the next refresh reads again, and
-- GET_ITEM_INFO_RECEIVED (below) re-runs the food slices the
-- moment the details land.
local function TipReadOK(lines)
  if #lines < 2 then return false end
  for _, txt in ipairs(lines) do
    if txt:lower():find("retrieving", 1, true) then
      return false
    end
  end
  return true
end

local function TierFromLines(lines)
  local wellFed, restoresHealth, restoresMana = false, false, false
  local healthAmt, manaAmt = 0, 0
  for _, txt in ipairs(lines) do
    local low = txt:lower()
    if low:find("well fed", 1, true) then wellFed = true end
    if low:find("restores", 1, true) then
      local amt = tonumber(low:match("restores%s+([%d,]+)"))
      if amt then amt = tonumber((tostring(amt):gsub(",", ""))) or 0 end
      if low:find("health", 1, true) then
        restoresHealth = true
        if amt and amt > healthAmt then healthAmt = amt end
      end
      if low:find("mana", 1, true) then
        restoresMana = true
        if amt and amt > manaAmt then manaAmt = amt end
      end
    end
  end
  if wellFed then return 1, healthAmt, manaAmt end
  if restoresHealth then return 2, healthAmt, manaAmt end
  if restoresMana then return 3, healthAmt, manaAmt end
  return nil, healthAmt, manaAmt
end

-- (1.2.1) A read that found no tier is only a VERDICT
-- when the item's Use block was in front of us. Every
-- eatable food and drink carries a "Use:" line, so a
-- read whose lines hold none has not finished landing:
-- the header lines (the item's name, its Requires
-- Level line — two lines, no "Retrieving" placeholder)
-- can arrive while the green Use text is still on its
-- way. That half-landed read passed TipReadOK, found
-- no tier, and was latched as "not food" for the whole
-- session — Thaxtin's 13 cooked Bristle Whisker
-- Catfish, live, 2026-12-20, while the Well Fed slot
-- read "No suitable food in bags" — and both heals
-- (the item-info event, the deferred login retry) key
-- on the tier still being unclassified, so neither
-- could ever see it. A drink whose Use block promises
-- mana instead of health or Well Fed is a genuine nil
-- tier and still latches, exactly as before.
local function LinesCarryUse(lines)
  for _, txt in ipairs(lines) do
    if txt:lower():find("use:", 1, true) then
      return true
    end
  end
  return false
end

local function FoodTierFor(itemID, bag, slot)
  local cached = Engine.foodTier[itemID]
  if cached ~= nil then return cached or nil end
  local tier, read = nil, false
  if not scanTip then
    local okF, f = pcall(CreateFrame, "GameTooltip", SCANTIP_NAME,
      nil, "GameTooltipTemplate")
    if okF and f then scanTip = f end
  end
  if scanTip then
    local okO = pcall(scanTip.SetOwner, scanTip, UIParent,
      "ANCHOR_NONE")
    if okO then
      pcall(scanTip.ClearLines, scanTip)
      local okS = false
      if bag and slot and scanTip.SetBagItem then
        okS = pcall(scanTip.SetBagItem, scanTip, bag, slot)
      end
      if okS then
        local lines = ScanTipLines()
        if TipReadOK(lines) then
          local hA, mA
          tier, hA, mA = TierFromLines(lines)
          if tier then Engine.foodInfo[itemID] = { health = hA or 0, mana = mA or 0 } end
          -- (1.2.1) A tier found always counts as read;
          -- a nil tier counts only when the Use block
          -- was in the lines (LinesCarryUse above).
          if tier ~= nil or LinesCarryUse(lines) then
            read = true
          end
        end
      end
      if tier == nil and scanTip.SetHyperlink then
        pcall(scanTip.ClearLines, scanTip)
        local okH = pcall(scanTip.SetHyperlink, scanTip,
          "item:" .. itemID)
        if okH then
          local lines = ScanTipLines()
          if TipReadOK(lines) then
            -- (1.2.1) Judged on THIS read's lines, the
            -- same way as the bag read: a tier found
            -- lands, a nil tier counts only with the
            -- Use block present — and a complete bag
            -- read's verdict (read already true) stands
            -- whatever this read shows.
            local t2, hA2, mA2 = TierFromLines(lines)
            if t2 then Engine.foodInfo[itemID] = { health = hA2 or 0, mana = mA2 or 0 } end
            if t2 ~= nil then
              tier = t2
              read = true
            elseif LinesCarryUse(lines) then
              read = true
            end
          end
        end
      end
      pcall(scanTip.Hide, scanTip)
    end
  end
  -- (1.6.35) Only a scan that actually READ the item may be
  -- remembered; a cold read stays uncached so the next refresh
  -- tries again.
  -- (1.2.1) For a nil tier, "read" now also requires the
  -- Use block (LinesCarryUse above): a half-landed read
  -- is no more a verdict than a blank one.
  if read then Engine.foodTier[itemID] = tier or false end
  return tier
end

local function ScanFoods()
  local out, seen = {}, {}
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return out
  end
  for bag = 0, 4 do
    local slots = ContainerSlots(bag)
    for slot = 1, slots do
      local info = ContainerInfo(bag, slot)
      if info and info.itemID and IsFoodItem(info.itemID) then
        local e = seen[info.itemID]
        if e == nil then
          -- Classify once (cached): excluded items — drinks and
          -- anything unconfirmed — never enter the list.
          local tier = FoodTierFor(info.itemID, bag, slot)
          if tier then
            local minLevel, itemLevel = ItemLevels(info.itemID)
            local nm = info.itemName or SafeItemName(info.itemID)
              or ("Item " .. info.itemID)
            local fi = Engine.foodInfo[info.itemID] or {}
            e = {
              itemId = info.itemID, name = nm,
              icon = info.iconFileID, count = 0, tier = tier,
              minLevel = minLevel, itemLevel = itemLevel,
              restoreHealth = fi.health or 0,
              restoreMana = fi.mana or 0,
              conjured = nm:sub(1, 9) == "Conjured ",
            }
            out[#out + 1] = e
          else
            e = false
          end
          seen[info.itemID] = e
        end
        if e then e.count = e.count + (info.stackCount or 1) end
      end
    end
  end
  -- Auto's ranking (1.6.2): tier first — a true Well Fed food
  -- always beats plain food, whatever their levels — then the
  -- 1.6.0 order: highest required level, item level, the bigger
  -- stack, name (a stable, explainable order).
  table.sort(out, function(x, y)
    if x.tier ~= y.tier then return x.tier < y.tier end
    if x.minLevel ~= y.minLevel then return x.minLevel > y.minLevel end
    if x.itemLevel ~= y.itemLevel then return x.itemLevel > y.itemLevel end
    if x.count ~= y.count then return x.count > y.count end
    return x.name < y.name
  end)
  return out
end

local function RefreshFood()
  Engine.foodList = ScanFoods()
  Engine.plainFoodList, Engine.drinkList = {}, {}
  for _, f in ipairs(Engine.foodList) do
    if f.tier == 2 then
      Engine.plainFoodList[#Engine.plainFoodList + 1] = f
      if (f.restoreMana or 0) > 0 then
        Engine.drinkList[#Engine.drinkList + 1] = f
      end
    elseif f.tier == 3 then
      Engine.drinkList[#Engine.drinkList + 1] = f
    end
  end
end
function BRM.GetPlainFoodChoices()
  if not Engine.foodList then RefreshFood() end
  return Engine.plainFoodList or {}
end
function BRM.GetDrinkChoices()
  if not Engine.foodList then RefreshFood() end
  return Engine.drinkList or {}
end
-- (1.5.0) Weakest-sufficient pick: conjured group first, then
-- carried; inside a group the weakest item that covers the
-- missing amount, else the strongest. Unknown restore (0)
-- ranks by required level as its strength proxy.
local function PickEatDrink(rem, missing)
  if rem.pinFood and C_Item and C_Item.GetItemCount then
    local ok, n = pcall(C_Item.GetItemCount, rem.pinFood, false)
    if ok and type(n) == "number" and not IsSecret(n) and n > 0 then
      return { itemId = rem.pinFood, count = n, pinned = true,
        name = SafeItemName(rem.pinFood) or ("Item " .. rem.pinFood),
        icon = BRM.ItemIconByID(rem.pinFood) }
    end
  end
  local list = rem.eat == "drink" and BRM.GetDrinkChoices()
    or BRM.GetPlainFoodChoices()
  local function strength(f)
    local r = rem.eat == "drink" and f.restoreMana or f.restoreHealth
    if r and r > 0 then return r end
    return (f.minLevel or 0) * 100
  end
  for _, conj in ipairs({ true, false }) do
    local weakestOK, strongest = nil, nil
    for _, f in ipairs(list) do
      if (f.conjured and true or false) == conj then
        local st = strength(f)
        if not strongest or st > strength(strongest) then strongest = f end
        if st >= missing
           and (not weakestOK or st < strength(weakestOK)) then
          weakestOK = f
        end
      end
    end
    local pick = weakestOK or strongest
    if pick then
      return { itemId = pick.itemId, name = pick.name,
        icon = pick.icon, count = pick.count }
    end
  end
  return nil
end
BRM.PickEatDrink = PickEatDrink
BRM.RefreshFood = RefreshFood

-- (1.2.1) True when the food list is empty AND at least one
-- bag slot holds a food candidate whose tooltip classification
-- has never landed (Engine.foodTier[id] still nil — a cold
-- read). That is the first-open shape: at PLAYER_LOGIN the
-- client often has not loaded the item tooltip text yet, so
-- the login scan reads every food blank, builds an empty
-- list, and the Well Fed slot shows "Missing" with nothing
-- to eat (Thaxtin, live, 2026-12-20 — to a John it reads as
-- a broken feature, and it is the first thing the addon
-- shows him). The GET_ITEM_INFO_RECEIVED heal only covers
-- items whose details land after the scan with the tier
-- still uncached, and the food slice never re-reads on the
-- ticker, so nothing repaired it until a bag change or
-- combat end. The deferred re-scan at PLAYER_LOGIN (riding
-- the ticker, below) is armed only in this exact shape.
local function UnclassifiedFoodCandidate()
  if Engine.foodList and #Engine.foodList > 0 then return false end
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return false
  end
  for bag = 0, 4 do
    local slots = ContainerSlots(bag)
    for slot = 1, slots do
      local info = ContainerInfo(bag, slot)
      if info and info.itemID
         and Engine.foodTier[info.itemID] == nil
         and IsFoodItem(info.itemID) then
        return true
      end
    end
  end
  return false
end

function BRM.GetFoodChoices()
  if not Engine.foodList then RefreshFood() end
  local out = {}
  for _, f in ipairs(Engine.foodList or {}) do
    if f.tier ~= 3 then out[#out + 1] = f end
  end
  return out
end

-- The food a Well Fed click should eat right now: the pinned food
-- when it is in the bags; otherwise Auto (the head of the sorted
-- list). A pin that is NOT in the bags falls back to Auto and
-- says so (pinMissing) so the tooltip can be honest about it.
local function ResolveFood(rem)
  local list = BRM.GetFoodChoices()
  if rem.pinFood then
    for _, f in ipairs(list) do
      if f.itemId == rem.pinFood then
        return { itemId = f.itemId, name = f.name, icon = f.icon,
                 count = f.count, pinned = true }
      end
    end
    -- (1.6.2) A manually pinned item wins absolutely if present
    -- — even one the tier scan excludes from Auto/the menu (a
    -- drink pinned by hand under 1.6.0, say). The tiered list
    -- only contains classifiable food, so check the bags
    -- directly before declaring the pin missing.
    if C_Item and C_Item.GetItemCount then
      local ok, n = pcall(C_Item.GetItemCount, rem.pinFood, false)
      if ok and type(n) == "number" and not IsSecret(n) and n > 0 then
        return { itemId = rem.pinFood, count = n, pinned = true,
                 name = SafeItemName(rem.pinFood)
                        or ("Item " .. rem.pinFood),
                 icon = BRM.ItemIconByID(rem.pinFood) }
      end
    end
    local auto = nil
    for _, f in ipairs(list) do if f.tier ~= 3 then auto = f break end end
    if auto then
      return { itemId = auto.itemId, name = auto.name,
               icon = auto.icon, count = auto.count,
               pinMissing = true }
    end
    return nil
  end
  for _, f in ipairs(list) do
    if f.tier ~= 3 then
      return { itemId = f.itemId, name = f.name, icon = f.icon,
               count = f.count }
    end
  end
  return nil
end
BRM.ResolveFood = ResolveFood

-- --------------------------- pet food suggestion (1.6.11) ----
-- The Feed Pet reminder's second click is the player's own
-- (the secure-click model cannot pick the food for them), so
-- the reminder NAMES the right food instead. The pet's diet
-- comes from GetPetFoodTypes ("Meat", "Fish", ...); the bags
-- are scanned for Food & Drink-class items (the same IsFoodItem
-- candidate filter as Well Fed) whose own tooltip carries a
-- diet line naming one of those diets, read through the same
-- hidden scanning tooltip as the food tiers, with the same
-- per-session per-item caching (a food's diet never changes).
-- The winner is the LOWEST-level suitable food — feed the
-- cheap stuff first, the convention the Forever pet addons
-- use — with the bigger stack breaking a level tie. The whole
-- slice refreshes on the bag-slice rhythm (RefreshPetFood is
-- called wherever RefreshFood is, plus on UNIT_PET: a new pet
-- may eat differently) and never on the ticker.
-- Three honest outcomes, kept distinct on the Engine:
--   suggestion found  -> petFoodSuggestion = { ... }
--   diet read + scan succeeded, nothing matches
--                     -> petFoodKnown = true, suggestion nil
--                        (the tooltip may say "No food your
--                        pet eats in bags" — that IS the news)
--   diet read or scan failed (API absent/restricted)
--                     -> petFoodKnown = false: say NOTHING
--                        rather than guess (fail closed).

-- A tooltip line names a diet when it IS the diet name
-- (trimmed, any case) or carries it as the tail of a labelled
-- line ("Pet Food: Meat"). dietSet maps lower-case name ->
-- the client's own capitalisation.
local function DietFromLines(lines, dietSet)
  for _, txt in ipairs(lines) do
    local norm = txt:gsub("^%s+", ""):gsub("%s+$", ""):lower()
    if dietSet[norm] then return dietSet[norm] end
    local tail = norm:match(":%s*([%a ]+)$")
    if tail then
      tail = tail:gsub("%s+$", "")
      if dietSet[tail] then return dietSet[tail] end
    end
  end
  return nil
end

local function PetFoodDietFor(itemID, bag, slot, dietSet)
  local cached = Engine.petFoodDiet[itemID]
  if cached ~= nil then return cached or nil end
  local diet, read = nil, false
  if not scanTip then
    local okF, f = pcall(CreateFrame, "GameTooltip", SCANTIP_NAME,
      nil, "GameTooltipTemplate")
    if okF and f then scanTip = f end
  end
  if scanTip then
    local okO = pcall(scanTip.SetOwner, scanTip, UIParent,
      "ANCHOR_NONE")
    if okO then
      pcall(scanTip.ClearLines, scanTip)
      local okS = false
      if bag and slot and scanTip.SetBagItem then
        okS = pcall(scanTip.SetBagItem, scanTip, bag, slot)
      end
      if okS then
        local lines = ScanTipLines()
        if TipReadOK(lines) then
          read = true
          diet = DietFromLines(lines, dietSet)
        end
      end
      if diet == nil and scanTip.SetHyperlink then
        pcall(scanTip.ClearLines, scanTip)
        local okH = pcall(scanTip.SetHyperlink, scanTip,
          "item:" .. itemID)
        if okH then
          local lines = ScanTipLines()
          if TipReadOK(lines) then
            read = true
            diet = DietFromLines(lines, dietSet)
          end
        end
      end
      pcall(scanTip.Hide, scanTip)
    end
  end
  -- (1.6.35) Same discipline as the food tiers: only a scan
  -- that actually READ the item may be remembered.
  if read then Engine.petFoodDiet[itemID] = diet or false end
  return diet
end

local function ScanPetFood(dietSet)
  local out, seen = {}, {}
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return nil
  end
  for bag = 0, 4 do
    local slots = ContainerSlots(bag)
    for slot = 1, slots do
      local info = ContainerInfo(bag, slot)
      if info and info.itemID and IsFoodItem(info.itemID) then
        local e = seen[info.itemID]
        if e == nil then
          local diet = PetFoodDietFor(info.itemID, bag, slot, dietSet)
          if diet then
            local minLevel = ItemLevels(info.itemID)
            e = {
              itemId = info.itemID, diet = diet,
              name = info.itemName or SafeItemName(info.itemID)
                or ("Item " .. info.itemID),
              icon = info.iconFileID, count = 0,
              minLevel = minLevel,
            }
            out[#out + 1] = e
          else
            e = false
          end
          seen[info.itemID] = e
        end
        if e then e.count = e.count + (info.stackCount or 1) end
      end
    end
  end
  -- Cheapest first: lowest required level, then the bigger
  -- stack, then name (a stable, explainable order — the mirror
  -- image of Well Fed Auto's best-first ranking, on purpose:
  -- the pet does not care about the good cuts).
  table.sort(out, function(x, y)
    if x.minLevel ~= y.minLevel then return x.minLevel < y.minLevel end
    if x.count ~= y.count then return x.count > y.count end
    return x.name < y.name
  end)
  return out[1]
end

local function RefreshPetFood()
  Engine.petFoodSuggestion = nil
  Engine.petFoodKnown = false
  if not GetPetFoodTypes then return end
  -- Hunters only: the suggestion exists for the Feed Pet
  -- reminder, which is Hunter-gated itself; a Warlock's demon
  -- has no diet to read.
  local _, class = UnitClass("player")
  if class ~= "HUNTER" then return end
  if not UnitExists("pet") or UnitIsDead("pet") then return end
  if IsSecret(class) then return end -- compared just below
  local res = { pcall(GetPetFoodTypes, "pet") }
  if not res[1] then return end -- restricted/unreadable: silent
  local diets, dietSet = {}, {}
  for i = 2, #res do
    if type(res[i]) == "string" and not IsSecret(res[i]) then
      diets[#diets + 1] = res[i]
      dietSet[res[i]:lower()] = res[i]
    end
  end
  if #diets == 0 then return end
  -- The per-item diet cache is only valid against the diet set
  -- it was built with: a different pet (different diets) starts
  -- it over. The signature is the sorted diet list.
  local sorted = {}
  for _, d in ipairs(diets) do sorted[#sorted + 1] = d end
  table.sort(sorted)
  local sig = table.concat(sorted, "|")
  if Engine.petFoodDietSig ~= sig then
    Engine.petFoodDiet = {}
    Engine.petFoodDietSig = sig
  end
  local ok, sugg = pcall(ScanPetFood, dietSet)
  if not ok then return end -- scan failed: fail closed, say nothing
  Engine.petFoodKnown = true
  Engine.petFoodSuggestion = sugg
end

-- Emergency state: pure resource math against the cached best
-- item. The resource (health, or mana for resource = "mana"
-- presets — 1.6.1) is read live (two cheap unit reads on events
-- that already rebuild); the ITEM choice comes from the bag
-- cache, so the 1s ticker still makes no bag calls. The state
-- string is "missing" on purpose: PaintSlot gives it the urgent
-- treatment (red edge frame + red shade pulse under the pulse
-- setting).
local function EmergencyState(rem)
  local isMana = rem.resource == "mana"
  local cur, max
  if isMana then
    if not (UnitPower and UnitPowerMax) then return nil end
    cur, max = UnitPower("player", MANA_POWER_TYPE),
               UnitPowerMax("player", MANA_POWER_TYPE)
  else
    if not (UnitHealth and UnitHealthMax) then return nil end
    cur, max = UnitHealth("player"), UnitHealthMax("player")
  end
  if type(cur) ~= "number" or type(max) ~= "number" then
    return nil -- unreadable resource: never false-alarm
  end
  -- The resource can be a secret value in restricted contexts:
  -- where the client will not let us read it, the alert simply
  -- never fires (never false-alarm). A dead/ghost player (health
  -- at zero) gets no health alert either — no drink helps them.
  -- Mana at zero is different: that IS the emergency, so only
  -- the health path treats cur <= 0 as silent. (The wowlua_ls
  -- secret warnings on the comparison lines below are an
  -- analyser limitation: it cannot see through this guard.)
  local sealed = canaccessvalue
     and (not canaccessvalue(cur) or not canaccessvalue(max))
  if sealed then
    -- (1.5.0 desk4) Desk3's percent door was a DISPLAY route,
    -- not a decision route: UnitHealthPercent/UnitPowerPercent
    -- return SECRET whenever the resource is sealed — player
    -- included, in AND out of combat (IMAGE Core.lua
    -- PercentRaw desk finding; RotationMaster restricted-
    -- clients evidence 2026-10-23; Thaxtin live 2026-12-31
    -- desk3 still dark at ~15% health). Lua can never branch
    -- on it. The peer-proven door is a step CURVE: the game
    -- evaluates percent against the threshold and hands back
    -- a secret 0/1 that SetAlpha accepts (Arsenal Forever
    -- low-health marker; Holy Moly low-health border; Prism
    -- bandage button; RotationMaster Platform/gates.lua
    -- curveFor/GetGateAlphas). So a sealed emergency alert
    -- always EXISTS while its item is carried, carrying a
    -- gate; PaintSlot pipes the curve alpha onto the slot
    -- and the GAME decides whether it shows. Gated slots
    -- take no mouse (RefreshDisplay) — an alpha-0 secure
    -- button would otherwise be an invisible click trap —
    -- and make no sound and no Titan count (Rebuild): Lua
    -- does not know they are showing.
    if rem.eat then
      if InCombatLockdown and InCombatLockdown() then
        return nil
      end
      for _, a in ipairs(Engine.playerAuras or {}) do
        if a.name == "Eating" or a.name == "Drinking"
           or a.name == "Food" or a.name == "Drink" then
          return nil
        end
      end
      local pick = PickEatDrink(rem, 0)
      if not pick then
        RefreshFood()
        pick = PickEatDrink(rem, 0)
      end
      if not pick then
        return nil
      end
      pick = { itemId = pick.itemId, name = pick.name,
        icon = pick.icon, count = pick.count,
        gate = { mana = isMana,
          threshold = rem.threshold or 30 } }
      return "missing", pick
    end
    local best = Engine.emergencyCache[rem.key]
    if not best then return nil end
    return "missing", { itemId = best.itemId, name = best.name,
      icon = best.icon, count = best.count,
      gate = { mana = isMana, threshold = rem.threshold or 30 } }
  end
  if max <= 0 then return nil end
  if not isMana and cur <= 0 then return nil end
  local pct = cur / max * 100
  if pct > (rem.threshold or 30) then return nil end
  if rem.eat then
    -- (1.5.0) Food/Drink: out of combat only, hidden while
    -- already eating/drinking.
    if InCombatLockdown and InCombatLockdown() then return nil end
    for _, a in ipairs(Engine.playerAuras or {}) do
      if a.name == "Eating" or a.name == "Drinking"
         or a.name == "Food" or a.name == "Drink" then
        return nil
      end
    end
    local pick = PickEatDrink(rem, max - cur)
    if not pick then
      -- Cold/stale food slice heal: one fresh scan, re-pick.
      RefreshFood()
      pick = PickEatDrink(rem, max - cur)
    end
    if not pick then
      return nil
    end
    return "missing", pick
  end
  local best = Engine.emergencyCache[rem.key]
  if not best then return nil end
  return "missing", best
end

-- Feed Pet state (1.6.11): happiness is a state, not a timer.
-- GetPetHappiness returns the three official states Forever
-- exposes to addons — 1 Unhappy, 2 Content, 3 Happy — plus the
-- pet's damage modifier (75 / 100 / 125). The reminder is
-- SILENT unless a pet is actually out and alive (the hun_pet
-- missing check owns the no-pet case — never double-nag), and
-- satisfied at Happy. The alert state string is "missing" on
-- purpose, exactly like the emergency kind: PaintSlot gives
-- it the urgent treatment (red edge frame, "!", the pulse
-- under the pulse setting); the MOOD rides the alert so the
-- slot tooltip and the Reminders row can speak in moods
-- instead. Every read is pcall-guarded and fails CLOSED
-- (silent): Forever restricts pet values in some contexts,
-- and an unreadable happiness must never become a false nag.
local PET_MOODS = {
  [1] = { name = "Unhappy", pct = 75 },
  [2] = { name = "Content", pct = 100 },
  [3] = { name = "Happy", pct = 125 },
}

local function PetFeedStateInner()
  if not GetPetHappiness then return nil end
  if not UnitExists("pet") or UnitIsDead("pet") then return nil end
  local level, dmg = GetPetHappiness()
  if type(level) ~= "number" or IsSecret(level) then return nil end
  local mood = PET_MOODS[level]
  if not mood then return nil end -- an unlisted state: fail closed
  if level >= 3 then return nil end -- Happy: satisfied
  if type(dmg) ~= "number" or IsSecret(dmg) then dmg = mood.pct end
  return "missing", mood.name, dmg
end

local function PetFeedState(rem)
  local ok, state, mood, pct = pcall(PetFeedStateInner)
  if not ok then return nil end
  return state, mood, pct
end

-- (1.2.1) The holder's full name. On Forever, UnitName
-- returns the surname as its SECOND value; a single-value
-- read silently drops it, so a holder named "Jane Doe"
-- painted as just "Jane" (family catch at IMAGE's desk,
-- 2026-12-19). Both returns get the same guard discipline
-- as every other API value here: each must be a plain,
-- non-secret string before it is used, and on any doubt
-- this returns nil and the caller falls back to the unit
-- token, exactly as the single-value read did.
local function FullUnitName(unit)
  local first, surname = UnitName(unit)
  if type(first) ~= "string" or IsSecret(first) then
    return nil
  end
  if type(surname) == "string" and surname ~= ""
     and not IsSecret(surname) then
    return first .. " " .. surname
  end
  return first
end

local function PartyBuffStateScan(rem)
  local names = rem.names or (rem.name and { rem.name })
  -- (1.6.47) Solo is a party of one: the walk always starts
  -- with the player, and the group loops below simply add
  -- nobody when there is no group — so a lone player's own
  -- buff is covered / expiring / missing exactly as a
  -- member's would be. Before 1.6.47 an early return here
  -- made the scan silent solo, so the Soulstone (the only
  -- partybuff preset) could never fire for a lone player:
  -- Jason, solo in Desolace with no stone and no buff, got
  -- no reminder and an "ok" row. Grouped behaviour is
  -- unchanged — the raid/party branches are as they were.
  local units = { "player" }
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
  elseif IsInGroup() then
    for i = 1, GetNumGroupMembers() - 1 do units[#units + 1] = "party" .. i end
  end
  local anyReadable, anyInvisible = false, false
  for _, unit in ipairs(units) do
    if UnitExists(unit) then
      if not UnitIsVisible(unit) then
        anyInvisible = true
      else
        local auras = ScanUnit(unit)
        if auras then
          anyReadable = true
          for _, a in ipairs(auras) do
            if a.name and a.icon then Engine.auraIcons[a.name] = a.icon end
          end
          -- (1.6.2, Item C; refined 1.6.3, Fault 2) Same
          -- matching rule as the self-buff path, via the shared
          -- helper: ID-declaring party reminders (and
          -- party-scoped customs with a spellId) are satisfied
          -- by an in-set aura or a timed name match (whose ID
          -- this path learns, keyed the same way); ID-less
          -- ones match by name; a zero-duration foreign-ID
          -- name match never satisfies.
          local aura = FindAuraForRem(rem, auras)
          if aura then
            local holder = FullUnitName(unit)
            if holder == nil then
              holder = unit -- stored, then concatenated in tooltips
            end
            local remaining = nil
            if aura.duration and aura.duration > 0
               and aura.expirationTime > GetTime() then
              -- (1.5.0, Fix J) Only a usable (future) expiry is
              -- cached and trusted. A present aura whose clock
              -- reads zero/past is COVERED — presence wins, same
              -- guard as the self-buff path.
              remaining = aura.expirationTime - GetTime()
              Engine.partyCache[rem.key] = {
                expiry = aura.expirationTime, holder = holder, unit = unit,
              }
            else
              -- Present but no usable clock: remember WHO holds
              -- it (the bar's label names the holder) without
              -- inventing an expiry for it.
              Engine.partyCache[rem.key] = {
                holder = holder, unit = unit,
              }
            end
            if remaining and remaining <= (rem.warn or 60) then
              return "expiring", remaining, holder, aura, unit
            end
            return nil, remaining, holder, aura, unit
          end
        end
      end
    end
  end
  -- Nobody readable has it. If someone was out of sight, fall back to
  -- the last-seen holder/expiry instead of crying "missing".
  local cache = Engine.partyCache[rem.key]
  if anyInvisible and cache and cache.expiry and cache.expiry > GetTime() then
    local remaining = cache.expiry - GetTime()
    if remaining <= (rem.warn or 60) then
      return "expiring", remaining, cache.holder, nil, cache.unit
    end
    return nil, remaining, cache.holder, nil, cache.unit
  end
  -- A fully unreadable scan (every read came back secret/hidden) is
  -- "unknown", never "missing" — in combat OR out of it. The game
  -- hides aura data out of combat too: in battlegrounds, and briefly
  -- just after a boss encounter ends (peer evidence: Dyre's D1,
  -- BRF B1 — vetting finding X1, fixed 1.3.2). This mirrors the
  -- self-buff path, where an unreadable scan is always "unknown".
  if not anyReadable then return "unknown" end
  if anyInvisible then
    -- A holder we can't see might have it; never false-alarm.
    return "unknown", nil, nil, nil, nil
  end
  return "missing", nil, nil, nil, nil
end

-- Party scans are the most expensive read in the addon (every group
-- unit), so the scan runs only on party-relevant triggers: a tracked
-- unit's UNIT_AURA, roster change, combat end, login, full Evaluate.
-- Between scans, PartyBuffState derives the answer from the cached
-- result + its expiry — the stale-snapshot/last-seen-expiry shape BRF
-- uses for combat, extended to all between-event time. (R2, 1.3.0.)
local function PartyBuffStateFresh(rem)
  local state, remaining, holder, aura, unit = PartyBuffStateScan(rem)
  local expiry = nil
  if aura and aura.duration and aura.duration > 0
     and aura.expirationTime > GetTime() then
    -- (1.5.0, Fix J) Never carry a bogus (zero/past) expiry into
    -- the cached party result: PartyBuffState's between-scan
    -- math would read it as "already run out" and report the
    -- covered buff missing.
    expiry = aura.expirationTime
  else
    local pc = Engine.partyCache[rem.key]
    if pc and pc.expiry then expiry = pc.expiry end
  end
  Engine.partyResult[rem.key] = {
    state = state, remaining = remaining, holder = holder, unit = unit,
    aura = aura, expiry = expiry, auraSeen = aura ~= nil,
  }
  return state, remaining, holder, aura, unit
end

local function PartyBuffState(rem)
  local c = Engine.partyResult[rem.key]
  if not c then return PartyBuffStateFresh(rem) end
  if c.state == "missing" or c.state == "unknown" then
    return c.state, nil, c.holder, nil, c.unit
  end
  if c.expiry then
    local remaining = c.expiry - GetTime()
    if remaining <= 0 then
      -- The cached buff has run out. If we actually saw it on a unit,
      -- it is gone; if the answer came from the out-of-sight fallback,
      -- absence still proves nothing — what a fresh scan would say.
      if c.auraSeen then return "missing", nil, c.holder, nil, c.unit end
      return "unknown", nil, c.holder, nil, c.unit
    end
    if remaining <= (rem.warn or 60) then
      return "expiring", remaining, c.holder, c.aura, c.unit
    end
    return nil, remaining, c.holder, c.aura, c.unit
  end
  return c.state, c.remaining, c.holder, c.aura, c.unit
end

local function RefreshParty()
  for _, rem in ipairs(GetEffectiveReminders()) do
    if rem.enabled and (rem.kind == "partybuff"
       or (rem.kind == "buff" and rem.scope == "party")) then
      PartyBuffStateFresh(rem)
    end
  end
end

local function RefreshPlayerAuras()
  local fresh = ScanUnit("player")
  if fresh then
    for _, a in ipairs(fresh) do
      if a.name and a.icon then Engine.auraIcons[a.name] = a.icon end
    end
    Engine.playerAuras = fresh
    Engine.scanStale = false
  else
    Engine.scanStale = Engine.playerAuras ~= nil
  end
end

-- Rebuild the alert list from cached state (player aura snapshot,
-- weapon/item/party caches). Expiry warnings are time math against
-- cached timestamps. Since 1.6.3 (Fault 1) the ticker re-reads the
-- player's auras before each out-of-combat rebuild (see the ticker
-- itself), so this snapshot is never more than a second old out of
-- combat; in combat the ticker skips the rescan and this stays the
-- pure cache derivation the R2 rework (1.3.0) designed.
local function Rebuild()
  local now = GetTime()
  local inTest = now < Engine.testUntil
  local alerts, activeNow = {}, {}
  for _, rem in ipairs(GetEffectiveReminders()) do
    if rem.enabled then
      -- Spell-gated presets stay silent until the spell is learnable.
      local gated = false
      if rem.level then
        -- (1.6.47) An unreadable level fails closed (gated,
        -- silent) — the old bare compare threw on a secret.
        local okL, lvl = pcall(UnitLevel, "player")
        if not (okL and type(lvl) == "number" and not IsSecret(lvl))
           or lvl < rem.level then
          gated = true
        end
      end
      if rem.requiresSpell then
        -- (1.3.0) requiresSpell may name alternatives
        -- (a list): knowing ANY one opens the gate. The
        -- Infernal Stone gate lists both "Inferno" and
        -- "Summon Infernal" — Forever sources name the
        -- spell Inferno, Thaxtin holds it is Summon
        -- Infernal; either spelling in the spellbook
        -- works, and level 50 settles it for free.
        local names = type(rem.requiresSpell) == "table"
          and rem.requiresSpell or { rem.requiresSpell }
        local known = false
        for _, nm in ipairs(names) do
          if BRM.SpellKnownByName(nm) then known = true break end
        end
        if not known then gated = true end
      end
      if rem.castList and not FirstKnownSpell(rem) then gated = true end
      if not gated then
        local state, remaining, extra, aura, holderUnit, emergencyInfo,
          petMood, petMoodPct, petDead
        if rem.kind == "buff" and rem.scope ~= "party" then
          state, remaining, aura = BuffState(rem, Engine.playerAuras)
        elseif rem.kind == "emergency" then
          state, emergencyInfo = EmergencyState(rem)
        elseif rem.kind == "weapon" then
          state, remaining = WeaponState(rem)
        elseif rem.kind == "item" then
          state, remaining = ItemState(rem)
        elseif rem.kind == "pet" then
          -- Enslave Demon needs no special case (Jason, 2026-11-23): an
          -- enslaved demon occupies the pet slot, so this check counts
          -- it as your pet and stays quiet while it holds — and the
          -- moment the enslave breaks, the pet unit is gone and the
          -- normal missing-pet alert fires again immediately. One
          -- alert, no separate "demon broke" message.
          if UnitExists("pet") and not UnitIsDead("pet") then
            state = nil
          else
            state = "missing"
            -- (1.6.44) Dead-but-present is a different fix
            -- from not-out-at-all: the Hunter pet click arms
            -- Revive Pet for the corpse, Call Pet otherwise
            -- (ConfigureCast's pet branch reads this field).
            petDead = UnitExists("pet")
              and UnitIsDead("pet") or nil
          end
        elseif rem.kind == "petfeed" then
          -- (1.6.11) Read live in Rebuild like pet presence
          -- itself: happiness moves on its own clock (decay,
          -- combat), and the 1s ticker's rebuild picks the
          -- change up within a second — no new event needed.
          state, petMood, petMoodPct = PetFeedState(rem)
        elseif rem.kind == "partybuff"
          or (rem.kind == "buff" and rem.scope == "party") then
          state, remaining, extra, aura, holderUnit = PartyBuffState(rem)
        end
        if state == "unknown" then state = nil end
        -- (1.3.0) Cooldown quieting: a missing spell
        -- reminder whose cast spell is on cooldown sits
        -- quiet until the spell is ready; the 1s ticker
        -- rebuild brings it back on its own. Only the
        -- "missing" nag quiets — expiring/low warnings
        -- still speak, and item/emergency/pet kinds keep
        -- their own cooldown handling.
        if state == "missing" and not inTest
           and (rem.castList or rem.spells or rem.isCustom)
           and SpellCooldownActive(rem) then
          state = nil
        end
        if inTest and not state then state = "expiring"; remaining = 300 end
        if state then
          local icon = rem.icon
          if not icon and aura then icon = aura.icon end
          if not icon then icon = BRM.SpellIconFor(rem) end
          if not icon and rem.itemId then
            icon = BRM.ItemIconByID(rem.itemId)
          end
          if not icon and rem.items and rem.items[1] then
            icon = BRM.ItemIconByID(rem.items[1])
          end
          local alert = {
            rem = rem, state = state, remaining = remaining,
            holder = extra, holderUnit = holderUnit,
            stacks = (state == "lowstacks" and aura) and aura.stacks or nil,
            minStacks = rem.minStacks,
            icon = icon or 136243, -- generic spell icon (NEVER the
            -- question-mark fileID: that is what the Firestone
            -- alert rendered in Jason's 1.4.2 test)
          }
          if emergencyInfo then
            -- (1.6.0) The slot shows the best item IN the bags
            -- (its own icon and count); the click is armed with
            -- Engine.armedItem, which only moves out of combat —
            -- mid-combat the displayed best can run ahead of the
            -- armed item, and the tooltip says which is which.
            alert.itemId = emergencyInfo.itemId
            alert.itemName = emergencyInfo.name
            alert.count = emergencyInfo.count
            -- (1.5.0 desk4) Sealed-resource gate: PaintSlot
            -- lets the game show/hide this slot by curve alpha.
            alert.gate = emergencyInfo.gate
            alert.icon = emergencyInfo.icon or alert.icon
            if not InCombatLockdown() then
              Engine.armedItem[rem.key] = emergencyInfo.itemId
            end
            alert.armedItemId = Engine.armedItem[rem.key]
            -- (1.6.1) Shared potion cooldown: healing and mana
            -- potions share ONE cooldown in this game, and the
            -- client reports it against any potion item — so
            -- each potion slot reads its own armed item and both
            -- show the same lock. Visuals only (PaintSlot drives
            -- a Cooldown frame child); the alert still SHOWS
            -- while locked — the option exists, it just isn't
            -- ready yet. The Healthstone is NOT part of this
            -- (its cooldown is separate) and never gets these
            -- fields.
            -- (1.6.32 repair) The by-ID call this read in
            -- 1.6.1 — C_Item.GetItemCooldown — does not
            -- exist in this client (Jason's probe,
            -- 2026-11-28), so the swipe had been silently
            -- dead since it shipped. The read now goes
            -- through ItemCooldownInfo, which reads the
            -- armed potion's bag slot, as the client does.
            if (rem.key == "emg_potion"
                or rem.key == "emg_manapotion")
               and alert.armedItemId then
              local found, start, dur =
                ItemCooldownInfo(alert.armedItemId)
              if found and start and dur and dur > 0
                 and start + dur > GetTime() then
                alert.cdStart, alert.cdDur = start, dur
              end
            end
          end
          if petMood then
            -- (1.6.11) Feed Pet: the mood (and the suggestion
            -- resolved with the bag slice) rides the alert so
            -- the slot tooltip and the Reminders row can name
            -- them. noPetFood is set only when the diet read
            -- AND the scan both succeeded and found nothing —
            -- a failed read sets neither field and the tooltip
            -- stays silent about food (fail closed).
            alert.mood = petMood
            alert.moodPct = petMoodPct
            if Engine.petFoodSuggestion then
              alert.suggest = Engine.petFoodSuggestion
            elseif Engine.petFoodKnown then
              alert.noPetFood = true
            end
          end
          if rem.key == "wellfed" then
            -- (1.6.0) The Well Fed slot is clickable: it eats.
            -- Same arming rule as the emergency slots.
            local food = ResolveFood(rem)
            if food then
              alert.foodItemId = food.itemId
              alert.foodName = food.name
              alert.foodCount = food.count
              -- (1.5.0) The slot wears the armed food's own
              -- icon, same armed-item shape as the Food/Drink
              -- emergency slots (alert.icon override above);
              -- the generic cheese (iconSpell 19708) only
              -- shows when no food is carried (Thaxtin,
              -- 2026-12-31).
              alert.icon = food.icon
                or BRM.ItemIconByID(food.itemId) or alert.icon
              alert.foodPinMissing = food.pinMissing or nil
              if not InCombatLockdown() then
                Engine.armedItem.wellfed = food.itemId
              end
              alert.foodArmedId = Engine.armedItem.wellfed
            elseif not InCombatLockdown() then
              -- (1.6.2) No suitable food in the bags (Auto found
              -- no tier-1/tier-2 item): the slot must NOT stay
              -- armed with a stale consumable. Disarm and say so
              -- in the tooltip (alert.foodNone).
              Engine.armedItem.wellfed = nil
              alert.foodArmedId = nil
              alert.foodNone = true
            else
              alert.foodArmedId = Engine.armedItem.wellfed
              if not alert.foodArmedId then alert.foodNone = true end
            end
          end
          if rem.useItem then
            -- (1.6.2) A buff whose granting item is usable from
            -- the bar (Sleeping Bag, campfire kits): arm exactly
            -- like the emergency slots — the displayed choice
            -- follows the bags, the armed click target only
            -- moves out of combat.
            local carried = Engine.useItemCache[rem.key]
            if carried then
              alert.useItemId = carried.itemId
              alert.useItemName = carried.name
              alert.useItemCount = carried.count
              if not InCombatLockdown() then
                Engine.armedItem[rem.key] = carried.itemId
              end
            elseif not InCombatLockdown() then
              Engine.armedItem[rem.key] = nil
            end
            alert.useArmedId = Engine.armedItem[rem.key]
          end
          if petDead then alert.petDead = true end
          if rem.stones then
            -- (1.6.44) The weapon-stone apply flow: the
            -- carried stone the click will use rides the
            -- alert, armed out of combat only — the same
            -- rule as the emergency / use-item slots above,
            -- so a mid-combat bag change never re-points a
            -- protected click.
            if Engine.stoneCache then
              if not InCombatLockdown() then
                Engine.armedStone = Engine.stoneCache.pick
              end
            elseif not InCombatLockdown() then
              Engine.armedStone = nil
            end
            alert.stoneArmed = Engine.armedStone
          end
          if rem.key == "war_soulstone" and state == "missing"
             and Engine.soulstoneCache then
            -- (1.6.47) The buff is missing and a stone is
            -- CARRIED. The state stays "missing": the buff
            -- is the satisfaction, and a carried stone is
            -- not coverage — exactly as a carried Spellstone
            -- is not a weapon enchant (the model Thaxtin
            -- settled 2026-12-19, replacing this morning's
            -- green "ready" half-state, which dressed the
            -- means up as the end). The stone's name rides
            -- the alert so ConfigureCast arms the USE when
            -- solo (and the tooltip can say where the stone
            -- is in a group, where choosing the holder stays
            -- manual, the 2026-12-06 terms) instead of the
            -- conjure the game would refuse.
            alert.soulstoneName = Engine.soulstoneCache.name
          end
          alerts[#alerts + 1] = alert
          activeNow[rem.key] = true
          -- Sound once, when an alert first appears (buff
          -- dropped/low). Anti-flap (Thaxtin live,
          -- 2026-12-27: the sound fired on EVERY wand hit):
          -- wasActive is replaced wholesale each rebuild, so
          -- ONE rebuild where the state reads nil erases the
          -- memory and the next appearance counts as "first"
          -- again. In combat several classes can read nil for
          -- a single rebuild between hits — an emergency
          -- threshold hovered over by regen/drain (live read,
          -- no hysteresis), a missing-buff alert quieted by
          -- the GCD/cooldown check, a stale aura snapshot
          -- answering "unknown", a weapon-enchant read coming
          -- back unreadable — and each wand shot drives a
          -- rebuild (UNIT_SPELLCAST_SUCCEEDED), so the flap
          -- sounded per hit. The sound now also requires the
          -- alert to have been ABSENT for a real stretch:
          -- lastActiveAt stamps every rebuild it shows, and
          -- a reappearance within 5 seconds of last showing
          -- is a flap, not news. A genuine new alert (absent
          -- 5s+, or never shown) still sounds; the display
          -- itself is unchanged either way.
          if not inTest and not alert.gate then
            -- Gated alerts never sound: Lua cannot know the
            -- game is showing them (desk4).
            local lastShown = Engine.lastActiveAt[rem.key]
            if not Engine.wasActive[rem.key] and GlobalDB().sound
               and (not lastShown or now - lastShown >= 5) then
              pcall(PlaySound, GlobalDB().soundId or BRM.DEFAULT_SOUND_ID, "Master")
            end
            Engine.lastActiveAt[rem.key] = now
          end
        end
      end
    end
  end
  if not inTest then Engine.wasActive = activeNow end
  -- Gated alerts sort last: RefreshDisplay grows them
  -- perpendicular off the bar's end (L-shape, desk7), so
  -- while the game hides them (alpha 0) the main run has
  -- no gap at all.
  local ordered, gated = {}, {}
  for _, a in ipairs(alerts) do
    if a.gate then gated[#gated + 1] = a
    else ordered[#ordered + 1] = a end
  end
  for _, a in ipairs(gated) do ordered[#ordered + 1] = a end
  Engine.alerts = ordered
  BRM.RefreshDisplay()
  -- The options panel's per-row status words read Engine.alerts;
  -- let it repaint when it is open (Fault 6).
  if BRM.OnAlertsChanged then BRM.OnAlertsChanged() end
  -- (1.6.39) The Titan Panel status light reads the same list.
  if BRM.RefreshTitan then BRM.RefreshTitan() end
end

-- Full refresh: re-read every slice, then rebuild. BRM.Evaluate keeps
-- this meaning for its existing callers (options changes, test mode),
-- and login runs it — the behaviour the pre-1.3.0 Evaluate had on
-- every event and every tick, now only where a full read is warranted.
local function FullEvaluate()
  RefreshPlayerAuras()
  RefreshWeapon("main")
  RefreshWeapon("off")
  RefreshItems()
  RefreshEmergency()
  RefreshFood()
  RefreshUseItems()
  RefreshStones()
  RefreshSoulstone()
  RefreshPetFood()
  RefreshParty()
  Rebuild()
end
BRM.Evaluate = FullEvaluate

function BRM.TestMode()
  Engine.testUntil = GetTime() + 10
  FullEvaluate()
  BRM.Print("test mode: showing all enabled reminders for 10 seconds.")
end

-- ------------------------------------------------------------ display ----
-- A row of secure icon buttons. Click-to-cast attributes are configured
-- OUT of combat only; a reminder that first appears mid-combat is shown
-- as a plain (non-secure) look until combat ends — a client restriction.

local ICON_SIZE, MAX_SLOTS = 36, 14
local display, slots = nil, {}
local castDirty = false

-- Slot tooltip (1.4.1), shaped like the benchmark tooltip Jason
-- uses in Buff Reminder Forever: the reminder's name, its state in
-- plain words, the alternatives line in the preset's own terms,
-- then what a left click does. Ends with the move hint so the
-- right-click-drag gesture is discoverable from the bar itself.
-- (1.6.46) The character window is NOT opened for the
-- weapon-stone flow any more. 1.6.44 opened it from the
-- slot click (BRM.OpenCharacterWindow, ToggleCharacter);
-- on this client an addon-opened panel taints Blizzard's
-- own status-text code, which then throws "attempt to
-- compare a secret number value" on every health change
-- for the rest of the session (Jason, live, 2026-12-12).
-- The click still uses the stone; the player opens the
-- window with C, untainted.

local function SlotTooltip(self)
  local alert = self.alert
  if not alert then return end
  local rem = alert.rem
  -- (1.6.39) Click-line honesty guard: castText / trimKey
  -- describe the slot's CONFIGURED reminder. If the face on
  -- screen is a different reminder, those lines would promise
  -- the wrong action — suppress them and say the slot becomes
  -- clickable after combat instead. The pairedKey combat
  -- repaint should make this unreachable; the guard stays so
  -- the tooltip can never lie, whatever repaints the slot.
  local staleClick = (self.configuredKey ~= nil
      and self.configuredKey ~= rem.key)
    or (self.pairedKey ~= nil and self.pairedKey ~= rem.key)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  local title = rem.label or rem.name or "Reminder"
  if alert.holder then title = title .. " — " .. alert.holder end
  GameTooltip:SetText(title)
  if rem.kind == "petfeed" then
    -- (1.6.11) Feed Pet slots speak in moods, not "missing":
    -- the mood and its damage modifier, then the food the
    -- bag slice suggested — or the honest news that the bags
    -- hold nothing this pet eats. A failed diet read sets
    -- neither field, and the tooltip says nothing about food
    -- rather than guess.
    if alert.mood then
      GameTooltip:AddLine(alert.mood .. " — pet at "
        .. (alert.moodPct or 100) .. "% damage", 1, 1, 1)
    end
    if alert.suggest then
      GameTooltip:AddLine("Suggested: " .. alert.suggest.name
        .. " (" .. (alert.suggest.count or 0) .. " in bags)",
        0.85, 0.85, 0.85)
    elseif alert.noPetFood then
      GameTooltip:AddLine("No food your pet eats in bags",
        1, 0.82, 0.4)
    end
  elseif rem.kind == "emergency" then
    -- (1.6.0) Emergency slots explain themselves in their own
    -- terms: the trigger, what is carried, and — when the bags
    -- changed mid-combat — which item a click will ACTUALLY use
    -- (the armed one, named by the Click line below) versus the
    -- best now sitting in the bags.
    -- (1.6.1) The trigger line names the preset's own resource.
    GameTooltip:AddLine((rem.resource == "mana" and "Mana"
      or "Health") .. " at/below " .. (rem.threshold or 30)
      .. "%", 1, 1, 1)
    if alert.itemName then
      GameTooltip:AddLine(alert.itemName .. " — "
        .. (alert.count or 0) .. " in bags", 0.85, 0.85, 0.85)
    end
    if self.castText and alert.itemName
       and self.castText ~= alert.itemName then
      GameTooltip:AddLine("Best in bags now: " .. alert.itemName,
        0.6, 0.6, 0.6)
    end
    -- (1.6.1) Shared potion cooldown, in words as well as the
    -- swipe: the option exists but is locked for this long.
    -- Only the two potion alerts ever carry cdStart/cdDur.
    if alert.cdStart and alert.cdDur then
      local left = alert.cdStart + alert.cdDur - GetTime()
      if left > 0 then
        GameTooltip:AddLine("Potion cooldown: " .. math.ceil(left)
          .. "s", 1, 0.82, 0.4)
      end
    end
  elseif alert.state == "missing" then
    GameTooltip:AddLine("Missing", 1, 1, 1)
  elseif alert.state == "expiring" then
    GameTooltip:AddLine("Expires in " .. FmtTime(alert.remaining or 0),
      1, 1, 1)
  elseif alert.state == "low" then
    GameTooltip:AddLine("Low — only " .. math.floor(alert.remaining or 0)
      .. " left", 1, 1, 1)
  elseif alert.state == "goal" then
    GameTooltip:AddLine("Goal reached — "
      .. math.floor(alert.remaining or 0), 1, 1, 1)
  elseif alert.state == "ready" then
    GameTooltip:AddLine("Ready to use", 1, 1, 1)
  elseif alert.state == "over" then
    -- (1.6.36) Over the trim cap: say by how much, in the
    -- same words the slot's number uses.
    GameTooltip:AddLine("Over your max — " .. math.max(0,
      math.floor(alert.remaining or 0) - (rem.max or 0))
      .. " extra", 1, 1, 1)
  elseif alert.state == "lowstacks" then
    GameTooltip:AddLine("Stacks: " .. (alert.stacks or 0) .. " / "
      .. (alert.minStacks or 3), 1, 1, 1)
  end
  local alts = rem.castList or rem.names
  if alts and #alts > 1 then
    GameTooltip:AddLine("Any of: " .. table.concat(alts, ", "),
      0.85, 0.85, 0.85, true)
  end
  if rem.key == "wellfed" and alert.foodPinMissing and alert.foodName then
    GameTooltip:AddLine("Pinned food not in bags — click will eat "
      .. alert.foodName, 1, 0.82, 0.4)
  end
  if rem.key == "wellfed" and alert.foodNone then
    -- (1.6.2) Auto found no tier-1/tier-2 food in the bags (or a
    -- missing pin with nothing to fall back to): the slot is
    -- deliberately unarmed and says why.
    GameTooltip:AddLine("No suitable food in bags", 1, 0.82, 0.4)
  end
  if rem.key == "war_soulstone" and alert.soulstoneName
     and not self.castText then
    -- (1.6.47) Carried stone, grouped (solo arms a click and
    -- its line above speaks instead): say where the stone
    -- is and that the choice of holder is the player's.
    GameTooltip:AddLine("You carry a Soulstone — use it from "
      .. "your bags to choose who gets it", 0.85, 0.85, 0.85, true)
  end
  if rem.kind == "pet" and rem.class == "WARLOCK"
     and not self.castText then
    -- (1.3.0) Cold start: the re-summon click arms only
    -- after IRS has seen this character summon once
    -- (CharDB lastPetSpell). Until then the slot is
    -- inert — say why, and what arms it, instead of
    -- leaving a dead button unexplained. Gated on
    -- castText being absent so it can never contradict
    -- an armed "Click to summon" line.
    local rec = CharDB().lastPetSpell
    if not (type(rec) == "table" and rec.id) then
      GameTooltip:AddLine("Summon your demon once and "
        .. "this slot will offer re-summon",
        0.85, 0.85, 0.85, true)
    end
  end
  if rem.useItem and not alert.useItemId and not alert.useArmedId then
    -- (1.6.2) The granting item is not carried: the slot stays
    -- unarmed and the tooltip names what's missing.
    GameTooltip:AddLine((rem.useItemWhat or "Granting item")
      .. " not in bags", 1, 0.82, 0.4)
  end
  if rem.isCustom and rem.useItemId and not self.castText then
    -- (1.6.44) The custom's linked item is not carried (or
    -- casts are off): the slot stays unarmed and the tooltip
    -- names what's missing — the same honesty as the
    -- use-item line above. Gated on castText being absent
    -- so it can never contradict an armed click line.
    local carried = SafeCount(C_Item and C_Item.GetItemCount
      and C_Item.GetItemCount(rem.useItemId, false)) > 0
    if not carried then
      local nm = SafeItemName(rem.useItemId)
      GameTooltip:AddLine("Linked item (" .. (nm or "item")
        .. ") not carried", 1, 0.82, 0.4)
    end
  end
  if self.trimKey and not staleClick then
    -- (1.6.36) The trim slot's click line: it deletes, it
    -- does not cast, and the tooltip must not pretend
    -- otherwise (trim slots never carry castText).
    GameTooltip:AddLine("Click to delete one excess Soul Shard",
      0.3, 1, 0.3)
  end
  if self.castText and not staleClick then
    if rem.kind == "petfeed" then
      -- (1.6.11) The click only STARTS Feed Pet — the game's
      -- own two-step; the tooltip says the whole sentence so
      -- nobody expects the food to pick itself.
      GameTooltip:AddLine("Click to cast Feed Pet, then click "
        .. "a food in your bags", 0.3, 1, 0.3)
    else
      GameTooltip:AddLine("Click to " .. (self.castVerb or "cast") .. " "
        .. self.castText, 0.3, 1, 0.3)
    end
  elseif (self.combatDeferred or staleClick) and (rem.castList or rem.spells or rem.itemId
      or rem.kind == "emergency" or rem.key == "wellfed" or rem.useItem
      or rem.stones or rem.cast
      or (rem.kind == "pet" and rem.class == "HUNTER")
      or (rem.isCustom and (rem.useItemId
          or (rem.name and BRM.SpellKnownByName(rem.name))))) then
    -- (1.6.44) The custom clause is tightened to match the
    -- lie fix: a custom whose name is not a known spell no
    -- longer gets even the deferred promise — there is no
    -- click coming after combat either.
    GameTooltip:AddLine("Becomes clickable after combat", 1, 0.82, 0.4)
  end
  GameTooltip:AddLine("Right-click and drag to move", 0.6, 0.6, 0.6)
  GameTooltip:AddLine("Shift + right-click for options", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function MakeDisplay()
  if display then return display end
  local gdb = GlobalDB()
  display = CreateFrame("Frame", "IdealReminderSystemDisplay", UIParent)
  -- (1.5.0 desk9, Thaxtin live) HIGH strata: in list layout the
  -- health arm row sits under the list foot, which on his rig
  -- lands over the action bars — at default MEDIUM the row was
  -- buried behind them and read as "health not showing".
  -- Copied: IMOB Bar.lua barFrame:SetFrameStrata("HIGH")
  -- (SOP section 28 layering).
  if display.SetFrameStrata then display:SetFrameStrata("HIGH") end
  display:SetSize(ICON_SIZE * 4, ICON_SIZE + 16)
  display:SetScale(gdb.scale or 1)
  if gdb.point then
    display:SetPoint(gdb.point, UIParent, gdb.relPoint or gdb.point,
      gdb.x or 0, gdb.y or 0)
  else
    display:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
  end
  display:SetMovable(true)
  display:SetClampedToScreen(true)
  display:EnableMouse(true)
  -- Moving the bar (1.4.1, Jason's design call): RIGHT-click press-
  -- and-drag, release saves. No lock/unlock workflow and nothing
  -- visible added to the bar — in normal play it is just the icons.
  -- (1.4.0's visible gold grip strip was removed: Jason called it
  -- ugly. Its lock checkbox is gone from Settings too.)
  -- (1.4.4) The 1.4.1–1.4.3 design put the drag surface on a
  -- non-secure layer UNDER the secure icon buttons and relied on a
  -- right press falling through them. It never did: a button
  -- consumes the press over its whole area whether or not it
  -- registers that button for clicks, so in Jason's 1.4.3 test only
  -- the thin strip of the under-layer sticking out past the icons
  -- ever grabbed — "a bit touchy". Now EVERY surface of the bar
  -- drags: each slot registers for right-button drag itself, and
  -- the display frame registers too, so the gaps between icons
  -- (spacing, the label band) drag as well. One shared handler
  -- pair, one save path — the same db keys the old layer wrote, so
  -- saved positions and Reset Display Position are untouched.
  -- There is deliberately no right-click cast (no type2 attributes
  -- are ever set, and clicks stay LEFT-only). Secure frames cannot
  -- move in combat, so the drag start checks the lockdown and
  -- quietly does nothing mid-combat — a client restriction, not
  -- worked around.
  local function SaveDisplayPosition()
    local point, _, relPoint, x, y = display:GetPoint()
    local db = GlobalDB()
    db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
  end
  local barDragging = false
  local function BarDragStart(_, button)
    if button ~= "RightButton" or InCombatLockdown() then return end
    barDragging = true
    display:StartMoving()
  end
  local barStopDeferred = false
  local function BarDragStop()
    if not barDragging then return end
    barDragging = false
    if InCombatLockdown() then
      -- (1.6.39) Combat starting mid-drag made the stop call
      -- itself a blocked action (ADDON_ACTION_BLOCKED on
      -- Carol's rig, 2026-12-04: StopMovingOrSizing raced
      -- PLAYER_REGEN_DISABLED). Defer the stop to combat
      -- end; the event handler flushes it.
      barStopDeferred = true
      return
    end
    display:StopMovingOrSizing()
    SaveDisplayPosition()
  end
  BRM.FlushBarDragStop = function()
    if not barStopDeferred then return end
    barStopDeferred = false
    display:StopMovingOrSizing()
    SaveDisplayPosition()
  end
  -- The display's own surface (gaps between icons, the band under
  -- them) drags too, and carries the hover hint the removed
  -- under-layer used to show.
  display:RegisterForDrag("RightButton")
  display:SetScript("OnDragStart", BarDragStart)
  display:SetScript("OnDragStop", BarDragStop)
  display:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Reminder bar")
    GameTooltip:AddLine("Right-click and drag to move it.", 1, 1, 1)
    GameTooltip:Show()
  end)
  display:SetScript("OnLeave", function() GameTooltip:Hide() end)
  for i = 1, MAX_SLOTS do
    local b = CreateFrame("Button", nil, display,
      "SecureActionButtonTemplate")
    b:SetFrameLevel(display:GetFrameLevel() + 2)
    b:SetSize(ICON_SIZE, ICON_SIZE)
    -- Casting is LEFT-click only (1.4.1): no type2 attributes
    -- are ever set, so a right press can never cast. The right
    -- button is registered for DRAG (1.4.4) — the slot itself
    -- starts the bar's move, wherever on the icon the press
    -- lands — and, since 1.6.21, for the shift+click hook
    -- below (RightButtonUp registration is what lets the hook
    -- observe the release).
    b:RegisterForClicks("LeftButtonUp", "LeftButtonDown",
      "RightButtonUp")
    b:RegisterForDrag("RightButton")
    b:SetScript("OnDragStart", BarDragStart)
    b:SetScript("OnDragStop", BarDragStop)
    -- (1.6.21) Shift+right-click opens the options (Jason's
    -- design: the right button owns bar management — drag
    -- moves it, shift+click opens its settings — and the
    -- slot tooltip teaches both). A shift+click is a press
    -- and release with no drag, so the two gestures never
    -- collide: a drag consumes its own release and this hook
    -- never sees it. No type2 attributes are ever set, so
    -- the secure side of a right click stays inert and LEFT
    -- casting is untouched. The hook only observes.
    b:HookScript("OnClick", function(self, button)
      if button == "RightButton" and IsShiftKeyDown()
         and BRM.ToggleOptions then
        BRM.ToggleOptions()
      end
      -- (1.6.36) Trim clicks: a slot showing the shard
      -- "over" state carries trimKey (armed by
      -- ConfigureCast, which sets NO secure attributes for
      -- that state, so the secure side of the click is
      -- inert); its left click deletes one excess Soul
      -- Shard. The hook only observes the click — the
      -- delete itself runs inside the click's own hardware
      -- event, the one context this client allows it in.
      if button == "LeftButton" and self.trimKey
         and self.alert and self.alert.rem then
        BRM.TrimOneShard(self.alert.rem)
      end
      -- (1.6.44) Weapon-stone clicks: remember which stone
      -- the slot served (the summon choice next time). The
      -- hook only observes; the use itself is the slot's
      -- secure item action. (1.6.46: the character window
      -- is no longer opened here — see the note at the old
      -- OpenCharacterWindow site. The player opens it with
      -- C and clicks their weapon to apply the stone.)
      if button == "LeftButton" and self.stoneType then
        CharDB().lastStone = self.stoneType
      end
    end)
    -- Tooltip (1.4.1): 1.4.0's slots had no OnEnter at all, so a
    -- hover showed nothing — not even the reminder's name. The text
    -- is computed at hover time from the slot's current alert.
    b:SetScript("OnEnter", SlotTooltip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints(b)
    b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    -- Pulse shade (1.4.4, Fix I): a red wash OVER the icon art when
    -- a reminder is missing — Jason found 1.4.2's blinking border
    -- outline "not very noticeable and kinda ugly" and asked for
    -- the red shade Buff Reminder Forever uses. The texture sits in
    -- ARTWORK sublevel 1: above the icon (sublevel 0), below the
    -- OVERLAY edge frame and the count/label text, so the wash
    -- never covers the numbers. WHITE8X8 with a red vertex colour and
    -- normal blending — the flat-texture pattern Dyre's peer code
    -- uses all over the Forever client. The pulse itself is an
    -- engine AnimationGroup (BOUNCE alpha 0 -> 0.45, the peer
    -- pulse shape: no OnUpdate, no scripts), targeted at the shade
    -- so nothing else on the button fades.
    b.shade = b:CreateTexture(nil, "ARTWORK", nil, 1)
    b.shade:SetAllPoints(b)
    b.shade:SetTexture("Interface\\Buttons\\WHITE8X8")
    b.shade:SetVertexColor(1, 0.12, 0.12)
    b.shade:SetBlendMode("BLEND")
    b.shade:SetAlpha(0)
    b.shade:Hide()
    b.pulse = b:CreateAnimationGroup()
    b.pulse:SetLooping("BOUNCE")
    local fade = b.pulse:CreateAnimation("Alpha")
    fade:SetTarget(b.shade)
    fade:SetFromAlpha(0)
    fade:SetToAlpha(0.45)
    fade:SetDuration(0.9)
    -- Shared potion cooldown swipe (1.6.1): a Cooldown frame
    -- child — the pattern the default UI's own action buttons
    -- use. PaintSlot drives it from the alert's captured cooldown
    -- (C_Item.GetItemCooldown of the armed potion); it is a pure
    -- visual, so it is safe to touch in combat. Starts hidden and
    -- only ever shows on the two potion slots while the shared
    -- potion cooldown is running.
    b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
    b.cd:SetAllPoints(b)
    b.cd:Hide()
    b.timeText = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.timeText:SetPoint("BOTTOM", b, "BOTTOM", 0, 1)
    b.timeText:SetTextColor(1, 0.9, 0.3)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.label:SetPoint("TOP", b, "BOTTOM", 0, -1)
    -- Icon frame (1.5.0, Fix K): four thin solid-colour edge
    -- strips (WHITE8X8, no artwork), coloured by alert state in
    -- PaintSlot. Texture borders have now failed twice in this
    -- client: 1.4.1's action-button border texture rendered as a
    -- white spiral glyph over the art, and 1.4.2's quickslot
    -- frame texture rendered as a dark square floating in the
    -- MIDDLE of the icon
    -- (Jason's 1.4.4 test zoom — "still has ugly square line in
    -- middle"). Flat colour strips cannot misrender that way:
    -- there is no artwork to misplace.
    b.edges = {}
    local edgeGeom = {
      { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
      { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false },
    }
    for _, g in ipairs(edgeGeom) do
      local e = b:CreateTexture(nil, "OVERLAY")
      e:SetTexture("Interface\\Buttons\\WHITE8X8")
      e:SetPoint(g[1], b, g[1], 0, 0)
      e:SetPoint(g[2], b, g[2], 0, 0)
      if g[3] then e:SetHeight(2) else e:SetWidth(2) end
      e:Hide()
      b.edges[#b.edges + 1] = e
    end
    b:Hide()
    slots[i] = b
  end
  return display
end

local function ConfigureCast(slot, alert)
  -- Only ever called out of combat (guarded here as defence in depth).
  -- Only type1 is ever set (1.4.1): casting is left-click only, and
  -- type2 stays cleared so a right press can never cast.
  if InCombatLockdown() then return end
  local rem = alert.rem
  -- Clear EVERYTHING first: a reused slot must never keep a stale
  -- spell/item/unit from a previous reminder (wrong-target casts).
  slot:SetAttribute("type1", nil)
  slot:SetAttribute("type2", nil)
  slot:SetAttribute("spell1", nil)
  slot:SetAttribute("item1", nil)
  slot:SetAttribute("unit1", nil)
  slot.castText, slot.castVerb = nil, nil
  slot.combatDeferred = false
  slot.trimKey = nil
  -- (1.6.44) The weapon-stone click bookkeeping (the slot's
  -- OnClick hook reads these: which create spell the click
  -- served, and whether it used a carried stone).
  slot.stoneUse, slot.stoneType = nil, nil
  -- (1.6.39) Which reminder this slot's click state belongs
  -- to. The tooltip checks it before promising any click
  -- action, so a slot can never advertise another
  -- reminder's click (the 2026-11-29 combat chimera).
  slot.configuredKey = rem.key
  -- (1.6.36) The shard trim slot arms no cast at all: its
  -- left click deletes one excess shard (the slot's OnClick
  -- hook in MakeDisplay reads trimKey). The trim is its own
  -- opt-in toggle, so it is armed BEFORE the click-to-cast
  -- check below — turning casts off must not disarm a
  -- delete the player separately ticked on.
  if alert.state == "over" and rem.canTrim then
    slot.trimKey = rem.key
    return
  end
  -- "Click a reminder to cast it" OFF (Fault 7): the slot stays
  -- fully inert — attributes were cleared above and none are set.
  if GlobalDB().clickCast == false then return end
  if rem.key == "war_soulstone" and alert.state == "missing"
     and alert.soulstoneName then
    -- (1.6.47) A carried Soulstone, buff missing. Solo, the
    -- click USES the stone on the player — the only possible
    -- holder — through the secure item+unit attributes. In a
    -- group the slot stays deliberately inert (this return
    -- also keeps the generic conjure arm below from firing:
    -- the game refuses a second stone): choosing who gets
    -- the stone is the player's call, made from their bags
    -- (the 2026-12-06 terms), and the tooltip says so.
    if not (IsInGroup() or IsInRaid()) then
      slot:SetAttribute("type1", "item")
      slot:SetAttribute("item1", alert.soulstoneName)
      slot:SetAttribute("unit1", "player")
      slot.castText, slot.castVerb = alert.soulstoneName, "use"
    end
    return
  end
  if rem.key == "wellfed" and alert.foodArmedId then
    -- (1.6.0) Well Fed eats: the armed food item (armed out of
    -- combat only — see the arming note in Rebuild).
    local name = SafeItemName(alert.foodArmedId)
    if name then
      slot:SetAttribute("type1", "item")
      slot:SetAttribute("item1", name)
      slot.castText, slot.castVerb = name, "eat"
    end
  elseif rem.kind == "emergency" then
    -- (1.6.0) Drink/use the ARMED ladder item — the best in the
    -- bags when the slot was last configured out of combat.
    local name = alert.armedItemId and SafeItemName(alert.armedItemId)
    if name then
      slot:SetAttribute("type1", "item")
      slot:SetAttribute("item1", name)
      slot.castText = name
      -- (1.6.1) Both potion alerts drink; the Healthstone is used.
      slot.castVerb = (rem.key == "emg_potion"
        or rem.key == "emg_manapotion") and "drink" or "use"
    end
  elseif rem.kind == "petfeed" then
    -- (1.6.11) Feed Pet: the secure cast is the spell NAME
    -- only (the 1.4.2 rule) and deliberately carries NO unit
    -- attribute — Feed Pet is not a unit-targeted cast; it
    -- raises the feed cursor and the player clicks the food.
    local spell = BRM.ResolveCastSpell(rem)
    if spell then
      slot:SetAttribute("type1", "spell")
      slot:SetAttribute("spell1", spell)
      slot.castText = BRM.SpellDisplayName(spell)
      slot.castVerb = "cast"
    end
  elseif rem.kind == "buff" or rem.kind == "partybuff" then
    local spell = BRM.ResolveCastSpell(rem)
    -- (1.6.44) The custom name-fallback arms ONLY when the
    -- player actually knows a spell of that name. A custom
    -- tracks a buff by the name the player typed; when the
    -- buff is granted by gear there is often no such spell
    -- at all (Jason's Static Barrier, from an equipped head
    -- piece, 2026-12-06) and the old fallback promised
    -- "Click to cast <name>" for a cast that could never
    -- happen. Unknown name: fall through to the item arms
    -- below, or stay view-only.
    if not spell and rem.isCustom and rem.name
       and BRM.SpellKnownByName(rem.name) then
      spell = rem.name
    end
    -- (1.6.44) A conjure (rem.cast — Create Healthstone /
    -- Create Soulstone) is not a unit-targeted cast: it
    -- arms no unit attribute, where a buff cast aims at
    -- the holder / the player.
    local conjure = false
    if not spell and rem.cast then
      spell = rem.cast
      conjure = true
    end
    if spell then
      slot:SetAttribute("type1", "spell")
      slot:SetAttribute("spell1", spell)
      if conjure then
        -- no unit1: a conjure targets nothing
      elseif rem.kind == "partybuff" or rem.scope == "party" then
        slot:SetAttribute("unit1", alert.holderUnit or "player")
      else
        slot:SetAttribute("unit1", "player")
      end
      slot.castText = BRM.SpellDisplayName(spell)
      slot.castVerb = "cast"
    elseif rem.isCustom and rem.useItemId then
      -- (1.6.44) The custom's linked item (Jason's "should
      -- work just like the trinket" ruling for the Static
      -- Barrier head piece): the player linked the granting
      -- item once in the custom's options; while it is
      -- carried (equipped counts) and no known spell
      -- resolved above, the click USES it.
      local carried = SafeCount(C_Item and C_Item.GetItemCount
        and C_Item.GetItemCount(rem.useItemId, false)) > 0
      local name = carried and SafeItemName(rem.useItemId)
      if name then
        slot:SetAttribute("type1", "item")
        slot:SetAttribute("item1", name)
        slot.castText, slot.castVerb = name, "use"
      end
    elseif alert.useArmedId then
      -- (1.6.2) No castable spell resolved, but the preset
      -- declares a granting item (useItem — Sleeping Bag,
      -- campfire kits) and one is armed: the click uses the
      -- item instead. Spell resolution above keeps precedence
      -- wherever a preset has both; wellrested and camp have
      -- no castList, so for them this is the only click action.
      local name = SafeItemName(alert.useArmedId)
      if name then
        slot:SetAttribute("type1", "item")
        slot:SetAttribute("item1", name)
        slot.castText, slot.castVerb = name, "use"
      end
    end
  elseif rem.kind == "item" and (rem.cast or rem.spells) then
    -- (1.6.44) Click-to-create on an item reminder (the
    -- Healthstone): the click conjures a fresh one. The
    -- resolver walks the create spell's rank IDs and names
    -- the HIGHEST rank known; the bare cast name is the
    -- fallback, and a name cast lands the top rank by the
    -- client's own multi-rank rule.
    local spell = BRM.ResolveCastSpell(rem)
    if not spell and rem.cast
       and BRM.SpellKnownByName(rem.cast) then
      spell = rem.cast
    end
    if spell then
      slot:SetAttribute("type1", "spell")
      slot:SetAttribute("spell1", spell)
      slot.castText = BRM.SpellDisplayName(spell)
      slot.castVerb = "cast"
    end
  elseif rem.kind == "item" and rem.itemId then
    local name = SafeItemName(rem.itemId)
    if name then
      slot:SetAttribute("type1", "item")
      slot:SetAttribute("item1", name)
      slot.castText, slot.castVerb = name, "use"
    end
  elseif rem.kind == "weapon" and rem.stones then
    -- (1.6.44) The Firestone / Spellstone apply flow: a
    -- carried stone is USED (the stone lands on the cursor
    -- and the player clicks their weapon in the character
    -- window they open themselves — the weapon click stays
    -- the player's; addons cannot click a weapon for them,
    -- and since 1.6.46 the addon does not open the window
    -- either). With no stone carried, the click SUMMONS one
    -- when the row's tick is on: the stone whose enchant
    -- the weapon last carried (CharDB lastStone) when its
    -- create spell is known, else the first known create
    -- in the preset's preference order.
    if alert.stoneArmed then
      slot:SetAttribute("type1", "item")
      slot:SetAttribute("item1", alert.stoneArmed.name)
      slot.castText, slot.castVerb = alert.stoneArmed.name, "use"
      slot.stoneUse = true
      slot.stoneType = alert.stoneArmed.create
    elseif rem.summon ~= false then
      local spell = nil
      local last = CharDB().lastStone
      if last and BRM.SpellKnownByName(last) then spell = last end
      if not spell then
        for _, s in ipairs(rem.stones) do
          if BRM.SpellKnownByName(s.create) then
            spell = s.create
            break
          end
        end
      end
      if spell then
        slot:SetAttribute("type1", "spell")
        slot:SetAttribute("spell1", spell)
        slot.castText = BRM.SpellDisplayName(spell)
        slot.castVerb = "cast"
        slot.stoneType = spell
      end
    end
  elseif rem.kind == "pet" and rem.class == "HUNTER" then
    -- (1.6.44) The Hunter pet click (spec 3b): a dead pet
    -- is revived, a live-but-absent pet is called. Armed
    -- only when the player knows the spell.
    local spell = alert.petDead and "Revive Pet" or "Call Pet"
    if BRM.SpellKnownByName(spell) then
      slot:SetAttribute("type1", "spell")
      slot:SetAttribute("spell1", spell)
      slot.castText = BRM.SpellDisplayName(spell)
      slot.castVerb = "cast"
    end
  elseif rem.kind == "pet" and rem.class == "WARLOCK" then
    -- (1.6.47) The Warlock pet click (spec requirement 3):
    -- re-summon the LAST demon IRS saw this character
    -- summon (CharDB lastPetSpell, learned from the
    -- player's own UNIT_SPELLCAST_SUCCEEDED — the read the
    -- Lab proved clean on this client, 2026-12-12). The
    -- alert only exists when there is no living pet, so
    -- this branch is the absent-pet click by construction.
    -- No record (IRS has never seen a summon), a record
    -- that is not a standard demon summon, or a summon the
    -- character no longer knows: the slot stays honestly
    -- inert, exactly as 1.6.44 left it — attributes were
    -- cleared above and none are set. The cast is a secure
    -- attribute configured here, out of combat, like every
    -- other slot cast; the click hook never casts.
    local rec = CharDB().lastPetSpell
    if type(rec) == "table" and DEMON_SUMMON_IDS[rec.id]
       and type(rec.name) == "string" then
      local spell = SpellNameByID(rec.id)
      if spell and not BRM.SpellKnownByID(rec.id) then
        spell = nil
      end
      if not spell and BRM.SpellKnownByName(rec.name) then
        spell = rec.name
      end
      if spell then
        slot:SetAttribute("type1", "spell")
        slot:SetAttribute("spell1", spell)
        -- The tooltip names the PET, not the spell: with
        -- the "summon" verb the line reads "Click to
        -- summon Voidwalker".
        slot.castText = spell:match("^Summon%s+(.+)$") or spell
        slot.castVerb = "summon"
      end
    end
  end
end

-- Slot frame (1.5.0, Fix K): show the slot's solid edge strips
-- in a state colour, or hide them (no colour passed). The
-- show/hide semantics are exactly the old texture border's:
-- shown for missing / low / goal / lowstacks / ready, hidden
-- for expiring (whose countdown number is the indication). Colours
-- follow the addon's state language (the Reminders-tab status
-- words): red for missing/low/lowstacks, green for goal.
local function SetSlotFrame(slot, r, g, b)
  if not slot.edges then return end
  for _, e in ipairs(slot.edges) do
    if r then e:SetVertexColor(r, g, b); e:Show() else e:Hide() end
  end
end

-- (1.5.0 desk4) Step curves for sealed-resource gates, cached
-- per threshold: alpha 1 at/below the threshold percent, 0
-- above. Construction copied from RotationMaster
-- Platform/gates.lua curveFor (LESSTHAN shape: points
-- (0,1), (at,0), (1,0)); Arsenal Forever / Holy Moly / Prism
-- prove the same UnitHealthPercent-curve-into-SetAlpha door
-- live on Forever. The curve output stays secret; Lua never
-- reads it back (a widget getter turns secret after a secret
-- SetAlpha — FlareUI issue 328).
local gateCurves = {}
local function GateCurve(threshold)
  local key = tostring(threshold)
  if gateCurves[key] ~= nil then return gateCurves[key] or nil end
  local curve
  if C_CurveUtil and C_CurveUtil.CreateCurve
     and Enum and Enum.LuaCurveType then
    local ok, made = pcall(function()
      local c = C_CurveUtil.CreateCurve()
      c:SetType(Enum.LuaCurveType.Step)
      local at = math.max(0.01, math.min(0.99, threshold / 100))
      c:AddPoint(0, 1)
      c:AddPoint(at, 0)
      c:AddPoint(1, 0)
      return c
    end)
    if ok then curve = made end
  end
  gateCurves[key] = curve or false
  return curve
end

local function PaintSlot(slot, alert)
  -- Visuals only: safe to call during combat lockdown.
  slot.alert = alert
  -- Gate alpha first: a gated slot's visibility is the game's
  -- call; every other slot resets to plain alpha 1 (slots are
  -- reused, and a secret alpha would otherwise linger).
  if alert.gate then
    local curve = GateCurve(alert.gate.threshold)
    local pctFn = alert.gate.mana and UnitPowerPercent
      or UnitHealthPercent
    local alpha
    if curve and pctFn then
      local ok, r
      if alert.gate.mana then
        ok, r = pcall(pctFn, "player", MANA_POWER_TYPE, false, curve)
      else
        ok, r = pcall(pctFn, "player", false, curve)
      end
      if ok then alpha = r end
    end
    -- No curve door on this client: show the slot plainly
    -- rather than never (fail visible, desk4).
    slot:SetAlpha(alpha ~= nil and alpha or 1)
  else
    slot:SetAlpha(1)
  end
  slot.tex:SetTexture(alert.icon)
  if alert.state == "missing" or alert.state == "low" then
    -- (1.6.0) An alert carrying a bag count (the emergency
    -- slots) shows the count, not the "!" marker.
    if alert.count then
      slot.timeText:SetText(tostring(alert.count))
    elseif alert.state == "low" then
      slot.timeText:SetText(tostring(math.floor(alert.remaining or 0)))
    else
      slot.timeText:SetText("!")
    end
    SetSlotFrame(slot, 1, 0.25, 0.25)
  elseif alert.state == "goal" then
    slot.timeText:SetText(tostring(math.floor(alert.remaining or 0)))
    SetSlotFrame(slot, 0.3, 1, 0.3)
  elseif alert.state == "ready" then
    -- (1.6.32) A finished cooldown: green frame like a
    -- reached goal, no number — the click is the point.
    slot.timeText:SetText("")
    SetSlotFrame(slot, 0.3, 1, 0.3)
  elseif alert.state == "over" then
    -- (1.6.36) Over the shard cap with trimming on: amber
    -- edges — an action is offered, not an emergency — and
    -- the number is the EXCESS: how many clicks clear it.
    slot.timeText:SetText(tostring(math.max(0,
      math.floor(alert.remaining or 0) - (alert.rem.max or 0))))
    SetSlotFrame(slot, 1, 0.82, 0.4)
  elseif alert.state == "lowstacks" then
    slot.timeText:SetText((alert.stacks or 0) .. "/" ..
      (alert.minStacks or 3))
    SetSlotFrame(slot, 1, 0.25, 0.25)
  else
    slot.timeText:SetText(FmtTime(alert.remaining or 0))
    SetSlotFrame(slot)
  end
  -- Pulse (Fault 7; reworked 1.4.4, Fix I): while the toggle is
  -- on, a MISSING reminder's icon washes red — the shade overlay
  -- pulses via its engine animation. The edge frame never
  -- blinks: the 1.4.2 border-alpha blink was the "blinking dark
  -- square outline" Jason called hard to notice and ugly in his
  -- 1.4.3 test, so the frame sits steady and only the shade
  -- moves. Same scope as the old pulse (missing alerts only);
  -- toggle off = shade hidden, fully off.
  if alert.state == "missing" and GlobalDB().pulseMissing then
    slot.shade:Show()
    if not slot.pulse:IsPlaying() then slot.pulse:Play() end
  else
    if slot.pulse:IsPlaying() then slot.pulse:Stop() end
    slot.shade:Hide()
  end
  -- Cooldown swipe (1.6.1): only the two potion emergency slots
  -- ever carry cdStart/cdDur (captured in Rebuild from the armed
  -- item); every other slot keeps its Cooldown child hidden.
  -- SetCooldown is a pure visual — safe in combat.
  if slot.cd then
    if alert.cdStart and alert.cdDur
       and alert.cdStart + alert.cdDur > GetTime() then
      slot.cd:SetCooldown(alert.cdStart, alert.cdDur)
      slot.cd:Show()
    else
      slot.cd:Hide()
    end
  end
  -- Label (Fault 7): the holder's name always wins; otherwise the
  -- reminder's own name shows in vertical-list mode, or in
  -- horizontal mode when "Names next to icons" is on.
  local db = GlobalDB()
  local labelText = alert.holder
  if not labelText and (db.layout == "list" or db.showNames) then
    labelText = alert.rem.label or alert.rem.name
  end
  if labelText then
    slot.label:SetText(labelText)
    slot.label:Show()
  else
    slot.label:Hide()
  end
end

-- Hide-conditions (Fault 7): pure API reads, safe any time. When a
-- condition holds the display FRAME hides — the frame itself is not
-- protected, so this is legal even in combat, and the secure slots
-- underneath are never touched mid-combat; the normal out-of-combat
-- refresh (combat end, or the 1s ticker) restores everything.
local function DisplaySuppressed()
  local db = GlobalDB()
  if db.hideCombat and InCombatLockdown() then return true end
  if db.hideResting and IsResting and IsResting() then return true end
  if db.hideTaxi and UnitOnTaxi and UnitOnTaxi("player") then
    return true
  end
  if db.hideMounted and IsMounted and IsMounted() then return true end
  return false
end
BRM.DisplaySuppressed = DisplaySuppressed

function BRM.RefreshDisplay()
  local frame = MakeDisplay()
  local alerts = Engine.alerts or {}
  if DisplaySuppressed() then
    castDirty = true
    if frame:IsShown() then frame:Hide() end
    return
  end
  if InCombatLockdown() then
    -- Protected actions (Show/Hide/SetPoint on secure buttons) are
    -- deferred to PLAYER_REGEN_ENABLED; mid-combat we only repaint
    -- the visuals of slots that are already on screen.
    castDirty = true
    if frame:IsShown() then
      for _, slot in ipairs(slots) do
        if slot:IsShown() and slot.pairedKey then
          -- (1.6.39) Combat repaint pairs by KEY, never by
          -- index: a slot is only re-painted with the reminder
          -- it was configured for out of combat, so its face
          -- can never drift away from its armed click (the
          -- 2026-11-29 chimera — Satchel face, camp click —
          -- came from index pairing against a shifted alert
          -- list). If the slot's own reminder has resolved
          -- mid-combat, its last face simply stands; a NEW
          -- alert gets no slot until combat ends — it could
          -- not be configured mid-combat anyway.
          -- Tooltip reads this: the slot becomes clickable after
          -- combat (its cast could not be configured mid-combat).
          slot.combatDeferred = true
          for _, a in ipairs(alerts) do
            if a.rem.key == slot.pairedKey then
              PaintSlot(slot, a)
              break
            end
          end
        end
      end
    end
    return
  end
  if #alerts == 0 then
    for _, s in ipairs(slots) do
      s.alert = nil; s.pairedKey = nil; s:Hide()
    end
    frame:Hide()
    return
  end
  frame:Show()
  local db = GlobalDB()
  local size = db.iconSize or ICON_SIZE
  local gap = db.spacing or 4
  local stride = size + gap
  local vertical = db.layout == "list"
  -- L-shape (1.5.0 desk7, Thaxtin): gated emergency icons grow
  -- PERPENDICULAR off the main bar instead of parking in its
  -- row/column — horizontal bar: a column rises from the bar's
  -- end; vertical list: a row runs sideways from the list's
  -- foot. One frame, one drag: the emergency arm is part of
  -- the bar the player already watches, so it pops in dire
  -- straits without a second bar to keep track of. Hidden
  -- gated slots (game alpha 0) leave no gap in the main run.
  local shown = math.min(#alerts, MAX_SLOTS)
  local mainCount, gatedCount = 0, 0
  local healthCount, manaCount = 0, 0
  for i = 1, shown do
    if alerts[i].gate then
      gatedCount = gatedCount + 1
      if alerts[i].gate.mana then manaCount = manaCount + 1
      else healthCount = healthCount + 1 end
    else mainCount = mainCount + 1 end
  end
  -- (1.5.0 desk8, Thaxtin live) One shared arm left visible
  -- health icons separated by INVISIBLE mana slots (secret
  -- alpha hides them; Lua cannot compact what it cannot
  -- see) — icons floated far up the column with a big gap.
  -- Split arms by resource: health column off the bar's
  -- right end, mana column off its left end, each group
  -- tight against the row whichever group the game shows.
  local armHeight = math.max(healthCount, manaCount)
  local mainIdx, healthIdx, manaIdx = 0, 0, 0
  for i, slot in ipairs(slots) do
    local alert = alerts[i]
    if alert then
      slot:ClearAllPoints()
      slot:SetSize(size, size)
      -- Layout (Fault 7): a horizontal row of icons, or a vertical
      -- list with the name beside each icon. Either way the bar is
      -- icons (plus optional names) only — no grip strip; every
      -- slot and the frame itself take the right-button drag
      -- (1.4.4), so the whole bar is the drag surface.
      if alert.gate then
        if vertical then
          -- (desk11, Thaxtin) Same shape as horizontal: first
          -- emergency icon immediately BESIDE the end icon,
          -- growing away — mana row right of the list head at
          -- head height, health row right of the foot at foot
          -- height. Not under/over the column, no gap column.
          if alert.gate.mana then
            manaIdx = manaIdx + 1
            slot:SetPoint("TOPLEFT", frame, "TOPLEFT",
              manaIdx * stride, 0)
          else
            healthIdx = healthIdx + 1
            slot:SetPoint("TOPLEFT", frame, "TOPLEFT",
              healthIdx * stride,
              -math.max(mainCount - 1,
                manaCount > 0 and 1 or 0) * stride)
          end
        elseif alert.gate.mana then
          manaIdx = manaIdx + 1
          slot:SetPoint("TOPLEFT", frame, "TOPLEFT", 0,
            -(armHeight - manaIdx) * stride)
        else
          healthIdx = healthIdx + 1
          slot:SetPoint("TOPLEFT", frame, "TOPLEFT",
            math.max(mainCount - 1, 0) * stride,
            -(armHeight - healthIdx) * stride)
        end
      elseif vertical then
        mainIdx = mainIdx + 1
        slot:SetPoint("TOPLEFT", frame, "TOPLEFT", 0,
          -(mainIdx - 1) * stride)
      else
        mainIdx = mainIdx + 1
        slot:SetPoint("TOPLEFT", frame, "TOPLEFT",
          (mainIdx - 1) * stride, -armHeight * stride)
      end
      slot.label:ClearAllPoints()
      if vertical then
        slot.label:SetPoint("LEFT", slot, "RIGHT", 6, 0)
        -- Vertical list: the label keeps the full width available
        -- beside the icon (the frame is sized size + 162).
        slot.label:SetWidth(156)
        slot.label:SetWordWrap(true)
      else
        slot.label:SetPoint("TOP", slot, "BOTTOM", 0, -1)
        -- Horizontal (1.4.2): the label is clamped to its own
        -- slot's stride and never wraps, so a long reminder name
        -- clips inside its own column instead of running into the
        -- neighbouring labels (Jason's 1.4.1 shot: one smear).
        slot.label:SetWidth(size + gap)
        slot.label:SetWordWrap(false)
        slot.label:SetJustifyH("CENTER")
      end
      PaintSlot(slot, alert)
      -- Gated arm is icon-only: a name label would spill onto
      -- the next emergency slot in the perpendicular run.
      if alert.gate then slot.label:Hide() end
      slot:Show()
      -- Gated slots take no mouse: at alpha 0 a secure button
      -- is an invisible click trap that would use the item
      -- blind (desk4). Visible gated icon = reminder only.
      if slot.EnableMouse then
        slot:EnableMouse(not alert.gate)
      end
      ConfigureCast(slot, alert)
      -- (1.6.39) The pairing the combat repaint must honour:
      -- this slot shows and clicks for THIS reminder until
      -- the next out-of-combat refresh says otherwise.
      slot.pairedKey = alert.rem.key
    else
      slot.alert = nil
      slot.pairedKey = nil
      slot:Hide()
    end
  end
  if vertical then
    frame:SetSize(math.max(size + 162,
        (math.max(healthCount, manaCount) + 1) * stride),
      math.max(mainCount,
        (healthCount > 0 and 1 or 0)
        + (manaCount > 0 and 1 or 0)) * stride + 8)
  else
    frame:SetSize(math.max(mainCount, 1) * stride,
      armHeight * stride + size + 16)
  end
end

-- ------------------------------------------------- pet summon memory ----

-- (1.6.47) Learn the last demon a Warlock summoned, from the
-- player's own UNIT_SPELLCAST_SUCCEEDED. The Lab's slice
-- (Jason's rig, 2026-12-12) proved the event's arguments are
-- fully readable on this client — a real Summon Voidwalker
-- (697) captured with unit / castGUID / spellID all plain and
-- the name resolving cleanly through C_Spell.GetSpellInfo.
-- The read discipline is the proven one, and it fails CLOSED
-- and silent: every value the record depends on must be a
-- plain, non-secret, accessible value of the right type; the
-- spell must be one of the four standard demon summons; the
-- name must resolve through C_Spell. Anything else — a
-- secret, a wrong type, a non-summon, another unit, another
-- class — records NOTHING.
local function PlainValue(v, want)
  if type(v) ~= want then return false end
  if IsSecret(v) then
    return false
  end
  if canaccessvalue and not canaccessvalue(v) then
    return false
  end
  return true
end

function BRM.RecordPetSummon(unit, castGUID, spellID)
  if not PlainValue(unit, "string") or unit ~= "player" then
    return false
  end
  if not PlainValue(castGUID, "string") then return false end
  if not PlainValue(spellID, "number")
     or not DEMON_SUMMON_IDS[spellID] then
    return false
  end
  local _, class = UnitClass("player")
  if not PlainValue(class, "string") then return false end
  if class ~= "WARLOCK" then return false end
  local info = SpellInfo(spellID)
  if not info or not PlainValue(info.name, "string") then
    return false
  end
  if info.spellID ~= nil
     and (not PlainValue(info.spellID, "number")
          or info.spellID ~= spellID) then
    return false
  end
  CharDB().lastPetSpell = { id = spellID, name = info.name }
  return true
end

-- ------------------------------------------------------------- events ----

-- Expiry ticker: attached at PLAYER_LOGIN (peers gate work behind
-- login). Each tick rebuilds the alert list. (1.6.3, Fault 1)
-- Out of combat the tick FIRST re-reads the player's auras: the
-- 1.3.0 cache-only ticker let the snapshot latch an old picture
-- when the client dropped or coalesced aura events — Jason's
-- Demon Armor read "ok" with no buff on him until a panel action
-- forced a fresh Evaluate. A 40-slot aura read once a second is
-- cheap, and RefreshPlayerAuras keeps the staleness semantics
-- honest (a failed/unreadable rescan keeps the old snapshot and
-- marks it stale; a successful one clears the flag). In combat
-- the tick skips the rescan entirely — Forever hides aura data
-- in combat, so the cached derivation rules there, exactly as
-- the R2 rework designed. Bags, weapons and the party stay
-- event-refreshed only; the ticker never rescans them.
local ticker = CreateFrame("Frame")
local tickAcc = 0

-- (1.2.1) The deferred food re-scan rides this ticker (the
-- addon uses no C_Timer): stage 1 fires ~3 seconds after
-- login; stage 2 — only if the list is STILL empty with
-- unclassified candidates — ~7 seconds after that (~10
-- seconds after login), then it stops. Two attempts at
-- most, never a loop.
local foodRetryStage = 0
local foodRetryAt = 0

-- Units whose aura changes can affect any reminder: the player, the
-- pet, and group members (Soulstone lives on them). Anything else —
-- target, focus, nameplates, other units' pets — is not ours.
local function TrackedAuraUnit(unit)
  return unit == "player" or unit == "pet"
    or unit:match("^party%d+$") ~= nil
    or unit:match("^raid%d+$") ~= nil
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("UNIT_PET")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("UNIT_INVENTORY_CHANGED")
ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
-- UNIT_AURA / UNIT_HEALTH: prefer unit-filtered registration (DBR's
-- pattern — the client then never even dispatches untracked units to
-- us). Where RegisterUnitEvent is unavailable, fall back to plain
-- registration and let the handler's own unit check do the filtering.
-- (1.6.47) RegisterUnitEvent holds at most TWO units per frame per
-- event, and a later call REPLACES the earlier filter. The old
-- shape — one frame, the call looped over 46 units — therefore
-- ended up listening to the LAST unit only (raid40): UNIT_AURA
-- for the player never arrived, the party scan never refreshed
-- when Thaxtin applied a Soulstone, and the cached "missing"
-- stood under a live buff (his report, 2026-12-19; the suite's
-- stub accumulated the units instead of overwriting, so the
-- bench never saw it — the stub models the real semantics now,
-- and rows BT1/BT2 pin the live sequence). The aura event now
-- rides one small frame PER UNIT (the shape Dashi's event
-- module uses for exactly this reason), each forwarding into
-- ev's handler. UNIT_HEALTH takes its two units in ONE call,
-- which the API allows exactly.
local function ForwardUnitEvent(_, event, arg1, arg2, arg3)
  local h = ev:GetScript("OnEvent")
  if h then h(ev, event, arg1, arg2, arg3) end
end
local auraFrames = 0
if ev.RegisterUnitEvent then
  local units = { "player", "pet" }
  for i = 1, 4 do units[#units + 1] = "party" .. i end
  for i = 1, 40 do units[#units + 1] = "raid" .. i end
  for _, u in ipairs(units) do
    local f = CreateFrame("Frame")
    if f and pcall(f.RegisterUnitEvent, f, "UNIT_AURA", u) then
      f:SetScript("OnEvent", ForwardUnitEvent)
      auraFrames = auraFrames + 1
    end
  end
end
if auraFrames == 0 then ev:RegisterEvent("UNIT_AURA") end
local healthFiltered = false
if ev.RegisterUnitEvent then
  -- (1.6.0) The player is a tracked health unit now too: the
  -- emergency consumable alerts are driven by UNIT_HEALTH(player).
  healthFiltered = pcall(ev.RegisterUnitEvent, ev,
    "UNIT_HEALTH", "player", "pet")
end
if not healthFiltered then ev:RegisterEvent("UNIT_HEALTH") end
local powerFiltered = false
if ev.RegisterUnitEvent then
  -- (1.6.1) The mana emergency alert is driven by the player's
  -- power events, same filtered-registration shape as health.
  -- Any power-type change on the player rebuilds (Rebuild reads
  -- the cached emergency state; the ticker stays read-only).
  powerFiltered = true
  for _, e in ipairs({ "UNIT_POWER_UPDATE", "UNIT_MAXPOWER" }) do
    if not pcall(ev.RegisterUnitEvent, ev, e, "player") then
      powerFiltered = false
      break
    end
  end
end
if not powerFiltered then
  ev:RegisterEvent("UNIT_POWER_UPDATE")
  ev:RegisterEvent("UNIT_MAXPOWER")
end
ev:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
  if event == "PLAYER_LOGIN" then
    CharDB(); GlobalDB(); MakeDisplay()
    -- (1.2.2) No load line, no update line: both chat
    -- lines are deleted (Jason's ruling, 2026-12-21).
    -- The version mark still advances silently.
    BRM.CheckVersionNote()
    -- (SOP section 27) One gold line in T staging only;
    -- publish identity never prints it.
    if BRM.IsTestBuild and BRM.IsTestBuild()
       and DEFAULT_CHAT_FRAME then
      DEFAULT_CHAT_FRAME:AddMessage(
        "|cffffd200TEST BUILD RUNNING: IRS "
        .. BRM.VERSION .. "|r")
    end
    ticker:SetScript("OnUpdate", function(_, elapsed)
      tickAcc = tickAcc + elapsed
      if tickAcc >= 1 then
        tickAcc = 0
        -- (1.6.3, Fault 1) Never sit on a stale snapshot out of
        -- combat: re-read the player's auras, then rebuild.
        if not InCombatLockdown() then RefreshPlayerAuras() end
        Rebuild()
        -- (1.2.1) Deferred food re-scan (see
        -- UnclassifiedFoodCandidate): the item details have
        -- had time to land, so re-read the food slices and
        -- rebuild — the Well Fed slot arms the food it could
        -- not see at login.
        if foodRetryStage > 0 and GetTime() >= foodRetryAt then
          RefreshFood()
          RefreshPetFood()
          Rebuild()
          if foodRetryStage == 1 and UnclassifiedFoodCandidate() then
            foodRetryStage = 2
            foodRetryAt = GetTime() + 7
          else
            foodRetryStage = 0
          end
        end
      end
    end)
    FullEvaluate()
    -- (1.2.1) Arm the deferred food re-scan when the login
    -- scan came up empty against unclassified food candidates
    -- (the first-open cold read). A warm login arms nothing.
    if UnclassifiedFoodCandidate() then
      foodRetryStage = 1
      foodRetryAt = GetTime() + 3
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    -- Combat over: aura reads are reliable again — rescan the slices
    -- combat may have hidden, then rebuild (and flush deferred casts).
    RefreshPlayerAuras()
    RefreshParty()
    RefreshWeapon("main")
    RefreshWeapon("off")
    -- (1.6.0) Re-read the bag slices too, so the emergency and
    -- Well Fed slots RE-ARM with whatever the bags hold now —
    -- this is where a mid-combat bag change takes effect.
    RefreshEmergency()
    RefreshFood()
    RefreshUseItems()
    RefreshStones()
    RefreshSoulstone()
    RefreshPetFood()
    -- (1.6.39) A bar drag stopped by combat start finishes
    -- its stop here, now that the call is legal again.
    if BRM.FlushBarDragStop then BRM.FlushBarDragStop() end
    Rebuild()
    if castDirty then castDirty = false; BRM.RefreshDisplay() end
  elseif event == "PLAYER_REGEN_DISABLED" then
    RefreshPlayerAuras()
    RefreshParty()
    Rebuild()
  elseif event == "UNIT_AURA" then
    local unit = arg1
    if type(unit) ~= "string" or IsSecret(unit)
       or not TrackedAuraUnit(unit) then
      return -- not a unit we track: no scan, no rebuild (R2)
    end
    if unit == "player" then
      RefreshPlayerAuras()
      RefreshParty() -- the party scan includes the player (Soulstone)
      Rebuild()
      if BRM.OnAuraEvent then BRM.OnAuraEvent(event, unit) end
    elseif unit == "pet" then
      Rebuild() -- pet presence itself is read live in Rebuild
    else
      RefreshParty()
      Rebuild()
    end
  elseif event == "GROUP_ROSTER_UPDATE" then
    Engine.partyCache = {} -- unit tokens may mean different people now
    Engine.partyResult = {}
    RefreshParty()
    Rebuild()
  elseif event == "BAG_UPDATE_DELAYED" then
    RefreshItems()
    -- (1.6.0) The emergency best-item and the Well Fed food list
    -- are bag slices too: a drunk potion, a looted healthstone or
    -- a eaten meal all land here. (In combat this only refreshes
    -- the DISPLAYED choice — the armed click target is written
    -- by Rebuild/ConfigureCast out of combat, as always.)
    RefreshEmergency()
    RefreshFood()
    RefreshUseItems()
    RefreshStones()
    RefreshSoulstone()
    -- (1.6.11) The pet-food suggestion is a bag slice too: a
    -- looted haunch or a fed stack changes what Feed Pet
    -- should name.
    RefreshPetFood()
    -- Applying a stone/oil/poison consumes it from the bags, so a bag
    -- change doubles as the weapon-application signal.
    RefreshWeapon("main")
    RefreshWeapon("off")
    Rebuild()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    -- (1.6.35) An item's details just finished loading. When it
    -- is a food candidate whose tooltip scan has not landed
    -- yet, re-run the food slices: a cold login read heals
    -- itself here instead of lasting the whole session.
    if type(arg1) == "number" and not IsSecret(arg1)
       and Engine.foodTier[arg1] == nil
       and IsFoodItem(arg1) then
      RefreshFood()
      RefreshPetFood()
      Rebuild()
    end
  elseif event == "UNIT_PET" then
    -- (1.6.11) A new pet may eat differently: re-resolve the
    -- Feed Pet suggestion against the new pet's diet.
    RefreshPetFood()
    Rebuild()
  elseif event == "UNIT_HEALTH" then
    if not IsSecret(arg1) and arg1 == "player" then
      Rebuild() -- emergency thresholds read player health live (1.6.0)
    elseif not IsSecret(arg1) and arg1 == "pet" then
      Rebuild() -- pet death lands here
    end
  elseif event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
    if not IsSecret(arg1) and arg1 == "player" then
      Rebuild() -- mana thresholds read player power live (1.6.1)
    end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    RefreshWeapon("main")
    RefreshWeapon("off")
    Rebuild()
  elseif event == "UNIT_INVENTORY_CHANGED" then
    if not IsSecret(arg1) and arg1 == "player" then
      RefreshWeapon("main")
      RefreshWeapon("off")
      Rebuild()
    end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if not IsSecret(arg1) and arg1 == "player" then
      -- (1.6.47) A finished demon summon is remembered for
      -- the pet slot's re-summon click (the event's spell
      -- arguments are arg2 = castGUID, arg3 = spellID; the
      -- recorder validates every one of them and fails
      -- closed on anything unreadable).
      BRM.RecordPetSummon(arg1, arg2, arg3)
      -- A finished cast is how imbues land (and poison/oil
      -- applications with a cast): re-read the weapon slots.
      RefreshWeapon("main")
      RefreshWeapon("off")
      Rebuild()
    end
  end
end)

-- -------------------------------------------------------------- slash ----

SLASH_IDEALREMINDERSYSTEM1 = "/irs"
SLASH_IDEALREMINDERSYSTEM2 = "/brm"
SlashCmdList.IDEALREMINDERSYSTEM = function(msg)
  msg = (msg or ""):lower()
  if msg == "test" then
    BRM.TestMode()
  elseif msg == "lock" or msg == "unlock" then
    BRM.Print("no lock anymore — right-click and drag the reminder " ..
      "bar to move it.")
  else
    if BRM.ToggleOptions then BRM.ToggleOptions() end
  end
end
