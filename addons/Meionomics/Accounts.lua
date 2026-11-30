-- Own ledger ("the book"): AH and vendor sales and buys, expiries, cancels, money in and out,
-- caught by AccountsCapture.lua and TSM's accounting synced in once per login, so the history
-- outlives TSM. Design: .coord/economy-ledger-design.md.
-- Keyed by realm, not realm-faction: TSM's accounting is per realm, so its rows carry no
-- faction and a per-faction book would import them twice.
-- MeionomicsDB.book[realm] = { v, since, tsmSync, lastSync, <kind> = { "csv row", ... } }
--   sale, buy        "t,id,q,p,src,char,other,o[,name]"  p each; src Auction|Vendor|Trade
--   expire, cancel   "t,id,q,char,o[,name]"
--   income, expense  "t,type,amount,other,char,o"
-- o: M caught by us, T imported from TSM. id 0 + name while the item is unknown.
-- Public (M.Accounts):
--   Ac.Add(kind, row)      row { t, id, q, p, src, char, other, name, type, amount }
--   Ac.Rows(kind)          parsed rows, oldest first (shared: don't change them)
--   Ac.Version(), Ac.OnAdd(fn), Ac.Since()
--   Ac.UseOwn()            readers take the book: /meio ledger own, or no TSM accounting
--   Ac.Csv(key)            the book as TSM's CSV ("csvSales", ...), for P.LedgerCsv readers
--   Ac.Sync()              TSM's accounting in (PLAYER_LOGIN)
local _, M = ...
local Ac = {}
M.Accounts = Ac

local KINDS = { "sale", "buy", "expire", "cancel", "income", "expense" }
local CSV = { csvSales = "sale", csvBuys = "buy", csvExpired = "expire",
  csvCancelled = "cancel", csvIncome = "income", csvExpense = "expense" }
local HEAD = {
  sale = "itemString,stackSize,quantity,price,otherPlayer,player,time,source",
  expire = "itemString,stackSize,quantity,player,time",
  income = "type,amount,otherPlayer,player,time",
}
HEAD.buy, HEAD.cancel, HEAD.expense = HEAD.sale, HEAD.expire, HEAD.income
local PRICED = { sale = true, buy = true }
local MONEY = { income = true, expense = true }
local KEEP_DAYS, KEEP_ROWS = 365, 20000
-- TSM dates an AH row by the mail's age at loot, so its rows land up to 30 days back
local SYNC_BACK = 31 * 86400
local MATCH_T = 600

local book, version, parsed, csvCache, onAdd, waiting = nil, 0, {}, {}, {}, {}

local function Clean(s) return (tostring(s or ""):gsub("[,\n]", " ")) end

local function Encode(kind, r)
  if PRICED[kind] then
    local s = ("%d,%d,%d,%d,%s,%s,%s,%s"):format(r.t, r.id or 0, r.q or 1, r.p or 0,
      r.src or "Auction", Clean(r.char), Clean(r.other), r.o or "M")
    return (r.id or 0) == 0 and r.name and (s .. "," .. r.name) or s
  elseif MONEY[kind] then
    return ("%d,%s,%d,%s,%s,%s"):format(r.t, Clean(r.type), r.amount or 0, Clean(r.other),
      Clean(r.char), r.o or "M")
  end
  local s = ("%d,%d,%d,%s,%s"):format(r.t, r.id or 0, r.q or 1, Clean(r.char), r.o or "M")
  return (r.id or 0) == 0 and r.name and (s .. "," .. r.name) or s
end

local function Decode(kind, s)
  if PRICED[kind] then
    local t, id, q, p, src, char, other, o, name =
      s:match("^(%d+),(%d+),(%d+),(%d+),([^,]*),([^,]*),([^,]*),(%a)(.*)$")
    if not t then return nil end
    return { t = tonumber(t), id = tonumber(id), q = tonumber(q), p = tonumber(p), src = src,
      char = char, other = other, o = o, name = name ~= "" and name:sub(2) or nil }
  elseif MONEY[kind] then
    local t, typ, amount, other, char, o = s:match("^(%d+),([^,]*),(%d+),([^,]*),([^,]*),(%a)$")
    if not t then return nil end
    return { t = tonumber(t), type = typ, amount = tonumber(amount), other = other,
      char = char, o = o }
  end
  local t, id, q, char, o, name = s:match("^(%d+),(%d+),(%d+),([^,]*),(%a)(.*)$")
  if not t then return nil end
  return { t = tonumber(t), id = tonumber(id), q = tonumber(q), char = char, o = o,
    name = name ~= "" and name:sub(2) or nil }
end

local function Changed()
  version = version + 1
  parsed, csvCache = {}, {}
end

function Ac.Version() return version end
function Ac.OnAdd(fn) onAdd[#onAdd + 1] = fn end
function Ac.Book() return book end
function Ac.Since() return book and book.since end

function Ac.Rows(kind)
  if parsed[kind] then return parsed[kind] end
  local out = {}
  for _, s in ipairs(book and book[kind] or {}) do
    local r = Decode(kind, s)
    if r then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  parsed[kind] = out
  return out
end

local function Append(kind, r)
  local list = book[kind]
  list[#list + 1] = Encode(kind, r)
  if not book.since or r.t < book.since then book.since = r.t end
end

function Ac.Add(kind, r)
  r.t = math.floor(r.t or M.Now())
  r.char = r.char or UnitName("player")
  r.o = r.o or "M"
  if not book then
    waiting[#waiting + 1] = { kind, r }
    return
  end
  Append(kind, r)
  Changed()
  for _, fn in ipairs(onAdd) do
    local ok, err = pcall(fn, kind, r)
    if not ok then geterrorhandler()(err) end
  end
end

-- takes back a row Ac.Add stored (the same table); true when found
function Ac.Remove(kind, r)
  local list, s = book and book[kind], Encode(kind, r)
  for i = #(list or {}), 1, -1 do
    if list[i] == s then
      table.remove(list, i)
      Changed()
      return true
    end
  end
  return false
end

------------------------------------------------------------------------------ Readers
function Ac.HasTSM()
  return M.Prices and M.Prices.TSMCsv and M.Prices.TSMCsv("csvSales") ~= nil or false
end

function Ac.UseOwn()
  if not book then return false end
  return (M.db.ledger and M.db.ledger.own) == true or not Ac.HasTSM()
end

function Ac.Csv(key)
  local kind = CSV[key]
  if not (kind and book) then return nil end
  if csvCache[kind] then return csvCache[kind] end
  local lines = { HEAD[kind] }
  for _, r in ipairs(Ac.Rows(kind)) do
    if PRICED[kind] then
      lines[#lines + 1] = ("i:%d,%d,%d,%d,%s,%s,%d,%s"):format(r.id, r.q, r.q, r.p, r.other,
        r.char, r.t, r.src)
    elseif MONEY[kind] then
      lines[#lines + 1] = ("%s,%d,%s,%s,%d"):format(r.type, r.amount, r.other, r.char, r.t)
    else
      lines[#lines + 1] = ("i:%d,%d,%d,%s,%d"):format(r.id, r.q, r.q, r.char, r.t)
    end
  end
  csvCache[kind] = table.concat(lines, "\n")
  return csvCache[kind]
end

------------------------------------------------------------------------------ TSM sync
local function ParseTSM(kind, csv)
  local out = {}
  for line in csv:gmatch("[^\n]+") do
    local r
    if PRICED[kind] then
      local id, q, p, other, char, t, src =
        line:match("^i:(%d+)[^,]*,%d+,(%d+),(%d+),([^,]*),([^,]*),(%d+),(%a+)$")
      if id then
        r = { id = tonumber(id), q = tonumber(q), p = tonumber(p), other = other, char = char,
          t = tonumber(t), src = src }
      end
    elseif MONEY[kind] then
      local typ, amount, other, char, t = line:match("^([^,]+),(%d+),([^,]*),([^,]*),(%d+)$")
      if typ then
        r = { type = typ, amount = tonumber(amount), other = other, char = char,
          t = tonumber(t) }
      end
    else
      local id, q, char, t = line:match("^i:(%d+)[^,]*,%d+,(%d+),([^,]*),(%d+)$")
      if id then r = { id = tonumber(id), q = tonumber(q), char = char, t = tonumber(t) } end
    end
    if r then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return a.t < b.t end)
  return out
end

local function MatchKey(kind, r)
  if MONEY[kind] then return r.type end
  return r.id .. (PRICED[kind] and (":" .. r.src) or "")
end

-- TSM rows newer than the last sync (less SYNC_BACK) consume the book's rows they repeat:
-- same item and source, price within 1c, within MATCH_T, quantity used up greedily (TSM
-- merges rows looted together). What's left of a TSM row goes in as T. The first sync
-- takes everything.
local function SyncKind(kind, csv, from, rep)
  local pool = {}
  for _, r in ipairs(Ac.Rows(kind)) do
    if r.t >= from then
      local k = MatchKey(kind, r)
      pool[k] = pool[k] or {}
      table.insert(pool[k], { r = r, left = MONEY[kind] and 1 or r.q })
    end
  end
  local tsmRows, matched, added = 0, 0, 0
  for _, x in ipairs(ParseTSM(kind, csv)) do
    if x.t >= from then
      tsmRows = tsmRows + 1
      local want = MONEY[kind] and 1 or x.q
      local cands = {}
      for _, c in ipairs(pool[MatchKey(kind, x)] or {}) do
        local same = MONEY[kind] and c.r.amount == x.amount
          or not MONEY[kind] and (not PRICED[kind] or math.abs(c.r.p - x.p) <= 1)
        if c.left > 0 and same and math.abs(c.r.t - x.t) <= MATCH_T then
          cands[#cands + 1] = c
        end
      end
      table.sort(cands, function(a, b) return math.abs(a.r.t - x.t) < math.abs(b.r.t - x.t) end)
      for _, c in ipairs(cands) do
        if want == 0 then break end
        local use = math.min(want, c.left)
        c.left, want = c.left - use, want - use
      end
      if want < (MONEY[kind] and 1 or x.q) then matched = matched + 1 end
      if want > 0 then
        if not MONEY[kind] then x.q = want end
        x.o = "T"
        Append(kind, x)
        added = added + 1
      end
    end
  end
  local onlyOurs = 0
  for _, list in pairs(pool) do
    for _, c in ipairs(list) do
      if c.r.o == "M" and c.left > 0 then onlyOurs = onlyOurs + 1 end
    end
  end
  rep[kind] = { tsm = tsmRows, matched = matched, added = added, onlyOurs = onlyOurs }
end

function Ac.Sync()
  if not (book and M.Prices and M.Prices.TSMCsv) then return nil end
  local any = false
  local from = book.tsmSync and (book.tsmSync - SYNC_BACK) or 0
  local rep = { t = M.Now(), from = from }
  for key, kind in pairs(CSV) do
    local csv = M.Prices.TSMCsv(key)
    if csv then
      any = true
      SyncKind(kind, csv, from, rep)
    end
  end
  if not any then return nil end
  book.tsmSync, book.lastSync = rep.t, rep
  Changed()
  return rep
end

------------------------------------------------------------------------------ Upkeep
local function Prune()
  local cut = M.Now() - KEEP_DAYS * 86400
  for _, kind in ipairs(KINDS) do
    local list, keep = book[kind], {}
    for _, s in ipairs(list) do
      local t = tonumber(s:match("^(%d+)"))
      if t and t >= cut then keep[#keep + 1] = s end
    end
    if #keep > KEEP_ROWS then
      table.sort(keep, function(a, b)
        return tonumber(a:match("^(%d+)")) < tonumber(b:match("^(%d+)"))
      end)
      local newest = {}
      for i = #keep - KEEP_ROWS + 1, #keep do newest[#newest + 1] = keep[i] end
      keep = newest
    end
    book[kind] = keep
  end
end

-- rows caught while an item wasn't cached carry its name; give them the id once it is
local function Resolve()
  for _, kind in ipairs({ "sale", "buy", "expire", "cancel" }) do
    for i, s in ipairs(book[kind]) do
      local r = s:find(",0,", 1, true) and Decode(kind, s)
      if r and r.id == 0 and r.name then
        local id = C_Item.GetItemInfoInstant(r.name)
        if id then
          r.id, r.name = id, nil
          book[kind][i] = Encode(kind, r)
        end
      end
    end
  end
end

local syncError

local function Bind(realm)
  M.db.book = M.db.book or {}
  book = M.db.book[realm] or { v = 1 }
  M.db.book[realm] = book
  for _, kind in ipairs(KINDS) do book[kind] = book[kind] or {} end
  pcall(Prune)
  pcall(Resolve)
  for _, w in ipairs(waiting) do Append(w[1], w[2]) end
  waiting = {}
  Changed()
  -- silent at login: /meio ledger says it failed and why
  local ok, err = pcall(Ac.Sync)
  syncError = not ok and tostring(err) or nil
end

M.On("PLAYER_LOGIN", function() M.OnRealm(Bind) end)

------------------------------------------------------------------------------ /meio ledger
local LABEL = { sale = "sales", buy = "buys", expire = "expired", cancel = "cancelled",
  income = "money in", expense = "money out" }

local function Totals(kind, from)
  local n, q, money = 0, 0, 0
  for _, r in ipairs(Ac.Rows(kind)) do
    if r.t >= from then
      n = n + 1
      q = q + (r.q or 0)
      money = money + (MONEY[kind] and r.amount or (r.p or 0) * (r.q or 0))
    end
  end
  return n, q, money
end

M.commands.ledger = function(rest)
  rest = (rest or ""):lower()
  if not book then return M.Print("your ledger opens once the realm is known; try again") end
  local own = rest:match("^own%s*(%a*)$")
  if own then
    M.db.ledger = M.db.ledger or {}
    if own == "on" or own == "off" then M.db.ledger.own = own == "on" end
    Changed()
    return M.Print("prices and history read your own ledger first "
      .. M.OnOff(M.db.ledger.own == true)
      .. (Ac.HasTSM() and "" or " (no TSM accounting: they read it anyway)"))
  end
  local days = tonumber(rest:match("^(%d+)")) or 30
  local from = M.Now() - days * 86400
  M.Print(("your ledger, last %d days (reading %s)"):format(days,
    Ac.UseOwn() and "yours" or "TSM's"))
  local out = DEFAULT_CHAT_FRAME
  for _, kind in ipairs(KINDS) do
    local n, q, money = Totals(kind, from)
    if n > 0 then
      local parts = { n .. (n == 1 and " row" or " rows") }
      if not MONEY[kind] then parts[#parts + 1] = q .. (q == 1 and " item" or " items") end
      if PRICED[kind] or MONEY[kind] then parts[#parts + 1] = M.Money(money) end
      out:AddMessage(("  %s: %s"):format(LABEL[kind], table.concat(parts, ", ")))
    end
  end
  if syncError then
    out:AddMessage("  |cffff8080TSM sync at login failed:|r " .. syncError)
  end
  local s = book.lastSync
  if s then
    out:AddMessage("  TSM sync at login (TSM rows | matched ours | added from TSM | only ours):")
    for _, kind in ipairs(KINDS) do
      local k = s[kind]
      if k and (k.tsm > 0 or k.onlyOurs > 0) then
        out:AddMessage(("    %s: %d | %d | %d | %d"):format(LABEL[kind], k.tsm, k.matched,
          k.added, k.onlyOurs))
      end
    end
  else
    out:AddMessage("  no TSM accounting synced")
  end
  out:AddMessage("  " .. M.Cmd("/meio ledger [days]") .. " - totals; "
    .. M.Cmd("/meio ledger own on||off") .. " - read yours even with TSM")
end
