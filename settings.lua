if PFQUEST_CLASSICAPI_MISSING then return end
-- pfQuest's pages under Game Menu > AddOn Options, built at login from
-- pfQuest_defconfig, so extensions only have to add their entries there.
--
-- A "header" entry starts a section and names its page. The entries below it are:
--   checkbox  saved as "1"/"0" (boolean = true: saved as true/nil)
--   slider    min, max, step; percent = true shows 0-1 as a percentage. Saved as text
--   select    options = { { value = , text = }, ... }
--   position  config and yconfig, two numbers on one row. Saved as text
--   text      an input field (globalconfig: saved for all characters)
--   button    func
-- All take text, config, default, and optionally tooltip (a short phrase), note (a
-- paragraph below the control), needs (the checkbox it depends on) and reload.
-- pfQuestConfig.onChange[config] = function runs after that setting changed.
local L = pfQuest_Loc
local Kit = ClassicAPIOptionsKit
local ROOT = "pfQuest"

local PAGES = {
  { key = "automation", name = "Automation & Announcements" },
  { key = "data", name = "Data & Reset" },
  { key = "map", name = "Map & Minimap" },
  { key = "nameplates", name = "Nameplates & Party" },
  { key = "other", name = "Other Settings" },
  { key = "markers", name = "Quest Markers" },
  { key = "routes", name = "Routes & Arrow" },
  { key = "tracker", name = "Tracker & Tooltips" },
}

-- Pages of the old settings window, still named by extensions written for it
local OLD_PAGES = { questing = "markers", features = "other" }

pfQuestConfig.onChange = {}

-- [[ Applying changes ]] --
-- Changes are collected and applied together, so dragging a slider or pressing
-- Defaults doesn't rebuild everything once per step.
local pending, applyAt = {}, nil
local applyFrame = CreateFrame("Frame")
applyFrame:Hide()

local function AnyOf(changes, ...)
  for i = 1, arg.n do
    if changes[arg[i]] then return true end
  end
end

local function SetNodeAlpha(config, kind)
  local alpha = tonumber(pfQuest_config[config]) or 1
  for frame in pairs(pfMap.highlightdb or {}) do
    if frame[kind] then
      frame.defalpha = alpha
      if not frame.texture and not frame.cluster then frame:SetAlpha(alpha) end
    end
  end
end

local function ApplyChanges(changes)
  local tracker = pfQuest.tracker
  if changes.minimapbutton then
    if pfQuest_config.minimapbutton == "0" then pfQuestIcon:Hide() else pfQuestIcon:Show() end
  end
  if changes.showtracker then
    if pfQuest_config.showtracker == "0" then tracker:Hide() else tracker:Show() end
  end
  if AnyOf(changes, "trackerfontsize", "trackeralpha", "trackerlevel", "trackerexpand") then
    tracker.ApplyAppearance(changes)
  end
  if AnyOf(changes, "questloglevel", "showids") and QuestLogFrame:IsShown() then QuestLog_Update() end

  -- quests
  if changes.mindropchance then pfQuest:RefreshItemSourceSettings() end
  if AnyOf(changes, "hideChickenQuests", "hideFelwoodFlowers", "hidePvPQuests", "hideDonationQuests") then
    pfDatabase:InvalidateHDBQuestGiverRequest()
    pfQuest.updateQuestGivers = true
  end
  if AnyOf(changes, "allquestgivers", "currentquestgivers", "showlowlevel", "showhighlevel", "showfestival",
      "showrepeatable") then
    pfQuest:ResetAll()
  end

  -- map and minimap
  if changes.worldmaptransp then SetNodeAlpha("worldmaptransp", "worldmap") end
  if changes.minimaptransp then SetNodeAlpha("minimaptransp", "minimap") end
  if changes.trackingicons then pfMap:RefreshTrackingIcons() end
  if AnyOf(changes, "minimapnodes", "cutoutminimap", "cutoutworldmap", "spawncolors", "clustermono") then
    pfMap:ApplyMapAppearance()
  end
  if changes.minimaprefresh then pfMap.minimapTick, pfMap.minimapAnchorAt = nil, nil end
  if AnyOf(changes, "showspawn", "showspawnmini", "showcluster", "showclustermini", "trackingicons", "mouseover",
      "hideunexplored", "continentClickThrough", "worldmaptransp", "minimaptransp", "nodefade", "minimaprefresh") then
    pfMap:UpdateNodes()
    pfMap:UpdateMinimap()
  end
  if pfMap.ApplyContinentSettings and AnyOf(changes, "continentPins", "continentNodeSize", "continentUtilityNodeSize") then
    pfMap:ApplyContinentSettings({
      visibility = changes.continentPins,
      size = changes.continentNodeSize or changes.continentUtilityNodeSize,
    })
  end
  if pfMap.ApplyPartySettings and AnyOf(changes, "showPartyQuestPins", "showPartyQuestPinsRoutable") then
    pfMap:ApplyPartySettings(changes)
  end

  -- routes
  if AnyOf(changes, "routes", "routecluster", "routeender", "routestarter", "routeminimap", "arrow") then
    if pfQuest_config.arrow ~= "1" then pfQuest.route.arrow:Hide() end
    pfQuest.route:Reset()
    pfMap:UpdateNodes()
  end

  for config in pairs(changes) do
    if string.find(config, "^lootPanel") and pfQuestLoot then
      pfQuestLoot.ApplySettings()
      break
    end
  end
  for config in pairs(changes) do
    if pfQuestConfig.onChange[config] then pfQuestConfig.onChange[config]() end
  end
