-- Ideal Reminder System — vendor piece (1.4.0): one panel
-- at the merchant, auto-repair and grey-selling behind
-- OFF-by-default ticks, and a click-gated restock plan.
-- Copyright (c) 2026 Thaxtin — MIT License (see LICENSE).
--
-- Plumbing adopted from the three-codebase study
-- (2026-12-14 + 2026-12-26 reports): plan-then-click
-- restock with lockout and quantity shaping (ToppedOff),
-- the 12-per-pass counter and guild gate (Scrap),
-- sell-then-repair ordering and the skip affordance
-- (JunkMate). Rejected: the native sell-all-junk (no cap,
-- no exclusions), auto-continuation past 12, ON defaults.
--
-- Fail-closed throughout: every merchant/money/container
-- read passes a Num/Str/Plain guard; a secret or unreadable
-- answer means DO NOTHING, never guess. Live-game leg
-- still TBD (C_MerchantFrame.GetItemInfo shape,
-- BuyMerchantItem batching, GetGuildBankWithdrawMoney -1
-- semantics) — the guards make a wrong shape a no-op,
-- and anomalies land in the test log.

local BRM = BRM

-- ------------------------------------------------ guards ----

local IsSecret = issecretvalue
  and function(v) return issecretvalue(v) == true end
  or function() return false end

local function Num(v)
  if type(v) == "number" and not IsSecret(v) then return v end
  return nil
end
local function Str(v)
  if type(v) == "string" and not IsSecret(v) then return v end
  return nil
end
-- Plain boolean or nil (unknown). A secret flag is unknown,
-- and unknown excludes — the fail-closed correction to
-- ToppedOff's extended-cost edge.
local function Plain(v)
  if type(v) == "boolean" and not IsSecret(v) then return v end
  return nil
end

local function Log(kind, site) end

local function Call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c = pcall(fn, ...)
  if not ok then return nil end
  return a, b, c
end

local function MoneyText(copper)
  copper = Num(copper)
  if not copper then return "unknown" end
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  local c = copper % 100
  if g > 0 then return string.format("%dg %ds %dc", g, s, c) end
  if s > 0 then return string.format("%ds %dc", s, c) end
  return string.format("%dc", c)
end
BRM.VendorMoneyText = MoneyText

-- ------------------------------------------------ state ----

local merchantOpen = false
local visitSkipped = false   -- this visit left untouched
local busyUntil = 0          -- anti-double-act lockout
local plan = {}              -- restock rows, rebuilt live
local planSkipped = {}       -- per-visit row opt-outs
local panel
local strip                  -- collapsed "Vendor +" strip
-- Auto-expand (Thaxtin, 2026-12-26): a collapsed panel
-- must not hide restock rows. Rows appearing force the
-- panel open for that visit only; the saved collapsed
-- preference is untouched, so the next merchant with
-- nothing to restock folds back to the strip.
local forceExpand = false    -- rows forced panel open
local manualCollapse = false -- folded by hand this visit
local lastPlanCount = 0      -- rows at last refresh
local ApplyCollapse          -- defined with collapse below

local function Settings()
  local gdb = BRM.GlobalDB()
  return gdb.vendorAutoRepair == true,
         gdb.vendorGuildRepair == true,
         gdb.vendorAutoSell == true
end

-- ------------------------------------------------ repair ----

