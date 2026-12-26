-- Stub test for AutoStoneTrade. Run: lua5.1 tests/run.lua <path to AutoStoneTrade.lua>
-- It models bags, cursor and both sides of a trade the way the game's own trade
-- frame uses them. It cannot prove in-game behaviour, only the addon's logic.
local addonPath = assert(arg[1], "usage: lua5.1 run.lua AutoStoneTrade.lua")
local passed, failed = 0, 0
local function check(cond, what)
  if cond then passed = passed + 1; io.write("ok   ", what, "\n") else failed = failed + 1; io.write("FAIL ", what, "\n") end
end

local world
local function fresh()
  world = {
    now = 100, combat = false, timers = {}, prints = {},
    bags = { [0] = {}, {}, {}, {}, {} }, size = 16,
    cursor = nil, -- { bag, slot }
    player = {}, target = {}, events = {},
    clicks = 0, accepted = false, cancelled = false,
  }
end

-- WoW API stubs -------------------------------------------------------------
NUM_BAG_SLOTS = 4
function issecretvalue(v) return type(v) == "table" and v.secret == true end
function GetTime() return world.now end
function InCombatLockdown() return world.combat end
function print(...) table.insert(world.prints, table.concat({...}, " ")) end
C_Timer = { After = function(d, fn) table.insert(world.timers, { at = world.now + d, fn = fn }) end }
C_Container = {
  GetContainerNumSlots = function(bag) return world.bags[bag] and world.size or 0 end,
  GetContainerItemInfo = function(bag, slot)
    local it = world.bags[bag] and world.bags[bag][slot]
    if not it then return nil end
    return { itemID = it.id, stackCount = it.count, isLocked = it.locked or false }
  end,
  PickupContainerItem = function(bag, slot)
    local it = world.bags[bag][slot]
    if it and not it.locked and not world.cursor then world.cursor = { bag = bag, slot = slot }; it.locked = true end
  end,
  SplitContainerItem = function(bag, slot, n)
    local it = world.bags[bag][slot]
    if it and not it.locked and not world.cursor then world.cursor = { bag = bag, slot = slot, split = n }; it.locked = true end
  end,
}
function GetCursorInfo() if world.cursor then return "item", world.bags[world.cursor.bag][world.cursor.slot].id end end
function ClearCursor()
  if world.cursor then world.bags[world.cursor.bag][world.cursor.slot].locked = false; world.cursor = nil end
end
local fire
function ClickTradeButton(i)
  world.clicks = world.clicks + 1
  if world.cursor then
    if not world.player[i] then
      world.player[i] = world.cursor; world.cursor = nil
      fire("TRADE_PLAYER_ITEM_CHANGED", i)
    end
  elseif world.player[i] then
    world.cursor = world.player[i]; world.player[i] = nil
    fire("TRADE_PLAYER_ITEM_CHANGED", i)
  end
end
function GetTradePlayerItemInfo(i)
  local ref = world.player[i]
  if world.unreadable then return { secret = true } end
  if not ref then return nil, nil, 0, nil, nil, false, false, 0 end
  local it = world.bags[ref.bag][ref.slot]
  return "Item" .. it.id, 1234, 1, 1, nil, false, false, it.id
end
function GetTradeTargetItemInfo(i)
  if world.unreadable then return { secret = true } end
  local id = world.target[i]
  if not id then return nil, nil, 0, nil, false, nil, 0 end
  return "Item" .. id, 5678, 1, 1, true, nil, id
end
function AcceptTrade() world.accepted = true end
function CancelTrade() world.cancelled = true end
function InitiateTrade(unit) end
function hooksecurefunc(name, fn)
  local orig = _G[name]
  _G[name] = function(...) local r = orig(...); fn(...); return r end
end
local frames, panels = {}, {}
function CreateFrame()
  local f = { reg = {} }
  function f:RegisterEvent(e) self.reg[e] = true end
  function f:SetScript(_, fn) self.onEvent = fn end
  table.insert(frames, f)
  return f
end
Settings = {
  VarType = { Boolean = "boolean" },
  RegisterVerticalLayoutCategory = function(name) panels.name = name; return { boxes = {} } end,
  RegisterAddOnSetting = function(cat, _, key, tbl)
    return { GetValue = function() return tbl[key] end, SetValue = function(_, v) tbl[key] = v end }
  end,
  RegisterProxySetting = function(cat, _, _, _, _, get, set)
    return { GetValue = function() return get() end, SetValue = function(_, v) set(v) end }
  end,
  CreateCheckbox = function(cat, setting) table.insert(cat.boxes, setting) end,
  RegisterAddOnCategory = function(cat) panels.registered = cat end,
}
SlashCmdList = {}
fire = function(event, ...)
  table.insert(world.events, event)
  for _, f in ipairs(frames) do if f.reg[event] and f.onEvent then f.onEvent(f, event, ...) end end
