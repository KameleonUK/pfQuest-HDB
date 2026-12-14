if PFQUEST_CLASSICAPI_MISSING then return end
local L = pfQuest_Loc

-- Performance: cache frequently-used globals
local pairs = pairs

pfQuest_history = {}
pfQuest_colors = {}
pfQuest_config = {}

local function ResetPopup(text, reset)
  return function()
    local dialog = StaticPopupDialogs["PFQUEST_RESET"]
    dialog.text = L[text]
    dialog.OnAccept = function()
      reset()
      ReloadUI()
    end
    StaticPopup_Show("PFQUEST_RESET")
  end
end

local resetConfig = ResetPopup("Do you really want to reset the configuration?", function()
  pfQuest_config = nil
end)
local resetHistory = ResetPopup("Do you really want to reset the quest history?", function()
  pfQuest_history = nil
end)
local resetCache = ResetPopup("Do you really want to reset the caches?", function()
  pfQuest_questcache = nil
end)
local resetEverything = ResetPopup("Do you really want to reset everything?", function()
  pfQuest_config, pfBrowser_fav, pfQuest_history, pfQuest_colors, pfQuest_server, pfQuest_questcache = nil
end)

-- The settings with their defaults. settings.lua builds the options pages from this
-- list and describes the fields.
pfQuest_defconfig = {
  { -- 1: All Quests; 2: Tracked; 3: Manual; 4: Hide; 5: Current Zone Only
    config = "trackingmethod",
    default = 1,
  },
  { config = "trackerquestsort", default = "level" },
  { config = "questpinlevelrange", default = "off" },
  { config = "questpinleveldirection", default = "lower" },

  { text = "Interface", type = "header", page = "root" },
  { text = L["Enable Minimap Button"], default = "1", type = "checkbox", config = "minimapbutton" },
  { text = L["Enable World Map Menu"], default = "1", type = "checkbox", config = "worldmapmenu", reload = true },
  { text = L["Enable Quest Log Buttons"], default = "1", type = "checkbox", config = "questlogbuttons", reload = true },

  { text = "Database", type = "header", page = "data" },
  { text = L["Minimum Item Drop Chance"], default = "1", type = "slider", min = 0, max = 100, step = 1, config = "mindropchance", note = "In percent. Creatures and objects that drop a quest item less often than this are hidden. Vendors are not affected. Repeat a database search to refresh its markers." },
  { text = L["Draw Favorites On Login"], default = "0", type = "checkbox", config = "favonlogin" },
  { text = L["Show Database IDs"], default = "0", type = "checkbox", config = "showids" },
  { text = "Quest Database URL", type = "text", globalconfig = "dburl", empty = "https://database.ravencraft.io/?quest=", width = 300, note = "The website that the quest log's ID button links to: a homepage, or an address ending in ?quest=. Leave it empty for the default. Shared by all characters." },
  { text = "Reset", type = "header", page = "data" },
  { text = L["Reset Configuration"], type = "button", func = resetConfig },
  { text = L["Reset Quest History"], type = "button", func = resetHistory },
  { text = L["Reset Cache"], type = "button", func = resetCache },
  { text = L["Reset Everything"], type = "button", func = resetEverything, note = "Each asks for confirmation, then reloads the UI." },

  { text = L["Map & Minimap"], type = "header", page = "map" },
  { text = L["Enable Minimap Nodes"], default = "1", type = "checkbox", config = "minimapnodes" },
  { text = L["Use Icons For Tracking Nodes"], default = "1", type = "checkbox", config = "trackingicons" },
  { text = L["Use Monochrome Cluster Icons"], default = "0", type = "checkbox", config = "clustermono" },
  { text = L["Use Cut-Out World Map Node Icons"], default = "0", type = "checkbox", config = "cutoutworldmap" },
  { text = L["Use Cut-Out Minimap Node Icons"], default = "1", type = "checkbox", config = "cutoutminimap" },
  { text = L["Color Map Nodes By Spawn"], default = "0", type = "checkbox", config = "spawncolors" },
  { text = L["Highlight Nodes On Mouseover"], default = "1", type = "checkbox", config = "mouseover" },
  { text = "World Map Node Opacity", default = "1.0", type = "slider", min = 0, max = 1, step = 0.05, percent = true, config = "worldmaptransp" },
  { text = "Minimap Node Opacity", default = "1.0", type = "slider", min = 0, max = 1, step = 0.05, percent = true, config = "minimaptransp" },
  { text = "Faded Node Opacity", default = "0.3", type = "slider", min = 0, max = 1, step = 0.05, percent = true, config = "nodefade", tooltip = "While another quest is highlighted" },
  { text = "Minimap Marker Refresh", default = "smooth", type = "select", config = "minimaprefresh", options = {
    { value = "smooth", text = "Smooth" },
    { value = "balanced", text = "Balanced" },
    { value = "performance", text = "Performance" },
  } },

  { text = "Quest Objectives", type = "header", page = "markers" },
  { text = L["Quest Objective Spawn Points (World Map)"], default = "1", type = "checkbox", config = "showspawn" },
  { text = L["Quest Objective Spawn Points (Mini Map)"], default = "1", type = "checkbox", config = "showspawnmini" },
  { text = L["Quest Objective Icons (World Map)"], default = "1", type = "checkbox", config = "showcluster" },
  { text = L["Quest Objective Icons (Mini Map)"], default = "0", type = "checkbox", config = "showclustermini" },
  { text = "Hide Quest Pins In Unexplored Areas", default = "0", type = "checkbox", config = "hideunexplored" },
  { text = "Quest Givers", type = "header", page = "markers" },
  { text = L["Display Current Quest Givers"], default = "1", type = "checkbox", config = "currentquestgivers" },
  { text = L["Display Available Quest Givers"], default = "1", type = "checkbox", config = "allquestgivers" },
  { text = L["Display Low Level Quest Givers"], default = "0", type = "checkbox", config = "showlowlevel", needs = "allquestgivers" },
  { text = L["Display Level+3 Quest Givers"], default = "0", type = "checkbox", config = "showhighlevel", needs = "allquestgivers" },
  { text = L["Display Event & Daily Quests"], default = "0", type = "checkbox", config = "showfestival", needs = "allquestgivers" },
  { text = L["Display Repeatable Quests"] .. " |cffffcc00[Beta]|r", default = "0", type = "checkbox", config = "showrepeatable", needs = "allquestgivers", note = "Repeatable quests have blue exclamation marks. Some may be missing; please report them with the quest's name and ID." },

  { text = "Routes", type = "header", page = "routes" },
  { text = L["Show Route Between Objects"], default = "1", type = "checkbox", config = "routes" },
  { text = L["Show Route On Minimap"], default = "0", type = "checkbox", config = "routeminimap" },
  { text = L["Include Unified Quest Locations"], default = "1", type = "checkbox", config = "routecluster" },
  { text = L["Include Quest Enders"], default = "1", type = "checkbox", config = "routeender" },
  { text = L["Include Quest Starters"], default = "0", type = "checkbox", config = "routestarter" },
  { text = "Navigation Arrow", type = "header", page = "routes" },
  { text = L["Show Arrow Along Routes"], default = "1", type = "checkbox", config = "arrow" },
  { text = "Waypoints", type = "header", page = "routes" },
  { text = "Set A Waypoint With Ctrl+Click On The Map", default = "1", type = "checkbox", config = "waypointclick" },
  { text = "Follow A City Guard's Directions", default = "1", type = "checkbox", config = "guardarrow", note = "Waypoints and directions show the arrow even when the quest arrow is off. Right-click the arrow to stop following one. Type /way for more." },

  { text = "Quest Tracker", type = "header", page = "tracker" },
  { text = L["Enable Quest Tracker"], default = "1", type = "checkbox", config = "showtracker" },
  { text = "Lock Quest Tracker", type = "checkbox", boolean = true, config = "lock", tooltip = "It can't be dragged by accident" },
  { text = L["Quest Tracker Unfold Objectives"], default = "0", type = "checkbox", config = "trackerexpand" },
  { text = L["Show Level On Quest Tracker"], default = "1", type = "checkbox", config = "trackerlevel" },
  { text = L["Quest Tracker Font Size"], default = "12", type = "slider", min = 8, max = 24, step = 1, config = "trackerfontsize" },
  { text = "Quest Tracker Background Opacity", default = "0", type = "slider", min = 0, max = 1, step = 0.05, percent = true, config = "trackeralpha" },
  { text = "Quest Log", type = "header", page = "tracker" },
  { text = L["Show Level On Quest Log"], default = "0", type = "checkbox", config = "questloglevel" },
  { text = L["Enable Quest Link Support"], default = "1", type = "checkbox", config = "questlinks" },
  { text = "Tooltips", type = "header", page = "tracker" },
  { text = L["Show Tooltips"], default = "1", type = "checkbox", config = "showtooltips", tooltip = "Quest progress on creatures and objects" },
  { text = "Show Party Members On The Same Quest", default = "1", type = "checkbox", config = "showpartyquests", note = "On the tooltips of the tracker and the map icons. Party members don't need pfQuest for this, but have to be near you." },
  { text = L["Show Help On Tooltips"], default = "1", type = "checkbox", config = "tooltiphelp" },
}