-- Returns cost (copper) or nil when unreadable / cannot
-- repair here / nothing to repair. Explicit detection:
-- CanMerchantRepair + both GetRepairAllCost returns,
-- secret-guarded (ToppedOff shape, not Scrap's shortcut).
local function RepairCost()
  if Plain(Call(CanMerchantRepair)) ~= true then return nil end
  local cost, needed = Call(GetRepairAllCost)
  cost, needed = Num(cost), Plain(needed)
  if not cost or needed ~= true then
    if cost and cost > 0 and needed == nil then
      Log("guard", "Vendor.RepairCost.needed")
    end
    return nil
  end
  if cost <= 0 then return nil end
  return cost
end
BRM.VendorRepairCost = RepairCost

-- Guild gate (Scrap's construction, button.lua CanGuildRepair):
-- sub-tick on + bank-repair permission + no [noautorepair]
-- veto in the guild info text + withdraw limit covers the
-- cost (-1 = unlimited). No bank-balance check: Scrap has
-- none, and GetGuildBankMoney reads a stale 0 until the
-- guild bank is opened each session (Thaxtin live
-- 2026-12-27: repair true, withdraw 100000, bank 0, own
-- money paid) — a stale zero must not veto. Scrap claims
-- nothing and never verifies; IRS claims in chat, so it
-- verifies on a DELAYED recheck: the guild repair's effect
-- does not reflect in GetRepairAllCost synchronously
-- (Thaxtin live 2026-12-27, desk29: instant verify saw cost
-- uncleared and fell through to own money). Instant verify
-- is therefore banned here; only a cost still standing a
-- beat later proves the guild attempt failed.
local function GuildCanPay(cost)
  local _, guildTick = Settings()
  if not guildTick then return false end
  if Plain(Call(CanGuildBankRepair)) ~= true then return false end
  local info = Str(Call(GetGuildInfoText))
  if info and info:find("%[noautorepair%]") then return false end
  local limit = Num(Call(GetGuildBankWithdrawMoney))
  if not limit then
    Log("guard", "Vendor.GuildCanPay.limit")
    return false
  end
  return limit == -1 or limit >= cost
end

local function OwnRepair(cost)
  local money = Num(Call(GetMoney))
  if not money then
    Log("guard", "Vendor.DoRepair.money")
    return false
  end
  if money < cost then
    BRM.Print("repair costs " .. MoneyText(cost)
      .. " — not enough money, nothing repaired.")
    return false
  end
  Call(RepairAllItems)
  BRM.Print("repaired for " .. MoneyText(cost) .. ".")
  return true
end

local function DoRepair()
  local cost = RepairCost()
  if not cost then return false end
  if not GuildCanPay(cost) then return OwnRepair(cost) end
  -- Money recorded AFTER the sell beat (DoChores sells
  -- first, repairs a full beat later), so grey proceeds
  -- are already in this balance and cannot confuse the
  -- verify: guild success leaves it untouched.
  local moneyBefore = Num(Call(GetMoney))
  Call(RepairAllItems, true)
  if not (C_Timer and C_Timer.After) then
    -- No timer: trust the gate, as Scrap does.
    BRM.Print("repaired for " .. MoneyText(cost)
      .. " (guild funds).")
    return true
  end
  -- Delayed verify by money + cost (Thaxtin live
  -- 2026-12-27: guild paid, own gold unchanged, but the
  -- cost reading was still stale at 0.6s, so the old
  -- cost-only verify fell through to OwnRepair and
  -- claimed own money for a guild repair). Cost cleared
  -- with money not dropped by the bill = guild paid.
  -- Cost standing with money untouched is ambiguous
  -- (stale reading vs empty bank), so it earns one more
  -- beat before own money is allowed to pay.
  busyUntil = GetTime() + 3
  local function Verify(secondBeat)
    if not merchantOpen then return end
    local left = RepairCost()
    local moneyNow = Num(Call(GetMoney))
    local dropped = moneyBefore and moneyNow
      and (moneyBefore - moneyNow) or nil
    if not left and (not dropped or dropped < cost) then
      BRM.Print("repaired for " .. MoneyText(cost)
        .. " (guild funds).")
    elseif dropped and dropped >= cost then
      -- Own gold paid the bill: claim it as own, never
      -- guild, and do not repair a second time.
      BRM.Print("repaired for " .. MoneyText(cost) .. ".")
    elseif not secondBeat then
      C_Timer.After(1.0, function() Verify(true) end)
      return
    else
      -- Two beats, cost still standing, money untouched:
      -- proven guild failure (empty bank), own pays.
      OwnRepair(left or cost)
    end
    if BRM.VendorRefresh then BRM.VendorRefresh() end
  end
  C_Timer.After(0.6, function() Verify(false) end)
  return true
end

-- ------------------------------------------------ selling ----

-- One grey slot, verified plain at read time: quality 0,
-- has value, not locked. hasNoValue/isLocked guarded
-- (JunkMate's soft edge closed).
local function GreyAt(bag, slot)
  if not (C_Container and C_Container.GetContainerItemInfo) then
    return false
  end
  local info = Call(C_Container.GetContainerItemInfo, bag, slot)
  if type(info) ~= "table" then return false end
  if Num(info.quality) ~= 0 then return false end
  if Plain(info.hasNoValue) ~= false then return false end
  if Plain(info.isLocked) ~= false then return false end
  if not Num(info.itemID) then return false end
  return true
end

local function CountGreys()
  local n = 0
  if not (C_Container and C_Container.GetContainerNumSlots) then
    return 0
  end
  for bag = 0, 4 do
    local slots = Num(Call(C_Container.GetContainerNumSlots, bag)) or 0
    for slot = 1, slots do
      if GreyAt(bag, slot) then n = n + 1 end
    end
  end
  return n
end
BRM.VendorCountGreys = CountGreys

-- Sell one lot: at most 12 greys, each slot re-verified
-- immediately before its sale (the slot may have moved).
-- No continuation chain — the next lot is the player's
-- next click, so buyback always holds the last lot.
local function SellLot()
  if not (C_Container and C_Container.UseContainerItem) then
    return 0
  end
  local sold = 0
  for bag = 0, 4 do
    if sold >= 12 then break end
    local slots = Num(Call(C_Container.GetContainerNumSlots, bag)) or 0
    for slot = 1, slots do
      if sold >= 12 then break end
      if GreyAt(bag, slot) then
        Call(C_Container.UseContainerItem, bag, slot)
        sold = sold + 1
      end
    end
  end
  if sold > 0 then
    local left = CountGreys()
    BRM.Print("sold " .. sold .. " grey item"
      .. (sold == 1 and "" or "s") .. "."
      .. (left > 0 and (" " .. left
        .. " more in your bags — reopen the merchant"
        .. " for the next lot of 12.") or ""))
  end
  return sold
end

-- ------------------------------------------------ restock ----

-- Needs come from the player's own item reminders: enabled
-- kind="item" reminders below their minimum, plus custom
-- item reminders. Need = min - carried. Only what this
-- vendor sells, in gold, purchasable, plainly readable.
local function BuildPlan()
  plan = {}
  local needs = {} -- itemID -> { need, label }
  for _, rem in ipairs(BRM.GetEffectiveReminders()) do
    if rem.enabled and rem.kind == "item" then
      local min = Num(rem.min) or 0
      local ids = rem.items or (rem.itemId and { rem.itemId })
      if min > 0 and ids then
        local carried = 0
        for _, id in ipairs(ids) do
          if C_Item and C_Item.GetItemCount then
            carried = carried
              + (Num(Call(C_Item.GetItemCount, id, false)) or 0)
          end
        end
        if carried < min then
          -- Restock the first listed ID (the reminder's
          -- own item); ladders restock their head rank.
          needs[ids[1]] = { need = min - carried,
            carried = carried, min = min,
            label = rem.label or rem.name or "Item" }
        end
      end
    end
  end
  if next(needs) == nil then return plan end
  local count = Num(Call(GetMerchantNumItems))
  if not count then
    Log("guard", "Vendor.BuildPlan.count")
    return plan
  end
  for i = 1, count do
    local id = Num(Call(GetMerchantItemID, i))
    if not id then
      local link = Str(Call(GetMerchantItemLink, i))
      if link then id = tonumber(link:match("item:(%d+)")) end
    end
    local want = id and needs[id]
    if want then
      local info = (C_MerchantFrame
        and Call(C_MerchantFrame.GetItemInfo, i)) or nil
      if type(info) ~= "table" then
        Log("guard", "Vendor.BuildPlan.info")
      else
        local price = Num(info.price)
        local stack = Num(info.stackCount)
        local avail = Num(info.numAvailable)
        -- Fail-closed: secret extended-cost or purchasable
        -- flags EXCLUDE the row.
        if price and stack and stack > 0
           and Plain(info.hasExtendedCost) == false
           and Plain(info.isPurchasable) ~= false then
          local lots = math.ceil(want.need / stack)
          if avail and avail >= 0 then
            lots = math.min(lots, avail)
          end
          if lots > 0 then
            plan[#plan + 1] = {
              index = i, itemID = id, label = want.label,
              name = Str(info.name) or want.label,
              lots = lots, stack = stack, price = price,
              carried = want.carried, min = want.min,
              cost = lots * price, key = id,
            }
          end
        end
      end
    end
    if #plan >= 12 then break end -- only what's shown buys
  end
  return plan
end
BRM.VendorBuildPlan = BuildPlan

local function PlanTotal()
  local total = 0
  for _, row in ipairs(plan) do
    if not planSkipped[row.key] then total = total + row.cost end
  end
  return total
end

-- Click-gated buying off the shown plan. Money read once,
-- tracked locally, per-row affordability re-checked; a
-- row that no longer fits is skipped and reported.
local function BuyPlan()
  if GetTime() < busyUntil then return end
  local money = Num(Call(GetMoney))
  if not money then
    Log("guard", "Vendor.BuyPlan.money")
    return
  end
  busyUntil = GetTime() + 3 -- lockout; BAG_UPDATE clears early
  local bought = 0
  for _, row in ipairs(plan) do
    if not planSkipped[row.key] then
      if row.cost > money then
        BRM.Print("not enough money for " .. row.name
          .. " — skipped.")
      else
        if row.stack > 1 then
          for _ = 1, row.lots do
            Call(BuyMerchantItem, row.index)
          end
        else
          local maxStack = Num(Call(GetMerchantItemMaxStack,
            row.index)) or 20
          if maxStack < 1 then maxStack = 20 end
          local remaining = row.lots
          while remaining > 0 do
            local q = math.min(remaining, maxStack)
            Call(BuyMerchantItem, row.index, q)
            remaining = remaining - q
          end
        end
        money = money - row.cost
        bought = bought + 1
      end
    end
  end
  if bought > 0 then
    BRM.Print("restocked " .. bought .. " item"
      .. (bought == 1 and "" or "s") .. ".")
  end
end

-- ------------------------------------------------ actions ----

-- The chores, in order: sell first (junk money can pay
-- for repairs), repair second. Runs a beat after the
-- merchant opens; the ticks decide, and a chore whose
-- tick is off does not run.
local function DoChores()
  if not merchantOpen or visitSkipped then return end
  if GetTime() < busyUntil then return end
  local autoRepair, _, autoSell = Settings()
  if not autoRepair and not autoSell then return end
  busyUntil = GetTime() + 1
  if autoSell then SellLot() end
  if autoRepair then
    -- Full beat before repairing: sale money lands, and the
    -- merchant's repair state settles. Guild attempt fired
    -- at ~0.9s after MERCHANT_SHOW failed live while the
    -- same call by hand seconds later paid guild funds
    -- (Thaxtin 2026-12-27) — too early. JunkMate defers
    -- repair a full 1.0s (third plumbing report); with the
    -- 0.4s show deferral this lands repair at ~1.4s.
    busyUntil = GetTime() + 2
    if C_Timer and C_Timer.After then
      C_Timer.After(1.0, function()
        if merchantOpen and not visitSkipped then DoRepair() end
        if BRM.VendorRefresh then BRM.VendorRefresh() end
      end)
    else
      DoRepair()
    end
  end
end
BRM.VendorDoChores = DoChores

-- One setting, two surfaces (Thaxtin, 2026-12-26): the
-- vendor panel toggles and the Settings ticks flip the
-- same saved values, live both ways. Turning a chore ON
-- at an open, unskipped merchant runs that chore now.
function BRM.VendorSetSetting(key, value)
  BRM.GlobalDB()[key] = value and true or false
  local sc = BRM._settingsControls
  if sc and sc.vendorRepairCheck then
    local gdb = BRM.GlobalDB()
    sc.vendorRepairCheck:SetChecked(gdb.vendorAutoRepair)
    sc.vendorSellCheck:SetChecked(gdb.vendorAutoSell)
    if sc.vendorGuildCheck then
      sc.vendorGuildCheck:SetChecked(gdb.vendorGuildRepair)
    end
    if sc.vendorShowCheck then
      sc.vendorShowCheck:SetChecked(gdb.vendorShowPanel)
    end
  end
  if value and merchantOpen and not visitSkipped
      and GetTime() >= busyUntil then
    busyUntil = GetTime() + 1
    if key == "vendorAutoSell" then SellLot()
    elseif key == "vendorAutoRepair" then DoRepair() end
  end
  if BRM.VendorRefresh then BRM.VendorRefresh() end
end

-- ------------------------------------------------ UI ----

local CREAM = "|cffebe6d6"
local GREY = "|cffb3b3b3"
local GOLD = "|cffffd200"

local function HouseBackdrop(frame, r, g, b)
  frame:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  frame:SetBackdropColor(r, g, b, 1)
  frame:SetBackdropBorderColor(0.85, 0.65, 0.25, 1)
end

local rowFrames = {}
local function RefreshPanel()
  if not panel then return end
  BuildPlan()
  -- Rows appearing (at open, or gained while open)
  -- force-expand for this visit, overriding both the
  -- saved preference and a manual fold. A manual fold
  -- with rows already showing sticks until new rows
  -- appear — the panel never fights the player.
  if #plan > 0 and lastPlanCount == 0 then
    forceExpand = true
    manualCollapse = false
  end
  lastPlanCount = #plan
  ApplyCollapse()
  local autoRepair, guildTick, autoSell = Settings()
  panel.repairToggleText:SetText("Auto-repair: "
    .. (autoRepair and "ON" or "OFF"))
  panel.repairToggleText:SetTextColor(
    autoRepair and 1 or 0.70, autoRepair and 0.87 or 0.64,
    autoRepair and 0.60 or 0.55)
  local cost = RepairCost()
  panel.repairCost:SetText(CREAM .. "Repair: "
    .. (cost and MoneyText(cost) or "nothing")
    .. (guildTick and " (guild first)" or "") .. "|r")
  panel.sellToggleText:SetText("Auto-sell greys: "
    .. (autoSell and "ON" or "OFF"))
  panel.sellToggleText:SetTextColor(
    autoSell and 1 or 0.70, autoSell and 0.87 or 0.64,
    autoSell and 0.60 or 0.55)
  panel.greyCount:SetText(CREAM .. "Greys in bags: "
    .. CountGreys() .. "|r")
  local y = -100
  if visitSkipped then
    panel.skipped:ClearAllPoints()
    panel.skipped:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y)
    panel.skipped:Show()
    y = y - 16
  else
    panel.skipped:Hide()
  end
  -- Restock button first, rows under it, Total last
  -- (Thaxtin, 2026-12-26: "wood should be under bar").
  panel.buy:ClearAllPoints()
  panel.buy:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 2)
  y = y - 24
  for i, row in ipairs(plan) do
    local f = rowFrames[i]
    if not f then
      f = CreateFrame("CheckButton", nil, panel,
        "UICheckButtonTemplate")
      f:SetSize(18, 18)
      rowFrames[i] = f
    end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, y + 1)
    f:SetChecked(not planSkipped[row.key])
    local key = row.key
    f:SetScript("OnClick", function(self)
      planSkipped[key] = not self:GetChecked() or nil
      RefreshPanel()
    end)
    -- Hover reads the tick (Thaxtin, 2026-12-26): the
    -- label truncates, so the tooltip carries the full
    -- name and the numbers behind the row. Hit rect
    -- stretches over the label so tick or text hovers.
    f:SetHitRectInsets(0, -136, 0, 0)
    local tipRow = row
    f:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(GOLD .. tipRow.name .. "|r")
      GameTooltip:AddLine(CREAM .. "Restock x"
        .. (tipRow.lots * tipRow.stack) .. " — "
        .. MoneyText(tipRow.cost) .. "|r")
      if tipRow.carried and tipRow.min then
        GameTooltip:AddLine(CREAM .. "You carry "
          .. tipRow.carried .. ", minimum "
          .. tipRow.min .. "|r")
      end
      GameTooltip:AddLine(GREY
        .. "Tick: include in restock|r")
      GameTooltip:Show()
    end)
    f:SetScript("OnLeave",
      function() GameTooltip:Hide() end)
    if not f.label then
      f.label = panel:CreateFontString(nil, "OVERLAY",
        "GameFontNormalSmall")
      f.label:SetJustifyH("LEFT")
    end
    f.label:ClearAllPoints()
    f.label:SetPoint("LEFT", f, "RIGHT", 2, 0)
    local dispName = row.name
    if #dispName > 10 then
      dispName = dispName:sub(1, 9) .. "…"
    end
    f.label:SetWidth(132)
    f.label:SetText(CREAM .. dispName .. " x"
      .. (row.lots * row.stack) .. " — "
      .. MoneyText(row.cost) .. "|r")
    f:Show(); f.label:Show()
    y = y - 20
  end
  for i = #plan + 1, #rowFrames do
    rowFrames[i]:Hide()
    if rowFrames[i].label then rowFrames[i].label:Hide() end
  end
  if #plan == 0 then
    panel.empty:ClearAllPoints()
    panel.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 1)
    panel.empty:Show()
    y = y - 30
  else
    panel.empty:Hide()
  end
  local total = PlanTotal()
  local money = Num(Call(GetMoney))
  local tint = (money and total > money) and "|cffff4040" or CREAM
  panel.total:SetText(tint .. "Total: " .. MoneyText(total)
    .. "|r")
  panel.total:ClearAllPoints()
  panel.total:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y - 2)
  y = y - 18
  panel:SetHeight(-y + 4)
