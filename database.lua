if PFQUEST_CLASSICAPI_MISSING then return end
-- multi api compat
local compat = pfQuestCompat

-- Performance: cache frequently-used globals
local pairs, ipairs, next = pairs, ipairs, next
local strfind, strlower, strlen = strfind, strlower, strlen
local format = string.format
local min, max, abs = math.min, math.max, math.abs
local floor, ceil = floor or math.floor, ceil or math.ceil
local band = bit.band
local getn, insert, concat = table.getn, table.insert, table.concat
local tostring, tonumber, type = tostring, tonumber, type
local unpack = unpack
local GetTime = GetTime
local UnitLevel, UnitRace, UnitClass = UnitLevel, UnitRace, UnitClass
local UnitFactionGroup, UnitName, UnitSex = UnitFactionGroup, UnitName, UnitSex

-- Ensure pfQuestConfig.path exists (fallback if config.lua failed to set it)
if not pfQuestConfig then
  pfQuestConfig = CreateFrame("Frame", "pfQuestConfig", UIParent)
  pfQuestConfig:Hide()
end
if not pfQuestConfig.path then
  pfQuestConfig.path = "Interface\\AddOns\\pfQuest"
end

pfDatabase = { icons = {}, iconsByID = {} }

local loc = GetLocale()
local dbs =
  { "items", "quests", "quests-itemreq", "objects", "units", "zones", "professions", "areatrigger", "refloot" }
local noloc = { items = true, quests = true, objects = true, units = true }

pfDB.locales = {
  ["enUS"] = "English",
  ["koKR"] = "Korean",
  ["frFR"] = "French",
  ["deDE"] = "German",
  ["zhCN"] = "Chinese (Simplified)",
  ["zhTW"] = "Chinese (Traditional)",
  ["esES"] = "Spanish",
  ["ruRU"] = "Russian",
  ["ptBR"] = "Portuguese",
}

-- Return the best cluster point for a coordiante table
local best, neighbors = { index = 1, neighbors = 0 }, 0
local cache, cacheindex = {}, nil
local cache_count = 0
local CLUSTER_CACHE_MAX = 200
local ymin, ymax, xmin, xmax
local function getcluster(tbl, name)
  local count = 0
  best.index, best.neighbors = 1, 0
  cacheindex = format("%s:%s", name, getn(tbl))

  -- calculate new cluster if nothing is cached
  if not cache[cacheindex] then
    -- evict cache if too large
    if cache_count >= CLUSTER_CACHE_MAX then
      cache = {}
      cache_count = 0
    end
    for index, data in pairs(tbl) do
      -- precalculate the limits, and compare directly.
      -- This way is much faster than the math.abs function.
      xmin, xmax = data[1] - 5, data[1] + 5
      ymin, ymax = data[2] - 5, data[2] + 5
      neighbors = 0
      count = count + 1

      for _, compare in pairs(tbl) do
        if compare[1] > xmin and compare[1] < xmax and compare[2] > ymin and compare[2] < ymax then
          neighbors = neighbors + 1
        end
      end

      if neighbors > best.neighbors then
        best.neighbors = neighbors
        best.index = index
      end
    end

    cache[cacheindex] = { tbl[best.index][1] + 0.001, tbl[best.index][2] + 0.001, count }
    cache_count = cache_count + 1
  end

  return cache[cacheindex][1], cache[cacheindex][2], cache[cacheindex][3]
end

-- detect installed locales
for key, name in pairs(pfDB.locales) do
  if not pfDB["quests"][key] then
    pfDB.locales[key] = nil
  end
end

-- detect localized databases
pfDatabase.dbstring = ""
for id, db in pairs(dbs) do
  -- assign existing locale
  pfDB[db]["loc"] = pfDB[db][loc] or pfDB[db]["enUS"] or {}
  pfDatabase.dbstring = pfDatabase.dbstring
    .. " |cffcccccc[|cffffffff"
    .. db
    .. "|cffcccccc:|cff33ffcc"
    .. (pfDB[db][loc] and loc or "enUS")
    .. "|cffcccccc]"
end

-- Free unused locale data to reduce memory (~65MB savings)
-- The "loc" reference already points to the correct table, so we can safely
-- nil out all other locale tables and let them be garbage collected
for id, db in pairs(dbs) do
  for locale in pairs(pfDB.locales) do
    -- Keep Russian quest text available as an optional translation on
    -- English-only Turtle clients. Other non-active locale tables are still
    -- discarded, so this does not retain full foreign item/NPC databases.
    local keepTranslation = db == "quests" and locale == "ruRU"
    if pfDB[db][locale] and pfDB[db][locale] ~= pfDB[db]["loc"] and not keepTranslation then
      pfDB[db][locale] = nil
    end
  end
  -- Also free enUS if it's not the active locale (enUS may not be in pfDB.locales)
  if pfDB[db]["enUS"] and pfDB[db]["enUS"] ~= pfDB[db]["loc"] then
    pfDB[db]["enUS"] = nil
  end
end

-- track all previous meta selections on login
pfDatabase.tracking = CreateFrame("Frame", "pfDatabaseMetaTracking", UIParent)
pfDatabase.tracking:RegisterEvent("PLAYER_ENTERING_WORLD")
pfDatabase.tracking:SetScript("OnEvent", function()
  -- break on empty config
  if not pfQuest_track then
    return
  end

  -- build static reject set now that all addon Lua is loaded and
  -- UnitRace/UnitClass/GetBitByRace are all available
  pfDatabase:BuildStaticRejectSet()

  -- enable all tracked
  for name, data in pairs(pfQuest_track) do
    local restored = type(pfDatabase.SearchMetaRelationHDB) == "function"
      and pfDatabase:SearchMetaRelationHDB(data[1], data[2], function(nativeMaps, err)
        if err or not nativeMaps then pfDatabase:SearchMetaRelation(data[1], data[2]) end
      end)
    if not restored then pfDatabase:SearchMetaRelation(data[1], data[2]) end
  end

  -- remove events
  this:UnregisterAllEvents()
end)

-- Track the quest items whose presence reveals other targets. Both tables are
-- keyed by item ID: registry holds the quests that need the item, and db holds
-- whether it was carried at the last check.
pfDatabase.itemlist = CreateFrame("Frame", "pfDatabaseQuestItemTracker", UIParent)
pfDatabase.itemlist.update = 0
pfDatabase.itemlist.db = {}
pfDatabase.itemlist.registry = {}

-- Includes equipped items and the keyring
function pfDatabase:HasQuestItem(itemID)
  itemID = tonumber(itemID)
  return itemID and (C_Item.GetItemCount(itemID) or 0) > 0 or false
end

-- Ask the server for an item's data. ITEM_DATA_LOAD_RESULT(itemID, success)
-- fires when it answers, for everyone who asked.
local itemRequests = {}
local itemRequestEvents = CreateFrame("Frame")
itemRequestEvents:RegisterEvent("ITEM_DATA_LOAD_RESULT")
itemRequestEvents:SetScript("OnEvent", function()
  if arg1 then itemRequests[arg1] = nil end
end)

function pfDatabase:RequestItemData(itemID)
  itemID = tonumber(itemID)
  if not itemID or itemID <= 0 or itemRequests[itemID] then return end
  itemRequests[itemID] = true
  C_Item.RequestLoadItemDataByID(itemID)
end

pfDatabase.TrackQuestItemDependency = function(self, itemID, qid)
  itemID = tonumber(itemID)
  if not itemID then return end
  local quests = self.itemlist.registry[itemID]
  if not quests then
    quests = {}
    self.itemlist.registry[itemID] = quests
    self.itemlist.db[itemID] = self:HasQuestItem(itemID)
  end
  quests[qid] = true
end

pfDatabase.itemlist:RegisterEvent("BAG_UPDATE_DELAYED")
pfDatabase.itemlist:SetScript("OnEvent", function()
  pfDatabase.questItemsSettleAt = GetTime() + 0.25
  -- only set the deadline on the first event in a burst
  if not this.pending then
    this.update = GetTime() + 0.5
    this.pending = true
    this:Show()
  end
end)

pfDatabase.itemlist:SetScript("OnUpdate", function()
  if GetTime() < this.update then
    return
  end

  -- clear pending flag so the next bag update can schedule a new check
  this.pending = false

  local changed
  for itemID, quests in pairs(this.registry) do
    -- remove quests that are no longer in the log
    for qid in pairs(quests) do
      if not pfQuest.questlog[qid] then quests[qid] = nil end
    end

    if not next(quests) then
      this.registry[itemID] = nil
      this.db[itemID] = nil
    else
      local carried = pfDatabase:HasQuestItem(itemID)
      if carried ~= this.db[itemID] then
        this.db[itemID] = carried
        -- forget the quests, so that the next scan draws them again
        for qid in pairs(quests) do pfQuest.questlog[qid] = nil end
        changed = true
      end
    end
  end
  if changed then pfQuest:UpdateQuestlog() end

  if pfDatabase.RefreshCarriedQuestObjectivesHDB then
    pfDatabase:RefreshCarriedQuestObjectivesHDB()
  end
  this:Hide()
end)

-- The database provider loads after pfQuest, so look for it on the first frame.
pfDatabase.lastQuestGiversSet = {}
CreateFrame("Frame"):SetScript("OnUpdate", function()
  this:Hide()
  pfDatabase.localized = true
  pfDatabase:BuildStaticRejectSet()
  if not pfQuestHearthDB or type(pfQuestHearthDB.GetQuestMapPinsAsync) ~= "function" then
    DEFAULT_CHAT_FRAME:AddMessage("|cffff5555pfQuest-HDB:|cffffcccc HearthDB provider addon is not loaded.")
    DEFAULT_CHAT_FRAME:AddMessage(
      "|cffffccccInstall the provider from the matching pfQuest-HDB release and run /pfqhdb."
    )
  end
end)

