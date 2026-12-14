if PFQUEST_CLASSICAPI_MISSING then return end
-- Places the arrow can lead to that are not quests: the waypoint set with /way, with
-- Ctrl+click on the map or through a chat link, and the place a city guard marks.
-- The waypoint is the client's own (C_Map user waypoint), so other addons see it too.
--
-- The newest of the two is followed, until it is reached, dismissed or a quest is
-- picked as the arrow's target. Both are kept as world coordinates, so the arrow also
-- works from a neighbouring zone.
local route = pfQuest.route
local floor, sqrt = math.floor, math.sqrt

local ARRIVED = 10 -- yards; the client drops the guard's marker at this distance too
local LEFT = 20    -- a waypoint set where you stand stays until you have been this far away
local TEXTURE = pfQuestConfig.path .. "\\img\\fav"

local waypoint, guard -- { continent, north, west, node }; the waypoint also has farthest
local newest          -- "waypoint" or "guard"
local target = {}     -- the route point handed to route.lua: x, y (percent), node, distance

local function Print(text)
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: " .. text)
end

-- [[ Maps ]] --
local corners = {}
-- World coordinates of a map's corners: continent, north, west, south, east
local function GetCorners(map)
  if not map then return nil end
  if corners[map] == nil then
    corners[map] = false
    local continent, from = C_Map.GetWorldPosFromMapPos(map, { x = 0, y = 0 })
    local north, west = from and from.x, from and from.y
    local _, to = C_Map.GetWorldPosFromMapPos(map, { x = 1, y = 1 })
    if north and to and to.x ~= north and to.y ~= west then
      corners[map] = { continent, north, west, to.x, to.y }
    end
  end
  return corners[map] or nil
end

local function GetMapName(map)
  local info = C_Map.GetMapInfo(map)
  return info and info.name or pfMap:GetMapNameByID(map) or UNKNOWN
end

local function ForEachZone(callback)
  for _, continent in ipairs((C_Map.GetMapChildrenInfo(C_Map.GetFallbackWorldMapID()))) do
    for _, zone in ipairs((C_Map.GetMapChildrenInfo(continent.mapID))) do
      callback(zone.mapID, zone.name)
    end
  end
end

-- A zone by its name, or by the start of it. Returns nil and how many names fit.
local function FindZone(search)
  search = string.lower(search)
  local exact, partial, count = nil, nil, 0
  ForEachZone(function(map, name)
    local lower = string.lower(name or "")
    if lower == search then
      exact = map
    elseif string.find(lower, search, 1, true) == 1 then
      partial, count = map, count + 1
    end
  end)
  return exact or count == 1 and partial or nil, count
end

-- The map the World Map shows; nil for the whole world and maps without coordinates
local function GetShownMap()
  local file = GetMapInfo()
  if not file then return nil end
  if file ~= "Kalimdor" and file ~= "Azeroth" then return pfMap:GetMapID() end

  local shown = ({ GetMapContinents() })[GetCurrentMapContinent()]
  for _, continent in ipairs((C_Map.GetMapChildrenInfo(C_Map.GetFallbackWorldMapID()))) do
    if continent.name == shown then return continent.mapID end
  end
end

local function FormatPlace(map, x, y)
  return string.format("%s %.1f, %.1f", GetMapName(map), x * 100, y * 100)
end

