-- Blizzard's Sell tab. When an item goes in and the AH's search for it answers, the price is set
-- from AuctionRules' quote and a line under it says why in a player's words (TSM Auctioning's
-- minimum / normal / maximum price); hovering the line shows the rule's sums. A price the player
-- typed is never replaced and Post is never blocked. The next bag of an item he posted at his own
-- price gets that price again, until he posts at the quote or closes the AH. Posting an item
-- makes it watched (daily history). A price far under the usual, or under what a vendor pays,
-- gets a red line on both Sell frames.
-- Forever lists everything as non-commodity items, so only ItemSellFrame is hooked; TSM's own AH
-- window doesn't show the Sell tab, so nothing here runs while it's in use.
--   /meio autoprice on|off
local _, M = ...
local A, Q = M.Auction, M.AuctionRules
local UI = {}
M.AuctionUI = UI

local SILVER = 100
local WORD = { post = "Post", hold = "Post", vendor = "Vendor it", cannot = "Can't sell",
  search = "Searching", none = "No price" }
local TONE = { post = "good", hold = "warn", vendor = "warn", cannot = "bad" }
-- AuctionRules' rule names as TSM Auctioning calls them, which he knows
local RULE = { floor = "minimum price", normal = "normal price", ceiling = "maximum price" }

local function C(key, text) return "|cff" .. M.Tooltip.style[key] .. text .. "|r" end

-- an AH without copper takes whole silver: undercuts round down, floors round up
function UI.Silver(price, floor)
  if C_AuctionHouse.SupportsCopperValues and C_AuctionHouse.SupportsCopperValues() then
    return math.max(price, 1)
  end
  local p = math.floor(price / SILVER) * SILVER
  if floor and p < floor then p = math.ceil(floor / SILVER) * SILVER end
  return math.max(p, SILVER)
end

-- the search results for the item now in the Sell tab, as Auction.Aggregate's shape
function UI.LiveFromResults(key) return A.ItemSearch(key) end

-- why, in a few words: AuctionRules' reason is its working, kept for the hover
function UI.Explain(q)
  local Money = M.Money
  local sd = q.sellDay
  if q.action == "cannot" then return (q.reason:gsub("^[^:]+: ", "")) end
  if q.action == "vendor" then
    return ("a vendor pays %s, more than selling it here would bring in"):format(Money(q.price))
  end
  if q.action == "hold" and q.floor then
    return ("the cheapest (%s) is under your minimum price, so at your minimum")
      :format(Money(q.lowest))
  end
  if q.action == "hold" then return "no minimum price known for it: Blizzard's price kept" end
  if q.rule == "in a day" and sd then
    local under = sd.m < 0.005 and "1c" or ("%d%%"):format(sd.m * 100 + 0.5)
    local why = ("sells within a day ~%s, %s under the going price %s"):format(
      M.SellDay.Odds(sd.P), under, Money(sd.ref))
    if sd.dip then why = why .. " (the cheapest is a dip)" end
    if sd.jump then why = why .. " (the cheapest jumped)" end
    return why
  end
  if q.rule == "undercut" then
    return ("%s under the cheapest (%s)%s"):format(Money(q.lowest - q.price), Money(q.lowest),
      sd and sd.slow and "; a slow seller" or "")
  end
  if q.rule == "match" then return "the cheapest up is already yours" end
  local rule = RULE[q.rule] or q.rule
  if not q.lowest then return "none up, so your " .. rule end
  return ("the cheapest (%s) is over your maximum, so your %s"):format(Money(q.lowest), rule)
end

-- what to put in the box and the line to say: price (nil = leave it), tone, text
function UI.Decide(q)
  if q.action == "post" and q.price then
    return UI.Silver(q.price, q.floor), TONE.post, UI.Explain(q)
  end
  if q.action == "hold" and q.floor then
    return UI.Silver(q.floor, q.floor), TONE.hold, UI.Explain(q)
  end
  return nil, TONE[q.action] or "warn", UI.Explain(q)
