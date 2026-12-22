-- Buy several: one item's auctions, cheapest first, picked until "Buy N" is covered, none
-- dearer than "at most X each". One press buys the next pick with no popup (the button names
-- count, item and price): a commodity's picked units in one purchase (B.BuyCommodity: a quote
-- over the button's price cancels), else one auction. Entered from the items view
-- ("Buy several" with a row selected); x<qty> and a price typed in the search
-- (silk cloth/x40/12s) fill the boxes. Off with /meio searches off (AuctionSearches.lua).
-- An item row of quantity N is N auctions of one each at that price (Blizzard posts items as
-- a multisell), so a press buys one of it.
local _, M = ...
local B, P, C, Se = M.AuctionBrowse, M.Prices, M.Craft, M.AuctionSearches
local Cc = B.C
local BN = {}
M.AuctionBuyN = BN

BINDING_NAME_MEIONOMICS_BUY_NEXT = "Buy next pick (AH Buy several view)"

local AUTO_MAX = 1.2 -- no max typed: this x its usual price
local SETTLE = 0.5 -- after a purchase the button names the next pick: a double click is too fast

local item       -- { key, itemID, name }
local want, max  -- units to buy (nil: all at or under max), copper each
local maxAuto    -- max came from the usual price, not typed
local plan = { picked = 0, cost = 0, under = 0, dear = 0 }
local buying     -- the row being bought
local boughtAt = 0
local back       -- the items search to return to

local function Name() return item and item.name or "item" end

local function Usual(id)
  return P.Get(id, "market") or P.Get(id, "regionMarket")
end

