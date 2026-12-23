-- Stateless Raid Guide selection and layout. The WoW and review painters only
-- translate these panel-relative commands into their respective primitives.
local _, ns = ...
local Guide, data = {}, ns.RaidGuideData
ns.RaidGuide = Guide

local roles = { "all", "tank", "melee", "ranged", "healer" }
local ink = { all = "D6D9DE", tank = "5B9BE6", melee = "E0714A", ranged = "C79BF2", healer = "5FCF7A" }
local areas = { danger = "D64034", adds = "D99A2B", go = "4FD0E0" }
local gold, white, muted, card, edge = "F6C573", "F2F4F7", "C0C7D1", "1D2129", "38404C"

function Guide.AssetPath(id, fallback)
  if type(id) == "string" and id:match("^[a-z][a-z0-9%-]*$") then
    local folder = fallback and "raidmaps" or "raids"
    return "Interface\\AddOns\\Mytikas\\Media\\" .. folder .. "\\" .. id .. ".tga"
  end
end

local function Raid(id, instance)
  for _, raid in ipairs(data.raids) do
    if raid.id == id or (instance and raid.instanceID == instance) then return raid end
  end
end

local function Bosses(raid)
  local list = {}
  for _, section in ipairs(raid.sections) do
    for _, slug in ipairs(section.bosses) do list[#list+1] = slug end
  end
  return list
end

function Guide.Resolve(saved, instanceID)
  if type(saved) ~= "table" then saved = {} end
  local raid = Raid(nil, instanceID) or Raid(saved.raid) or data.raids[1]
  local boss = data.encounters[saved.boss]
  return {
    raid = raid.id, phase = 1,
    boss = boss and boss.raid == raid.id and boss.id or nil,
    role = ink[saved.role] and saved.role or "all",
  }
end

local function ValidPhase(boss, index)
  return boss and type(index) == "number" and data.encounters[boss].phases[index]
end

function Guide.Select(state, action)
  local nextState = Guide.Resolve(state)
  if type(state) == "table" then
    if ValidPhase(nextState.boss, state.phase) then nextState.phase = state.phase end
    nextState.hover = state.hover
  end
  if type(action) ~= "table" then return nextState end
  local boss = data.encounters[action.boss]
  if Raid(action.raid) or action.map == true then
    nextState.raid = action.raid or nextState.raid
    nextState.boss, nextState.phase = nil, 1
  elseif boss and boss.raid == nextState.raid then
    nextState.boss, nextState.phase = boss.id, 1
  elseif ink[action.role] then
    nextState.role = action.role
  elseif ValidPhase(nextState.boss, action.phase) then
    nextState.phase = action.phase
  elseif action.hover == false or type(action.hover) == "table" then
    nextState.hover = action.hover or nil
    return nextState
  else
    return nextState
  end
  nextState.hover = nil
  return nextState
end

function Guide.Pages()
  local pages = {}
  for _, raid in ipairs(data.raids) do
    pages[#pages+1] = { raid = raid.id, role = "all", phase = 1 }
    for _, slug in ipairs(Bosses(raid)) do
      for phase in ipairs(data.encounters[slug].phases) do
        pages[#pages+1] = { raid = raid.id, boss = slug, role = "all", phase = phase }
      end
    end
  end
  return pages
end

local function Mark(text, single)
  return single and text:sub(-1) ~= "?" and text .. " ?" or text
end

local function Shares(a, b)
  if a and b then
    for _, x in ipairs(a) do
      for _, y in ipairs(b) do if x == y then return true end end
    end
  end
end

-- Construct primitives in local groups, then flatten by layer. Equal-layer
-- ordering is stable even when objects are pooled by the client painter.
local function Painter(state, metrics)
  local p = { layers = {} }
  for i = 1, 7 do p.layers[i] = {} end

  function p.measure(text, size, bold)
    local actual = metrics and metrics(text, size, bold)
    if type(actual) == "number" and actual > 0 then return math.ceil(actual) end
    local _, letters = text:gsub("[^\128-\191]", "")
    return math.ceil(letters * size * (bold and 0.62 or 0.56))
  end

  function p.add(kind, layer, x, y, w, h, color, alpha)
    local c = { kind = kind, layer = layer, x = x, y = y, w = w, h = h,
      color = color, alpha = alpha or 1, canvas = p.canvas }
    local group = p.layers[layer]
    group[#group+1] = c
    return c
  end

  function p.text(layer, text, x, y, w, h, size, color, bold, align, alpha)
    while size > 10 and p.measure(text, size, bold) > w do size = size - 1 end
    local c = p.add("text", layer, x, y, w, h, color, alpha)
    c.size, c.bold, c.align, c.text = size, bold or false, align or "LEFT", text
    return c
  end

  function p.texture(layer, asset, cx, cy, w, h, color, alpha, rotation)
    local c = p.add("texture", layer, cx-w/2, cy-h/2, w, h, color, alpha)
    c.asset, c.rotation = asset, rotation
    return c
  end

  function p.button(x, y, w, text, action, selected)
    local bg = p.add("rect", 2, x, y, w, 22, selected and "674C29" or "303845")
    bg.action = action
    local label = p.text(3, text, x+3, y, w-6, 22, 12, selected and gold or white, true, "CENTER")
    label.waypoint = action.waypoint
    if selected then p.add("rect", 3, x, y+21, w, 1, gold) end
  end

  function p.head(cx, cy, npc, initials, name, id, action, selected)
    p.texture(4, "disc", cx, cy, 30, 30, selected and "754F29" or "17202B")
    local head = p.add("head", 5, cx-15, cy-15, 30, 30, selected and gold or white)
    head.npc, head.initials, head.size, head.bold = npc, initials, #initials > 2 and 10 or 12, true
    head.tooltip, head.id, head.action = name, id, action
    p.texture(6, "ring", cx, cy, 30, 30, selected and gold or "8996A7")
  end

  function p.disc(cx, cy, diameter, color, text, alpha)
    local c = p.texture(4, "disc", cx, cy, diameter, diameter, color, alpha)
    p.text(5, text, c.x, c.y, diameter, diameter, 12, "0F141D", true, "CENTER", alpha)
    return c
  end

  function p.emphasis(role, numbers)
    local hover = state.hover
    if role == "all" then return 1 end
    if hover then
      if Shares(hover.n, numbers) then return 1 end
      if role and hover.role == role and not (hover.n and numbers) then return 1 end
      return 0.54
    end
    if state.role == "all" or state.role == role then return 1 end
    return 0.58
  end
  return p
end

local function Toolbar(p, state, width, L)
  local start = 1
  if #data.raids > 3 then
    for i, raid in ipairs(data.raids) do
      if raid.id == state.raid then start = 1 + math.floor((i-1)/3)*3 end
    end
  end
  local step = #data.raids > 3 and 104 or 116
  for i = start, math.min(start+2, #data.raids) do
    local raid = data.raids[i]
    p.button(54+(i-start)*step, 2, step-4, raid.short .. " · " .. raid.size,
      { raid = raid.id }, raid.id == state.raid)
  end
  if #data.raids > 3 then
    p.button(366, 2, 32, "›", { raid = (data.raids[start+3] or data.raids[1]).id })
  end
  if state.boss then p.button(404, 2, 148, "‹ " .. L.RG_MAP, { map = true }) end
  local x = width
  for i = #roles, 1, -1 do
    local role = roles[i]
    local label = L["RG_" .. role:upper()]
    local w = math.min(102, math.max(68, p.measure(label, 12, true)+18))
    p.button(x-w, 2, w, label, { role = role }, state.role == role)
    x = x-w-4
  end
end

local function Footer(p, page, x, w, height, L, phase)
  local info = L.RG_VERIFIED:format(page.verified, page.build)
  local scale = Mark(L.RG_SCALE, page.artSingle or (phase and phase.positionsSingle))
  local y = height-20
  p.add("rect", 2, x, y, w, 1, edge)
  p.text(3, scale, x+8, y, w*0.36-8, 20, 11, muted)
  p.text(3, L.RG_SINGLE, x+w*0.36, y, w*0.24, 20, 11, gold, true, "CENTER")
  p.text(3, info, x+w*0.6, y, w*0.4-8, 20, 11, muted, false, "RIGHT")
end

local function Navigation(p, raid, boss, width)
  local list, first, x = Bosses(raid), 1, 0
  local capacity = math.max(1, math.floor((width-650)/32))
  if #list > capacity then
    capacity = capacity - 2
    for i, id in ipairs(list) do
      if id == boss.id then first = 1 + math.floor((i-1)/capacity)*capacity end
    end
    x = 32
    p.button(0, 37, 28, "‹", { boss = list[first-1] or list[#list] })
  end
  for i = first, math.min(first+capacity-1, #list) do
    local id = list[i]
    local entry = data.encounters[id]
    p.head(x+15, 48, entry.npcs[1], entry.initials, entry.name, "head:"..id, { boss = id }, id == boss.id)
    x = x+32
  end
  if #list > capacity then
    p.button(x, 37, 28, "›", { boss = list[first+capacity] or list[1] })
    x = x+32
  end
  x = x+8
  p.text(3, boss.name, x, 28, width-x, 21, 16, gold, true)
  p.text(3, Mark(boss.summary, boss.summarySingle), x, 49, width-x, 19, 12, white)
end

local function Room(p, boss, phase, size, top, L)
  p.canvas = true
  p.texture(1, boss.art, size/2, top+size/2, size, size, "FFFFFF")
  local function at(pair)
    return pair[1]*size, top+pair[2]*size
  end
  local function zoneAlpha(n)
    if not p.emphasis(nil, {n}) or p.emphasis(nil, {n}) < 1 then
      for _, line in ipairs(phase.lines) do
        if Shares(line.n, {n}) and p.emphasis(line.role, line.n) == 1 then return 1 end
      end
    end
    return p.emphasis(nil, {n})
  end
  for i, zone in ipairs(phase.zones) do
    local color, alpha = areas[zone.kind], zoneAlpha(zone.n)
    local x, y = at(zone.at)
    local r, asset = zone.r*size, zone.shape
    local w, h = 2*r, 2*r
    if asset == "cone" then
      asset, w, h = "cone"..zone.arc, 4*r, 4*r
    elseif asset == "lane" then
      w, h = 2*zone.w*size, 2*r
    end
    p.texture(2, asset, x, y, w, h, color, alpha, zone.facing)
    if zone.kind ~= "danger" and (zone.shape == "circle" or zone.shape == "ring") then
      local inner = zone.kind == "go" and "ring" or "dashed-ring"
      p.texture(2, inner, x, y, w*0.8, h*0.8, color, alpha)
    end
    local cx, cy = at(zone.labelAt or zone.at)
    local badge = p.disc(cx, cy, 18, color, tostring(zone.n), alpha)
    badge.id, badge.n = "zone:"..i, { zone.n }
  end

  for i, move in ipairs(phase.moves or {}) do
    local x, y = at(move.from)
    local a, b = at(move.to)
    local dx, dy = a-x, b-y
    local cx, cy = (a+x)/2, (b+y)/2
    local rotation = math.deg(math.atan2(dx, -dy))
    local n = move.n and { move.n }
    p.texture(3, "arrow", cx, cy, 30, 2*math.sqrt(dx*dx+dy*dy), ink[move.role],
      p.emphasis(move.role, n), rotation)
    local hit = p.add("rect", 3, cx-8, cy-8, 16, 16, white, 0)
    hit.id, hit.role, hit.n = "move:"..i, move.role, n
  end

  local function active(entry, i)
    local x, y = at(entry.at)
    local a = math.rad(entry.facing)
    p.texture(3, "arrow", x+24*math.sin(a), y-24*math.cos(a), 30, 34, gold, 1, entry.facing)
    local npc = boss.npcs[1]
    for _, other in ipairs(boss.npcs) do if entry.npc == other.id then npc = other end end
    local initials = entry.label and entry.label:sub(1,1) or boss.initials
    p.head(x, y, npc, initials, npc.name, "boss:"..i, nil, true)
    if entry.air then p.texture(6, "dashed-ring", x, y, 40, 40, white) end
    local label = entry.label or (entry.air and L.RG_AIR)
    if label then
      local w = p.measure(label, 11, true)+8
      local ty = math.cos(a) < -0.5 and y-35 or y+19
      p.add("rect", 6, x-w/2, ty, w, 16, "11151C")
      p.text(7, label, x-w/2, ty, w, 16, 11, white, true, "CENTER")
    end
  end
  active(phase.boss, 1)
  for i, other in ipairs(phase.others or {}) do active(other, i+1) end
  for i, spot in ipairs(phase.spots) do
    local x, y = at(spot.at)
    local d = (spot.tag == "MT" or spot.tag == "OT") and 24 or 22
    local disc = p.disc(x, y, d, ink[spot.role], spot.tag, p.emphasis(spot.role))
    disc.id, disc.role = "spot:"..i, spot.role
  end
  p.canvas = nil
end

local function Instruction(p, line, index, x, y, L)
  local alpha = p.emphasis(line.role, line.n)
  local function part(text, bold, color)
    local w = p.measure(text, 13, bold)+2
    local c = p.text(5, text, x, y, w, 18, 13, color, bold, "LEFT", alpha)
    c.id, c.role, c.n = "line:"..index, line.role, line.n
    x = x+w+2
  end
  if line.n and #line.n > 0 then part(table.concat(line.n, "·"), true, gold) end
  if line.when then part(line.when..":", true, white) end
  part(line.unknown and L.RG_UNKNOWN or line.text, false, line.unknown and muted or white)
  if line.single then part("?", true, gold) end
end

local function Tactics(p, state, boss, x, w, height, L)
  local phase = boss.phases[state.phase]
  p.add("rect", 1, x, 72, w, height-72, card)
  local localized = {
    ["Whole fight"] = L.RG_WHOLE, Ground = L.RG_GROUND, Air = L.RG_AIR, Fear = L.RG_FEAR,
    Body = L.RG_BODY, Ghost = L.RG_GHOST, Mounted = L.RG_MOUNTED, Flee = L.RG_FLEE, Burn = L.RG_BURN,
    Light = L.RG_LIGHT, Dark = L.RG_DARK, Orbs = L.RG_ORBS, Advance = L.RG_ADVANCE,
    Human = L.RG_HUMAN, Raven = L.RG_RAVEN, Spider = L.RG_SPIDER, Lizard = L.RG_LIZARD,
    Wild = L.RG_WILD, Fire = L.RG_FIRE, Frost = L.RG_FROST,
  }
  local left = x+10
  local maxWidth = math.floor((w-142)/#boss.phases)-4
  for i, stage in ipairs(boss.phases) do
    local name = localized[stage.name] or stage.name
    if stage.when ~= "" then name = name .. " · " .. Mark(stage.when, stage.whenSingle) end
    local width = math.min(maxWidth, math.max(98, p.measure(name, 12, true)+18))
    p.button(left, 82, width, name, { phase = i }, i == state.phase)
    left = left+width+4
  end
  p.text(3, L.RG_MANUAL, left, 82, x+w-left-12, 22, 12, muted, false, "RIGHT")
  p.add("rect", 2, x+10, 112, w-20, 24, "552729")
  local label = L.RG_WIPE
  local labelWidth = math.min(134, p.measure(label, 12, true)+6)
  p.text(3, label, x+18, 112, labelWidth, 24, 12, "FF9893", true)
  p.text(3, Mark(phase.killsUnknown and L.RG_UNKNOWN or phase.kills, phase.killsSingle),
    x+24+labelWidth, 112, w-42-labelWidth, 24, 13, white, true)
  local y, available = 144, height-164
  for _, role in ipairs(roles) do
    local rows = {}
    for i, line in ipairs(phase.lines) do
      if line.role == role then rows[#rows+1] = i end
    end
    local h = available*#rows/#phase.lines
    local alpha = p.emphasis(role)
    p.add("rect", 2, x+10, y, w-20, 1, edge)
    local letter = role:sub(1,1):upper()
    local disc = p.disc(x+25, y+h/2, 22, ink[role], letter, alpha)
    disc.role, disc.id = role, "role:"..role
    local name = role == "all" and L.RG_EVERYONE or L["RG_"..role:upper()]
    p.text(3, name, x+46, y, 72, h, 12, ink[role], true, "LEFT", alpha)
    local lineY = y+(h-18*#rows)/2
    for _, i in ipairs(rows) do
      Instruction(p, phase.lines[i], i, x+122, lineY, L)
      lineY = lineY+18
    end
    y = y+h
  end
  Footer(p, boss, x, w, height, L, phase)
end

local function Map(p, raid, width, height, L)
  local names = raid.shortNames or {}
  local list, unplaced = Bosses(raid), {}
  for _, slug in ipairs(list) do
    if not raid.heads[slug] then unplaced[#unplaced+1] = slug end
  end
  local block = #unplaced > 0 and math.ceil(#unplaced/4)*38+22 or 0
  local w = math.min(width, (height-30-block)*640/456)
  local h = w*456/640
  local x, y = (width-w)/2, 30+(height-30-block-h)/2
  p.add("rect", 1, 0, 30, width, height-30, card)
  p.canvas = true
  local art = p.texture(1, raid.art, x+w/2, y+h/2, w, h, "FFFFFF")
  art.uv = { 0, 1, 0, 730/1024 }

  local function position(at)
    return x+w*at[1], y+h*at[2]
  end
  local function caption(label, cx, cy, color)
    local span = p.measure(label, 11, true)+8
    local left = math.max(x, math.min(cx-span/2, x+w-span))
    p.add("rect", 4, left, cy-8, span, 16, "11151C", 0.94)
    p.text(5, label, left, cy-8, span, 16, 11, color, true, "CENTER")
  end
  for _, door in ipairs(raid.doors) do
    local cx, cy = position(door.at)
    caption(Mark(door.name, door.single or door.nameSingle or raid.doorsSingle), cx, cy, gold)
  end
  for _, entry in ipairs(raid.entrances) do
    if entry.on then
      local cx, cy = position(entry.on)
      caption(Mark("› " .. entry.name, entry.single or entry.onSingle), cx, cy, areas.go)
    end
  end
  local function head(slug, cx, cy, placed)
    local boss = data.encounters[slug]
    local id = (placed and "map:" or "unplaced:")..slug
    p.head(cx, cy, boss.npcs[1], boss.initials, boss.name, id, { boss = slug })
    if raid.badges[slug] then
      p.texture(6, "disc", cx+13, cy-11, 19, 19, gold)
      p.text(7, raid.badges[slug], cx+4, cy-20, 18, 18, 11, "11151C", true, "CENTER")
    end
    local label = Mark(names[slug] or boss.name, placed and (raid.headsSingle or (raid.headsFlags and raid.headsFlags[slug])))
    if placed then
      local lx, ly = cx, cy+25
      if raid.labels and raid.labels[slug] then lx, ly = position(raid.labels[slug]) end
      caption(label, lx, ly, white)
    else
      p.text(4, label, cx+24, cy-12, width/4-46, 24, 11, white, true)
    end
  end
  for _, slug in ipairs(list) do
    if raid.heads[slug] then
      local cx, cy = position(raid.heads[slug])
      head(slug, cx, cy, true)
    end
  end
  p.canvas = nil
  if block > 0 then
    p.text(3, L.RG_UNPLACED, 6, height-block, width-12, 20, 11, gold, true)
    for i, slug in ipairs(unplaced) do
      head(slug, 18+((i-1)%4)*width/4, height-block+41+math.floor((i-1)/4)*38, false)
    end
  end
end

local function Details(p, raid, x, w, height, L)
  p.add("rect", 1, x, 30, w, height-30, card)
  local rows = {}
  local function row(text, color, bold, entry, heading)
    rows[#rows+1] = { text = text, color = color, bold = bold, entry = entry, heading = heading }
  end
  local function title(label)
    row(label, gold, true, nil, true)
  end
  title(L.RG_ENTRY)
  for _, entry in ipairs(raid.entrances) do
    local name = entry.name
    if name ~= entry.zone then name = name .. " · " .. entry.zone end
    if entry.at then name = name .. " " .. table.concat(entry.at, ", ") end
    row(Mark(name .. " › " .. entry.leads, entry.single), white, true, entry.mapID and entry)
    row(Mark(entry.way, entry.waySingle), muted)
    if entry.alliance then row(Mark("Alliance · " .. entry.alliance, entry.allianceSingle), muted) end
    if entry.horde then row(Mark("Horde · " .. entry.horde, entry.hordeSingle), muted) end
  end
  title(Mark(L.RG_ORDER, raid.sectionsSingle))
  local orderNames = { any = L.RG_ANY, listed = L.RG_LISTED, optional = L.RG_OPTIONAL }
  for _, section in ipairs(raid.sections) do
    if section.gate then row(Mark(section.gate, section.gateSingle), gold, true) end
    local order = orderNames[section.order] or section.order
    row(Mark(section.name .. " · " .. order, section.single or section.orderSingle), white, true)
    if section.note then row(Mark(section.note, section.noteSingle), muted) end
  end
  title(Mark(L.RG_BRING, raid.bringSingle))
  for i, item in ipairs(raid.bring) do
    row(Mark(item, raid.bringFlags and raid.bringFlags[tostring(i-1)]), white)
  end
  local step = math.min(28, (height-60)/(#rows+1.5))
  local y = 34
  for _, item in ipairs(rows) do
    local h = step*(item.heading and 1.5 or 1)
    if item.heading then p.add("rect", 2, x+8, y+1, w-16, h-2, "28303A") end
    local gap = item.entry and 94 or 0
    p.text(3, item.text, x+14, y, w-28-gap, h, item.heading and 13 or 12, item.color, item.bold)
    if item.entry then
      p.button(x+w-98, y+(h-22)/2, 88, L.RG_WAYPOINT, { waypoint = item.entry })
    end
    y = y+h
  end
  Footer(p, raid, x, w, height, L)
end

function Guide.Draw(state, width, height, strings, metrics)
  width, height = math.max(1108, width), math.max(486, height)
  state = Guide.Select(state, {})
  local raid, boss = Raid(state.raid), data.encounters[state.boss]
  local p = Painter(state, metrics)
  Toolbar(p, state, width, strings)
  if boss then
    local side = math.min(height-72, width-694)
    Navigation(p, raid, boss, width)
    Room(p, boss, boss.phases[state.phase], side, 72+(height-72-side)/2, strings)
    Tactics(p, state, boss, side+8, width-side-8, height, strings)
  else
    local mapWidth = math.min((height-30)*640/456, width-468)
    Map(p, raid, mapWidth, height, strings)
    Details(p, raid, mapWidth+8, width-mapWidth-8, height, strings)
  end
  local commands = {}
  for _, layer in ipairs(p.layers) do
    for _, cmd in ipairs(layer) do commands[#commands+1] = cmd end
  end
  return commands
end