end

------------------------------------------------------------------------------ The line
local function Line(sf)
  if not sf.meioLine then
    local fs = sf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- under Create Auction: the rows above it are packed, the space below is empty
    fs:SetPoint("TOP", sf.PostButton, "BOTTOM", 0, -10)
    fs:SetPoint("LEFT", sf, "LEFT", 16, 0)
    fs:SetPoint("RIGHT", sf, "RIGHT", -16, 0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(true)
    fs:SetMaxLines(3)
    sf.meioLine = fs
    -- the line is text: a frame over it takes the hover
    local hit = CreateFrame("Frame", nil, sf)
    hit:SetAllPoints(fs)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
      if fs:IsShown() then UI.LineTip(self, sf.meioQuote) end
    end)
    hit:SetScript("OnLeave", GameTooltip_Hide)
    sf.meioHit = hit
  end
  return sf.meioLine
end

local function Pair(left, right)
  GameTooltip:AddDoubleLine(left, right, 1, 0.82, 0, 1, 1, 1)
end

------------------------------------------------------------------------------ Low price
-- one cheap listing (bait) makes Blizzard's default match it, and the next seller posts a stack
-- at half price. Both Sell frames (trade goods open the commodity one) get a red line under
-- Post while the unit price in the box is far under the usual price or nets less than a
-- vendor pays. Never blocks Post.
local LOW = 0.6

-- why a unit price looks too low to post at -> text, or nil. key: the variant key (A.Key);
-- quote: Q.Quote's, so an item it already says to vendor isn't warned for netting under vendor
function UI.LowPrice(id, price, key, quote)
  if not (id and price and price > 0) then return nil end
  local P = M.Prices
  local vendor = P.Get(id, "vendor")
  if vendor and vendor > 0 and math.floor(price * 0.95) < vendor
    and not (quote and quote.action == "vendor") then
    return ("Under what a vendor pays (%s)"):format(M.Money(vendor))
  end
  local usual = P.Best(key or id, nil, "market", "regionSale", "historical")
  if usual and price < usual * LOW then
    return ("%d%% under its usual %s: one cheap listing can set this price"):format(
      math.floor((1 - price / usual) * 100 + 0.5), M.Money(usual))
  end
end

local function LowText(sf)
  return UI.LowPrice(sf.meioItem, sf.PriceInput and sf.PriceInput:GetAmount(), sf.meioKey,
    sf.meioQuote)
end

