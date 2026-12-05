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
  local n = #ActiveAlerts()
  if n > 0 then
    return "Reminders: ", string.format("%d active", n)
  end
  return "Reminders: ", "all quiet"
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
  lines[#lines + 1] =
    "Click: open the Ideal Reminder System panel"
  return table.concat(lines, "\n")
end

function BRM.RefreshTitan()
  if titanButton
     and type(TitanPanelButton_UpdateButton) == "function" then
    pcall(TitanPanelButton_UpdateButton, TITAN_ID)
  end
end

local function CreateTitanButton()
  if titanButton then return end
  if type(TitanPanelButton_UpdateButton) ~= "function" then
    return
  end
  local ok = pcall(function()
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
      category = "Information",
      version = ver or "",
      menuText = "Ideal Reminder System",
      tooltipTitle = "Ideal Reminder System",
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
