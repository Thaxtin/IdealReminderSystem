-- Ideal Reminder System — options panel and the custom-reminder add flows.
-- Original code, native frames only (no libraries).
-- Tabs: Reminders | Add Buff | Add Item | Settings | About.
-- Add flows (the heart of the addon):
--   1. "On you now"  — click a buff you currently have to track it.
--   2. "In your bags" — click an item you carry to track its count.
--   3. "Learn next buff" — arm it, gain a buff, confirm tracking it.
--   4. Manual name entry — validated BEFORE saving; an unresolved name
--      is refused with a plain message, never stored broken.
--   5. Shift+Alt+click (1.5.0) — on a buff icon on you, a spellbook
--      spell, or a bag item: track it instantly, through the same
--      add paths as flows 1 and 2.

local BRM = BRM

-- (1.6.47) Secret-guard sweep (the family rule, 2026-12-14): a
-- game value is secret until proven plain, and comparing or
-- storing a secret throws. These early helpers serve the code
-- above the IsSecret local defined further down.
local IsSecretAny = issecretvalue
  and function(v) return issecretvalue(v) == true end
  or function() return false end
local function SafeItemName(id)
  if not (C_Item and C_Item.GetItemNameByID) then return nil end
  local ok, n = pcall(C_Item.GetItemNameByID, id)
  if ok and type(n) == "string" and not IsSecretAny(n) then return n end
  return nil
end

local panel, panelUnderlay, content = nil, nil, {}
local currentTab = "reminders"
-- Tab buttons by name, filled by BuildPanel; ShowTab (which
-- is defined before BuildPanel) marks the active one (1.6.22).
local tabButtons = {}

-- ------------------------------------------------------------ widgets ----

-- (1.6.22) The Ideal house style. The 1.6.15 header gave the
-- panel a custom frame (red banner, gold title, marble, the
-- seal) but every control inside stayed stock Blizzard —
-- Jason: "janky and generic". Now the furniture matches the
-- frame: buttons are deep red-brown with a hairline gold
-- edge and pale-gold text, edit boxes are dark insets with a
-- dimmer gold edge, tabs mark the active one with a gold
-- underline, list rows alternate a whisper of tint, and
-- Settings groups under diamond section headers. Paint, not
-- remodel: no control moved except inside Settings, where
-- the grouping was the point. All of it is backdrop +
-- colour textures — no new files, no libraries.
local HOUSE_EDGE = { 0.85, 0.65, 0.25 }
local function HouseBackdrop(frame, bgR, bgG, bgB, edge)
  frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  frame:SetBackdropColor(bgR, bgG, bgB, 1)
  frame:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
end

local function MakeButton(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w or 80, h or 22)
  HouseBackdrop(b, 0.23, 0.06, 0.05, HOUSE_EDGE)
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fs:SetAllPoints(b)
  fs:SetTextColor(1, 0.87, 0.60)
  b:SetFontString(fs)
  b._label = fs
  local hi = b:CreateTexture()
  hi:SetAllPoints(b)
  hi:SetColorTexture(1, 0.85, 0.4, 0.16)
  b:SetHighlightTexture(hi)
  local pu = b:CreateTexture()
  pu:SetAllPoints(b)
  pu:SetColorTexture(0, 0, 0, 0.28)
  b:SetPushedTexture(pu)
  b:SetText(text or "")
  return b
end

local function MakeCheck(parent, label, x, y, onClick)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  if c.Text then c.Text:SetText(label) end
  c:SetScript("OnClick", function(self) onClick(self:GetChecked()) end)
  return c
end

