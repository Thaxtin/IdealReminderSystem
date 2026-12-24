# Ideal Reminder System

**Status:** 1.2.1 — current build, for WoW Forever 1.60.1 (live on CurseForge and Wago).

**Holding pen** — known items waiting on a live in-game check
(nothing here is guessed at or shipped on a guess):
- The Warlock Infernal Stone reminder gates on the spell name
  "Summon Infernal"; Forever's sources call that spell "Inferno".
  Settled 2026-12-13: neither it nor Ritual of Doom is learned
  at any trainer (demon trainer's full 59-grimoire stock and
  the class trainer's 80 services both captured live; neither
  spell appears). Where they come from is an open research
  question; until the live spell name is known, that one
  reminder stays silent.
- The Hunter Feed Pet preset has not yet been exercised live —
  the first Hunter to run it (a guildmate's alt) is its test.
- The Ankh stack size in the research notes is single-sourced;
  one glance at a reagent vendor settles it.

**Ideal Reminder System (IRS) — the addon that audits your reminders.**

Lightweight buff, weapon-enchant, supply and pet reminders for
**WoW Forever** — one clickable icon appears only when something
is missing or running low, and the rest of the time you never
see it. No libraries, no dependencies. MIT License — Copyright
(c) 2026 Thaxtin (see `LICENSE`). Release notes: see
`CHANGELOG.md`.

## What it does

- **Zero setup:** on login it detects your class and switches on that
  class's preset reminders — Battle Shout, Mage armors, Demon Skin/Armor,
  Fortitude, Mark of the Wild, and so on — plus the universal set
  (Camp Benefits, Well Fed, Sleeping Bag / Well Rested).
- **Warlock extras:** Soulstone tracked **on whoever holds it** in your
  party — or on you when you're solo (the icon names the holder and
  the time left), a main-hand
  weapon-enchant reminder (Firestone/Spellstone), Healthstone and
  Soul Shard bag counts, and a pet reminder — once IRS has seen
  you summon a demon, clicking the pet reminder re-summons that
  same demon when your pet is gone. Soul Shards can also
  **trim to a cap**: tick "trim" on the Soul Shards row and the bar
  icon deletes one excess shard per click (the game only allows
  deleting inside a real click — one per click, never automatic).
- **Hunter extras (1.6.11):** a **Feed Pet** reminder that watches
  your pet's happiness — quiet while the pet is Happy, it pops up
  when happiness drops (Content, Unhappy), naming the mood and the
  pet's damage modifier. Its tooltip also names a suggested food:
  the lowest-level item in your bags that your pet's diet allows.
  Clicking casts Feed Pet; you click the food, as the game requires.
