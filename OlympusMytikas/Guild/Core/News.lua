-- The guild's news, pure: loot of epic quality or better (or a mount), legacy challenges and level 60, as
-- Guildy users saw them, shared between them (Game/Sync.lua, message NEWS). One event is one entry,
-- whoever saw it: several witnesses of one drop merge into its w.
--   guild.news = { [id] = { k = "loot" | "legacy" | "level", p = member's full name, at = server time,
--     i = item ID | achievement ID | level, q = quality (loot), m = true for a mount item (loot),
--     z = instance name (loot, as the witness's client names it), zi = its instance ID (loot, the same in
--     every language: German and English witnesses of one raid named it two ways and their drops did not fold
--     into one block, seen 2026-12-11), w = { witness names, at most 5 } } }
-- Forever's server sends no guild news (QueryGuildNews gave 0 in game, 2026-12-03), so this is all there is.
local _, ns = ...

local News = {}
ns.News = News

News.KEEP = 30 * 86400     -- seconds an entry is kept
News.MAX_ENTRIES = 400     -- entries kept, the oldest go first
News.MERGE = 600           -- seconds within which one member's same item is one drop (two witnesses' clocks)
News.FUTURE = 3600         -- seconds a received time may lie after the own clock
News.WITNESSES = 5         -- witness names kept per entry
News.WIRE_ENTRIES = 20     -- entries a message carries
News.BLOCK_GAP = 14400     -- seconds between two drops that still fold into one raid block
News.NAME_MAX = 64

local KINDS = { loot = true, legacy = true, level = true }
local WIRE_MAX = 2000      -- entries of a message that are looked at
local FIELDS = { "k", "p", "at", "i", "q", "m", "z", "zi", "w" }
local floor, abs = math.floor, math.abs

function News.Book(guild)
  if type(guild.news) ~= "table" then guild.news = {} end
  return guild.news
end

local function Text(value)
  return type(value) == "string" and value ~= "" and #value <= News.NAME_MAX and not value:find("|", 1, true)
end

local function Integer(value, low, high)
  return type(value) == "number" and value == floor(value) and value >= low and value <= high
end

function News.Id(entry)
  local key = ns.Names.Key(entry.p)
  if entry.k == "loot" then return "loot:" .. key .. ":" .. entry.i .. ":" .. floor(entry.at / News.MERGE) end
  if entry.k == "legacy" then return "legacy:" .. key .. ":" .. entry.i .. ":" .. floor(entry.at / 86400) end
  return "level:" .. key .. ":" .. entry.i
end

