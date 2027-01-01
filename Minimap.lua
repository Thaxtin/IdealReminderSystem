-- Ideal Reminder System — minimap button (hand-rolled, no libraries).
-- Left-click opens/closes the options panel; drag moves the button
-- around the minimap edge. Angle is saved in the account settings.

-- MINIMAP ICON: clock face (pocket watch), chosen by Jason 2026-11-23
local MINIMAP_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"

local BRM = BRM

local button, dragging, dragMoved = nil, false, false

-- Menu timeout (live catch 2026-12-31, Titan + minimap):
-- Blizzard's dropdown lists count themselves out — stock
-- OnLeave starts showTimer, OnUpdate fades then hides —
-- so a right-click menu vanished while Thaxtin was still
-- reading it. IRS ran no watcher, unlike the family.
-- Copied: StopMenuCounting + WatchMenu tick from IMOB
-- IdealMonsterObservationBank.lua:3658-3709 / IDATA
-- Broker.lua:153-224 (UIDropDownMenu_StopCounting +
-- clear isCounting/showTimer on every shown list, levels
-- 1-3, alpha pinned 1, 0.1s tick). Deliberate difference:
-- no mouse-gone close — the menu stays until a click or
-- Escape closes it; the watcher only stops the counting
-- and retires once no list is shown.
local menuWatcher = nil
local function StopMenuCounting(list)
  if type(_G.UIDropDownMenu_StopCounting) == "function" then
    pcall(_G.UIDropDownMenu_StopCounting, list)
  end
  list.isCounting = nil
  list.showTimer = nil
end
function BRM.WatchDropDownMenu()
  for level = 1, 3 do
    local list = _G["DropDownList" .. level]
    if list and list.IsShown and list:IsShown() then
      StopMenuCounting(list)
      if list.SetAlpha then list:SetAlpha(1) end
    end
  end
  if not menuWatcher then
    menuWatcher = CreateFrame("Frame")
    local acc = 0
    menuWatcher:SetScript("OnUpdate", function(self, elapsed)
      acc = acc + (elapsed or 0)
      if acc < 0.1 then return end
      acc = 0
      local anyShown = false
      for level = 1, 3 do
        local list = _G["DropDownList" .. level]
        if list and list.IsShown and list:IsShown() then
          anyShown = true
          StopMenuCounting(list)
          if list.SetAlpha then list:SetAlpha(1) end
        end
      end
      if not anyShown then self:Hide() end
    end)
    BRM._menuWatcher = menuWatcher
  end
  menuWatcher:Show()
end

local function UpdatePosition()
  if not button then return end
  local angle = math.rad(BRM.GlobalDB().minimapAngle or 200)
  -- 1.4.0 fix: the radius was a fixed 80, but Forever's minimap is wider
  -- than the classic 160px the 80 was tuned for, so the button landed
  -- fully INSIDE the minimap circle. Derive the radius from the actual
  -- minimap width: the button's centre then sits ON the outer ring,
  -- straddling it like a standard minimap button, at any minimap size.
  local radius = (Minimap:GetWidth() or 0) / 2
  if radius <= 0 then radius = 80 end
  local x = math.cos(angle) * radius
  local y = math.sin(angle) * radius
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", x, y)
end
BRM.UpdateMinimapButton = UpdatePosition

-- (1.6.43) The Settings tick (house rule, 2026-12-05:
-- every Ideal minimap button can be hidden from the
-- options). Show/Hide only — the button keeps its
-- scripts, drag state and collector registration, so
-- unticking brings it straight back; /irs opens the
-- panel while it is hidden.
function BRM.ApplyMinimapVisibility()
  if not button then return end
  if BRM.GlobalDB().minimapShow == false then button:Hide()
  else button:Show() end
end

local function AngleFromCursor()
  local mx, my = Minimap:GetCenter()
  local scale = Minimap:GetEffectiveScale()
  local cx, cy = GetCursorPosition()
  cx, cy = cx / scale, cy / scale
  return math.deg((math.atan2 or math.atan)(cy - my, cx - mx))
end

