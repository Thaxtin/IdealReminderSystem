-- Ideal Reminder System — Titan Panel plugin (1.6.39,
-- optional): a status light on the Titan bar, on IDLE's
-- proven pattern. Pocketwatch icon plus the count of active
-- reminders; click opens the options panel. Status only —
-- no menus, no settings of its own — and it exists only
-- when Titan Panel is installed: Ideal Reminder System
-- never requires Titan, and every Titan-facing call is
-- pcall-guarded so a Titan problem can never break the
-- addon. Nothing is stored in Titan's saved variables
-- beyond Titan's own display toggles for the button.

local TITAN_ID = "IdealReminderSystem"
local titanButton = nil

local function ActiveAlerts()
  if BRM.Engine and BRM.Engine.alerts then
    return BRM.Engine.alerts
  end
  return {}
end

local function TitanButtonText()
  -- (1.6.47) The bar button carries the short name (the
  -- standing Titan-button exception, 2026-12-14 — the full
  -- name would eat the bar). The plugin list (menuText) and
  -- everything else keep the full name; the registry fields
  -- are separate, so the short label cannot leak.
  local n = #ActiveAlerts()
  if n > 0 then
    return "IRS: ", string.format("%d active", n)
  end
  return "IRS: ", "all quiet"
end

local function TitanTooltipText()
  local alerts = ActiveAlerts()
  local lines = {}
  if #alerts > 0 then
    lines[#lines + 1] = "Needs attention:"
    local shown = math.min(#alerts, 10)
    for i = 1, shown do
      local a = alerts[i]
      local name = (a.rem and (a.rem.label or a.rem.name))
        or "Reminder"
      if a.holder then name = name .. " — " .. a.holder end
      lines[#lines + 1] = "  " .. name
    end
    if #alerts > shown then
      lines[#lines + 1] = string.format("  …and %d more",
        #alerts - shown)
    end
  else
    lines[#lines + 1] =
      "Everything is covered — no reminders active."
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = "Left click: Open the panel"
  lines[#lines + 1] = "Right click: Options"
  return table.concat(lines, "\n")
end

-- (1.2.0) The right-click menu (family brief, HQ-cleared
-- 2026-12-19): Titan 9.3.7 builds a plugin's menu from
-- registry.menuContextFunction, else menuTextFunction,
-- else a global Prepare function — IRS carried none, so
-- the menu silently never opened (Thaxtin's live catch).
-- This prepare function builds the menu with Titan's own
-- helper kit, read at source (TitanMenu.lua): AddTitle
-- :166, AddCommand :183 (its func wrapper calls the
-- callback with the entry's value), AddSeparator :217,
-- AddToggleRightSide :143, and the Hide ENTRY via
-- AddHide :291, whose button routes to
-- TitanPanelRightClickMenu_Hide :233. Every helper call
-- is guarded — a Titan problem can never break the addon.
local function TitanPrepareMenu()
  local addTitle = _G.TitanPanelRightClickMenu_AddTitle
  if type(addTitle) == "function" then
    pcall(addTitle, "Ideal Reminder System")
  end
  local addCommand = _G.TitanPanelRightClickMenu_AddCommand
  if type(addCommand) == "function" then
    pcall(addCommand, "Open Panel", TITAN_ID, function()
      if BRM.ToggleOptions then BRM.ToggleOptions() end
    end)
  end
  -- (1.2.1) The frequent ticks (SOP §17 mirror standard,
  -- settled with Thaxtin 2026-12-20): both right-click
  -- menus carry the panel's frequent tick toggles beside
  -- the open entry — the minimap menu already carried
  -- Sound / Pulse, this menu did not. The prepare runs
  -- inside Titan's dropdown Initialize, so the entries
  -- go in through the dropdown library's own CreateInfo
  -- / AddButton (the minimap menu's construction), read
  -- through _G under the same guard discipline as the
  -- Titan helpers above; each tick writes exactly what
  -- its Settings tick writes, control sync included.
  local ddCreateInfo = _G.UIDropDownMenu_CreateInfo
  local ddAddButton = _G.UIDropDownMenu_AddButton
  if type(ddCreateInfo) == "function"
     and type(ddAddButton) == "function" then
    local info = ddCreateInfo()
    info.text = "Sound"
    info.checked = BRM.GlobalDB().sound
    info.func = function()
      local gdb = BRM.GlobalDB()
      gdb.sound = not gdb.sound
      local sc = BRM._settingsControls
      if sc and sc.sound then sc.sound:SetChecked(gdb.sound) end
    end
    pcall(ddAddButton, info)
    info = ddCreateInfo()
    info.text = "Pulse"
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
    pcall(ddAddButton, info)
  end
  -- (1.2.0-T fix, Thaxtin's live catch 2026-12-19: "not the
  -- default tp panel right click") With a prepare function
  -- present, Titan calls ONLY the prepare — the standard
  -- block renders only when the prepare delegates for it.
  -- The first cut hand-added the separator, the right-side
  -- toggle and Hide, and missed the three Show toggles
  -- (Icon / Label Text / Plugin Text), so the menu was
  -- IRS's own instead of Titan's standard menu with IRS's
  -- entries on top. IDLE's prepare carries the right shape:
  -- delegate the whole standard block to Titan's own
  -- AddControlVars (TitanMenu.lua:367), which adds the
  -- separator, the Show toggles per this registry's
  -- controlVariables, the right-side toggle and Hide.
  local addControlVars = _G.TitanPanelRightClickMenu_AddControlVars
  if type(addControlVars) == "function" then
    pcall(addControlVars, TITAN_ID)
  end
end

function BRM.RefreshTitan()
  if titanButton
     and type(TitanPanelButton_UpdateButton) == "function" then
    pcall(TitanPanelButton_UpdateButton, TITAN_ID)
  end
end

-- The family category (rule filed in AGENTS.md 2026-12-19,
-- live-proven on IGOLD 0.3.8): every Ideal Titan plugin
-- registers under the custom category "Ideal". Two
-- INDEPENDENT guarded inserts, each insert-only-if-absent,
-- never coupled to one guard — the pilot's first failure
-- was a coupled guard reading the display list as a bare
-- global (it is a field of Titan's AceLocale locale
-- table). Mirrors IGOLD's shipped EnsureIdealCategory, as
-- adopted by IMOB's native plugin.
local function EnsureIdealCategory()
  -- (a) The internal category list: a plain Titan global.
  local cats = _G.TITAN_PANEL_BUTTONS_PLUGIN_CATEGORY
  if type(cats) == "table" then
    local present = false
    for _, c in ipairs(cats) do
      if c == "Ideal" then present = true break end
    end
    if not present then table.insert(cats, "Ideal") end
  end
  -- (b) The display list: a field of Titan's AceLocale
  -- locale table, reached by Titan's documented route.
  -- LibStub on this client is a callable table, so the
  -- lookup goes through pcall; silent (true) so a missing
  -- AceLocale yields nil, not an error. NB: _G.TITAN_ID is
  -- Titan Panel's own global — this file's local TITAN_ID
  -- is IRS's plugin id and must never be passed here.
  if _G.LibStub then
    local ok, AceLocale = pcall(_G.LibStub, "AceLocale-3.0", true)
    if ok and AceLocale and type(AceLocale.GetLocale) == "function" then
      local okLocale, locale = pcall(AceLocale.GetLocale, AceLocale,
        _G.TITAN_ID or "Titan", true)
      if okLocale and type(locale) == "table" then
        local menu = locale["TITAN_PANEL_MENU_CATEGORIES"]
        if type(menu) == "table" then
          local present = false
          for _, c in ipairs(menu) do
            if c == "Ideal" then present = true break end
          end
          if not present then table.insert(menu, "Ideal") end
        end
      end
    end
  end
end
BRM._titanEnsureCategory = EnsureIdealCategory

local function CreateTitanButton()
  if titanButton then return end
  if type(TitanPanelButton_UpdateButton) ~= "function" then
    return
  end
  local ok = pcall(function()
    EnsureIdealCategory()
    local f = CreateFrame("Frame", nil, UIParent)
    local btn = CreateFrame("Button",
      "TitanPanel" .. TITAN_ID .. "Button", f,
      "TitanPanelComboTemplate")
    btn:SetFrameStrata("FULLSCREEN")
    local ver = nil
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata)
      or GetAddOnMetadata
    if getMeta then
      local ok2, v = pcall(getMeta, TITAN_ID, "Version")
      if ok2 and type(v) == "string" and v ~= "" then
        ver = v
      end
    end
    btn.registry = {
      id = TITAN_ID,
      category = "Ideal",
      version = ver or "",
      menuText = "Ideal Reminder System",
      menuTextFunction = TitanPrepareMenu,
      -- (1.6.47) Mirror rule (2026-12-14): both button
      -- tooltips open with the short name + the .toc version
      -- (ver above is that same metadata read).
      tooltipTitle = ver and ("IRS " .. ver) or "IRS",
      tooltipTextFunction = TitanTooltipText,
      buttonTextFunction = TitanButtonText,
      icon = "Interface\\AddOns\\IdealReminderSystem\\TitanWatch",
      iconWidth = 16,
      notes = "Lightweight buff, weapon-enchant, supply and "
        .. "pet reminders for WoW Forever. Click opens the panel.",
      controlVariables = {
        ShowIcon = true, ShowLabelText = true,
        ShowColoredText = false, DisplayOnRightSide = true,
      },
      savedVariables = {
        ShowIcon = 1, ShowLabelText = 1,
        DisplayOnRightSide = false,
      },
    }
    btn:SetScript("OnShow", function(self)
      if type(TitanPanelButton_OnShow) == "function" then
        pcall(TitanPanelButton_OnShow, self)
      end
      BRM.RefreshTitan()
    end)
    btn:SetScript("OnClick", function(self, button)
      if button == "RightButton" then
        -- (1.6.47) Hide-first (family rule, 2026-12-14; the
        -- shape IMOB shipped in its 0.2.x line): Titan's own
        -- handler hides its tooltip only at the END of the
        -- click, after the menu opens, so the hover would hang
        -- over the menu. Hide both tooltips FIRST, guarded,
        -- then fall through to the passthrough below.
        local tt = _G.TitanPanelTooltip
        if tt and type(tt.Hide) == "function" then
          pcall(tt.Hide, tt)
        end
        local gt = GameTooltip
        if gt and type(gt.Hide) == "function" then
          pcall(gt.Hide, gt)
        end
      end
      if button == "LeftButton" and BRM.ToggleOptions then
        BRM.ToggleOptions()
      end
      if type(TitanPanelButton_OnClick) == "function" then
        pcall(TitanPanelButton_OnClick, self, button)
      end
    end)
    titanButton = btn
    BRM._titanButton = btn
  end)
  if not ok then titanButton = nil end
end

local titanEv = CreateFrame("Frame")
titanEv:RegisterEvent("PLAYER_LOGIN")
titanEv:SetScript("OnEvent", function()
  CreateTitanButton()
  BRM.RefreshTitan()
end)
