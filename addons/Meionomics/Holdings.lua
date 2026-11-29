-- What each character holds, from whichever saved copy is installed: Syndicator while it's
-- loaded (it also records mail, auctions and the guild bank), else MeioBags' alt cache (bags,
-- bank, gear, account bank; mail and auctions once MeioBags records them). Keys are the
-- source's own: Syndicator "First Surname-PvP", MeioBags "Name-Realm".
--   H.Kind()            -> "syndicator" | "meiobags" | nil
--   H.Characters()      -> { { key, name, full, class, realm, money, me, hidden }... }
--   H.Items(key, place) -> { { id, count, bound, link }... } or nil (never saved); place
--                          "bags" | "bank" | "equipped" | "mail" | "auctions"
--   H.Counts(itemID)    -> { chars = { { key, name, class, me, bags, bank, mail, auctions,
--                          equipped, void }... }, warband, guild } or nil
local _, M = ...
local H = {}
M.Holdings = H

local function Syn() return Syndicator and Syndicator.API end
local function Bags() return MeioBags and MeioBags.Characters and MeioBags end

function H.Kind()
  if Syn() then return "syndicator" end
  if Bags() then return "meiobags" end
end

------------------------------------------------------------------------------ Syndicator
local function SynChars()
  return type(SYNDICATOR_DATA) == "table" and SYNDICATOR_DATA.Characters
end

local function SynKey(c)
  local r = c.realmNormalized
  return c.character .. ((r and r ~= "") and "-" .. r or "")
end

-- -> IsMe(c), c a Syndicator { character, realmNormalized }. With regional names Syndicator
-- keys "First Surname-PvP" (ruleset, not realm); its GetCurrentCharacter is nil until its bag
-- cache is up, so also match the name ourselves
local function SynMe(api)
  local key = api.GetCurrentCharacter and api.GetCurrentCharacter()
  local first, surname = UnitName("player")
  local sepC = Constants.CharacterNameSeparatorConsts
  local sep = sepC and sepC.CHARACTERNAME_SURNAME_SEPARATOR or " "
  local me = (surname and surname ~= "") and (first .. sep .. surname) or first
  local regional = RegionalUniqueNamesEnabled and RegionalUniqueNamesEnabled()
  local realm = GetNormalizedRealmName()
  return function(c)
    if key and SynKey(c) == key then return true end
    local r = c.realmNormalized
    return c.character == me and (regional or r == realm or not r)
  end
end

local function SynCharacters(api)
  local keys = api.GetAllCharacters and api.GetAllCharacters()
  local all = SynChars() or {}
  if not keys then
    keys = {}
    for k in pairs(all) do keys[#keys + 1] = k end
  end
  local IsMe, out = SynMe(api), {}
  for _, k in ipairs(keys) do
    local c = api.GetByCharacterFullName and api.GetByCharacterFullName(k) or all[k]
    local d = type(c) == "table" and c.details
    if d and d.character then
      out[#out + 1] = { key = k, full = d.character, name = d.character:match("^(%S+)"),
        class = d.className, realm = d.realmNormalized, money = c.money, me = IsMe(d),
        hidden = d.show and d.show.inventory == false or false }
    end
  end
  return out
end

local function Saved(list, out, nested)
  for _, entry in pairs(list or {}) do
    if nested then
      Saved(entry.slots or entry, out)
    elseif type(entry) == "table" and entry.itemID then
      out[#out + 1] = { id = entry.itemID, count = entry.itemCount or 1,
        bound = entry.isBound or false, link = entry.itemLink }
    end
  end
  return out
end

local function SynItems(key, place)
  local c = SynChars() and SynChars()[key]
  if not c then return nil end
  local out = {}
  if place == "bags" then
    Saved(c.bags, out, true)
    Saved(c.containerInfo and c.containerInfo.bags, out)
  elseif place == "bank" then
    Saved(c.bank, out, true)
    Saved(c.bankTabs, out, true)
  elseif place == "equipped" then
    Saved(c.equipped, out)
  elseif place == "mail" or place == "auctions" then
    Saved(c[place], out)
  end
  return out
end

local function SynCounts(api, itemID)
  if not api.GetInventoryInfoByItemID then return nil end
  local ok, info = pcall(api.GetInventoryInfoByItemID, itemID, true, false)
  if not (ok and type(info) == "table") then return nil end
  local IsMe, out = SynMe(api), { chars = {}, guild = 0 }
  for _, c in ipairs(info.characters or {}) do
    out.chars[#out.chars + 1] = { key = SynKey(c), name = c.character, class = c.className,
      me = IsMe(c), bags = c.bags, bank = c.bank, mail = c.mail, auctions = c.auctions,
      equipped = c.equipped, void = c.void }
  end
  out.warband = info.warband and info.warband[1] or 0
  for _, g in ipairs(info.guilds or {}) do out.guild = out.guild + (g.bank or 0) end
  return out
end

------------------------------------------------------------------------------ MeioBags
local function BagCharacters(mb)
  local out = {}
  for _, c in ipairs(mb.Characters() or {}) do
    out[#out + 1] = { key = c.key, full = c.name, name = c.name, class = c.class,
      realm = c.realm, money = c.money, me = c.me or false, hidden = false }
  end
  return out
end

local function BagItems(mb, key, place)
  local list = mb.Items(key, place)
  if not list then return nil end
  local out = {}
  for _, it in ipairs(list) do
    out[#out + 1] = { id = it.id, count = it.count or 1, bound = it.bound or false,
      link = it.link }
  end
  return out
end

local function BagCounts(mb, itemID)
  if not mb.ItemCounts then return nil end
  local list, account = mb.ItemCounts(itemID)
  local out = { chars = {}, warband = account or 0, guild = 0 }
  for _, c in ipairs(list or {}) do
    out.chars[#out.chars + 1] = { key = c.key, name = c.name, class = c.class, me = c.me,
      bags = c.bags, bank = c.bank, mail = c.mail, auctions = c.auctions,
      equipped = c.gear }
  end
  return out
end

------------------------------------------------------------------------------ either
function H.Characters()
  local api, mb = Syn(), Bags()
  if api then return SynCharacters(api) end
  if mb then return BagCharacters(mb) end
  return {}
end

function H.Items(key, place)
  if Syn() then return SynItems(key, place) end
  local mb = Bags()
  if mb then return BagItems(mb, key, place) end
end

function H.Counts(itemID)
  local api, mb = Syn(), Bags()
  if api then return SynCounts(api, itemID) end
  if mb then return BagCounts(mb, itemID) end
end