local function Warn(sf)
  local text = sf.meioItem and M.toggles.lowPrice() and LowText(sf)
  if not text then
    if sf.meioWarn then sf.meioWarn:Hide() end
    return
  end
  if not sf.meioWarn then
    -- under our price line on the item frame; the commodity frame has none
    local line = sf == AuctionHouseFrame.ItemSellFrame and Line(sf)
    local fs = sf:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOP", line or sf.PostButton, "BOTTOM", 0, line and -4 or -10)
    fs:SetPoint("LEFT", sf, "LEFT", 16, 0)
    fs:SetPoint("RIGHT", sf, "RIGHT", -16, 0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(true)
    sf.meioWarn = fs
  end
  sf.meioWarn:SetText(C("bad", text))
  sf.meioWarn:Show()
end

-- hover over the line: the three prices, and on Shift how each is worked out
function UI.LineTip(owner, q)
  if not q then return end
  -- below the line: above it are the price boxes it talks about
  GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
  GameTooltip:SetText("Meionomics price", 1, 1, 1)
  GameTooltip:AddLine(UI.Explain(q), 0.85, 0.85, 0.85, true)
  local shift = IsShiftKeyDown()
  local rule = Q.Rule and q.floor and Q.Rule(q.itemID)
  for _, k in ipairs({ "floor", "normal", "ceiling" }) do
    if q[k] then
      local name = RULE[k]:gsub("^%l", string.upper)
      Pair(name, M.Money(q[k]) .. ((shift and rule) and C("grey", "  " .. rule[k]) or ""))
    end
  end
  if q.lowest then Pair("Cheapest up", M.Money(q.lowest)) end
  if shift then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(q.reason, 0.8, 0.8, 0.8, true)
  else
    GameTooltip:AddLine("|cff999999Shift: more|r")
  end
  GameTooltip:AddLine("|cff999999A price you type is never replaced. /meio autoprice off "
    .. "stops this.|r", nil, nil, nil, true)
  GameTooltip:Show()
end

M.On("MODIFIER_STATE_CHANGED", function(_, key)
  if not (key == "LSHIFT" or key == "RSHIFT") then return end
  local sf = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
  local hit = sf and sf.meioHit
  if hit and GameTooltip:IsShown() and GameTooltip:GetOwner() == hit then
    UI.LineTip(hit, sf.meioQuote)
  end
end)

local function Say(sf, action, price, tone, text, kept)
  local head = C("accent", "Meionomics") .. " " .. C(tone, WORD[action] or action)
  if price then head = head .. " " .. M.Money(price) end
  if kept then head = C("accent", "Meionomics") .. C("grey", " suggests ") .. M.Money(price)
    .. C("grey", " (yours kept)") end
  Line(sf):SetText(head .. C("grey", ": " .. text))
  Line(sf):Show()
end

------------------------------------------------------------------------------ The hook
-- items whose search has answered since they went in; an empty answer has no results to show it
local answered = {}
-- item key -> the price he last posted it at from the Sell tab, when not our quote, this AH
-- visit: Blizzard resets the box for each bag dropped in after a post
local his = {}

-- the price history panel beside the AH, with its Selling column for what's in the box
local function ShowPanel(sf)
  if not (M.History and sf.meioItem) then return end
  local qty = math.max(1, sf:GetQuantity() or 1)
  M.History.ShowSell(sf.meioKey or sf.meioItem, AuctionHouseFrame, { live = sf.meioLive,
    price = sf.PriceInput:GetAmount(), deposit = (sf:GetDepositAmount() or 0) / qty,
    floor = sf.meioFloor })
end

local RecoverSoon -- Lost slot, below

-- after Blizzard's own pick (UpdatePriceSelection runs on drop-in and on every search answer)
local function OnPriceSelection(sf)
  local loc, key = sf:GetItem(), sf.listDisplayedItemKey
  if not (loc and loc:IsValid()) then
    if sf.meioLine then sf.meioLine:Hide() end
    sf.meioItem, sf.meioKey = nil, nil
    if M.History then M.History.ShowSell(nil) end
    return
  end
  local itemID = C_Item.GetItemID(loc)
  local vkey = A.Key(C_Item.GetItemLink(loc))
  -- the same slot with something else in it: not a new pick, the box still has the old price
  if sf.meioLoc == loc and sf.meioLocKey and vkey and sf.meioLocKey ~= vkey then
    return RecoverSoon()
  end
  sf.meioLoc, sf.meioLocKey = loc, vkey
  if sf.meioItem ~= itemID or sf.meioKey ~= vkey then
    sf.meioItem, sf.meioPrice, sf.meioLive, sf.meioFloor = itemID, nil, nil, nil
    sf.meioKey, sf.meioTyped, sf.meioSuggest = vkey, nil, nil
    answered[itemID] = nil
  end
  -- the panel shows from the moment an item goes in, before any search answers
  if not key or M.db.autoPrice == false then
    if sf.meioLine then sf.meioLine:Hide() end
    return ShowPanel(sf)
  end
  -- results for an item that's no longer in the box, or none yet: wait for the answer
  if key.itemID ~= itemID then return end
  if not (answered[itemID] or C_AuctionHouse.HasSearchResults(key)) then
    sf.meioQuote = nil
    Say(sf, "search", nil, "grey", "waiting for the auction house")
    ShowPanel(sf)
    return
  end
  local live = UI.LiveFromResults(key)
  -- a suffix's own search isn't the whole item's (Auction.lua records the variant)
  if (key.itemSuffix or 0) == 0 then A.Live(itemID, live, M.Now()) end
  local qty = math.max(1, sf:GetQuantity() or 1)
  local q = Q.Quote(itemID, { lowest = live.comp, mine = live.mine,
    deposit = (sf:GetDepositAmount() or 0) / qty })
  q.itemID = itemID
  sf.meioQuote = q
  local price, tone, text = UI.Decide(q)
  local action = (q.action == "hold" and not price) and "none" or q.action
  if not live.comp and not live.mine and not (A.Get(itemID) or {}).market and not price then
    action, tone, text = "none", "grey", "none up and no price history, so Blizzard's is kept"
  end
  local amount = sf.PriceInput:GetAmount()
  -- Blizzard's default, its pick from the list (0 when it picks "none available"), or ours;
  -- 0 after he typed is a box he cleared to retype
  local untouched = (amount == 0 and not sf.meioTyped) or amount == sf:GetDefaultPrice()
    or amount == sf:GetSearchResultPrice() or amount == sf.meioPrice
  local want = his[sf.meioKey or itemID] or price
  if want and untouched then
    sf.PriceInput:SetAmount(want)
    sf.meioPrice = want
    sf:UpdatePostState()
  end
  sf.meioSuggest = price
  Say(sf, action, price, tone, text, price and sf.PriceInput:GetAmount() ~= price)
  sf.meioLive, sf.meioFloor = live, q.floor
  Warn(sf)
  ShowPanel(sf)
end

-- Trade goods still open the commodity Sell frame, but Forever's CalculateCommodityDeposit
-- returns nil and Blizzard's CanPostItem then errors comparing money with it on Post
local function FixCommodityDeposit()
  local cf = AuctionHouseFrame.CommoditiesSellFrame
  if not cf or cf.meioDeposit then return end
  cf.meioDeposit = true
  local blizzard = cf.GetDepositAmount
  cf.GetDepositAmount = function(self)
    local deposit = blizzard(self)
    if deposit then return deposit end
    local ok, asItem = pcall(C_AuctionHouse.CalculateItemDeposit, self:GetItem(),
      self:GetDuration(), self:GetQuantity())
    return ok and asItem or 0
  end
end

local function Safe(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then geterrorhandler()(err) end
end

-- trade goods: the commodity Sell frame gets the panel too, but no auto price
local function OnCommodityItem(cf)
  local loc = cf:GetItem()
  if not (loc and loc:IsValid()) then
    cf.meioItem, cf.meioKey = nil, nil
    if M.History then M.History.ShowSell(nil) end
    return
  end
  cf.meioItem = C_Item.GetItemID(loc)
  cf.meioKey = A.Key(C_Item.GetItemLink(loc))
  Warn(cf)
  ShowPanel(cf)
end

-- switching between the two Sell frames hides one around when the other gets the item: close
-- the panel only if neither holds one once that has settled
local function OnSellHide(self)
  -- Blizzard's price question stays open over the other tab, and its Accept lists whatever is
  -- in the bag slot by then
  if self.pendingPost then
    self.pendingPost = nil
    if StaticPopup_Hide then StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING") end
  end
  self.meioItem, self.meioKey = nil, nil
  if self.meioWarn then self.meioWarn:Hide() end
  C_Timer.After(0, function()
    local ah = AuctionHouseFrame
    for _, f in ipairs({ ah.ItemSellFrame, ah.CommoditiesSellFrame }) do
      if f:IsVisible() and f.meioItem then return end
    end
    if M.History then M.History.ShowSell(nil) end
  end)
end

-- a typed price, quantity or duration: the Selling column's "In the box" row, at most 5/s
local function OnPostState(self)
  Safe(Warn, self)
  local shown = M.History and M.History.SellShown(self.meioKey or self.meioItem)
  if self.meioRedraw or not shown then return end
  self.meioRedraw = true
  C_Timer.After(0.2, function()
    self.meioRedraw = nil
    if self.meioItem then Safe(ShowPanel, self) end
  end)
end

local function Hook()
  local sf = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
  if not sf or sf.meioHooked then return end
  sf.meioHooked = true
  hooksecurefunc(sf, "UpdatePriceSelection", function(self) Safe(OnPriceSelection, self) end)
  hooksecurefunc(sf, "UpdatePostState", OnPostState)
  sf:HookScript("OnHide", OnSellHide)
  local mi = sf.PriceInput and sf.PriceInput.MoneyInputFrame
  for _, box in ipairs(mi and { mi.GoldBox, mi.SilverBox, mi.CopperBox } or {}) do
    box:HookScript("OnTextChanged", function(_, userInput)
      if userInput then sf.meioTyped = true end
    end)
  end
  local cf = AuctionHouseFrame.CommoditiesSellFrame
  if cf and cf.SetItem then
    hooksecurefunc(cf, "SetItem", function(self) Safe(OnCommodityItem, self) end)
    if cf.UpdatePostState then hooksecurefunc(cf, "UpdatePostState", OnPostState) end
    cf:HookScript("OnHide", OnSellHide)
  end
  FixCommodityDeposit()
end

-- a Sell tab post: his price for the next bag, or none if it was our quote. Only with a quote
-- to compare, else Blizzard's default would count as his
local function Remember(id, buyout)
  local sf = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
  if not (buyout and sf and sf:IsVisible() and sf.meioItem == id and sf.meioSuggest) then
    return
  end
  local k, suggest = sf.meioKey or id, sf.meioSuggest
  return function() his[k] = buyout ~= suggest and buyout or nil end
end

-- posted: worth daily history from now on. A post Blizzard holds for its price warning only
-- counts once he confirms it (ConfirmPostItem); StartPost caches it as pending after this hook
hooksecurefunc(C_AuctionHouse, "PostItem", function(loc, _, _, _, buyout)
  local ok, id = pcall(C_Item.GetItemID, loc)
  if not (ok and id) then return end
  A.Watch(id)
  local commit = Remember(id, buyout)
  if not commit then return end
  local sf = AuctionHouseFrame.ItemSellFrame
  C_Timer.After(0, function()
    if not sf.pendingPost then commit() end
  end)
end)
if C_AuctionHouse.ConfirmPostItem then
  hooksecurefunc(C_AuctionHouse, "ConfirmPostItem", function(loc, _, _, _, buyout)
    local ok, id = pcall(C_Item.GetItemID, loc)
    local commit = ok and id and Remember(id, buyout)
    if commit then commit() end
  end)
end
M.On("AUCTION_HOUSE_CLOSED", function() wipe(his) end)

------------------------------------------------------------------------------ Post watch
-- Create Auction is a throttled message: behind a scan or search in flight it waits or is
-- dropped, and Blizzard says nothing either way. After each press, a line under the button and
-- in chat says what happened, so a press is never silent. The watch starts before the click:
-- the post's events can fire inside the PostItem call.
local WATCH_WAIT = 3
local watch -- { sf, t, queued, dropped, told }
local lastSent

local function OnEvent(event, fn)
  if C_EventUtils and C_EventUtils.IsEventValid and not C_EventUtils.IsEventValid(event) then
    return
  end
  pcall(M.On, event, fn)
end

local function Busy()
  local realm = A.Realm()
  local ago = realm and realm.getAllTime and M.Now() - realm.getAllTime
  if ago and ago < 300 then
    return ("busy: the full scan started %ds ago"):format(ago)
  end
  return "busy with a search or scan"
end

local function Tell(w, tone, text)
  w.told = true
  if w.sf == AuctionHouseFrame.ItemSellFrame and w.sf:IsVisible() then
    Line(w.sf):SetText(C("accent", "Meionomics") .. " " .. C(tone, text))
    Line(w.sf):Show()
  end
  M.Print(C(tone, text))
end

local function Sent() lastSent = GetTime() end
hooksecurefunc(C_AuctionHouse, "PostItem", Sent)
if C_AuctionHouse.PostCommodity then hooksecurefunc(C_AuctionHouse, "PostCommodity", Sent) end

local function Check(w)
  -- kept watching: a late answer still gets its "Posted"
  if watch ~= w or w.dropped or w.sf.pendingPost then return end
  if w.queued then
    Tell(w, "warn", ("Waiting on the auction house (%s): it posts when the AH answers, no "
      .. "need to press again"):format(Busy()))
  else
    Tell(w, "warn", ("No answer from the auction house yet (%s): check Auctions before "
      .. "pressing again"):format(Busy()))
  end
end

local function AfterClick(sf)
  local w = watch
  if not (w and w.sf == sf) then return end
  if lastSent ~= w.t then
    watch = nil
    local _, why = sf:CanPostItem()
    return Tell(w, "bad", "Blizzard didn't send the post"
      .. (type(why) == "string" and ": " .. why or ""))
  end
  C_Timer.After(WATCH_WAIT, function() Check(w) end)
end

OnEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_QUEUED", function()
  if watch then watch.queued = true end
end)
OnEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
  -- a search's drop looks the same: still watched, so a post that made it says "Posted"
  local w = watch
  if not w then return end
  w.dropped = true
  Tell(w, "bad", ("The auction house may have dropped the post (%s): check Auctions, then post "
    .. "it again"):format(Busy()))
end)
OnEvent("AUCTION_HOUSE_AUCTION_CREATED", function()
  local w = watch
  watch = nil
  if w and w.told then Tell(w, "good", "Posted") end
end)
-- Blizzard's confirm box takes over; if something closed it, the press did nothing visible
OnEvent("AUCTION_HOUSE_POST_WARNING", function()
  local w = watch
  watch = nil
  if not w then return end
  C_Timer.After(0.2, function()
    if not w.sf.pendingPost or StaticPopup_FindVisible("AUCTION_HOUSE_POST_WARNING") then
      return
    end
    Tell(w, "warn", "Blizzard asked to confirm this price, but its box was closed: press "
      .. "Create Auction again")
  end)
end)
OnEvent("AUCTION_HOUSE_POST_ERROR", function()
  local w = watch
  watch = nil
  if w then Tell(w, "bad", "The auction house refused the post") end
end)
M.On("AUCTION_HOUSE_CLOSED", function() watch = nil end)