end
local function advance(sec)
  local stop = world.now + sec
  while true do
    table.sort(world.timers, function(a, b) return a.at < b.at end)
    local t = world.timers[1]
    if not t or t.at > stop then break end
    table.remove(world.timers, 1); world.now = t.at; t.fn()
  end
  world.now = stop
end

-- Load the addon once (it keeps module state; each case resets the world) ----
fresh()
dofile(addonPath)
fire("ADDON_LOADED", "AutoStoneTrade")

local function open() world.player, world.target = {}, {}; fire("TRADE_SHOW") end
local function close() fire("TRADE_CLOSED"); world.player, world.target = {}, {} end
local function stoneInTrade() for i = 1, 7 do if world.player[i] then return world.player[i] end end end
local function reset() close(); local d = AutoStoneTradeDB; fresh(); AutoStoneTradeDB = d; AutoStoneTradeDB.enabled = true; AutoStoneTradeDB.mode = "remove" end

-- 1. Someone opens a trade: the best stone goes into slot 1 after the short wait
reset()
world.bags[0][3] = { id = 5512, count = 1 }   -- Minor
world.bags[2][7] = { id = 19013, count = 1 }  -- Major 2/2
open()
check(stoneInTrade() == nil, "nothing placed at the moment TRADE_SHOW fires")
advance(0.25)
local s = stoneInTrade()
check(s and s.bag == 2 and s.slot == 7, "Major Healthstone (19013) placed, not the Minor one")
check(world.player[1] ~= nil, "stone sits in trade slot 1")
check(not world.accepted, "trade is never accepted by the addon")

-- 2. They put an item in: the stone comes back out and returns to its bag slot; trade stays open
world.target[1] = 2589 -- Linen Cloth
fire("TRADE_TARGET_ITEM_CHANGED", 1)
check(stoneInTrade() == nil, "stone removed after the partner adds an item")
check(world.cursor == nil, "cursor is empty afterwards")
check(world.bags[2][7] and world.bags[2][7].locked == false, "stone is back in bag 2 slot 7, unlocked")
check(not world.cancelled, "trade is not cancelled, only the stone is taken out")
-- the partner takes their item back and bags change: the empty trade must not tempt a re-add
world.target[1] = nil; fire("TRADE_TARGET_ITEM_CHANGED", 1)
fire("TRADE_PLAYER_ITEM_CHANGED", 1); fire("BAG_UPDATE", 0)
advance(5)
check(stoneInTrade() == nil and world.clicks == 2, "stone is not put back later in the same trade (the aura's BAG_UPDATE re-add bug)")

-- 2b. A target-side change that leaves their side empty is no reason to take the stone out
reset(); world.bags[0][1] = { id = 19013, count = 1 }
open(); advance(1); fire("TRADE_TARGET_ITEM_CHANGED", 1)
check(stoneInTrade() ~= nil, "stone stays when their side is still empty")

-- 3. Partner already offered something before the stone went in: leave the trade alone
reset()
world.bags[0][1] = { id = 19013, count = 1 }
open(); world.target[2] = 2589
advance(1)
check(stoneInTrade() == nil, "no stone when the partner offered an item first")

-- 4. You start the trade yourself: no stone
reset()
world.bags[0][1] = { id = 19013, count = 1 }
InitiateTrade("target"); open(); advance(1)
check(stoneInTrade() == nil, "no stone in a trade you opened yourself")
close(); world.now = world.now + 10
open(); advance(1)
check(stoneInTrade() ~= nil, "a later trade the partner opens still gets a stone")

-- 4b. Your own trade that opens 2.9 s after you asked stays yours: decided at TRADE_SHOW, not when the 0.2 s wait ends
reset(); world.bags[0][1] = { id = 19013, count = 1 }
InitiateTrade("target"); advance(2.9); open(); advance(1)
check(stoneInTrade() == nil and world.clicks == 0, "own trade opening just inside the 3 s window gets no stone, even though the wait ends outside it")

