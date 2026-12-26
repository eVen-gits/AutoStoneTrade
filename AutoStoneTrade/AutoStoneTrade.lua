-- AutoStoneTrade: not yet tried in the live game client.
-- When another player opens a trade with you, put your best Healthstone into
-- the trade. When they put an item into the trade, take the stone back out.
-- The trade stays open and you still press Trade yourself: the game keeps
-- trade acceptance for a real click. AcceptTrade is deliberately never called.
-- What happens when they add an item is the "mode" setting: remove (default)
-- or keep. Both are in Options > AddOns > AutoStoneTrade and under /ast.

local STONES = { -- best first: Major, Greater, plain, Lesser, Minor; 2/2, 1/2, 0/2 talent
  19013, 19012, 9421, 19011, 19010, 5510, 19009, 19008, 5509,
  19007, 19006, 5511, 19005, 19004, 5512,
}
local RANK = {} -- item ID to position in STONES, 1 is best
for i, id in ipairs(STONES) do RANK[id] = i end

local TRADE_SLOTS = 7            -- 1-6 trade, 7 is "will not be traded"
local RETRY_DELAY, MAX_TRIES = 0.2, 15 -- Forever fills trade slots a moment after TRADE_SHOW
local SELF_OPEN_WINDOW = 3       -- seconds: a trade that opens this soon after you asked is yours

local MODES = { remove = true, keep = true }
local DEFAULTS = { enabled = true, mode = "remove" }

local db
local state = { open = false, gen = 0, placed = false, removed = false, selfOpenedAt = nil, mine = false }

-- Options > AddOns page: a vertical layout, drawn like the game's own settings.
-- The take-out box is a proxy because it maps a boolean onto db.mode.
local function buildOptions()
  if not (Settings and Settings.RegisterVerticalLayoutCategory) then return end
  local category = Settings.RegisterVerticalLayoutCategory("AutoStoneTrade")
  local enabled = Settings.RegisterAddOnSetting(category, "AutoStoneTrade_enabled", "enabled", db,
    Settings.VarType.Boolean, "Trade my best Healthstone", DEFAULTS.enabled)
  Settings.CreateCheckbox(category, enabled, "Put your best Healthstone into trades other players open.")
  local takeOut = Settings.RegisterProxySetting(category, "AutoStoneTrade_takeOut", Settings.VarType.Boolean,
    "Take it back out when they add an item", true,
    function() return db.mode == "remove" end,
    function(v) db.mode = v and "remove" or "keep" end)
  Settings.CreateCheckbox(category, takeOut, "Off keeps the stone in the trade.")
  Settings.RegisterAddOnCategory(category)
end

local function public(v) return not (issecretvalue and issecretvalue(v)) end

local function say(msg) print("|cff9482c9AutoStoneTrade:|r " .. msg) end

-- "yes", "no" or "unknown" (slots not readable yet)
local function targetHasItem()
  for slot = 1, TRADE_SLOTS do
    local ok, name, texture, _, _, _, _, itemID = pcall(GetTradeTargetItemInfo, slot)
    if not ok or not public(name) or not public(texture) or not public(itemID) then return "unknown" end
    if name or texture or (itemID and itemID > 0) then return "yes" end
  end
  return "no"
end

-- slot holding a healthstone, whether any slot is used, whether slots were readable
local function playerSlots()
  local stoneSlot, any = nil, false
  for slot = 1, TRADE_SLOTS do
    local ok, name, texture, _, _, _, _, _, itemID = pcall(GetTradePlayerItemInfo, slot)
    if not ok or not public(name) or not public(texture) or not public(itemID) then return nil, true, false end
    if name or texture or (itemID and itemID > 0) then
      any = true
      if itemID and RANK[itemID] and not stoneSlot then stoneSlot = slot end
    end
  end
  return stoneSlot, any, true
end