------------------------------------------------------------------------------ Lost slot
-- Blizzard's Sell box holds one bag slot. Once nothing in that slot can be posted (moved,
-- sold), it caps the quantity at 0 and Create Auction stays grey, even with more of the item
-- in the bags. Put another one in at the price in the box.
local POST_SETTLE = 5 -- a post under way empties the slot itself, then Blizzard clears the box

local function Postable(loc)
  return loc and loc:IsValid() and C_AuctionHouse.IsSellItemValid(loc, false)
    and C_AuctionHouse.GetAvailablePostCount(loc) > 0
end

local function Holds(loc, key)
  return loc:IsValid() and A.Key(C_Item.GetItemLink(loc)) == key
end

local function Another(key)
  for bag = 0, NUM_BAG_SLOTS or 4 do
    for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
      local loc = ItemLocation:CreateFromBagAndSlot(bag, slot)
      if Holds(loc, key) and not C_Item.IsLocked(loc) and Postable(loc) then return loc end
    end
  end
end

local function Recover(sf)
  local loc = sf:GetItem()
  local key = loc and loc == sf.meioLoc and sf.meioLocKey
  if not (key and sf:IsVisible()) or sf.multisellInProgress then return end
  if sf.pendingPost then
    if not loc:IsValid() or Holds(loc, key) then return end
    -- Blizzard's confirm would list what's in the slot now
    sf.pendingPost = nil
    StaticPopup_Hide("AUCTION_HOUSE_POST_WARNING")
  end
  local settle = lastSent and lastSent + POST_SETTLE - GetTime() or 0
  -- (another item in the slot can't wait: a press would post it at this one's price)
  if settle > 0 and (not loc:IsValid() or Holds(loc, key)) then
    return C_Timer.After(settle + 0.1, RecoverSoon)
  end
  if Holds(loc, key) and Postable(loc) then
    if sf.meioNone then
      sf.meioNone = nil
      if sf:GetQuantity() < 1 then sf.QuantityInput:SetQuantity(1) end
      sf:UpdatePostState()
      OnPriceSelection(sf)
    end
    return
  end
  local other = Another(key)
  if not other and loc:IsValid() and not Holds(loc, key) then
    -- Create Auction would list what took the slot, at the old item's price
    sf.meioNone = nil
    sf:SetItem(nil)
    Line(sf):SetText(C("accent", "Meionomics") .. " " .. C("warn",
      "Another item took that bag slot, so the box was emptied"))
    Line(sf):Show()
    return
  end
  sf.meioNone = not other or nil
  if not other then
    Line(sf):SetText(C("accent", "Meionomics") .. " " .. C("warn",
      "The auction house says none of these can be posted right now"))
    Line(sf):Show()
    return
  end
  local amount = sf.PriceInput:GetAmount()
  sf:SetItem(other)
  if amount > 0 then
    sf.PriceInput:SetAmount(amount)
    sf:UpdatePostState()
  end