StaticPopupDialogs["PFQUEST_RESET"] = {
  button1 = YES,
  button2 = NO,
  timeout = 0,
  whileDead = 1,
  hideOnEscape = 1,
}

-- Holds the settings functions; the pages themselves are built in settings.lua
pfQuestConfig = CreateFrame("Frame", "pfQuestConfig", UIParent)
pfQuestConfig:Hide()

-- detect current addon path
local tocs = { "", "-master", "-tbc", "-wotlk", "-turtle" }
for _, name in pairs(tocs) do
  local current = string.format("pfQuest%s", name)
  local _, title = GetAddOnInfo(current)
  if title then
    pfQuestConfig.path = "Interface\\AddOns\\" .. current
    pfQuestConfig.version = tostring(GetAddOnMetadata(current, "Version"))
    break
  end
end

-- fallback if no matching addon found
if not pfQuestConfig.path then
  pfQuestConfig.path = "Interface\\AddOns\\pfQuest"
  pfQuestConfig.version = "unknown"
end

function pfQuestConfig:LoadConfig()
  if not pfQuest_config then
    pfQuest_config = {}
  end
  for id, data in pairs(pfQuest_defconfig) do
    if data.config and not pfQuest_config[data.config] then
      pfQuest_config[data.config] = data.default
    end
  end
  local mode = pfQuest_config["minimaprefresh"] or "smooth"
  if mode ~= "smooth" and mode ~= "balanced" and mode ~= "performance" then mode = "smooth" end
  pfQuest_config["minimaprefresh"] = mode
  pfQuest_config["turtle_config_scale"] = nil -- size of the old settings window