-- add database shortcuts
local items, units, objects, quests, zones, refloot, itemreq, areatrigger, professions
pfDatabase.Reload = function()
  items = pfDB["items"]["data"]
  units = pfDB["units"]["data"]
  objects = pfDB["objects"]["data"]
  quests = pfDB["quests"]["data"]
  zones = pfDB["zones"]["data"]
  refloot = pfDB["refloot"]["data"]
  itemreq = pfDB["quests-itemreq"]["data"]
  areatrigger = pfDB["areatrigger"]["data"]
  professions = pfDB["professions"]["loc"]
end

pfDatabase.Reload()

-- Pre-computed set of quest IDs that will never pass QuestFilter for this
-- character, regardless of level, questlog, or config changes.
-- Populated by BuildStaticRejectSet.
-- Covers: wrong race, wrong class, missing loc name.
pfDatabase.staticRejectSet = {}

-- BuildStaticRejectSet
-- Pre-computes the set of quest IDs that can never pass QuestFilter for this
-- character, independent of level, questlog, history, config, or skills.
-- Called from PLAYER_ENTERING_WORLD (guaranteed after all Lua is loaded)
-- and on the first frame.
-- Checks: wrong race bitmask, wrong class bitmask, missing loc name.
function pfDatabase:BuildStaticRejectSet()
  local reject = self.staticRejectSet
  for id in pairs(reject) do
    reject[id] = nil
  end

  -- UnitRace/UnitClass may return nil before PLAYER_ENTERING_WORLD.
  -- In that case skip race/class checks; it runs again on entering the world.
  local _, race = UnitRace("player")
  local _, class = UnitClass("player")
  local prace = race and pfDatabase:GetBitByRace(race) or nil
  local pclass = class and pfDatabase:GetBitByClass(class) or nil

  for id in pairs(quests) do
    -- missing loc name
    if not pfDB.quests.loc[id] or not pfDB.quests.loc[id].T then
      reject[id] = true

    -- wrong race (only when prace is known)
    elseif prace and quests[id]["race"] and not (bit.band(quests[id]["race"], prace) == prace) then
      reject[id] = true

    -- wrong class (only when pclass is known)
    elseif pclass and quests[id]["class"] and not (bit.band(quests[id]["class"], pclass) == pclass) then
      reject[id] = true
    end
  end
end

-- Reusable parse_obj table (cleared and reused each SearchQuestID call)
local parse_obj = { ["U"] = {}, ["O"] = {}, ["I"] = {} }
local function clear_parse_obj()
  for k in pairs(parse_obj["U"]) do
    parse_obj["U"][k] = nil
  end
  for k in pairs(parse_obj["O"]) do
    parse_obj["O"][k] = nil
  end
  for k in pairs(parse_obj["I"]) do
    parse_obj["I"][k] = nil
  end
end

-- Some 1.12 client builds report only one stack in GetQuestLogLeaderBoard after
-- a stack split, so item objectives use the player's real carried total.
local function CountCarriedItem(itemID)
  return C_Item.GetItemCount(itemID) or 0
end

-- Correct clients that report just one stack for a collect objective.
-- itemID is optional: without it, the item is found by its objective text.
function pfDatabase:NormalizeQuestItemObjective(questid, text, kind, done, itemID)
  if kind ~= "item" or not text then return text, kind, done end
  local _, _, name, current, needed = strfind(text, "(.*):%s*(%d+)%s*/%s*(%d+)")
  if not itemID then
    local record = pfQuest and pfQuest.hdbActiveQuestCache and pfQuest.hdbActiveQuestCache[questid]
    itemID = record and record.itemIDsByName and record.itemIDsByName[name]
  end
  if not itemID or not needed then return text, kind, done end
  local carried = CountCarriedItem(itemID)
  local required = tonumber(needed)
  return string.format("%s: %d/%d", name, math.min(carried, required), required), kind, carried >= required
end

-- Returns two values: write ipairs((pfDatabase:GetQuestLogRows())), because a second
-- argument breaks ipairs on Lua 5.0.
-- Every quest in the log as a list of { row, id, title, level, complete }. Rows
-- under a collapsed header can lie beyond GetNumQuestLogEntries, so look at all
-- possible rows until every quest is found, as UpdateQuestlog does. The id is nil
-- while it is unresolved. The second value is false if quests were left out, so
-- callers don't mistake an incomplete log for dropped quests.
function pfDatabase:GetQuestLogRows()
  local rows = {}
  local _, total = GetNumQuestLogEntries()
  total = total or 0
  for row = 1, 40 do
    if table.getn(rows) >= total then break end
    local title, level, _, header, _, complete = compat.GetQuestLogTitle(row)
    if title and not header then
      local ids = self:GetQuestIDs(row, true)
      table.insert(rows, {
        row = row,
        id = ids and tonumber(ids[1]),
        title = title,
        level = level,
        complete = complete == 1 or complete == true,
      })
    end
  end
  return rows, table.getn(rows) >= total
end

-- Reads one objective as { id, kind, name, current, total, done }, or nil when it
-- has no progress count. kind is "U", "O" or "I". The id is nil while the client
-- still loads the quest, so callers need the name as a fallback.
function pfDatabase:GetQuestLogObjective(index, row)
  local text, kind, done = compat.GetQuestLogLeaderBoard(index, row)
  if not text then return nil end
  local id, idKind = GetQuestLogLeaderBoardID(index, row)
  kind = idKind or kind
  local _, _, name, current, total = strfind(text, "(.*):%s*(%d+)%s*/%s*(%d+)")
  if not name then
    -- some languages order the text differently
    name, current, total = pfUI.api.cmatch(text, kind == "monster" and QUEST_MONSTERS_KILLED or QUEST_OBJECTS_FOUND)
    if not name or not tonumber(current) or not tonumber(total) then return nil end
  end
  return {
    id = id,
    kind = kind == "item" and "I" or kind == "object" and "O" or kind == "monster" and "U" or nil,
    name = gsub(name, "^%s*(.-)%s*$", "%1"),
    current = tonumber(current),
    total = tonumber(total),
    done = done and true or false,
  }
end

-- Does this quest-log objective (see GetQuestLogObjective) ask for this database
-- target? IDs decide. An equal name is accepted too, because the database can list
-- several creatures of one name. Part of a name only counts without an ID.
function pfDatabase:ObjectiveMatchesTarget(objective, target)
  local kind = target.originKind or target.targetKind
  local id, title
  if kind == "I" then
    id, title = target.originID, target.itemTitle
  elseif kind == target.targetKind then
    id, title = target.originID or target.targetID, target.title
  else
    return false
  end

  if objective.id then
    if objective.kind ~= kind then return false end
    if objective.id == id then return true end
  end
  if not title or title == "" then return false end
  local name = gsub(gsub(objective.name, " slain$", ""), " killed$", "")
  if name == title then return true end
  return not objective.id and strfind(objective.name, title, 1, true) and true or false
end

-- Small public snapshot used by the optional HDB active-quest adapter. The
-- standard SearchQuestID path retains its reusable table and hot-path logic.
function pfDatabase:GetQuestObjectiveStates(qlogid, identity)
  local states = { U = {}, O = {}, I = {} }
  local _, _, _, _, _, complete = compat.GetQuestLogTitle(qlogid)
  local objectives = GetNumQuestLeaderBoards(qlogid) or 0
  local knownObjectiveFree = identity and identity.hasObjectives == false or false
  local quest = identity and identity.id and pfDB["quests"]["data"][identity.id]
  if quest and identity.hasObjectives == nil then
    knownObjectiveFree = true
    for _, entries in pairs(quest["obj"] or {}) do
      if type(entries) == "table" and next(entries) then
        knownObjectiveFree = false
        break
      end
    end
  end
  if identity and pfDB.quests.requireClientCompletion
      and pfDB.quests.requireClientCompletion[identity.id] then knownObjectiveFree = false end
  if knownObjectiveFree then return states, true end
  -- Turtle can return -1, or briefly report the row complete, while live
  -- objectives remain unfinished. Objective rows are authoritative whenever
  -- present. Only objective-free talk/report quests use the row flag.
  if objectives == 0 then
    return states, complete == 1 or complete == true
  end
  local allDone = true
  for index = 1, objectives do
    local text, kind, done = compat.GetQuestLogLeaderBoard(index, qlogid)
    local objectiveID, objectiveKind = GetQuestLogLeaderBoardID(index, qlogid)
    kind = objectiveKind or kind
    text, kind, done = self:NormalizeQuestItemObjective(identity and identity.id, text, kind, done, objectiveID)
    local objectiveDone = done and true or false
    local talk = identity and pfDB.quests.talkObjectives and pfDB.quests.talkObjectives[identity.id]
    for unitID, row in pairs(talk or {}) do
      if row == index then states.U[unitID] = objectiveDone and "DONE" or "PROG" end
    end
    if kind == "monster" or kind == "object" then
      local name, current, needed = pfUI.api.cmatch(text, kind == "object" and QUEST_OBJECTS_FOUND or QUEST_MONSTERS_KILLED)
      current, needed = tonumber(current), tonumber(needed)
      local state = ((current and needed and current + 0 >= needed + 0) or done) and "DONE" or "PROG"
      objectiveDone = state == "DONE"
      local matched
      if objectiveID then
        local originKind = kind == "object" and "O" or "U"
        states[originKind][objectiveID] = state
        matched = identity and identity.targets and identity.targets[originKind]
          and identity.targets[originKind][objectiveID]
      end
      -- The database can list further creatures of the same name
      if name then
        for pinIndex = 1, table.getn(identity and identity.pins or {}) do
          local pin = identity.pins[pinIndex]
          local originKind = pin.originKind or pin.targetKind
          local originID = pin.originID or pin.targetID
          if (originKind == "U" or originKind == "O") and pin.title == name and originID then
            -- another objective may already have set this one by its ID
            states[originKind][originID] = originID == objectiveID and state or states[originKind][originID] or state
            matched = true
          end
        end
        if not matched then
          for id in pairs(pfDatabase:GetIDByName(name, "units")) do states.U[id] = state end
          for id in pairs(pfDatabase:GetIDByName(name, "objects")) do states.O[id] = state end
        end
      end
    elseif kind == "item" then
      local name, current, needed = pfUI.api.cmatch(text, QUEST_OBJECTS_FOUND)
      objectiveDone = ((current and needed and current + 0 >= needed + 0) or done) and true or false
      if name then
        local matched
        local itemIDs = {}
        local knownID = identity and identity.itemIDsByName and identity.itemIDsByName[name]
        if objectiveID then itemIDs[objectiveID], matched = true, true end
        if knownID then itemIDs[knownID], matched = true, true end
        if not matched then
        for pinIndex = 1, table.getn(identity and identity.pins or {}) do
          local pin = identity.pins[pinIndex]
          if pin.originKind == "I" and pin.itemTitle == name and pin.originID then
            itemIDs[pin.originID] = true
            matched = true
          end
        end
        end
        if not matched then itemIDs = pfDatabase:GetIDByName(name, "items") end
        for id in pairs(itemIDs) do
          local carried = CountCarriedItem(id)
          local state = ((needed and carried >= needed + 0)
            or (current and needed and current + 0 >= needed + 0) or done) and "DONE" or "PROG"
          states.I[id] = state
          if state == "DONE" then objectiveDone = true end
        end
      end
    end
    if not objectiveDone then allDone = false end
  end
  return states, allDone and true or false