local function findStone()
  local bestBag, bestSlot, bestCount, bestRank
  for bag = 0, NUM_BAG_SLOTS or 4 do
    local n = C_Container.GetContainerNumSlots(bag)
    if public(n) and n then
      for slot = 1, n do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        local rank = info and public(info.itemID) and RANK[info.itemID]
        if rank and (not bestRank or rank < bestRank) and public(info.isLocked) and not info.isLocked then
          bestBag, bestSlot, bestCount, bestRank = bag, slot, info.stackCount or 1, rank
        end
      end
    end
  end
  return bestBag, bestSlot, bestCount
end

-- returns true when it is worth trying again shortly
local function tryPlace(gen)
  if gen ~= state.gen or not state.open or state.placed or state.removed then return false end
  if not db.enabled then return false end
  if state.mine then return false end
  if InCombatLockdown() then return false end
  local target = targetHasItem()
  if target == "unknown" then return true end
  if target == "yes" then return false end -- they offered something first: leave the trade alone
  local _, any, readable = playerSlots()
  if not readable then return true end
  if any then return false end             -- you already put something in
  if GetCursorInfo() then return false end -- you are holding something
  local bag, slot, count = findStone()
  if not bag then return false end
  if count > 1 then
    C_Container.SplitContainerItem(bag, slot, 1)
  else
    C_Container.PickupContainerItem(bag, slot)
  end
  if GetCursorInfo() ~= "item" then return false end
  state.placed = true
  ClickTradeButton(1)
  return false
end

local function schedule(gen, attempt)
  C_Timer.After(RETRY_DELAY, function()
    if tryPlace(gen) and attempt < MAX_TRIES then schedule(gen, attempt + 1) end
  end)
end

local function onTargetItem()
  if not state.placed or state.removed or not db.enabled then return end
  if db.mode == "keep" then return end
  if targetHasItem() == "no" then return end
  local stoneSlot = playerSlots()
  if not stoneSlot then return end
  if GetCursorInfo() then return end -- never drop something you are holding
  ClickTradeButton(stoneSlot)        -- lifts the stone out of the trade slot
  if GetCursorInfo() == "item" then ClearCursor() end -- and back to its bag slot
  state.removed = true
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("TRADE_SHOW")
frame:RegisterEvent("TRADE_TARGET_ITEM_CHANGED")
frame:RegisterEvent("TRADE_CLOSED")
frame:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "AutoStoneTrade" then
      AutoStoneTradeDB = AutoStoneTradeDB or {}
      db = AutoStoneTradeDB
      for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
      end
      if not MODES[db.mode] then db.mode = DEFAULTS.mode end
      buildOptions()
    end
  elseif event == "TRADE_SHOW" then
    state.gen = state.gen + 1
    state.open, state.placed, state.removed = true, false, false
    -- Decided once: a trade you asked for within the window is yours, however long slots take to fill.
    state.mine = state.selfOpenedAt ~= nil and GetTime() - state.selfOpenedAt <= SELF_OPEN_WINDOW
    state.selfOpenedAt = nil
    schedule(state.gen, 1)
  elseif event == "TRADE_TARGET_ITEM_CHANGED" then
    onTargetItem()
  elseif event == "TRADE_CLOSED" then
    state.gen = state.gen + 1
    state.open, state.mine = false, false
  end
end)

-- A trade you start yourself gets no stone: only trades others open do.
-- (Forever 1.60.1 has no DropItemOnUnit global, so only InitiateTrade is hooked.)
local function markSelfOpened() state.selfOpenedAt = GetTime() end
if type(InitiateTrade) == "function" then hooksecurefunc("InitiateTrade", markSelfOpened) end

SLASH_AUTOSTONETRADE1 = "/ast"
SlashCmdList.AUTOSTONETRADE = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if cmd == "on" or cmd == "off" then
    db.enabled = (cmd == "on")
  elseif cmd == "mode" and MODES[arg] then
    db.mode = arg
  elseif cmd ~= "" and cmd ~= "status" then
    say("/ast on | off | mode remove | keep")
    return
  end
  say((db.enabled and "on" or "off") .. ", when they add an item: " .. db.mode)
end
