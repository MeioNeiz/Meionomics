-- How many of an item you have. This character's bags and bank come from the client, live;
-- the saved copy (Holdings.lua: Syndicator or MeioBags) adds mail, auctions, alts, guild and
-- warband bank.
local _, M = ...
local I = {}
M.Inventory = I

local function Sum(c)
  return (c.bags or 0) + (c.bank or 0) + (c.mail or 0) + (c.equipped or 0) + (c.void or 0)
    + (c.auctions or 0)
end

-- other characters, not hidden in Syndicator's options: { { key, name, class } }
function I.Others()
  local out = {}
  for _, c in ipairs(M.Holdings.Characters()) do
    if not (c.me or c.hidden) then
      out[#out + 1] = { key = c.key, name = c.full, class = c.class }
    end
  end
  table.sort(out, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.key < b.key
  end)
  return out
end

-- { me = { bags, bank, mail, auctions, total }, alts = { { name, class, total, key }... },
--   altTotal, warband, guild, total } or nil when there are none anywhere
function I.Get(itemID)
  local out = { alts = {}, altTotal = 0, warband = 0, guild = 0 }
  local bags = C_Item.GetItemCount(itemID, false) or 0
  local withBank = C_Item.GetItemCount(itemID, true) or bags
  local info = M.Holdings.Counts(itemID)
  if info then
    for _, c in ipairs(info.chars) do
      if c.me then
        out.me = c
      else
        local n = Sum(c)
        if n > 0 then
          table.insert(out.alts, { name = c.name, class = c.class, total = n, key = c.key })
          out.altTotal = out.altTotal + n
        end
      end
    end
    out.warband, out.guild = info.warband or 0, info.guild or 0
    table.sort(out.alts, function(a, b)
      if a.total ~= b.total then return a.total > b.total end
      return (a.name or "") < (b.name or "")
    end)
  end
  -- the client's bag count may include equipped items; before the bank is opened it may not
  -- know the bank, so the saved bank is the floor
  local me = out.me or {}
  out.me = { bags = bags, bank = math.max(withBank - bags, me.bank or 0), mail = me.mail,
    auctions = me.auctions, void = me.void }
  out.me.total = Sum(out.me)
  out.total = out.me.total + out.altTotal + out.warband + out.guild
  if out.total == 0 then return nil end
  return out
end