end

-- Pre-defined vertex color tables (avoid creating new tables each quest)
local VERTEX_BLACK = { 0, 0, 0 }
local VERTEX_RED = { 1, 0.6, 0.6 }
local VERTEX_WHITE = { 1, 1, 1 }
local VERTEX_BLUE = { 0.2, 0.8, 1 }

-- factionMap for GetRaceMaskByID (avoid recreation per call)
local factionMap = { ["A"] = 77, ["H"] = 178, ["AH"] = 255, ["HA"] = 255 }

local bitraces = {
  [1] = "Human",
  [2] = "Orc",
  [4] = "Dwarf",
  [8] = "NightElf",
  [16] = "Scourge",
  [32] = "Tauren",
  [64] = "Gnome",
  [128] = "Troll",
}

-- append with playable races by expansion
if pfQuestCompat.client > 11200 then
  bitraces[512] = "BloodElf"
  bitraces[1024] = "Draenei"
end

-- make it public for extensions
pfDB.bitraces = bitraces

local bitclasses = {
  [1] = "WARRIOR",
  [2] = "PALADIN",
  [4] = "HUNTER",
  [8] = "ROGUE",
  [16] = "PRIEST",
  [32] = "DEATHKNIGHT",
  [64] = "SHAMAN",
  [128] = "MAGE",
  [256] = "WARLOCK",
  [1024] = "DRUID",
}

-- make it public for extensions
pfDB.bitclasses = bitclasses

function pfDatabase:IsFriendly(id)
  if id and units[id] and units[id].fac then
    local faction = string.lower(UnitFactionGroup("player") or "")
    faction = faction == "horde" and "H" or faction == "alliance" and "A" or "UNKNOWN"

    if string.find(units[id].fac, faction) then
      return true
    end
  end

  return false
end

