local addon = TimsPrivateTestSuite
local finishDialog = "TIMS_PRIVATE_TEST_SUITE_FINISH"
local omissionsDialog = "TIMS_PRIVATE_TEST_SUITE_SETUP_OMISSIONS"
local handoffLifetime = 300
local settings
local startupSelection
local rows = {}
local ownNames, listedNames, unbuilt = {}, {}, {}
for _, group in ipairs({ addon.SetupProfiles.own, addon.SetupProfiles.other }) do
    for _, choice in ipairs(group) do
        listedNames[choice.name] = true
        if choice.unbuilt then unbuilt[choice.name] = true end
    end
end
for _, choice in ipairs(addon.SetupProfiles.own) do
    ownNames[choice.name] = true
end

local function SetStatus(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function LoadSettings()
    local stored = TimsPrivateTestSuite_SavedVariables
    if stored == nil then
        stored = { schemaVersion = 1 }
        TimsPrivateTestSuite_SavedVariables = stored
    end
    assert(type(stored) == "table", "TimsPrivateTestSuite: saved data must be a table")
    assert(stored.schemaVersion == 1, "TimsPrivateTestSuite: unsupported saved data schema")
    local pending = stored.pendingLogout
    if pending ~= nil then
        assert(type(pending) == "table", "TimsPrivateTestSuite: invalid pending logout")
        assert(type(pending.characterId) == "string" and pending.characterId ~= "",
            "TimsPrivateTestSuite: invalid pending logout character")
        assert(type(pending.requestedAt) == "number" and pending.requestedAt > 0,
            "TimsPrivateTestSuite: invalid pending logout time")
    end
    local selections = stored.setupSelections
    if selections ~= nil then
        assert(type(selections) == "table", "TimsPrivateTestSuite: invalid setup selections")
        for name, selected in pairs(selections) do
            assert(type(name) == "string" and name ~= "" and type(selected) == "boolean",
                "TimsPrivateTestSuite: invalid setup selection")
        end
    end
    assert(stored.selectedTestTarget == nil
        or (type(stored.selectedTestTarget) == "string" and stored.selectedTestTarget ~= ""),
        "TimsPrivateTestSuite: invalid selected test target")
    settings = stored
end

function addon.GetPrivateSettings()
    assert(settings ~= nil, "TimsPrivateTestSuite: saved data is unavailable")
    return settings
end

function addon.GetSelectedTestTarget()
    return addon.GetPrivateSettings().selectedTestTarget or "LibTimsUtilities"
end

function addon.SetSelectedTestTarget(name)
    assert(type(name) == "string" and name ~= "", "Test target must be a non-empty addon name")
    addon.GetPrivateSettings().selectedTestTarget = name
end

local function ReadSelection(manager)
    local count = manager:GetNumAddOns()
    assert(type(count) == "number" and count >= 0, "Invalid ESO addon count")
    local entries, byName = {}, {}
    for index = 1, count do
        local name, _, _, _, enabled, state = manager:GetAddOnInfo(index)
        assert(type(name) == "string" and name ~= "" and type(enabled) == "boolean",
            "Invalid ESO addon information at index " .. index)
        assert(not byName[name], "Duplicate ESO addon name: " .. name)
        entries[index] = { name = name, enabled = enabled, state = state }
        byName[name] = index
    end
    return entries, byName
end

function addon.GetTestTargets()
    local entries = ReadSelection(GetAddOnManager())
    local targets, loaded = {}, {}
    for _, entry in ipairs(entries) do
        if ownNames[entry.name] and _G[entry.name] ~= nil then
            targets[#targets + 1] = { name = entry.name, loaded = true }
            loaded[entry.name] = true
        end
    end
    local selected = addon.GetSelectedTestTarget()
    if ownNames[selected] and not loaded[selected] then
        targets[#targets + 1] = { name = selected, loaded = false }
    end
    return targets
end

local function SetSelection(manager, desired, checkDependencies)
    local entries = ReadSelection(manager)
    local limit = #entries + 1
    for _ = 1, limit do
        local changed = false
        for index, entry in ipairs(entries) do
            if entry.enabled and not desired[entry.name] then
                local ok, err = pcall(manager.SetAddOnEnabled, manager, index, false)
                if not ok then return false, tostring(err) end
                changed = true
            end
        end
        entries = ReadSelection(manager)
        for index, entry in ipairs(entries) do
            if desired[entry.name] and not entry.enabled then
                local ok, err = pcall(manager.SetAddOnEnabled, manager, index, true)
                if not ok then return false, tostring(err) end
                changed = true
            end
        end
        entries = ReadSelection(manager)
        local matches = true
        for _, entry in ipairs(entries) do
            if entry.enabled ~= (desired[entry.name] == true) then
                matches = false
                break
            end
        end
        if matches then
            for _, entry in ipairs(entries) do
                if checkDependencies and entry.enabled and entry.state == ADDON_STATE_DEPENDENCIES_DISABLED then
                    return false, "Missing or disabled dependencies for " .. entry.name
                end
            end
            return true
        end
        if not changed then break end
    end
    return false, "ESO could not apply the requested addon selection"
end

local function ApplySelection(names, keepCurrent)
    local manager = GetAddOnManager()
    local entries, byName = ReadSelection(manager)
    local previous, desired, missing = {}, {}, {}
    for _, entry in ipairs(entries) do
        previous[entry.name] = entry.enabled
        if keepCurrent and entry.enabled then desired[entry.name] = true end
    end
    for _, name in ipairs(names) do
        if byName[name] then
            desired[name] = true
        else
            missing[#missing + 1] = name
        end
    end
    if #missing > 0 then return false, "Missing addons: " .. table.concat(missing, ", ") end

    local ok, reason = SetSelection(manager, desired, true)
    if ok then return true end
    local restored, restoreReason = SetSelection(manager, previous, false)
    if not restored then
        return false, reason .. "; restoring the previous selection also failed: " .. restoreReason
            .. "; ESO's addon selection may have changed; check the Add-Ons list before reloading"
    end
    return false, reason .. "; previous selection restored"
end

local function ResolveSetup(selectedNames, includeMandatory, optionalMode)
    local manager = GetAddOnManager()
    local _, byName = ReadSelection(manager)
    if type(manager.GetAddOnNumDependencies) ~= "function"
        or type(manager.GetAddOnDependencyInfo) ~= "function"
        or type(manager.GetAddOnVersion) ~= "function" then
        return nil, "ESO addon dependency information is unavailable"
    end

    local desired, visiting, warnings = {}, {}, {}
    local function Include(name, owner)
        if desired[name] then return true end
        if visiting[name] then return true end
        local index = byName[name]
        if not index or unbuilt[name] then
            return false, (owner or "Setup") .. " requires unavailable addon " .. name
        end
        visiting[name] = true
        local count = manager:GetAddOnNumDependencies(index)
        if type(count) ~= "number" or count < 0 or count % 1 ~= 0 then
            return false, "Invalid dependency count for " .. name
        end
        for dependencyIndex = 1, count do
            local dependency, exists, _, minimum, version =
                manager:GetAddOnDependencyInfo(index, dependencyIndex)
            if type(dependency) ~= "string" or dependency == "" or type(exists) ~= "boolean" then
                return false, "Invalid dependency information for " .. name
            end
            if not exists or not byName[dependency] or unbuilt[dependency] then
                return false, name .. " requires unavailable addon " .. dependency
            end
            if type(minimum) ~= "number" or minimum < 0 or minimum % 1 ~= 0
                or type(version) ~= "number" or version < 0 or version % 1 ~= 0 then
                return false, "Invalid dependency version for " .. name .. ": " .. dependency
            end
            if version < minimum then
                return false, name .. " requires " .. dependency .. " version " .. minimum
            end
            local ok, reason = Include(dependency, name)
            if not ok then return false, reason end
        end
        visiting[name] = nil
        desired[name] = true
        return true
    end

    if includeMandatory then
        local mandatory = { "TimsPrivateTestSuite", "VotansKeybinder", "libAddonKeybinds" }
        for _, name in ipairs(mandatory) do
            local ok, reason = Include(name)
            if not ok then return nil, reason end
        end
        local keybindVersion = manager:GetAddOnVersion(byName.libAddonKeybinds)
        if type(keybindVersion) ~= "number" or keybindVersion % 1 ~= 0 or keybindVersion < 6 then
            return nil, "Setup requires libAddonKeybinds version 6 or later"
        end
    end
    for _, name in ipairs(selectedNames) do
        if byName[name] and not unbuilt[name] then
            local ok, reason = Include(name)
            if not ok then return nil, reason end
        end
    end
    local scanned = {}
    local changed = true
    while optionalMode ~= "skip" and changed do
        changed = false
        for owner, integrations in pairs(addon.SetupProfiles.optional) do
            if desired[owner] and not scanned[owner] then
                scanned[owner] = true
                changed = true
                for _, name in ipairs(integrations) do
                    local explicitlyUnchecked = optionalMode == "respect"
                        and listedNames[name] and byName[name] and not settings.setupSelections[name]
                    if not explicitlyUnchecked then
                        if byName[name] and not unbuilt[name] then
                            local previous = {}
                            for included in pairs(desired) do previous[included] = true end
                            local ok, reason = Include(name, owner)
                            if not ok then
                                desired, visiting = previous, {}
                                warnings[#warnings + 1] = owner .. ": " .. name .. " (" .. reason .. ")"
                            end
                        else
                            warnings[#warnings + 1] = owner .. ": " .. name
                        end
                    end
                end
            end
        end
    end
    table.sort(warnings)
    return desired, nil, warnings
end

local function BuildSetup()
    assert(startupSelection ~= nil, "TimsPrivateTestSuite: startup setup state is unavailable")
    local selectedNames = {}
    for _, group in ipairs({ addon.SetupProfiles.own, addon.SetupProfiles.other }) do
        for _, choice in ipairs(group) do
            if settings.setupSelections[choice.name] then
                selectedNames[#selectedNames + 1] = choice.name
            end
        end
    end
    local desired, reason, warnings = ResolveSetup(selectedNames, true, "respect")
    if not desired then return nil, reason end
    local names = {}
    local entries = ReadSelection(GetAddOnManager())
    for _, entry in ipairs(entries) do
        if desired[entry.name] then names[#names + 1] = entry.name end
    end
    return names, nil, warnings
end

local function ApplyChosenSetup(names)
    local ok, reason = ApplySelection(names, false)
    if not ok then
        SetStatus(reason)
        return
    end
    ReloadUI("ingame")
end

local function RequestChosenSetup()
    local names, reason, warnings = BuildSetup()
    if not names then
        SetStatus(reason)
    elseif #warnings > 0 then
        ZO_Dialogs_ShowDialog(omissionsDialog, { names = names, warnings = table.concat(warnings, ", ") })
    else
        ApplyChosenSetup(names)
    end
end

local function RefreshChoices()
    local _, byName = ReadSelection(GetAddOnManager())
    for _, row in ipairs(rows) do
        local available = byName[row.choice.name] ~= nil and not row.choice.unbuilt
        local selected = settings and settings.setupSelections and settings.setupSelections[row.choice.name] == true
        ZO_CheckButton_SetCheckState(row.check, selected)
        ZO_CheckButton_SetEnableState(row.check, settings ~= nil and startupSelection ~= nil)
        local pending = startupSelection and selected ~= (startupSelection[row.choice.name] == true)
        if pending then
            if available then row.label:SetColor(1, 0.8, 0.2, 1) else row.label:SetColor(0.7, 0.55, 0.2, 1) end
        elseif available then
            row.label:SetColor(1, 1, 1, 1)
        else
            row.label:SetColor(0.5, 0.5, 0.5, 1)
        end
    end
end

local function FindRequiredDependency(manager, byName, name, target, visited, warnings)
    if name == target then return true end
    if visited[name] then return false end
    visited[name] = true
    local index = byName[name]
    if not index or unbuilt[name] then return false end
    local count = manager:GetAddOnNumDependencies(index)
    if type(count) ~= "number" or count < 0 or count % 1 ~= 0 then
        return nil, "Invalid dependency count for " .. name
    end
    for dependencyIndex = 1, count do
        local dependency, exists = manager:GetAddOnDependencyInfo(index, dependencyIndex)
        if type(dependency) ~= "string" or dependency == "" or type(exists) ~= "boolean" then
            return nil, "Invalid dependency information for " .. name
        end
        if dependency == target then return true end
        if not exists or not byName[dependency] or unbuilt[dependency] then
            warnings[name .. " requires unavailable addon " .. dependency] = true
        else
            local required, reason = FindRequiredDependency(manager, byName, dependency, target, visited, warnings)
            if required == nil then return nil, reason end
            if required then return true end
        end
    end
    return false
end

local function ChangeChoice(choice, checked)
    local selections = addon.GetPrivateSettings().setupSelections
    if checked then
        selections[choice.name] = true
        local desired, reason, warnings = ResolveSetup({ choice.name }, false, "include")
        if not desired then
            SetStatus(reason)
        else
            for _, row in ipairs(rows) do
                if desired[row.choice.name] then selections[row.choice.name] = true end
            end
            if #warnings > 0 then
                SetStatus("Optional addons unavailable: " .. table.concat(warnings, ", "))
            else
                SetStatus("")
            end
        end
    else
        local manager = GetAddOnManager()
        local _, byName = ReadSelection(manager)
        if type(manager.GetAddOnNumDependencies) ~= "function"
            or type(manager.GetAddOnDependencyInfo) ~= "function" then
            SetStatus("ESO addon dependency information is unavailable")
            return
        end
        local warnings = {}
        for _, name in ipairs({ "TimsPrivateTestSuite", "VotansKeybinder", "libAddonKeybinds" }) do
            local required, reason = FindRequiredDependency(manager, byName, name, choice.name, {}, warnings)
            if required == nil then SetStatus(reason) return end
            if required then
                SetStatus(choice.label .. " is required by the test setup.")
                return
            end
        end
        local dependents = {}
        for _, row in ipairs(rows) do
            if row.choice.name ~= choice.name and selections[row.choice.name] then
                local required, failure =
                    FindRequiredDependency(manager, byName, row.choice.name, choice.name, {}, warnings)
                if required == nil then
                    SetStatus(failure)
                    return
                end
                if required then
                    dependents[#dependents + 1] = row.choice
                end
            end
        end
        selections[choice.name] = false
        local labels = {}
        for _, dependent in ipairs(dependents) do
            selections[dependent.name] = false
            labels[#labels + 1] = dependent.label
        end
        local notices = {}
        if #labels > 0 then
            notices[#notices + 1] = "Also unticked: " .. table.concat(labels, ", ")
        end
        local missing = {}
        for warning in pairs(warnings) do missing[#missing + 1] = warning end
        table.sort(missing)
        if #missing > 0 then notices[#notices + 1] = table.concat(missing, ", ") end
        SetStatus(table.concat(notices, "; "))
    end
end

local function InitializeChoices()
    local window = TimsPrivateTestSuiteWindow
    for _, group in ipairs({
        { choices = addon.SetupProfiles.own, parent = window:GetNamedChild("OwnList"), prefix = "TimsPrivateOwn" },
        { choices = addon.SetupProfiles.other, parent = window:GetNamedChild("OtherList"), prefix = "TimsPrivateOther" },
    }) do
        for index, choice in ipairs(group.choices) do
            local choice = choice
            local control = CreateControlFromVirtual(group.prefix, group.parent, "TimsPrivateTestSuite_CheckboxRow", index)
            control:ClearAnchors()
            control:SetAnchor(TOPLEFT, group.parent, TOPLEFT, 0, (index - 1) * 25)
            local check, label = control:GetNamedChild("Check"), control:GetNamedChild("Label")
            label:SetText(choice.label)
            ZO_CheckButton_SetToggleFunction(check, function(_, checked)
                ChangeChoice(choice, checked)
                RefreshChoices()
            end)
            rows[#rows + 1] = { choice = choice, check = check, label = label }
        end
    end
    RefreshChoices()
end

function addon.ActivateSetupActions()
    assert(settings ~= nil, "TimsPrivateTestSuite: saved data is unavailable")
    assert(startupSelection == nil, "TimsPrivateTestSuite: startup setup state was already captured")
    local entries = ReadSelection(GetAddOnManager())
    local snapshot = {}
    local validStates = {
        [ADDON_STATE_ENABLED] = true,
        [ADDON_STATE_DISABLED] = true,
        [ADDON_STATE_DEPENDENCIES_DISABLED] = true,
        [ADDON_STATE_ERROR_STATE_UNABLE_TO_LOAD] = true,
        [ADDON_STATE_NO_STATE] = true,
        [ADDON_STATE_TOC_LOADED] = true,
        [ADDON_STATE_VERSION_MISMATCH] = true,
    }
    for _, entry in ipairs(entries) do
        if listedNames[entry.name] then
            assert(validStates[entry.state], "Invalid ESO addon load state for " .. entry.name)
            snapshot[entry.name] = entry.state == ADDON_STATE_ENABLED
        end
    end
    if not settings.setupSelections then settings.setupSelections = {} end
    for _, row in ipairs(rows) do
        settings.setupSelections[row.choice.name] = snapshot[row.choice.name] == true
    end
    startupSelection = snapshot
    RefreshChoices()
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("SelectNone"):SetEnabled(true)
    window:GetNamedChild("SetupReload"):SetEnabled(true)
end

local function FinishConfirmed()
    local ok, reason = ApplySelection({ "AddonSelector", "LibScrollableMenu" }, true)
    if not ok then
        SetStatus(reason)
        return
    end
    settings.pendingLogout = {
        characterId = Id64ToString(GetCurrentCharacterId()),
        requestedAt = GetTimeStamp(),
    }
    ReloadUI("ingame")
end

local function LogoutPackAvailable()
    local selector = AddonSelectorGlobal
    if type(selector) ~= "table" or type(selector.acwsvChar) ~= "table"
        or type(selector.getSVTableForPackBySavedType) ~= "function"
        or type(selector.loadAddonPackNow) ~= "function" then
        return false, "Addon Selector did not initialize"
    end
    local config = selector.acwsvChar
    local pack = config.loadAddonPackOnLogout
    if config.skipLoadAddonPackOnLogout == true then
        return false, "Addon Selector is set to skip its logout pack"
    end
    if type(pack) ~= "table" or type(pack.packName) ~= "string" or pack.packName == ""
        or type(pack.charName) ~= "string" or pack.charName == "" then
        return false, "No Addon Selector logout pack is configured"
    end
    local packs = selector.getSVTableForPackBySavedType(pack.charName)
    if type(packs) ~= "table" or type(packs[pack.packName]) ~= "table"
        or next(packs[pack.packName]) == nil then
        return false, "The configured Addon Selector logout pack is unavailable"
    end
    return true
end

function addon.ResumeFinished(initial)
    local pending = settings.pendingLogout
    if pending == nil then return end
    settings.pendingLogout = nil
    local age = GetTimeStamp() - pending.requestedAt
    if initial ~= false or pending.characterId ~= Id64ToString(GetCurrentCharacterId())
        or age < 0 or age > handoffLifetime then
        SetStatus("Finished: logout cancelled because the reload handoff was stale or interrupted.")
        return
    end
    local available, reason = LogoutPackAvailable()
    if not available then
        SetStatus("Finished: " .. reason .. "; not logging out.")
        return
    end
    Logout()
end

function addon.InitializeSetupActions()
    local ok, failure = pcall(LoadSettings)
    if not ok then
        settings = nil
        d("TimsPrivateTestSuite: invalid saved data: " .. tostring(failure))
    end
    ZO_Dialogs_RegisterCustomDialog(finishDialog, {
        title = { text = "Finished testing" },
        mainText = { text = "This will enable Addon Selector, reload the UI and log you out." },
        buttons = {
            { text = SI_DIALOG_CONFIRM, callback = FinishConfirmed },
            { text = SI_DIALOG_CANCEL },
        },
    })
    ZO_Dialogs_RegisterCustomDialog(omissionsDialog, {
        title = { text = "Optional addons unavailable" },
        mainText = { text = function(dialog)
            return "These optional integrations will be omitted: " .. dialog.data.warnings .. "\nApply this setup?"
        end },
        buttons = {
            { text = SI_DIALOG_CONFIRM, callback = function(dialog) ApplyChosenSetup(dialog.data.names) end },
            { text = SI_DIALOG_CANCEL },
        },
    })
    local window = TimsPrivateTestSuiteWindow
    InitializeChoices()
    window:GetNamedChild("SelectNone"):SetHandler("OnClicked", function()
        local selections = addon.GetPrivateSettings().setupSelections
        for _, row in ipairs(rows) do selections[row.choice.name] = false end
        RefreshChoices()
    end)
    window:GetNamedChild("SetupReload"):SetHandler("OnClicked", RequestChosenSetup)
    window:GetNamedChild("Finished"):SetHandler("OnClicked", function()
        ZO_Dialogs_ShowDialog(finishDialog)
    end)
    window:GetNamedChild("SelectNone"):SetEnabled(false)
    window:GetNamedChild("SetupReload"):SetEnabled(false)
    window:GetNamedChild("Finished"):SetEnabled(ok)
    if not ok then
        return false, "Invalid tester saved data: " .. tostring(failure)
            .. ". Log out and back up and repair it, or restore a compatible verified backup."
    end
    return true
end