end

-- a frame later: the bags and Blizzard's own handlers settle first
function RecoverSoon()
  local sf = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
  if not (sf and sf:IsVisible() and sf.meioLocKey) or sf.meioRecover then return end
  sf.meioRecover = true
  C_Timer.After(0, function()
    sf.meioRecover = nil
    Safe(Recover, sf)
  end)
end
M.On("BAG_UPDATE_DELAYED", RecoverSoon)

local function HookPostButtons()
  local ah = AuctionHouseFrame
  for _, sf in ipairs({ ah.ItemSellFrame, ah.CommoditiesSellFrame }) do
    if sf and sf.PostButton and not sf.meioWatch then
      sf.meioWatch = true
      sf.PostButton:HookScript("PreClick", function()
        -- the slot may have changed this very frame, before RecoverSoon ran
        if sf == ah.ItemSellFrame then Safe(Recover, sf) end
        watch = { sf = sf, t = GetTime() }
      end)
      sf.PostButton:HookScript("OnClick", function() Safe(AfterClick, sf) end)
    end
  end
  local sf = ah.ItemSellFrame
  if sf and not sf.meioLost then
    sf.meioLost = true
    hooksecurefunc(sf, "UpdatePostState", RecoverSoon)
    sf:HookScript("OnShow", RecoverSoon)
  end
end

-- runs alongside the Sell tab's own handler, in either order: mark, then redo the pick once
-- Blizzard's has run (it clears the row price he clicked; before that it reads as its pick)
M.On("ITEM_SEARCH_RESULTS_UPDATED", function(_, key)
  local sf = AuctionHouseFrame and AuctionHouseFrame.ItemSellFrame
  if not (key and sf and sf:IsVisible() and sf.meioItem == key.itemID) then return end
  answered[key.itemID] = true
  C_Timer.After(0, function()
    if sf:IsVisible() and sf.meioItem == key.itemID then Safe(OnPriceSelection, sf) end
  end)
end)

if C_AddOns.IsAddOnLoaded("Blizzard_AuctionHouseUI") then
  Hook()
  HookPostButtons()
end
M.On("ADDON_LOADED", function(_, name)
  if name ~= "Blizzard_AuctionHouseUI" then return end
  Hook()
  HookPostButtons()
end)

M.commands.autoprice = function(rest)
  if rest == "off" then M.db.autoPrice = false elseif rest == "on" then M.db.autoPrice = true end
  M.Print("Sell tab prices " .. M.OnOff(M.db.autoPrice ~= false))
end
