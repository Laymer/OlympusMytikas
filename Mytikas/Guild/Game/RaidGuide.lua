-- Client APIs used by the static Raid Guide. No roster or encounter listeners.
local _, ns = ...
local Game = {}
ns.GameRaidGuide = Game

function Game.Supported()
  return ns.Try(ns.GameReadiness.Supported) == true
end

local function ID(value)
  return not ns.IsSecret(value) and type(value) == "number" and value > 0 and value % 1 == 0
end

function Game.CurrentRaid()
  if not Game.Supported() then return nil end
  local _, kind, _, _, _, _, _, instance = ns.Try(rawget(_G, "GetInstanceInfo"))
  if ns.IsSecret(kind) or kind ~= "raid" or not ID(instance) then return nil end
  for _, raid in ipairs(ns.RaidGuideData.raids) do
    if raid.instanceID == instance then return instance end
  end
end

-- Some setters have no return value. Distinguish normal completion from
-- missing APIs, errors, unreadable results and an explicit false.
local function Completed(fn, ...)
  local result = fn(...)
  return not ns.IsSecret(result) and (result == nil or result == true)
end

function Game.ClearHead(target)
  target.pending = nil
  if target.portrait then
    target.portrait:Hide()
    ns.Try(target.portrait.SetTexture, target.portrait, nil)
  end
  local model = target.model
  if model then
    ns.Try(model.SetScript, model, "OnModelLoaded", nil)
    ns.Try(model.ClearModel, model)
    model:Hide()
  end
end

function Game.Head(target, npc, fallback)
  Game.ClearHead(target)
  local initials, portrait, model = target.initials, target.portrait, target.model
  initials:SetText(fallback)
  initials:Show()
  if not ns.ClubTable(npc) then return "initials" end
  local set = rawget(_G, "SetPortraitTextureFromCreatureDisplayID")
  if portrait and ID(npc.displayID) and ns.Try(Completed, set, portrait, npc.displayID) then
    portrait:Show()
    initials:Hide()
    return "portrait"
  end
  if model and ID(npc.id) and ns.Try(Completed, model.SetCreature, model, npc.id) then
    -- A visible PlayerModel can finish loading later. Keep the letters
    -- until it has a readable file, and retire the callback on reuse.
    local function Loaded()
      if target.pending ~= Loaded then return end
      if model.GetModelFileID and not ID(ns.Try(model.GetModelFileID, model)) then return end
      target.pending = nil
      ns.Try(model.SetScript, model, "OnModelLoaded", nil)
      ns.Try(model.SetPortraitZoom, model, 1)
      ns.Try(model.SetAlpha, model, 1)
      initials:Hide()
    end
    target.pending = Loaded
    ns.Try(model.SetAlpha, model, 0)
    ns.Try(model.SetScript, model, "OnModelLoaded", Loaded)
    model:Show()
    -- Without a file query only the actual load event proves readiness.
    if model.GetModelFileID then Loaded() end
    if not target.pending then return "model" end
  end
  return "initials"
end

local function Percent(value)
  return not ns.IsSecret(value) and type(value) == "number" and value >= 0 and value <= 100
end

local function Capability(entry)
  if not Game.Supported() or not ns.HasGuildAccess() then return end
  if not ns.ClubTable(entry) or not ID(entry.mapID) or not ns.ClubTable(entry.at) then return end
  if not Percent(entry.at[1]) or not Percent(entry.at[2]) then return end
  local map, point = ns.ClubTable(rawget(_G, "C_Map")), ns.ClubTable(rawget(_G, "UiMapPoint"))
  if not map or not point or type(point.CreateFromCoordinates) ~= "function" or type(map.SetUserWaypoint) ~= "function" then return end
  local allowed = ns.Try(map.CanSetUserWaypointOnMap, entry.mapID)
  if not ns.IsSecret(allowed) and allowed == true then return point.CreateFromCoordinates, map.SetUserWaypoint end
end

function Game.CanWaypoint(entry)
  return Capability(entry) ~= nil
end

function Game.Waypoint(entry)
  local create, set = Capability(entry)
  if not create then return false end
  local x, y = entry.at[1] / 100, entry.at[2] / 100
  local point = ns.ClubTable(ns.Try(create, entry.mapID, x, y))
  if not point or not ID(point.uiMapID) or point.uiMapID ~= entry.mapID then return false end
  local pos = ns.ClubTable(point.position)
  if not pos or ns.AnySecret(pos.x, pos.y) or pos.x ~= x or pos.y ~= y then return false end
  if not Game.CanWaypoint(entry) then return false end
  local result = ns.Try(set, point)
  return not ns.IsSecret(result) and result == true
end
