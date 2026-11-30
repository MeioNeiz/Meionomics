-- Fills the book (Accounts.lua) from what the client shows, the way TSM's accounting does, so
-- its rows and ours dedupe at sync:
--   mail: AH sale and purchase invoices, expired and cancelled auctions, gold from players;
--     recorded when the mail is looted (any UI: hooks on the Take/AutoLoot globals) and only
--     once the inbox shows it went (bags full = no row)
--   merchant: sells (UseContainerItem, Sell All Junk), buys, buybacks, repairs
--   sent mail: gold sent and postage, from the money it cost
-- Not caught: items dragged onto the merchant, single-item repairs, COD, trades, deposits.
-- Every hook is pcall'd and silent: a capture bug must never break looting or buying.
local _, M = ...
local Ac = M.Accounts
local Cap = {}
M.AccountsCapture = Cap

local MAIL_WAIT, MERCHANT_WAIT = 30, 5

local function Safe(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end

local function Pattern(fmt, fallback)
  fmt = type(fmt) == "string" and fmt or fallback
  return "^" .. fmt:gsub("[%%%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%%%s", "(.+)") .. "$"
end
local SUBJECT = {
  sold = Pattern(AUCTION_SOLD_MAIL_SUBJECT, "Auction successful: %s"),
  expired = Pattern(AUCTION_EXPIRED_MAIL_SUBJECT, "Auction expired: %s"),
  cancelled = Pattern(AUCTION_REMOVED_MAIL_SUBJECT, "Auction canceled: %s"),
  won = Pattern(AUCTION_WON_MAIL_SUBJECT, "Auction won: %s"),
  outbid = Pattern(AUCTION_OUTBID_MAIL_SUBJECT, "Outbid on %s"),
  cod = Pattern(COD_PAYMENT, "COD Payment: %s"),
}
local function Subject(s)
  for kind, pat in pairs(SUBJECT) do
    if type(s) == "string" and s:match(pat) then return kind end
  end
end

-- hooks a global (Hook(name, fn)) or a table's function (Hook(t, name, fn)) when it exists
local function Hook(a, b, c)
  if type(a) == "string" then
    if type(_G[a]) == "function" then hooksecurefunc(a, Safe(b)) end
  elseif a and type(a[b]) == "function" then
    hooksecurefunc(a, b, Safe(c))
  end
end

local function IdOf(link) return link and tonumber(link:match("item:(%d+)")) end

------------------------------------------------------------------------------ Mail
-- snap: the inbox as of the last MAIL_INBOX_UPDATE, read before a Take changes it.
-- A mail's fingerprint changes when anything is taken from it (money, an attachment) or it
-- goes; a pending record commits when the count of mails with its fingerprint drops.
local snap, pending = {}, {}

local function Fingerprint(h)
  return table.concat({ tostring(h.sender), tostring(h.subject), h.money, h.cod, h.items,
    tostring(h.returned) }, "|")
end

local function ReadMail(i)
  local _, _, sender, subject, money, cod, daysLeft, items, _, returned =
    GetInboxHeaderInfo(i)
  if not subject then return nil end
  local h = { sender = sender, subject = subject, money = money or 0, cod = cod or 0,
    daysLeft = daysLeft or 30, items = items or 0, returned = returned, att = {} }
  h.fp = Fingerprint(h)
  if GetInboxInvoiceInfo then
    local kind, itemName, player, bid, _, _, consignment, _, _, _, count =
      GetInboxInvoiceInfo(i)
    if kind then
      h.invoice = { kind = kind, item = itemName, player = player, bid = bid or 0,
        consignment = consignment or 0, count = count or 1 }
    end
  end
  for a = 1, ATTACHMENTS_MAX_RECEIVE or 16 do
    local name, itemID, _, count = GetInboxItem(i, a)
    if name then
      h.att[a] = { id = itemID or IdOf(GetInboxItemLink(i, a)), name = name, q = count or 1 }
    end
  end
  return h
end

local function Snapshot()
  local out = {}
  for i = 1, (GetInboxNumItems()) or 0 do out[i] = ReadMail(i) or false end
  return out
end

local function Counts(list)
  local n = {}
  for _, h in ipairs(list) do if h then n[h.fp] = (n[h.fp] or 0) + 1 end end
  return n
end

-- TSM's dating: the mail's arrival, from days left of 30
local function MailTime(h) return M.Now() + (h.daysLeft - 30) * 86400 end

local function Records(h, part)
  local out, kind, inv = {}, Subject(h.subject), h.invoice
  if h.cod > 0 or kind == "cod" or kind == "outbid" then return out end
  local t = MailTime(h)
  if part == "money" then
    if h.money <= 0 then return out end
    if inv and inv.kind ~= "buyer" then
      local q = math.max(1, inv.count)
      out[1] = { "sale", { t = t, id = C_Item.GetItemInfoInstant(inv.item or "") or 0,
        name = inv.item, q = q, p = math.floor((inv.bid - inv.consignment) / q + 0.5),
        src = "Auction", other = inv.player or "?" } }
    elseif not inv and not kind then
      out[1] = { "income", { t = t, type = "Money Transfer", amount = h.money,
        other = h.sender or "?" } }
    end
    return out
  end
  local a = h.att[part]
  if not a then return out end
  if inv and inv.kind == "buyer" then
    out[1] = { "buy", { t = t, id = a.id or 0, name = a.name, q = a.q,
      p = math.floor(inv.bid / math.max(1, inv.count) + 0.5), src = "Auction",
      other = inv.player or "?" } }
  elseif kind == "expired" or kind == "cancelled" then
    out[1] = { kind == "expired" and "expire" or "cancel",
      { t = t, id = a.id or 0, name = a.name, q = a.q } }
  end
  return out
end

-- one pending per take: AutoLoot empties the mail in one go, so its fingerprint drops once
local function Pend(i, parts)
  local h = snap[i]
  if h == nil then snap = Snapshot() h = snap[i] end
  if not h then return end
  local recs = {}
  for _, part in ipairs(parts) do
    for _, r in ipairs(Records(h, part)) do recs[#recs + 1] = r end
  end
  if #recs > 0 then pending[#pending + 1] = { fp = h.fp, recs = recs, at = GetTime() } end
end

local function OnInbox()
  local now = Snapshot()
  local before, after = Counts(snap), Counts(now)
  local keep = {}
  for _, p in ipairs(pending) do
    local gone = (before[p.fp] or 0) - (after[p.fp] or 0)
    if gone > 0 then
      before[p.fp] = before[p.fp] - 1
      for _, r in ipairs(p.recs) do Ac.Add(r[1], r[2]) end
    elseif GetTime() - p.at < MAIL_WAIT then
      keep[#keep + 1] = p
    end
  end
  pending, snap = keep, now
end

Hook("TakeInboxMoney", function(i) Pend(i, { "money" }) end)
Hook("TakeInboxItem", function(i, a) Pend(i, { a or 1 }) end)
Hook("AutoLootMailItem", function(i)
  if snap[i] == nil then snap = Snapshot() end
  local parts = { "money" }
  for a in pairs(snap[i] and snap[i].att or {}) do parts[#parts + 1] = a end
  Pend(i, parts)
end)
M.On("MAIL_SHOW", Safe(function() snap, pending = Snapshot(), {} end))
M.On("MAIL_INBOX_UPDATE", Safe(OnInbox))
M.On("MAIL_CLOSED", function() snap = {} end)

-- gold sent and postage: what the send cost, split by the gold put on it
local sent, sendMoney
Hook("SetSendMailMoney", function(m) sendMoney = tonumber(m) end)
Hook("SendMail", function(to)
  sent = { money = GetMoney(), gold = sendMoney or 0, to = to, at = GetTime() }
  sendMoney = nil
end)
M.On("MAIL_FAILED", function() sent = nil end)
M.On("MAIL_SEND_SUCCESS", Safe(function()
  local s = sent
  if not s then return end
  C_Timer.After(1, Safe(function()
    if sent ~= s then return end
    sent = nil
    local cost = s.money - GetMoney()
    local gold = math.min(s.gold, math.max(cost, 0))
    if gold > 0 then
      Ac.Add("expense", { type = "Money Transfer", amount = gold, other = s.to or "?" })
    end
    if cost - gold > 0 then
      Ac.Add("expense", { type = "Postage", amount = cost - gold, other = s.to or "?" })
    end
  end))
end))

------------------------------------------------------------------------------ Merchant
local atMerchant, sells, buys, repair = false, {}, {}, nil

local function SellPrice(id) return id and select(11, C_Item.GetItemInfo(id)) or 0 end

local function PendSell(bag, slot)
  local info = C_Container.GetContainerItemInfo(bag, slot)
  if not (info and info.itemID) or info.hasNoValue then return end
  local price = SellPrice(info.itemID)
  if not price or price <= 0 then return end
  sells[#sells + 1] = { bag = bag, slot = slot, id = info.itemID, q = info.stackCount or 1,
    p = price, at = GetTime() }
end

Hook(C_Container, "UseContainerItem", function(bag, slot)
  if atMerchant then PendSell(bag, slot) end
end)
if C_MerchantFrame and C_MerchantFrame.SellAllJunkItems then
  Hook(C_MerchantFrame, "SellAllJunkItems", function()
    for bag = 0, NUM_BAG_SLOTS or 4 do
      for slot = 1, C_Container.GetContainerNumSlots(bag) do
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info and info.quality == 0 then PendSell(bag, slot) end
      end
    end
  end)
end

local function Pending(id)
  local n = 0
  for _, b in ipairs(buys) do if b.id == id then n = n + b.q end end
  return n
end

Hook("BuyMerchantItem", function(i, qty)
  local id = GetMerchantItemID(i)
  local info = C_MerchantFrame.GetItemInfo(i)
  local price = info and info.price
  if not (id and price and price > 0) or info.hasExtendedCost then return end
  local stack = math.max(1, info.stackCount or 1)
  qty = qty or stack
  buys[#buys + 1] = { id = id, q = qty, p = math.floor(price / stack + 0.5),
    want = C_Item.GetItemCount(id) + Pending(id) + qty, at = GetTime() }
end)

-- a buyback undoes this visit's sale of it, else it's a buy
local visitSales = {}
Hook("BuybackItem", function(i)
  local id = IdOf(GetBuybackItemLink(i))
  local _, _, price, q = GetBuybackItemInfo(i)
  if not (id and price) then return end
  q = math.max(1, q or 1)
  buys[#buys + 1] = { id = id, q = q, p = math.floor(price / q + 0.5), back = true,
    want = C_Item.GetItemCount(id) + Pending(id) + q, at = GetTime() }
end)

Hook("RepairAllItems", function(guild)
  if guild then return end
  repair = { money = GetMoney(), at = GetTime() }
end)

local function OnBags()
  local keep = {}
  for _, s in ipairs(sells) do
    local info = C_Container.GetContainerItemInfo(s.bag, s.slot)
    if not info or info.itemID ~= s.id or (info.stackCount or 1) < s.q then
      local r = { id = s.id, q = s.q, p = s.p, src = "Vendor", other = "Merchant" }
      Ac.Add("sale", r)
      visitSales[#visitSales + 1] = r
    elseif GetTime() - s.at < MERCHANT_WAIT then
      keep[#keep + 1] = s
    end
  end
  sells, keep = keep, {}
  for _, b in ipairs(buys) do
    if C_Item.GetItemCount(b.id) >= b.want then
      local undone
      if b.back then
        for k = #visitSales, 1, -1 do
          local v = visitSales[k]
          if v.id == b.id and v.q == b.q and Ac.Remove("sale", v) then
            table.remove(visitSales, k)
            undone = true
            break
          end
        end
      end
      if not undone then
        Ac.Add("buy", { id = b.id, q = b.q, p = b.p, src = "Vendor", other = "Merchant" })
      end
    elseif GetTime() - b.at < MERCHANT_WAIT then
      keep[#keep + 1] = b
    end
  end
  buys = keep
end

M.On("MERCHANT_SHOW", function() atMerchant, visitSales = true, {} end)
M.On("MERCHANT_CLOSED", function() atMerchant = false end)
M.On("BAG_UPDATE_DELAYED", Safe(OnBags))
M.On("PLAYER_MONEY", Safe(function()
  local r = repair
  if not r then return end
  repair = nil
  local cost = r.money - GetMoney()
  if cost > 0 and GetTime() - r.at < MERCHANT_WAIT then
    Ac.Add("expense", { type = "Repair Bill", amount = cost, other = "Merchant" })
  end
end))
