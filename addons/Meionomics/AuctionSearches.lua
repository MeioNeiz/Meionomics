-- Saved searches for the Browse tab: an arrow on the search box lists recent and starred
-- searches; picking one runs it. TSM's saved shopping searches are imported once (its
-- SV, read only), half-typed ones dropped. TSM-style text works: "name/class/subclass/
-- usable/exact/<level>/<level>/x<qty>/<max price>"; a Recipe class search opens Patterns.
-- x<qty> and a price carry into Buy several (AuctionBuyN.lua).
-- Off by default: M.db.searches.on (/meio searches on).
local _, M = ...
local B = M.AuctionBrowse
local Se = {}
M.AuctionSearches = Se

local KEEP = 60 -- recent searches kept, starred ones on top of that
local TSM_KEY = "g@ @userData@savedShoppingSearches"

local function Db()
  M.db.searches = M.db.searches or { list = {} }
  return M.db.searches
end

function Se.On() return M.db and M.db.searches and M.db.searches.on == true or false end
M.toggles.searches = Se.On

------------------------------------------------------------------------------ Parsing
local QUALITY = { poor = 0, common = 1, uncommon = 2, rare = 3, epic = 4 }
local QUALITY_FILTER = {
  [0] = "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality" }

local function ClassByName(name)
  name = name:lower()
  for c = 0, 20 do
    local n = C_Item.GetItemClassInfo(c)
    if n and n:lower() == name then return c end
  end
end

local function SubclassByName(class, name)
  name = name:lower()
  for s = 0, 30 do
    local n = C_Item.GetItemSubClassInfo(class, s)
    if n and n:lower() == name then return s end
  end
end

