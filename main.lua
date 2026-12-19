TimsPrivateTestSuite = {
    Name = "TimsPrivateTestSuite",
    SettingsName = "TimsPrivateTestSuite_SavedVariables",
    Version = "0.1.0",
}
local addon = TimsPrivateTestSuite

function addon.ShowWindow()
    TimsPrivateTestSuiteWindow:SetHidden(false)
    TimsPrivateTestSuiteWindow:BringWindowToTop()
end

local function OnPlayerActivated()
    EVENT_MANAGER:UnregisterForEvent(addon.Name, EVENT_PLAYER_ACTIVATED)
    addon.ShowWindow()
end

local function OnAddonLoaded(eventCode, name)
    if name ~= addon.Name then return end
    EVENT_MANAGER:UnregisterForEvent(addon.Name, eventCode)
    TimsPrivateTestSuiteWindow:GetNamedChild("Close"):SetHandler("OnClicked", function()
        TimsPrivateTestSuiteWindow:SetHidden(true)
    end)
    addon.InitializeLibraryTests()
    SLASH_COMMANDS["/tptest"] = addon.ShowWindow
    EVENT_MANAGER:RegisterForEvent(addon.Name, EVENT_PLAYER_ACTIVATED, OnPlayerActivated)
end

EVENT_MANAGER:RegisterForEvent(addon.Name, EVENT_ADD_ON_LOADED, OnAddonLoaded)
