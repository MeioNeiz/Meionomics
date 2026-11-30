-- Where to go for a route step: the nearest trainer who teaches a recipe, or vendor who sells
-- an item, and an arrow to them (MeioMap's, else TomTom's, else the game's own waypoint).
-- Spots come from QuestieDB's public API (LibQuestieDB) at runtime; without it only a trainer
-- we have visited has a name and no spot, so no arrow.
local _, M = ...
local W = {}
M.Where = W

local CONTRACT = 4

local function QDB()
  local lib = rawget(_G, "LibQuestieDB")
  if type(lib) ~= "table" or type(lib.RequireContract) ~= "function" then return nil end
  local ok, fits = pcall(lib.RequireContract, CONTRACT)
  return ok and fits and lib or nil
end

local function Get(kind, id, key)
  local lib = QDB()
  local e = lib and lib[kind]
  if not (type(id) == "number" and type(e) == "table" and e.Get) then return nil end
  local ok, v = pcall(e.Get, id, key)
  if ok then return v end
end

-- ZoneDB keeps its tables as "return { ... }" source
local function Decode(v)
  if type(v) == "table" then return v end
  local chunk = type(v) == "string" and loadstring(v)
  local ok, t = pcall(chunk or error)
  return ok and type(t) == "table" and t or nil
end

local areaToMap
local function UiMapOf(areaID)
  if not areaToMap then
    local lib = QDB()
    local get = lib and type(lib.Support) == "table" and lib.Support.Get
    local ok, zone = false, nil
    if get then ok, zone = pcall(get, "ZoneDB") end
    local private = ok and type(zone) == "table" and zone.private
    if type(private) ~= "table" then return nil end
    areaToMap = {}
    for k, v in pairs(Decode(private.areaIdToUiMapId) or {}) do areaToMap[k] = v end
    for k, v in pairs(Decode(private.areaIdToUiMapIdOverride) or {}) do areaToMap[k] = v end
  end
  local m = areaToMap[areaID]
  return m and m > 0 and m or nil
end

local FACTION = { Alliance = "A", Horde = "H" }
local function Friendly(id)
  local mine = FACTION[UnitFactionGroup("player") or ""]
  local f = Get("Npc", id, "friendlyToFaction")
  return not f or not mine or f == "AH" or f == mine
end

-- yards between two map spots via world positions; nil across continents or without the API
local function World(m, x, y)
  if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, m, CreateVector2D(x, y))
  if ok and cont and pos then return cont, pos:GetXY() end
end

local function Here()
  local m = C_Map.GetBestMapForUnit("player")
  local pos = m and C_Map.GetPlayerMapPosition(m, "player")
  if not (pos and pos.GetXY) then return m end
  local x, y = pos:GetXY()
  return m, x, y, World(m, x, y)
end

-- the nearest spawn of NPC ids: { npc, name, sub, map, x (0-1), y, yards }; another
-- continent's (or an unknown distance) only when nothing is nearer
local function Nearest(ids)
  local hm, hx, hy, hc, wx, wy = Here()
  local best, bestD
  for _, id in ipairs(ids) do
    for area, list in pairs(type(Get("Npc", id, "spawns")) == "table"
        and Get("Npc", id, "spawns") or {}) do
      local m = UiMapOf(area)
      for _, s in ipairs(m and type(list) == "table" and list or {}) do
        if s[1] and s[2] and s[1] >= 0 and s[2] >= 0 then
          local x, y = s[1] / 100, s[2] / 100
          local d, yards = math.huge, nil
          local c, px, py = World(m, x, y)
          if c and c == hc then
            yards = math.sqrt((px - wx) ^ 2 + (py - wy) ^ 2)
            d = yards
          elseif m == hm and hx then
            d = 1e6 + (x - hx) ^ 2 + (y - hy) ^ 2
          elseif c == nil or hc == nil then
            d = 2e6
          else
            d = 3e6
          end
          if not best or d < bestD then
            best = { npc = id, area = area, map = m, x = x, y = y, yards = yards }
            bestD = d
          end
        end
      end
    end
  end
  if best then
    best.name = Get("Npc", best.npc, "name")
    best.sub = Get("Npc", best.npc, "subName")
  end
  return best
end

