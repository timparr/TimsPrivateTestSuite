TimsPrivateTestSuite = {
    Name = "TimsPrivateTestSuite",
    SettingsName = "TimsPrivateTestSuite_SavedVariables",
    Version = "0.1.0",
}
local addon = TimsPrivateTestSuite
local setupReady, setupError
local keepCursor = true
local guidedActive, guidedCursor = false, true

local function UpdateCursorLock()
    local visible = not TimsPrivateTestSuiteWindow:IsControlHidden()
        or not TimsPrivateTestSuiteMinimized:IsControlHidden()
    if visible and ((guidedActive and guidedCursor) or (not guidedActive and keepCursor)) then
        SCENE_MANAGER:ShowTopLevel(TimsPrivateTestSuiteCursorLock)
    else
        SCENE_MANAGER:HideTopLevel(TimsPrivateTestSuiteCursorLock)
    end
end

local function CloseWindow()
    TimsPrivateTestSuiteWindow:SetHidden(true)
    TimsPrivateTestSuiteMinimized:SetHidden(true)
    UpdateCursorLock()
end

local function MinimizeWindow()
    TimsPrivateTestSuiteWindow:SetHidden(true)
    TimsPrivateTestSuiteMinimized:SetHidden(false)
    TimsPrivateTestSuiteMinimized:BringWindowToTop()
end

function addon.SetGuidedMode(active, cursor)
    local entering = active and not guidedActive
    guidedActive, guidedCursor = active, cursor
    local compact = TimsPrivateTestSuiteMinimized
    compact:GetNamedChild("KeepCursor"):SetHidden(active)
    compact:GetNamedChild("KeepCursorLabel"):SetHidden(active)
    if entering and not TimsPrivateTestSuiteWindow:IsControlHidden() then MinimizeWindow() end
    UpdateCursorLock()
end

local function ShowFullWindow()
    TimsPrivateTestSuiteMinimized:SetHidden(true)
    TimsPrivateTestSuiteWindow:SetHidden(false)
    if guidedActive or keepCursor then
        UpdateCursorLock()
    elseif not SCENE_MANAGER:IsInUIMode() then
        SCENE_MANAGER:SetInUIMode(true)
        SCENE_MANAGER:ShowBaseScene()
    end
    TimsPrivateTestSuiteWindow:BringWindowToTop()
end

function addon.ShowWindow()
    addon.RefreshLibraryTests()
    if setupError then TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(setupError) end
    if guidedActive then
        MinimizeWindow()
        UpdateCursorLock()
    else
        ShowFullWindow()
    end
end

local function OnPlayerActivated(_, initial)
    EVENT_MANAGER:UnregisterForEvent(addon.Name, EVENT_PLAYER_ACTIVATED)
    if setupReady then
        local ok, failure = pcall(addon.ActivateSetupActions)
        if not ok then
            setupReady = false
            setupError = "TimsPrivateTestSuite: failed to capture startup addon state: " .. tostring(failure)
            d(setupError)
            TimsPrivateTestSuiteWindow:GetNamedChild("Finished"):SetEnabled(false)
        end
    end
    addon.ShowWindow()
    if setupReady then addon.ResumeFinished(initial) end
end

local function OnAddonLoaded(eventCode, name)
    if name ~= addon.Name then return end
    EVENT_MANAGER:UnregisterForEvent(addon.Name, eventCode)
    SCENE_MANAGER:RegisterTopLevel(TimsPrivateTestSuiteCursorLock, TOPLEVEL_LOCKS_UI_MODE)
    local window = TimsPrivateTestSuiteWindow
    local compact = TimsPrivateTestSuiteMinimized
    local function SetKeepCursor(_, checked)
        keepCursor = checked
        ZO_CheckButton_SetCheckState(window:GetNamedChild("KeepCursor"), checked)
        ZO_CheckButton_SetCheckState(compact:GetNamedChild("KeepCursor"), checked)
        UpdateCursorLock()
    end
    for _, view in ipairs({ window, compact }) do
        local checkbox = view:GetNamedChild("KeepCursor")
        ZO_CheckButton_SetCheckState(checkbox, keepCursor)
        ZO_CheckButton_SetToggleFunction(checkbox, SetKeepCursor)
    end
    window:GetNamedChild("Minimize"):SetHandler("OnClicked", MinimizeWindow)
    window:GetNamedChild("Close"):SetHandler("OnClicked", CloseWindow)
    TimsPrivateTestSuiteMinimized:GetNamedChild("Expand"):SetHandler("OnClicked", ShowFullWindow)
    TimsPrivateTestSuiteMinimized:GetNamedChild("Close"):SetHandler("OnClicked", CloseWindow)
    setupReady, setupError = addon.InitializeSetupActions()
    addon.InitializeGuidedTests()
    addon.InitializeLibraryTests(setupReady, setupError)
    if setupError then TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(setupError) end
    SLASH_COMMANDS["/tptest"] = addon.ShowWindow
    EVENT_MANAGER:RegisterForEvent(addon.Name, EVENT_PLAYER_ACTIVATED, OnPlayerActivated)
end

EVENT_MANAGER:RegisterForEvent(addon.Name, EVENT_ADD_ON_LOADED, OnAddonLoaded)