local function MakeButton()
  if button then return button end
  button = CreateFrame("Button", "IdealReminderSystemMinimapButton", Minimap)
  button:SetSize(32, 32)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")

  local icon = button:CreateTexture(nil, "ARTWORK")
  icon:SetSize(20, 20)
  icon:SetPoint("CENTER", button, "CENTER", 0, 0)
  icon:SetTexture(MINIMAP_ICON)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  button.icon = icon

  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(54, 54)
  -- 1.4.0 fix: the ring artwork inside MiniMap-TrackingBorder is NOT
  -- centred in its texture canvas — it sits toward the top-left. The
  -- proven placement (Blizzard's classic tracking button, LibDBIcon,
  -- and IDLE's button, whose icon renders centred) anchors the 54x54
  -- border at the button's TOPLEFT, which puts the ring's centre on the
  -- button's centre, around the icon. Anchoring it CENTER (the 1.3.x
  -- code) shifted the ring up-left and left the clock icon hanging
  -- below/outside the ring, clipped by the minimap edge.
  border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

  -- (SOP section 27) Red T badge, T staging identity only.
  if BRM.IsTestBuild and BRM.IsTestBuild() then
    local badge = button:CreateFontString(nil,
      "OVERLAY", "GameFontNormalLarge")
    badge:SetPoint("BOTTOMRIGHT", button,
      "BOTTOMRIGHT", 2, -2)
    badge:SetText("|cffff0000T|r")
  end

  -- (1.4.0, SOP section 22) Hover highlight on every family button.
  button:SetHighlightTexture(
    "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    -- (1.6.47) Mirror rule (2026-12-14): the minimap button's
    -- tooltip opens with the same first line as the Titan
    -- button's — short name + the version read from the .toc.
    -- (1.2.2, SOP §19) One skeleton, real information: the
    -- shared information block (same lines as the Titan
    -- tooltip, one builder in Core) between the header and
    -- the click lines, in the standard words. The drag
    -- line is minimap-only.
    -- (1.4.0) Colour identity: header gold, information
    -- cream (embedded in the shared lines), click lines
    -- grey — identical words/order/colours every surface.
    GameTooltip:SetText("|cffffd200IRS " .. (BRM.TocVersion
      and BRM.TocVersion() or BRM.VERSION or "") .. "|r")
    if BRM.ButtonTooltipInfoLines then
      for _, line in ipairs(BRM.ButtonTooltipInfoLines()) do
        GameTooltip:AddLine(line, 1, 1, 1)
      end
    end
    GameTooltip:AddLine(" ", 1, 1, 1)
    GameTooltip:AddLine(
      "|cffb3b3b3Left click: toggle panel|r")
    GameTooltip:AddLine(
      "|cffb3b3b3Left click and hold: drag|r")
    GameTooltip:AddLine("|cffb3b3b3Right click: Options|r")
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)

  button:SetScript("OnDragStart", function(self)
    dragging, dragMoved = true, false
    self:SetScript("OnUpdate", function()
      local angle = AngleFromCursor()
      if math.abs(angle - (BRM.GlobalDB().minimapAngle or 200)) > 1 then
        dragMoved = true
      end
      BRM.GlobalDB().minimapAngle = angle
      UpdatePosition()
    end)
  end)
  button:SetScript("OnDragStop", function(self)
    dragging = false
    self:SetScript("OnUpdate", nil)
  end)
  -- (1.2.0) The minimap right-click menu (one-click rule /
  -- SOP §17), on IDLE's shipped UIDropDownMenu construction:
  -- a lazily built UIDropDownMenuTemplate frame, entries
  -- added inside UIDropDownMenu_Initialize, opened with
  -- ToggleDropDownMenu anchored to the button. Entries are
  -- the same the Titan menu carries: Open Panel, a
  -- separator, and the Sound / Pulse ticks — writing the
  -- same GlobalDB fields the Settings page writes, and
  -- syncing its checkboxes when the panel exists. NO hide
  -- entry (house rule, 2026-12-19): menus carry no hide at
  -- all; the Settings "Show the minimap button" tick is
  -- the only hide.
  local minimapMenu
  local function ToggleMinimapMenu()
    -- The dropdown library globals are read through _G:
    -- they are provided by Blizzard's dropdown UI (and by
    -- IDLE's construction in the family), and the _G reads
    -- keep this file's luacheck profile at its baseline.
    local ddCreateInfo = _G.UIDropDownMenu_CreateInfo
    local ddAddButton = _G.UIDropDownMenu_AddButton
    local ddAddSeparator = _G.UIDropDownMenu_AddSeparator
    local ddInitialize = _G.UIDropDownMenu_Initialize
    local ddToggle = _G.ToggleDropDownMenu
    if not (ddCreateInfo and ddAddButton and ddInitialize
        and ddToggle) then
      return
    end
    if not minimapMenu then
      minimapMenu = CreateFrame("Frame",
        "IdealReminderSystemMinimapMenu", UIParent,
        "UIDropDownMenuTemplate")
      ddInitialize(minimapMenu, function()
        local info = ddCreateInfo()
        info.text = "|cffebe6d6Open Panel|r"
        info.notCheckable = true
        info.func = function()
          if BRM.ToggleOptions then BRM.ToggleOptions() end
        end
        ddAddButton(info)
        if ddAddSeparator then ddAddSeparator() end
        info = ddCreateInfo()
        info.text = "|cffebe6d6Sound|r"
        info.checked = BRM.GlobalDB().sound
        info.func = function()
          local gdb = BRM.GlobalDB()
          gdb.sound = not gdb.sound
          local sc = BRM._settingsControls
          if sc and sc.sound then sc.sound:SetChecked(gdb.sound) end
        end
        ddAddButton(info)
        info = ddCreateInfo()
        info.text = "|cffebe6d6Pulse|r"
        info.checked = BRM.GlobalDB().pulseMissing
        info.func = function()
          local gdb = BRM.GlobalDB()
          gdb.pulseMissing = not gdb.pulseMissing
          local sc = BRM._settingsControls
          if sc and sc.pulseCheck then
            sc.pulseCheck:SetChecked(gdb.pulseMissing)
          end
          if BRM.RefreshDisplay then BRM.RefreshDisplay() end
        end
        ddAddButton(info)
        -- (1.4.0, Thaxtin 2026-12-27) Vendor toggles on
        -- the right-click menu: same checkmark shape as
        -- Sound / Pulse above, writing through
        -- VendorSetSetting so Settings ticks and the
        -- vendor panel mirror live. Restock stays
        -- panel-only (per-visit action, not a switch).
        if ddAddSeparator then ddAddSeparator() end
        for _, e in ipairs({
          { "Show vendor panel", "vendorShowPanel" },
          { "Auto-repair", "vendorAutoRepair" },
          { "Auto-sell greys", "vendorAutoSell" },
          { "Guild funds", "vendorGuildRepair" },
        }) do
          info = ddCreateInfo()
          info.text = "|cffebe6d6" .. e[1] .. "|r"
          info.checked = BRM.GlobalDB()[e[2]]
          local key = e[2]
          info.func = function()
            local gdb = BRM.GlobalDB()
            if BRM.VendorSetSetting then
              BRM.VendorSetSetting(key, not gdb[key])
            else
              gdb[key] = not gdb[key]
            end
          end
          ddAddButton(info)
        end
      end)
    end
    ddToggle(1, nil, minimapMenu, button, 0, 0)
    -- Panel is TOOLTIP strata level 100; DropDownList1
    -- opens FULLSCREEN_DIALOG beneath it (sound-menu live
    -- catch 2026-12-27, Options.lua). Raise above panel.
    local list = _G.DropDownList1
    if list and list.SetFrameStrata then
      pcall(list.SetFrameStrata, list, "TOOLTIP")
      pcall(list.SetFrameLevel, list, 200)
    end
    -- No timeout: stop Blizzard counting (above).
    BRM.WatchDropDownMenu()
  end
  BRM._minimapMenuToggle = ToggleMinimapMenu

  button:SetScript("OnClick", function(_, btn)
    -- A drag that actually moved the button is not a click.
    if dragMoved then dragMoved = false; return end
    if btn == "RightButton" then
      ToggleMinimapMenu()
    elseif BRM.ToggleOptions then
      BRM.ToggleOptions()
    end
  end)

  UpdatePosition()
  BRM._minimapButton = button
  BRM.ApplyMinimapVisibility()
  return button
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function()
  BRM.GlobalDB()
  MakeButton()
end)