-- trainer subtitles: the profession's words, and the highest skill a rank teaches to
local PROF_WORDS = {
  [171] = { "Alchemist", "Alchemy" },
  [164] = { "Blacksmith" },
  [333] = { "Enchanter", "Enchanting" },
  [202] = { "Engineer" },
  [165] = { "Leatherworker", "Leathercrafter", "Leatherworking" },
  [197] = { "Tailor", "Clothier" },
  [185] = { "Cook" },
  [129] = { "First Aid", "Medic", "Physician", "Surgeon" },
  [186] = { "Miner", "Mining" },
}
-- specialisation masters teach only their own recipes
local SPECIAL = { "Dragonscale", "Elemental", "Tribal", "Shadoweave", "Mooncloth", "Spellfire",
  "Gnome", "Goblin", "Armorsmith", "Weaponsmith", "Hammersmith", "Axesmith", "Swordsmith" }
local RANKS = { Apprentice = 75, Junior = 75, Journeyman = 150, Expert = 225, Artisan = 300 }

local function Teaches(sub, words, learn)
  for _, w in ipairs(SPECIAL) do if sub:find(w, 1, true) then return false end end
  local hit
  for _, w in ipairs(words) do if sub:find(w, 1, true) then hit = true break end end
  if not hit then return false end
  for rank, cap in pairs(RANKS) do
    if sub:find(rank, 1, true) then return (learn or 0) <= cap end
  end
  return true
end

local trainers = {}   -- skillLine -> { npc ids }
local function Trainers(line, learn)
  local words = PROF_WORDS[line]
  local lib = QDB()
  if not (words and lib and lib.Npc and lib.Npc.GetAllIds) then return {} end
  local all = trainers[line]
  if not all then
    all = {}
    for _, id in ipairs(lib.Npc.GetAllIds()) do
      local f = Get("Npc", id, "npcFlags")
      local sub = f and bit.band(f, 16) ~= 0 and Get("Npc", id, "subName")
      if type(sub) == "string" and Teaches(sub, words, 0) then all[#all + 1] = id end
    end
    trainers[line] = all
  end
  local out = {}
  for _, id in ipairs(all) do
    if Friendly(id) and Teaches(Get("Npc", id, "subName"), words, learn) then
      out[#out + 1] = id
    end
  end
  return out
end

-- where to learn rec: the trainer we saw teach it (rec.train.npc), else the nearest one of
-- its profession whose rank teaches its requirement. learn: skill it needs
function W.Trainer(rec, learn)
  local seen = rec.train and rec.train.npc
  local lib = QDB()
  if seen and lib and lib.Npc and lib.Npc.IdsByName then
    local ids = {}
    for _, id in ipairs(lib.Npc.IdsByName(seen) or {}) do
      if Friendly(id) then ids[#ids + 1] = id end
    end
    local s = Nearest(ids)
    if s then return s end
  end
  local p = M.Recipes.Professions()[rec.prof]
  local line = p and p.skillLine or rec.line
  return Nearest(Trainers(line, learn or (rec.train and rec.train.req)))
end

-- the nearest friendly vendor of an item (a pattern, or a mat like thread or vials)
function W.Vendor(item)
  local ids = {}
  for _, id in ipairs(Get("Item", item, "vendors") or {}) do
    if Friendly(id) then ids[#ids + 1] = id end
  end
  return Nearest(ids)
end

function W.Known() return QDB() ~= nil end

-- "Georgio Bolero (Artisan Tailor), Stormwind City 64, 61 · 240 yd"
function W.Text(s)
  local map = C_Map.GetMapInfo and C_Map.GetMapInfo(s.map)
  local zone = map and map.name
  if not zone and C_Map.GetAreaInfo then zone = C_Map.GetAreaInfo(s.area) end
  local t = (s.name or "?") .. (s.sub and (" (" .. s.sub .. ")") or "")
  t = t .. ", " .. (zone or "?") .. (" %d, %d"):format(s.x * 100, s.y * 100)
  if s.yards then t = t .. (" · %d yd"):format(s.yards) end
  return t
end

-- arrow to s; false when no waypoint could be set there
function W.Go(s)
  local title = s.name or "?"
  local api = rawget(_G, "MeioMapAPI")
  if type(api) == "table" and api.SetWaypoint then
    return api.SetWaypoint(s.map, s.x, s.y, title) and true or false
  end
  local tt = rawget(_G, "TomTom")
  if type(tt) == "table" and tt.AddWaypoint then
    return pcall(tt.AddWaypoint, tt, s.map, s.x, s.y, { title = title, from = "Meionomics" })
  end
  if not (C_Map.SetUserWaypoint and UiMapPoint) then return false end
  if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(s.map) then
    return false
  end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x, s.y))
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
    C_SuperTrack.SetSuperTrackedUserWaypoint(true)
  end
  return true
end
