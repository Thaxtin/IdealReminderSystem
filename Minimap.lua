-- Ideal Reminder System — minimap button (hand-rolled, no libraries).
-- Left-click opens/closes the options panel; drag moves the button
-- around the minimap edge. Angle is saved in the account settings.

-- MINIMAP ICON: clock face (pocket watch), chosen by Jason 2026-11-23
local MINIMAP_ICON = "Interface\\Icons\\INV_Misc_PocketWatch_01"

local BRM = BRM

local button, dragging, dragMoved = nil, false, false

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

  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(BRM.TITLE)
    GameTooltip:AddLine("Left-click: options", 1, 1, 1)
    GameTooltip:AddLine("Drag: move button", 1, 1, 1)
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
  button:SetScript("OnClick", function()
    -- A drag that actually moved the button is not a click.
    if dragMoved then dragMoved = false; return end
    if BRM.ToggleOptions then BRM.ToggleOptions() end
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