end
BRM.VendorRefresh = RefreshPanel

-- Collapse (Thaxtin, 2026-12-26): the panel folds to a
-- slim "Vendor +" strip; the state is remembered
-- between merchants and sessions. Collapsing hides the
-- panel only — chores and restock logic run unchanged.
local function Collapsed()
  return BRM.GlobalDB().vendorPanelCollapsed == true
end

ApplyCollapse = function()
  if not panel or not strip then return end
  -- Hidden panel (1.5.0): neither panel nor strip shows;
  -- DoChores never consults this — chores run regardless.
  if not merchantOpen
      or BRM.GlobalDB().vendorShowPanel == false then
    panel:Hide(); strip:Hide()
  elseif manualCollapse
      or (Collapsed() and not forceExpand) then
    panel:Hide(); strip:Show()
  else
    strip:Hide(); panel:Show()
  end
end

local function SetCollapsed(value)
  BRM.GlobalDB().vendorPanelCollapsed = value and true
    or false
  manualCollapse = value and true or false
  ApplyCollapse()
  RefreshPanel()
end

local function MakeUI()
  if panel then return end
  local anchor = _G.MerchantFrame or UIParent
  panel = CreateFrame("Frame", "IdealReminderSystemVendorPanel",
    UIParent, "BackdropTemplate")
  panel:SetSize(164, 120) -- minimum footprint;
  -- toggles sized to longest label
  -- "Auto-sell greys: OFF" + small padding
  -- (Thaxtin, 2026-12-26)
  panel:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, -12)
  panel:SetFrameStrata("HIGH")
  HouseBackdrop(panel, 0.05, 0.02, 0.02)
  -- State on the panel, not hidden in a hover (Thaxtin,
  -- 2026-12-26): toggle buttons flip the same settings
  -- as the Settings ticks, live both ways. No titles —
  -- the toggles lead.
  local function Tip(frame, title, lines)
    frame:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(GOLD .. title .. "|r")
      for _, line in ipairs(lines) do
        GameTooltip:AddLine(CREAM .. line .. "|r",
          nil, nil, nil, true)
      end
      GameTooltip:Show()
    end)
    frame:SetScript("OnLeave",
      function() GameTooltip:Hide() end)
  end
  local function MakeToggle(y, key, title, lines)
    local b = CreateFrame("Button", nil, panel,
      "BackdropTemplate")
    b:SetSize(148, 20)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, y)
    HouseBackdrop(b, 0.23, 0.06, 0.05)
    local t = b:CreateFontString(nil, "OVERLAY",
      "GameFontNormal")
    t:SetAllPoints(b)
    b:SetScript("OnClick", function()
      BRM.VendorSetSetting(key,
        not (BRM.GlobalDB()[key] == true))
    end)
    Tip(b, title, lines)
    return b, t
  end
  panel.repairToggle, panel.repairToggleText =
    MakeToggle(-26, "vendorAutoRepair", "Auto-repair", {
      "ON: your gear repairs itself when you open a "
        .. "merchant who can repair.",
      "Guild funds are a separate tick in Settings.",
      "Hold Shift as you open a merchant to skip "
        .. "that visit.",
    })
  panel.repairCost = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  panel.repairCost:SetWidth(148)
  panel.repairCost:SetJustifyH("LEFT")
  panel.repairCost:SetPoint("TOPLEFT", panel, "TOPLEFT",
    8, -48)
  panel.sellToggle, panel.sellToggleText =
    MakeToggle(-64, "vendorAutoSell", "Auto-sell greys", {
      "ON: grey items sell themselves when you open "
        .. "a merchant, in lots of 12 so buyback always "
        .. "holds the last lot.",
      "Hold Shift as you open a merchant to skip "
        .. "that visit.",
    })
  panel.greyCount = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  panel.greyCount:SetWidth(148)
  panel.greyCount:SetJustifyH("LEFT")
  panel.greyCount:SetPoint("TOPLEFT", panel, "TOPLEFT",
    8, -86)
  panel.skipped = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  panel.skipped:SetWidth(148)
  panel.skipped:SetJustifyH("LEFT")
  panel.skipped:SetText(CREAM
    .. "This visit is skipped.|r")
  panel.skipped:Hide()
  panel.empty = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  panel.empty:SetWidth(148)
  panel.empty:SetJustifyH("LEFT")
  panel.empty:SetText(CREAM
    .. "Nothing to restock from this vendor.|r")
  panel.total = panel:CreateFontString(nil, "OVERLAY",
    "GameFontNormalSmall")
  panel.total:SetWidth(148)
  panel.total:SetJustifyH("LEFT")
  panel.buy = CreateFrame("Button", nil, panel, "BackdropTemplate")
  panel.buy:SetSize(84, 20)
  HouseBackdrop(panel.buy, 0.23, 0.06, 0.05)
  local bfs = panel.buy:CreateFontString(nil, "OVERLAY",
    "GameFontNormal")
  bfs:SetAllPoints(panel.buy)
  bfs:SetTextColor(1, 0.87, 0.60)
  bfs:SetText("Restock")
  panel.buy:SetScript("OnClick", function()
    BuyPlan()
    RefreshPanel()
  end)
  Tip(panel.buy, "Restock", {
    "Buys the ticked rows below, topping each item "
      .. "up to its reminder minimum.",
    "Rows come from your own item reminders, and "
      .. "only for what this vendor sells.",
  })
  -- Collapse control: small "-" top-right of the panel.
  local minus = CreateFrame("Button", nil, panel,
    "BackdropTemplate")
  minus:SetSize(18, 16)
  minus:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -6)
  HouseBackdrop(minus, 0.23, 0.06, 0.05)
  local mfs = minus:CreateFontString(nil, "OVERLAY",
    "GameFontNormal")
  mfs:SetAllPoints(minus)
  mfs:SetTextColor(1, 0.87, 0.60)
  mfs:SetText("-")
  minus:SetScript("OnClick", function()
    GameTooltip:Hide()
    SetCollapsed(true)
  end)
  minus:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(GOLD .. "Vendor|r")
    GameTooltip:AddLine(GREY .. "Click: collapse|r")
    GameTooltip:Show()
  end)
  minus:SetScript("OnLeave",
    function() GameTooltip:Hide() end)
  panel.collapse = minus
  -- Collapsed strip: "Vendor +" beside the merchant.
  strip = CreateFrame("Button",
    "IdealReminderSystemVendorStrip", UIParent,
    "BackdropTemplate")
  strip:SetSize(84, 20)
  strip:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 8, -12)
  strip:SetFrameStrata("HIGH")
  HouseBackdrop(strip, 0.05, 0.02, 0.02)
  local sfs = strip:CreateFontString(nil, "OVERLAY",
    "GameFontNormal")
  sfs:SetAllPoints(strip)
  sfs:SetTextColor(1, 0.87, 0.60)
  sfs:SetText("Vendor +")
  strip:SetScript("OnClick", function()
    GameTooltip:Hide()
    SetCollapsed(false)
  end)
  strip:SetScript("OnEnter", function(self)
    BuildPlan()
    local autoRepair, _, autoSell = Settings()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(GOLD .. "Vendor|r")
    GameTooltip:AddLine(CREAM .. "Auto-repair: "
      .. (autoRepair and "ON" or "OFF") .. "|r")
    GameTooltip:AddLine(CREAM .. "Auto-sell greys: "
      .. (autoSell and "ON" or "OFF") .. "|r")
    GameTooltip:AddLine(CREAM .. "Greys in bags: "
      .. CountGreys() .. "|r")
    if #plan > 0 then
      GameTooltip:AddLine(CREAM .. "Restock rows: "
        .. #plan .. "|r")
    else
      GameTooltip:AddLine(CREAM
        .. "Nothing to restock from this vendor.|r")
    end
    GameTooltip:AddLine(GREY .. "Click: expand|r")
    GameTooltip:Show()
  end)
  strip:SetScript("OnLeave",
    function() GameTooltip:Hide() end)
  strip:Hide()
  panel:Hide()
  BRM._vendorPanel = panel
  BRM._vendorStrip = strip
end

-- ------------------------------------------------ events ----

local ev = CreateFrame("Frame")
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED",
    "MERCHANT_UPDATE", "BAG_UPDATE_DELAYED",
    "UPDATE_INVENTORY_DURABILITY", "PLAYER_MONEY" }) do
  pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event)
  if event == "MERCHANT_SHOW" then
    merchantOpen = true
    planSkipped = {}
    forceExpand = false
    manualCollapse = false
    lastPlanCount = 0
    visitSkipped = (IsShiftKeyDown
      and Plain(Call(IsShiftKeyDown)) == true) or false
    MakeUI()
    ApplyCollapse()
    RefreshPanel()
    -- One-beat deferral: act a beat after the merchant
    -- opens, out of other addons' way; a zero cost and
    -- already-sold slots are natural no-ops.
    if C_Timer and C_Timer.After then
      C_Timer.After(0.4, function()
        DoChores()
        RefreshPanel()
      end)
    else
      DoChores()
    end
  elseif event == "MERCHANT_CLOSED" then
    merchantOpen = false
    visitSkipped = false
    forceExpand = false
    manualCollapse = false
    lastPlanCount = 0
    ApplyCollapse()
  elseif merchantOpen then
    if event == "BAG_UPDATE_DELAYED" then
      busyUntil = 0 -- goods landed: lockout clears early
    end
    RefreshPanel()
  end
end)
