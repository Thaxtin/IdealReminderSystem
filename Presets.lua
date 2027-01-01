-- Ideal Reminder System — preset data (original compilation of game facts:
-- buff/aura/item names are game data, matched by name so all ranks count).
-- Loaded before Core.lua; exposes BRM.Presets as a flat list.
-- Entry fields:
--   key      unique id (used for per-character overrides)
--   class    "ALL" or a class token ("WARLOCK", ...) — auto-loaded by class
--   kind     "buff" | "weapon" | "item" | "partybuff" | "pet" |
--            "emergency" (1.6.0: health-%-driven consumable alert;
--            items is a best-first LADDER, not a summed count list) |
--            "petfeed" (1.6.11: Hunter pet-happiness watcher —
--            a state, not a timer; see hun_feed below)
--   label    text shown in options / under party icons
--   names    aura names that satisfy a buff/partybuff reminder (any one)
--   items    item IDs summed for an item reminder;  min = the count used
--            by the reminder's mode: "low" (default) warns below it,
--            "goal" alerts when the count reaches it
--   hand     "main" | "off" for weapon reminders
--   warn     default seconds-before-expiry warning (buff/weapon kinds)
--   default  false = ships off, user can enable
--   castList spells tried in order for click-to-cast; first known one wins.
--            If a preset has castList and NONE are known, the reminder
--            stays inactive (never nags for a spell you can't cast yet).
--   requiresSpell  reminder inactive unless this spell is known (talents)
--   level    reminder inactive below this character level
--   trackAfterSeen only start reporting "missing" after the buff has been
--            seen this session. (No preset uses this since 1.6.3:
--            the Sleeping Bag moved to the requiresItem gate below;
--            the engine still honours the flag where it appears.)
--   iconMatch      also accept any aura sharing the recorded icon (Well Fed)
--   spells   (1.4.1) spell IDs for this buff, lowest rank first (IDs
--            from Dyre's Buff Reminders' Forever data). On Forever a
--            spell-NAME lookup only resolves spells in your own
--            spellbook, which is why 1.4.0's icons/casts failed; IDs
--            resolve against the whole spell database. The highest
--            KNOWN id drives click-to-cast (for presets that have a
--            castList) and the known-gate; the highest id's texture
--            is the row/display icon.
--   iconSpell (1.4.1) a single spell ID whose icon represents the
--            reminder, for auras that are not castable spells (the
--            Soulstone aura, spell 20707).
--   iconItem (1.4.2) an item ID whose icon represents the reminder,
--            checked BEFORE any learned aura icon: the Sleeping Bag
--            reminder is about the Cozy Sleeping Bag item (211527),
--            not whatever icon the Well Rested aura itself carries
--            (Jason's 1.4.1 test showed a white mug).
--   threshold (1.6.0, emergency kind) resource % at/below which
--            the alert fires; user-editable per character
--            (override key "threshold"), default 30.
--   resource (1.6.1, emergency kind) "mana" = driven by mana %
--            (UnitPower type 0) and only effective on mana users;
--            absent = driven by health %.
--   pinFood  (1.6.0, Well Fed only, override-only — never set here)
--            an item ID the user pinned in the Reminders "Food:"
--            menu; the Well Fed click eats it instead of Auto.
--   useItem  (1.6.2) for a buff preset: the item that grants the
--            buff — one item ID, or a best-first ladder of IDs.
--            While the alert fires and the item is carried, the
--            bar slot is armed with it (out of combat, under the
--            same Engine.armedItem rules as Well Fed/emergency
--            slots) and a click USES it. Spell resolution keeps
--            precedence where a preset has both.
--   useItemWhat (1.6.2) display name for useItem, used by the
--            slot tooltip ("Click to use <name>", and "<name>
--            not in bags" while the item is not carried).
--   requiresItem (1.6.3) for a buff preset: the reminder applies
--            only while this item is in the bags (read from the
--            useItem cache — the granting item doubles as the
--            enabler). The Sleeping Bag: no bag carried, no nag
--            ever; bag carried, a normal buff reminder from
--            login. Camp Benefits deliberately does NOT set it:
--            it alerts regardless of kit carriage.
--   cast     (1.6.44) a spell the slot's click casts when no
--            castList/spells resolution produced one — the
--            conjures: war_healthstone (item kind) and
--            war_soulstone (partybuff kind) create their
--            tracked thing on click. A conjure arms NO unit
--            attribute: it targets nothing.
--   stones   (1.6.44, war_weapon only) the weapon-stone apply
--            flow: a list of { create = <spell name> } in
--            preference order. The slot's click uses a carried
--            stone (found by name in the bags); with none
--            carried it casts the create spell when `summon`
--            allows. (1.6.46: the click no longer opens the
--            character window — the addon opening it tainted
--            Blizzard's status-text code on this client.)
--   summon   (1.6.44) the click-to-summon tick's preset
--            default (per-character override key "summon");
--            war_weapon ships it ON.

BRM = BRM or {}
BRM.NAME = "IdealReminderSystem"
BRM.TITLE = "Ideal Reminder System"
BRM.VERSION = "1.5.0"
-- (1.6.47) The what's-new one-liner for THIS build,
-- mirrored at the top of the What's New list. (It was
-- once printed in chat on the first login after an
-- update; that line is deleted — Jason's ruling,
-- 2026-12-21.) Plain sentences, naming the changes and
-- where they live — rewritten every build, never
-- accumulated here (the What's New list carries the
-- recent history).
BRM.WHATSNEW = "New: Food and Drink reminders — at low "
  .. "health or mana, out of combat, the icon shows plain "
  .. "food or drink from your bags, weakest first so "
  .. "looted food gets used up. Buff food is never touched."

BRM.Presets = {
  -- ================= Universal (every class) =================
  { key = "camp", class = "ALL", kind = "buff", label = "Camp Benefits",
    names = { "Camp Benefits" }, warn = 300, iconSpell = 1229741,
    -- (1.6.2) A camp is placed by USING a Campfire Kit item from
    -- the bags (Forever evidence in Core's RefreshUseItems note):
    -- Expert 279974, Journeyman 279961, Basic 279981, best first.
    useItem = { 279974, 279961, 279981 }, useItemWhat = "Campfire kit" },
  { key = "wellrested", class = "ALL", kind = "buff", label = "Sleeping Bag (Well Rested)",
    names = { "Well Rested", "Well-Rested" }, warn = 300, minStacks = 3,
    -- (1.6.3) The trackAfterSeen session-silence is replaced by
    -- the carried-bag gate (Rose's decision on Jason's
    -- delegation): silent while no Cozy Sleeping Bag is carried,
    -- a normal buff reminder from login while one is.
    requiresItem = 211527, iconItem = 211527,
    useItem = 211527, useItemWhat = "Cozy Sleeping Bag" },
  { key = "wellfed", class = "ALL", kind = "buff", label = "Well Fed",
    names = { "Well Fed" }, warn = 120, iconMatch = true,
    iconSpell = 19708 },
  { key = "weapon_any", class = "ALL", kind = "weapon", hand = "main",
    label = "Weapon Enchant (stone/oil, any)", warn = 120, default = false },
  -- Emergency consumables (1.6.0, Jason's idea): health-%-driven,
  -- NOT aura-driven. The bar slot appears when health falls to the
  -- threshold while the consumable is carried; a click drinks/uses
  -- the highest rank in the bags. `items` here is a best-first
  -- LADDER (first entry with a count > 0 wins), not a sum list.
  { key = "emg_potion", class = "ALL", kind = "emergency",
    label = "Emergency: Healing Potion", threshold = 30, default = false,
    -- Healing potions, best first. Forever moved this line from
    -- Alchemy to First Aid under NEW item IDs (foreverdiff, client
    -- 1.60.1): Major 54196 (1400 hp, lvl 45), Superior 54195 (800,
    -- 35), Greater 54194 (520, 21), Healing 54193 (320, 12),
    -- Lesser 54192 (160, 3), Minor 54191 (80, 1). Each Forever ID
    -- is paired with its Classic-era ID for the same rank (13446 /
    -- 3928 / 1710 / 929 / 858 / 118) so a rank counts whichever
    -- vintage of the item is in the bags. Forever's side lines
    -- (Discolored, Perishable, Mender's) are same-tier alternates
    -- or heal-over-time — deliberately not ladder ranks.
    items = { 54196, 13446, 54195, 3928, 54194, 1710, 54193, 929,
              54192, 858, 54191, 118 } },
  { key = "emg_healthstone", class = "ALL", kind = "emergency",
    label = "Emergency: Healthstone", threshold = 30, default = false,
    -- Healthstones, best first — the same ladder the Warlock
    -- Healthstone count preset sums: Major 9421, Greater 5509,
    -- (plain) 5510, Lesser 5511, Minor 5512 (5512/5511/5509
    -- confirmed in Forever records; see war_healthstone below).
    items = { 9421, 5509, 5510, 5511, 5512 } },
  -- (1.6.1) Mana potion ladder — the healing line's Forever move
  -- did NOT happen here: mana potions stayed in Alchemy and kept
  -- their classic item IDs in Forever. Forever only re-filed them
  -- (subclass Consumable -> Potions) and flattened the Use-spell
  -- print to a single value. Evidence: foreverdiff's item page
  -- for Minor Mana Potion lists item 2455 as "changed" in
  -- subclass + Use print only; its Alchemy profession page
  -- (client build 1.60.1.71139) shows the six Forever tooltips —
  -- Minor 160 mana (lvl 5), Lesser 320 (14), Mana 520 (22),
  -- Greater 800 (31), Superior 1200 (41), Major 1800 (49), all
  -- 2 Min Cooldown. Icy Veins Forever DB (client data, "added
  -- 1.60.1.70532"): Major Mana Potion at items/13444 ("On Use
  -- Restore Mana, 2 Min Cooldown", lvl 49); Lesser #3385 and
  -- Mana #3827 in Forever NPC drop/sale tables. Endgame Tools
  -- (Forever client build 1.60.1.71139): Mana Potion "Item ID,
  -- 3827". CareBears.io live Forever profession scans
  -- (2026-11-24): Greater Mana Potion item 6149, Superior Mana
  -- Potion item 13443. So one vintage, best first — no pairing
  -- needed. The PvP Combat Mana Potion is a separate side line,
  -- excluded like the healing side lines above. Mana users only:
  -- GetEffectiveReminders filters this preset out when the
  -- player's power type is not mana (rage/energy/focus
  -- characters never see it, in the list or as an alert).
  { key = "emg_manapotion", class = "ALL", kind = "emergency",
    label = "Emergency: Mana Potion", threshold = 25, default = false,
    resource = "mana",
    items = { 13444, 13443, 6149, 3827, 3385, 2455 } },
  -- (1.5.0) Food/Drink defaults (Thaxtin, 2026-12-31): the
  -- emergency shape, but the item is picked from the bags by
  -- Core's food scan — plain (non-buff) only, conjured first,
  -- weakest sufficient first so looted food/drink gets used
  -- up instead of vendored. Pin a custom item on the row
  -- (Food:/Drink: menu) to override Auto. Out of combat only;
  -- hidden while already eating/drinking.
  { key = "emg_food", class = "ALL", kind = "emergency",
    label = "Food (low health)", threshold = 30, eat = "food", default = false,
    iconItem = 4540 },
  { key = "emg_drink", class = "ALL", kind = "emergency",
    label = "Drink (low mana)", threshold = 25,
    resource = "mana", eat = "drink", iconItem = 159, default = false },

  -- ================= Warrior =================
  { key = "war_battleshout", class = "WARRIOR", kind = "buff", label = "Battle Shout",
    names = { "Battle Shout" }, warn = 30, castList = { "Battle Shout" },
    spells = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 } },

  -- ================= Paladin =================
  { key = "pal_blessing", class = "PALADIN", kind = "buff", label = "Blessing (self)",
    names = { "Blessing of Might", "Blessing of Wisdom", "Blessing of Kings",
              "Blessing of Sanctuary", "Greater Blessing of Might",
              "Greater Blessing of Wisdom", "Greater Blessing of Kings",
              "Greater Blessing of Sanctuary" },
    warn = 120, castList = { "Blessing of Might", "Blessing of Wisdom" } },
  { key = "pal_righteousfury", class = "PALADIN", kind = "buff", label = "Righteous Fury",
    names = { "Righteous Fury" }, warn = 120, castList = { "Righteous Fury" },
    spells = { 25780 } },
  { key = "pal_aura", class = "PALADIN", kind = "buff", label = "Paladin Aura",
    names = { "Devotion Aura", "Retribution Aura", "Concentration Aura",
              "Sanctity Aura", "Fire Resistance Aura", "Frost Resistance Aura",
              "Shadow Resistance Aura" }, warn = 60,
    subShort = "Warns when no Aura is up.",
    requiresSpell = "Devotion Aura" },
  -- Reagents (v1.2.0): item IDs verified against Forever sources
  -- (Icy Veins WoW Forever DB, client 1.60.1) — see DESIGN_NOTES.
  -- Counts are defaults only; every one is user-adjustable, and any
  -- preset can be switched off (e.g. with the Reagent Economy perk).
  { key = "pal_kings", class = "PALADIN", kind = "item", label = "Symbol of Kings",
    items = { 21177 }, min = 5, level = 52 },
  { key = "pal_divinity", class = "PALADIN", kind = "item", label = "Symbol of Divinity",
    items = { 17033 }, min = 1, level = 30 },

  -- ================= Hunter =================
  { key = "hun_aspect", class = "HUNTER", kind = "buff", label = "Aspect",
    names = { "Aspect of the Monkey", "Aspect of the Hawk", "Aspect of the Cheetah",
              "Aspect of the Pack", "Aspect of the Beast", "Aspect of the Wild" },
    warn = 60, subShort = "Warns when no Aspect is up.",
    requiresSpell = "Aspect of the Monkey" },
  { key = "hun_trueshot", class = "HUNTER", kind = "buff", label = "Trueshot Aura",
    names = { "Trueshot Aura" }, warn = 60, requiresSpell = "Trueshot Aura" },
  { key = "hun_pet", class = "HUNTER", kind = "pet", label = "Pet", warn = 60,
    level = 10 },
  -- (1.6.11) Feed Pet (Jason's ask): happiness is a STATE, not
  -- a timer — the Engine's petfeed kind reads GetPetHappiness
  -- and alerts below Happy (Content = pet at 100% damage,
  -- Unhappy = 75%). There is deliberately no warn field:
  -- nothing counts down. castList is both the known-gate
  -- (silent until Feed Pet is trained — level 10, the same
  -- level the pet itself arrives) and the click: a secure
  -- cast BY NAME that raises the feed cursor; the player
  -- picks the food (the slot tooltip names a suggested one,
  -- resolved from the pet's diet and the bags — see Core's
  -- RefreshPetFood). spells carries the classic Feed Pet ID
  -- (1539) for the icon, the same ID-list pattern as the
  -- other presets; the cast itself is always the name.
  { key = "hun_feed", class = "HUNTER", kind = "petfeed", label = "Feed Pet",
    castList = { "Feed Pet" }, spells = { 1539 } },

  -- ================= Rogue =================
  { key = "rog_poison_main", class = "ROGUE", kind = "weapon", hand = "main",
    label = "Poison (main hand)", warn = 120, level = 20 },
  { key = "rog_poison_off", class = "ROGUE", kind = "weapon", hand = "off",
    label = "Poison (off hand)", warn = 120, level = 20 },
  { key = "rog_flashpowder", class = "ROGUE", kind = "item", label = "Flash Powder",
    items = { 5140 }, min = 5, level = 22 },
  { key = "rog_blindingpowder", class = "ROGUE", kind = "item", label = "Blinding Powder",
    items = { 5530 }, min = 3, level = 34 },

  -- ================= Priest =================
  { key = "pri_fortitude", class = "PRIEST", kind = "buff", label = "Power Word: Fortitude",
    names = { "Power Word: Fortitude" }, warn = 300,
    castList = { "Power Word: Fortitude" },
    spells = { 1243, 1244, 1245, 2791, 10937, 10938 } },
  { key = "pri_innerfire", class = "PRIEST", kind = "buff", label = "Inner Fire",
    names = { "Inner Fire" }, warn = 60, castList = { "Inner Fire" },
    spells = { 588, 7128, 602, 1006, 10951, 10952 } },
  { key = "pri_spirit", class = "PRIEST", kind = "buff", label = "Divine Spirit",
    names = { "Divine Spirit" }, warn = 300, requiresSpell = "Divine Spirit",
    castList = { "Divine Spirit" },
    spells = { 14752, 14818, 14819, 27841 } },
  { key = "pri_shadowprot", class = "PRIEST", kind = "buff", label = "Shadow Protection",
    names = { "Shadow Protection" }, warn = 120, default = false,
    castList = { "Shadow Protection" },
    spells = { 976, 10957, 10958 } },
  { key = "pri_holycandle", class = "PRIEST", kind = "item", label = "Holy Candle",
    -- (1.6.39) Gate CORRECTED. The 1.6.34 gate rested on a
    -- wrong reagent mapping: Prayer of Healing has NO reagent
    -- at any rank. The Holy Candle's first use is Prayer of
    -- Fortitude Rank 1 at level 48 (Forever Mastery client
    -- data + ConquestCapped, 2026-12-04 sweep). A LEVEL gate,
    -- not a spell-name gate: the levels are the confirmed
    -- fact, and a level gate cannot silently die on an
    -- unverified spell name.
    items = { 17028 }, min = 5, level = 48 },
  { key = "pri_sacredcandle", class = "PRIEST", kind = "item", label = "Sacred Candle",
    -- (1.6.39) Gate CORRECTED, same sweep: the Sacred
    -- Candle's first use is Prayer of Shadow Protection at
    -- level 56 — not Prayer of Fortitude (48), as 1.6.34
    -- shipped it. Level gate, per the Holy Candle note.
    items = { 17029 }, min = 5, level = 56 },

  -- ================= Shaman =================
  { key = "sha_shield", class = "SHAMAN", kind = "buff", label = "Elemental Shield",
    names = { "Lightning Shield", "Water Shield", "Earth Shield" }, warn = 60,
    castList = { "Lightning Shield", "Water Shield" } },
  { key = "sha_imbue", class = "SHAMAN", kind = "weapon", hand = "main",
    label = "Weapon Imbue", warn = 120 },
  { key = "sha_ankh", class = "SHAMAN", kind = "item", label = "Ankh",
    items = { 17030 }, min = 2, level = 30 },

  -- ================= Mage =================
  { key = "mag_armor", class = "MAGE", kind = "buff", label = "Mage Armor",
    names = { "Frost Armor", "Ice Armor", "Mage Armor" }, warn = 120,
    castList = { "Mage Armor", "Ice Armor", "Frost Armor" },
    spells = { 168, 7300, 7301, 7302, 7320, 10219, 10220, 6117, 22782,
               22783, 27124, 27125, 30482 } },
  { key = "mag_intellect", class = "MAGE", kind = "buff", label = "Arcane Intellect",
    names = { "Arcane Intellect", "Arcane Brilliance" }, warn = 300,
    castList = { "Arcane Intellect" },
    spells = { 1459, 1460, 1461, 10156, 10157 } },
  { key = "mag_dampen", class = "MAGE", kind = "buff", label = "Dampen / Amplify Magic",
    names = { "Dampen Magic", "Amplify Magic" }, warn = 120, default = false,
    castList = { "Dampen Magic", "Amplify Magic" },
    spells = { 604, 8450, 8451, 10173, 10174, 1008, 8455, 10169, 10170 } },
  { key = "mag_managem", class = "MAGE", kind = "item", label = "Mana Gem",
    -- Agate 5514, Jade 5513, Citrine 8007, Ruby 8008 (Forever-verified).
    -- castList here is purely the known-gate: silent until the mage
    -- learns any Conjure Mana spell, then warns while no gem of any
    -- rank is carried. Click-to-cast ignores castList for item
    -- reminders, so no cast behaviour is attached.
    items = { 5514, 5513, 8007, 8008 }, min = 1,
    castList = { "Conjure Mana Agate", "Conjure Mana Jade",
                 "Conjure Mana Citrine", "Conjure Mana Ruby" } },
  { key = "mag_arcanepowder", class = "MAGE", kind = "item", label = "Arcane Powder",
    -- (1.6.34) Learn-gate: Arcane Powder is Arcane Brilliance's
    -- reagent (the group Arcane Intellect, a high-level spell)
    -- — buyable early, unusable until the spell is known, so
    -- silent until then like the runes below.
    items = { 17020 }, min = 5, requiresSpell = "Arcane Brilliance" },
  { key = "mag_teleportrune", class = "MAGE", kind = "item", label = "Rune of Teleportation",
    -- (1.6.34) Learn-gate, the Mana Gem pattern: castList here
    -- is purely the known-gate (item reminders never cast from
    -- it). Every Teleport consumes one of these runes; Forever
    -- teaches the first city teleports at level 20 (Darnassus /
    -- Thunder Bluff at 30, and Teleport: Dalaran is new at
    -- 50), so the reminder wakes the moment ANY teleport is
    -- learned, whichever faction teaches it.
    items = { 17031 }, min = 5,
    castList = { "Teleport: Stormwind", "Teleport: Ironforge",
                 "Teleport: Darnassus", "Teleport: Orgrimmar",
                 "Teleport: Undercity", "Teleport: Thunder Bluff",
                 "Teleport: Dalaran" } },
  { key = "mag_portalrune", class = "MAGE", kind = "item", label = "Rune of Portals",
    -- (1.6.34) Learn-gate, same pattern: every Portal consumes
    -- one of these runes; Forever teaches the first portals at
    -- level 40 (Darnassus / Thunder Bluff at 50).
    items = { 17032 }, min = 5,
    castList = { "Portal: Stormwind", "Portal: Ironforge",
                 "Portal: Darnassus", "Portal: Orgrimmar",
                 "Portal: Undercity", "Portal: Thunder Bluff" } },

  -- ================= Warlock =================
  { key = "war_armor", class = "WARLOCK", kind = "buff", label = "Demon Skin / Armor",
    names = { "Demon Skin", "Demon Armor", "Fel Armor" }, warn = 120,
    castList = { "Fel Armor", "Demon Armor", "Demon Skin" },
    spells = { 687, 696, 706, 1086, 11733, 11734, 11735 } },
  { key = "war_soulstone", class = "WARLOCK", kind = "partybuff", label = "Soulstone",
    names = { "Soulstone Resurrection" }, warn = 300, iconSpell = 20707,
    -- (1.6.47) The buff's OWN spell IDs, one per stone rank
    -- (Forever peer data: LibClassicDurations lists exactly
    -- these five as the Soulstone Resurrection buff, 1800s).
    -- They ride their own field, NOT `spells`: `spells` also
    -- feeds cast resolution and the icon walk, and these IDs
    -- are not castable. RemIDSet folds auraIds into the
    -- match set, so coverage reads by ID even when the
    -- aura's reported name does not match `names` — Thaxtin's
    -- live case, 2026-12-19 (buff up on him, slot still
    -- offering; the name path alone read him as missing).
    auraIds = { 20707, 20762, 20763, 20764, 20765 },
    -- (1.6.33) Learn-gate: silent until Create Soulstone is known
    -- (Forever: one spell, five ranks, from level 18). Ungated,
    -- this nagged from level 1 — John's level 8 report.
    requiresSpell = "Create Soulstone",
    -- (1.6.47) The carried stone (Thaxtin, live, 2026-12-19):
    -- a stone in the bags does NOT soften the state — the
    -- buff is the satisfaction, as a carried Spellstone is
    -- not a weapon enchant (his model, settled the same day,
    -- replacing the morning's green "ready" half-state). The
    -- state stays "missing"; the carried stone only picks
    -- the click — solo it uses the stone on the player,
    -- grouped the slot stays inert (Core's RefreshSoulstone
    -- + the Rebuild/ConfigureCast war_soulstone branches).
    -- (1.6.44) Click-to-create: the slot's click conjures a
    -- fresh stone (ConfigureCast's rem.cast path). The create
    -- spell's IDs are deliberately NOT in the match set —
    -- they are not the aura's; the name cast lands the top
    -- rank by the client's own multi-rank rule.
    cast = "Create Soulstone" },
  { key = "war_weapon", class = "WARLOCK", kind = "weapon", hand = "main",
    -- (1.6.33) Label leads with the stones themselves: as "Weapon
    -- Enchant (Firestone/Spellstone)" John could not find this row
    -- in the list to uncheck it. Level gate: Create Firestone's
    -- first rank is level 28 in Forever (data below).
    label = "Firestone / Spellstone", warn = 120, level = 28,
    -- Icon data (1.4.3): Create Firestone ranks in Forever — 6366
    -- (Rank 1, lvl 28), 17951 (R2, 36), 17952 (R3, 46), 17953
    -- (R4, 56) — per the Icy Veins Forever database trainer/spell
    -- listings, cross-checked on Wowhead Forever (spell=6366).
    -- Without any icon data this preset's alert fell through to
    -- the question-mark fallback in Jason's 1.4.2 test.
    spells = { 6366, 17951, 17952, 17953 },
    -- (1.6.44) The apply flow (Jason, 2026-12-06): the slot's
    -- click USES a carried stone (1.6.46: the click no longer
    -- opens the character window — see Core's note at the old
    -- OpenCharacterWindow site); with no stone carried it
    -- summons one first when
    -- the row's "summon" tick is on (the tick defaults ON —
    -- the enchant lasts two hours and most warlocks do not
    -- tote a stone around; the trigger stays the ENCHANT,
    -- never the bag). `stones` lists the create spells in
    -- preference order (Firestone first — the default stone);
    -- the stones themselves are found in the bags BY NAME
    -- (Core's RefreshStones), so no stone item IDs are
    -- assumed. Create Spellstone is Forever's shadow mirror
    -- of the Firestone (trainer-verified, Jason's screenshot
    -- 2026-12-06: weapon enchant, Rank 1 at level 36).
    stones = { { create = "Create Firestone" },
               { create = "Create Spellstone" } },
    summon = true },
  { key = "war_healthstone", class = "WARLOCK", kind = "item", label = "Healthstone",
    -- 5512 Minor, 5511 Lesser, 5509 Greater confirmed in Forever records;
    -- 5510 (plain) and 9421 (Major) are Classic-era IDs, included so the
    -- sum covers every rank if Forever uses them — counting an unused ID
    -- simply returns 0.
    -- (1.6.33) Learn-gate: silent until Create Healthstone is known
    -- (Forever: one spell, five ranks, from level 10) — before
    -- that the item cannot exist in the bags at all, and the
    -- reminder only nagged (John's level 8 report).
    -- (1.6.44) Click-to-create: the slot's click casts Create
    -- Healthstone (ConfigureCast's item-kind cast path). The
    -- spells list is the create spell's rank IDs, lowest first
    -- (6201 is the Forever-verified rank; the rest are the
    -- classic rank IDs, included so the resolver picks the
    -- HIGHEST rank known — an ID this client does not have
    -- simply never resolves, and the name cast lands the top
    -- rank regardless).
    items = { 5512, 5511, 5510, 5509, 9421 }, min = 1,
    requiresSpell = "Create Healthstone",
    cast = "Create Healthstone",
    spells = { 6201, 6202, 5699, 11729, 11730 } },
  { key = "war_shards", class = "WARLOCK", kind = "item", label = "Soul Shards",
    -- (1.6.33) Learn-gate: shards come from Drain Soul; silent
    -- until it is known.
    -- (1.6.36) Trim: the one preset that can also act on an
    -- EXCESS. canTrim marks the capability; the per-character
    -- trim toggle itself defaults OFF (ov.trim) — the row
    -- shows a "trim" tick and a max box (default 20). The
    -- client only lets a real click delete (DeleteCursorItem
    -- is protected; Jason's probe, 2026-11-29), so the bar
    -- slot becomes the delete button while over the cap —
    -- the shape every shipping Forever shard addon uses.
    items = { 6265 }, min = 3, requiresSpell = "Drain Soul",
    canTrim = true, max = 20 },
  { key = "war_infernalstone", class = "WARLOCK", kind = "item", label = "Infernal Stone",
    -- (1.6.33) Learn-gate: the stone is the Infernal
    -- summon's reagent. (1.3.0) Both spell names listed:
    -- Forever sources call it "Inferno", Thaxtin holds
    -- "Summon Infernal" — knowing either opens the gate.
    items = { 5565 }, min = 1,
    requiresSpell = { "Inferno", "Summon Infernal" } },
  { key = "war_figurine", class = "WARLOCK", kind = "item", label = "Demonic Figurine",
    -- (1.6.33) Learn-gate: the figurine is Ritual of Doom's reagent.
    items = { 16583 }, min = 1, requiresSpell = "Ritual of Doom" },
  -- (1.6.47) The pet slot's click re-summons the last demon
  -- IRS saw this character summon (CharDB lastPetSpell —
  -- see BRM.RecordPetSummon in Core); until it has seen
  -- one, the slot stays view-only.
  { key = "war_pet", class = "WARLOCK", kind = "pet", label = "Pet (demon)", warn = 60 },

  -- ================= Druid =================
  { key = "dru_motw", class = "DRUID", kind = "buff", label = "Mark of the Wild",
    names = { "Mark of the Wild", "Gift of the Wild" }, warn = 300,
    castList = { "Mark of the Wild" },
    spells = { 1126, 5232, 6756, 5234, 8907, 9884, 9885 } },
  { key = "dru_thorns", class = "DRUID", kind = "buff", label = "Thorns",
    names = { "Thorns" }, warn = 120, castList = { "Thorns" },
    spells = { 467, 782, 1075, 8914, 9756, 9910 } },
  { key = "dru_omen", class = "DRUID", kind = "buff", label = "Omen of Clarity",
    names = { "Omen of Clarity" }, warn = 120, requiresSpell = "Omen of Clarity",
    castList = { "Omen of Clarity" } },
  -- Rebirth seeds, best-rank tracking within the item model: each
  -- rank's preset counts its own seed plus every higher-rank seed, and
  -- is level-gated to that rank's learn level (Forever: Rebirth ranks
  -- at 20/30/40/50/60). Net effect: you are only ever warned about the
  -- seed for the highest Rebirth rank you know — carrying your best
  -- seed satisfies every lower preset.
  { key = "dru_seed_maple", class = "DRUID", kind = "item", label = "Rebirth Seed (Maple)",
    items = { 17034, 17035, 17036, 17037, 17038 }, min = 1, level = 20 },
  { key = "dru_seed_stranglethorn", class = "DRUID", kind = "item",
    label = "Rebirth Seed (Stranglethorn)",
    items = { 17035, 17036, 17037, 17038 }, min = 1, level = 30 },
  { key = "dru_seed_ashwood", class = "DRUID", kind = "item", label = "Rebirth Seed (Ashwood)",
    items = { 17036, 17037, 17038 }, min = 1, level = 40 },
  { key = "dru_seed_hornbeam", class = "DRUID", kind = "item", label = "Rebirth Seed (Hornbeam)",
    items = { 17037, 17038 }, min = 1, level = 50 },
  { key = "dru_seed_ironwood", class = "DRUID", kind = "item", label = "Rebirth Seed (Ironwood)",
    items = { 17038 }, min = 1, level = 60 },
  { key = "dru_berries", class = "DRUID", kind = "item", label = "Wild Berries",
    items = { 17021 }, min = 5 },
  { key = "dru_thornroot", class = "DRUID", kind = "item", label = "Wild Thornroot",
    items = { 17026 }, min = 5 },
}