-- witness names: strings that pass as names, unique by key, at most WITNESSES
local function Witnesses(list, into)
  into = into or {}
  local known = {}
  for _, name in ipairs(into) do known[ns.Names.Key(name)] = true end
  if type(list) ~= "table" then return into end
  for n = 1, math.min(#list, 50) do
    local name = list[n]
    if #into >= News.WITNESSES then break end
    if Text(name) and not known[ns.Names.Key(name)] then
      known[ns.Names.Key(name)] = true
      into[#into + 1] = name
    end
  end
  return into
end

-- A clean copy of an entry, nil when it cannot be trusted
local function Clean(item, now)
  if type(item) ~= "table" or not KINDS[item.k] or not Text(item.p) then return nil end
  if type(item.at) ~= "number" or item.at ~= item.at or item.at > now + News.FUTURE or item.at < now - News.KEEP then
    return nil
  end
  local entry = { k = item.k, p = item.p, at = item.at, i = item.i, w = Witnesses(item.w) }
  if item.k == "level" then
    if not Integer(item.i, 1, 200) then return nil end
  elseif not Integer(item.i, 1, 10000000) then
    return nil
  end
  if item.k == "loot" then
    if not Integer(item.q, 0, 7) then return nil end
    entry.q, entry.m = item.q, item.m == true or nil
    if entry.q < 4 and not entry.m then return nil end
    if item.z ~= nil then
      if not Text(item.z) then return nil end
      entry.z = item.z
    end
    if Integer(item.zi, 1, 10000000) then entry.zi = item.zi end -- (older versions send none)
  end
  return entry
end

-- The stored loot entry of the same member and item within MERGE seconds, and its id
local function SameDrop(book, entry)
  local key = ns.Names.Key(entry.p)
  for id, other in pairs(book) do
    if other.k == "loot" and other.i == entry.i and abs(other.at - entry.at) <= News.MERGE
      and ns.Names.Key(other.p) == key then
      return other, id
    end
  end
end

local function Merge(book, entry)
  local id = News.Id(entry)
  local stored = book[id]
  local storedId = id
  if not stored and entry.k == "loot" then stored, storedId = SameDrop(book, entry) end
  if not stored then
    book[id] = entry
    return entry, true
  end
  local changed = false
  local count = #stored.w
  Witnesses(entry.w, stored.w)
  if #stored.w > count then changed = true end
  if entry.at < stored.at then
    -- the earlier sighting wins, under its own id
    stored.at = entry.at
    book[storedId] = nil
    book[News.Id(stored)] = stored
    changed = true
  end
  if entry.k == "loot" then
    if entry.m and not stored.m then stored.m, changed = true, true end
    if not stored.z and entry.z then stored.z, changed = entry.z, true end
    if not stored.zi and entry.zi then stored.zi, changed = entry.zi, true end
  end
  return stored, changed
end

-- Keeps KEEP seconds and MAX_ENTRIES entries, the oldest go first
function News.Prune(book, now)
  local list = {}
  for id, entry in pairs(book) do
    if type(entry) ~= "table" or type(entry.at) ~= "number" or entry.at < now - News.KEEP then
      book[id] = nil
    else
      list[#list + 1] = id
    end
  end
  if #list <= News.MAX_ENTRIES then return end
  table.sort(list, function(a, b)
    if book[a].at ~= book[b].at then return book[a].at > book[b].at end
    return a < b
  end)
  for n = News.MAX_ENTRIES + 1, #list do book[list[n]] = nil end
end

local function Take(book, item, now)
  local entry = Clean(item, now)
  if not entry then return nil, false end
  return Merge(book, entry)
end

-- Adds one entry (own or received). Returns the stored entry and whether anything changed; nil for an
-- entry that cannot be trusted.
function News.Add(book, item, now)
  local stored, changed = Take(book, item, now)
  if changed then
    News.Prune(book, now)
    if not book[News.Id(stored)] then return stored, false end -- older than all that is kept
  end
  return stored, changed
end

-- Takes in a received list. Returns whether anything changed.
function News.Apply(book, list, now)
  if type(list) ~= "table" then return false end
  local changed = false
  for n = 1, math.min(#list, WIRE_MAX) do
    local _, took = Take(book, list[n], now)
    if took then changed = true end
  end
  if changed then News.Prune(book, now) end
  return changed
end

-- Entries newest first
function News.Sorted(book)
  local list, ids = {}, {}
  for id, entry in pairs(book or {}) do
    if type(entry) == "table" and type(entry.at) == "number" then
      list[#list + 1] = entry
      ids[entry] = id
    end
  end
  table.sort(list, function(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return ids[a] < ids[b]
  end)
  return list
end

-- How many different Guildy users are named as witnesses
function News.SharedBy(book)
  local names, count = {}, 0
  for _, entry in pairs(book or {}) do
    for _, name in ipairs(type(entry) == "table" and type(entry.w) == "table" and entry.w or {}) do
      local key = ns.Names.Key(name)
      if not names[key] then
        names[key] = true
        count = count + 1
      end
    end
  end
  return count
end

-- Sharing ---------------------------------------------------------------------------------------------------

function News.Item(entry)
  local item = {}
  for _, field in ipairs(FIELDS) do item[field] = entry[field] end
  return item
end

-- The whole store as messages: lists of WIRE_ENTRIES items, in id order
function News.Wire(book)
  local ids = {}
  for id, entry in pairs(book or {}) do
    if type(entry) == "table" then ids[#ids + 1] = id end
  end
  table.sort(ids)
  local messages = {}
  for n, id in ipairs(ids) do
    local at = floor((n - 1) / News.WIRE_ENTRIES) + 1
    messages[at] = messages[at] or {}
    messages[at][#messages[at] + 1] = News.Item(book[id])
  end
  return messages
end

-- What a client knows, in three numbers: entries, the newest, a checksum of times and witness counts
function News.Digest(book)
  local digest = { n = 0, m = 0, s = 0 }
  for _, entry in pairs(type(book) == "table" and book or {}) do
    if type(entry) == "table" and type(entry.at) == "number" then
      digest.n = digest.n + 1
      digest.m = math.max(digest.m, entry.at)
      digest.s = (digest.s + entry.at + (type(entry.w) == "table" and #entry.w or 0)) % 2147483647
      if entry.zi then digest.z = (digest.z or 0) + 1 end
    end
  end
  digest.z = digest.z or 0
  return digest
end

-- z, the entries with an instance ID, counts apart from n, m and s: a Guildy before it reads those three only
-- and sees nothing new in a repaired store (News.Repair), and one that sends no z is compared as before.
-- With n, m and s the same, the side with more IDs offers its store, so a repair spreads to the others.
function News.Differs(mine, theirs)
  if ns.Blacklist.Differs(mine, theirs) then return true end
  return type(theirs.z) == "number" and (mine.z or 0) ~= theirs.z
end

function News.Ahead(mine, theirs)
  if ns.Blacklist.Differs(mine, theirs) then return ns.Blacklist.Ahead(mine, theirs) end
  return type(theirs.z) == "number" and (mine.z or 0) > theirs.z
end

-- Loot lines -------------------------------------------------------------------------------------------------

local QUALITY = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }

local function NoDot(text)
  return (text:gsub("%.$", ""))
end

-- The arguments of line written with fmt by their number, nil when it was not
local function Read(fmt, line)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local pattern, order = ns.Upgrades.Pattern(NoDot(fmt))
  if not pattern then return nil end
  local found = { line:match(pattern) }
  if found[1] == nil then return nil end
  local args = {}
  for n, arg in ipairs(order) do args[arg] = found[n] end
  return args
end

-- A loot line read with the client's formats (LOOT_ITEM, LOOT_ITEM_MULTIPLE, LOOT_ITEM_SELF,
-- LOOT_ITEM_SELF_MULTIPLE as formats.item, multiple, self, selfMultiple). The final period counts either
-- way: Forever's German client printed own loot without one (2026-12-03). Stacks are tried first, a single
-- item's "%s" would swallow the "x4". -> { self, name (nil for self), link, count } or nil
function News.ParseLoot(text, formats)
  if type(text) ~= "string" or type(formats) ~= "table" then return nil end
  local line = NoDot(text)
  local ways = {
    { formats.selfMultiple, true, true }, { formats.multiple, false, true },
    { formats.self, true, false }, { formats.item, false, false },
  }
  for _, way in ipairs(ways) do
    local args = Read(way[1], line)
    if args then
      local own, stack = way[2], way[3]
      local name, link = nil, args[1]
      if not own then name, link = args[1], args[2] end
      local count = stack and tonumber(args[own and 2 or 3]) or 1
      if type(link) == "string" and link:find("|Hitem:", 1, true) and (own or name) then
        return { self = own, name = name, link = link, count = count }
      end
    end
  end
  return nil
end

-- itemID, quality (from the link's color; nil without one), name of an item link
function News.LinkInfo(link)
  if type(link) ~= "string" then return nil end
  local id = tonumber(link:match("|Hitem:(%d+)"))
  if not id then return nil end
  local color = link:match("|c%x%x(%x%x%x%x%x%x)")
  local quality = color and QUALITY[color:lower()] or tonumber(link:match("|cnIQ(%d):")) -- (named colors)
  return id, quality, link:match("|h%[(.-)%]|h")
end

-- The feed -----------------------------------------------------------------------------------------------------

News.FILTERS = { "all", "loot", "legacy", "level", "guild" }

-- entries (News.Sorted) and guild log lines ({ kind, text, at }) -> { all, loot, legacy, level, guild }
function News.Counts(entries, logLines)
  local counts = { all = #entries + #logLines, loot = 0, legacy = 0, level = 0, guild = #logLines }
  for _, entry in ipairs(entries) do counts[entry.k] = (counts[entry.k] or 0) + 1 end
  return counts
end

-- The instance ID of each instance name some entry carries together with its ID (any language): entries of
-- older versions, with a name only, find their instance through it
function News.PlaceIds(loot)
  local ids = {}
  for _, e in ipairs(loot) do
    if e.z and e.zi and not ids[e.z] then ids[e.z] = e.zi end
  end
  return ids
end

-- The raids' names in the clients' languages, as a bridge for entries of older versions (name only): one
-- name of a group with a known ID gives all of them that ID. id: the instance ID, when it is sure (Onyxia's
-- Lair is map 249 in every client). From Wowhead (2026-12-11); Forever's own raids have no translations
-- there, the German name of the Barrow Deeps is the one Forever's German client wrote.
News.SAME_PLACE = {
  { id = 249, "Onyxia's Lair", "Onyxias Hort", "Repaire d'Onyxia", "Guarida de Onyxia", "Covil da Onyxia",
    "Логово Ониксии", "오닉시아의 둥지" },
  { "The Barrow Deeps", "Die Tiefengrabhügel" },
}

-- Gives loot entries that carry only a name (older versions) the instance ID their name is known by: from
-- other entries with name and ID, through nameOf(id) -> the name in the player's language (the game's,
-- optional) for every ID some entry carries, and last from names (optional: name -> ID of every instance of
-- the player's language, read from the game). Kept in the store: the repair is done once. Returns how many.
function News.Repair(book, nameOf, names)
  local loot = {}
  for _, entry in pairs(type(book) == "table" and book or {}) do
    if type(entry) == "table" and entry.k == "loot" then loot[#loot + 1] = entry end
  end
  local ids, missing = News.PlaceIds(loot), false
  for _, e in ipairs(loot) do missing = missing or (e.zi == nil and e.z ~= nil) end
  if not missing then return 0 end
  if nameOf then
    local asked = {}
    for _, e in ipairs(loot) do
      if e.zi and not asked[e.zi] then
        asked[e.zi] = true
        local name = nameOf(e.zi)
        if type(name) == "string" and name ~= "" and not ids[name] then ids[name] = e.zi end
      end
    end
  end
  for name, id in pairs(type(names) == "table" and names or {}) do
    if not ids[name] then ids[name] = id end
  end
  for _, group in ipairs(News.SAME_PLACE) do
    local id = group.id
    for _, name in ipairs(group) do id = id or ids[name] end
    if id then
      for _, name in ipairs(group) do ids[name] = ids[name] or id end
    end
  end
  local count = 0
  for _, e in ipairs(loot) do
    if e.zi == nil and e.z and ids[e.z] then
      e.zi = ids[e.z]
      count = count + 1
    end
  end
  return count
end

-- What a loot entry's place is the same by: its instance ID, else the ID its name is known by, else the name
function News.Place(e, ids)
  return e.zi or (e.z and ids[e.z]) or e.z
end

-- The people of a loot entry, as name keys: who looted it and who saw it. A drop nobody shared a name for
-- (all witnesses had sharing off) gets NOBODY too, so such drops still fold by place and time.
local NOBODY = "\0"
local function People(e)
  local list = { ns.Names.Key(e.p) }
  if type(e.w) == "table" then
    for _, name in ipairs(e.w) do list[#list + 1] = ns.Names.Key(name) end
  end
  if #list == 1 then list[2] = NOBODY end
  return list
end

-- Loot entries (newest first) in raid blocks: drops of the same instance that share a person (looter or
-- witness), each less than BLOCK_GAP from that person's next drop there, make one block, also when another
-- group's drops come in between. Two groups in one raid at the same time stay apart: their drops share
-- nobody (seen 2026-12-14, two groups in Hyjal and one in the Barrow Deeps cut each other into pieces).
-- Any other drop stands alone.
local function LootUnits(loot, units)
  local ids = News.PlaceIds(loot)
  local parent, places = {}, {}
  local function Root(n)
    while parent[n] ~= n do
      parent[n] = parent[parent[n]]
      n = parent[n]
    end
    return n
  end
  for n, e in ipairs(loot) do
    parent[n] = n
    local place = News.Place(e, ids)
    if place ~= nil then
      local last = places[place] or {}
      places[place] = last
      for _, key in ipairs(People(e)) do
        local m = last[key]
        if m and loot[m].at - e.at < News.BLOCK_GAP then
          local a, b = Root(m), Root(n)
          if a ~= b then parent[b] = a end
        end
        last[key] = n
      end
    end
  end
  local blocks, order = {}, {}
  for n in ipairs(loot) do
    local root = Root(n)
    if not blocks[root] then
      blocks[root] = {}
      order[#order + 1] = root
    end
    local list = blocks[root]
    list[#list + 1] = loot[n]
  end
  for _, root in ipairs(order) do
    local list = blocks[root]
    if #list == 1 then
      local e = list[1]
      local zi = e.zi or (e.z and ids[e.z]) or nil
      units[#units + 1] = { kind = "loot", at = e.at, rows = { { row = "entry", e = e, zi = zi } } }
    else
      local place = News.Place(list[1], ids)
      local zi = type(place) == "number" and place or nil
      local head = { row = "block", z = list[1].z, zi = zi, first = list[#list].at, last = list[1].at, q4 = 0, q5 = 0,
        mounts = 0 }
      local rows, seen = { head }, {}
      for _, e in ipairs(list) do
        if e.m then head.mounts = head.mounts + 1 end
        if e.q == 4 then head.q4 = head.q4 + 1 elseif e.q and e.q >= 5 then head.q5 = head.q5 + 1 end
        rows[#rows + 1] = { row = "item", e = e }
        Witnesses(e.w, seen)
      end
      if #seen > 0 then rows[#rows + 1] = { row = "seen", w = seen } end -- (all witnesses had sharing off)
      units[#units + 1] = { kind = "loot", at = list[1].at, rows = rows }
    end
  end
end

-- The rows of the feed, newest first, a day header before each day's first row. filter: one of FILTERS.
-- dayOf(at) -> a value that is equal for the same day (the UI's local date).
--   { row = "day", day, at } | { row = "entry", e, zi } | { row = "block", z, zi, first, last, q4, q5, mounts }
--   (zi: the instance ID of the place, also for entries that carry only its name, when it is known)
--   | { row = "item", e } | { row = "seen", w } | { row = "log", line }
-- since (optional): a { row = "since", at = since } line after the rows newer than it.
function News.Feed(entries, logLines, filter, dayOf, since)
  filter = filter or "all"
  local units, loot = {}, {}
  for _, entry in ipairs(entries) do
    if entry.k == "loot" then
      loot[#loot + 1] = entry
    else
      units[#units + 1] = { kind = entry.k, at = entry.at, rows = { { row = "entry", e = entry } } }
    end
  end
  LootUnits(loot, units)
  for _, line in ipairs(logLines) do
    units[#units + 1] = { kind = "guild", at = line.at or 0, rows = { { row = "log", line = line } } }
  end
  for n, unit in ipairs(units) do unit.order = n end
  table.sort(units, function(a, b)
    if a.at ~= b.at then return a.at > b.at end
    return a.order < b.order
  end)
  local rows, day, marked = {}, nil, since == nil
  for _, unit in ipairs(units) do
    if filter == "all" or unit.kind == filter then
      -- since: where what is new since then ends (only after something new)
      if not marked and unit.at < since then
        marked = true
        if #rows > 0 then rows[#rows + 1] = { row = "since", at = since } end
      end
      local d = dayOf(unit.at)
      if d ~= day then
        day = d
        rows[#rows + 1] = { row = "day", day = d, at = unit.at }
      end
      for _, row in ipairs(unit.rows) do rows[#rows + 1] = row end
    end
  end
  return rows
end