- **Emergency consumables (1.6.0):** when your health falls to a
  threshold you set (default 30%, each has its own), an icon pops
  up for your best healing potion — and a second one for a
  Healthstone if you carry one. Click to drink/use the highest
  rank in your bags. **(1.6.1)** Mana users get a third one: at
  the mana threshold you set (default 25%) an icon pops up for
  your best mana potion. Healing and mana potions share one
  cooldown in this game, so while it runs both potion icons show
  the cooldown swipe — the option is there, just locked for a
  moment. (The Healthstone's cooldown is separate.) The Well Fed icon is clickable too: it eats
  the best food in your bags, or a food you pin with the
  **Food:** menu on its Reminders row. **(1.6.2)** Auto classifies
  Food & Drink items by their own tooltip text — foods that grant
  Well Fed first, then plain health-restoring foods — so drinks
  are never eaten by Auto (a hand-pinned item still wins). The
  Sleeping Bag and Camp Benefits icons are clickable too: they
  use the Cozy Sleeping Bag / a campfire kit from your bags.
- Icons appear only when something is **missing or about to expire**
  (warning time is adjustable per reminder). Move the icon row by
  **right-click-drag**; the position saves when you let go. A sound
  plays when a reminder appears and missing icons pulse — both are
  **on by default** (a reminder you don't notice is no reminder)
  and can be switched off in Settings.
- **Left-click an icon to recast** where possible (see restrictions
  below). Right-click never casts — it drags the bar, and
  **Shift+right-click** on an icon opens the options. Hovering
  an icon shows the reminder's name, its state, what satisfies it,
  and what a click will cast.
- The Reminders tab shows two-line rows with a plain-language
  explanation under each name, a live coloured status word
  (ok / missing / low / expiring / off), and — for buffs with more
  than one castable spell — a **Casts:** button that pins which
  spell a click casts (Auto = highest known rank). A quick-add box
  at the bottom of the tab adds your own buff by name (checked
  before saving, same as Add Buff's Add By Name).
- Settings → Display: horizontal icons or a vertical list with
  names, optional names next to icons, pulsing missing reminders,
  icon size and spacing, hide conditions (combat / resting / flight
  paths / mounted), and a click-to-cast on/off switch.
- A **minimap button** (a pocketwatch icon, drag to move it around
  the minimap edge) opens the options.
- **Titan Panel (optional):** if Titan Panel is installed, a
  pocketwatch status light appears on the bar — "Reminders: all
  quiet", or the count when reminders are active — and clicking it
  opens the options. Titan is never required.

## Adding your own reminders — no IDs, ever

Open `/irs` (or click the minimap button) and use the tabs. The
tab lists scroll (mouse wheel or the slim scrollbar), and the
window itself is resizable — drag its bottom-right corner; the
size is remembered. The panel wears the Ideal house style —
red-brown buttons with gold edges, the active tab underlined
in gold, Settings grouped under Alerts / Display / Behaviour
headers, and a drawn banner plate in Cavaliers of Virtue
colours (royal red and gold) over the IDEAL seal.

0. **Shift+Alt+click (fastest):** Shift+Alt+click a buff icon
   currently on you, a spell in your spellbook, or an item in
   your bags to track it immediately. Both modifiers together,
   so it never collides with other addons' plain-Alt gestures.
1. **Add Buff → "On you now":** a live list of the buffs currently on
   you. Click **Add** next to one. Done — the addon stores the real
   spell itself, so it can never end up as a broken "?" entry.
2. **Add Item → "In your bags":** click **Add** next to an item to
   track its count (see the two count modes below). Use the
   **New: Low / New: Goal** button on that tab to choose which mode
   new items get.
3. **Add Buff → "Learn Next Buff":** click it, then cast or receive the
   buff you want to track. The addon captures it and asks you to
   confirm — handy for buffs that aren't on you right now.
4. **Add Buff → type a name:** a fallback. The name is checked *before*
   saving; if the game doesn't know a spell by that name, nothing is
   saved and you get a plain message saying so.

Every custom reminder can be switched on/off, given its own warning
time, and (for buffs) scoped to **Me** or **Party** — party scope watches
your group members for that buff, like the built-in Soulstone.

### Item reminders count both ways

Each item reminder has a **Low / Goal / CD** mode (cycle it on its
row in the Reminders tab) and a count:

- **Low** — warn when the count falls *below* the number. For stock
  you consume: Healthstones, Soul Shards, potions.
- **Goal** — alert *once* when the count *reaches* the number. For
  farming targets: "tell me when I have 50 wool." The alert stays up
  quietly until the count drops below the target again, which re-arms
  it for the next run.
- **CD** — cooldown watch for use-effect items (trinkets and the
  like): quiet while the item's cooldown runs, with the row counting
  down, and the icon appears the moment it is ready again.

### Buffs that come from an item

Some buffs don't come from a spell you can cast — a piece of gear
gives them to you. The addon can watch for the buff, but it can't
know which item grants it, because the item's own text never names
the buff. Linking is you telling it once.

When you Shift+Alt+click a buff on you to track it, and the buff
isn't a spell you know and it came from you, the addon asks you on
the spot: if the buff comes from an item, Shift+Alt+click that
item and the two are linked. If it isn't from an item, do nothing
— the buff is tracked either way.

Missed the moment, or the item wasn't on you? Link it later
instead:

1. Open `/irs`, Reminders tab, find the buff's row.
2. Click **Link item** on that row. This arms the link — it tells
   the addon "the next item I click is the one that grants this buff."
3. Open your bags or character window and Shift+Alt+click the item.
4. Done. From then on, when the buff is missing, the reminder's icon
   says "Click to use <item>", and clicking it uses the item — like
   a trinket.

Order matters: **Link item first.** If you Shift+Alt+click the item
without arming the link, the addon adds the item as its own reminder
instead — harmless; delete that row and redo it in the right order.
The link is one-time and sticks with the reminder.

## Honest restrictions (client rules, not bugs)

- **Combat:** Forever hides buff details from addons during combat.
  This addon treats an unreadable scan as "unknown" and falls back to
  the last expiry it saw — it will never falsely shout "missing"
  mid-fight, but a buff that drops *during* combat is only picked up
  once combat ends.
- **Broken buff clocks:** Forever sometimes reports a buff that is
  standing on you with a zero/unusable expiry time. Presence wins:
  a buff (or weapon enchant, or a party member's Soulstone) that
  is *there* is treated as covered, never as "expiring 0s".
- **Re-ID'd buffs (1.6.3):** Forever gives some buffs different
  spell IDs than the classic data the presets carry. When a buff
  with the right name and a real timer is standing on you, IRS
  accepts it and remembers its ID for that character, so from
  then on it matches by ID. (A timeless namesake entry — a hidden
  component aura — is still never accepted on name alone.)
- **Click-to-cast:** the game only allows click behaviour to be set up
  out of combat. An icon that first appears mid-combat becomes
  clickable after combat ends.
- **Weapon enchants:** the client reports that your main hand *has* a
  temporary enchant and how long is left — it does not say *which*
  enchant. The reminder therefore says "weapon enchant"; for a Warlock
  who only runs a Firestone/Spellstone, that is the Firestone reminder
  in practice.
- **Soulstone out of sight:** if the holder is out of range, the addon
  keeps the last expiry it saw instead of guessing. It can only watch
  people in your group.
- **Sleeping Bag (Well Rested):** only applies while you actually
  carry a Cozy Sleeping Bag — no bag in your bags, no reminder,
  ever. While you carry one it behaves like any other buff
  reminder from the moment you log in: missing when the buff is
  off, and it warns below 3 stacks. (Before 1.6.3 it instead
  stayed silent until you'd had the buff once each session.)
- **Well Fed:** matched by the "Well Fed" aura (Forever's unified food
  buff) and by its icon; a few Classic-era foods with odd buff names
  may not be caught.

## Commands

- `/irs` — open options (`/brm` still works as an alias)
- `/irs test` — show all enabled reminders for 10 seconds

## Install

Copy the `IdealReminderSystem` folder into your WoW Forever
`Interface/AddOns/` folder (the `_forever_` client's AddOns folder)
and enable it on the character screen.

## Reporting a problem

Reporting a problem? Copy this and fill it in — and post it in CurseForge Comments:
Version:
What happened:
What you expected instead:
Screenshot or error text, if you have it:
Class & level:
Reminder: (name from the Reminders list)
