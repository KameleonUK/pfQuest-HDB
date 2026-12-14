-- First file in pfQuest_ClassicAPI.toc.
-- ClassicAPI selects that TOC, so the DLL is loaded. This checks that the DLLs
-- provide every function the addon calls. If not, PFQUEST_CLASSICAPI_MISSING is set
-- and every other file returns on its first line, so the addon stays off cleanly.
-- Keep REQUIRED in sync with the code.
local REQUIRED = {
  "C_QuestLog.GetQuestIDForLogIndex",
  "GetQuestLogLeaderBoardID",
  "C_Item.GetItemCount",
  "C_Item.GetItemQualityByID",
  "C_Item.RequestLoadItemDataByID",
  "C_CreatureInfo.GetCreatureID",
  "C_PlayerInfo.GUIDIsCreature",
  "C_Minimap.GetViewRadius",
  "C_Map.GetBestMapForUnit",
  "C_Map.GetPlayerMapPosition",
  "C_Map.GetMapInfo",
  "C_Map.GetMapChildrenInfo",
  "C_Map.GetFallbackWorldMapID",
  "C_Map.GetWorldPosFromMapPos",
  "C_Map.GetMapPosFromWorldPos",
  "C_Map.SetUserWaypoint",
  "C_Map.GetUserWaypoint",
  "C_Map.ClearUserWaypoint",
  "C_Map.GetUserWaypointPositionForMap",
  "C_Map.GetUserWaypointHyperlink",
  "C_Map.GetUserWaypointFromHyperlink",
  "C_GossipInfo.GetPoiForUiMapID",
  "C_GossipInfo.GetPoiInfo",
  "C_QuestLog.IsUnitOnQuest",
  "C_SpellBook.GetSkillLineRank",
  "IsLeftControlKeyDown",
  "IsRightControlKeyDown",
  "hooksecurefunc",
  "InterfaceOptions_AddCategory",
}

local function resolve(path)
  local value = getfenv(0)
  for part in string.gfind(path, "[^%.]+") do
    if type(value) ~= "table" then return nil end
    value = value[part]
  end
  return value
end

local missing = {}
if not CLASSIC_API_VERSION then table.insert(missing, "CLASSIC_API_VERSION") end
for _, path in ipairs(REQUIRED) do
  if type(resolve(path)) ~= "function" then table.insert(missing, path) end
end

local message
if table.getn(missing) > 0 then
  message = "your ClassicAPI is too old. Missing: " .. table.concat(missing, ", ") .. "."
elseif type(HDB_OpenAddon) ~= "function" then
  message = "the HearthDB DLL is not loaded."
end

if message then
  PFQUEST_CLASSICAPI_MISSING = true
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_LOGIN")
  f:SetScript("OnEvent", function()
    DEFAULT_CHAT_FRAME:AddMessage("|cffff4040pfQuest: " .. message .. " The addon is disabled.|r")
    this:UnregisterAllEvents()
  end)
end