-- "silk/Recipe/Tailoring/usable/x20/5s" -> { name, class, subclass, usable, exact, minLevel,
-- maxLevel, quality, qty, max, skillup }; words not understood are kept in q.unknown
function Se.Parse(text)
  local parts = { strsplit("/", text or "") }
  local q = { name = strtrim(parts[1] or ""), unknown = {} }
  local Snipe = M.AuctionSnipe
  for i = 2, #parts do
    local p = strtrim(parts[i])
    local low = p:lower()
    local n = tonumber(p)
    if p == "" then
    elseif low == "usable" then q.usable = true
    elseif low == "exact" then q.exact = true
    elseif low == "skillup" then q.skillup = true
    elseif low:match("^x%d+$") then q.qty = tonumber(low:sub(2))
    elseif QUALITY[low] then q.quality = QUALITY[low]
    elseif n and not q.minLevel then q.minLevel = n
    elseif n then q.maxLevel = n
    elseif not q.class and ClassByName(p) then q.class = ClassByName(p)
    elseif q.class and not q.subclass and SubclassByName(q.class, p) then
      q.subclass = SubclassByName(q.class, p)
    elseif low:match("%d[gsc]") and Snipe and Snipe.ParseMoney(low) then
      q.max = Snipe.ParseMoney(low)
    else
      q.unknown[#q.unknown + 1] = p
    end
  end
  return q
end

local RECIPE = (Enum.ItemClass and Enum.ItemClass.Recipe) or 9

-- the browse query's extras for B.Search
local function Extra(q)
  local e = { filters = {} }
  if q.class then e.classFilters = { { classID = q.class, subClassID = q.subclass } } end
  local F = Enum.AuctionHouseFilter
  if F then
    if q.usable and F.UsableOnly then e.filters[#e.filters + 1] = F.UsableOnly end
    local qf = q.quality and F[QUALITY_FILTER[q.quality]]
    if qf then e.filters[#e.filters + 1] = qf end
  end
  e.minLevel, e.maxLevel, e.exact = q.minLevel, q.maxLevel, q.exact
  return e
end

------------------------------------------------------------------------------ The list
local function Index(text)
  local low = text:lower()
  for i, s in ipairs(Db().list) do if s.t:lower() == low then return i, s end end
end

local function Trim()
  local list, recent = Db().list, 0
  for i = 1, #list do
    if not list[i].fav then
      recent = recent + 1
      if recent > KEEP then list[i] = false end
    end
  end
  for i = #list, 1, -1 do if not list[i] then table.remove(list, i) end end
end

function Se.Remember(text)
  text = strtrim(text or "")
  if text == "" then return end
  local list = Db().list
  local i, s = Index(text)
  if i then table.remove(list, i) end
  s = s or { t = text }
  s.at = time()
  table.insert(list, 1, s)
  Trim()
end

function Se.Forget(text)
  local i = Index(text)
  if i then table.remove(Db().list, i) end
end

function Se.Star(text)
  local _, s = Index(text)
  if s then s.fav = not s.fav or nil end
end

-- starred first (A-Z), then recent, newest first
function Se.List()
  local fav, recent = {}, {}
  for _, s in ipairs(Db().list) do
    if s.fav then fav[#fav + 1] = s else recent[#recent + 1] = s end
  end
  table.sort(fav, function(a, b) return a.t:lower() < b.t:lower() end)
  return fav, recent
end

------------------------------------------------------------------------------ TSM import
-- TSM keeps every search typed, so "fine t", "fine thre", "yello" sit beside the finished
-- word. One that stops mid-word of a longer one is dropped; "silk" beside "silk cloth" stays.
local function HalfTyped(a, all)
  local low = a:lower()
  for _, b in ipairs(all) do
    local lb = b:lower()
    if #lb > #low and lb:sub(1, #low) == low and lb:sub(#low + 1, #low + 1):match("%a") then
      return true
    end
  end
end

function Se.FromTSM(filters)
  local out, seen = {}, {}
  for _, f in ipairs(filters or {}) do
    local t = strtrim(f)
    if t ~= "" and not seen[t:lower()] and not HalfTyped(t, filters) then
      seen[t:lower()] = true
      out[#out + 1] = t
    end
  end
  return out
end

-- -> added, read; nil when TSM's SV isn't loaded
function Se.Import(force)
  local db = Db()
  if db.imported and not force then return end
  local sv = TradeSkillMasterDB and TradeSkillMasterDB[TSM_KEY]
  if not sv then return end
  local found = Se.FromTSM(sv.filters)
  local added = 0
  -- TSM lists the newest first: added oldest first, so the newest ends up on top
  for i = #found, 1, -1 do
    if not Index(found[i]) then
      table.insert(db.list, 1, { t = found[i], tsm = true })
      added = added + 1
    end
  end
  db.imported = time()
  Trim()
  return added, #(sv.filters or {})
end

------------------------------------------------------------------------------ Running
local lastQuery -- the parsed search last run, for Buy several's qty and max price

function Se.Last() return lastQuery end

-- before B.Search's own work: the text parsed, Patterns for recipes, extras merged
local Search = B.Search
function B.Search(text, extra)
  if extra or not Se.On() or not text or not text:find("/", 1, true) then
    if not extra then lastQuery = nil end
    if Se.On() and text and text ~= "" and not extra then
      lastQuery = Se.Parse(text)
      Se.Remember(text)
    end
    return Search(text, extra)
  end
  local q = Se.Parse(text)
  lastQuery = q
  Se.Remember(text)
  -- Patterns already judges each recipe for his professions (known hidden, skill colours),
  -- which is what usable/skillup asked TSM for
  if q.class == RECIPE then
    B.SetView("patterns")
    return Search(q.name)
  end
  if B.state.view == "patterns" and q.class ~= RECIPE then B.SetView("items") end
  return Search(q.name, Extra(q))
end

function Se.Run(text)
  local f = B.panel
  if f and f.search then f.search:SetText(text) end
  if B.View().keysOnly or (B.state.view ~= "items" and B.state.view ~= "patterns") then
    B.SetView("items")
  end
  B.Search(text)
end

local function Menu(owner)
  local fav, recent = Se.List()
  if not (MenuUtil and MenuUtil.CreateContextMenu) then
    local s = fav[1] or recent[1]
    if s then Se.Run(s.t) end
    return
  end
  MenuUtil.CreateContextMenu(owner, function(_, root)
    local function Add(s)
      local label = (s.fav and "|cffffd100*|r " or "") .. s.t
      local b = root:CreateButton(label, function(_, input)
        local button = input and input.buttonName
        if IsShiftKeyDown() then Se.Star(s.t) return MenuResponse and MenuResponse.Refresh end
        if button == "RightButton" or IsControlKeyDown() then
          Se.Forget(s.t)
          return MenuResponse and MenuResponse.Refresh
        end
        Se.Run(s.t)
      end)
      if b and b.SetTooltip then
        b:SetTooltip(function(tt)
          GameTooltip_SetTitle(tt, s.t)
          GameTooltip_AddNormalLine(tt, "Click: search. Shift-click: star or unstar. "
            .. "Ctrl-click: forget it.")
          if s.tsm then GameTooltip_AddDisabledLine(tt, "From TSM's saved searches") end
        end)
      end
    end
    -- TSM's import alone is ~40 lines: taller than the screen without a scroll
    if root.SetScrollMode then root:SetScrollMode(400) end
    if #fav == 0 and #recent == 0 then
      root:CreateTitle("No saved searches yet")
      return
    end
    if #fav > 0 then root:CreateTitle("Starred") end
    for _, s in ipairs(fav) do Add(s) end
    if #recent > 0 then root:CreateTitle("Recent") end
    for _, s in ipairs(recent) do Add(s) end
  end)
end

-- on: the box gives up room for the arrow, so nothing else on the bar moves; off: as built
local function Layout(f)
  local on = Se.On()
  f.searchArrow:SetShown(on)
  f.search:SetWidth(f.searchWidth - (on and 24 or 0))
  f.go:ClearAllPoints()
  if on then
    f.go:SetPoint("LEFT", f.searchArrow, "RIGHT", 4, 0)
  else
    f.go:SetPoint("LEFT", f.search, "RIGHT", 6, 0)
  end
end

table.insert(B.onBuild, function(f)
  local arrow = CreateFrame("Button", nil, f)
  arrow:SetSize(22, 22)
  f.searchWidth = f.search:GetWidth()
  arrow:SetPoint("LEFT", f.search, "RIGHT", 2, 0)
  arrow:SetNormalAtlas("auctionhouse-ui-dropdown-arrow-up")
  arrow:SetPushedAtlas("auctionhouse-ui-dropdown-arrow-down")
  arrow:SetHighlightAtlas("auctionhouse-ui-dropdown-arrow-up", "ADD")
  arrow:SetScript("OnClick", function(self) Menu(self) end)
  B.Help(arrow, { "Saved searches", "Your recent and starred searches: pick one to run it",
    "Shift-click one to star it, Ctrl-click to forget it. TSM's saved searches were added "
      .. "once. TSM-style text works: silk/x40/12s, or pattern/Recipe/Tailoring/usable." })
  f.searchArrow = arrow
  Layout(f)
end)

-- turning it on or off with the AH built
local function Apply()
  if B.panel and B.panel.searchArrow then Layout(B.panel) end
end

------------------------------------------------------------------------------ /meio searches
local function Help()
  M.Print("saved searches on the AH tab " .. M.OnOff(Se.On()))
  local out = DEFAULT_CHAT_FRAME
  out:AddMessage("  " .. M.Cmd("/meio searches on||off") .. " - the search box's list of "
    .. "saved searches, and Buy several")
  out:AddMessage("  " .. M.Cmd("/meio searches list") .. " - print them, starred first")
  out:AddMessage("  " .. M.Cmd("/meio searches import") .. " - add TSM's saved searches again")
  out:AddMessage("  " .. M.Cmd("/meio searches clear") .. " - forget every unstarred one")
end

M.commands.searches = function(rest)
  local cmd = strtrim(rest or ""):lower()
  if cmd == "on" or cmd == "off" then
    Db().on = cmd == "on" or nil
    if Se.On() then Se.Import() end
    Apply()
    if not Se.On() and B.state.view == "buyn" then B.SetView("items") end
    if B.panel then B.Refresh() end
    return M.Print("saved searches and Buy several " .. M.OnOff(Se.On()))
  elseif cmd == "list" then
    local fav, recent = Se.List()
    M.Print(("%d starred, %d recent"):format(#fav, #recent))
    local names = {}
    for _, s in ipairs(fav) do names[#names + 1] = "*" .. s.t end
    for _, s in ipairs(recent) do names[#names + 1] = s.t end
    if #names > 0 then DEFAULT_CHAT_FRAME:AddMessage("  " .. table.concat(names, " | ")) end
    return
  elseif cmd == "import" then
    local added, read = Se.Import(true)
    if not added then return M.Print("TSM isn't loaded: nothing to import") end
    return M.Print(("%d of TSM's %d saved searches added (the rest were half-typed or "
      .. "already here)"):format(added, read))
  elseif cmd == "clear" then
    local list = Db().list
    for i = #list, 1, -1 do if not list[i].fav then table.remove(list, i) end end
    return M.Print("unstarred searches forgotten")
  end
  Help()
end

M.On("PLAYER_LOGIN", function() if Se.On() then Se.Import() end end)
