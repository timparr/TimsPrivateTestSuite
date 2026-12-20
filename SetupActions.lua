local addon = TimsPrivateTestSuite
local finishDialog = "TIMS_PRIVATE_TEST_SUITE_FINISH"
local omissionsDialog = "TIMS_PRIVATE_TEST_SUITE_SETUP_OMISSIONS"
local handoffLifetime = 300
local settings
local rows = {}
local unbuilt = {}
for _, choice in ipairs(addon.SetupProfiles.own) do
    if choice.unbuilt then unbuilt[choice.name] = true end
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
    local report = stored.guidedReport
    if report ~= nil then
        assert(type(report) == "table", "TimsPrivateTestSuite: invalid guided report")
        assert(report.state == "in-progress" or report.state == "complete",
            "TimsPrivateTestSuite: invalid guided report state")
        assert(type(report.startedAt) == "number" and report.startedAt > 0,
            "TimsPrivateTestSuite: invalid guided report timestamp")
        assert(type(report.libraryVersion) == "string" and report.libraryVersion ~= "",
            "TimsPrivateTestSuite: invalid guided report library version")
        assert(report.outcome == "pending" or report.outcome == "pass" or report.outcome == "fail",
            "TimsPrivateTestSuite: invalid guided report outcome")
        assert(type(report.tests) == "table" and #report.tests > 0,
            "TimsPrivateTestSuite: invalid guided report tests")
        local ids = {}
        for index = 1, #report.tests do
            local result = report.tests[index]
            assert(type(result) == "table" and type(result.id) == "string" and result.id ~= "",
                "TimsPrivateTestSuite: invalid guided test " .. index)
            assert(not ids[result.id], "TimsPrivateTestSuite: duplicate guided test id")
            ids[result.id] = true
            assert(result.status == "not-run" or result.status == "pass" or result.status == "fail",
                "TimsPrivateTestSuite: invalid guided test status")
            assert(result.note == nil or type(result.note) == "string",
                "TimsPrivateTestSuite: invalid guided test note")
            assert(result.automaticStatus == nil or result.automaticStatus == "pass"
                or result.automaticStatus == "fail" or result.automaticStatus == "rate-limit",
                "TimsPrivateTestSuite: invalid automatic test status")
            assert(result.automaticDetails == nil or type(result.automaticDetails) == "string",
                "TimsPrivateTestSuite: invalid automatic test details")
            assert(result.humanStatus == nil or result.humanStatus == "pass"
                or result.humanStatus == "fail", "TimsPrivateTestSuite: invalid human test status")
            assert(result.automaticStatus ~= "rate-limit"
                or (result.humanStatus ~= "pass" and result.status ~= "pass"),
                "TimsPrivateTestSuite: invalid rate-limited test result")
            if result.automaticStatus and result.humanStatus then
                local combined = result.automaticStatus == "pass" and result.humanStatus == "pass" and "pass" or "fail"
                assert(result.status == combined, "TimsPrivateTestSuite: inconsistent guided test result")
            end
        end
        for index in pairs(report.tests) do
            assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #report.tests,
                "TimsPrivateTestSuite: invalid guided test index")
        end
        assert((report.state == "in-progress" and report.outcome == "pending")
            or (report.state == "complete" and report.outcome ~= "pending"),
            "TimsPrivateTestSuite: inconsistent guided report")
        if report.state == "complete" and report.outcome == "pass" then
            for _, result in ipairs(report.tests) do
                assert(result.status == "pass", "TimsPrivateTestSuite: invalid passing report")
            end
        end
    end
    settings = stored
end

function addon.GetPrivateSettings()
    assert(settings ~= nil, "TimsPrivateTestSuite: saved data is unavailable")
    return settings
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
    end
    return false, reason .. "; previous selection restored"
end

local function BuildSetup()
    local manager = GetAddOnManager()
    local entries, byName = ReadSelection(manager)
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

    local mandatory = { "TimsPrivateTestSuite", "VotansKeybinder", "libAddonKeybinds" }
    for _, name in ipairs(mandatory) do
        local ok, reason = Include(name)
        if not ok then return nil, reason end
    end
    local keybindVersion = manager:GetAddOnVersion(byName.libAddonKeybinds)
    if type(keybindVersion) ~= "number" or keybindVersion % 1 ~= 0 or keybindVersion < 6 then
        return nil, "Setup requires libAddonKeybinds version 6 or later"
    end
    local selections = settings.setupSelections
    for _, group in ipairs({ addon.SetupProfiles.own, addon.SetupProfiles.other }) do
        for _, choice in ipairs(group) do
            if selections and selections[choice.name] and byName[choice.name] and not choice.unbuilt then
                local ok, reason = Include(choice.name)
                if not ok then return nil, reason end
            end
        end
    end
    local scanned = {}
    local changed = true
    while changed do
        changed = false
        for owner, integrations in pairs(addon.SetupProfiles.optional) do
            if desired[owner] and not scanned[owner] then
                scanned[owner] = true
                changed = true
                for _, name in ipairs(integrations) do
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
    local names = {}
    for _, entry in ipairs(entries) do
        if desired[entry.name] then names[#names + 1] = entry.name end
    end
    table.sort(warnings)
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
        ZO_CheckButton_SetEnableState(row.check, settings ~= nil)
        if available then row.label:SetColor(1, 1, 1, 1) else row.label:SetColor(0.5, 0.5, 0.5, 1) end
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
                local data = addon.GetPrivateSettings()
                if not data.setupSelections then data.setupSelections = {} end
                data.setupSelections[choice.name] = checked
            end)
            rows[#rows + 1] = { choice = choice, check = check, label = label }
        end
    end
    RefreshChoices()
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
        addon.GetPrivateSettings().setupSelections = {}
        RefreshChoices()
    end)
    window:GetNamedChild("SetupReload"):SetHandler("OnClicked", RequestChosenSetup)
    window:GetNamedChild("Finished"):SetHandler("OnClicked", function()
        ZO_Dialogs_ShowDialog(finishDialog)
    end)
    for _, name in ipairs({ "SelectNone", "SetupReload", "Finished" }) do
        window:GetNamedChild(name):SetEnabled(ok)
    end
    if not ok then
        return false, "Invalid tester saved data: " .. tostring(failure)
            .. ". Log out and back up and repair it, or restore a compatible verified backup."
    end
    return true
end
