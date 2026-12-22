-- Sell from bags (AuctionSell.lua), his way: the items he always posts go first (TSM's saved
-- posting searches, imported once, and whatever he posted before through Meionomics), and a
-- price far under usual or under vendor (AuctionUI.LowPrice, the Sell tab's warning) takes a
-- second press. Off by default: /meio postcheck on.
local _, M = ...
local B, S, UI = M.AuctionBrowse, M.AuctionSell, M.AuctionUI
local Cc = B.C
local PC = {}
M.AuctionPostCheck = PC

local TSM_KEY = "g@ @userData@savedAuctioningSearches"

function PC.On() return M.db and M.db.postCheck == true or false end
M.toggles.postCheck = PC.On

local function Items()
  M.db.postItems = M.db.postItems or {}
  return M.db.postItems
end

-- TSM's filters are item strings run together: "i:4496i:730i:1015", "i:14121::1:12731"
function PC.IdsFrom(filter)
  local ids = {}
  for id in (filter or ""):gmatch("i:(%d+)") do ids[#ids + 1] = tonumber(id) end
  return ids
end

-- -> added; nil when TSM's SV isn't loaded
function PC.Import(force)
  if M.db.postItemsImported and not force then return end
  local sv = TradeSkillMasterDB and TradeSkillMasterDB[TSM_KEY]
  if not sv then return end
  local items, added = Items(), 0
  for _, f in ipairs(sv.filters or {}) do
    for _, id in ipairs(PC.IdsFrom(f)) do
      if not items[id] then items[id], added = "tsm", added + 1 end
    end
  end
  M.db.postItemsImported = time()
  return added
end

-- itemID -> true: posted through Meionomics on this realm
local postedBefore
local function Posted()
  if postedBefore then return postedBefore end
  postedBefore = {}
  local realm = M.Auction and M.Auction.Realm and M.Auction.Realm()
  for _, p in ipairs(realm and realm.posts or {}) do
    if p.id then postedBefore[p.id] = true end
  end
  return postedBefore
end

function PC.Usual(id) return id and (Items()[id] or Posted()[id]) and true or false end

S.Mark = function(r)
  r.usual = PC.On() and PC.Usual(r.itemID) or nil
end

S.Guard = function(r)
  if not (PC.On() and UI.LowPrice and r.unit) then return nil end
  -- r.key is Blizzard's item key table, not the variant key LowPrice takes: the item's own price
  return UI.LowPrice(r.itemID, r.unit, nil, r.q)
end

------------------------------------------------------------------------------ The view
local view = B.VIEWS.sell

local status = view.status
view.status = function(...)
  local r = S.NextRow()
  if PC.On() and r and r.lowAsked then
    return Cc("bad", r.name .. ": " .. r.lowAsked) .. Cc("dim", " · press again to post")
  end
  return status(...)
end

local text = view.action.text
view.action.text = function(sel)
  local t = text(sel)
  local r = (sel and sel.quoted and sel.unit and not sel.posted) and sel or S.NextRow()
  if PC.On() and r and r.lowAsked and t:match("^Post ") then return "Post anyway" end
  return t
end

local hover = view.Hover
view.Hover = function(r, tt)
  hover(r, tt)
  if not PC.On() then return end
  local why = r.quoted and S.Guard(r)
  if why then tt:AddLine(why, 1, 0.5, 0.5, true) end
  if r.usual then tt:AddLine("One you always post: listed first", 0.6, 0.6, 0.6) end
end

------------------------------------------------------------------------------ /meio postcheck
M.commands.postcheck = function(rest)
  local cmd = strtrim(rest or ""):lower()
  if cmd == "on" or cmd == "off" then
    M.db.postCheck = cmd == "on" or nil
    if PC.On() then PC.Import() end
    if B.panel and B.state.view == "sell" then B.Refresh() end
    return M.Print("Sell from bags: your usual items first, second press under usual price "
      .. M.OnOff(PC.On()))
  elseif cmd == "import" then
    local added = PC.Import(true)
    if not added then return M.Print("TSM isn't loaded: nothing to import") end
    return M.Print(("%d items added from TSM's saved posting searches"):format(added))
  elseif cmd == "list" then
    local names = {}
    for id in pairs(Items()) do
      names[#names + 1] = C_Item.GetItemNameByID(id) or ("item " .. id)
    end
    table.sort(names)
    local more = 0
    for id in pairs(Posted()) do if not Items()[id] then more = more + 1 end end
    M.Print(("%d usual items saved, %d more posted before"):format(#names, more))
    if #names > 0 then DEFAULT_CHAT_FRAME:AddMessage("  " .. table.concat(names, " | ")) end
    return
  end
  M.Print("Sell from bags checks " .. M.OnOff(PC.On()))
  local out = DEFAULT_CHAT_FRAME
  out:AddMessage("  " .. M.Cmd("/meio postcheck on||off") .. " - your usual items first, and a "
    .. "second press for a price far under usual")
  out:AddMessage("  " .. M.Cmd("/meio postcheck list") .. " - the items counted as usual")
  out:AddMessage("  " .. M.Cmd("/meio postcheck import") .. " - add TSM's saved posting "
    .. "searches again")
end

M.On("PLAYER_LOGIN", function() if PC.On() then PC.Import() end end)
M.On("AUCTION_HOUSE_SHOW", function() postedBefore = nil end)