------------------------------------------------------------------------------ Picking
local function Plan(rows)
  plan.picked, plan.cost, plan.under, plan.dear, plan.units = 0, 0, 0, 0, 0
  local ok = {}
  for _, r in ipairs(rows) do
    r.pick, r.glow, r.take, r.dear, r.faded = nil, nil, nil, nil, nil
    r.total = r.unit * r.qty
    r.planRank = 2
    if r.mine or not B.CanBuy(r) then
      r.faded = true
    elseif max and r.unit > max then
      r.dear, r.faded, r.planRank = true, true, 3
      plan.dear = plan.dear + r.qty
    else
      ok[#ok + 1] = r
      plan.under = plan.under + r.qty
    end
  end
  if not max then return end
  table.sort(ok, function(a, b) return a.unit < b.unit end)
  local left = want or math.huge
  for _, r in ipairs(ok) do
    if left <= 0 then break end
    local n = math.min(r.qty, left)
    r.pick, r.glow, r.planRank = true, true, 1
    r.take = n < r.qty and n or nil
    left = left - n
    plan.picked, plan.units, plan.cost = plan.picked + 1, plan.units + n, plan.cost + r.unit * n
  end
end

-- An explicit selection must be in the current plan. Never silently substitute
-- a different auction if the selected one has become unavailable or too dear.
function BN.NextPick()
  if buying or not item or not max or B.state.view ~= "buyn" or not Se.On() then return end
  local sel = B.state.selected
  for _, r in ipairs(B.state.shown) do
    if (not sel or sel == r) and r.pick and r.itemID == item.itemID and B.CanBuy(r)
        and r.unit > 0 and r.unit <= max then
      return r
    end
  end
end

local Exact = B.Exact

-- what one press buys -> qty, cost: every picked unit of a commodity, else one auction
local function Amount(r)
  if not r.commodity then return 1, r.unit end
  local qty, cost = 0, 0
  for _, x in ipairs(B.state.rows) do
    if x.pick then
      local n = x.take or x.qty
      qty, cost = qty + n, cost + x.unit * n
    end
  end
  return qty, cost
end

local function Label(r)
  local qty, cost = Amount(r)
  return ("Buy %d %s  %s"):format(qty, r.name, Exact(cost))
end

------------------------------------------------------------------------------ Buying
local function Bought(id, n)
  boughtAt = GetTime()
  if want then want = math.max(0, want - n) end
  C.AddBought(id, n)
  if M.CraftUI then M.CraftUI.RefreshSoon() end
end

local function AHOpen()
  local ah = AuctionHouseFrame
  return ah and ah:IsShown() and B.panel and ah
end

function BN.Buy(r)
  if not r or r ~= BN.NextPick() or B.Bidding() then return end
  if GetTime() - boughtAt < SETTLE then return end
  local qty, cost = Amount(r)
  if qty <= 0 or cost <= 0 or cost > max * qty then return end
  if GetMoney() < cost then return M.Print("not enough gold for " .. Label(r)) end
  buying = r
  if r.commodity then
    local sent = B.BuyCommodity(r.itemID, qty, cost, function(ok)
      buying = nil
      if not ok then return end
      Bought(r.itemID, qty)
      B.TakeUnits(r.itemID, qty)
    end, function() return max and cost <= max * qty end)
    if not sent then buying = nil end
    return
  end
  B.Bid(r, function(bought)
    buying, boughtAt = nil, GetTime()
    if not bought then return end
    Bought(r.itemID, 1)
    -- the rest of the row are other auctions, whose IDs a new search tells
    if r.qty > 1 and B.state.view == "buyn" and AHOpen() then BN.Search() end
  end)
end

------------------------------------------------------------------------------ Opening
local function FillBoxes()
  local g = B.panel and B.panel.filters.buyn
  if not g then return end
  g.qty:SetText(want and tostring(want) or "")
  g.max:SetText(max and Exact(max):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub(" ", "")
    or "")
end

function BN.Search()
  if not item then return end
  B.SetView("buyn")
  B.SearchKeys({ item.key }, "Buy " .. item.name)
end

-- r: an items-view row (or { itemID = id }); qty, each: from the search text, else defaults
function BN.Open(r, qty, each)
  if buying or not (r and AHOpen() and Se.On()) then return false end
  local id = r.itemID
  if B.state.view ~= "buyn" then back = B.state.text end
  item = { key = r.key or C_AuctionHouse.MakeItemKey(id), itemID = id,
    name = r.name or C_Item.GetItemNameByID(id) or ("item " .. id) }
  local q = Se.Last()
  want = qty or (q and q.qty) or (r.qty and r.qty > 0 and r.qty) or nil
  max = each or (q and q.max)
  maxAuto = not max
  if not max then
    local usual = Usual(id)
    max = usual and math.floor(usual * AUTO_MAX + 0.5)
      or (r.unit and math.floor(r.unit * AUTO_MAX + 0.5))
  end
  AuctionHouseFrame:SetDisplayMode(B.MODE)
  BN.Search()
  FillBoxes()
  return true
end

function BN.Back()
  B.SetView("items")
  if back then
    if B.panel.search then B.panel.search:SetText(back) end
    B.Search(back)
  end
end

-- the binding: a buy per press in the view
function BN.Next()
  if not AHOpen() then
    if UIErrorsFrame then
      UIErrorsFrame:AddMessage("Open the auction house first", 1, 0.1, 0.1)
    end
    return
  end
  if not (B.panel:IsShown() and B.state.view == "buyn") then return end
  if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return end
  BN.Buy(BN.NextPick())
end

------------------------------------------------------------------------------ The view
local function PlanText(r)
  if r.pick then return Cc("good", "buy") end
  if r.dear then return Cc("bad", "over max") end
  if r.mine then return Cc("accent", "yours") end
  return Cc("dim", "-")
end

local function Status()
  if not max then return Cc("warn", "Type the most you'll pay each") end
  local parts = {}
  if plan.picked > 0 then
    parts[1] = ("%d to buy, %s"):format(plan.units, Exact(plan.cost))
  elseif want == 0 then
    parts[1] = Cc("good", "All bought")
  else
    parts[1] = "Nothing up at or under " .. M.Money(max)
  end
  if want and plan.units < want and want > 0 then
    parts[#parts + 1] = Cc("bad", ("%d short"):format(want - plan.units))
  end
  if plan.dear > 0 then
    parts[#parts + 1] = Cc("dim", ("%d more up over %s"):format(plan.dear, M.Money(max)))
  end
  return table.concat(parts, Cc("dim", " · "))
end

local function Box(g, w, anchor, x, numeric)
  local e = CreateFrame("EditBox", nil, g, "InputBoxTemplate")
  e:SetSize(w, 20)
  e:SetAutoFocus(false)
  if numeric then e:SetNumeric(true) end
  e:SetPoint("LEFT", anchor, "RIGHT", x, 0)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEscapePressed", function(self)
    FillBoxes()
    self:ClearFocus()
  end)
  return e
end

local function Caption(g, text, anchor, x)
  local fs = g:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetText(text)
  if anchor then fs:SetPoint("LEFT", anchor, "RIGHT", x, 0) else fs:SetPoint("LEFT") end
  return fs
end

B.VIEWS.buyn = {
  sort = "unit",
  keysOnly = true,
  columns = {
    { key = "name", title = "Item", width = 0, tip = B.ROW_TIP },
    { key = "unit", title = "Price each", width = 104, right = true, tip = "Buyout for one",
      text = function(r) return M.Money(r.unit) end },
    { key = "pct", title = "% Mkt", width = 62, right = true, tip = B.PCT_TIP, more = B.PCT_MORE,
      text = function(r) return B.Pct(r.pct) end },
    { key = "qty", title = "Qty", width = 40, right = true, tip = "How many up at that price",
      more = "5/20: 5 of the 20 listed at that price. Stackable goods are bought together, "
        .. "other items one press each.",
      text = function(r) return r.take and (r.take .. "/" .. r.qty) or r.qty end },
    { key = "total", title = "Total", width = 104, right = true, tip = "What the whole row costs",
      text = function(r) return M.Money(r.total) end },
    { key = "seller", title = "Seller", width = 100, tip = B.SELLER_TIP,
      text = function(r) return r.mine and Cc("accent", r.seller) or r.seller end },
    { key = "planRank", title = "Plan", width = 76,
      tip = "Which auctions the Buy button takes, cheapest first",
      more = "buy: picked to cover how many you want. over max: dearer than the most you'll "
        .. "pay each.",
      text = PlanText },
  },
  Prepare = Plan,
  Focus = function(shown)
    local selected = B.state.selected
    for _, r in ipairs(shown) do
      if r == (buying or selected) then return r end
    end
    B.state.selected = nil
    for _, r in ipairs(shown) do if r.pick then return r end end
  end,
  Filter = function(f)
    local g = CreateFrame("Frame", nil, f)
    g:SetSize(220, 24)
    -- Keep the spending limit clear of the exact price on the Buy button.
    g:SetPoint("LEFT", f.go, "RIGHT", 14, 0)
    local function Patterns(show)
      f.patterns:SetShown(show)
      f.patterns.label:SetShown(show)
    end
    g:SetScript("OnShow", function() Patterns(false) end)
    g:SetScript("OnHide", function() Patterns(true) end)
    local l1 = Caption(g, "Buy")
    g.qty = Box(g, 40, l1, 8, true)
    local l2 = Caption(g, "at most", g.qty, 4)
    g.max = Box(g, 64, l2, 8)
    Caption(g, "each", g.max, 4)
    g.qty:SetScript("OnEditFocusLost", function(self)
      local n = tonumber(self:GetText())
      want = n and n > 0 and n or nil
      B.Refresh()
    end)
    g.max:SetScript("OnEditFocusLost", function(self)
      local v = M.AuctionSnipe and M.AuctionSnipe.ParseMoney(self:GetText())
      if v and v > 0 then max, maxAuto = v, false end
      FillBoxes()
      B.Refresh()
    end)
    B.Help(g.qty, { "Buy how many", "Auctions are picked cheapest first until this many are "
      .. "covered", "Empty: everything up at or under your max." })
    B.Help(g.max, function()
      return { "At most each", "Nothing dearer than this is picked",
        "Type 12s, 1g20s or 1.5g and press Enter."
          .. (maxAuto and (" Filled in at " .. math.floor(AUTO_MAX * 100 + 0.5)
            .. "% of its usual price.") or "") }
    end)
    -- no Back button: the action button grows with its label; Search goes back
    return g
  end,
  status = Status,
  reading = function() return "Reading " .. Name() .. "'s auctions" end,
  empty = "Buy several: select an item in a search, then Buy several. Search goes back.",
  none = function() return ("No %s up right now."):format(Name()) end,
  noneStatus = function() return "None up" end,
  action = {
    text = function(sel)
      if buying then return "Buying..." end
      local r = BN.NextPick()
      if r then
        local label = Label(r)
        -- Measure the rendered text, excluding colour escapes and UTF-8 byte overhead.
        local f = B.panel
        f.action:SetText(label)
        local edge = f.filters.buyn.max:GetRight()
        local right = f.action:GetRight()
        if right and edge and f.action:GetTextWidth() + 72 > right - edge then
          local qty, cost = Amount(r)
          return ("Buy %d for %s"):format(qty, Exact(cost))
        end
        return label
      end
      return sel and (sel.dear and "Over max" or "Not picked") or "Nothing to buy"
    end,
    enabled = function(sel)
      return BN.NextPick() ~= nil
    end,
    run = function()
      -- a number still being typed counts first: the button then names the new pick
      local g = B.panel.filters.buyn
      if g.qty:HasFocus() or g.max:HasFocus() then
        g.qty:ClearFocus()
        g.max:ClearFocus()
        return
      end
      BN.Buy(BN.NextPick())
    end,
    help = function(sel)
      local key = GetBindingKey and GetBindingKey("MEIONOMICS_BUY_NEXT")
      local more = "Buys at once, no confirmation: the button names what and the price. "
        .. "Only rows marked buy can be purchased. A higher quote cancels the purchase. "
        .. (key and ("Your key " .. key .. " does the same.")
          or "Bind a key to it: Key Bindings > AddOns > Meionomics.")
      if buying then return { "Buying...", "Waiting for the auction house to answer" } end
      local r = BN.NextPick()
      if r then return { Label(r), r.commodity and "Buy all picked units" or "Buy this pick", more } end
      if sel then return { "Outside your picks", "Select a row marked buy or clear the selection", more } end
      return { "Nothing to buy", "Nothing left at or under your max",
        "Raise the max, or come back later." }
    end,
  },
}

------------------------------------------------------------------------------ Way in
local function CanEnter()
  local r = B.state.selected
  return Se.On() and B.state.view == "items" and r and B.CanBuy(r) and r or nil
end

table.insert(B.onBuild, function(f)
  local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  -- along the bottom: the top row is full (Below vendor ends at Buyout)
  local _, home = f.range:GetPoint()
  b.home = home ~= f and home or nil
  b:SetSize(100, 20)
  if b.home then
    b:SetPoint("RIGHT", b.home, "LEFT", -4, 0)
  else
    b:SetPoint("RIGHT", f.action, "LEFT", -6, 0)
  end
  b:SetText("Buy several")
  b:SetScript("OnClick", function() BN.Open(CanEnter()) end)
  B.Help(b, function()
    local r = B.state.selected
    return { "Buy several", r and ("Buy many " .. r.name .. " across sellers, cheapest first")
      or "Select an item first", "Opens its auctions with how many you want and the most "
      .. "you'll pay each; then one press per buy. silk cloth/x40/12s in the search fills "
      .. "both." }
  end)
  b:Hide()
  f.buyN = b
end)

local placed
hooksecurefunc(B, "Draw", function()
  local f = B.panel
  local b = f and f.buyN
  if not b then return end
  local show = Se.On() and B.state.view == "items"
  b:SetShown(show)
  b:SetEnabled(CanEnter() ~= nil)
  if placed == show or not b.home then return end
  -- the counter makes room, then the status line is cut short of it
  placed = show
  f.range:ClearAllPoints()
  f.range:SetPoint("RIGHT", show and b or b.home, "LEFT", -8, 0)
  B.Draw()
end)