end

function pfQuestConfig:MigrateHistory()
  if not pfQuest_history then
    return
  end

  local match, changes = false, {}

  -- Collect first: adding keys during pairs() is undefined.
  for entry, data in pairs(pfQuest_history) do
    if type(entry) ~= "number" then
      changes[entry] = "text"
    elseif data == true or type(data) == "table" and not data[1] then
      changes[entry] = "undated"
    end
  end

  for entry, kind in pairs(changes) do
    if kind == "undated" then
      pfQuest_history[entry] = { 0, 0 }
    else
      -- Old title keys. History is only ever read by quest ID, so a title
      -- that cannot be converted is dropped.
      for id in pairs(pfDatabase:GetIDByName(entry, "quests")) do
        pfQuest_history[id] = pfQuest_history[id] or { 0, 0 }
        match = true
      end
      pfQuest_history[entry] = nil
    end
  end

  if match == true then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest|r: " .. L["Quest history migration completed."])
  end
end

-- Register ADDON_LOADED event handler after all methods are defined
pfQuestConfig:RegisterEvent("ADDON_LOADED")
pfQuestConfig:SetScript("OnEvent", function()
  if arg1 == "pfQuest" or arg1 == "pfQuest-tbc" or arg1 == "pfQuest-wotlk" then
    pfQuestConfig:LoadConfig()
    pfQuestConfig:MigrateHistory()

    pfQuest_questcache = pfQuest_questcache or {}
    pfQuest_history = pfQuest_history or {}
    pfQuest_colors = pfQuest_colors or {}
    pfQuest_config = pfQuest_config or {}
    pfQuest_track = pfQuest_track or {}
    pfBrowser_fav = pfBrowser_fav or { ["units"] = {}, ["objects"] = {}, ["items"] = {}, ["quests"] = {} }

    -- clear quest history on new characters
    if UnitXP("player") == 0 and UnitLevel("player") == 1 then
      pfQuest_history = {}
    end
  end
end)