end

applyFrame:SetScript("OnUpdate", function()
  if applyAt > GetTime() then return end
  this:Hide()
  applyAt = nil
  local changes = pending
  pending = {}
  ApplyChanges(changes)
end)

-- Call this after writing a setting
function pfQuestConfig:Changed(config)
  if not config then return end
  pending[config] = true
  if config == "mindropchance" then
    -- reloads every quest: wait until the slider rests
    applyAt = GetTime() + 0.5
  else
    applyAt = applyAt or GetTime() + 0.15
  end
  applyFrame:Show()
end

-- [[ Settings ]] --
local function Store(entry)
  return entry.globalconfig and pfQuest_global or pfQuest_config
end

-- read(saved) turns the saved value into the control's, write(value) the reverse
local function SettingFor(entry, read, write, key, default)
  key = key or entry.globalconfig or entry.config
  if default == nil then default = entry.default end
  return {
    get = function() return read(Store(entry)[key]) end,
    set = function(value)
      Store(entry)[key] = write(value)
      pfQuestConfig:Changed(key)
    end,
    reset = function()
      Store(entry)[key] = default
      pfQuestConfig:Changed(key)
    end,
  }
end

local function Keep(value) return value end

local function NumberSetting(entry, key, default)
  default = default or entry.default
  return SettingFor(entry, function(saved) return tonumber(saved) or tonumber(default) or 0 end, tostring, key, default)
end

local function Percent(value)
  return string.format("%d%%", value * 100 + 0.5)
end

local AddControl = {
  checkbox = function(page, o, entry)
    if entry.boolean then
      o.setting = SettingFor(entry, function(saved) return saved and true or false end, function(on) return on or nil end)
    else
      o.setting = SettingFor(entry, function(saved) return saved == "1" end, function(on) return on and "1" or "0" end)
    end
    page:Checkbox(o)
  end,
  slider = function(page, o, entry)
    o.setting = NumberSetting(entry)
    o.min, o.max, o.step = entry.min, entry.max, entry.step
    o.format = entry.percent and Percent or nil
    page:Slider(o)
  end,
  select = function(page, o, entry)
    o.setting = SettingFor(entry, Keep, Keep)
    o.options = entry.options
    page:Dropdown(o)
  end,
  position = function(page, o, entry)
    o.xSetting = NumberSetting(entry)
    o.ySetting = NumberSetting(entry, entry.yconfig, entry.ydefault)
    page:Position(o)
  end,
  text = function(page, o, entry)
    local empty = entry.empty
    o.setting = SettingFor(entry, function(saved)
      if empty and (not saved or saved == "") then return empty end
      return saved
    end, Keep)
    o.width = entry.width or 120
    page:EditBox(o)
  end,
  button = function(page, o, entry)
    o.onClick = entry.func
    o.width = 200
    page:Button(o)
  end,
  header = function(page, o)
    page:Header(o.label)
  end,
}

local function AddEntry(page, entry)
  local add = entry.type and AddControl[entry.type]
  if not add or entry.type == "button" and not entry.func then return end

  -- control tooltips don't wrap, so a long one becomes a paragraph
  local tooltip, note = entry.tooltip, entry.note
  if tooltip and string.len(tooltip) > 60 then
    tooltip, note = nil, note or tooltip
  end
  local needs = entry.needs
  add(page, {
    label = entry.text or entry.config,
    tooltip = tooltip,
    reload = entry.reload,
    enabledIf = needs and function() return pfQuest_config[needs] == "1" end or nil,
  }, entry)
  if note then page:Text(note) end
end

-- [[ Pages ]] --
local function BuildPages()
  -- the entries of each page, in the order they were added
  local content, valid, current = { root = {} }, { root = true }, "other"
  for _, page in ipairs(PAGES) do
    content[page.key], valid[page.key] = {}, true
  end
  for _, entry in ipairs(pfQuest_defconfig) do
    if entry.type == "header" then
      current = OLD_PAGES[entry.page] or entry.page
      if not valid[current] then current = "other" end
    end
    if entry.type then table.insert(content[current], entry) end
  end

  local root = Kit:NewPage({
    name = ROOT,
    title = "|cff33ffccpf|cffffffffQuest|r",
    subtitle = "Version " .. tostring(pfQuestConfig.version) .. ". The settings are on the pages below this one.",
    onShow = function() pfQuestChangelog:UpdateButton() end,
  })
  pfQuestConfig.root = root
  for _, entry in ipairs(content.root) do AddEntry(root, entry) end
  root:Header("Tools")
  root:Button({ label = "Reload UI", onClick = ReloadUI, width = 200, tooltip = "For settings marked (reload)" })
  root:Button({ label = L["Welcome Screen"], onClick = function() pfQuestInit:Show() end, width = 200 })
  pfQuestConfig.changelog = root:Button({ label = "Changelog", onClick = function() pfQuestChangelog:Show() end, width = 200 })
  root:Text("The minimap button's menu opens the database browser, the quest journal and the tracking lists. Type /db for the chat commands.")

  for _, info in ipairs(PAGES) do
    if table.getn(content[info.key]) > 0 then
      local page = Kit:NewPage({ name = info.name, parent = ROOT })
      for _, entry in ipairs(content[info.key]) do AddEntry(page, entry) end
    end
  end
end

function pfQuestConfig:Open()
  if self.root then Kit:Open(self.root) end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
  this:UnregisterAllEvents()
  local ok, err = pcall(BuildPages)
  if not ok then geterrorhandler()(err) end
end)
