# Ideal Reminder System

**Status:** 1.2.2 — current version, for WoW Forever 1.60.1. Live on [CurseForge](https://www.curseforge.com/wow/addons/ideal-reminder-system) · [Wago](https://addons.wago.io/addons/ideal-reminder-system) · [WoWInterface](https://www.wowinterface.com/downloads/info27402-IdealReminderSystem.html).

**The addon that audits your reminders.**

Lightweight and designed specifically for WoW Forever — not a port — IRS works out of the box on sensible defaults: install it, log in, and your class's reminders are already on. And if you like to dabble, everything is adjustable — warning times, counts, modes, sound, pulse.

## Description

### What it does

One clickable icon appears only when a buff, weapon enchant, supply, or pet is missing or running low — and the rest of the time you never see it. No setup, no libraries, no dependencies: on login the addon detects your class and switches on that class's reminders. When everything is covered, there is nothing on your screen at all. You stop forgetting the things that get you killed, and your screen stays clean while you remember them.

### Features

- **Class buffs** — Battle Shout, Mage armors, Demon Skin/Armor, Power Word: Fortitude, Mark of the Wild, and the rest of your class set, each with an adjustable warning time, so you see a buff running out before it drops, not after.
- **Weapon enchants** — a main-hand (and off-hand) temporary enchant that has dropped or is about to, so the stone or sharpening you applied an hour ago doesn't quietly expire mid-run.
- **Supplies** — reagent and consumable counts that fall below the number you set: candles, seeds, ankhs, runes, powder, shards, stones. You find out you're low at the vendor, not in the dungeon.
- **Warlock** — Soulstone tracked on whoever holds it in your party (the icon names the holder and the time left), Healthstone ranks, Soul Shards with an optional trim-to-cap (click the icon to shed one excess shard per click), and a pet reminder — so the stone, the shards, and the demon are never the thing you forgot.
- **Hunter** — a Feed Pet reminder that wakes when your pet's happiness drops, names the mood, and suggests a food from your bags your pet will eat.
- **Emergency consumables** — when your health (or mana) crosses a threshold you set, an icon offers your best potion or Healthstone from your bags, cooldown swipe included. One click, the right bottle, no bag-diving while something eats you.
- **Everyday things** — Well Fed, Camp Benefits, and the Cozy Sleeping Bag (Well Rested), all clickable, so the small comforts don't get skipped.
- **Cooldown watch** — put a use-effect item (a trinket, say) in CD mode and its icon appears the moment its cooldown finishes, so a ready use never sits forgotten.

### How it works

- Icons appear **only** when a reminder fires. Left-click an icon to cast or use what it offers; right-click-drag moves the bar; Shift+right-click opens the options.
- A sound and a gentle pulse on missing icons are on by default — a reminder you don't notice is no reminder — and both can be switched off in Settings.
- Reminders know when you can't have the thing yet: presets stay silent until you reach the level or learn the spell they belong to.
- The Reminders tab shows every reminder with a plain-language explanation and a live status word. Warning times, counts, and modes are adjustable per row.
- **Adding your own — no IDs, ever.** Shift+Alt+click a buff on you, a spell in your spellbook, or an item in your bags (stock bags, Bagnon, and the character sheet all work) to track it immediately. Or open the options and use Add Buff / Add Item: pick from what's on you, what's in your bags, learn the next buff you cast or receive, or type a name — typed names are checked before anything is saved.
- Item reminders count three ways: **Low** (warn below a number), **Goal** (alert once when you reach a number), and **CD** (cooldown watch).
- **Buffs from gear:** if a buff comes from an item instead of a spell, click **Link item** on its row in the Reminders tab, then Shift+Alt+click the item in your bags or character window — order matters, Link item first. From then on the reminder's icon uses the item for you, like a trinket.
- Commands: `/irs` opens the options panel; `/irs test` shows all enabled reminders for 10 seconds.
- If you run Titan Panel, a pocketwatch status light shows on the bar ("IRS: all quiet", or "IRS:" and the count when reminders are active); clicking it opens the options. Titan is never required, and a minimap button (pocketwatch) is always available if you prefer it.

**Honest limitations (client rules, not bugs).** Forever hides buff details from addons during combat. An unreadable scan is treated as "unknown", never as a false "missing" — a buff that drops mid-fight is picked up when combat ends, and an icon that first appears mid-combat becomes clickable after combat. The client reports that a weapon *has* a temporary enchant, not *which* one — the weapon reminder says "weapon enchant". A Soulstone holder who is out of range keeps the last expiry seen; the addon can only watch your group.

Unzip into your WoW Forever `Interface/AddOns/` folder (the `_forever_` client) so the `IdealReminderSystem` folder sits in AddOns, and enable it on the character screen. If you install with an addon manager, make sure you take the **Forever** file for game version **1.60.1**.

## The Ideal Family

More from the same author: [IdealThaxtin on CurseForge](https://www.curseforge.com/members/IdealThaxtin).

- **Ideal Dungeon Level Explorer (IDLE)** — dungeon timing at a glance: the level you can pick up ALL of a dungeon's quests, and the level you can realistically complete them all. Opens from its minimap button (the Dungeon Finder eye).
- **Ideal Monster Observation Bank (IMOB)** — Quietly learns the truth about WoW Forever mobs — what they cast, what they drop, and whether they run — from real fights, and banks it for your tooltips.
- **Ideal Gold Overview, Live Display (IGOLD)** — Your gold, day by day: today's net, yesterday, this week and this month, every character's balance and the all-characters total.
- **Ideal One-Click Purveyor, Evaluator & Net (IOPEN)** — Shows whether the profession items in your bags are worth more disenchanted or sold — labelled prices on every bag tooltip, and one click to process them.

## Bug Report Template

Reporting a problem? Copy this and fill it in — and post it in CurseForge Comments:
Version:
What happened:
What you expected instead:
Screenshot or error text, if you have it:
Class & level:
Reminder: (name from the Reminders list)