do -- welcome/init popup dialog
  local config_stage = {
    arrow = 1,
    mode = 2,
  }

  local desaturate = function(texture, state)
    local supported = texture:SetDesaturated(state)
    if not supported then
      if state then
        texture:SetVertexColor(0.5, 0.5, 0.5)
      else
        texture:SetVertexColor(1.0, 1.0, 1.0)
      end
    end
  end

  -- create welcome/init window
  pfQuestInit = CreateFrame("Frame", "pfQuestInit", UIParent)
  pfQuestInit:Hide()
  pfQuestInit:SetFrameStrata("FULLSCREEN_DIALOG") -- above the options window, which can open it
  pfQuestInit:SetWidth(400)
  pfQuestInit:SetHeight(270)
  pfQuestInit:SetMovable(true)
  pfQuestInit:EnableMouse(true)
  pfQuestInit:SetPoint("CENTER", 0, 0)
  pfQuestInit:RegisterEvent("PLAYER_ENTERING_WORLD")
  pfQuestInit:SetScript("OnMouseDown", function()
    this:StartMoving()
  end)

  pfQuestInit:SetScript("OnMouseUp", function()
    this:StopMovingOrSizing()
  end)

  pfQuestInit:SetScript("OnEvent", function()
    if pfQuest_config.welcome ~= "1" then
      pfQuestInit:Show()
    end
    this:UnregisterAllEvents()
  end)

  pfQuestInit:SetScript("OnShow", function()
    -- start from the current settings
    config_stage.mode = 2
    if pfQuest_config["showspawn"] == "0" and pfQuest_config["showcluster"] == "1" then
      config_stage.mode = 1
    elseif pfQuest_config["showspawn"] == "1" and pfQuest_config["showcluster"] == "0" then
      config_stage.mode = 3
    end
    config_stage.arrow = pfQuest_config["arrow"] ~= "0" and 1 or nil

    -- reload ui elements
    desaturate(pfQuestInit[1].bg, true)
    desaturate(pfQuestInit[2].bg, true)
    desaturate(pfQuestInit[3].bg, true)
    desaturate(pfQuestInit[config_stage.mode].bg, false)
    pfQuestInit.checkbox:SetChecked(config_stage.arrow)
  end)

  pfUI.api.CreateBackdrop(pfQuestInit, nil, true, 0.85)

  -- welcome title
  pfQuestInit.title = pfQuestInit:CreateFontString("Status", "LOW", "GameFontWhite")
  pfQuestInit.title:SetPoint("TOP", pfQuestInit, "TOP", 0, -17)
  pfQuestInit.title:SetJustifyH("LEFT")
  pfQuestInit.title:SetText(L["Please select your preferred |cff33ffccpf|cffffffffQuest|r mode:"])

  -- questing mode
  local buttons = {
    {
      caption = L["Simple Markers"],
      texture = "\\img\\init\\simple",
      position = { "TOPLEFT", 10, -40 },
      tooltip = L["Only show cluster icons with summarized objective locations based on spawn points"],
    },
    {
      caption = L["Combined"],
      texture = "\\img\\init\\combined",
      position = { "TOP", 0, -40 },
      tooltip = L["Show cluster icons with summarized locations and also display all spawn points of each quest objective"],
    },
    {
      caption = L["Spawn Points"],
      texture = "\\img\\init\\spawns",
      position = { "TOPRIGHT", -10, -40 },
      tooltip = L["Display all spawn points of each quest objective and hide summarized cluster icons."],
    },
  }

  for i, button in pairs(buttons) do
    pfQuestInit[i] = CreateFrame("Button", "pfQuestInitLeft", pfQuestInit)
    pfQuestInit[i]:SetWidth(120)
    pfQuestInit[i]:SetHeight(160)
    pfQuestInit[i]:SetPoint(unpack(button.position))
    pfQuestInit[i]:SetID(i)

    pfQuestInit[i].bg = pfQuestInit[i]:CreateTexture(nil, "NORMAL")
    pfQuestInit[i].bg:SetWidth(200)
    pfQuestInit[i].bg:SetHeight(200)
    pfQuestInit[i].bg:SetPoint("CENTER", 0, 0)
    pfQuestInit[i].bg:SetTexture(pfQuestConfig.path .. button.texture)

    pfQuestInit[i].caption = pfQuestInit:CreateFontString("Status", "LOW", "GameFontWhite")
    pfQuestInit[i].caption:SetPoint("TOP", pfQuestInit[i], "BOTTOM", 0, -5)
    pfQuestInit[i].caption:SetJustifyH("LEFT")
    pfQuestInit[i].caption:SetText(button.caption)

    pfUI.api.SkinButton(pfQuestInit[i])

    pfQuestInit[i]:SetScript("OnClick", function()
      desaturate(pfQuestInit[1].bg, true)
      desaturate(pfQuestInit[2].bg, true)
      desaturate(pfQuestInit[3].bg, true)
      desaturate(pfQuestInit[this:GetID()].bg, false)
      config_stage.mode = this:GetID()
    end)

    local OnEnter = pfQuestInit[i]:GetScript("OnEnter")
    pfQuestInit[i]:SetScript("OnEnter", function()
      if OnEnter then
        OnEnter()
      end
      GameTooltip_SetDefaultAnchor(GameTooltip, this)

      GameTooltip:SetText(this.caption:GetText())
      GameTooltip:AddLine(buttons[this:GetID()].tooltip, 1, 1, 1, true)
      GameTooltip:SetWidth(100)
      GameTooltip:Show()
    end)

    local OnLeave = pfQuestInit[i]:GetScript("OnLeave")
    pfQuestInit[i]:SetScript("OnLeave", function()
      if OnLeave then
        OnLeave()
      end
      GameTooltip:Hide()
    end)
  end

  -- show arrows
  pfQuestInit.checkbox = CreateFrame("CheckButton", nil, pfQuestInit, "UICheckButtonTemplate")
  pfQuestInit.checkbox:SetPoint("BOTTOMLEFT", 10, 10)
  pfQuestInit.checkbox:SetNormalTexture("")
  pfQuestInit.checkbox:SetPushedTexture("")
  pfQuestInit.checkbox:SetHighlightTexture("")
  pfQuestInit.checkbox:SetWidth(22)
  pfQuestInit.checkbox:SetHeight(22)
  pfUI.api.CreateBackdrop(pfQuestInit.checkbox, nil, true)

  pfQuestInit.checkbox.caption = pfQuestInit:CreateFontString("Status", "LOW", "GameFontWhite")
  pfQuestInit.checkbox.caption:SetPoint("LEFT", pfQuestInit.checkbox, "RIGHT", 5, 0)
  pfQuestInit.checkbox.caption:SetJustifyH("LEFT")
  pfQuestInit.checkbox.caption:SetText(L["Show Navigation Arrow"])
  pfQuestInit.checkbox:SetScript("OnClick", function()
    config_stage.arrow = this:GetChecked()
  end)

  pfQuestInit.checkbox:SetScript("OnEnter", function()
    GameTooltip_SetDefaultAnchor(GameTooltip, this)
    GameTooltip:SetText(L["Navigation Arrow"])
    GameTooltip:AddLine(L["Show navigation arrow that points you to the nearest quest location."], 1, 1, 1, true)
    GameTooltip:SetWidth(100)
    GameTooltip:Show()
  end)

  pfQuestInit.checkbox:SetScript("OnLeave", function()
    GameTooltip:Hide()
  end)

  -- save button
  pfQuestInit.save = CreateFrame("Button", nil, pfQuestInit)
  pfQuestInit.save:SetWidth(100)
  pfQuestInit.save:SetHeight(24)
  pfQuestInit.save:SetPoint("BOTTOMRIGHT", -10, 10)
  pfQuestInit.save.text = pfQuestInit.save:CreateFontString("Caption", "LOW", "GameFontWhite")
  pfQuestInit.save.text:SetAllPoints(pfQuestInit.save)
  pfQuestInit.save.text:SetText(L["Save & Close"])

  pfUI.api.SkinButton(pfQuestInit.save)

  pfQuestInit.save:SetScript("OnClick", function()
    -- write current config
    if config_stage.mode == 1 then
      pfQuest_config["showspawn"] = "0"
      pfQuest_config["showspawnmini"] = "0"
      pfQuest_config["showcluster"] = "1"
      pfQuest_config["showclustermini"] = "1"
    elseif config_stage.mode == 2 then
      pfQuest_config["showspawn"] = "1"
      pfQuest_config["showspawnmini"] = "1"
      pfQuest_config["showcluster"] = "1"
      pfQuest_config["showclustermini"] = "0"
    elseif config_stage.mode == 3 then
      pfQuest_config["showspawn"] = "1"
      pfQuest_config["showspawnmini"] = "1"
      pfQuest_config["showcluster"] = "0"
      pfQuest_config["showclustermini"] = "0"
    end

    if config_stage.arrow then
      pfQuest_config["arrow"] = "1"
    else
      pfQuest_config["arrow"] = "0"
    end

    -- save welcome flag and reload
    pfQuest_config["welcome"] = "1"
    pfQuest:ResetAll()
    pfQuestInit:Hide()
  end)
end