-- [[ The arrow's target ]] --
local function GetActiveGuide()
  if newest == "guard" then return guard or waypoint end
  return waypoint or guard
end

-- Called by the route's update, where the arrow follows no chosen quest. Returns the
-- route point to follow, or nil. Outside the current map its x and y pass 0 to 100.
route.UpdateGuide = function(self)
  local guide = GetActiveGuide()
  if not guide then return nil end

  local map = pfMap:GetPlayerMapID()
  local rect = GetCorners(map)
  local px, py = pfMap:GetPositionOnMap(map)
  if not rect or not px or rect[1] ~= guide.continent then return nil end

  local north = rect[2] + (rect[4] - rect[2]) * py - guide.north
  local west = rect[3] + (rect[5] - rect[3]) * px - guide.west
  local yards = sqrt(north * north + west * west)
  if guide == waypoint then
    if yards > guide.farthest then guide.farthest = yards end
    if yards < ARRIVED and guide.farthest > LEFT then
      Print("You have reached your waypoint.")
      C_Map.ClearUserWaypoint()
      return nil
    end
  end

  if target[3] ~= guide.node then target = { nil, nil, guide.node } end
  target[1] = (guide.west - rect[3]) / (rect[5] - rect[3]) * 100
  target[2] = (guide.north - rect[2]) / (rect[4] - rect[2]) * 100
  local dx, dy = (px * 100 - target[1]) * 1.5, py * 100 - target[2]
  target[4] = sqrt(dx * dx + dy * dy)
  target.yards = yards
  return target
end

-- Stop following the current guide
function route:DismissGuide()
  local guide = GetActiveGuide()
  if not guide then return end
  if guide == waypoint then
    C_Map.ClearUserWaypoint()
  else
    guard = nil -- the client's marker stays on the map
  end
  route.tick = 0
end

local function Follow(kind)
  newest = kind
  route.SetTarget(nil) -- a quest picked earlier makes way
  route.tick = 0 -- show it at once, even standing still
end

-- [[ City guards ]] --
local function ReadGuardMarker()
  guard = nil
  if pfQuest_config["guardarrow"] == "0" then return end

  -- The marker can lie outside the player's zone, so fall back to the continent
  local map = C_Map.GetBestMapForUnit("player")
  local info = map and C_Map.GetMapInfo(map)
  for _, id in ipairs({ map or 0, info and info.parentMapID or 0 }) do
    local poi = id ~= 0 and C_GossipInfo.GetPoiForUiMapID(id)
    local marker = poi and C_GossipInfo.GetPoiInfo(id, poi)
    if marker and marker.position then
      local continent, world = C_Map.GetWorldPosFromMapPos(id, marker.position)
      if world then
        guard = {
          continent = continent,
          north = world.x,
          west = world.y,
          node = { title = marker.name or UNKNOWN, texture = TEXTURE, vertex = { 1, 0.8, 0.2 } },
        }
        Follow("guard")
      end
      return
    end
  end
end

-- [[ Waypoint ]] --
local pin

local function GetWaypoint()
  local point = C_Map.GetUserWaypoint()
  if point and point.position then return point.uiMapID, point.position.x, point.position.y end
end

local pendingNote -- the note of the waypoint being set

local function UpdatePin()
  if not WorldMapFrame:IsShown() then return end
  local map = waypoint and GetShownMap()
  local position = map and C_Map.GetUserWaypointPositionForMap(map)
  if not position then
    pin:Hide()
    return
  end
  pin:ClearAllPoints()
  pin:SetPoint("CENTER", WorldMapButton, "TOPLEFT",
    position.x * WorldMapButton:GetWidth(), -position.y * WorldMapButton:GetHeight())
  pin:Show()
end

local function ReadWaypoint()
  local map, x, y = GetWaypoint()
  local continent, world
  if map then continent, world = C_Map.GetWorldPosFromMapPos(map, { x = x, y = y }) end
  if world then
    local place = FormatPlace(map, x, y)
    if pendingNote then
      pfQuest_config.waypointnote = pendingNote ~= "" and { place = place, text = pendingNote } or nil
      pendingNote = nil
    end
    local note = pfQuest_config.waypointnote -- of another waypoint if an addon set this one
    note = note and note.place == place and note.text or nil
    waypoint = {
      farthest = 0,
      continent = continent,
      north = world.x,
      west = world.y,
      node = {
        title = note or place,
        description = note and place or nil,
        texture = TEXTURE,
        vertex = { 0.3, 1, 0.8 },
      },
    }
    Follow("waypoint")
  else
    waypoint = nil
  end
  UpdatePin()
end

local function SetWaypoint(map, x, y, note)
  -- From a continent map, use the zone under the point
  local continent, world = C_Map.GetWorldPosFromMapPos(map, { x = x, y = y })
  if world and map < 0 then
    local zone, position = C_Map.GetMapPosFromWorldPos(continent, world)
    if zone and position then map, x, y = zone, position.x, position.y end
  end

  local place = FormatPlace(map, x, y)
  local point = UiMapPoint and UiMapPoint.CreateFromCoordinates and UiMapPoint.CreateFromCoordinates(map, x, y)
    or { uiMapID = map, position = { x = x, y = y } }
  pendingNote = note or ""
  if not world or not C_Map.SetUserWaypoint(point) then
    pendingNote = nil
    Print("A waypoint can't be set there.")
    return
  end

  local rect = GetCorners(pfMap:GetPlayerMapID())
  Print("Waypoint set: " .. place .. (note and note ~= "" and " (" .. note .. ")" or "") .. ". "
    .. (rect and rect[1] == continent and "Right-click the arrow to remove it."
      or "The arrow appears once you are on the same continent."))
end

-- The link works for players whose addon or client knows map links; the place is for everyone
local function ShareWaypoint()
  local link = C_Map.GetUserWaypointHyperlink()
  local map, x, y = GetWaypoint()
  if not link or not map then
    Print("No waypoint is set.")
    return
  end
  local text = link .. " " .. FormatPlace(map, x, y)
  if ChatFrameEditBox:IsVisible() then
    ChatFrameEditBox:Insert(text)
  else
    ChatFrame_OpenChat(text)
  end
end

pin = CreateFrame("Button", "pfQuestWaypointPin", WorldMapButton)
pin:Hide()
pin:SetWidth(20)
pin:SetHeight(20)
pin:SetFrameLevel(120)
pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
pin.texture = pin:CreateTexture(nil, "OVERLAY")
pin.texture:SetAllPoints(pin)
pin.texture:SetTexture(TEXTURE)
pin.texture:SetVertexColor(0.3, 1, 0.8)
pin:SetScript("OnEnter", function()
  if not waypoint then return end
  WorldMapTooltip:SetOwner(this, "ANCHOR_LEFT")
  WorldMapTooltip:SetText(waypoint.node.title, 0.3, 1, 0.8)
  if waypoint.node.description then WorldMapTooltip:AddLine(waypoint.node.description, 1, 1, 1) end
  WorldMapTooltip:AddLine("<Shift>-Click to share it in chat", 0.6, 0.6, 0.6)
  WorldMapTooltip:AddLine("<Right>-Click to remove it", 0.6, 0.6, 0.6)
  WorldMapTooltip:Show()
end)
pin:SetScript("OnLeave", function()
  WorldMapTooltip:Hide()
end)
pin:SetScript("OnClick", function()
  if arg1 == "RightButton" then
    WorldMapTooltip:Hide()
    C_Map.ClearUserWaypoint()
  elseif IsShiftKeyDown() then
    ShareWaypoint()
  end
end)

-- [[ Map clicks and chat links ]] --
local pfHookWorldMapButton_OnClick = WorldMapButton_OnClick
WorldMapButton_OnClick = function(mouseButton, button)
  if mouseButton == "LeftButton" and IsControlKeyDown() and pfQuest_config["waypointclick"] ~= "0" then
    local map = GetShownMap()
    if map then
      local scale = WorldMapButton:GetEffectiveScale()
      local x, y = GetCursorPosition()
      x = (x / scale - WorldMapButton:GetLeft()) / WorldMapButton:GetWidth()
      y = (WorldMapButton:GetTop() - y / scale) / WorldMapButton:GetHeight()
      if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
        SetWaypoint(map, x, y)
        return
      end
    end
  end
  return pfHookWorldMapButton_OnClick(mouseButton, button)
end

local pfHookSetItemRef = SetItemRef
SetItemRef = function(link, text, button)
  if string.find(link or "", "^worldmap:") then
    local point = C_Map.GetUserWaypointFromHyperlink(link)
    if IsShiftKeyDown() and ChatFrameEditBox:IsVisible() then
      ChatFrameEditBox:Insert(text)
    elseif point and point.position then
      SetWaypoint(point.uiMapID, point.position.x, point.position.y)
    end
    return
  end
  return pfHookSetItemRef(link, text, button)
end

-- [[ Events ]] --
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("USER_WAYPOINT_UPDATED")
events:RegisterEvent("DYNAMIC_GOSSIP_POI_UPDATED")
events:RegisterEvent("WORLD_MAP_UPDATE")
events:SetScript("OnEvent", function()
  if event == "WORLD_MAP_UPDATE" then
    UpdatePin()
  elseif event == "USER_WAYPOINT_UPDATED" then
    ReadWaypoint()
  elseif event == "DYNAMIC_GOSSIP_POI_UPDATED" then
    ReadGuardMarker()
  elseif not this.ready then
    -- the waypoint survives a reload
    this.ready = true
    ReadWaypoint()
    ReadGuardMarker()
  end
end)
pfQuestConfig.onChange["guardarrow"] = ReadGuardMarker

-- [[ Slash command ]] --
local function ShowHelp()
  local map, x, y = GetWaypoint()
  Print("Waypoint: " .. (map and FormatPlace(map, x, y) or "none"))
  for _, line in ipairs({
    { "45 62 [note]", "Set a waypoint in your zone" },
    { "<zone> 45 62 [note]", "Set a waypoint in another zone" },
    { "here", "Set it where you stand" },
    { "share", "Link it in chat" },
    { "clear", "Remove it" },
  }) do
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffcc/way|cffffffff " .. line[1] .. " |cffcccccc - " .. line[2])
  end
end

SLASH_PFQUESTWAY1, SLASH_PFQUESTWAY2 = "/way", "/waypoint"
SlashCmdList["PFQUESTWAY"] = function(input)
  input = string.gsub(input or "", "^%s*(.-)%s*$", "%1")
  local command = string.lower(input)
  local map = pfMap:GetPlayerMapID()

  if command == "clear" or command == "reset" or command == "remove" then
    C_Map.ClearUserWaypoint()
    return
  elseif command == "share" or command == "link" then
    ShareWaypoint()
    return
  elseif command == "here" then
    local x, y = pfMap:GetPositionOnMap(map)
    if x then SetWaypoint(map, x, y) else Print("Your position isn't known here.") end
    return
  end

  local _, _, zone, x, y, note = string.find(input, "^(.-)%s*(%d+%.?%d*)[%s,]+(%d+%.?%d*)%s*(.*)$")
  x, y = tonumber(x), tonumber(y)
  if not x or not y then
    ShowHelp()
    return
  elseif x > 100 or y > 100 then
    Print("Coordinates go from 0 to 100.")
    return
  end

  if zone ~= "" then
    local found, count = FindZone(zone)
    if not found then
      Print((count > 1 and "More than one zone starts with" or "There is no zone called") .. ' "' .. zone .. '".')
      return
    end
    map = found
  end
  if map then SetWaypoint(map, x / 100, y / 100, note) end
end