function pfDatabase:BuildQuestDescription(meta)
  if not meta.title or not meta.quest or not meta.QTYPE then
    return meta.description
  end

  if meta.QTYPE == "NPC_START" then
    return string.format(
      pfQuest_Loc["Speak with |cff33ffcc%s|r to obtain |cffffcc00[!]|cff33ffcc %s|r"],
      (meta.spawn or UNKNOWN),
      (meta.quest or UNKNOWN)
    )
  elseif meta.QTYPE == "OBJECT_START" then
    return string.format(
      pfQuest_Loc["Interact with |cff33ffcc%s|r to obtain |cffffcc00[!]|cff33ffcc %s|r"],
      (meta.spawn or UNKNOWN),
      (meta.quest or UNKNOWN)
    )
  elseif meta.QTYPE == "NPC_END" then
    return string.format(
      pfQuest_Loc["Speak with |cff33ffcc%s|r to complete |cffffcc00[?]|cff33ffcc %s|r"],
      (meta.spawn or UNKNOWN),
      (meta.quest or UNKNOWN)
    )
  elseif meta.QTYPE == "OBJECT_END" then
    return string.format(
      pfQuest_Loc["Interact with |cff33ffcc%s|r to complete |cffffcc00[?]|cff33ffcc %s|r"],
      (meta.spawn or UNKNOWN),
      (meta.quest or UNKNOWN)
    )
  elseif meta.QTYPE == "UNIT_OBJECTIVE" then
    local talk = pfDB.quests.talkObjectives and pfDB.quests.talkObjectives[meta.questid]
    if talk and talk[meta.spawnid] then
      return string.format(pfQuest_Loc["Talk to |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
    end
    local playerFaction = UnitFactionGroup("player")
    local factionCode = playerFaction == "Alliance" and "A" or playerFaction == "Horde" and "H"
    local friendly = meta.spawnfaction and factionCode and string.find(meta.spawnfaction, factionCode)
    if friendly or pfDatabase:IsFriendly(meta.spawnid) then
      return string.format(pfQuest_Loc["Talk to |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
    else
      return string.format(pfQuest_Loc["Kill |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
    end
  elseif meta.QTYPE == "UNIT_OBJECTIVE_ITEMREQ" then
    return string.format(
      pfQuest_Loc["Use |cff33ffcc%s|r on |cff33ffcc%s|r"],
      (meta.itemreq or UNKNOWN),
      (meta.spawn or UNKNOWN)
    )
  elseif meta.QTYPE == "OBJECT_OBJECTIVE" then
    return string.format(pfQuest_Loc["Interact with |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
  elseif meta.QTYPE == "OBJECT_OBJECTIVE_ITEMREQ" then
    return string.format(
      pfQuest_Loc["Use |cff33ffcc%s|r at |cff33ffcc%s|r"],
      (meta.itemreq or UNKNOWN),
      (meta.spawn or UNKNOWN)
    )
  elseif meta.QTYPE == "ITEM_OBJECTIVE_LOOT" then
    return string.format(
      pfQuest_Loc["Loot |cff33ffcc[%s]|r from |cff33ffcc%s|r"],
      (meta.item or UNKNOWN),
      (meta.spawn or UNKNOWN)
    )
  elseif meta.QTYPE == "ITEM_OBJECTIVE_USE" then
    return string.format(
      pfQuest_Loc["Loot and/or Use |cff33ffcc[%s]|r from |cff33ffcc%s|r"],
      (meta.item or UNKNOWN),
      (meta.spawn or UNKNOWN)
    )
  elseif meta.QTYPE == "AREATRIGGER_OBJECTIVE" then
    return string.format(pfQuest_Loc["Explore |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
  elseif meta.QTYPE == "ZONE_OBJECTIVE" then
    return string.format(pfQuest_Loc["Use Quest Item at |cff33ffcc%s|r"], (meta.spawn or UNKNOWN))
  end
end

-- ShowExtendedTooltip
-- Draws quest informations into a tooltip
local MAX_TOOLTIP_DESCRIPTION = 500
local function GetTooltipDescription(text)
  local formatted = pfDatabase:FormatQuestText(text)
  if strlen(formatted) <= MAX_TOOLTIP_DESCRIPTION then
    return formatted
  end

  -- Extended descriptions are useful context, but a few custom quests contain
  -- several full paragraphs. Keep tooltips readable without hiding objectives.
  return strsub(formatted, 1, MAX_TOOLTIP_DESCRIPTION) .. "..."
end

function pfDatabase:ShowExtendedTooltip(id, tooltip, parent, anchor, offx, offy)
  local tooltip = tooltip or GameTooltip
  local parent = parent or this
  local anchor = anchor or "ANCHOR_LEFT"

  tooltip:SetOwner(parent, anchor, offx, offy)

  local locales = pfDB["quests"]["loc"][id]
  local data = pfDB["quests"]["data"][id]

  if locales then
    tooltip:SetText((locales["T"] or UNKNOWN), 0.3, 1, 0.8)
    tooltip:AddLine(" ")
  else
    tooltip:SetText(UNKNOWN, 0.3, 1, 0.8)
  end

  if data then
    -- scan for active quests
    local queststate = pfQuest_history[id] and 2 or 0
    queststate = pfQuest.questlog[id] and 1 or queststate

    if queststate == 0 then
      tooltip:AddLine(pfQuest_Loc["You don't have this quest."] .. "\n\n", 1, 0.5, 0.5)
    elseif queststate == 1 then
      tooltip:AddLine(pfQuest_Loc["You are on this quest."] .. "\n\n", 1, 1, 0.5)
    elseif queststate == 2 then
      tooltip:AddLine(pfQuest_Loc["You already did this quest."] .. "\n\n", 0.5, 1, 0.5)
    end

    -- quest start
    if data["start"] then
      for key, db in pairs({ ["U"] = "units", ["O"] = "objects", ["I"] = "items" }) do
        if data["start"][key] then
          local entries = ""
          for _, id in pairs(data["start"][key]) do
            entries = entries .. (entries == "" and "" or ", ") .. (pfDB[db]["loc"][id] or UNKNOWN)
          end

          tooltip:AddDoubleLine(pfQuest_Loc["Quest Start"] .. ":", entries, 1, 1, 1, 1, 1, 0.8)
        end
      end
    end

    -- quest end
    if data["end"] then
      for key, db in pairs({ ["U"] = "units", ["O"] = "objects" }) do
        if data["end"][key] then
          local entries = ""
          for _, id in ipairs(data["end"][key]) do
            entries = entries .. (entries == "" and "" or ", ") .. (pfDB[db]["loc"][id] or UNKNOWN)
          end

          tooltip:AddDoubleLine(pfQuest_Loc["Quest End"] .. ":", entries, 1, 1, 1, 1, 1, 0.8)
        end
      end
    end
  end

  if locales then
    -- obectives
    if locales["O"] and locales["O"] ~= "" then
      tooltip:AddLine(" ")
      tooltip:AddLine(pfDatabase:FormatQuestText(locales["O"]), 1, 1, 1, true)
    end

    -- details
    if locales["D"] and locales["D"] ~= "" then
      tooltip:AddLine(" ")
      tooltip:AddLine(GetTooltipDescription(locales["D"]), 0.6, 0.6, 0.6, true)
    end
  end

  -- add levels
  if data then
    if data["lvl"] or data["min"] then
      tooltip:AddLine(" ")
    end
    if data["lvl"] then
      local questlevel = tonumber(data["lvl"])
      local color = pfQuestCompat.GetDifficultyColor(questlevel)
      tooltip:AddLine("|cffffffff" .. pfQuest_Loc["Quest Level"] .. ": |r" .. questlevel, color.r, color.g, color.b)
    end
    if data["min"] then
      local questlevel = tonumber(data["min"])
      local color = pfQuestCompat.GetDifficultyColor(questlevel)
      tooltip:AddLine("|cffffffff" .. pfQuest_Loc["Required Level"] .. ": |r" .. questlevel, color.r, color.g, color.b)
    end
  end

  tooltip:Show()
end

-- GetPlayerSkill
-- Returns false if the player doesn't have the required skill, or their rank if they do
function pfDatabase:GetPlayerSkill(skill)
  if not professions[skill] then
    return false
  end

  -- professions is keyed by the client's own skill line IDs
  return C_SpellBook.GetSkillLineRank(skill) or false
end

-- GetBitByRace
-- Returns bit of the current race
function pfDatabase:GetBitByRace(model)
  -- Turtle WoW's High Elf client token is not part of the original 1.12
  -- race list.  It uses the same bit as the Turtle database's High Elf
  -- quest entries (512); without this, High-Elf-only starter quests are
  -- treated as unavailable and their map pins are filtered out.
  if model == "HighElf" or model == "High Elf" then
    return 512
  end
  if model == "Goblin" then
    return 256
  end

  -- scan for regular bitmasks
  for bit, v in pairs(bitraces) do
    if model == v then
      return bit
    end
  end

  -- return alliance/horde racemask as fallback for unknown races
  return UnitFactionGroup("player") == "Alliance" and 77 or 178
end

-- GetBitByClass
-- Returns bit of the current class
function pfDatabase:GetBitByClass(class)
  for bit, v in pairs(bitclasses) do
    if class == v then
      return bit
    end
  end
end

-- GetHexDifficultyColor
-- Returns a string with the difficulty color of the given level
function pfDatabase:GetHexDifficultyColor(level, force)
  if force and UnitLevel("player") < level then
    return "|cffff5555"
  else
    local c = pfQuestCompat.GetDifficultyColor(level)
    return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255)
  end
end

-- GetRaceMaskByID
function pfDatabase:GetRaceMaskByID(id, db)
  -- Uses module-level factionMap: A=77, H=178, AH/HA=255
  local raceMask = 0

  if db == "quests" then
    raceMask = quests[id]["race"] or raceMask

    if quests[id]["start"] then
      local questStartRaceMask = 0

      -- get quest starter faction
      if quests[id]["start"]["U"] then
        for _, startUnitId in ipairs(quests[id]["start"]["U"]) do
          if units[startUnitId] and units[startUnitId]["fac"] and factionMap[units[startUnitId]["fac"]] then
            questStartRaceMask = bit.bor(factionMap[units[startUnitId]["fac"]])
          end
        end
      end

      -- get quest object starter faction
      if quests[id]["start"]["O"] then
        for _, startObjectId in ipairs(quests[id]["start"]["O"]) do
          if objects[startObjectId] and objects[startObjectId]["fac"] and factionMap[objects[startObjectId]["fac"]] then
            questStartRaceMask = bit.bor(factionMap[objects[startObjectId]["fac"]])
          end
        end
      end

      -- apply starter faction as racemask
      if raceMask == 0 and questStartRaceMask > 0 and questStartRaceMask ~= raceMask then
        raceMask = questStartRaceMask
      end
    end
  elseif pfDB[db] and pfDB[db]["data"] and pfDB[db]["data"]["fac"] then
    raceMask = factionMap[pfDB[db]["data"]["fac"]]
  end

  return raceMask
end

-- GetIDByName
-- Scans localization tables for matching IDs
-- Returns table with all IDs
function pfDatabase:GetIDByName(name, db, partial)
  if not pfDB[db] then
    return nil
  end
  local ret = {}

  for id, loc in pairs(pfDB[db]["loc"]) do
    if db == "quests" then
      loc = loc["T"]
    end

    if loc and name then
      if partial == true and strfind(strlower(loc), strlower(name), 1, true) then
        ret[id] = loc
      elseif partial == "LOWER" and strlower(loc) == strlower(name) then
        ret[id] = loc
      elseif loc == name then
        ret[id] = loc
      end
    end
  end
  return ret
end

-- GetBestMap
-- Scans a map table for all spawns
-- Returns the map with most spawns
function pfDatabase:GetBestMap(maps)
  local bestmap, bestscore = nil, 0

  -- calculate best map results
  for map, count in pairs(maps or {}) do
    local preferOutdoor = count == bestscore and pfMap and pfMap.IsZoneMapID
      and pfMap:IsZoneMapID(map) and (not bestmap or not pfMap:IsZoneMapID(bestmap))
    if count > bestscore or (count == 0 and bestscore == 0) or preferOutdoor then
      bestscore = count
      bestmap = map
    end
  end

  return bestmap or nil, bestscore or nil
end

-- SearchAreaTriggerID
-- Scans for all mobs with a specified ID
-- Adds map nodes for each and returns its map table
function pfDatabase:SearchAreaTriggerID(id, meta, maps, prio)
  if not areatrigger[id] or not areatrigger[id]["coords"] then
    return maps
  end

  local maps = maps or {}
  local prio = prio or 1

  for _, data in pairs(areatrigger[id]["coords"]) do
    local x, y, zone = unpack(data)

    if zone and zone > 0 then
      -- add all gathered data
      meta = meta or {}
      meta["spawn"] = pfQuest_Loc["Exploration Mark"]
      meta["spawnid"] = id
      meta["item"] = nil

      meta["title"] = meta["quest"] or meta["item"] or meta["spawn"]
      meta["zone"] = zone
      meta["x"] = x
      meta["y"] = y

      meta["level"] = pfQuest_Loc["N/A"]
      meta["spawntype"] = pfQuest_Loc["Trigger"]
      meta["respawn"] = pfQuest_Loc["N/A"]

      maps[zone] = maps[zone] and maps[zone] + prio or prio
      pfMap:AddNode(meta)
    end
  end

  return maps
end

-- SearchMobID
-- Scans for all mobs with a specified ID
-- Adds map nodes for each and returns its map table
function pfDatabase:SearchMobID(id, meta, maps, prio)
  if not units[id] or not units[id]["coords"] then
    return maps
  end

  local maps = maps or {}
  local prio = prio or 1
  meta = meta or {}

  -- hoist invariant fields outside the coord loop; these are the same for
  -- every spawn point of this mob so there is no need to set them per-coord
  meta["spawn"] = pfDB.units.loc[id]
  meta["spawnid"] = id
  meta["title"] = meta["quest"] or meta["item"] or meta["spawn"]
  meta["level"] = units[id]["lvl"] or UNKNOWN
  meta["spawntype"] = pfQuest_Loc["Unit"]
  -- description only depends on the above invariant fields + QTYPE/quest/item
  -- compute once here; AddNode will skip its own BuildQuestDescription call
  meta["description"] = pfDatabase:BuildQuestDescription(meta)

  for _, data in pairs(units[id]["coords"]) do
    local x, y, zone, respawn = unpack(data)

    if zone > 0 then
      meta["zone"] = zone
      meta["x"] = x
      meta["y"] = y
      -- Summoned creatures can have a location without a respawn timer.
      meta["respawn"] = respawn and respawn > 0 and SecondsToTime(respawn) or pfQuest_Loc["N/A"]

      maps[zone] = maps[zone] and maps[zone] + prio or prio
      pfMap:AddNode(meta)
    end
  end

  return maps
end

-- Search MetaRelation
-- Scans for all entries within the specified meta name
-- Adds map nodes for each and returns its map table
-- query = { relation-name, relation-min, relation-max }
local alias = {
  ["flightmaster"] = "flight",
  ["taxi"] = "flight",
  ["flights"] = "flight",
  ["raremobs"] = "rares",
}

local skill = {
  ["herbs"] = true,
  ["mines"] = true,
  ["rares"] = true,
  ["chests"] = true,
}
pfDatabase.metaSkillRelations = skill
pfDatabase.metaAutoSkills = pfDatabase.metaAutoSkills or { mines = 186, herbs = 182 }

function pfDatabase:SearchMetaRelation(query, meta, show)
  local maps = {}

  -- abort on invalid queries
  if not query.name then
    return
  end

  -- convert track name aliases
  local track = alias[query.name] or query.name

  if pfDB["meta"] and pfDB["meta"][track] then
    -- check which faction should be searched
    local faction = query.faction and string.lower(query.faction)
      or (UnitFactionGroup("player") and string.lower(UnitFactionGroup("player")))
    faction = faction == "horde" and "H" or faction == "alliance" and "A" or ""

    -- iterate over all tracking entries
    for entry, value in pairs(pfDB["meta"][track]) do
      if skill[track] and tonumber(query.min) and tonumber(value) < tonumber(query.min) then
        -- required skill is lower than the queried one
      elseif skill[track] and tonumber(query.max) and tonumber(value) > tonumber(query.max) then
        -- required skill is lower than the queried one
      elseif not skill[track] and not string.find(value, faction) then
        -- faction is different from the queried one
      else
        local prev_icon = meta.icon
        local prev_level = meta.level
        local object = pfDB["objects"]["loc"][math.abs(entry)]
        local unit = pfDB["units"]["loc"][entry]

        -- set node as tracking result
        meta.tracking = true
        local skillCaption = pfDatabase.metaSkillCaptions and pfDatabase.metaSkillCaptions[track]
        if skillCaption then
          meta.level = string.format("%s [%s]", value, skillCaption)
        end

        -- handle custom tracking icons
        if pfQuest_config.trackingicons == "0" then
          meta.icon = nil
        elseif entry < 0 and object and pfDatabase.icons[object] then
          meta.icon = pfDatabase.icons[object]
        elseif entry > 0 and unit and pfDatabase.icons[unit] then
          meta.icon = pfDatabase.icons[unit]
        end

        -- set custom fade range for skill-trackables
        if meta.icon and skill[track] then
          meta.fade_range = 85
        elseif meta.icon then
          meta.fade_range = 10
        else
          meta.fade_range = nil
        end

        if entry < 0 then
          pfDatabase:SearchObjectID(math.abs(entry), meta, maps)
        else
          pfDatabase:SearchMobID(entry, meta, maps)
        end

        -- reset meta table
        meta.icon = prev_icon
        meta.level = prev_level
        meta.tracking = false
      end
    end
  end

  return maps
end

-- Search TrackMeta
-- Scans for all entries within the specified list
-- Adds map nodes for each, saves it to the persistent
-- tracking variable per character and returns a map table
function pfDatabase:TrackMeta(list, state)
  local list = alias[list] and alias[list] or list
  local identifier = "TRACK_" .. string.upper(list)

  local meta = {
    ["addon"] = identifier,
    ["icon"] = (pfDatabase.metaTrackingIcons and pfDatabase.metaTrackingIcons[list])
      or (pfQuestConfig.path .. "\\img\\tracking\\" .. list),
  }

  local query = {
    name = list,
  }

  local maps = nil

  -- Cancel native deliveries and partial batches before deleting old nodes.
  if pfDatabase.CancelHDBTracking then pfDatabase:CancelHDBTracking(identifier) end
  -- hide previous tracks
  pfQuest_track[list] = nil
  pfMap:DeleteNode(identifier)
  pfMap:UpdateNodes()

  -- break here if nothing should be tracked
  if not state then
    return
  end

  -- add extended state values to query
  -- this is used for min/max values
  if type(state) == "table" then
    for k, v in pairs(state) do
      query[k] = v
    end
  end

  -- Save first; native tracking renders asynchronously but preserves the same
  -- persistent state and falls back to Lua whenever HearthDB cannot answer.
  pfQuest_track[list] = { query, meta }
  if type(pfDatabase.SearchMetaRelationHDB) == "function" then
    local accepted = pfDatabase:SearchMetaRelationHDB(query, meta, function(nativeMaps, err)
      if err or not nativeMaps then
        local fallback = pfDatabase:SearchMetaRelation(query, meta)
        if not fallback then pfQuest_track[list] = nil end
      end
    end)
    if accepted then return {} end
  end
  local maps = pfDatabase:SearchMetaRelation(query, meta)
  if not maps then pfQuest_track[list] = nil end
  return maps
end

-- SearchMob
-- Scans for all mobs with a specified name
-- Adds map nodes for each and returns its map table
function pfDatabase:SearchMob(mob, meta, partial)
  local maps = {}

  for id in pairs(pfDatabase:GetIDByName(mob, "units", partial)) do
    if units[id] and units[id]["coords"] then
      maps = pfDatabase:SearchMobID(id, meta, maps)
    end
  end

  return maps
end

-- SearchZoneID
-- Scans for all zones with a specific ID
-- Add nodes to the center of that location
function pfDatabase:SearchZoneID(id, meta, maps, prio)
  if not zones[id] then
    return maps
  end

  local maps = maps or {}
  local prio = prio or 1

  local zone, width, height, x, y, ex, ey = unpack(zones[id])

  if zone > 0 then
    maps[zone] = maps[zone] and maps[zone] + prio or prio

    meta = meta or {}
    meta["spawn"] = pfDB.zones.loc[id] or UNKNOWN
    meta["spawnid"] = id

    meta["title"] = meta["quest"] or meta["item"] or meta["spawn"]
    meta["zone"] = zone
    meta["level"] = "N/A"
    meta["spawntype"] = pfQuest_Loc["Area/Zone"]
    meta["respawn"] = "N/A"
    meta["x"] = x
    meta["y"] = y

    pfMap:AddNode(meta)
    return maps
  end

  return maps
end

function pfDatabase:SearchObjectSkill(id)
  if not id or not tonumber(id) then
    return
  end
  local skill, caption = nil, nil

  if pfDB["meta"]["herbs"][-id] then
    skill = pfDB["meta"]["herbs"][-id]
    caption = pfQuest_Loc["Herbalism"]
  elseif pfDB["meta"]["mines"][-id] then
    skill = pfDB["meta"]["mines"][-id]
    caption = pfQuest_Loc["Mining"]
  end

  return skill, caption
end

-- Scans for all objects with a specified ID
-- Adds map nodes for each and returns its map table
function pfDatabase:SearchObjectID(id, meta, maps, prio)
  if not objects[id] or not objects[id]["coords"] then
    return maps
  end

  local skill, caption = pfDatabase:SearchObjectSkill(id)
  local maps = maps or {}
  local prio = prio or 1
  meta = meta or {}

  -- hoist invariant fields outside the coord loop
  meta["spawn"] = pfDB.objects.loc[id]
  meta["spawnid"] = id
  meta["title"] = meta["quest"] or meta["item"] or meta["spawn"]
  meta["level"] = skill and string.format("%s [%s]", skill, caption) or meta["level"]
  meta["spawntype"] = pfQuest_Loc["Object"]
  -- description only depends on invariant fields; compute once
  meta["description"] = pfDatabase:BuildQuestDescription(meta)

  for _, data in pairs(objects[id]["coords"]) do
    local x, y, zone, respawn = unpack(data)

    if zone > 0 then
      meta["zone"] = zone
      meta["x"] = x
      meta["y"] = y
      meta["respawn"] = respawn and respawn > 0 and SecondsToTime(respawn) or pfQuest_Loc["N/A"]

      maps[zone] = maps[zone] and maps[zone] + prio or prio
      pfMap:AddNode(meta)
    end
  end

  return maps
end

-- SearchObject
-- Scans for all objects with a specified name
-- Adds map nodes for each and returns its map table
function pfDatabase:SearchObject(obj, meta, partial)
  local maps = {}

  for id in pairs(pfDatabase:GetIDByName(obj, "objects", partial)) do
    if objects[id] and objects[id]["coords"] then
      maps = pfDatabase:SearchObjectID(id, meta, maps)
    end
  end

  return maps
end

-- SearchItemID
-- Scans for all items with a specified ID
-- Adds map nodes for each drop and vendor
-- Returns its map table
function pfDatabase:SearchItemID(id, meta, maps, allowedTypes)
  if not items[id] then
    return maps
  end

  local maps = maps or {}
  local meta = meta or {}

  meta["itemid"] = id
  meta["item"] = pfDB.items.loc[id]

  local minChance = tonumber(pfQuest_config.mindropchance)
  if not minChance then
    minChance = 0
  end

  -- search unit drops
  if items[id]["U"] and ((not allowedTypes) or allowedTypes["U"]) then
    for unit, chance in pairs(items[id]["U"]) do
      if chance >= minChance then
        meta["texture"] = nil
        meta["droprate"] = chance
        meta["sellcount"] = nil
        maps = pfDatabase:SearchMobID(unit, meta, maps)
      end
    end
  end

  -- search object loot (veins, chests, ..)
  if items[id]["O"] and ((not allowedTypes) or allowedTypes["O"]) then
    for object, chance in pairs(items[id]["O"]) do
      if chance >= minChance and chance > 0 then
        meta["texture"] = nil
        meta["droprate"] = chance
        meta["sellcount"] = nil
        maps = pfDatabase:SearchObjectID(object, meta, maps)
      end
    end
  end

  -- search reference loot (objects, creatures)
  if items[id]["R"] then
    for ref, chance in pairs(items[id]["R"]) do
      if chance >= minChance and refloot[ref] then
        -- ref creatures
        if refloot[ref]["U"] and ((not allowedTypes) or allowedTypes["U"]) then
          for unit in pairs(refloot[ref]["U"]) do
            meta["texture"] = nil
            meta["droprate"] = chance
            meta["sellcount"] = nil
            maps = pfDatabase:SearchMobID(unit, meta, maps)
          end
        end

        -- ref objects
        if refloot[ref]["O"] and ((not allowedTypes) or allowedTypes["O"]) then
          for object in pairs(refloot[ref]["O"]) do
            meta["texture"] = nil
            meta["droprate"] = chance
            meta["sellcount"] = nil
            maps = pfDatabase:SearchObjectID(object, meta, maps)
          end
        end
      end
    end
  end

  -- search vendor goods
  if items[id]["V"] and ((not allowedTypes) or allowedTypes["V"]) then
    for unit, chance in pairs(items[id]["V"]) do
      meta["texture"] = pfQuestConfig.path .. "\\img\\icon_vendor"
      meta["droprate"] = nil
      meta["sellcount"] = chance
      maps = pfDatabase:SearchMobID(unit, meta, maps)
    end
  end

  return maps
end

-- SearchItem
-- Scans for all items with a specified name
-- Adds map nodes for each drop and vendor
-- Returns its map table
function pfDatabase:SearchItem(item, meta, partial)
  local maps = {}
  local bestmap, bestscore = nil, 0

  for id in pairs(pfDatabase:GetIDByName(item, "items", partial)) do
    maps = pfDatabase:SearchItemID(id, meta, maps)
  end

  return maps
end

-- SearchVendor
-- Scans for all items with a specified name
-- Adds map nodes for each vendor
-- Returns its map table
function pfDatabase:SearchVendor(item, meta, partial)
  local maps = {}
  local meta = meta or {}
  local bestmap, bestscore = nil, 0

  for id in pairs(pfDatabase:GetIDByName(item, "items", partial)) do
    meta["itemid"] = id
    meta["item"] = pfDB.items.loc[id]

    -- search vendor goods
    if items[id] and items[id]["V"] then
      for unit, chance in pairs(items[id]["V"]) do
        meta["texture"] = pfQuestConfig.path .. "\\img\\icon_vendor"
        meta["droprate"] = nil
        meta["sellcount"] = chance
        maps = pfDatabase:SearchMobID(unit, meta, maps)
      end
    end
  end

  return maps
end

-- SearchQuestID
-- Scans for all quests with a specified ID
-- Adds map nodes for each objective and involved units
-- Returns its map table
function pfDatabase:SearchQuestID(id, meta, maps)
  if not quests[id] then
    return
  end
  local maps = maps or {}
  local meta = meta or {}

  meta["questid"] = id
  meta["quest"] = pfDB.quests.loc[id] and pfDB.quests.loc[id].T
  meta["qlvl"] = quests[id]["lvl"]
  meta["qmin"] = quests[id]["min"]

  -- clear previous unified quest nodes
  if meta.quest then
    pfMap.unifiedcache[meta.quest] = {}
  end

  if pfQuest_config["currentquestgivers"] == "1" then
    -- search quest-starter
    if quests[id]["start"] and not meta["qlogid"] then
      -- units
      if quests[id]["start"]["U"] then
        for _, unit in pairs(quests[id]["start"]["U"]) do
          meta = meta or {}
          meta["QTYPE"] = "NPC_START"
          meta["layer"] = meta["layer"] or 4
          meta["texture"] = pfQuestConfig.path .. "\\img\\available_c"
          maps = pfDatabase:SearchMobID(unit, meta, maps, 0)
        end
      end

      -- objects
      if quests[id]["start"]["O"] then
        for _, object in pairs(quests[id]["start"]["O"]) do
          meta = meta or {}
          meta["QTYPE"] = "OBJECT_START"
          meta["texture"] = pfQuestConfig.path .. "\\img\\available_c"
          maps = pfDatabase:SearchObjectID(object, meta, maps, 0)
        end
      end
    end

    -- search quest-ender
    if quests[id]["end"] then
      -- compute complete state once, outside both ender loops
      local ender_texture
      if meta["qlogid"] then
        -- A quest-log slot can briefly have no objective rows while the game
        -- reindexes it after a turn-in, so do not infer completion from the
        -- live objective count alone. Static quests with no objective table
        -- are genuine talk/report quests and are ready as soon as accepted.
        local _, _, _, _, _, complete = compat.GetQuestLogTitle(meta["qlogid"])
        local ready = complete == true or complete == 1 or (not quests[id]["obj"]
          and not (pfDB.quests.requireClientCompletion and pfDB.quests.requireClientCompletion[id]))
        ender_texture = ready and pfQuestConfig.path .. "\\img\\complete_c"
          or pfQuestConfig.path .. "\\img\\complete"
      else
        ender_texture = pfQuestConfig.path .. "\\img\\complete_c"
      end

      -- units
      if quests[id]["end"]["U"] then
        for _, unit in pairs(quests[id]["end"]["U"]) do
          meta["texture"] = ender_texture
          meta["QTYPE"] = "NPC_END"
          maps = pfDatabase:SearchMobID(unit, meta, maps, 0)
        end
      end

      -- objects
      if quests[id]["end"]["O"] then
        for _, object in pairs(quests[id]["end"]["O"]) do
          meta["texture"] = ender_texture
          meta["QTYPE"] = "OBJECT_END"
          maps = pfDatabase:SearchObjectID(object, meta, maps, 0)
        end
      end
    end
  end

  -- Clear and reuse the module-level parse_obj table
  clear_parse_obj()

  -- If QuestLogID is given, scan and add all finished objectives to blacklist
  if meta["qlogid"] then
    local objectives = GetNumQuestLeaderBoards(meta["qlogid"])
    local _, _, _, _, _, complete = compat.GetQuestLogTitle(meta["qlogid"])
    if complete then
      return maps
    end

    if objectives then
      for i = 1, objectives, 1 do
        local text, type, done = compat.GetQuestLogLeaderBoard(i, meta["qlogid"])

        local talk = pfDB.quests.talkObjectives and pfDB.quests.talkObjectives[id]
        for unitID, row in pairs(talk or {}) do
          if row == i then parse_obj.U[unitID] = done and "DONE" or "PROG" end
        end

        -- spawn data
        if type == "monster" then
          local monsterName, objNum, objNeeded = pfUI.api.cmatch(text, QUEST_MONSTERS_KILLED)
          for id in pairs(pfDatabase:GetIDByName(monsterName, "units")) do
            parse_obj["U"][id] = (objNum + 0 >= objNeeded + 0 or done) and "DONE" or "PROG"
          end

          for id in pairs(pfDatabase:GetIDByName(monsterName, "objects")) do
            parse_obj["O"][id] = (objNum + 0 >= objNeeded + 0 or done) and "DONE" or "PROG"
          end
        end

        -- item data
        if type == "item" then
          local itemName, objNum, objNeeded = pfUI.api.cmatch(text, QUEST_OBJECTS_FOUND)
          for id in pairs(pfDatabase:GetIDByName(itemName, "items")) do
            parse_obj["I"][id] = (objNum + 0 >= objNeeded + 0 or done) and "DONE" or "PROG"
          end
        end
      end
    end
  end

  -- search quest-objectives
  if quests[id]["obj"] then
    local skip_objects
    local skip_creatures

    -- item requirements
    if quests[id]["obj"]["IR"] then
      local requirement

      for _, item in pairs(quests[id]["obj"]["IR"]) do
        if itemreq[item] then
          requirement = pfDB["items"]["loc"][item] or UNKNOWN

          for object, spell in pairs(itemreq[item]) do
            if object < 0 then
              -- gameobject
              meta["texture"] = nil
              meta["layer"] = 2
              meta["QTYPE"] = "OBJECT_OBJECTIVE_ITEMREQ"
              meta.itemreq = requirement

              skip_objects = skip_objects or {}
              skip_objects[math.abs(object)] = true

              pfDatabase:TrackQuestItemDependency(item, id)
              if pfDatabase:HasQuestItem(item) then
                maps = pfDatabase:SearchObjectID(math.abs(object), meta, maps)
              end
            elseif object > 0 then
              -- creature
              meta["texture"] = nil
              meta["layer"] = 2
              meta["QTYPE"] = "UNIT_OBJECTIVE_ITEMREQ"
              meta.itemreq = requirement

              skip_creatures = skip_creatures or {}
              skip_creatures[math.abs(object)] = true

              pfDatabase:TrackQuestItemDependency(item, id)
              if pfDatabase:HasQuestItem(item) then
                maps = pfDatabase:SearchMobID(math.abs(object), meta, maps)
              end
            end
          end
        end
      end
    end

    -- units
    if quests[id]["obj"]["U"] then
      for _, unit in pairs(quests[id]["obj"]["U"]) do
        if not parse_obj["U"][unit] or parse_obj["U"][unit] ~= "DONE" then
          if not skip_creatures or not skip_creatures[unit] then
            meta = meta or {}
            meta["texture"] = nil
            meta["QTYPE"] = "UNIT_OBJECTIVE"
            maps = pfDatabase:SearchMobID(unit, meta, maps)
          end
        end
      end
    end

    -- objects
    if quests[id]["obj"]["O"] then
      for _, object in pairs(quests[id]["obj"]["O"]) do
        if not parse_obj["O"][object] or parse_obj["O"][object] ~= "DONE" then
          if not skip_objects or not skip_objects[object] then
            meta = meta or {}
            meta["texture"] = nil
            meta["layer"] = 2
            meta["QTYPE"] = "OBJECT_OBJECTIVE"
            maps = pfDatabase:SearchObjectID(object, meta, maps)
          end
        end
      end
    end

    -- items
    if quests[id]["obj"]["I"] then
      for _, item in pairs(quests[id]["obj"]["I"]) do
        if not parse_obj["I"][item] or parse_obj["I"][item] ~= "DONE" then
          meta = meta or {}
          meta["texture"] = nil
          meta["layer"] = 2
          if parse_obj["I"][item] then
            meta["QTYPE"] = "ITEM_OBJECTIVE_LOOT"
          else
            meta["QTYPE"] = "ITEM_OBJECTIVE_USE"
          end
          maps = pfDatabase:SearchItemID(item, meta, maps)
        end
      end
    end

    -- areatrigger
    if quests[id]["obj"]["A"] then
      for _, areatrigger in pairs(quests[id]["obj"]["A"]) do
        meta = meta or {}
        meta["texture"] = nil
        meta["layer"] = 2
        meta["QTYPE"] = "AREATRIGGER_OBJECTIVE"
        maps = pfDatabase:SearchAreaTriggerID(areatrigger, meta, maps)
      end
    end

    -- zones
    if quests[id]["obj"]["Z"] then
      for _, zone in pairs(quests[id]["obj"]["Z"]) do
        meta = meta or {}
        meta["texture"] = nil
        meta["layer"] = 2
        meta["QTYPE"] = "ZONE_OBJECTIVE"
        maps = pfDatabase:SearchZoneID(zone, meta, maps)
      end
    end
  end

  -- prepare unified quest location markers
  local addon = meta["addon"] or "PFDB"
  if pfMap.nodes[addon] then
    for map in pairs(pfMap.nodes[addon]) do
      if meta.quest and pfMap.unifiedcache[meta.quest] and pfMap.unifiedcache[meta.quest][map] then
        for hash, data in pairs(pfMap.unifiedcache[meta.quest][map]) do
          meta = data.meta
          meta["title"] = meta["quest"]
          meta["cluster"] = true
          meta["zone"] = map

          local icon = pfQuest_config["clustermono"] == "1" and "_mono" or ""

          if meta.item then
            meta["x"], meta["y"], meta["priority"] = getcluster(data.coords, meta["quest"] .. hash .. map)
            meta["texture"] = pfQuestConfig.path .. "\\img\\cluster_item" .. icon
            pfMap:AddNode(meta, true)
          elseif meta.spawntype and meta.spawntype == pfQuest_Loc["Unit"] and meta.spawn and not meta.itemreq then
            meta["x"], meta["y"], meta["priority"] = getcluster(data.coords, meta["quest"] .. hash .. map)
            meta["texture"] = pfQuestConfig.path .. "\\img\\cluster_mob" .. icon
            pfMap:AddNode(meta, true)
          else
            meta["x"], meta["y"], meta["priority"] = getcluster(data.coords, meta["quest"] .. hash .. map)
            meta["texture"] = pfQuestConfig.path .. "\\img\\cluster_misc" .. icon
            pfMap:AddNode(meta, true)
          end
        end
      end
    end
  end

  return maps
end

-- SearchQuest
-- Scans for all quests with a specified name
-- Adds map nodes for each objective and involved unit
-- Returns its map table
function pfDatabase:SearchQuest(quest, meta, partial)
  local maps = {}

  for id in pairs(pfDatabase:GetIDByName(quest, "quests", partial)) do
    maps = pfDatabase:SearchQuestID(id, meta, maps)
  end

  return maps
end

-- Optional introductions stop being offered while their destination is
-- active or completed. Abandonment restores them when no completion is saved.
local breadcrumbDestinations = { [2981] = 2975 }
function pfDatabase:IsBreadcrumbBlocked(id)
  local destination = breadcrumbDestinations[tonumber(id)]
  return destination and ((pfQuest.questlog and pfQuest.questlog[destination])
    or pfQuest_history[destination]) and true or false
end

function pfDatabase:QuestChangesBreadcrumbAvailability(id)
  id = tonumber(id)
  for _, destination in pairs(breadcrumbDestinations) do
    if destination == id then return true end
  end
  return false
end

-- Retain old quest records for lookup/history, but do not advertise offers
-- confirmed absent from the current server.
local unavailableQuestOffers = { [6221] = true }
function pfDatabase:IsQuestOfferExcluded(id)
  return unavailableQuestOffers[tonumber(id)] and true or false
end

-- Alternate offers in a mutually exclusive group disappear when another
-- member is active or completed. Ignore the row's self-reference.
function pfDatabase:IsQuestExclusiveBlocked(id)
  id = tonumber(id)
  local quest = quests[id]
  local group = pfDB.quests.exclusive and pfDB.quests.exclusive[id]
    or (type(quest) == "table" and quest.close)
  for _, other in pairs(group or {}) do
    other = tonumber(other)
    if other and other ~= id and (pfQuest_history[other]
      or (pfQuest.questlog and pfQuest.questlog[other])) then return true end
  end
  return false
end

function pfDatabase:QuestFilter(id, plevel, pclass, prace)
  if pfDatabase:IsQuestOfferExcluded(id) then return end
  if self:IsBreadcrumbBlocked(id) then return end
  if self:IsQuestExclusiveBlocked(id) then return end
  -- fast reject: race, class, and missing loc name are session-constants,
  -- pre-computed in BuildStaticRejectSet to avoid repeating bit ops per call
  if pfDatabase.staticRejectSet[id] then
    return
  end

  -- hide active quest
  if pfQuest.questlog[id] then
    return
  end

  local repeatable = pfDB.quests.repeatable and pfDB.quests.repeatable[id]
  if repeatable and pfQuest_config["showrepeatable"] ~= "1" then return end

  -- Repeatable quests remain available after a prior turn-in.
  if pfQuest_history[id] and not repeatable then
    return
  end

  -- hide missing pre-quests
  local requiredPre = quests[id]["preall"]
    or (pfDB["quests"]["preall"] and pfDB["quests"]["preall"][id])
  if requiredPre then
    -- Convergence quests require every listed branch to be complete.
    for _, prequest in pairs(requiredPre) do
      if not pfQuest_history[prequest] then return end
    end
  elseif quests[id]["pre"] then
    -- check all pre-quests for one to be completed
    local one_complete = nil
    for _, prequest in pairs(quests[id]["pre"]) do
      if pfQuest_history[prequest] then
        one_complete = true
      end
    end

    -- hide if none of the pre-quests has been completed
    if not one_complete then
      return
    end
  end

  -- hide non-available quests for your race (redundant when staticRejectSet is warm,
  -- retained as fallback for the brief window before locale detection completes)
  if quests[id]["race"] and not (bit.band(quests[id]["race"], prace) == prace) then
    return
  end

  -- hide non-available quests for your class
  if quests[id]["class"] and not (bit.band(quests[id]["class"], pclass) == pclass) then
    return
  end

  -- hide non-available quests for your profession (uses cache when inside SearchQuests)
  if not pfDatabase:MeetsQuestProfession(id, quests[id]["skill"]) then
    return
  end

  local levelRange = pfQuest_config["questpinlevelrange"] or "off"
  -- "all" was the original default while this filter was being introduced.
  -- Treat it as disabled so existing characters return to normal pfQuest
  -- high/low-level behavior too.
  if levelRange == "all" then levelRange = "off" end
  if levelRange ~= "off" and quests[id]["lvl"] then
    -- Match the client's own quest-color rules rather than hard-coding level
    -- offsets. A selected color includes that color and every easier color.
    local color = pfQuestCompat.GetDifficultyColor(tonumber(quests[id]["lvl"]))
    local rank
    if color.r > .9 and color.g < .15 then
      rank = 5 -- red
    elseif color.r > .9 and color.g < .9 then
      rank = 4 -- orange
    elseif color.r > .9 then
      rank = 3 -- yellow
    elseif color.g > color.r then
      rank = 2 -- green
    else
      rank = 1 -- grey
    end
    local threshold = ({ red = 5, orange = 4, yellow = 3, green = 2, gray = 1 })[levelRange]
    local direction = pfQuest_config["questpinleveldirection"] == "higher" and "higher" or "lower"
    if threshold and direction == "lower" and rank > threshold then return end
    if threshold and direction == "higher" and rank < threshold then return end
  elseif levelRange == "off" then
    -- With no Level Range selected, preserve normal pfQuest high-level
    -- behavior. The low-level preference is applied independently below.
    if quests[id]["min"] and quests[id]["min"] > plevel + (pfQuest_config["showhighlevel"] == "1" and 3 or 0) then
      return
    end
  end

  -- This remains authoritative even while an optional Level Range is active.
  -- Otherwise selecting a range makes the existing checkbox appear broken on
  -- both the World Map and minimap.
  if quests[id]["lvl"] and quests[id]["lvl"] < plevel - 4 and pfQuest_config["showlowlevel"] == "0" then
    return
  end

  -- hide event quests
  if quests[id]["event"] and pfQuest_config["showfestival"] == "0" then
    return
  end

  return true
end

-- Profession requirements shared by Lua and HearthDB quest availability.
function pfDatabase:MeetsQuestProfession(id, skill)
  local requirement = pfDB.questProfessionRequirements and pfDB.questProfessionRequirements[tonumber(id)]
  local requiredSkill = requirement and requirement[1] or tonumber(skill)
  if not requiredSkill then return true end
  local rank = self:GetPlayerSkill(requiredSkill)
  return rank and rank >= (requirement and requirement[2] or 1) or false
end

-- SearchQuests incremental node cache.
-- Tracks which quest IDs passed QuestFilter on the last run. On subsequent
-- calls only the delta (quests entering or leaving the passing set) is
-- processed, so SearchMobID/SearchObjectID are skipped for quests whose
-- questgiver nodes already exist. Must be cleared whenever pfMap.nodes
-- ["PFQUEST"] is wiped (e.g. ResetAll).

-- SearchQuests
-- Scans for available quests and adds/removes questgiver map nodes.
-- On the first call processes all quests; on subsequent calls only the
-- delta between the previous passing set and the current one is touched.
function pfDatabase:SearchQuests(meta, maps)
  local maps = maps or {}
  local meta = meta or {}

  local plevel = UnitLevel("player")
  local refreshAppearance = self.lastQuestGiverLevel ~= plevel
  local pfaction = UnitFactionGroup("player")
  if pfaction == "Horde" then
    pfaction = "H"
  elseif pfaction == "Alliance" then
    pfaction = "A"
  else
    pfaction = "GM"
  end

  local _, race = UnitRace("player")
  local prace = pfDatabase:GetBitByRace(race)
  local _, class = UnitClass("player")
  local pclass = pfDatabase:GetBitByClass(class)


  local t_filter, t_nodes, t_start = 0, 0, GetTime()

  -- Phase 1: build the full set of quests that currently pass the filter.
  -- This loop is unavoidable but is the only O(all_quests) work we do.
  -- Static rejects (wrong race/class, missing name) are skipped before
  -- calling QuestFilter to avoid the function call overhead entirely.
  local currentSet = {}
  local staticReject = self.staticRejectSet
  for id in pairs(quests) do
    if not staticReject[id] then
      local tf0 = GetTime()
      local pass = pfDatabase:QuestFilter(id, plevel, pclass, prace)
      t_filter = t_filter + (GetTime() - tf0)
      if pass then
        currentSet[id] = true
      end
    end
  end

  -- Phase 2: remove nodes for quests that left the passing set.
  local t_rm0 = GetTime()
  local removed = 0
  local activeRebuild = {}
  for id in pairs(self.lastQuestGiversSet) do
    if not currentSet[id] then
      local title = (pfDB.quests.loc[id] and pfDB.quests.loc[id].T) or UNKNOWN
      pfMap:DeleteNode("PFQUEST", title)
      -- Available quest-giver markers and active quest objectives currently
      -- share their title/node namespace.  Accepting a quest therefore makes
      -- it leave this available set, and the title removal would otherwise
      -- also erase its just-added objective pins. Rebuild only that confirmed
      -- active quest after the availability delta is complete.
      local active = pfQuest.questlog and pfQuest.questlog[id]
      if active and active.qlogid then
        activeRebuild[id] = active.qlogid
      end
      removed = removed + 1
    end
  end
  local t_rm = GetTime() - t_rm0

  -- Phase 3: add nodes only for quests newly entering the passing set.
  -- Quests already in lastQuestGiversSet are skipped — their nodes exist.
  for id in pairs(currentSet) do
    if refreshAppearance or not self.lastQuestGiversSet[id] then
      -- set metadata
      meta["quest"] = (pfDB.quests.loc[id] and pfDB.quests.loc[id].T) or UNKNOWN
      meta["questid"] = id
      meta["texture"] = pfQuestConfig.path .. "\\img\\available_c"

      meta["qlvl"] = quests[id]["lvl"]
      meta["qmin"] = quests[id]["min"]

      meta["vertex"] = VERTEX_BLACK
      meta["layer"] = 3

      -- tint high level quests red
      if quests[id]["min"] and quests[id]["min"] > plevel then
        meta["texture"] = pfQuestConfig.path .. "\\img\\available"
        meta["vertex"] = VERTEX_RED
        meta["layer"] = 2
      end

      -- tint low level quests grey
      if quests[id]["lvl"] and quests[id]["lvl"] + 10 < plevel then
        meta["texture"] = pfQuestConfig.path .. "\\img\\available"
        meta["vertex"] = VERTEX_WHITE
        meta["layer"] = 2
      end

      -- tint event quests as blue
      if quests[id]["event"] or (pfDB.quests.repeatable and pfDB.quests.repeatable[id]) then
        meta["texture"] = pfQuestConfig.path .. "\\img\\available"
        meta["vertex"] = VERTEX_BLUE
        meta["layer"] = 2
      end

      -- add questgiver nodes
      if quests[id]["start"] then
        -- units
        if quests[id]["start"]["U"] then
          meta["QTYPE"] = "NPC_START"
          for _, unit in pairs(quests[id]["start"]["U"]) do
            if units[unit] and strfind(units[unit]["fac"] or pfaction, pfaction) then
              local tn0 = GetTime()
              maps = pfDatabase:SearchMobID(unit, meta, maps)
              t_nodes = t_nodes + (GetTime() - tn0)
            end
          end
        end

        -- objects
        if quests[id]["start"]["O"] then
          meta["QTYPE"] = "OBJECT_START"
          for _, object in pairs(quests[id]["start"]["O"]) do
            if objects[object] and strfind(objects[object]["fac"] or pfaction, pfaction) then
              local tn0 = GetTime()
              maps = pfDatabase:SearchObjectID(object, meta, maps)
              t_nodes = t_nodes + (GetTime() - tn0)
            end
          end
        end
      end
    end
  end

  -- Restore active-objective nodes that were removed alongside their former
  -- quest-giver marker above. SearchQuestID deduplicates coordinates, so this
  -- only repopulates the affected active quests.
  for id, qlogid in pairs(activeRebuild) do
    pfDatabase:SearchQuestID(id, { ["addon"] = "PFQUEST", ["qlogid"] = qlogid })
  end

  self.lastQuestGiverLevel = plevel

  -- Update lastQuestGiversSet to reflect the current passing set.
  -- Reuse the table in-place to avoid allocation.
  for id in pairs(self.lastQuestGiversSet) do
    self.lastQuestGiversSet[id] = nil
  end
  for id in pairs(currentSet) do
    self.lastQuestGiversSet[id] = true
  end

  pfQuest:Debug(
    format(
      "|cffff3333TIMER SearchQuests total=%.4fs  filter=%.4fs  remove=%d(%.4fs)  nodes=%.4fs",
      GetTime() - t_start,
      t_filter,
      removed,
      t_rm,
      t_nodes
    )
  )
end

-- AddCustomIcon
-- Helper function to add custom tracking node icons
--   id: negative for objects, positive for units
--   img: path to the image that is appended to root
--   root: optional, default: "Interface\\AddOns\\pfQuest"
function pfDatabase:AddCustomIcon(id, img, root)
  if not id or not img then
    return
  end

  root = root and root .. "\\" or pfQuestConfig.path .. "\\"
  local kind = id < 0 and "O" or "U"
  pfDatabase.iconsByID[kind .. math.abs(id)] = root .. img

  local object = pfDB["objects"]["loc"][math.abs(id)]
  local unit = pfDB["units"]["loc"][math.abs(id)]

  if id < 0 and object then
    pfDatabase.icons[object] = root .. img
  elseif id > 0 and unit then
    pfDatabase.icons[unit] = root .. img
  end
end

function pfDatabase:FormatQuestText(questText)
  questText = string.gsub(questText, "$[Nn]", UnitName("player"))
  questText = string.gsub(questText, "$[Cc]", strlower(UnitClass("player")))
  questText = string.gsub(questText, "$[Rr]", strlower(UnitRace("player")))
  questText = string.gsub(questText, "$[Bb]", "\n")
  -- UnitSex("player") returns 2 for male and 3 for female
  -- that's why there is an unused capture group around the $[Gg]
  return string.gsub(questText, "($[Gg])([^:]+):([^;]+);", "%" .. UnitSex("player"))
end

-- Remember collapsed quest-log headers before a legacy selection fallback.
-- Selecting a hidden row expands its category on 1.12 clients, and the native
-- UI leaves that category open after the selection is restored.
-- The client knows the exact ID of every quest-log row. Accept it unless the
-- quest database clearly disagrees, and remember each disagreement in
-- pfQuest_global.questIDMismatch so the data can be audited later.
-- Returns nil when the title has to be resolved instead.
local function GetClientQuestID(qid, title, level)
  local id = C_QuestLog.GetQuestIDForLogIndex(qid)
  if not id or id == 0 then return nil end

  local known, ready = pfDatabase:GetQuestTitleByIDHDB(id)
  -- The title index is still loading, or there is no database to check against.
  if not known and not ready then return id end
  -- The database titles are English, so other clients can only check the ID.
  if known and (known == title or GetLocale() ~= "enUS" and GetLocale() ~= "enGB") then return id end
  if known and strlower(known) == strlower(title) then return id end

  pfQuest_global.questIDMismatch = pfQuest_global.questIDMismatch or {}
  pfQuest_global.questIDMismatch[id] = { title = title, level = level, database = known or "missing" }

  -- If the database lists this title under another ID, let the resolver find
  -- it. Otherwise the quest was only renamed, or is new to the database.
  local candidates = pfQuestHearthDB:GetCachedQuestIDsByTitle(title)
  if candidates and candidates[1] then return nil end
  return id
end

-- GetQuestIDs
-- Returns the quest ID of a quest-log row, falling back to its title
-- Returns possible quest IDs
function pfDatabase:GetQuestIDs(qid, preserveQuestLogSelection)
  local title, level, _, header = compat.GetQuestLogTitle(qid)
  if header or not title then
    return
  end

  local clientID = GetClientQuestID(qid, title, level)
  if clientID then return { [1] = clientID } end

  if type(pfDatabase.ResolveQuestLogIDHDB) == "function" then
    local resolvedID, pending, handled = pfDatabase:ResolveQuestLogIDHDB(qid, title, level, preserveQuestLogSelection)
    if resolvedID then return { [1] = resolvedID } end
    if pending or handled then return end
  end

  -- A background scan reuses an ID this title already has in the quest log.
  if preserveQuestLogSelection then
    local existingID
    for id, data in pairs(pfQuest.questlog or {}) do
      if type(id) == "number" and data and data.title == title then
        if data.qlogid == qid then
          return { [1] = id }
        elseif existingID and existingID ~= id then
          existingID = nil
          break
        else
          existingID = id
        end
      end
    end
    return existingID and { [1] = existingID } or nil
  end

  -- Unknown to the client and the database: callers fall back to the title.
  return { title }
end

-- pfExtend reads this table, which once listed the items found by a server scan.
pfQuest_server = { ["items"] = {} }

-- Add server-confirmed completions to the history. Never removes anything, and
-- keeps the date and level of quests that are already known.
-- ids: array of quest IDs. Returns the number of newly added quests.
function pfDatabase:MergeCompletedQuests(ids)
  local added = 0
  for _, id in ipairs(ids) do
    if not pfQuest_history[id] then
      pfQuest_history[id] = { 0, 0 }
      added = added + 1
    end
  end

  if added > 0 then
    if pfJournal then pfJournal.dirty = true end
    pfQuest.updateQuestGivers = true
  end
  return added
end

-- A stock server has no list of completed quests; pfQuest records each turn-in
-- itself (QUEST_TURNED_IN). pfQuest-turtle replaces this with a real query.
function pfDatabase:QueryServer()
  DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest: Option is not available on your server.")
end
