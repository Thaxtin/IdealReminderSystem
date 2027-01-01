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
  -- Gated (sealed-resource) alerts excluded: Lua cannot know
  -- whether the game is showing them (1.5.0 desk4).
  local out = {}
  if BRM.Engine and BRM.Engine.alerts then
    for _, a in ipairs(BRM.Engine.alerts) do
      if not a.gate then out[#out + 1] = a end
    end
  end
  return out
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

-- (1.2.2, SOP §19) One skeleton, real information: the
-- shared information block (same lines as the minimap
-- tooltip, one builder in Core — label-and-value, no
-- sentences) between the header and the click lines, in
-- the standard words. No drag line: whether a Titan
-- button drags depends on the player's Titan lock
-- setting, and a tooltip must not promise it.
local function TitanTooltipText()
  local lines = {}
  if BRM.ButtonTooltipInfoLines then
    for _, line in ipairs(BRM.ButtonTooltipInfoLines()) do
      lines[#lines + 1] = line
    end
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cffb3b3b3Left click: toggle panel|r"
  lines[#lines + 1] = "|cffb3b3b3Right click: Options|r"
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
    pcall(addTitle, "|cffffd200Ideal Reminder System|r")
  end
  local addCommand = _G.TitanPanelRightClickMenu_AddCommand
  if type(addCommand) == "function" then
    pcall(addCommand, "|cffebe6d6Open Panel|r", TITAN_ID, function()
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
    info.text = "|cffebe6d6Sound|r"
    info.checked = BRM.GlobalDB().sound
    info.func = function()
      local gdb = BRM.GlobalDB()
      gdb.sound = not gdb.sound
      local sc = BRM._settingsControls
      if sc and sc.sound then sc.sound:SetChecked(gdb.sound) end
    end
    pcall(ddAddButton, info)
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
    pcall(ddAddButton, info)
    -- (1.4.0, Thaxtin 2026-12-27) Vendor toggles mirror
    -- the minimap menu: same checkmark shape, same
    -- VendorSetSetting writes. Restock panel-only.
    local ddAddSeparator = _G.UIDropDownMenu_AddSeparator
    if type(ddAddSeparator) == "function" then
      pcall(ddAddSeparator)
    end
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
      pcall(ddAddButton, info)
    end
    -- Panel TOOLTIP strata level 100 vs DropDownList1
    -- FULLSCREEN_DIALOG (sound-menu catch 2026-12-27):
    -- raise the list above the panel.
    local list = _G.DropDownList1
    if list and list.SetFrameStrata then
      pcall(list.SetFrameStrata, list, "TOOLTIP")
      pcall(list.SetFrameLevel, list, 200)
    end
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
      tooltipTitle = "|cffffd200" .. (ver and ("IRS " .. ver) or "IRS") .. "|r",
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
      -- No timeout (live catch 2026-12-31): Titan's handler
      -- has opened the menu synchronously above; stop
      -- Blizzard counting so it stays until click/Escape.
      -- Copied route: IDATA Broker.lua:428 WatchMenu after
      -- Titan toggle; watcher itself Minimap.lua.
      if button == "RightButton" and BRM.WatchDropDownMenu then
        BRM.WatchDropDownMenu()
      end
    end)
    -- (SOP section 27) Red T badge on the Titan icon,
    -- T staging identity only.
    if BRM.IsTestBuild and BRM.IsTestBuild() then
      local badge = btn:CreateFontString(nil,
        "OVERLAY", "GameFontNormalLarge")
      badge:SetPoint("BOTTOMLEFT", btn,
        "BOTTOMLEFT", 10, -2)
      badge:SetText("|cffff0000T|r")
    end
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

-- (1.4.0) LibDataBroker feed: the same words/order/colours
-- as the minimap and Titan tooltips, for broker bars.
-- Guarded — no library, no feed, no error.
local function CreateBrokerFeed()
  -- Titan Panel already surfaces the button; a same-named
  -- broker feed beside it makes Titan warn about a duplicate
  -- plugin (live catch 2026-12-26). Feed only without Titan.
  if _G.TitanPanelButton_UpdateButton then return end
  if not _G.LibStub then return end
  local ok, ldb = pcall(_G.LibStub, "LibDataBroker-1.1", true)
  if not ok or not ldb or type(ldb.NewDataObject) ~= "function" then
    return
  end
  local okObj, obj = pcall(ldb.NewDataObject, ldb,
    "IdealReminderSystem", {
      type = "data source",
      text = "IRS: all quiet",
      icon = "Interface\\Icons\\INV_Misc_PocketWatch_01",
      OnClick = function(_, btn)
        if btn == "LeftButton" and BRM.ToggleOptions then
          BRM.ToggleOptions()
        end
      end,
      OnTooltipShow = function(tt)
        tt:AddLine("|cffffd200IRS "
          .. (BRM.TocVersion and BRM.TocVersion()
            or BRM.VERSION or "") .. "|r")
        if BRM.ButtonTooltipInfoLines then
          for _, line in ipairs(BRM.ButtonTooltipInfoLines()) do
            tt:AddLine(line)
          end
        end
        tt:AddLine(" ")
        tt:AddLine("|cffb3b3b3Left click: toggle panel|r")
      end,
    })
  if okObj and obj then BRM._brokerFeed = obj end
end
local brokerEv = CreateFrame("Frame")
brokerEv:RegisterEvent("PLAYER_LOGIN")
brokerEv:SetScript("OnEvent", CreateBrokerFeed)
