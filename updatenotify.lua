if PFQUEST_CLASSICAPI_MISSING then return end
-- Same scheme as pfQuest-turtle: alpha < beta < rc < release.
local stages = { alpha = 0, beta = 3000, rc = 6000 }
local function ParseVersion(label)
  label = tostring(label or "")
  local _, _, major, minor, patch, stage, sequence = string.find(
    label, "^(%d+)%.(%d+)%.(%d+)%-(%a+)%.(%d+)$"
  )
  local rank
  if major then
    rank, sequence = stages[stage], tonumber(sequence)
    if not rank or sequence > 999 then return nil end
    rank = rank + sequence
  else
    _, _, major, minor, patch = string.find(label, "^(%d+)%.(%d+)%.(%d+)$")
    if not major then return nil end
    rank = 9999
  end
  return tonumber(major) * 100000000 + tonumber(minor) * 1000000
    + tonumber(patch) * 10000 + rank
end

local function SafeSendAddonMessage(prefix, text, channel)
  pcall(SendAddonMessage, prefix, text, channel)
end

local channels = { "BATTLEGROUND", "RAID", "GUILD", "PARTY" }
local prefix = "pfQuestHDB"
local releaseURL = "https://github.com/rivi-s/pfQuest-HDB/releases"
local localLabel, localVersion, displayed
local versioncheck = CreateFrame("Frame")

versioncheck:RegisterEvent("ADDON_LOADED")
versioncheck:RegisterEvent("CHAT_MSG_ADDON")
versioncheck:RegisterEvent("PARTY_MEMBERS_CHANGED")
versioncheck:RegisterEvent("PLAYER_ENTERING_WORLD")
versioncheck:SetScript("OnEvent", function()
  if event == "ADDON_LOADED" then
    if arg1 == "pfQuest" then
      localLabel = tostring(GetAddOnMetadata(arg1, "Version") or "")
      localVersion = ParseVersion(localLabel)
    end
    return
  elseif event == "CHAT_MSG_ADDON" and arg1 == prefix then
    local _, _, remoteLabel = string.find(tostring(arg2 or ""), "^VERSION:(.+)$")
    local remoteVersion = ParseVersion(remoteLabel)
    if remoteVersion and localVersion and remoteVersion > localVersion then
      local savedVersion = ParseVersion(pfQuest_config.latestHDB)
      if not savedVersion or remoteVersion > savedVersion then
        pfQuest_config.latestHDB = remoteLabel
      end
    end
    return
  elseif event == "CHAT_MSG_ADDON" then
    return
  end

  if not localVersion then return end

  for _, channel in pairs(channels) do
    SafeSendAddonMessage(prefix, "VERSION:" .. localLabel, channel)
  end

  if event == "PARTY_MEMBERS_CHANGED" then return end

  local availableLabel = pfQuest_config.latestHDB
  local availableVersion = ParseVersion(availableLabel)
  if availableVersion and availableVersion > localVersion and not displayed then
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccpf|cffffffffQuest |cff00aeff[HDB]|r: the original author has a newer version")
    DEFAULT_CHAT_FRAME:AddMessage(
      "Current: |cff66ccff" .. localLabel .. "|r -> Available: |cff66ccff" .. availableLabel .. "|r"
    )
    DEFAULT_CHAT_FRAME:AddMessage("This is the ClassicAPI edition. Do not install that version over it: |cff66ccff" .. releaseURL .. "|r")
    displayed = true
  end
end)