-- 5. No healthstone in bags, in combat, or holding something: nothing happens
reset(); open(); advance(1)
check(world.clicks == 0, "no stone in bags: no trade clicks")
reset(); world.bags[0][1] = { id = 19013, count = 1 }; world.combat = true; open(); advance(1)
check(stoneInTrade() == nil, "in combat: no stone")
reset(); world.bags[0][1] = { id = 19013, count = 1 }; world.bags[1][1] = { id = 2589, count = 1 }
world.cursor = { bag = 1, slot = 1 }; world.bags[1][1].locked = true; open(); advance(1)
check(stoneInTrade() == nil and world.cursor.bag == 1, "item on cursor: left alone, no stone")

-- 6. Slots unreadable at first (Forever fills them late): retries, then places
reset(); world.bags[0][1] = { id = 19013, count = 1 }; world.unreadable = true
open(); advance(0.7)
check(stoneInTrade() == nil, "waits while slots are unreadable")
world.unreadable = false; advance(0.3)
check(stoneInTrade() ~= nil, "places once slots become readable")

-- 7. You already put something in yourself: no stone
reset(); world.bags[0][1] = { id = 19013, count = 1 }; world.bags[0][2] = { id = 2589, count = 1 }
open(); world.player[1] = { bag = 0, slot = 2 }; world.bags[0][2].locked = true; advance(1)
check(world.player[1] and world.player[1].slot == 2 and world.player[2] == nil and not world.bags[0][1].locked, "your own item stays, no stone added")

-- 8. Switched off with /ast off
reset(); world.bags[0][1] = { id = 19013, count = 1 }
SlashCmdList.AUTOSTONETRADE("off"); open(); advance(1)
check(stoneInTrade() == nil, "/ast off: no stone")
SlashCmdList.AUTOSTONETRADE("on")

-- 9. Trade closes before the wait ends: nothing placed afterwards
reset(); world.bags[0][1] = { id = 19013, count = 1 }
open(); close(); advance(1)
check(world.clicks == 0, "closed trade: no late placement")

-- 10. mode keep: the stone stays in the trade when they add an item
reset(); world.bags[0][1] = { id = 19013, count = 1 }
SlashCmdList.AUTOSTONETRADE("mode keep"); open(); advance(1)
world.target[1] = 2589; fire("TRADE_TARGET_ITEM_CHANGED", 1)
check(stoneInTrade() ~= nil and not world.cancelled, "mode keep: stone stays in the trade")

-- 11. Options > AddOns page: registered once, its two boxes read and write the saved settings
local boxes = panels.registered and panels.registered.boxes
check(panels.name == "AutoStoneTrade" and boxes and #boxes == 2, "options page registered under AddOns with two boxes")
reset(); AutoStoneTradeDB.enabled, AutoStoneTradeDB.mode = true, "remove"
check(boxes[1]:GetValue() == true and boxes[2]:GetValue() == true, "boxes show the saved settings")
boxes[2]:SetValue(false)
check(AutoStoneTradeDB.mode == "keep", "unticking take-out stores mode keep")
boxes[2]:SetValue(true)
check(AutoStoneTradeDB.mode == "remove", "ticking take-out stores mode remove")
boxes[1]:SetValue(false)
check(AutoStoneTradeDB.enabled == false, "unticking the first box switches the addon off")

-- 12. Settings: persisted in the saved table, bad input rejected, missing keys defaulted
reset()
SlashCmdList.AUTOSTONETRADE("mode keep")
check(AutoStoneTradeDB.mode == "keep", "mode is stored in AutoStoneTradeDB")
SlashCmdList.AUTOSTONETRADE("mode bogus")
check(AutoStoneTradeDB.mode == "keep", "unknown mode is rejected")
SlashCmdList.AUTOSTONETRADE("off")
check(AutoStoneTradeDB.enabled == false, "/ast off stored")
AutoStoneTradeDB = { enabled = false }; fire("ADDON_LOADED", "AutoStoneTrade")
check(AutoStoneTradeDB.mode == "remove" and AutoStoneTradeDB.enabled == false, "older saved table gets mode default, keeps enabled")
AutoStoneTradeDB = { mode = "junk" }; fire("ADDON_LOADED", "AutoStoneTrade")
check(AutoStoneTradeDB.mode == "remove" and AutoStoneTradeDB.enabled == true, "invalid saved mode and missing enabled are repaired")

io.write(string.format("%d passed, %d failed\n", passed, failed))
os.exit(failed == 0 and 0 or 1)