-- (1.6.22) Edit boxes in the house style: a near-black
-- inset with a dimmer gold hairline (quieter than the
-- buttons — you type in these, you don't admire them).
local function StyleEditBox(e)
  HouseBackdrop(e, 0.04, 0.04, 0.04, { 0.55, 0.42, 0.16 })
  e:SetFontObject("GameFontNormal")
  e:SetTextColor(1, 1, 1)
  e:SetTextInsets(6, 6, 0, 0)
  return e
end

local function MakeEdit(parent, w, x, y)
  local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
  e:SetSize(w or 46, 20)
  e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  return StyleEditBox(e)
end

local function MakeLabel(parent, text, x, y, template)
  local f = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  f:SetText(text)
  return f
end

-- (1.6.22) A Settings-style section header: a small gold
-- diamond (the seal's own motif — a square texture rotated
-- 45°), the title in gold, and a hairline rule running to
-- the right margin.
local function MakeSectionHeader(parent, text, y)
  local d = parent:CreateTexture(nil, "ARTWORK")
  d:SetSize(7, 7)
  d:SetPoint("TOPLEFT", parent, "TOPLEFT", 19, y - 5)
  d:SetColorTexture(HOUSE_EDGE[1], HOUSE_EDGE[2], HOUSE_EDGE[3], 1)
  d:SetRotation(math.pi / 4)
  local f = MakeLabel(parent, text, 32, y, "GameFontNormal")
  f:SetTextColor(1, 0.82, 0.35)
  local rule = parent:CreateTexture(nil, "ARTWORK")
  rule:SetSize(400, 1)
  rule:SetPoint("TOPLEFT", parent, "TOPLEFT", 124, y - 6)
  rule:SetColorTexture(HOUSE_EDGE[1], HOUSE_EDGE[2], HOUSE_EDGE[3],
    0.35)
  return f
end

-- 1.4.0 layout constants: content frames are 564 wide; text and rows
-- live between 16px margins, so the usable inner width is 532. In
-- 1.3.x rows were 540 wide inside that space and every long label was
-- an unbounded one-line FontString, so text ran past the panel's right
-- edge and right-hand row controls were clipped (Jason's first
-- in-game test). Everything below is laid out against INNER_W.
local INNER_W = 532

-- (1.2.0) The family text tiers (SOP §10): body cream for
-- prose a player is meant to READ; landmark gold stays for
-- headings, names and version numbers. Creamify paints a
-- label body cream.
local CREAM = { 0.92, 0.90, 0.84 }
local LANDMARK = { 1, 0.82, 0 }
local function Creamify(fs)
  if fs and fs.SetTextColor then
    fs:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
  end
  return fs
end
local function Landmarkify(fs)
  if fs and fs.SetTextColor then
    fs:SetTextColor(LANDMARK[1], LANDMARK[2], LANDMARK[3])
  end
  return fs
end

-- A label that WRAPS inside the given width instead of running off
-- the panel. All long strings (tab headers, notes, status lines) must
-- go through here.
local function MakeWrappedLabel(parent, text, x, y, w, template)
  local f = parent:CreateFontString(nil, "OVERLAY", template or "GameFontNormal")
  f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
  f:SetWidth(w or INNER_W)
  f:SetWordWrap(true)
  f:SetJustifyH("LEFT")
  f:SetText(text)
  return f
end

-- Scrolling lists (1.5.0, Feature 1): ONE continuous list per
-- tab — mouse wheel plus a slim scrollbar, every row reachable
-- by scrolling. This replaces the 1.4.x PAGED lists outright:
-- the Prev/Next buttons, page offsets, page text, and the Fix G
-- clamp are removed, not patched (Jason asked for scrolling and
-- a resizable window twice; paging a 12-row list was always the
-- workaround, not the design). Rows stay POOLED and light: only
-- the visible window renders, starting at list.scroll (a row
-- offset), and the pool grows lazily to the largest window the
-- current panel size asks for. A re-render NEVER resets
-- list.scroll — the once-a-second status repaint must not yank
-- a scrolled-down user back to the top, and a focused edit box
-- keeps its row (the Fix H focus guard inside the row fill does
-- the rest). Scroll only clamps when the data shrank out from
-- under the offset (e.g. deleting a custom while scrolled down).
local RenderList -- forward declaration: list:SetScroll calls it

local function MakeScrollList(parent, topY, bottomOff, rowHeight)
  local list = { scroll = 0, data = {}, rows = {}, rowHeight = rowHeight,
    fill = nil, visible = 0, parent = parent, topOff = -topY,
    bottomOff = bottomOff }
  local vp = CreateFrame("Frame", nil, parent)
  vp:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, topY)
  vp:SetSize(INNER_W + 12, 200)
  list.viewport = vp
  vp:EnableMouseWheel(true)
  vp:SetScript("OnMouseWheel", function(_, delta)
    list:SetScroll(list.scroll - delta)
  end)
  local bar = CreateFrame("Slider", nil, parent)
  bar:SetOrientation("VERTICAL")
  bar:SetSize(10, 200)
  bar:SetPoint("TOPLEFT", parent, "TOPLEFT", 16 + INNER_W + 4, topY)
  bar:SetMinMaxValues(0, 0)
  bar:SetValueStep(1)
  bar:SetValue(0)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb:SetVertexColor(0.55, 0.48, 0.3)
  thumb:SetSize(10, 36)
  bar:SetThumbTexture(thumb)
  bar:EnableMouseWheel(true)
  bar:SetScript("OnMouseWheel", function(_, delta)
    list:SetScroll(list.scroll - delta)
  end)
  bar:SetScript("OnValueChanged", function(_, value)
    if list._syncBar then return end
    list:SetScroll(math.floor(value + 0.5))
  end)
  list.bar = bar
  function list:SetScroll(n)
    local maxScroll = math.max(0, #self.data - self.visible)
    n = math.max(0, math.min(n, maxScroll))
    if n ~= self.scroll then
      self.scroll = n
      RenderList(self)
    end
  end
  return list
end

-- Page scrolls (1.2.0): a ScrollFrame + child + the family's
-- thin muted-gold scrollbar (the §8 pattern: the bar shows
-- only when the content outgrows the page, and hides when it
-- fits whole). About and What's New ride this — the About
-- carries its scroll under the 2026-12-19 scroll ruling (the
-- canonical content stays whole at the panel's size), and
-- both pages reset to their top on show (ShowTab calls
-- ResetTop). Registered in pageScrolls so LayoutPanel can
-- re-width the child and re-height the bar on a resize.
local pageScrolls = {}
local function MakePageScroll(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  sf:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(INNER_W + 32, 600)
  sf:SetScrollChild(child)
  sf:EnableMouseWheel(true)
  local bar = CreateFrame("Slider", nil, parent)
  bar:SetOrientation("VERTICAL")
  bar:SetSize(10, 200)
  bar:SetPoint("TOPLEFT", parent, "TOPLEFT", INNER_W + 20, -8)
  bar:SetMinMaxValues(0, 0)
  bar:SetValueStep(1)
  bar:SetValue(0)
  local thumb = bar:CreateTexture(nil, "OVERLAY")
  thumb:SetTexture("Interface\\Buttons\\WHITE8X8")
  thumb:SetVertexColor(0.55, 0.48, 0.3)
  thumb:SetSize(10, 36)
  bar:SetThumbTexture(thumb)
  bar:EnableMouseWheel(true)
  local ps = { frame = sf, child = child, bar = bar, parent = parent }
  local function maxScroll()
    local ch = child:GetHeight() or 0
    local vh = sf:GetHeight() or 0
    return math.max(0, ch - vh)
  end
  function ps.Sync()
    local m = maxScroll()
    bar:SetMinMaxValues(0, m)
    if (sf:GetVerticalScroll() or 0) > m then
      sf:SetVerticalScroll(m)
    end
    bar._syncing = true
    bar:SetValue(sf:GetVerticalScroll() or 0)
    bar._syncing = false
    bar:SetShown(m > 0)
  end
  function ps.ResetTop()
    sf:SetVerticalScroll(0)
    bar._syncing = true
    bar:SetValue(0)
    bar._syncing = false
    ps.Sync()
  end
  sf:SetScript("OnMouseWheel", function(_, delta)
    local m = maxScroll()
    local v = (sf:GetVerticalScroll() or 0) - delta * 24
    v = math.max(0, math.min(m, v))
    sf:SetVerticalScroll(v)
    bar._syncing = true
    bar:SetValue(v)
    bar._syncing = false
    bar:SetShown(m > 0)
  end)
  bar:SetScript("OnMouseWheel", function(_, delta)
    local m = maxScroll()
    local v = (sf:GetVerticalScroll() or 0) - delta * 24
    v = math.max(0, math.min(m, v))
    sf:SetVerticalScroll(v)
    bar._syncing = true
    bar:SetValue(v)
    bar._syncing = false
  end)
  bar:SetScript("OnValueChanged", function(_, value)
    if bar._syncing then return end
    sf:SetVerticalScroll(value)
  end)
  pageScrolls[#pageScrolls + 1] = ps
  return ps
end

RenderList = function(list)
  local fill = list.fill
  if not fill then return end
  local vp = list.viewport
  local visible = math.max(1,
    math.floor((vp:GetHeight() or 0) / list.rowHeight))
  list.visible = visible
  local maxScroll = math.max(0, #list.data - visible)
  if list.scroll > maxScroll then list.scroll = maxScroll end
  if list.scroll < 0 then list.scroll = 0 end
  -- Grow the row pool lazily to the visible window.
  while #list.rows < visible do
    local i = #list.rows + 1
    local row = CreateFrame("Frame", nil, vp)
    row:SetPoint("TOPLEFT", vp, "TOPLEFT", 0, -(i - 1) * list.rowHeight)
    row:Hide()
    list.rows[i] = row
  end
  local rowW = (vp:GetWidth() or (INNER_W + 12)) - 12
  for i, row in ipairs(list.rows) do
    local item = list.data[list.scroll + i]
    if item and i <= visible then
      row:SetSize(rowW, list.rowHeight)
      -- (1.6.22) Row rhythm: alternating whisper tint by
      -- DATA index, so a reminder keeps its shade as the
      -- list scrolls. No mouse on the row — the viewport's
      -- wheel handling stays exactly as it was.
      if not row.bg then
        row.bg = row:CreateTexture(nil, "BACKGROUND")
        row.bg:SetAllPoints()
      end
      row.bg:SetColorTexture(1, 1, 1,
        ((list.scroll + i) % 2 == 0) and 0.04 or 0)
      row:Show()
      fill(row, item)
    else
      row:Hide()
    end
  end
  -- Sync the scrollbar without retriggering its own handler.
  list._syncBar = true
  list.bar:SetMinMaxValues(0, maxScroll)
  list.bar:SetValue(list.scroll)
  list._syncBar = false
  list.bar:SetShown(maxScroll > 0)
end

-- ------------------------------------------------------- reminders tab ----

-- Icon for a Reminders-tab row (1.4.0: these rows showed only a
-- checkbox while Add Buff / Add Item rows had icons). Buff rows use
-- Core's shared resolver (BRM.SpellIconFor): 1.4.0's name-only,
-- first-entry lookup fell through to the generic fallback for every
-- buff preset on Forever (1.4.1 Fault 1). Item rows resolve by item
-- ID, weapon rows by their own spell data when they carry any
-- (1.6.33) and the stone texture otherwise — never a question mark.
local FALLBACK_ICON = 136243 -- generic spell icon fileID
local function RowIconFor(rem)
  if rem.icon then return rem.icon end
  if rem.kind == "buff" or rem.kind == "partybuff"
     or rem.kind == "petfeed" then
    local ic = BRM.SpellIconFor and BRM.SpellIconFor(rem)
    if ic then return ic end
  elseif rem.kind == "item" then
    -- (1.6.42) Walk the whole ladder through Core's helper, like
    -- the emergency branch below: a single top-entry probe hits
    -- the same question-mark trap on any ladder whose top ID has
    -- no icon of its own on this client.
    if BRM.ItemIconByID then
      if rem.itemId then
        local icon = BRM.ItemIconByID(rem.itemId)
        if icon then return icon end
      end
      if rem.items then
        for _, id in ipairs(rem.items) do
          local icon = BRM.ItemIconByID(id)
          if icon then return icon end
        end
      end
    end
  elseif rem.kind == "weapon" then
    -- (1.6.33) A weapon preset with spell data of its own (the
    -- Warlock's Firestone / Spellstone) shows THAT spell's icon,
    -- like the bar does — John could not find the Firestone row
    -- wearing the generic sharpening stone. Spell-less weapon
    -- presets (stones/oils, poisons, imbues) fall through
    -- SpellIconFor to the same stone texture as before.
    local ic = BRM.SpellIconFor and BRM.SpellIconFor(rem)
    if ic then return ic end
    return "Interface\\Icons\\INV_Stone_SharpeningStone_01"
  elseif rem.kind == "emergency" then
    -- The ladder's top rank represents the reminder in the list;
    -- the bar slot itself shows the best rank actually carried.
    local ic = BRM.SpellIconFor and BRM.SpellIconFor(rem)
    if ic then return ic end
  elseif rem.kind == "pet" then
    if C_Spell and C_Spell.GetSpellInfo then
      local ok, info = pcall(C_Spell.GetSpellInfo,
        (rem.castList and rem.castList[1]) or "Summon Imp")
      if ok and type(info) == "table"
         and type(info.iconID) == "number"
         and not IsSecretAny(info.iconID) then
        return info.iconID
      end
    end
  end
  return FALLBACK_ICON
end

-- Sub-line for a Reminders row (1.4.1, Fault 6 — the BRF-style
-- two-line row): one plain sentence composed from the reminder's
-- own fields. Buff groups name their alternatives in the preset's
-- terms; counts explain the number on the right; nothing here
-- invents behaviour the reminder does not have.
-- (1.6.21) Every sub must fit ONE line at the width its row
-- actually gets (see the fill): 230 when the Casts pill or
-- Food button shares the line, 404 when it doesn't. At
-- GameFontNormalSmall (~5.5px/char measured from Jason's
-- screenshot) those budgets are ~40 and ~68 characters.
-- Before 1.6.21 this function happily returned 130+ char
-- "Any of:" lists that wrapped through the rows below.
local function SubTextFor(rem)
  if rem.kind == "emergency" then
    -- (1.5.0) Honest note (Thaxtin, 2026-12-31): the game
    -- seals health/mana, so emergency icons remind only —
    -- they cannot be clicked. Say so on the row.
    if rem.eat == "food" then
      return "Reminder only: game won't allow click."
    end
    if rem.eat == "drink" then
      return "Reminder only: game won't allow click."
    end
    if rem.key == "emg_healthstone" then
      return "Reminder only: game seals health, icon can't "
        .. "be clicked."
    end
    if rem.resource == "mana" then
      return "Reminder only: game seals mana, icon can't "
        .. "be clicked."
    end
    return "Reminder only: game seals health, icon can't "
      .. "be clicked."
  end
  if rem.key == "wellfed" then
    -- The Food button sits on this very line and names
    -- itself; the old text explained it at 94 chars and
    -- wrapped through the Weapon Enchant row.
    return "Warns when missing or about to fade."
  end
  if rem.kind == "buff" or rem.kind == "partybuff" then
    if rem.minStacks then
      return "Warns when its stacks fall below " .. rem.minStacks .. "."
    end
    if rem.castList and #rem.castList > 1 then
      -- Pill rows keep the narrow line: list the spells only
      -- when the list itself fits; the pill names the cast
      -- and the bar tooltip carries the full list.
      local s = "Any of: " .. table.concat(rem.castList, ", ")
      if #s <= 40 then return s end
      return "Any of " .. #rem.castList .. " spells counts."
    end
    if rem.names and #rem.names > 1 then
      -- Wide line (no pill): the full list fits up to ~68
      -- chars. Beyond that the preset's own subShort speaks
      -- (Aspect, Paladin Aura); the bar tooltip still lists
      -- every name.
      local s = "Any of: " .. table.concat(rem.names, ", ")
      if #s <= 68 then return s end
      return rem.subShort or "Warns when none of them is up."
    end
    if rem.kind == "partybuff" then
      -- (1.6.47) The Soulstone row tells the same story as
      -- its slot: the buff is what's tracked, and a carried
      -- stone is a state of its own — used on yourself when
      -- solo, shown ready in a group.
      if rem.key == "war_soulstone" then
        -- One line only (the AL1 fit rule): the slot's own
        -- tooltip carries the long version.
        return "Covered while a member holds it; a stone alone doesn't count."
      end
      return "Covered while a party or raid member holds it."
    end
    if rem.isCustom then
      return "Your own buff reminder — warns before it fades."
    end
    return "Warns when missing or about to fade."
  elseif rem.kind == "item" then
    if (rem.mode or "low") == "cd" then
      return "Alerts when the item's cooldown finishes — click the bar icon to use it."
    end
    if (rem.mode or "low") == "goal" then
      return "Alerts when your bag count reaches the number on the right."
    end
    return "Alerts when your bag count drops below the number on the right."
  elseif rem.kind == "weapon" then
    return "Temporary weapon enchant — oils, stones, poisons."
  elseif rem.kind == "pet" then
    return "Warns when you have no pet or demon summoned."
  elseif rem.kind == "petfeed" then
    return "Warns when your pet drops below Happy. Click casts Feed Pet."
  end
  return ""
end

-- "Casts:" pill label (Fault 6): Auto names the spell Auto would
-- cast right now (highest known); a pinned spell names itself; a
-- pinned spell the character does not know falls back to Auto and
-- the label shows the Auto form.
local function PillLabel(rem)
  local resolved = BRM.ResolveCastSpell and BRM.ResolveCastSpell(rem)
  if rem.castChoice then
    if resolved and BRM.SpellDisplayName(resolved) == rem.castChoice then
      return "Casts: " .. rem.castChoice
    end
    if resolved then
      return "Casts: Auto (" .. BRM.SpellDisplayName(resolved) .. ")"
    end
    return "Casts: Auto"
  end
  if resolved then
    return "Casts: Auto (" .. BRM.SpellDisplayName(resolved) .. ")"
  end
  return "Casts: Auto"
end

-- The Well Fed "Food:" menu (1.6.0): implemented after
-- RenderReminders below; declared here so the row fill can call it.
local OpenFoodMenu, CloseFoodMenu

local remList
local cdSkipWarned -- items already told CD is unavailable
local function RenderReminders()
  -- (1.5.0 desk6, Thaxtin) Emergency reminders live in
  -- their own section at the BOTTOM of the list, under a
  -- header row carrying the game-limitations note: they
  -- remind only, the game seals health/mana so the icons
  -- cannot be clicked. Non-emergency order is untouched;
  -- customs (never emergency kind) stay above the header.
  do
    local main, emerg = {}, {}
    for _, rem in ipairs(BRM.GetEffectiveReminders()) do
      if rem.kind == "emergency" then
        emerg[#emerg + 1] = rem
      else
        main[#main + 1] = rem
      end
    end
    if #emerg > 0 then
      main[#main + 1] = { isEmergencyHeader = true }
      for _, rem in ipairs(emerg) do main[#main + 1] = rem end
    end
    remList.data = main
  end
  -- Live status per reminder key, from the same Engine evaluation
  -- the display bar uses (Fault 6). Repainted on the panel's normal
  -- refresh and whenever Core reports new alerts (OnAlertsChanged).
  local statusByKey, alertByKey = {}, {}
  if BRM.Engine and BRM.Engine.alerts then
    for _, a in ipairs(BRM.Engine.alerts) do
      -- Gated alerts: game decides visibility, row stays quiet.
      if a.rem and a.rem.key and not a.gate then
        statusByKey[a.rem.key] = a.state
        alertByKey[a.rem.key] = a
      end
    end
  end
  remList.fill = function(row, rem)
    if not row.built then
      row.built = true
      -- Two-line row geometry (1.4.1, Fault 6; row is INNER_W = 532
      -- wide, 42 tall). Line 1: check 0, icon 30-52, name 56, the
      -- input column, the right cluster. Line 2: the grey sub-line
      -- 56-286, the Casts pill 292-460, the status word 464-528
      -- (right-aligned).
      -- (1.6.27) UNIFORMITY, Jason's word for it: the two input
      -- boxes used to sit in different columns at different
      -- sizes (warn 330x46, threshold 356x40) — "jank". Now
      -- both are 46x20 at x=338, the pair shifted right as far
      -- as the right cluster allows, and both labels are
      -- RIGHT-aligned in a 250..330 field so every label
      -- ("warn s:", "warn below:", "goal at:", "health %:",
      -- "mana %:") ends at exactly 330, 8px before the box.
      -- The cluster shifted with it, carefully (Jason: mind
      -- the Low buttons and the status text): scope 392-470,
      -- mode 412-470 (same right edge; they never coexist),
      -- delete 478-528 at 50 wide. The status word lives on
      -- line 2 and nothing on line 1 reaches past 528, so it
      -- is never covered.
      row.check = MakeCheck(row, "", 0, 0, function() end)
      row.tex = row:CreateTexture(nil, "ARTWORK")
      row.tex:SetSize(22, 22)
      row.tex:SetPoint("TOPLEFT", row, "TOPLEFT", 30, -2)
      row.label = MakeLabel(row, "", 56, -4)
      row.warnLabel = MakeLabel(row, "warn s:", 250, -6, "GameFontNormalSmall")
      row.warnLabel:SetWidth(80)
      row.warnLabel:SetJustifyH("RIGHT")
      row.warnBox = MakeEdit(row, 46, 338, -2)
      row.minLabel = MakeLabel(row, "warn below:", 250, -6, "GameFontNormalSmall")
      row.minLabel:SetWidth(80)
      row.minLabel:SetJustifyH("RIGHT")
      row.minBox = MakeEdit(row, 46, 338, -2)
      row.scopeBtn = MakeButton(row, "Scope", 78, 20)
      row.scopeBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 392, -2)
      row.modeBtn = MakeButton(row, "Low", 58, 20)
      row.modeBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 412, -2)
      row.delBtn = MakeButton(row, "Delete", 50, 20)
      row.delBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 478, -2)
      row.sub = MakeLabel(row, "", 56, -26, "GameFontNormalSmall")
      row.sub:SetWidth(230)
      row.sub:SetWordWrap(true)
      -- (1.6.21) Hard one-line cap: a wrapped sub printed
      -- through the next row (John's Hunter report). The fill
      -- widens the sub when its line is unshared and
      -- SubTextFor budgets every text to fit, so the cap
      -- should never actually bite — it exists so no future
      -- preset can reintroduce the spill. Guarded: if this
      -- client lacks SetMaxLines, the budgets still hold.
      if row.sub.SetMaxLines then row.sub:SetMaxLines(1) end
      row.sub:SetJustifyH("LEFT")
      row.sub:SetTextColor(0.72, 0.72, 0.72)
      row.pill = MakeButton(row, "", 168, 18)
      row.pill:SetPoint("TOPLEFT", row, "TOPLEFT", 292, -22)
      -- (1.6.0) The Well Fed row's Food button shares the pill's
      -- slot (Well Fed has no castList, so the pill never shows
      -- for it): it opens the food-picker menu.
      row.foodBtn = MakeButton(row, "", 168, 18)
      row.foodBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 292, -22)
      row.status = MakeLabel(row, "", 464, -26, "GameFontNormalSmall")
      row.status:SetWidth(64)
      row.status:SetJustifyH("RIGHT")
      -- (1.6.36) Shard-trim controls, sharing line 2's
      -- pill slot (292..460): a small "trim" tick, then the
      -- max box in the same geometry language as the other
      -- row inputs (label right-aligned ending 8px before a
      -- 46-wide box). Only the Soul Shards row ever shows
      -- them (canTrim); the tick is 20px so line 2's 42px
      -- row height contains it.
      row.trimCheck = MakeCheck(row, "trim", 292, -21, function() end)
      row.trimCheck:SetSize(20, 20)
      row.maxLabel = MakeLabel(row, "max:", 352, -26, "GameFontNormalSmall")
      row.maxLabel:SetWidth(40)
      row.maxLabel:SetJustifyH("RIGHT")
      row.maxBox = MakeEdit(row, 46, 400, -22)
      -- (1.6.44) Two more tenants of the pill slot, on rows
      -- that never show the pill: the custom buff's item-link
      -- button (customs carry no castList, so the pill never
      -- shows for them) and the Firestone / Spellstone row's
      -- "summon" tick (mirrors the trim tick's geometry; a
      -- weapon row has no castList either).
      row.linkBtn = MakeButton(row, "", 168, 18)
      row.linkBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 292, -22)
      row.summonCheck = MakeCheck(row, "summon", 292, -21, function() end)
      row.summonCheck:SetSize(20, 20)
      -- (1.6.28) A thin bright gold hairline under each row:
      -- Jason asked for the ruled-list look from the house
      -- mockup ("thin bright gold lines between each row
      -- similar to the image"). 1px of house gold at half
      -- strength, pinned to the row's bottom edge so it
      -- scrolls with the row, drawn ARTWORK so it sits
      -- above the row's alternating tint.
      row.sep = row:CreateTexture(nil, "ARTWORK")
      row.sep:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
      row.sep:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
      row.sep:SetHeight(1)
      row.sep:SetColorTexture(0.85, 0.65, 0.25, 0.5)
      -- (1.5.0 desk6) Emergency section header widgets,
      -- copied from MakeSectionHeader (Options.lua:118):
      -- gold diamond, gold title, hairline rule — plus the
      -- game-limitations note under the title.
      row.emgDiamond = row:CreateTexture(nil, "ARTWORK")
      row.emgDiamond:SetSize(7, 7)
      row.emgDiamond:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -9)
      row.emgDiamond:SetColorTexture(HOUSE_EDGE[1],
        HOUSE_EDGE[2], HOUSE_EDGE[3], 1)
      row.emgDiamond:SetRotation(math.pi / 4)
      row.emgTitle = MakeLabel(row,
        "EMERGENCY \226\128\148 REMINDER ONLY", 16, -4)
      row.emgTitle:SetTextColor(1, 0.82, 0.35)
      row.emgRule = row:CreateTexture(nil, "ARTWORK")
      row.emgRule:SetSize(210, 1)
      row.emgRule:SetPoint("TOPLEFT", row, "TOPLEFT", 292, -10)
      row.emgRule:SetColorTexture(HOUSE_EDGE[1],
        HOUSE_EDGE[2], HOUSE_EDGE[3], 0.35)
      row.emgNote = MakeLabel(row,
        "Game seals health/mana: icons remind, can't be clicked.",
        16, -26, "GameFontNormalSmall")
      row.emgNote:SetTextColor(0.72, 0.72, 0.72)
    end
    if rem.isEmergencyHeader then
      for _, w in ipairs({ row.check, row.tex, row.label,
          row.warnLabel, row.warnBox, row.minLabel,
          row.minBox, row.scopeBtn, row.modeBtn, row.delBtn,
          row.sub, row.pill, row.foodBtn, row.status,
          row.trimCheck, row.maxLabel, row.maxBox,
          row.linkBtn, row.summonCheck }) do
        w:Hide()
      end
      row.emgDiamond:Show(); row.emgTitle:Show()
      row.emgRule:Show(); row.emgNote:Show()
      return
    end
    row.emgDiamond:Hide(); row.emgTitle:Hide()
    row.emgRule:Hide(); row.emgNote:Hide()
    row.check:Show(); row.tex:Show(); row.label:Show()
    row.sub:Show(); row.status:Show()
    row.tex:SetTexture(RowIconFor(rem))
    local cdb = BRM.CharDB()
    row.check:SetChecked(rem.enabled)
    row.check:SetScript("OnClick", function(self)
      local v = self:GetChecked() and true or false
      if rem.isCustom then
        cdb.customs[rem.customIndex].enabled = v
      else
        cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
        cdb.overrides[rem.key].enabled = v
      end
      BRM.Evaluate()
    end)
    local tag = rem.isCustom and " (custom)" or ""
    row.label:SetText(rem.label .. tag)
    -- (1.6.21) What shares the sub's line decides its width:
    -- the Casts pill or the Food button (both at 292..460)
    -- when either shows; otherwise the line is the sub's
    -- alone out to the status word, and it takes the room.
    -- Before this, the sub was fixed at 230 wide and WRAPPED
    -- through the next row whenever its text ran long —
    -- John's Hunter report, and Well Fed's sub printing over
    -- the Weapon Enchant row in Jason's own screenshot.
    local canPill = not rem.isCustom
      and (rem.kind == "buff" or rem.kind == "partybuff")
      and rem.castList and #rem.castList > 1
    local canFood = (rem.key == "wellfed" or rem.eat) and not rem.isCustom
    -- (1.6.36) The trim row shares its sub line with the
    -- trim controls, so it takes the narrow width too.
    local canTrimRow = rem.canTrim == true and not rem.isCustom
    -- (1.6.44) The item-link button and the summon tick
    -- share the sub's line the same way, so their rows take
    -- the narrow width too.
    local canLink = rem.isCustom and rem.kind == "buff"
    local canSummonRow = not rem.isCustom and rem.stones ~= nil
    row.sub:SetWidth((canPill or canFood or canTrimRow
      or canLink or canSummonRow) and 230 or 404)
    -- (1.6.11) An active Feed Pet alert overrides the static
    -- sub-line with the live detail: the mood and its damage
    -- modifier, plus the suggested food's name when the bag
    -- slice resolved one (kept short — it shares the line).
    local rowAlert = alertByKey[rem.key]
    if rem.kind == "petfeed" and rowAlert and rowAlert.mood then
      local txt = rowAlert.mood .. " — pet at "
        .. (rowAlert.moodPct or 100) .. "% damage"
      if rowAlert.suggest then
        txt = txt .. " · Feed: " .. rowAlert.suggest.name
      end
      row.sub:SetText(txt)
    elseif canTrimRow then
      -- (1.6.36) Short subs, budgeted for the narrow line:
      -- the trim state and its cap, nothing more.
      if rem.trim then
        row.sub:SetText("Low warn · trims over "
          .. (rem.max or 20) .. ".")
      else
        row.sub:SetText("Warns when your count drops low.")
      end
    elseif canSummonRow then
      -- (1.6.44) Short subs, budgeted for the narrow line:
      -- what the slot's click does, per the tick.
      if rem.summon ~= false then
        row.sub:SetText("Click uses a stone, or summons one.")
      else
        row.sub:SetText("Click uses a carried stone only.")
      end
    elseif canLink then
      -- (1.6.44) Short subs, budgeted for the narrow line:
      -- the link state, in the row's own words.
      if BRM.linkArmedFor == rem.customIndex then
        row.sub:SetText("Shift+Alt+click the item to link it.")
      elseif rem.useItemId then
        row.sub:SetText("Click uses the linked item.")
      else
        row.sub:SetText("Warns before it fades.")
      end
    else
      row.sub:SetText(SubTextFor(rem))
    end
    -- Casts pill (Fault 6): only for non-custom buff rows with more
    -- than one castable alternative. Clicking cycles Auto -> each
    -- castList spell -> Auto; the choice is a per-character override
    -- honoured by ConfigureCast and the slot tooltip.
    row.pill:SetShown(canPill)
    if canPill then
      row.pill:SetText(PillLabel(rem))
      row.pill:SetScript("OnClick", function()
        local choices = { false }
        for _, n in ipairs(rem.castList) do choices[#choices + 1] = n end
        local cur = 1
        for i, c in ipairs(choices) do
          if c == (rem.castChoice or false) then cur = i break end
        end
        local nxt = choices[cur % #choices + 1]
        cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
        cdb.overrides[rem.key].castChoice = nxt or nil
        BRM.Evaluate()
        RenderReminders()
      end)
    end
    -- Status word (Fault 6): off (grey) when unchecked; otherwise
    -- the engine's current state for this reminder, or ok (green).
    if not rem.enabled then
      row.status:SetText("off")
      row.status:SetTextColor(0.6, 0.6, 0.6)
    else
      local st = statusByKey[rem.key]
      if rem.kind == "emergency" and st then
        -- An active emergency alert means "the resource is low
        -- right now" — say that, not "missing" (1.6.1: mana
        -- alerts say which resource).
        row.status:SetText(rem.resource == "mana" and "low mana"
          or "low hp")
        row.status:SetTextColor(1, 0.35, 0.35)
      elseif rem.kind == "petfeed" and st == "missing" then
        -- (1.6.11) An active Feed Pet alert's status word is
        -- the mood itself, not "missing".
        local md = alertByKey[rem.key] and alertByKey[rem.key].mood
        row.status:SetText(md and md:lower() or "hungry")
        row.status:SetTextColor(1, 0.35, 0.35)
      elseif st == "missing" then
        row.status:SetText("missing")
        row.status:SetTextColor(1, 0.35, 0.35)
      elseif st == "low" or st == "lowstacks" then
        row.status:SetText("low")
        row.status:SetTextColor(1, 0.35, 0.35)
      elseif st == "expiring" then
        row.status:SetText("expiring")
        row.status:SetTextColor(1, 0.82, 0.4)
      elseif st == "goal" then
        row.status:SetText("goal")
        row.status:SetTextColor(0.3, 1, 0.3)
      elseif st == "ready" then
        row.status:SetText("ready")
        row.status:SetTextColor(0.3, 1, 0.3)
      elseif st == "over" then
        -- (1.6.36) Over the trim cap: amber, matching the
        -- bar slot's edges — an offer, not an alarm.
        row.status:SetText("over")
        row.status:SetTextColor(1, 0.82, 0.4)
      elseif (rem.mode or "low") == "cd" and rem.kind == "item" then
        -- (1.6.32) Ticking: no alert state exists to read,
        -- so the countdown comes straight from the item's
        -- slot — this tab re-renders on the engine's 1s
        -- ticker, so the word counts down like a clock.
        local found, start, dur = BRM.ItemCooldownInfo
          and BRM.ItemCooldownInfo(rem.itemId)
        local left = 0
        if found and start and dur then
          left = start + dur - GetTime()
        end
        if left > 0 then
          row.status:SetText(string.format("%d:%02d",
            math.floor(left / 60), math.floor(left % 60)))
          row.status:SetTextColor(1, 0.82, 0.4)
        else
          row.status:SetText("ok")
          row.status:SetTextColor(0.3, 1, 0.3)
        end
      else
        row.status:SetText("ok")
        row.status:SetTextColor(0.3, 1, 0.3)
      end
    end
    local isTimed = rem.kind == "buff" or rem.kind == "weapon"
      or rem.kind == "partybuff"
    row.warnLabel:SetShown(isTimed)
    row.warnBox:SetShown(isTimed)
    row.minLabel:SetShown(rem.kind == "item"
      or rem.kind == "emergency")
    row.minBox:SetShown(rem.kind == "item"
      or rem.kind == "emergency")
    if isTimed then
      -- (1.4.3, Fix H) Never rewrite a box the user is typing in:
      -- OnAlertsChanged re-renders this tab after every Engine
      -- rebuild (~1s ticker), and an unconditional SetText reset
      -- the box mid-typing — Jason's Soul Shards count came out
      -- as the mangled "3203" and no edit would stick.
      if not row.warnBox:HasFocus() then
        row.warnBox:SetText(tostring(rem.warn or 60))
      end
      local commitWarn = function(self)
        local v = math.max(0, tonumber(self:GetText()) or 60)
        if rem.isCustom then
          cdb.customs[rem.customIndex].warn = v
        else
          cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
          cdb.overrides[rem.key].warn = v
        end
        BRM.Evaluate()
      end
      row.warnBox:SetScript("OnEnterPressed", function(self)
        commitWarn(self); self:ClearFocus()
      end)
      row.warnBox:SetScript("OnEditFocusLost", commitWarn)
    end
    row.modeBtn:SetShown(rem.kind == "item")
    if rem.kind == "item" then
      local mode = rem.mode or "low"
      row.modeBtn:SetText(mode == "goal" and "Goal"
        or mode == "cd" and "CD" or "Low")
      row.minLabel:SetText(mode == "goal" and "goal at:"
        or mode == "cd" and "cooldown:" or "warn below:")
      row.minBox:SetShown(mode ~= "cd")
      row.modeBtn:SetScript("OnClick", function()
        -- Three modes: Low -> Goal -> CD -> Low. CD needs a
        -- single item with a use effect; anything else has
        -- no cooldown to watch, so the cycle SKIPS CD
        -- (Goal -> Low) instead of refusing and trapping
        -- the button on Goal (live catch 2026-12-26: the
        -- refusal returned without advancing, so every
        -- further click re-printed the same line). The
        -- explanation prints once per item per session.
        local nm = (mode == "low") and "goal"
          or (mode == "goal") and "cd" or "low"
        if nm == "cd" and (not rem.itemId
           or not BRM.ItemUseSpell
           or not BRM.ItemUseSpell(rem.itemId)) then
          nm = "low"
          cdSkipWarned = cdSkipWarned or {}
          local wk = rem.itemId or rem.key or rem.label
          if wk and not cdSkipWarned[wk] then
            cdSkipWarned[wk] = true
            BRM.Print((rem.label or rem.name or "That item")
              .. " has no use effect — cooldown watch needs"
              .. " an item you can use, so its modes are"
              .. " Low and Goal.")
          end
        end
        if rem.isCustom then
          cdb.customs[rem.customIndex].mode = nm
        else
          cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
          cdb.overrides[rem.key].mode = nm
        end
        BRM.Evaluate(); RenderReminders()
      end)
      if not row.minBox:HasFocus() then -- Fix H focus guard (above)
        row.minBox:SetText(tostring(rem.min or 1))
      end
      local commitMin = function(self)
        local v = math.max(0, tonumber(self:GetText()) or 1)
        if rem.isCustom then
          cdb.customs[rem.customIndex].min = v
        else
          cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
          cdb.overrides[rem.key].min = v
        end
        BRM.Evaluate()
      end
      row.minBox:SetScript("OnEnterPressed", function(self)
        commitMin(self); self:ClearFocus()
      end)
      row.minBox:SetScript("OnEditFocusLost", commitMin)
    end
    if rem.kind == "emergency" then
      -- The number box is the resource-% threshold (1.6.0;
      -- "mana %:" for the mana preset since 1.6.1), stored as
      -- its own override and clamped to a sane 1..100. Same
      -- Fix H focus guard as the warn/min boxes.
      row.minLabel:SetText(rem.resource == "mana" and "mana %:"
        or "health %:")
      if not row.minBox:HasFocus() then
        row.minBox:SetText(tostring(rem.threshold or 30))
      end
      local commitThreshold = function(self)
        local v = math.max(1, math.min(100,
          tonumber(self:GetText()) or rem.threshold or 30))
        cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
        cdb.overrides[rem.key].threshold = v
        BRM.Evaluate()
      end
      row.minBox:SetScript("OnEnterPressed", function(self)
        commitThreshold(self); self:ClearFocus()
      end)
      row.minBox:SetScript("OnEditFocusLost", commitThreshold)
    end
    -- (1.6.36) Trim controls: only a canTrim preset row
    -- (Soul Shards) ever shows them, and the max box only
    -- appears once the tick is on — unticked, the feature
    -- is fully out of the way (John Proof: a default install
    -- shows one quiet checkbox, nothing else changes).
    row.trimCheck:SetShown(canTrimRow)
    row.maxLabel:SetShown(canTrimRow and rem.trim == true)
    row.maxBox:SetShown(canTrimRow and rem.trim == true)
    if canTrimRow then
      row.trimCheck:SetChecked(rem.trim == true)
      row.trimCheck:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
        cdb.overrides[rem.key].trim = v
        BRM.Evaluate(); RenderReminders()
      end)
      if rem.trim then
        if not row.maxBox:HasFocus() then -- Fix H focus guard
          row.maxBox:SetText(tostring(rem.max or 20))
        end
        local commitMax = function(self)
          -- The cap never sits below the warn-below number:
          -- trimming under your own low-water mark would
          -- fight the reminder itself.
          local v = math.max(rem.min or 1,
            tonumber(self:GetText()) or rem.max or 20)
          cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
          cdb.overrides[rem.key].max = v
          BRM.Evaluate()
        end
        row.maxBox:SetScript("OnEnterPressed", function(self)
          commitMax(self); self:ClearFocus()
        end)
        row.maxBox:SetScript("OnEditFocusLost", commitMax)
      end
    end
    -- (1.6.44) Summon tick: only the Firestone / Spellstone
    -- row (stones preset) ever shows it. Untick = the click
    -- only ever uses a carried stone; ticked (the shipped
    -- default) it summons one when the bags hold none.
    row.summonCheck:SetShown(canSummonRow)
    if canSummonRow then
      row.summonCheck:SetChecked(rem.summon ~= false)
      row.summonCheck:SetScript("OnClick", function(self)
        local v = self:GetChecked() and true or false
        cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
        cdb.overrides[rem.key].summon = v
        BRM.Evaluate(); RenderReminders()
      end)
    end
    -- (1.6.44) Item-link button: only custom BUFF rows. No
    -- link: "Link item" arms the quick-add capture (the
    -- player then shift+alt+clicks the granting item in
    -- their bags or on their character — the same gesture
    -- that adds a custom, intercepted while armed). Linked:
    -- the button names the item, and clicking clears the
    -- link. Jason's ruling for gear-granted buffs like his
    -- Static Barrier head piece: "should work just like
    -- the trinket."
    row.linkBtn:SetShown(canLink)
    if canLink then
      if BRM.linkArmedFor == rem.customIndex then
        row.linkBtn:SetText("Linking… click item")
      elseif rem.useItemId then
        local nm = SafeItemName(rem.useItemId)
          or ("Item " .. rem.useItemId)
        row.linkBtn:SetText("Item: " .. nm)
      else
        row.linkBtn:SetText("Link item")
      end
      row.linkBtn:SetScript("OnClick", function()
        -- (1.6.45) Whatever this button does next, the arm
        -- becomes panel-owned: drop any guided bookkeeping
        -- so no guided expiry can end a panel arm later.
        -- The capture itself is the handler's own business
        -- below, exactly as shipped.
        if BRM.EndGuidedLink then BRM.EndGuidedLink(false) end
        local c = cdb.customs[rem.customIndex]
        if not c then return end
        if BRM.linkArmedFor == rem.customIndex then
          BRM.linkArmedFor = nil
          BRM.Print("Item link cancelled.")
        elseif c.useItemId then
          c.useItemId = nil
          BRM.Print("Item link cleared for "
            .. (rem.label or rem.name or "custom") .. ".")
          BRM.Evaluate()
        else
          BRM.linkArmedFor = rem.customIndex
          BRM.Print("Now shift+alt+click the item that grants "
            .. (rem.label or rem.name or "this buff")
            .. " — in your bags or on your character.")
        end
        RenderReminders()
      end)
    end
    -- Food button (1.6.0): only the Well Fed preset row — shows
    -- the current choice ("Food: Auto" or the pinned food's
    -- name) and opens the picker menu. (canFood computed with
    -- canPill above since 1.6.21 — it also sets the sub width.)
    row.foodBtn:SetShown(canFood)
    if canFood then
      local pinName = nil
      if rem.pinFood then
        local src = rem.eat == "drink" and BRM.GetDrinkChoices()
          or rem.eat == "food" and BRM.GetPlainFoodChoices()
          or BRM.GetFoodChoices()
        for _, f in ipairs(src) do
          if f.itemId == rem.pinFood then pinName = f.name break end
        end
        if not pinName then
          pinName = SafeItemName(rem.pinFood)
            or ("Item " .. rem.pinFood)
        end
      end
      row.foodBtn:SetText((rem.eat == "drink" and "Drink: " or "Food: ") .. (pinName or "Auto"))
      row.foodBtn:SetScript("OnClick", function()
        OpenFoodMenu(row.foodBtn, rem)
      end)
    end
    local canScope = rem.isCustom and rem.kind == "buff"
    row.scopeBtn:SetShown(canScope)
    if canScope then
      row.scopeBtn:SetText("Scope: " .. (rem.scope == "party" and "Party" or "Me"))
      row.scopeBtn:SetScript("OnClick", function()
        local c = cdb.customs[rem.customIndex]
        c.scope = (c.scope == "party") and "me" or "party"
        BRM.Evaluate(); RenderReminders()
      end)
    end
    row.delBtn:SetShown(rem.isCustom)
    if rem.isCustom then
      row.delBtn:SetScript("OnClick", function()
        table.remove(cdb.customs, rem.customIndex)
        BRM.Evaluate(); RenderReminders()
      end)
    end
  end
  RenderList(remList)
end

-- Core calls this after every Rebuild; repaint the Reminders tab
-- (status words, pill labels) when it is the visible one.
BRM.OnAlertsChanged = function()
  if panel and panel:IsShown() and currentTab == "reminders" then
    RenderReminders()
  end
end

-- ------------------------------------------------------ food menu ----
-- The Well Fed "Food:" picker (1.6.0, Jason's exact ask: select
-- the food from a menu on the reminder's own row). One shared
-- popup frame in the panel's own lightweight style — near-opaque
-- dialog backdrop, TOOLTIP strata so it floats over the panel —
-- rebuilt at every open from a FRESH bag scan: "Auto (highest
-- level)" first, then each distinct food in the bags with its
-- count. Picking one stores the pin as the Well Fed preset's
-- per-character override (pinFood; Auto clears it). The menu
-- closes on selection, on a second click of the Food button, on
-- a tab switch, and when the panel closes. (1.6.2: the choices
-- are the tiered food list — tier-1 Well Fed foods first, tagged
-- "• Well Fed", then tier-2 plain foods; drinks never appear.)
-- It is deliberately
-- NOT closed by the once-a-second row repaint — it lives outside
-- the rows, so the repaint never touches it.
local foodMenu, foodMenuEntries, foodMenuFor, foodUnderlay = nil, {}, nil, nil

CloseFoodMenu = function()
  if foodMenu then foodMenu:Hide() end
  if foodUnderlay then foodUnderlay:Hide() end
  foodMenuFor = nil
end
BRM.CloseFoodMenu = CloseFoodMenu

local function BuildFoodMenu()
  if foodMenu then return foodMenu end
  local m = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  m:SetFrameStrata("TOOLTIP")
  -- (1.6.7) Level 200: the options panel now sits at frame
  -- level 100 in this same strata (it needed the level to beat
  -- Forever's nameplates — see BuildPanel), so the picker rises
  -- from 120 to 200 to stay clearly above the panel it serves.
  m:SetFrameLevel(200)
  -- (1.6.7) Opaque underlay, the same fix as the panel's: the
  -- DialogBox background textures carry baked-in alpha in this
  -- client, so the textured backdrop alone can never be fully
  -- opaque. A flat WHITE8X8 layer (that texture's alpha is
  -- full) at level 199, anchored to the menu, sits behind it —
  -- the texture blends over near-black instead of over the
  -- world. Shown and hidden in lockstep with the menu
  -- (OpenFoodMenu / CloseFoodMenu); it never takes the mouse.
  foodUnderlay = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  foodUnderlay:SetFrameStrata("TOOLTIP")
  foodUnderlay:SetFrameLevel(199)
  foodUnderlay:SetAllPoints(m)
  foodUnderlay:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
  })
  foodUnderlay:SetBackdropColor(0.02, 0.02, 0.02, 1.0)
  foodUnderlay:EnableMouse(false)
  foodUnderlay:Hide()
  m:SetBackdrop({
    -- Textured background, same as the options panel — see
    -- BuildPanel for the full history. Short version: 1.6.5's
    -- UI-DialogBox-Background-Dark was too faint to see over
    -- the opaque underlay 1.6.7 added beneath it (Jason:
    -- "still looks flat black"), so 1.6.8 uses
    -- UI-Background-Marble — real stone veining — tiled at 128
    -- and tinted down to charcoal. The underlay behind this
    -- frame stays the opacity guarantee.
    bgFile = "Interface\\FrameGeneral\\UI-Background-Marble",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 128, edgeSize = 32,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
  })
  m:SetBackdropColor(0.38, 0.38, 0.38, 1.0)
  m:Hide()
  foodMenu = m
  BRM._foodMenu = { frame = m, entries = foodMenuEntries,
    underlay = foodUnderlay }
  return m
end

OpenFoodMenu = function(anchorBtn, rem)
  local m = BuildFoodMenu()
  if m:IsShown() and foodMenuFor == rem.key then
    CloseFoodMenu() -- second click on the same row's button: toggle
    return
  end
  BRM.RefreshFood() -- the menu reflects the bags at open time
  foodMenuFor = rem.key
  local choices = { { itemId = nil, label = rem.eat
      and "Auto (weakest first)" or "Auto (best food)" } }
  local src = rem.eat == "drink" and BRM.GetDrinkChoices()
    or rem.eat == "food" and BRM.GetPlainFoodChoices()
    or BRM.GetFoodChoices()
  for _, f in ipairs(src) do
    choices[#choices + 1] = {
      itemId = f.itemId, icon = f.icon,
      -- (1.6.2) Tier-1 entries are tagged so Jason can see which
      -- foods actually grant Well Fed; the list is already
      -- tier-first via GetFoodChoices.
      label = f.name .. "  x" .. f.count
        .. (f.tier == 1 and " • Well Fed" or ""),
    }
  end
  local W = 252
  for i, c in ipairs(choices) do
    local e = foodMenuEntries[i]
    if not e then
      local btn = MakeButton(m, "", W - 12, 20)
      local tex = btn:CreateTexture(nil, "ARTWORK")
      tex:SetSize(16, 16)
      tex:SetPoint("LEFT", btn, "LEFT", 4, 0)
      e = { btn = btn, tex = tex }
      foodMenuEntries[i] = e
    end
    e.itemId, e.label = c.itemId, c.label
    e.btn:ClearAllPoints()
    e.btn:SetPoint("TOPLEFT", m, "TOPLEFT", 6, -6 - (i - 1) * 22)
    e.btn:SetText(c.label)
    if c.icon then
      e.tex:SetTexture(c.icon)
      e.tex:Show()
    else
      e.tex:Hide()
    end
    e.btn:SetScript("OnClick", function()
      local cdb = BRM.CharDB()
      cdb.overrides[rem.key] = cdb.overrides[rem.key] or {}
      cdb.overrides[rem.key].pinFood = c.itemId -- nil clears to Auto
      CloseFoodMenu()
      BRM.Evaluate()
      RenderReminders()
    end)
    e.btn:Show()
  end
  for i = #choices + 1, #foodMenuEntries do
    foodMenuEntries[i].btn:Hide()
  end
  m:SetSize(W, #choices * 22 + 12)
  m:ClearAllPoints()
  m:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -2)
  m:Show()
  if foodUnderlay then foodUnderlay:Show() end
  BRM._foodMenu = { frame = m, entries = foodMenuEntries,
    underlay = foodUnderlay }
end

-- --------------------------------------------------------- add buff tab ----

local buffList, learnStatus, pendingText
BRM.learnArmed = false
-- (1.6.44) The custom index whose item link is being
-- captured by the quick-add gesture, or nil. Armed from a
-- custom buff row's "Link item" button; the next
-- shift+alt+click on an item completes the link instead of
-- adding a custom (see QuickAddItem below).
BRM.linkArmedFor = nil
BRM.pendingCapture = nil
local lastAuraIds = {}

-- Is this aura already represented in the character's effective
-- reminder list? (1.4.1, Fault 2: Add Buff offered Demon Armor while
-- the Demon Skin / Armor preset already tracked it — and "Well
-- Rested" while the Sleeping Bag preset tracks that aura name.)
-- Matches the identity the presets themselves track: any of the
-- preset's aura names, any of its spell IDs, its iconSpell, or an
-- existing custom's name/spellId. Enabled state is irrelevant — a
-- disabled preset still owns the buff; re-enabling happens in the
-- Reminders tab, never by adding a duplicate custom.
local function BuffAlreadyTracked(name, spellId)
  for _, rem in ipairs(BRM.GetEffectiveReminders()) do
    if rem.kind == "buff" or rem.kind == "partybuff" then
      if rem.isCustom then
        if (spellId and rem.spellId and rem.spellId == spellId)
           or rem.name == name then
          return true
        end
      else
        if rem.names then
          for _, n in ipairs(rem.names) do
            if n == name then return true end
          end
        end
        if spellId and rem.spells then
          for _, id in ipairs(rem.spells) do
            if id == spellId then return true end
          end
        end
        if spellId and rem.iconSpell and rem.iconSpell == spellId then
          return true
        end
      end
    end
  end
  return false
end
BRM.BuffAlreadyTracked = BuffAlreadyTracked

local function AddCustomBuff(name, spellId, icon)
  -- (1.6.47) Nothing secret is ever compared or persisted: the
  -- name must be a plain string, and a secret/wrong-typed ID or
  -- icon drops to nil (the custom then tracks by name) instead
  -- of being keyed or written into the CharDB customs.
  if IsSecretAny(name) then
    -- A secret name is refused (judged before the type
    -- check — a secret value can present with any type).
    return
  end
  if type(name) ~= "string" then return end
  if spellId ~= nil and (type(spellId) ~= "number"
     or IsSecretAny(spellId)) then
    spellId = nil
  end
  if icon ~= nil and IsSecretAny(icon) then
    icon = nil
  end
  local cdb = BRM.CharDB()
  -- One guard for every entry point (list Add, Track Captured, Add
  -- By Name): never duplicate a preset or an existing custom.
  if BuffAlreadyTracked(name, spellId) then
    BRM.Print("already tracking " .. name .. ".")
    return
  end
  for _, c in ipairs(cdb.customs) do
    if c.kind == "buff"
       and ((spellId and c.spellId and c.spellId == spellId)
            or (not spellId and c.name == name)) then
      BRM.Print("already tracking " .. name .. ".")
      return
    end
  end
  local idx = #cdb.customs + 1
  cdb.customs[idx] = {
    kind = "buff", label = name, name = name, spellId = spellId,
    icon = icon, warn = 60, scope = "me", enabled = true,
  }
  BRM.Print("now tracking " .. name .. ".")
  BRM.Evaluate()
  -- (1.6.45) Returns the new custom's index (nil when a
  -- guard above refused the add): the buff quick-add's
  -- guided item-link needs to know exactly which custom a
  -- click just created. Existing callers ignore the value.
  return idx
end
BRM.AddCustomBuff = AddCustomBuff

-- Same secret-value guard as Core's aura scan (Forever hands back secret
-- values chiefly in combat): a secret spellId errors if it is used as a
-- table key or compared, so it is dropped here at the source and the buff
-- is tracked by name instead — the learn flow simply doesn't key on it.
-- canaccessvalue is the client's sanctioned check for using such a value;
-- the keying sites below guard with it directly, falling back to
-- issecretvalue (the same question, inverted) where the global is absent.
local IsSecret = issecretvalue and function(v) return issecretvalue(v) == true end
  or function(v) return false end
local canaccessvalue = canaccessvalue
  or function(v) return not (issecretvalue and issecretvalue(v) == true) end

local function CurrentPlayerAuras()
  local out = {}
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    for i = 1, 40 do
      local okA, a = pcall(C_UnitAuras.GetAuraDataByIndex,
        "player", i, "HELPFUL")
      if not okA then
        break
      end
      if not a then break end
      -- (1.6.47) Every field is judged before it is copied: the
      -- old read took name/icon/duration/expirationTime bare
      -- (call not even pcall'd), and those copies were then
      -- compared, shown as textures, stored as the pending
      -- capture, and persisted into CharDB customs by
      -- AddCustomBuff. Now the aura itself is read under a
      -- pcall and each field rides along only when plain: the
      -- name must be a plain string or the aura is skipped
      -- entirely; the ID is a plain number or nil; the icon any
      -- plain value; the timers plain numbers or 0. The source
      -- rides along sanitised for the guided-link read.
      local entry = nil
      pcall(function()
        local name = a.name
        if IsSecret(name) then
          -- A secret-named aura is skipped (judged before
          -- the type check — a secret value can present
          -- with any type).
          return
        end
        if type(name) ~= "string" then
          return
        end
        entry = { name = name }
        local sid = a.spellId
        entry.spellId = (type(sid) == "number"
          and not IsSecret(sid)) and sid or nil
        local ic = a.icon
        entry.icon = (ic ~= nil and not IsSecret(ic)) and ic or nil
        local dur = a.duration
        entry.duration = (type(dur) == "number"
          and not IsSecret(dur)) and dur or 0
        local exp = a.expirationTime
        entry.expirationTime = (type(exp) == "number"
          and not IsSecret(exp)) and exp or 0
        local src = a.sourceUnit
        entry.sourceUnit = (type(src) == "string"
          and not IsSecret(src)) and src or nil
      end)
      if entry then out[#out + 1] = entry end
    end
  end
  return out
end
BRM.CurrentPlayerAuras = CurrentPlayerAuras

-- ------------------------------------------------ guided link (1.6.45) ----
-- (1.6.45) Guided item-link at buff-custom creation (Jason's
-- design, settled 2026-12-12; gate cleared by the Lab's
-- buff-source probe, Carol's upload FINDINGS-2026-12-12-
-- carol-1151). When the buff quick-add creates a custom and
-- BOTH hold — (a) no spell the player knows resolves for the
-- buff's name (BRM.SpellKnownByName, the same honesty check
-- ConfigureCast's custom arm uses), and (b) the clicked
-- buff's source is PROVABLY the player — the custom is
-- created as usual, the link capture is armed for it, and a
-- small tooltip-style prompt (never a modal, opens NO
-- windows) tells the player the buff is tracked and that a
-- Shift+Alt+click on the granting item links it. Any doubt
-- — another unit's buff (a druid's Mark of the Wild must
-- never prompt: its source is the druid), a secret or
-- unreadable source, a read that errors — and the custom is
-- created silently, exactly as before. The arm is the
-- shipped BRM.linkArmedFor state, so completion rides the
-- existing CompleteItemLink path; the guided arm adds two
-- ends the panel arm does not have: the next Shift+Alt+click
-- that is not the completing item click ends it, and it
-- expires silently after 60 seconds. The panel's Link item
-- button flow is untouched — its arms are not guided arms
-- (guidedLinkFor stays nil) and never expire.
BRM.guidedLinkFor = nil     -- custom index the guided arm owns
BRM.guidedLinkExpires = nil -- GetTime() deadline of a guided arm
local guidedPrompt, guidedPromptText = nil, nil

-- End a guided arm: optionally disarm the capture itself
-- (only when the capture still belongs to the guided arm),
-- always drop the guided bookkeeping and hide the prompt.
-- A panel-owned arm is never touched: guidedLinkFor is nil
-- then, and this is a no-op.
local function EndGuidedLink(disarm)
  local wasGuided = BRM.guidedLinkFor ~= nil
  if wasGuided and disarm
     and BRM.linkArmedFor == BRM.guidedLinkFor then
    BRM.linkArmedFor = nil
  end
  BRM.guidedLinkFor = nil
  BRM.guidedLinkExpires = nil
  if guidedPrompt then guidedPrompt:Hide() end
  -- pcall'd: the guided path can end in a session where the
  -- options panel was never opened (its list does not exist
  -- yet) — the repaint is a courtesy, never a requirement.
  if wasGuided then pcall(RenderReminders) end
end
BRM.EndGuidedLink = EndGuidedLink

-- Where the prompt sits (second live-test amendment,
-- Jason, 2026-12-12): beside the reminder bar, not at
-- screen centre — the centred box read as intrusive.
-- Anchored to the display frame itself, so the prompt
-- follows the bar wherever the player has dragged it;
-- when the display cannot be resolved (not built yet),
-- the old centre spot is the fallback. Re-run at every
-- show: the bar moves between shows, and the prompt's
-- home moves with it.
local function AnchorGuidedPrompt(f)
  local d = _G["IdealReminderSystemDisplay"]
  f:ClearAllPoints()
  if d then
    f:SetPoint("BOTTOMLEFT", d, "TOPLEFT", 0, 6)
  else
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 150)
  end
end

local function BuildGuidedPrompt()
  if guidedPrompt then return guidedPrompt end
  -- A single dark-glass note: a plain WHITE8X8 fill (the
  -- technique the retired underlay proved on this client)
  -- in near-black at 0.6 with a hairline dim-gold edge,
  -- TOOLTIP strata, and mouse off on the prompt body —
  -- the prompt is read, not clicked. Live-test amendments
  -- (Jason, 2026-12-12): the first build's marble slab
  -- read as intrusive; a translucent stack over a
  -- separate underlay frame (the second pass) still read
  -- heavy, so this third pass drops the marble texture,
  -- the DialogBox border and the underlay frame all at
  -- once — one thin layer the world shows through, the
  -- dark still carrying the gold text. And the prompt
  -- carries a small close button, the one mouse-live
  -- spot on it: the × ends the arm through
  -- EndGuidedLink's disarm path, so a player who does
  -- not want to link is never left waiting out the minute.
  local f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  f:SetFrameStrata("TOOLTIP")
  f:SetFrameLevel(210)
  f:SetSize(380, 100)
  AnchorGuidedPrompt(f)
  f:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
    insets = { left = 1, right = 1, top = 1, bottom = 1 },
  })
  f:SetBackdropColor(0.02, 0.02, 0.02, 0.6)
  f:SetBackdropBorderColor(0.42, 0.34, 0.16, 0.85)
  f:EnableMouse(false)
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -14)
  t:SetWidth(348)
  t:SetWordWrap(true)
  t:SetJustifyH("LEFT")
  guidedPromptText = t
  local closeBtn = MakeButton(f, "×", 20, 20)
  closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
  closeBtn:EnableMouse(true)
  closeBtn:SetScript("OnClick", function()
    EndGuidedLink(true)
  end)
  BRM._guidedPromptClose = closeBtn
  -- The 60-second expiry, checked on this frame's own
  -- OnUpdate: when the deadline passes the arm ends
  -- silently — the reminder stays tracked either way.
  f:SetScript("OnUpdate", function()
    if BRM.guidedLinkExpires
       and GetTime() >= BRM.guidedLinkExpires then
      EndGuidedLink(true)
    end
  end)
  f:Hide()
  guidedPrompt = f
  BRM._guidedPrompt = f
  return f
end

local function ShowGuidedPrompt(name)
  local f = BuildGuidedPrompt()
  guidedPromptText:SetText(name .. " is now tracked.\n"
    .. "If it comes from an item, Shift+Alt+click that item "
    .. "to link it — this reminder's click will use the "
    .. "item.\n"
    .. "If it isn't from an item, do nothing: it's tracked "
    .. "either way.")
  AnchorGuidedPrompt(f)
  f:Show()
end

-- The trigger, run only when the buff quick-add just
-- created custom `idx` from the clicked `aura`.
local function MaybeArmGuidedLink(idx, aura)
  if not aura or not aura.name then return end
  -- (a) A spell the player knows resolves for this name:
  -- the reminder's click can cast it, there is nothing to
  -- link, and the creation stays silent.
  if BRM.SpellKnownByName
     and BRM.SpellKnownByName(aura.name) then
    return
  end
  -- (b) The source, from the aura data the click already
  -- resolved (C_UnitAuras' sourceUnit — the read the Lab
  -- proved clean on this client). It must be the plain
  -- string "player": nil, a secret value, a non-string, or
  -- a read that throws all count as NOT provably self.
  local ok, src = pcall(function() return aura.sourceUnit end)
  if not ok or type(src) ~= "string" then return end
  if IsSecret(src) or not canaccessvalue(src) then return end
  if src ~= "player" then return end
  BRM.linkArmedFor = idx
  BRM.guidedLinkFor = idx
  BRM.guidedLinkExpires = GetTime() + 60
  ShowGuidedPrompt(aura.name)
end
BRM.MaybeArmGuidedLink = MaybeArmGuidedLink

-- The validated manual-entry flow (Add Buff tab's "Add By Name",
-- reused verbatim by the Reminders tab's quick-add box): the name
-- must resolve to a real spell before anything is saved; an
-- unresolved name is refused with a plain message. Returns true
-- when a custom was created.
local function ManualAddBuff(name)
  if not name or name == "" then return false end
  local info = nil
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, res = pcall(C_Spell.GetSpellInfo, name)
    if ok and type(res) == "table" and type(res.name) == "string"
       and not IsSecret(res.name) then
      -- (1.6.47) Only plain fields are carried into the add:
      -- the ID and icon are keyed/stored by AddCustomBuff.
      info = { name = res.name }
      if type(res.spellID) == "number" and not IsSecret(res.spellID) then
        info.spellID = res.spellID
      end
      if type(res.iconID) == "number" and not IsSecret(res.iconID) then
        info.iconID = res.iconID
      end
    end
  end
  if not info then
    BRM.Print("couldn't find a spell named '" .. name ..
      "' — nothing was saved. Use 'On you now' or 'Learn Next Buff' " ..
      "instead; those always work.")
    return false
  end
  AddCustomBuff(info.name, info.spellID, info.iconID)
  return true
end
BRM.ManualAddBuff = ManualAddBuff

local function RenderAddBuff()
  -- Already-tracked buffs are not offered (1.4.1, Fault 2).
  local data = {}
  for _, aura in ipairs(CurrentPlayerAuras()) do
    if not BuffAlreadyTracked(aura.name, aura.spellId) then
      data[#data + 1] = aura
    end
  end
  buffList.data = data
  buffList.fill = function(row, aura)
    if not row.built then
      row.built = true
      row.tex = row:CreateTexture(nil, "ARTWORK")
      row.tex:SetSize(20, 20)
      row.tex:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
      row.label = MakeLabel(row, "", 26, -6)
      row.addBtn = MakeButton(row, "Add", 52, 20)
      row.addBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 472, -2)
    end
    row.tex:SetTexture(aura.icon or FALLBACK_ICON)
    local left = ""
    if aura.duration and aura.duration > 0 then
      left = "  (" .. BRM.FmtTime(aura.expirationTime - GetTime()) .. " left)"
    end
    row.label:SetText(aura.name .. left)
    row.addBtn:SetScript("OnClick", function()
      AddCustomBuff(aura.name, aura.spellId, aura.icon)
    end)
  end
  RenderList(buffList)
  if BRM.pendingCapture then
    local p = BRM.pendingCapture
    pendingText:SetText("Captured: " .. p.name ..
      " — click Track to start tracking it.")
  elseif BRM.learnArmed then
    pendingText:SetText("Learning… cast or receive the buff now.")
  else
    pendingText:SetText("")
  end
  learnStatus:SetText(BRM.learnArmed and "ARMED" or "")
end

-- Called from Core on aura events: implements the Learn capture.
function BRM.OnAuraEvent(event, unit)
  if event ~= "UNIT_AURA" or unit ~= "player" then return end
  local auras = CurrentPlayerAuras()
  if BRM.learnArmed then
    for _, a in ipairs(auras) do
      if a.spellId and canaccessvalue(a.spellId)
         and not lastAuraIds[a.spellId] then
        BRM.pendingCapture = a
        BRM.learnArmed = false
        BRM.Print("captured " .. a.name ..
          " — open /irs, Add Buff tab, to confirm tracking.")
        break
      end
    end
  end
  lastAuraIds = {}
  for _, a in ipairs(auras) do
    if a.spellId and canaccessvalue(a.spellId) then lastAuraIds[a.spellId] = true end
  end
  if panel and panel:IsShown() and currentTab == "addbuff" then
    RenderAddBuff()
  end
end

-- --------------------------------------------------------- add item tab ----

local itemList
local addItemMode = "low" -- mode given to items added from the Add Item tab

local function BagItems()
  local byId, order = {}, {}
  if not (C_Container and C_Container.GetContainerNumSlots) then return {} end
  for bag = 0, 4 do
    -- (1.6.47) Container reads sanitised at the source, as in
    -- Core: the ID is keyed, the name stored and sorted, the
    -- icon stored, the stack counted — all plain or absent.
    local okS, slots = pcall(C_Container.GetContainerNumSlots, bag)
    if not okS or type(slots) ~= "number" or IsSecret(slots) then
      slots = 0
    end
    for slot = 1, slots do
      local okI, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
      if okI and type(info) == "table"
         and type(info.itemID) == "number"
         and not IsSecret(info.itemID) then
        local itemID = info.itemID
        local nm = (type(info.itemName) == "string"
          and not IsSecret(info.itemName)) and info.itemName or nil
        local ic = (type(info.iconFileID) == "number"
          and not IsSecret(info.iconFileID)) and info.iconFileID or nil
        local sc = (type(info.stackCount) == "number"
          and not IsSecret(info.stackCount)) and info.stackCount or 1
        if not byId[itemID] then
          byId[itemID] = {
            itemId = itemID,
            name = nm or SafeItemName(itemID) or ("Item " .. itemID),
            icon = ic, count = 0,
          }
          order[#order + 1] = byId[itemID]
        end
        byId[itemID].count = byId[itemID].count + sc
      end
    end
  end
  table.sort(order, function(a, b) return a.name < b.name end)
  return order
end

-- The custom-item add path (extracted 1.5.0 from the Add Item
-- tab's Add button so the Shift+Alt+click bag gesture adds items
-- through the exact same code — same duplicate guard, same
-- messages). mode defaults to the Add Item tab's current
-- Low/Goal toggle; the gesture passes "low" explicitly.
local function AddCustomItem(itemId, name, icon, mode)
  local cdb = BRM.CharDB()
  for _, c in ipairs(cdb.customs) do
    if c.kind == "item" and c.itemId == itemId then
      BRM.Print("already tracking " .. name .. ".")
      return
    end
  end
  mode = mode or addItemMode
  if mode == "cd" and not (BRM.ItemUseSpell
     and BRM.ItemUseSpell(itemId)) then
    BRM.Print(name .. " has no use effect — cooldown watch"
      .. " needs an item you can use.")
    return
  end
  cdb.customs[#cdb.customs + 1] = {
    kind = "item", label = name, itemId = itemId,
    icon = icon, min = 1, mode = mode, enabled = true,
  }
  if mode == "cd" then
    BRM.Print("now tracking " .. name ..
      " by cooldown — it will alert when the cooldown" ..
      " finishes and it's ready to use again.")
  elseif mode == "goal" then
    BRM.Print("now tracking " .. name ..
      " as a goal — set the target count ('goal at') in the " ..
      "Reminders tab.")
  else
    BRM.Print("now tracking " .. name ..
      " — set its 'warn below' count in the Reminders tab.")
  end
  BRM.Evaluate()
end
BRM.AddCustomItem = AddCustomItem

-- (1.6.44) Complete an armed item link: the quick-add
-- gesture landed on an item while a custom buff row was
-- waiting for its granting item. Validates the custom is
-- still there and still a buff (the player may have
-- deleted it mid-gesture), then stores the item on it —
-- ConfigureCast's custom-link arm does the rest.
local function CompleteItemLink(itemId, name)
  local idx = BRM.linkArmedFor
  BRM.linkArmedFor = nil
  -- (1.6.45) A guided arm that completes here is finished:
  -- drop its bookkeeping and hide the prompt.
  EndGuidedLink(false)
  local c = idx and BRM.CharDB().customs[idx]
  if not c or c.kind ~= "buff" then
    BRM.Print("That reminder is gone — link cancelled.")
    RenderReminders()
    return
  end
  c.useItemId = itemId
  BRM.Print("Linked " .. name .. " to "
    .. (c.label or c.name or "custom")
    .. " — its reminder click will use the item.")
  BRM.Evaluate()
  -- (1.6.45) pcall'd: the guided arm can complete in a
  -- session where the options panel was never opened, so
  -- its list may not exist — the link itself is already
  -- stored above and must not error on the repaint.
  pcall(RenderReminders)
end

-- (1.6.44) The quick-add handlers' shared tail: while a
-- link capture is armed, the gesture completes the link;
-- otherwise it adds a custom item, exactly as before.
local function QuickAddItem(itemId, name, icon)
  -- (1.6.45) A guided arm past its 60 seconds is over,
  -- even if nothing has consulted it since: this click
  -- then adds the item, exactly as an unarmed click does.
  if BRM.guidedLinkExpires
     and GetTime() >= BRM.guidedLinkExpires then
    EndGuidedLink(true)
  end
  if BRM.linkArmedFor then
    CompleteItemLink(itemId, name)
  else
    AddCustomItem(itemId, name, icon, "low")
  end
end

local function RenderAddItem()
  itemList.data = BagItems()
  itemList.fill = function(row, item)
    if not row.built then
      row.built = true
      row.tex = row:CreateTexture(nil, "ARTWORK")
      row.tex:SetSize(20, 20)
      row.tex:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
      row.label = MakeLabel(row, "", 26, -6)
      row.addBtn = MakeButton(row, "Add", 52, 20)
      row.addBtn:SetPoint("TOPLEFT", row, "TOPLEFT", 472, -2)
    end
    row.tex:SetTexture(item.icon or FALLBACK_ICON)
    row.label:SetText(item.name .. "  x" .. item.count)
    row.addBtn:SetScript("OnClick", function()
      AddCustomItem(item.itemId, item.name, item.icon)
    end)
  end
  RenderList(itemList)
end

-- ------------------------------------------------- quick-add (1.5.0) ----
-- Shift+Alt+click quick-add (Feature 2 — Jason's chosen gesture,
-- 2026-11-26, picked so it cannot interfere with other addons:
-- Molinari owns plain Alt in the bags, the game owns plain
-- Shift, so IRS requires BOTH together). Three surfaces, all
-- hooked with HookScript, which runs AFTER the default handler
-- and never replaces or consumes it — when the gesture doesn't
-- match, the hook does literally nothing and the click behaves
-- exactly as stock:
--   * a buff icon currently on the player (a button somewhere
--     under BuffFrame)
--       -> track that buff (the AddCustomBuff path)
--   * a spellbook spell button (under PlayerSpellsFrame in
--     this client — SpellBookFrame is nil here; the walk also
--     covers SpellBookFrame for variants that keep it)
--       -> track that spell (same path)
--   * a bag item button (under a ContainerFrame<N> window or
--     ContainerFrameCombinedBags; 1.6.30: also Bagnon's
--     BagnonInventory1 / BagnonBank1 windows)
--       -> track that item (the AddCustomItem path, warn-below 1)
--   * an equipment slot on the character sheet (under
--     PaperDollItemsFrame; 1.6.31, Jason's request)
--       -> track the equipped item (same AddCustomItem path)
-- Buttons are discovered by walking those frame trees (1.6.12):
-- the classic global names (BuffButton0..31, SpellButton1..12,
-- ContainerFrame<N>Item<M>) do not exist in the Forever client
-- — Jason's in-game probe found zero frames under all three —
-- so the 1.5.0 name-based installer hooked nothing there. The
-- name pass is kept for client variants that do expose them.
-- Action-bar buttons are deliberately NOT hooked: they are
-- secure, a modified click there is a cast, and hooking them
-- risks taint for zero benefit. The Learn Next Buff flow stays
-- as the fallback for buffs you don't have and can't cast.
-- Spell resolution follows the vendored peer pattern (Dyre's
-- Seals): C_SpellBook.GetSpellBookItemInfo(slot,
-- Enum.SpellBookSpellBank.Player) — with the classic global
-- name lookup as fallback. Hooks install at login and retry on
-- bag updates, panel opens, and container-window shows, because
-- the Blizzard UI creates spellbook/bag buttons lazily.
-- Everything is type/pcall guarded: a surface that doesn't
-- exist in this client is skipped silently, never errored on.
-- (1.6.13) Round 3, from Jason's second probe round
-- (2026-11-27): the pooled aura buttons carry their aura in a
-- plain `buttonInfo` table (index within the filter, auraType,
-- auraInstanceID), and Blizzard's GetID override on them reads
-- that table — throwing when it is nil (inactive pooled
-- buttons) and returning nil for Buff entries (they carry no
-- ID field; the TempEnchant button's carries ID=16 and no
-- index). The 1.6.12 handler's bare GetID call therefore fell
-- back to aura index 1 on every buff click and reported
-- Jason's first buff (Demon Armor) whichever icon he clicked.
-- The handlers below read the buttons' own data first and
-- pcall every foreign call, GetID included.

local function QuickAddGesture(button)
  if button ~= "LeftButton" then return false end
  if InCombatLockdown() then return false end
  if not (IsShiftKeyDown and IsShiftKeyDown()) then return false end
  if not (IsAltKeyDown and IsAltKeyDown()) then return false end
  if IsControlKeyDown and IsControlKeyDown() then return false end
  return true
end

-- (1.6.13) Foreign-button reads, defensive by design: pooled
-- buttons in this client override methods (BuffFrame's GetID
-- reads buttonInfo and throws when it is nil) and plain field
-- reads can meet secret values. Every read the quick-add
-- handlers make goes through one of these: pcall-guarded, and
-- secret values treated as absent (canaccessvalue is the same
-- guard the aura scan above uses).
local function QAField(btn, key)
  if btn == nil then return nil end
  local ok, v = pcall(function() return btn[key] end)
  if ok then return v end
  return nil
end

local function QAUsable(v)
  if v == nil then return nil end
  if not canaccessvalue(v) then return nil end
  return v
end

local function QAUsableNumber(v)
  v = QAUsable(v)
  if type(v) == "number" then return v end
  return nil
end

local function OnAuraButtonClick(btn, button)
  if not QuickAddGesture(button) then return end
  -- (1.6.45) A fresh buff gesture supersedes a live guided
  -- arm: the arm ends here, and this click's own creation
  -- may arm a new one below.
  EndGuidedLink(true)
  if not C_UnitAuras then return end
  local aura = nil
  -- Primary (1.6.13): the button's own buttonInfo — the only
  -- place this client actually records which aura a pooled
  -- buff button is showing (Jason's probe, 2026-11-27: index
  -- 1..6 across his Buff buttons, auraType "Buff", an
  -- auraInstanceID each; the TempEnchant button instead
  -- carries ID=16, auraType "TempEnchant", and no index).
  local info = QAField(btn, "buttonInfo")
  if type(info) == "table" then
    -- A buttonInfo naming any other aura type settles the
    -- click: temp enchants and debuffs are not quick-add
    -- buffs, whatever their other fields say.
    local auraType = QAUsable(QAField(info, "auraType"))
    if auraType ~= nil and auraType ~= "Buff" then return end
    local instID = QAUsableNumber(QAField(info, "auraInstanceID"))
    if instID and C_UnitAuras.GetAuraDataByAuraInstanceID then
      local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID,
        "player", instID)
      if ok and a and a.name and canaccessvalue(a.name) then
        aura = a
      end
    end
    if not aura then
      local idx = QAUsableNumber(QAField(info, "index"))
      if idx and C_UnitAuras.GetAuraDataByIndex then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex,
          "player", idx, "HELPFUL")
        if ok and a and a.name and canaccessvalue(a.name) then
          aura = a
        end
      end
    end
  end
  if not aura and C_UnitAuras.GetAuraDataByIndex then
    -- Final fallback for client variants without buttonInfo:
    -- the classic ID chain (BuffButton IDs are 0-based in the
    -- classic layout this UI descends from; C_UnitAuras is
    -- 1-based — try the raw ID, then ID + 1). The GetID call
    -- itself is pcall'd, never bare: on Forever buff buttons
    -- it can throw, and a hook handler must never surface an
    -- error.
    local okID, rawID = pcall(function() return btn:GetID() end)
    local id = (okID and QAUsableNumber(rawID)) or 0
    for _, idx in ipairs({ id, id + 1 }) do
      if idx >= 1 then
        local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex,
          "player", idx, "HELPFUL")
        if ok and a and a.name and canaccessvalue(a.name) then
          aura = a break
        end
      end
    end
  end
  if not aura then return end
  local spellId = aura.spellId
  if spellId and not canaccessvalue(spellId) then spellId = nil end
  local newIdx = AddCustomBuff(aura.name, spellId, aura.icon)
  -- (1.6.45) Guided item-link: only a custom this click
  -- actually created can arm, and only when the trigger's
  -- two conditions hold (see MaybeArmGuidedLink).
  if newIdx then MaybeArmGuidedLink(newIdx, aura) end
end

-- Resolve a spellbook slot to a custom, through the peer
-- pattern (Dyre's Seals): C_SpellBook item info first, the
-- classic name lookup behind it. Returns true when the slot
-- resolved (AddCustomBuff owns the tracked/already message).
local function AddSpellBySlot(slot)
  if C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
    local bank = Enum and Enum.SpellBookSpellBank
      and Enum.SpellBookSpellBank.Player
    local ok, info = pcall(C_SpellBook.GetSpellBookItemInfo, slot, bank)
    if ok and type(info) == "table" and info.name
       and canaccessvalue(info.name) then
      AddCustomBuff(info.name, QAUsableNumber(info.spellID),
        QAUsableNumber(info.iconID))
      return true
    end
  end
  if _G.GetSpellBookItemName then
    local ok, nm = pcall(_G.GetSpellBookItemName, slot,
      _G.BOOKTYPE_SPELL or "spell")
    if ok and nm and canaccessvalue(nm) then
      if C_Spell and C_Spell.GetSpellInfo then
        local ok2, res = pcall(C_Spell.GetSpellInfo, nm)
        if ok2 and type(res) == "table" and res.name then
          AddCustomBuff(res.name, QAUsableNumber(res.spellID),
            QAUsableNumber(res.iconID))
          return true
        end
      end
      AddCustomBuff(nm, nil, nil)
      return true
    end
  end
  return false
end

-- A spellbook display name can carry its rank ("Shadow
-- Bolt(Rank 2)"); a custom must carry the base name or it
-- would never match the live aura of that name. Strip exactly
-- a trailing parenthesised rank suffix; any other name is
-- left untouched.
local function StripRankSuffix(name)
  if type(name) ~= "string" then return name end
  return (name:gsub("%s*%(Rank%s+%d+%)$", ""))
end

-- Validate a spell NAME candidate the way the Add By Name
-- flow does (ManualAddBuff): the name must resolve through
-- C_Spell.GetSpellInfo — in this client a name lookup only
-- resolves spells in the player's spellbook — before
-- anything is tracked. Unlike ManualAddBuff this is silent
-- on failure: a click hook meets plenty of named frames
-- that are not spells (chrome has names too), and an
-- unvalidated name is never added blind. Returns true when
-- a custom was added.
local function AddSpellByName(name)
  if type(name) ~= "string" then return false end
  name = StripRankSuffix(name)
  if name == "" then return false end
  if not (C_Spell and C_Spell.GetSpellInfo) then return false end
  local ok, res = pcall(C_Spell.GetSpellInfo, name)
  if ok and type(res) == "table" and res.name
     and canaccessvalue(res.name) then
    AddCustomBuff(res.name, QAUsableNumber(res.spellID),
      QAUsableNumber(res.iconID))
    return true
  end
  return false
end

local function OnSpellButtonClick(btn, button)
  if not QuickAddGesture(button) then return end
  -- (1.6.45) A spellbook gesture is not the completing
  -- item click: it ends a live guided arm.
  EndGuidedLink(true)
  -- (1.6.13) Resolution walks the shapes the spell might
  -- arrive in — first success wins, every step guarded,
  -- total failure a silent no-op. The order follows Jason's
  -- probe evidence (2026-11-27), strongest source first.
  -- The parent item frame is read once, up front: both
  -- leading sources live on it.
  local okP, parent = pcall(function() return btn:GetParent() end)
  if not okP then parent = nil end
  local pInfo = parent and QAField(parent, "spellBookItemInfo")
  -- (a) PROBED primary: the spell ITEM frame (the clicked
  -- button's parent — a plain Frame named after the spell)
  -- carries the data. The Demon Armor item's dump read
  -- slotIndex=17 and spellBookItemInfo=table, the table's
  -- fields verbatim: "skillLineIndex=2 itemType=1
  -- isOffSpec=false subName=Rank 2 actionID=1086
  -- name=Demon Armor iconID=136185 isPassive=false
  -- spellID=1086" — the name CLEAN (the rank lives in
  -- subName), spellID the displayed rank's own id, which is
  -- exactly the identity a reminder tracks. (The earlier
  -- field hunt found no such table because it searched the
  -- child BUTTONS; the field lives on the parents.) The
  -- rank-suffix strip stays as a defence for shapes whose
  -- name does carry one.
  if type(pInfo) == "table" then
    local nm = QAUsable(QAField(pInfo, "name"))
    if type(nm) == "string" then nm = StripRankSuffix(nm) end
    if type(nm) == "string" and nm ~= "" then
      AddCustomBuff(nm,
        QAUsableNumber(QAField(pInfo, "spellID"))
          or QAUsableNumber(QAField(pInfo, "spellId")),
        QAUsableNumber(QAField(pInfo, "iconID"))
          or QAUsableNumber(QAField(pInfo, "icon")))
      return
    end
  end
  -- (b) Slot resolution through the existing machinery,
  -- fed from the parent first (its slotIndex is part of the
  -- probed dump), then the button's own slot fields, then
  -- either info table's slotIndex.
  local bInfo = QAField(btn, "spellBookItemInfo")
  local slot = (parent
      and QAUsableNumber(QAField(parent, "slotIndex")))
    or QAUsableNumber(QAField(btn, "slotIndex"))
    or QAUsableNumber(QAField(btn, "slot"))
    or (type(pInfo) == "table"
      and QAUsableNumber(QAField(pInfo, "slotIndex")))
    or (type(bInfo) == "table"
      and QAUsableNumber(QAField(bInfo, "slotIndex")))
  if slot and AddSpellBySlot(slot) then return end
  -- (c) PROBED fallback: the item frame is NAMED after the
  -- spell and the button is its unnamed child — the hover
  -- probe's parent chain read "? < Demon Armor < ? < ? < ?
  -- < PlayerSpellsFrame < UIParent". The button's own name
  -- first, then the parent's; each is a mere candidate and
  -- must validate against the spellbook (AddSpellByName)
  -- before anything is tracked — chrome frames have names
  -- too, and an unvalidated name is never added blind.
  local okN, ownName = pcall(function() return btn:GetName() end)
  if okN and AddSpellByName(QAUsable(ownName)) then return end
  if parent then
    local okPN, parentName = pcall(function()
      return parent:GetName() end)
    if okPN and AddSpellByName(QAUsable(parentName)) then
      return
    end
  end
  -- (d) A spellBookItemInfo table on the BUTTON itself (a
  -- candidate source kept in the chain; the probed buttons
  -- carry none — theirs is on the parent, step (a)).
  if type(bInfo) == "table" then
    local nm = QAUsable(QAField(bInfo, "name"))
    if type(nm) == "string" then nm = StripRankSuffix(nm) end
    if type(nm) == "string" and nm ~= "" then
      AddCustomBuff(nm,
        QAUsableNumber(QAField(bInfo, "spellID"))
          or QAUsableNumber(QAField(bInfo, "spellId")),
        QAUsableNumber(QAField(bInfo, "iconID"))
          or QAUsableNumber(QAField(bInfo, "icon")))
      return
    end
  end
  -- (e) A bare spellID / spellId field on the button:
  -- resolve the name through the spell API.
  local directID = QAUsableNumber(QAField(btn, "spellID"))
    or QAUsableNumber(QAField(btn, "spellId"))
  if directID then
    if C_Spell and C_Spell.GetSpellInfo then
      local ok, res = pcall(C_Spell.GetSpellInfo, directID)
      if ok and type(res) == "table" and res.name
         and canaccessvalue(res.name) then
        AddCustomBuff(res.name, directID,
          QAUsableNumber(res.iconID))
        return
      end
    end
    if C_Spell and C_Spell.GetSpellName then
      local ok, nm = pcall(C_Spell.GetSpellName, directID)
      if ok and nm and canaccessvalue(nm) then
        AddCustomBuff(nm, directID, nil)
        return
      end
    end
  end
  -- (f) The classic per-button slot query.
  if _G.SpellBook_GetSpellBookSlot then
    local ok, s = pcall(_G.SpellBook_GetSpellBookSlot, btn)
    local sNum = ok and QAUsableNumber(s) or nil
    if sNum and AddSpellBySlot(sNum) then return end
  end
  -- (g) The button's ID read as a slot — pcall'd like every
  -- foreign call in these handlers (a pooled button's GetID
  -- can throw on this client; see the aura handler).
  local okID, gid = pcall(function() return btn:GetID() end)
  local gNum = okID and QAUsableNumber(gid) or nil
  if gNum then AddSpellBySlot(gNum) end
end

local function OnBagButtonClick(btn, button)
  if not QuickAddGesture(button) then return end
  local bag = nil
  if type(btn.GetBagID) == "function" then
    local ok, b = pcall(btn.GetBagID, btn)
    if ok then bag = b end
  end
  if bag == nil then
    local p = type(btn.GetParent) == "function" and btn:GetParent()
    if p and type(p.GetID) == "function" then bag = p:GetID() end
  end
  local slot = type(btn.GetID) == "function" and btn:GetID()
  if bag == nil or not slot then return end
  if not (C_Container and C_Container.GetContainerItemInfo) then return end
  local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
  if not ok or type(info) ~= "table" then return end
  -- (1.6.47) The pcall guarded the CALL; the fields get the
  -- same treatment as the QA helpers above before any use.
  local itemID = QAUsableNumber(info.itemID)
  if not itemID then return end
  local name = (type(info.itemName) == "string"
    and canaccessvalue(info.itemName)) and info.itemName or nil
  name = name or SafeItemName(itemID) or ("Item " .. itemID)
  QuickAddItem(itemID, name, QAUsableNumber(info.iconFileID))
end

-- (1.6.31) The character-sheet surface — Jason asked for
-- the gesture on EQUIPPED items too. His probes
-- (2026-11-28) mapped the Forever paperdoll: slot buttons
-- named Character<Slot>Slot under PaperDollItemsFrame,
-- GetID() returning the inventory slot (13 = Trinket0),
-- and GetInventoryItemID("player", 13) returning 280766 —
-- the Satchel of Potions he had equipped. The handler
-- resolves exactly that way, with the slot range-guarded
-- to 1..19: other addons hang buttons off the doll (the
-- Pawn button sits under CharacterFrame on Jason's own
-- sheet), and a foreign button's ID must never resolve
-- into a tracked item. And the count CAN see equipment:
-- Jason's live check (2026-11-28) showed the equipped
-- satchel's row reading "ok" — in this client
-- C_Item.GetItemCount counts the worn copy too, so a
-- trinket tracked from its slot stays quiet while worn
-- and warns when it is neither worn nor bagged. (An
-- earlier bags-only assumption here was wrong; the
-- game settled it.)
local function OnPaperDollButtonClick(btn, button)
  if not QuickAddGesture(button) then return end
  local okID, rawSlot = pcall(function() return btn:GetID() end)
  local slot = okID and QAUsableNumber(rawSlot) or nil
  if not slot or slot < 1 or slot > 19 then return end
  if not GetInventoryItemID then return end
  local ok, rawItem = pcall(GetInventoryItemID, "player", slot)
  local itemID = ok and QAUsableNumber(rawItem) or nil
  if not itemID then return end
  local name = nil
  if C_Item and C_Item.GetItemNameByID then
    local okN, n = pcall(C_Item.GetItemNameByID, itemID)
    if okN and type(n) == "string" and canaccessvalue(n) then
      name = n
    end
  end
  name = name or ("Item " .. itemID)
  local icon = nil
  if C_Item and C_Item.GetItemIconByID then
    local okI, ic = pcall(C_Item.GetItemIconByID, itemID)
    if okI then icon = QAUsableNumber(ic) end
  end
  QuickAddItem(itemID, name, icon)
end

local function HookQuickAdd(btn, handler)
  if not btn or btn.__irsQuickAdd then return end
  -- Only Button-family objects can take an OnClick script (1.6.2
  -- hotfix). Plain Frames expose HookScript as a method but THROW
  -- on "OnClick" in the real client — and the container-children
  -- scan below feeds this function every child of each bag window,
  -- including decorative NineSlice template frames. In 1.6.1 that
  -- throw escaped InstallQuickAddHooks inside ToggleOptions
  -- (which called the installer before Show), so the options
  -- panel never opened, from the minimap button or /irs alike
  -- (Jason's BugSack, 2026-11-26). Filter by object type first,
  -- pcall the hook itself, and mark the button ONLY after the
  -- hook actually lands — a button that refuses stays retryable
  -- on the next install pass instead of permanently skipped.
  if type(btn.GetObjectType) ~= "function" then return end
  local okT, otype = pcall(btn.GetObjectType, btn)
  if not okT or (otype ~= "Button" and otype ~= "CheckButton") then
    return
  end
  if type(btn.HookScript) ~= "function" then return end
  local ok = pcall(btn.HookScript, btn, "OnClick", handler)
  if ok then btn.__irsQuickAdd = true end
end

-- (1.6.12) Discovery walks the real frame trees. The 1.5.0
-- installer found its buttons by GLOBAL NAME (BuffButton0..31,
-- SpellButton1..12, ContainerFrame<N>Item<M>) — and Jason's
-- in-game probe (2026-11-27) proved the Forever client creates
-- ZERO frames under those names ("Buff 0 0 / Spell 0 0 /
-- Bag 0 0"). The buttons exist, but as unnamed descendants of
-- BuffFrame / SpellBookFrame / the container windows (pooled,
-- nested — the one-level children scan this replaces never
-- reached the combined-bags item buttons), so the installer
-- hooked nothing and the feature was dead on arrival; the
-- harness stub had provided the globals, the same
-- harness-vs-client gap as the 1.6.2 HookScript lesson.
-- (1.6.13: the spell walk covers PlayerSpellsFrame as well —
-- SpellBookFrame does not exist in this client at all.) The
-- walk offers the root and every descendant to HookQuickAdd,
-- whose 1.6.2 guards are unchanged (Button/CheckButton only,
-- pcall'd hook, marked only after success); pooled buttons
-- persist across walks, so re-walking is cheap and cannot
-- double-hook. Depth is capped and a seen-set breaks cycles:
-- foreign frame trees are not ours to trust.
local QA_WALK_DEPTH = 6
local function WalkQuickAdd(root, handler, depth, seen)
  if not root or depth > QA_WALK_DEPTH then return end
  if seen[root] then return end
  seen[root] = true
  HookQuickAdd(root, handler)
  if type(root.GetChildren) ~= "function" then return end
  local ok, kids = pcall(function() return { root:GetChildren() } end)
  if not ok or not kids then return end
  for _, kid in ipairs(kids) do
    local kt = type(kid)
    if kt == "table" or kt == "userdata" then
      WalkQuickAdd(kid, handler, depth + 1, seen)
    end
  end
end

local spellBookHooked = false
local playerSpellsHooked = false
local containerShowHooked = {}
local InstallQuickAddHooks -- forward declaration: the OnShow
-- closures below re-run the installer, so they must capture
-- this local rather than a global of the same name.
local function HookContainerShow(frame)
  if not frame or containerShowHooked[frame] then return end
  if type(frame.HookScript) ~= "function" then return end
  containerShowHooked[frame] = true
  -- OnShow is a plain-Frame script (unlike OnClick), so this
  -- hook is legal on the container windows themselves. Bag
  -- buttons are created lazily when a bag first opens, and
  -- BAG_UPDATE_DELAYED may not fire on that first open — the
  -- container's own OnShow is the reliable re-walk trigger
  -- (1.6.12). Guarded per frame, like spellBookHooked.
  pcall(frame.HookScript, frame, "OnShow",
    function() pcall(InstallQuickAddHooks) end)
end

InstallQuickAddHooks = function()
  -- Legacy global-name pass, kept for client variants that do
  -- expose the classic names; on the Forever client every one
  -- of these lookups is nil and the walks below do the work.
  for i = 0, 31 do HookQuickAdd(_G["BuffButton" .. i], OnAuraButtonClick) end
  for i = 1, 12 do
    HookQuickAdd(_G["SpellButton" .. i], OnSpellButtonClick)
  end
  for f = 1, 13 do
    for j = 1, 36 do
      HookQuickAdd(_G["ContainerFrame" .. f .. "Item" .. j],
        OnBagButtonClick)
    end
  end
  WalkQuickAdd(_G.BuffFrame, OnAuraButtonClick, 0, {})
  WalkQuickAdd(_G.SpellBookFrame, OnSpellButtonClick, 0, {})
  -- (1.6.13) The Forever spellbook lives under
  -- PlayerSpellsFrame — SpellBookFrame is nil there (Jason's
  -- probe errored indexing it), so the 1.6.12 walk never
  -- reached a single real spell button. Both roots are
  -- walked; whichever a client variant lacks reads nil and
  -- the walk skips it.
  WalkQuickAdd(_G.PlayerSpellsFrame, OnSpellButtonClick, 0, {})
  for f = 1, 13 do
    local cf = _G["ContainerFrame" .. f]
    WalkQuickAdd(cf, OnBagButtonClick, 0, {})
    HookContainerShow(cf)
  end
  WalkQuickAdd(_G.ContainerFrameCombinedBags, OnBagButtonClick, 0, {})
  HookContainerShow(_G.ContainerFrameCombinedBags)
  -- (1.6.30) BAGNON roots. Jason's bags are Bagnon, whose
  -- buttons live under BagnonInventory1 / BagnonBank1 —
  -- outside every root above, so the bag gesture was dead
  -- for him on every item (his potion test, 2026-11-28).
  -- His probes proved the stock handler serves Bagnon
  -- buttons unchanged: GetBagID() returns the bag, GetID()
  -- the slot, and C_Container.GetContainerItemInfo on the
  -- pair names the displayed item — cross-checked against
  -- the button's own info table and C_Item.GetItemNameByID
  -- (item 1710 = Greater Healing Potion, three sources in
  -- agreement). So this is discovery only: walk both roots,
  -- with the same OnShow re-walk the stock containers get
  -- (Bagnon builds its buttons lazily too). No Bagnon, both
  -- globals read nil and the walks skip silently.
  WalkQuickAdd(_G.BagnonInventory1, OnBagButtonClick, 0, {})
  HookContainerShow(_G.BagnonInventory1)
  WalkQuickAdd(_G.BagnonBank1, OnBagButtonClick, 0, {})
  HookContainerShow(_G.BagnonBank1)
  -- (1.6.31) The character sheet: equipment slots under
  -- PaperDollItemsFrame get the paperdoll handler (see
  -- OnPaperDollButtonClick for the probe evidence), with
  -- PaperDollFrame's OnShow as the re-walk trigger — the
  -- doll is exactly where the gesture happens.
  WalkQuickAdd(_G.PaperDollItemsFrame, OnPaperDollButtonClick, 0, {})
  HookContainerShow(_G.PaperDollFrame)
  local sbf = _G.SpellBookFrame
  if sbf and type(sbf.HookScript) == "function"
     and not spellBookHooked then
    spellBookHooked = true
    -- pcall-wrapped (1.6.2): the installer touches foreign UI
    -- objects and must never surface an error, whatever it meets.
    sbf:HookScript("OnShow", function() pcall(InstallQuickAddHooks) end)
  end
  -- (1.6.13) Same OnShow re-install for PlayerSpellsFrame:
  -- its spell buttons are created when the book is opened,
  -- which is exactly when its OnShow fires.
  local psf = _G.PlayerSpellsFrame
  if psf and type(psf.HookScript) == "function"
     and not playerSpellsHooked then
    playerSpellsHooked = true
    pcall(psf.HookScript, psf, "OnShow",
      function() pcall(InstallQuickAddHooks) end)
  end
end
BRM.InstallQuickAddHooks = InstallQuickAddHooks

local quickEv = CreateFrame("Frame")
quickEv:RegisterEvent("PLAYER_LOGIN")
quickEv:RegisterEvent("BAG_UPDATE_DELAYED")
-- (1.6.14) PlayerSpellsFrame is created late — the spellbook
-- UI is load-on-demand, so at PLAYER_LOGIN (and every other
-- pass before the book first loads) the frame does not exist:
-- the spell walk found nothing AND the OnShow re-install hook
-- was never attached — a chicken-and-egg miss. Jason's probe
-- on 1.6.13, hovering the Demon Armor spellbook button,
-- printed "child nil Button parent nil Frame": a hookable
-- Button under a plain Frame, NEITHER carrying __irsQuickAdd.
-- ADDON_LOADED breaks the cycle: when the spellbook's owning
-- addon loads, the frame exists, and this pass walks its
-- buttons and attaches the OnShow hook, covering that open
-- and every later one. Any addon name triggers the pass —
-- the walk is __irsQuickAdd-guarded, so repeat passes are
-- cheap no-ops on surfaces already hooked.
quickEv:RegisterEvent("ADDON_LOADED")
quickEv:SetScript("OnEvent", function() pcall(InstallQuickAddHooks) end)

-- ------------------------------------------------------------- panel ----

local function ShowTab(name)
  currentTab = name
  if CloseFoodMenu then CloseFoodMenu() end -- the food menu (1.6.0)
  for k, frame in pairs(content) do frame:SetShown(k == name) end
  -- (1.6.22) The active tab wears the gold underline and the
  -- brighter text; the rest sit at the dimmer shade.
  for tabName, b in pairs(tabButtons) do
    if b._tabUnderline then
      b._tabUnderline:SetShown(tabName == name)
    end
    if b._label then
      if tabName == name then b._label:SetTextColor(1, 0.87, 0.60)
      else b._label:SetTextColor(0.70, 0.64, 0.55) end
    end
  end
  -- (1.2.0) Scrolling pages open at their own top (SOP §9):
  -- selecting About or What's New resets its scroll, so the
  -- first thing seen is the page's head, never a leftover
  -- position partway down.
  if name == "about" and BRM._aboutScroll then
    BRM._aboutScroll.ResetTop()
  elseif name == "whatsnew" and BRM._whatsNewScroll then
    BRM._whatsNewScroll.ResetTop()
  end
  if name == "reminders" then RenderReminders()
  elseif name == "addbuff" then RenderAddBuff()
  elseif name == "additem" then RenderAddItem()
  elseif name == "settings" and BRM._settingsControls then
    local gdb = BRM.GlobalDB()
    local sc = BRM._settingsControls
    sc.sound:SetChecked(gdb.sound)
    sc.scaleText:SetText(string.format("%.1f", gdb.scale or 1))
    sc.layoutBtn:SetText(gdb.layout == "list"
      and "Display: Vertical list" or "Display: Horizontal icons")
    sc.namesCheck:SetChecked(gdb.showNames)
    sc.pulseCheck:SetChecked(gdb.pulseMissing)
    sc.clickCastCheck:SetChecked(gdb.clickCast)
    sc.hideCombatCheck:SetChecked(gdb.hideCombat)
    sc.hideRestingCheck:SetChecked(gdb.hideResting)
    sc.hideTaxiCheck:SetChecked(gdb.hideTaxi)
    sc.hideMountedCheck:SetChecked(gdb.hideMounted)
    sc.minimapCheck:SetChecked(gdb.minimapShow)
    if sc.vendorRepairCheck then
      sc.vendorRepairCheck:SetChecked(gdb.vendorAutoRepair)
      sc.vendorGuildCheck:SetChecked(gdb.vendorGuildRepair)
      sc.vendorSellCheck:SetChecked(gdb.vendorAutoSell)
    end
    if not sc.sizeBox:HasFocus() then -- Fix H focus guard
      sc.sizeBox:SetText(tostring(gdb.iconSize or 36))
    end
    if not sc.spacingBox:HasFocus() then
      sc.spacingBox:SetText(tostring(gdb.spacing or 4))
    end
  end
end

-- Full-inner-width wrapped labels, re-widthed by LayoutPanel
-- when the panel is resized (Feature 1).
local wideLabels = {}

-- Reflow the panel at its current size (1.5.0, Feature 1):
-- content frames, list viewports and scrollbars, row widths
-- (via the next render), and the wide wrapped labels all derive
-- from the panel's size, so growing the window shows more rows
-- and wider text instead of dead space. Content geometry:
-- width = panel - 16 (8px backdrop insets each side), height =
-- panel - 154 (100 top for title/tabs, 54 bottom band;
-- the top grew from 76 in 1.6.15 when the header banner did).
local function LayoutPanel()
  if not panel then return end
  local contentW = panel:GetWidth() - 16
  local contentH = panel:GetHeight() - 154
  for _, f in pairs(content) do f:SetSize(contentW, contentH) end
  for _, fs in ipairs(wideLabels) do fs:SetWidth(contentW - 32) end
  for _, list in pairs(BRM._lists or {}) do
    local vh = contentH - list.topOff - list.bottomOff
    list.viewport:SetSize(contentW - 20, vh)
    list.bar:ClearAllPoints()
    list.bar:SetPoint("TOPLEFT", list.parent, "TOPLEFT",
      contentW - 12, -list.topOff)
    list.bar:SetSize(10, vh)
    if list.fill then RenderList(list) end
  end
  for _, ps in ipairs(pageScrolls) do
    ps.child:SetWidth(contentW)
    ps.bar:ClearAllPoints()
    ps.bar:SetPoint("TOPLEFT", ps.parent, "TOPLEFT",
      contentW - 12, -8)
    ps.bar:SetSize(10, contentH - 16)
    ps.Sync()
  end
end

-- (1.6.46, HQ rider from the 1.6.45 gate) The panel
-- header's version comes from the .toc via
-- GetAddOnMetadata — the .toc is the single source for
-- the build number — falling back to BRM.VERSION if the
-- metadata read is unavailable or empty. Same guarded
-- pattern as Titan.lua's registry version.
local function HeaderVersion()
  local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata)
    or _G.GetAddOnMetadata
  if getMeta then
    local ok, v = pcall(getMeta, BRM.NAME, "Version")
    if ok and type(v) == "string" and v ~= "" then
      return v
    end
  end
  return BRM.VERSION
end

local function BuildPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "IdealReminderSystemOptions", UIParent,
    "BackdropTemplate")
  -- (1.6.15) Default height 560 → 584: the taller header
  -- banner moved the content area down 24, and the extra 24
  -- here hands that space straight back, so the content
  -- frames keep the exact size they have always had.
  -- (1.4.0) Default height 584 → 716, then (1.5.0)
  -- 716 → 744 for the Show vendor panel tick: the Settings
  -- VENDOR section ran past the panel's bottom border (live
  -- catch 2026-12-26, text outside the frame). Settings
  -- content ends at -602 from the content top; 744 puts
  -- the footer
  -- band clear below it. Saved heights clamp to the same
  -- floor so an older saved size cannot re-spill.
  panel:SetSize(580, 744)
  local gdbSize = BRM.GlobalDB()
  if gdbSize.panelW and gdbSize.panelH then
    panel:SetSize(gdbSize.panelW,
      math.max(744, gdbSize.panelH))
  end
  panel:SetPoint("CENTER")
  panel:SetBackdrop({
    -- (1.6.5) Dark textured background: the marbled DialogBox
    -- background rendered visibly LIGHTER than its tint in this
    -- client (1.6.3 and earlier); 1.6.4's flat WHITE8X8 gave the
    -- solid black Jason asked for, and he then asked for "a
    -- black with a light texture" — UI-DialogBox-Background-Dark
    -- is that marbled texture's dark sibling: natively charcoal
    -- with a subtle texture of its own. Border kept.
    -- (1.6.8) That texture's pattern turned out too faint to
    -- survive the fix for its other fault: over the opaque
    -- underlay 1.6.7 put beneath it (see below), the panel read
    -- as plain flat black — Jason's verdict on 1.6.7: "still
    -- looks flat black to me." (Part of what he had liked in
    -- 1.6.5 was the world ghosting through the leak.) A texture
    -- that faint cannot be both textured and opaque, so the
    -- texture changes: UI-Background-Marble, Blizzard's stone
    -- background with strong natural veining, tiled at 128 so
    -- the veins read at a natural scale, and tinted down to
    -- charcoal (see SetBackdropColor below). Border kept.
    bgFile = "Interface\\FrameGeneral\\UI-Background-Marble",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 128, edgeSize = 32,
    insets = { left = 8, right = 8, top = 8, bottom = 8 },
  })
  -- 1.4.0: the stock DialogBox background is translucent enough that
  -- nameplates and the world showed through and clashed with the
  -- text (Jason's first test). The alpha was near-opaque (0.98)
  -- through 1.6.5; 1.6.6 makes it fully opaque (1.0) — Jason's
  -- verdict on 1.6.5 was "not transparent at all, I don't like
  -- the transparency." The dark texture (1.6.5) supplies the
  -- darkness, so the tint is near-full strength in RGB and the
  -- texture remains visible.
  -- (1.6.7) And yet 1.6.6 still leaked: Jason's 2026-11-26
  -- screenshot shows a bright brazier shining through the list
  -- region. The 1.4.0 note above is the root cause, hiding in
  -- plain sight: in this client the DialogBox background
  -- TEXTURES carry baked-in alpha below 1.0, and a texture's
  -- alpha multiplies with the tint — so no SetBackdropColor
  -- alpha, 0.98 or 1.0, could ever make this backdrop fully
  -- opaque. The tint-only approach of 1.6.4–1.6.6 could never
  -- have fixed it. 1.6.7 kept this textured backdrop exactly
  -- as it is and puts a truly opaque underlay behind it (see
  -- the frame-level note below): the texture now blends over
  -- near-black instead of over the world.
  -- (1.6.8) The marble that replaces that texture (see
  -- SetBackdrop above) is natively light-medium grey, so the
  -- tint drops from near-full to 0.38: the stone base lands at
  -- dark charcoal — black to the eye — while the veining stays
  -- a visible step lighter instead of crushing into the
  -- underlay. Alpha stays exactly 1.0, and the underlay stays
  -- behind it as the opacity guarantee whatever this texture's
  -- own alpha does.
  panel:SetBackdropColor(0.38, 0.38, 0.38, 1.0)
  -- (1.2.0) The §2 inner sheet (Family Panel SOP §2, HQ gate
  -- catch 2026-12-19): a near-black sheet inside the frame,
  -- IDLE's construction exactly — a colour texture on
  -- BACKGROUND, inset 18 on every side. IRS's panel carried
  -- the marble backdrop but never the sheet; the sheet is
  -- the standard's inner surface, under the watermark and
  -- every content frame.
  local sheet = panel:CreateTexture(nil, "BACKGROUND")
  sheet:SetPoint("TOPLEFT", 18, -18)
  sheet:SetPoint("BOTTOMRIGHT", -18, 18)
  sheet:SetColorTexture(0.04, 0.04, 0.05, 0.97)
  BRM._panelSheet = sheet
  -- Nameplates over the panel (Fault 3, hardened 1.4.2): 1.4.1's
  -- DIALOG strata did NOT beat Forever's nameplates in Jason's
  -- retest — player and pet names drew all over the rows. TOOLTIP
  -- strata is what config panels that must beat nameplates use.
  -- (1.6.7) TOOLTIP strata alone was not enough either: Jason's
  -- 2026-11-26 screenshot (Dwarven District, on 1.6.6) shows his
  -- pet's name, his own name and his guild line printed across
  -- the Reminders rows. Forever's nameplates evidently compete
  -- inside/near TOOLTIP strata at frame levels above the panel's
  -- old default level, so they still crossed it. The panel now
  -- takes frame level 100 within TOOLTIP strata — above the
  -- nameplates — while GameTooltip (also TOOLTIP strata, shown
  -- later, on hover) still renders above the panel in practice.
  panel:SetFrameStrata("TOOLTIP")
  panel:SetFrameLevel(100)
  -- (1.6.7) The opaque underlay (see the baked-alpha root cause
  -- at SetBackdropColor above): a flat WHITE8X8 layer — that
  -- texture's alpha is full — anchored to the panel so it
  -- follows every move and resize, one frame level below it in
  -- the same strata, tinted near-black. The textured backdrop
  -- blends over this instead of over the world: textured black,
  -- zero see-through. Shown and hidden in lockstep with the
  -- panel (ToggleOptions, the Close button); it never takes
  -- the mouse, so it can't intercept clicks meant for the panel.
  panelUnderlay = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  panelUnderlay:SetFrameStrata("TOOLTIP")
  panelUnderlay:SetFrameLevel(99)
  panelUnderlay:SetAllPoints(panel)
  panelUnderlay:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
  })
  panelUnderlay:SetBackdropColor(0.02, 0.02, 0.02, 1.0)
  panelUnderlay:EnableMouse(false)
  panelUnderlay:Hide()
  BRM._panelUnderlay = panelUnderlay
  panel:SetMovable(true)
  panel:EnableMouse(true)
  panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", panel.StartMoving)
  panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
  -- Resizable (1.5.0, Feature 1): drag the bottom-right grip.
  -- The size persists in the global db (panelW/panelH) and is
  -- restored on open. Minimum is the original width (the row
  -- layouts are built against it) and a height that still shows
  -- five reminder rows; it can only grow from the default.
  if panel.SetResizable then panel:SetResizable(true) end
  if panel.SetResizeBounds then
    panel:SetResizeBounds(580, 744, 1200, 1000)
  elseif panel.SetMinResize then
    panel:SetMinResize(580, 744)
    if panel.SetMaxResize then panel:SetMaxResize(1200, 1000) end
  end
  panel:SetScript("OnSizeChanged", function() LayoutPanel() end)
  panel:Hide()

  -- Title header (1.6.9, replaced 1.6.10, restyled 1.6.15):
  -- 1.6.9's stock DialogBox header band was INVISIBLE in game
  -- (dark art, heavy alpha falloff, no contrast on the
  -- near-black marble), so 1.6.10 drew a solid dark-bronze
  -- band with gold pinstripes. Jason's verdict on that
  -- (2026-11-27): "okay, just a little plain" — the bronze
  -- sits too close in tone to the marble — and he noted
  -- IDLE's panel "has something" IRS doesn't, floating that
  -- the two headers should be similar. The comparison found
  -- three things: IDLE's banner is DEEP RED (real contrast),
  -- its title has a pale-gold SUBTITLE under it, and its
  -- panel carries a faint WATERMARK. So 1.6.15 makes the two
  -- headers the same recipe — Jason approved, Rose's pick:
  -- a deep-red banner (0.32, 0.07, 0.05, 0.92 — IDLE's exact
  -- values), gold title text (1, 0.82, 0 — IDLE's), a
  -- pale-gold subtitle (1, 0.87, 0.60 — IDLE's). The banner
  -- is taller than the old band (52 vs 36) to hold title +
  -- subtitle, anchored TOPLEFT/TOPRIGHT like IDLE's so it
  -- follows resizes; the tab row and content frames shift
  -- down 24 to clear it (tabs -44 → -68, content -76 →
  -- -100, LayoutPanel's top allowance 76 → 100). All plain
  -- colour/texture layers — no new files, no libraries,
  -- still featherweight.
  -- (1.6.18) The third element of IDLE's recipe — the
  -- centre-panel WATERMARK — is GONE, by Jason's call after
  -- a three-build trial: at IDLE's 0.05 alpha the
  -- pocketwatch was invisible in his client (as IDLE's eye
  -- has always been); at 0.15 (1.6.16) the icon file's
  -- square edge showed around the round watch; masked
  -- round with Blizzard's CircleMask (1.6.17) the icon's
  -- baked-in background still showed as a patch with
  -- straight edges — "those lines make it look funny".
  -- A 64px icon was never drawn to be a 280px backdrop.
  -- The shared header recipe is banner + subtitle; the
  -- watermark does not survive contact with the real
  -- client, here or (invisibly) in IDLE.
  -- (1.6.19) THE LAST SHOT, on Jason's "what if we come
  -- up with an Ideal watermark" and his "some mark for
  -- Ideal — you choose": a purpose-drawn IDEAL seal ships
  -- IN the addon (IdealMark.tga, drawn by Rose as line
  -- art: a double ring, IDEAL in letterspaced serif caps,
  -- a diamond above and below — a maker's mark for the
  -- whole Ideal line). It is white art on TRUE
  -- transparency — nothing is baked in behind it, so the
  -- square/patch failure modes of the game-icon attempts
  -- cannot exist — tinted gold here by vertex colour and
  -- shown at 0.14, a visible ghost. Agreed stopping rule:
  -- if this one doesn't sit right in Jason's client, the
  -- watermark idea dies for good.
  local watermark = panel:CreateTexture(nil, "ARTWORK")
  watermark:SetSize(300, 300)
  watermark:SetPoint("CENTER", 0, -20)
  watermark:SetTexture(
    "Interface\\AddOns\\IdealReminderSystem\\IdealMark")
  watermark:SetVertexColor(1, 0.82, 0.35)
  watermark:SetAlpha(0.14)
  -- (1.6.20) Draw layer ARTWORK, sublevel 7 — proven by
  -- Jason's live probes, not theory: at BACKGROUND (the
  -- 1.6.19 build) the seal was loaded, shown, correctly
  -- sized and alpha'd (his probe printed exactly that)
  -- yet never painted — in this client the panel's
  -- backdrop stack covers a loose-file texture sitting in
  -- the BACKGROUND layer. Lifting the LIVE texture to
  -- ARTWORK,7 with a /run made the seal appear in the
  -- panel instantly, ghosting over the marble and under
  -- the text (font strings are OVERLAY; rows and buttons
  -- are child frames, both still above it). So the build
  -- now creates it there directly.
  watermark:SetDrawLayer("ARTWORK", 7)
  BRM._panelWatermark = watermark
  -- (1.6.23) The flat banner becomes a DRAWN PLATE. Jason,
  -- next to the approved house mockup: the flat red "does
  -- not look like this... banner is still plain jane". So
  -- the banner is now shipped art (IdealBanner.tga, drawn
  -- by Rose in the v1 layout Jason chose: royal red —
  -- "gold and like a royal red", CoV's colours — with gold
  -- pinstripes and diamond medallions), shown through
  -- THREE texcoord slices of the one file: fixed 104px
  -- caps carry the medallions, the plain centre stretches,
  -- so resizing the panel can never distort the ornaments.
  -- The plate's top/bottom-centre diamonds could not live
  -- in the stretchable centre, so they are live rotated
  -- gold squares over the plate (the section-header
  -- trick). The title also changes to metallic gold
  -- (0.83, 0.69, 0.22) — Jason: "more gold than yellow".
  -- The seal in IdealMark.tga is redrawn bolder in the
  -- same pass (heavier rings, laurel branches — the
  -- mockup's recipe); its tint/alpha/geometry are
  -- unchanged. IdealBanner.tga is a NEW file: this build
  -- needs a full client restart on install to catalogue
  -- it (the seal-saga lesson).
  local bannerPath =
    "Interface\\AddOns\\IdealReminderSystem\\IdealBanner"
  local function BannerSlice(l, r)
    local t = panel:CreateTexture(nil, "ARTWORK")
    t:SetTexture(bannerPath)
    t:SetTexCoord(l, r, 0, 1)
    t:SetHeight(52)
    return t
  end
  local bLeft = BannerSlice(0, 0.125)
  bLeft:SetPoint("TOPLEFT", panel, "TOPLEFT", 20, -8)
  bLeft:SetWidth(104)
  local bRight = BannerSlice(0.875, 1)
  bRight:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -20, -8)
  bRight:SetWidth(104)
  local bCenter = BannerSlice(0.125, 0.875)
  bCenter:SetPoint("TOPLEFT", bLeft, "TOPRIGHT", 0, 0)
  bCenter:SetPoint("TOPRIGHT", bRight, "TOPLEFT", 0, 0)
  BRM._titleHeader = bCenter
  BRM._bannerSlices = { left = bLeft, center = bCenter,
    right = bRight }
  -- (1.6.24) Two fixes from Jason's in-game screenshot of
  -- 1.6.23, same night: (1) the live centre diamonds are
  -- GONE — at (0,-15) and (0,-53) they straddled the
  -- plate's edges and sat in the title/subtitle text
  -- ("those top and bottom diamonds in the way of text");
  -- a 52px banner with two text lines has no room for
  -- centre ornaments, full stop. (2) The plate art itself
  -- is redrawn (same file): the medallions' drawn SQUARE
  -- frames read in game as mismatched patches around the
  -- side diamonds ("squares around side diamonds"), so
  -- the squares are gone — bold gold diamonds with red
  -- cores float on the plate — and the pinstripes and
  -- medallions are drawn BOLDER, because fine detail
  -- dies in the squeeze to 52px (the pocketwatch lesson,
  -- again: judge art at display size, not at 2048 wide).

  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  -- (1.6.29) The title wears CINZEL — Jason's pick from
  -- six game-size font previews ("guild plaque"): engraved
  -- Roman capitals that match the IDEAL seal's lettering,
  -- over the new velvet plate (texture candidate B —
  -- colours kept: royal red and gold). The font ships in
  -- the addon folder (CinzelBold.ttf, SIL Open Font
  -- License — see OFL-Cinzel.txt) and is applied to the
  -- TITLE ONLY; the subtitle and everything below keep
  -- the stock fonts. Defensive: if the file ever fails
  -- to load, SetFont returns false and the title falls
  -- back to the stock large font instead of going blank.
  if not title:SetFont(
      "Interface\\AddOns\\IdealReminderSystem\\CinzelBold.ttf",
      20, "") then
    title:SetFontObject("GameFontNormalLarge")
  end
  -- (1.6.25) Title anchor -14 → -17: Jason, on 1.6.24 in
  -- game, found the text riding high into the plate's top
  -- pinstripe — and dropping the text alone put the
  -- subtitle into the bottom stripe, because the channel
  -- between the stripe groups was narrower than the
  -- two-line block. So the plate's stripes moved OUT to
  -- hug the banner's edges (art) and the block drops 3px
  -- to centre in the widened channel. The cap medallion
  -- diamonds are also gone from the plate in this build —
  -- Jason: at real panel widths they crowd the centred
  -- title ("remove the diamonds"); the plate stands on
  -- royal red, pinstripes and the gold title alone.
  title:SetPoint("TOP", panel, "TOP", 0, -17)
  -- (1.6.13) Jason: "get rid of options in headers and i
  -- thought it was to have the version number" — the title
  -- carries the version. (1.6.46) The header reads it from
  -- the .toc (HeaderVersion above), so the .toc is the one
  -- source the displayed number can come from.
  title:SetText(BRM.TITLE .. " v" .. HeaderVersion())
  title:SetTextColor(0.83, 0.69, 0.22) -- metallic gold (1.6.23)
  BRM._panelTitle = title

  local subtitle = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  subtitle:SetPoint("TOP", title, "BOTTOM", 0, -2)
  subtitle:SetText("Buff, weapon-enchant and item reminders")
  subtitle:SetTextColor(1, 0.87, 0.60)
  BRM._panelSubtitle = subtitle

  -- (1.2.0) The house X (SOP §6) — the ONLY close: the
  -- labelled bottom-right Close is out (the carve-out that
  -- kept it is retired), and a 24x24 kit button wearing an
  -- X in GameFontNormalLarge sits at TOPRIGHT (-6, -6).
  -- Esc still closes via UISpecialFrames; the resize grip
  -- below is unaffected.
  local closeX = MakeButton(panel, "X", 24, 24)
  closeX:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -6, -6)
  if closeX._label then
    closeX._label:SetFontObject("GameFontNormalLarge")
  end
  closeX:SetScript("OnClick", function()
    if CloseFoodMenu then CloseFoodMenu() end
    panel:Hide()
    if panelUnderlay then panelUnderlay:Hide() end
  end)
  BRM._panelCloseX = closeX

  -- (1.2.0) The footer (SOP §12, final form): the
  -- signature line and nothing else — GameFontNormalSmall,
  -- dim gold (0.62, 0.53, 0.36), bottom centre, width
  -- limited to the panel so it cannot spill.
  local footer = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  footer:SetPoint("BOTTOM", panel, "BOTTOM", 0, 14)
  footer:SetWidth(548)
  footer:SetJustifyH("CENTER")
  footer:SetText(
    "An Ideal addon by Thaxtin — Ideal Reminder System (/irs)")
  footer:SetTextColor(0.62, 0.53, 0.36)
  BRM._panelFooter = footer

  local grip = CreateFrame("Button", nil, panel)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -2, 2)
  local gripTex = grip:CreateTexture(nil, "OVERLAY")
  gripTex:SetAllPoints(grip)
  gripTex:SetTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetScript("OnMouseDown", function()
    panel:StartSizing("BOTTOMRIGHT")
  end)
  grip:SetScript("OnMouseUp", function()
    panel:StopMovingOrSizing()
    local db = BRM.GlobalDB()
    db.panelW, db.panelH = panel:GetWidth(), panel:GetHeight()
    LayoutPanel()
  end)
  BRM._resizeGrip = grip

  local tabs = {
    { "reminders", "Reminders" }, { "addbuff", "Add Buff" },
    { "additem", "Add Item" }, { "settings", "Settings" },
    { "whatsnew", "What's New" }, { "about", "About" },
  }
  -- (1.6.40) Six tabs (What's New added): the buttons
  -- narrow so the row still fits the panel's width.
  local tabW = (#tabs > 5) and 88 or 104
  local tabPitch = (#tabs > 5) and 93 or 110
  for i, t in ipairs(tabs) do
    local b = MakeButton(panel, t[2], tabW, 24)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", 16 + (i - 1) * tabPitch, -68)
    b:SetScript("OnClick", function() ShowTab(t[1]) end)
    -- (1.6.22) The active tab's gold underline (ShowTab
    -- drives its visibility).
    local u = b:CreateTexture(nil, "ARTWORK")
    u:SetSize(tabW - 4, 2)
    u:SetPoint("BOTTOM", b, "BOTTOM", 0, 2)
    u:SetColorTexture(1, 0.82, 0.35, 1)
    u:Hide()
    b._tabUnderline = u
    tabButtons[t[1]] = b
  end

  for _, name in ipairs({ "reminders", "addbuff", "additem", "settings",
      "whatsnew", "about" }) do
    local f = CreateFrame("Frame", nil, panel)
    f:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -100)
    f:SetSize(564, 430)
    f:Hide()
    content[name] = f
  end

  -- Reminders tab (header wraps to two lines at INNER_W, so the
  -- list starts lower than in 1.3.x)
  wideLabels[#wideLabels + 1] = Creamify(MakeWrappedLabel(content.reminders,
    "Enabled reminders for this character. 'warn s' = seconds before " ..
    "expiry to start warning.", 16, -2, INNER_W, "GameFontNormalSmall"))
  -- Scrolling list (1.5.0): the viewport fills the space between
  -- the header and the quick-add block, which is pinned to the
  -- BOTTOM of the tab (Fault 6) so it stays put at any panel
  -- size — bottomOff 64 reserves exactly that block.
  remList = MakeScrollList(content.reminders, -50, 64, 42)
  local qaLabel = Creamify(MakeWrappedLabel(content.reminders,
    "Add your own:", 16, 0, 200, "GameFontNormal"))
  qaLabel:ClearAllPoints()
  qaLabel:SetPoint("BOTTOMLEFT", content.reminders, "BOTTOMLEFT", 16, 46)
  local quickBox = CreateFrame("EditBox", nil, content.reminders,
    "BackdropTemplate")
  quickBox:SetSize(300, 20)
  quickBox:SetPoint("BOTTOMLEFT", content.reminders, "BOTTOMLEFT", 16, 16)
  quickBox:SetAutoFocus(false)
  StyleEditBox(quickBox)
  local quickBtn = MakeButton(content.reminders, "Add", 80, 22)
  quickBtn:SetPoint("BOTTOMLEFT", content.reminders, "BOTTOMLEFT",
    324, 15)
  local function quickAdd()
    if ManualAddBuff(quickBox:GetText()) then
      quickBox:SetText("")
      RenderReminders()
    end
  end
  quickBtn:SetScript("OnClick", quickAdd)
  quickBox:SetScript("OnEnterPressed", function(self)
    quickAdd(); self:ClearFocus()
  end)
  BRM._quickAdd = { box = quickBox, btn = quickBtn }

  -- Add Buff tab. The learn/manual block is pinned to the
  -- BOTTOM of the tab (1.5.0, same treatment as the Reminders
  -- quick-add) so the scroll list takes all the space above it
  -- at any panel size — bottomOff 150 reserves the block.
  wideLabels[#wideLabels + 1] = Creamify(MakeWrappedLabel(content.addbuff,
    "Buffs on you right now, from anyone (yours or another " ..
    "player's) — click Add to track one. No typing, no IDs. " ..
    "Tip: Shift+Alt+click a buff on you, a spell in your " ..
    "spellbook, or an item in your bags to track it instantly.",
    16, -2, INNER_W, "GameFontNormalSmall"))
  buffList = MakeScrollList(content.addbuff, -50, 150, 26)
  local learnBtn = MakeButton(content.addbuff, "Learn Next Buff", 130, 22)
  learnBtn:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT", 16, 84)
  learnBtn:SetScript("OnClick", function()
    lastAuraIds = {}
    for _, a in ipairs(CurrentPlayerAuras()) do
      if a.spellId and canaccessvalue(a.spellId) then lastAuraIds[a.spellId] = true end
    end
    BRM.learnArmed = true
    BRM.pendingCapture = nil
    RenderAddBuff()
  end)
  learnStatus = MakeLabel(content.addbuff, "", 0, 0, "GameFontNormal")
  learnStatus:ClearAllPoints()
  learnStatus:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT",
    154, 88)
  pendingText = MakeWrappedLabel(content.addbuff, "", 16, 0, INNER_W,
    "GameFontNormal")
  pendingText:ClearAllPoints()
  pendingText:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT",
    16, 112)
  wideLabels[#wideLabels + 1] = pendingText
  local trackBtn = MakeButton(content.addbuff, "Track Captured", 120, 22)
  trackBtn:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT", 300, 84)
  trackBtn:SetScript("OnClick", function()
    local p = BRM.pendingCapture
    if p then
      AddCustomBuff(p.name, p.spellId, p.icon)
      BRM.pendingCapture = nil
      RenderAddBuff()
    end
  end)
  -- 1.4.0: the label gets its own line above the box — in 1.3.x the
  -- one-line label ran UNDER the edit box and the button hung off
  -- the panel's right edge (474 + 100 > content width).
  local manualLabel = Creamify(MakeWrappedLabel(content.addbuff,
    "Or type a buff/spell name (checked before saving):", 16, 0,
    INNER_W, "GameFontNormalSmall"))
  manualLabel:ClearAllPoints()
  manualLabel:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT",
    16, 42)
  wideLabels[#wideLabels + 1] = manualLabel
  local manualBox = CreateFrame("EditBox", nil, content.addbuff,
    "BackdropTemplate")
  manualBox:SetSize(300, 20)
  manualBox:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT", 16, 16)
  manualBox:SetAutoFocus(false)
  StyleEditBox(manualBox)
  local manualBtn = MakeButton(content.addbuff, "Add By Name", 110, 22)
  manualBtn:SetPoint("BOTTOMLEFT", content.addbuff, "BOTTOMLEFT",
    324, 15)
  manualBtn:SetScript("OnClick", function()
    if ManualAddBuff(manualBox:GetText()) then manualBox:SetText("") end
  end)

  -- Add Item tab. 1.4.0: the header wraps inside 400px so it can
  -- never reach the "New:" toggle at x=446 (in 1.3.x the one-line
  -- header ran straight through the button and off the panel).
  Creamify(MakeWrappedLabel(content.additem,
    "Items in your bags — click Add to track. Low warns when " ..
    "you run low; Goal alerts when you reach a farming target; " ..
    "CD watches a use item's cooldown and alerts when it's " ..
    "ready again. Set the number in the Reminders tab. Tip: " ..
    "Shift+Alt+click an item in your bags to track it instantly.",
    16, -2, 400, "GameFontNormalSmall"))
  local addModeBtn = MakeButton(content.additem, "New: Low", 110, 20)
  addModeBtn:SetPoint("TOPLEFT", content.additem, "TOPLEFT", 446, 0)
  addModeBtn:SetScript("OnClick", function(self)
    addItemMode = (addItemMode == "low") and "goal"
      or (addItemMode == "goal") and "cd" or "low"
    self:SetText(addItemMode == "goal" and "New: Goal"
      or addItemMode == "cd" and "New: CD" or "New: Low")
  end)
  itemList = MakeScrollList(content.additem, -58, 8, 26)
  BRM._lists = { reminders = remList, addbuff = buffList,
    additem = itemList }

  -- Settings tab. 1.4.1: the "Lock display in place" checkbox is
  -- gone — the bar moves by right-click-drag now (see the note at
  -- the bottom of this tab and the bar's own tooltips).
  -- (1.6.22) Grouped under diamond section headers — ALERTS,
  -- DISPLAY, BEHAVIOUR — and the two note blocks moved to the
  -- About tab to pay for the headers. Same controls, same
  -- handlers; only the posts changed.
  local gdb = BRM.GlobalDB()
  MakeSectionHeader(content.settings, "ALERTS", -6)
  local soundCheck = MakeCheck(content.settings,
    "Play a sound when a reminder appears", 16, -32,
    function(v) BRM.GlobalDB().sound = v end)
  soundCheck:SetChecked(gdb.sound)
  -- (1.4.0) Sound choice dropdown beside the tick
  -- (Thaxtin settled 2026-12-27): curated list from
  -- Core (BRM.SOUNDS), selecting previews the sound so
  -- the player hears it before committing; the choice
  -- saves to the global DB and the alert uses it.
  local soundBtn = MakeButton(content.settings,
    "Sound: " .. BRM.SoundName(gdb.soundId), 190, 22)
  soundBtn:SetPoint("TOPLEFT", content.settings, "TOPLEFT",
    330, -32)
  -- Sound menu construction adopted exactly from IDATA's
  -- live-proven warning-sound dropdown (Panel.lua SoundBtn,
  -- Thaxtin 2026-12-27: check sibling projects): named
  -- global UIDropDownMenuTemplate frame, Initialize MENU,
  -- ToggleDropDownMenu anchored to the button.
  soundBtn:SetScript("OnClick", function(self)
    local menu = _G[BRM.NAME .. "SoundMenu"]
    if not menu then
      menu = CreateFrame("Frame",
        BRM.NAME .. "SoundMenu", UIParent,
        "UIDropDownMenuTemplate")
    end
    UIDropDownMenu_Initialize(menu, function(_, level)
      if level ~= 1 then return end
      for _, snd in ipairs(BRM.SOUNDS) do
        local info = UIDropDownMenu_CreateInfo()
        info.text = snd.name
        info.checked = BRM.GlobalDB().soundId == snd.id
        info.isNotRadio = true
        info.func = function()
          BRM.GlobalDB().soundId = snd.id
          soundBtn:SetText("Sound: " .. snd.name)
          if PlaySound then
            pcall(PlaySound, snd.id, "Master")
          end
        end
        UIDropDownMenu_AddButton(info, level)
      end
    end, "MENU")
    ToggleDropDownMenu(1, nil, menu, self, 0, 0)
    -- (1.4.0 live catch, Thaxtin 2026-12-27: dead button
    -- three builds running.) The button was never dead —
    -- the menu opened UNDER the panel. This panel sits in
    -- TOOLTIP strata at level 100 (BuildPanel, to beat
    -- Forever nameplates); the client's DropDownList1
    -- opens at FULLSCREEN_DIALOG, one strata BELOW TOOLTIP,
    -- so the list rendered behind the opaque panel and
    -- clicks landed on the panel. IDATA's panel sets no
    -- strata, which is why its identical construction
    -- works there. Raise the list above the panel.
    local list = _G.DropDownList1
    if list and list.SetFrameStrata then
      pcall(list.SetFrameStrata, list, "TOOLTIP")
      pcall(list.SetFrameLevel, list, 200)
    end
  end)
  local pulseCheck = MakeCheck(content.settings,
    "Pulse missing reminders", 16, -60,
    function(v) BRM.GlobalDB().pulseMissing = v; BRM.RefreshDisplay() end)
  pulseCheck:SetChecked(gdb.pulseMissing)
  MakeSectionHeader(content.settings, "DISPLAY", -94)
  Creamify(MakeLabel(content.settings, "Display scale:", 16, -120))
  local scaleText = MakeLabel(content.settings,
    tostring(gdb.scale or 1), 130, -120)
  local sMinus = MakeButton(content.settings, "-", 24, 20)
  sMinus:SetPoint("TOPLEFT", content.settings, "TOPLEFT", 96, -116)
  sMinus:SetScript("OnClick", function()
    local db = BRM.GlobalDB()
    db.scale = math.max(0.5, (db.scale or 1) - 0.1)
    scaleText:SetText(string.format("%.1f", db.scale))
    local d = _G["IdealReminderSystemDisplay"]
    if d then d:SetScale(db.scale) end
  end)
  local sPlus = MakeButton(content.settings, "+", 24, 20)
  sPlus:SetPoint("TOPLEFT", content.settings, "TOPLEFT", 168, -116)
  sPlus:SetScript("OnClick", function()
    local db = BRM.GlobalDB()
    db.scale = math.min(2, (db.scale or 1) + 0.1)
    scaleText:SetText(string.format("%.1f", db.scale))
    local d = _G["IdealReminderSystemDisplay"]
    if d then d:SetScale(db.scale) end
  end)
  local testBtn = MakeButton(content.settings, "Test Display (10s)", 150, 22)
  testBtn:SetPoint("TOPLEFT", content.settings, "TOPLEFT", 16, -152)
  testBtn:SetScript("OnClick", function() BRM.TestMode() end)
  local resetBtn = MakeButton(content.settings, "Reset Display Position",
    170, 22)
  resetBtn:SetPoint("TOPLEFT", content.settings, "TOPLEFT", 180, -152)
  resetBtn:SetScript("OnClick", function()
    local db = BRM.GlobalDB()
    db.point, db.relPoint, db.x, db.y = nil, nil, nil, nil
    local d = _G["IdealReminderSystemDisplay"]
    if d then
      d:ClearAllPoints()
      d:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    end
  end)
  -- Display settings (1.4.1, Fault 7), all stored in the global
  -- display DB and applied live by Core's RefreshDisplay.
  local layoutBtn = MakeButton(content.settings,
    "Display: Horizontal icons", 220, 22)
  layoutBtn:SetPoint("TOPLEFT", content.settings, "TOPLEFT", 16, -184)
  layoutBtn:SetScript("OnClick", function(self)
    local db = BRM.GlobalDB()
    db.layout = (db.layout == "list") and "icons" or "list"
    self:SetText(db.layout == "list"
      and "Display: Vertical list" or "Display: Horizontal icons")
    BRM.RefreshDisplay()
  end)
  if gdb.layout == "list" then
    layoutBtn:SetText("Display: Vertical list")
  end
  local namesCheck = MakeCheck(content.settings,
    "Names next to icons (horizontal layout)", 16, -214,
    function(v) BRM.GlobalDB().showNames = v; BRM.RefreshDisplay() end)
  namesCheck:SetChecked(gdb.showNames)
  Creamify(MakeLabel(content.settings, "Icon size:", 16, -248))
  local sizeBox = MakeEdit(content.settings, 40, 100, -244)
  sizeBox:SetText(tostring(gdb.iconSize or 36))
  local function commitSize()
    local db = BRM.GlobalDB()
    db.iconSize = math.max(20, math.min(48,
      tonumber(sizeBox:GetText()) or 36))
    sizeBox:SetText(tostring(db.iconSize))
    BRM.RefreshDisplay()
  end
  sizeBox:SetScript("OnEnterPressed", function(self)
    commitSize(); self:ClearFocus()
  end)
  sizeBox:SetScript("OnEditFocusLost", commitSize)
  Creamify(MakeLabel(content.settings, "Spacing:", 170, -248))
  local spacingBox = MakeEdit(content.settings, 40, 240, -244)
  spacingBox:SetText(tostring(gdb.spacing or 4))
  local function commitSpacing()
    local db = BRM.GlobalDB()
    db.spacing = math.max(0, math.min(12,
      tonumber(spacingBox:GetText()) or 4))
    spacingBox:SetText(tostring(db.spacing))
    BRM.RefreshDisplay()
  end
  spacingBox:SetScript("OnEnterPressed", function(self)
    commitSpacing(); self:ClearFocus()
  end)
  spacingBox:SetScript("OnEditFocusLost", commitSpacing)
  MakeSectionHeader(content.settings, "BEHAVIOUR", -278)
  local clickCastCheck = MakeCheck(content.settings,
    "Click a reminder to cast it", 16, -304,
    function(v) BRM.GlobalDB().clickCast = v; BRM.Evaluate() end)
  clickCastCheck:SetChecked(gdb.clickCast)
  Creamify(MakeLabel(content.settings, "Hide reminders:", 16, -334,
    "GameFontNormal"))
  local hideCombatCheck = MakeCheck(content.settings, "In combat",
    16, -356, function(v)
      BRM.GlobalDB().hideCombat = v; BRM.RefreshDisplay()
    end)
  hideCombatCheck:SetChecked(gdb.hideCombat)
  local hideRestingCheck = MakeCheck(content.settings,
    "While resting (cities, inns)", 280, -356, function(v)
      BRM.GlobalDB().hideResting = v; BRM.RefreshDisplay()
    end)
  hideRestingCheck:SetChecked(gdb.hideResting)
  local hideTaxiCheck = MakeCheck(content.settings, "On flight paths",
    16, -384, function(v)
      BRM.GlobalDB().hideTaxi = v; BRM.RefreshDisplay()
    end)
  hideTaxiCheck:SetChecked(gdb.hideTaxi)
  local hideMountedCheck = MakeCheck(content.settings, "While mounted",
    280, -384, function(v)
      BRM.GlobalDB().hideMounted = v; BRM.RefreshDisplay()
    end)
  hideMountedCheck:SetChecked(gdb.hideMounted)
  -- (1.6.43) Minimap button visibility (house rule,
  -- 2026-12-05): every Ideal minimap button can be
  -- hidden from the options; /irs is the way back in.
  local minimapCheck = MakeCheck(content.settings,
    "Show the minimap button", 16, -414,
    function(v)
      BRM.GlobalDB().minimapShow = v
      if BRM.ApplyMinimapVisibility then
        BRM.ApplyMinimapVisibility()
      end
    end)
  minimapCheck:SetChecked(gdb.minimapShow)
  -- (1.4.0) Vendor section: both chores default OFF;
  -- guild funds is a sub-tick under auto-repair.
  MakeSectionHeader(content.settings, "VENDOR", -448)
  -- (1.5.0, CurseForge request) Hide the vendor panel
  -- entirely; chores below still run, chat lines still
  -- confirm. Same VendorSetSetting write as the menus.
  local vendorShowCheck = MakeCheck(content.settings,
    "Show vendor panel", 16, -474,
    function(v) if BRM.VendorSetSetting then
      BRM.VendorSetSetting("vendorShowPanel", v)
    else BRM.GlobalDB().vendorShowPanel = v end end)
  vendorShowCheck:SetChecked(gdb.vendorShowPanel)
  local vendorRepairCheck = MakeCheck(content.settings,
    "Repair automatically at a merchant", 16, -502,
    function(v) if BRM.VendorSetSetting then
      BRM.VendorSetSetting("vendorAutoRepair", v)
    else BRM.GlobalDB().vendorAutoRepair = v end end)
  vendorRepairCheck:SetChecked(gdb.vendorAutoRepair)
  local vendorGuildCheck = MakeCheck(content.settings,
    "Use guild funds first (when the guild allows it)",
    40, -530,
    function(v) BRM.GlobalDB().vendorGuildRepair = v
      if BRM.VendorRefresh then BRM.VendorRefresh() end end)
  vendorGuildCheck:SetChecked(gdb.vendorGuildRepair)
  local vendorSellCheck = MakeCheck(content.settings,
    "Sell grey items automatically (lots of 12)", 16, -558,
    function(v) if BRM.VendorSetSetting then
      BRM.VendorSetSetting("vendorAutoSell", v)
    else BRM.GlobalDB().vendorAutoSell = v end end)
  vendorSellCheck:SetChecked(gdb.vendorAutoSell)
  Creamify(MakeLabel(content.settings,
    "Hold Shift as you open a merchant to skip a visit.",
    16, -590, "GameFontNormalSmall"))
  BRM._settingsControls = {
    sound = soundCheck, soundBtn = soundBtn, scaleText = scaleText, layoutBtn = layoutBtn,
    namesCheck = namesCheck, pulseCheck = pulseCheck,
    clickCastCheck = clickCastCheck, hideCombatCheck = hideCombatCheck,
    hideRestingCheck = hideRestingCheck, hideTaxiCheck = hideTaxiCheck,
    hideMountedCheck = hideMountedCheck, sizeBox = sizeBox,
    spacingBox = spacingBox, minimapCheck = minimapCheck,
    vendorShowCheck = vendorShowCheck,
    vendorRepairCheck = vendorRepairCheck,
    vendorGuildCheck = vendorGuildCheck,
    vendorSellCheck = vendorSellCheck,
  }
  -- (1.2.0) Settings labels wear body cream (SOP §§10/12):
  -- the checkbox texts and the value readout; the section
  -- separators above stay gold, and the kit buttons keep
  -- the kit's pale-gold labels (§7).
  for _, k in ipairs({ "sound", "pulseCheck", "namesCheck",
      "clickCastCheck", "hideCombatCheck", "hideRestingCheck",
      "hideTaxiCheck", "hideMountedCheck", "minimapCheck",
      "vendorShowCheck", "vendorRepairCheck",
      "vendorGuildCheck",
      "vendorSellCheck" }) do
    local c = BRM._settingsControls[k]
    if c and c.Text and c.Text.SetTextColor then
      c.Text:SetTextColor(CREAM[1], CREAM[2], CREAM[3])
    end
  end
  Creamify(BRM._settingsControls.scaleText)
  -- (1.6.22) The two note blocks that used to sit at the
  -- bottom of this tab moved to About — the section headers
  -- needed their room. (1.2.2) Under the settled About
  -- shape (SOP §9) usage/notes blocks come off the About
  -- page entirely; operating detail lives in the store
  -- description's How it works.

  -- About tab (1.6.9; shape settled 2026-12-21, SOP §9):
  -- NOTHING on this page describes the addon itself —
  -- they downloaded it, they know what it does. Top to
  -- bottom: heading (full name + version read from the
  -- .toc); "Thaxtin, author of the Ideal addons"; the
  -- open line; the merged pointer with this addon's
  -- CurseForge address as copyable text (click
  -- highlights for copy — the client cannot open
  -- browser links); the licence line; "Other Ideal
  -- addons:" with the author page address copyable
  -- under it, then the family list (published only,
  -- never itself, canonical SOP §9 lines in master
  -- order); the What's New pointer at the foot. No
  -- own-paragraph, no usage/notes block — operating
  -- detail lives in the description's How it works.
  -- Colours (§§9/10): heading and family title gold,
  -- family names gold, copyable addresses pale gold
  -- (the fact-line colour), everything else cream.
  -- The page SCROLLS (2026-12-19 scroll ruling) and
  -- resets to its top on show (ShowTab); blocks flow
  -- by measured height with real gaps, never packed.
  local aboutScroll = MakePageScroll(content.about)
  local aboutChild = aboutScroll.child
  BRM._aboutScroll = aboutScroll
  BRM._aboutScrollChild = aboutChild
  local function flowH(fs, fallback)
    local h = fs and fs.GetHeight and fs:GetHeight()
    if type(h) ~= "number" or h <= 0 then h = fallback end
    return h
  end
  -- A copyable address: a house-styled edit field whose
  -- click highlights the whole address for Ctrl+C. Any
  -- edit is undone on focus loss — the address is a
  -- fact, not an input.
  local function MakeCopyField(parent, text, x, y)
    local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    -- 22 tall (was 20): at 20 the backdrop's top hairline
    -- clipped away live (2026-12-31 walkthrough) while the
    -- other three edges showed. The explicit top rule below
    -- is belt-and-braces so the full gold box always reads.
    e:SetSize(INNER_W, 22)
    e:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    e:SetAutoFocus(false)
    StyleEditBox(e)
    local topRule = e:CreateTexture(nil, "OVERLAY")
    topRule:SetHeight(1)
    topRule:SetPoint("TOPLEFT", e, "TOPLEFT", 0, 0)
    topRule:SetPoint("TOPRIGHT", e, "TOPRIGHT", 0, 0)
    topRule:SetColorTexture(HOUSE_EDGE[1], HOUSE_EDGE[2],
      HOUSE_EDGE[3], 1)
    e._topRule = topRule
    e:SetTextColor(1, 0.87, 0.60)
    e:SetText(text)
    e:SetCursorPosition(0)
    e:SetScript("OnEditFocusGained", function(self)
      self:HighlightText()
    end)
    -- Mouse-up re-highlight (SOP §9): the click that focuses
    -- the field would otherwise clear the selection before
    -- Ctrl+C (IGOLD 1.1.2-T live-proven fix).
    e:SetScript("OnMouseUp", function(self)
      self:HighlightText()
    end)
    e:SetScript("OnEscapePressed", function(self)
      self:ClearFocus()
    end)
    e:SetScript("OnEnterPressed", function(self)
      self:ClearFocus()
    end)
    e:SetScript("OnEditFocusLost", function(self)
      self:SetText(text)
      self:SetCursorPosition(0)
    end)
    -- Typing locked (family standard 2026-12-26): select and
    -- copy only; any keystroke restores the address at once.
    e:SetScript("OnTextChanged", function(self, userInput)
      if userInput and self:GetText() ~= text then
        self:SetText(text)
        self:HighlightText()
      end
    end)
    wideLabels[#wideLabels + 1] = e
    return e
  end
  local aboutBody = {}
  local aboutHeading = Landmarkify(MakeLabel(aboutChild,
    BRM.TITLE .. " " .. HeaderVersion(), 16, -10,
    "GameFontNormalLarge"))
  -- (1.3.0) The settled one-liner sits directly under
  -- the title in the About section itself (not the
  -- banner), per the About-tab rule filed 2026-12-22.
  local abHook = Creamify(MakeLabel(aboutChild,
    "The audit you actually want.", 16, -40))
  aboutBody[#aboutBody + 1] = abHook
  local abAuthor = Creamify(MakeLabel(aboutChild,
    "Thaxtin, author of the Ideal addons", 16, -66))
  aboutBody[#aboutBody + 1] = abAuthor
  local abOpen = Creamify(MakeWrappedLabel(aboutChild,
    "Open with /irs, the minimap pocketwatch button, "
      .. "or the Titan Panel readout.",
    16, -92, INNER_W, "GameFontNormal"))
  wideLabels[#wideLabels + 1] = abOpen
  aboutBody[#aboutBody + 1] = abOpen
  local flowY = -92 - flowH(abOpen, 18) - 14
  local abPointerCF = Creamify(MakeWrappedLabel(aboutChild,
    "For full instructions, questions, or to report a "
      .. "problem, see this addon's page on CurseForge:",
    16, flowY, INNER_W, "GameFontNormal"))
  wideLabels[#wideLabels + 1] = abPointerCF
  aboutBody[#aboutBody + 1] = abPointerCF
  flowY = flowY - flowH(abPointerCF, 36) - 8
  local abAddrCF = MakeCopyField(aboutChild,
    "https://www.curseforge.com/wow/addons/ideal-reminder-system",
    16, flowY)
  flowY = flowY - 22 - 14
  local abLicense = Creamify(MakeLabel(aboutChild,
    "MIT License — Copyright (c) 2026 Thaxtin",
    16, flowY, "GameFontNormal"))
  aboutBody[#aboutBody + 1] = abLicense
  flowY = flowY - 26 - 12
  Landmarkify(MakeLabel(aboutChild, "Other Ideal addons:", 16, flowY,
    "GameFontNormal"))
  flowY = flowY - 26
  local abAddrAuthor = MakeCopyField(aboutChild,
    "https://www.curseforge.com/members/IdealThaxtin",
    16, flowY)
  flowY = flowY - 22 - 14
  -- The family section (SOP §9 canonical lines verbatim,
  -- master order): PUBLISHED addons only, never IRS
  -- itself. Each entry's name wears landmark gold
  -- inline; the description stays body cream.
  local FAMILY = {
    { "Ideal Dungeon Level Explorer (IDLE)",
      "dungeon timing at a glance: the level you can pick up " ..
      "ALL of a dungeon's quests, and the level you can " ..
      "realistically complete them all. Opens from its minimap " ..
      "button (the Dungeon Finder eye)." },
    { "Ideal Monster Observation Bank (IMOB)",
      "Quietly learns the truth about WoW Forever mobs — " ..
      "what they cast, what they drop, and whether they " ..
      "run — from real fights, and banks it for your " ..
      "tooltips." },
    { "Ideal Talent Comparison Helper (ITCH)",
      "Shows you, in plain English, exactly what a talent " ..
      "or Legacy build does — every effect, with real " ..
      "numbers — and compares two builds side by side so " ..
      "you can see what you would gain and what you would " ..
      "lose." },
    { "Ideal Gold Overview, Live Display (IGOLD)",
      "Goblin-grade accounting. Today's net, yesterday, this " ..
      "week and this month, every character's balance and " ..
      "the all-characters total." },
    { "Ideal One-Click Purveyor, Evaluator & Net (IOPEN)",
      "Shows whether the profession items in your bags are " ..
      "worth more disenchanted or sold — labelled prices on " ..
      "every bag tooltip, and one click to process them." },
    { "Ideal Detailed Analysis & Threat Analyzer (IDATA)",
      "Damage, threat and loot-roll meters, with threat on " ..
      "every nameplate." },
    { "Ideal Echoed Chat History, On Return (IECHO)",
      "Restores your chat history in the chat window after a " ..
      "reload or relog — in colour, with a gold divider " ..
      "marking where restored lines end and live chat begins." },
  }
  for _, fam in ipairs(FAMILY) do
    local e = Creamify(MakeWrappedLabel(aboutChild,
      "|cffffd200" .. fam[1] .. "|r — " .. fam[2],
      16, flowY, INNER_W, "GameFontNormal"))
    wideLabels[#wideLabels + 1] = e
    aboutBody[#aboutBody + 1] = e
    flowY = flowY - flowH(e, 54) - 16
  end
  -- (1.6.40) What's New moved to its own tab (below);
  -- what stays here is the pointer at the foot.
  local abPointer = Creamify(MakeLabel(aboutChild,
    "What changed in each build: see the What's New tab.",
    16, flowY, "GameFontNormal"))
  aboutBody[#aboutBody + 1] = abPointer
  aboutChild:SetSize(INNER_W + 32, -flowY + flowH(abPointer, 18) + 24)
  aboutScroll.Sync()
  BRM._aboutBodyLabels = aboutBody
  BRM._aboutCopyFields = { abAddrCF, abAddrAuthor }
  BRM._aboutPage = content.about
  BRM._aboutHeading = aboutHeading

  -- (1.6.40) What's New tab (house rule 17): the recent
  -- builds, newest first, as DATA. Rendered IDLE-style:
  -- gold version, entry text, a blank line between
  -- entries. The current build's entry matches
  -- BRM.WHATSNEW and its CHANGELOG section — same
  -- words, so the three never drift. (1.2.2: the
  -- what's-new chat line is deleted — Jason's ruling,
  -- 2026-12-21 — so this page is where the news lives.)
  -- (1.2.0) The page starts at publish (SOP §11): only
  -- PUBLISHED releases appear, in the re-based line
  -- (launch 1.0.0, then 1.1.0, 1.1.1 — the desk's
  -- published-releases record), capped at five, with the
  -- Published line anchoring the
  -- bottom ("Published December 6, 2026" — the stores'
  -- date for the launch file). Pre-publish build history
  -- (the 1.6.42–1.6.44 entries this list used to carry)
  -- lives in the repo changelog, never here. Two-tier
  -- text: version numbers in landmark gold, entry bodies
  -- in body cream. The
  -- page scrolls and resets to its top on show, like
  -- About.
  local WHATS_NEW = {
    { "1.5.0", "New: Food and Drink reminders — at low "
      .. "health or mana, out of combat, the icon shows "
      .. "plain food or drink from your bags, weakest first so "
      .. "looted food gets used up instead of vendored. "
      .. "Buff food is never touched, conjured goes first, "
      .. "and the Food:/Drink: menu on each row pins your "
      .. "own choice. Honest note: the game seals health "
      .. "and mana, so these icons — like the healing "
      .. "potion, mana potion and Healthstone reminders — "
      .. "can remind but cannot be clicked. All five sit "
      .. "in their own EMERGENCY — REMINDER ONLY section "
      .. "at the bottom of the Reminders tab, off by "
      .. "default; tick a row to opt in. On the bar they "
      .. "grow sideways off its end, apart from the "
      .. "clickable icons. Also: the Well "
      .. "Fed reminder now "
      .. "shows your actual buff food's icon; the cheese "
      .. "only appears when you carry none. Also: the "
      .. "vendor panel can be hidden entirely — untick "
      .. "Show vendor panel in Settings (or on the "
      .. "right-click menus); auto-repair and grey-selling "
      .. "still run, just without the panel. Fix: the "
      .. "right-click menus no longer time out — they "
      .. "stay until you click or press Escape." },
    { "1.4.0", "New: a Vendor panel at merchants — "
      .. "optional auto-repair and grey-selling (both off "
      .. "until you tick them in Settings), plus a restock "
      .. "list for your item reminders. Greys sell in lots "
      .. "of 12 so buyback always holds the last lot, and "
      .. "holding Shift as you open a merchant skips the "
      .. "visit. Also: the minimap, Titan and broker "
      .. "tooltips and menus now match in colour. "
      .. "Fix: the alert sound no longer repeats when "
      .. "an alert flickers in combat. New: choose your "
      .. "reminder bell in Settings — the dropdown next "
      .. "to the sound tick previews each of the 24 bells. "
      .. "Fix: guild-funds repair no longer needs a guild "
      .. "bank visit first, and the Soulstone reminder no "
      .. "longer mistakes a quest soulstone for yours."
      .. " Also: right-clicking the minimap or Titan button now carries the auto-repair, auto-sell and guild-funds switches." },
    { "1.3.0", "New: a spell reminder now stays "
      .. "quiet while that spell is on cooldown, and "
      .. "comes back when the spell is ready — no more "
      .. "nagging for a click that cannot work yet. "
      .. "Also: the Warlock pet reminder now explains "
      .. "itself before your first summon, and the "
      .. "Infernal Stone reminder recognises the "
      .. "summon spell under either of its names." },
    { "1.2.2", "Also: the About page is tidied up — "
      .. "where to open the panel, where to ask "
      .. "questions or report a problem, and the other "
      .. "Ideal addons, with addresses you can copy. "
      .. "IRS no longer prints chat lines on login or "
      .. "update — your chat stays yours. And the "
      .. "minimap and Titan "
      .. "button tooltips now match each other and show "
      .. "which reminders are active." },
    { "1.2.1", "Fix: on first open, the Well Fed "
      .. "reminder could say Missing without offering "
      .. "the food in your bags — the food scan ran "
      .. "before the game had loaded your items' "
      .. "details, so it now checks again a few seconds "
      .. "after login, and a food whose details load "
      .. "slowly is no longer mistaken for no food at "
      .. "all. "
      .. "Fix: the Soulstone reminder now shows a group "
      .. "member's full name, surname included. "
      .. "Also: the Titan bar button's right-click menu "
      .. "now carries the Sound and Pulse switches too, "
      .. "same as the minimap menu." },
  }
  local wnScroll = MakePageScroll(content.whatsnew)
  BRM._whatsNewScroll = wnScroll
  BRM._whatsNewScrollChild = wnScroll.child
  local wnParts = {}
  for _, e in ipairs(WHATS_NEW) do
    wnParts[#wnParts + 1] = "|cffffd200" .. e[1] .. "|r  " .. e[2]
  end
  wnParts[#wnParts + 1] =
    "|cffffd200Published December 6, 2026|r"
  local wnLabel = Creamify(MakeWrappedLabel(wnScroll.child,
    table.concat(wnParts, "\n\n"), 16, -16, INNER_W,
    "GameFontNormal"))
  wideLabels[#wideLabels + 1] = wnLabel
  wnScroll.child:SetSize(INNER_W + 32, 640)
  wnScroll.Sync()
  BRM._whatsNewLabel = wnLabel
  BRM._whatsNewPage = content.whatsnew
  BRM._whatsNewEntries = WHATS_NEW

  LayoutPanel()
  return panel
end

-- Open the panel straight on the Settings tab (vendor
-- button right click, Thaxtin 2026-12-26).
function BRM.OpenSettings()
  local p = BuildPanel()
  if not p:IsShown() then BRM.ToggleOptions() end
  ShowTab("settings")
end

function BRM.ToggleOptions()
  local p = BuildPanel()
  if p:IsShown() then
    if CloseFoodMenu then CloseFoodMenu() end
    p:Hide()
    if panelUnderlay then panelUnderlay:Hide() end
  else
    -- Restore the persisted panel size on open (Feature 1) and
    -- retry the quick-add hooks: spellbook/bag buttons created
    -- since login get their Shift+Alt+click hook now. The retry
    -- runs AFTER the panel is shown, pcall-wrapped (1.6.2): in
    -- 1.6.1 it ran before Show and a throw inside it (a plain bag
    -- Frame rejecting the OnClick hook) killed the open entirely.
    -- The installer can now fail, at worst, silently — the panel
    -- always opens.
    local db = BRM.GlobalDB()
    if db.panelW and db.panelH then
      p:SetSize(db.panelW, math.max(744, db.panelH))
    end
    LayoutPanel()
    p:Show()
    if panelUnderlay then panelUnderlay:Show() end
    ShowTab(currentTab)
    pcall(InstallQuickAddHooks)
  end
end
