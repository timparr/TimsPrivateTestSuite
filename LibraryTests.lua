local addon = TimsPrivateTestSuite
local roundCounter = 0
local setupReady = false
local activeContext
local testRows, utilityRows = {}, {}

local function SetResult(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function IsDenseArray(values, validate)
    if type(values) ~= "table" then return false end
    local count = 0
    for key in pairs(values) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 then return false end
        count = count + 1
    end
    if count ~= #values then return false end
    for index = 1, #values do
        if not validate(values[index], index) then return false end
    end
    return true
end

local function IsValidResult(result, expectedTotal, list)
    if type(result) ~= "table" or type(result.reviewId) ~= "string" or result.reviewId == ""
        or type(result.passed) ~= "number" or result.passed % 1 ~= 0 or result.passed < 0
        or type(result.total) ~= "number" or result.total % 1 ~= 0 or result.total < 1
        or (expectedTotal and result.total ~= expectedTotal)
        or result.passed > result.total
        or not IsDenseArray(result.failures, function(failure)
            return type(failure) == "string" and failure ~= ""
        end) or #result.failures > result.total - result.passed then
        return false
    end
    if list then
        if result.nextStepNumber ~= nil
            and (type(result.nextStepNumber) ~= "number" or result.nextStepNumber % 1 ~= 0
                or result.nextStepNumber < 1 or result.nextStepNumber > #list.guidedTests + 1
                or result.nextStepNumber - 1 ~= result.passed + #result.failures) then
            return false
        end
    elseif result.nextStepNumber ~= nil then
        return false
    end
    return true
end

local function IsCompleteResult(result)
    return result.passed + #result.failures == result.total
end

local function ParseReport(suite)
    local line = suite.testReports
    local reviewId = suite.testReportsReviewId
    local apiVersion = suite.testReportsApiVersion
    if reviewId ~= nil and (type(reviewId) ~= "string" or reviewId == "") then
        return nil, "The provider report ID is malformed."
    end
    if apiVersion ~= nil
        and (type(apiVersion) ~= "number" or apiVersion % 1 ~= 0 or apiVersion < 1) then
        return nil, "The provider API version is malformed."
    end
    if line == nil then
        if reviewId ~= nil or apiVersion ~= nil then
            return nil, "Provider report metadata exists without a report line."
        end
        return { state = "new" }
    end
    if type(line) ~= "string" then return nil, "The provider report line is malformed." end
    if line:match("^%d+ | %d+%.%d+%.%d+ | IN PROGRESS$") then
        if reviewId == nil or apiVersion == nil then
            return nil, "An IN PROGRESS report requires a valid report ID and API version."
        end
        return { state = "in-progress", line = line, reviewId = reviewId, apiVersion = apiVersion }
    end
    local passed, total = line:match("^%d+ | %d+%.%d+%.%d+ | (%d+)/(%d+) tests passed | COMPLETE$")
    if passed == nil then
        passed, total = line:match("^%d+ | %d+%.%d+%.%d+ | (%d+)/(%d+) tests passed$")
    end
    if passed == nil or tonumber(total) < 1 or tonumber(passed) > tonumber(total) then
        return nil, "The provider report line is malformed."
    end
    local explicitComplete = line:match("| COMPLETE$") ~= nil
    if explicitComplete and (reviewId == nil or apiVersion == nil) then
        return nil, "A COMPLETE report requires a valid report ID and API version."
    end
    return {
        state = "complete",
        line = line,
        reviewId = reviewId,
        apiVersion = apiVersion,
        legacyWithoutId = reviewId == nil,
    }
end

local function ResolveProvider(targetName)
    local targetLoaded = false
    for _, target in ipairs(addon.GetTestTargets()) do
        if target.name == targetName then
            targetLoaded = target.loaded
            break
        end
    end
    if not targetLoaded then return nil, "unloaded" end

    local diagnostics = _G[targetName .. "_Diagnostics"]
    if diagnostics == nil then return nil, "unsupported" end
    if type(diagnostics) ~= "table" then
        return nil, "error", "The provider diagnostics value is malformed."
    end
    local suite = diagnostics.releaseSuite
    if suite == nil then return nil, "unsupported" end
    if type(suite) ~= "table" then
        return nil, "error", "The provider releaseSuite value is malformed."
    end
    local entries = suite.testEntries
    if entries == nil then return nil, "unsupported" end
    if type(entries) ~= "table" then
        return nil, "error", "The provider test-entry marker is malformed."
    end
    local validEntries, entryError = addon.ValidateGuidedTestEntries(entries)
    if not validEntries then return nil, "error", entryError end

    local library = _G[targetName]
    if type(library) ~= "table" then
        return nil, "error", "The opted-in provider addon global is malformed."
    end
    local provider = library.reviewtests
    if type(provider) ~= "table" then
        return nil, "error", "The opted-in provider is missing its reviewtests table."
    end
    local requiredMethods = {
        "SetRemote", "TriggerUnitTests", "beginReviewProgress", "writeReviewProgress",
    }
    if #entries.guidedTestLists > 0 then
        requiredMethods[#requiredMethods + 1] = "TriggerTestStep"
        requiredMethods[#requiredMethods + 1] = "onPass"
        requiredMethods[#requiredMethods + 1] = "onFail"
    end
    if #entries.uiTriggers > 0 then
        requiredMethods[#requiredMethods + 1] = "TriggerUI"
    end
    for _, method in ipairs(requiredMethods) do
        if type(provider[method]) ~= "function" then
            return nil, "error", "The opted-in provider is missing reviewtests." .. method .. "."
        end
    end
    if type(suite.guidedTestLists) ~= "table" then
        return nil, "error", "The provider guidedTestLists result container is malformed."
    end

    local report, reportError = ParseReport(suite)
    if not report then return nil, "error", reportError end
    local unitSuite = suite.unitSuite
    if unitSuite ~= nil and not IsValidResult(unitSuite) then
        return nil, "error", "The provider unit-suite result is malformed."
    end

    local listsById, migrations = {}, {}
    for _, list in ipairs(entries.guidedTestLists) do listsById[list.id] = list end
    for listId, result in pairs(suite.guidedTestLists) do
        local list = listsById[listId]
        if not list or not IsValidResult(result, #list.guidedTests, list) then
            return nil, "error", "The provider guided-test result for " .. tostring(listId) .. " is malformed."
        end
        if report.state == "in-progress" and result.reviewId == report.reviewId
            and result.nextStepNumber == nil then
            migrations[#migrations + 1] = list
        end
    end

    if report.state == "complete" and report.reviewId ~= nil then
        if unitSuite == nil or unitSuite.reviewId ~= report.reviewId or not IsCompleteResult(unitSuite) then
            return nil, "error", "The completed report has no complete unit-suite result for its report ID."
        end
        for _, list in ipairs(entries.guidedTestLists) do
            local result = suite.guidedTestLists[list.id]
            if result == nil or result.reviewId ~= report.reviewId or not IsCompleteResult(result) then
                return nil, "error", "The completed report has no complete guided result for " .. list.id .. "."
            end
        end
    end

    for _, list in ipairs(migrations) do
        suite.guidedTestLists[list.id] = {
            reviewId = report.reviewId,
            passed = 0,
            total = #list.guidedTests,
            failures = {},
            nextStepNumber = 1,
        }
    end

    return {
        target = targetName,
        library = library,
        diagnostics = diagnostics,
        suite = suite,
        provider = provider,
        entries = entries,
        report = report,
    }, "valid"
end

local function SetRowsHidden(rows, fromIndex)
    for index = fromIndex, #rows do rows[index]:SetHidden(true) end
end

local function GetTestRow(index)
    if not testRows[index] then
        local parent = TimsPrivateTestSuiteWindow:GetNamedChild("TestsList")
        local row = CreateControlFromVirtual(
            "TimsPrivateTestSuiteTestEntry", parent, "TimsPrivateTestSuite_TestEntry", index)
        row:ClearAnchors()
        row:SetAnchor(TOPLEFT, parent, TOPLEFT, 0, (index - 1) * 34)
        testRows[index] = row
    end
    return testRows[index]
end

local function GetUtilityRow(index)
    if not utilityRows[index] then
        local parent = TimsPrivateTestSuiteWindow:GetNamedChild("UtilitiesList")
        local row = CreateControlFromVirtual(
            "TimsPrivateTestSuiteUtilityEntry", parent, "TimsPrivateTestSuite_UtilityEntry", index)
        row:ClearAnchors()
        row:SetAnchor(TOPLEFT, parent, TOPLEFT, 0, (index - 1) * 34)
        utilityRows[index] = row
    end
    return utilityRows[index]
end

local function ResultStatus(result, reviewId)
    if not result or not reviewId or result.reviewId ~= reviewId then return "Nothing new" end
    if IsCompleteResult(result) then
        return result.passed == result.total and "Passed" or "Failed"
    end
    return string.format("%d/%d finished", result.passed + #result.failures, result.total)
end

local function RefreshRows(context)
    local window = TimsPrivateTestSuiteWindow
    local suite, entries, report = context.suite, context.entries, context.report
    local actionsEnabled = report.state == "in-progress"
    local index = 1

    local unitRow = GetTestRow(index)
    unitRow:SetHidden(false)
    unitRow:GetNamedChild("Button"):SetText("Unit Tests")
    unitRow:GetNamedChild("Button"):SetEnabled(actionsEnabled)
    unitRow:GetNamedChild("Button"):SetHandler("OnClicked", function() addon.RunSelectedUnitTests() end)
    unitRow:GetNamedChild("Status"):SetText(ResultStatus(suite.unitSuite, report.reviewId))
    index = index + 1

    for _, definition in ipairs(entries.guidedTestLists) do
        local list = definition
        local row = GetTestRow(index)
        row:SetHidden(false)
        row:GetNamedChild("Button"):SetText(list.label)
        local result = suite.guidedTestLists[list.id]
        local completedForReport = result ~= nil and result.reviewId == report.reviewId
            and result.nextStepNumber == #list.guidedTests + 1
        row:GetNamedChild("Button"):SetEnabled(actionsEnabled and not completedForReport)
        row:GetNamedChild("Button"):SetHandler("OnClicked", function()
            addon.StartGuidedTestList(list.id)
        end)
        row:GetNamedChild("Status"):SetText(ResultStatus(result, report.reviewId))
        index = index + 1
    end
    SetRowsHidden(testRows, index)
    local testsList = window:GetNamedChild("TestsList")
    testsList:SetHeight(math.max(index - 1, 1) * 34)
    testsList:SetHidden(false)
    local testHeading = window:GetNamedChild("TestSectionHeading")
    testHeading:SetAnchor(TOPLEFT, window:GetNamedChild("StartRound"), BOTTOMLEFT, 0, 8)
    testHeading:SetHidden(false)

    local utilityIndex = 1
    for _, definition in ipairs(entries.uiTriggers) do
        local trigger = definition
        local row = GetUtilityRow(utilityIndex)
        row:SetHidden(false)
        row:GetNamedChild("Button"):SetText(trigger.label)
        row:GetNamedChild("Button"):SetEnabled(true)
        row:GetNamedChild("Button"):SetHandler("OnClicked", function()
            addon.TriggerSelectedUtility(trigger.id)
        end)
        utilityIndex = utilityIndex + 1
    end
    SetRowsHidden(utilityRows, utilityIndex)
    local utilityHeading = window:GetNamedChild("UtilitiesHeading")
    utilityHeading:SetAnchor(TOPLEFT, testsList, BOTTOMLEFT, 0, 16)
    utilityHeading:SetHidden(utilityIndex == 1)
    local utilitiesList = window:GetNamedChild("UtilitiesList")
    utilitiesList:SetHeight(math.max(utilityIndex - 1, 1) * 34)
    utilitiesList:SetAnchor(TOPLEFT, utilityHeading, BOTTOMLEFT, 0, 6)
    utilitiesList:SetHidden(utilityIndex == 1)
end

local function InvalidateActiveContext()
    if not activeContext then return end
    if activeContext.remoteBound then
        activeContext.provider.SetRemote({ advanceTestEntry = function() end })
    end
    activeContext = nil
    addon.reviewId = nil
    addon.SetReviewRoundActive(false)
end

local function AggregateProgress(context, reviewId)
    if context.report.state ~= "in-progress" or context.report.reviewId ~= reviewId then return end
    local unitSuite = context.suite.unitSuite
    if not IsValidResult(unitSuite) or unitSuite.reviewId ~= reviewId or not IsCompleteResult(unitSuite) then
        return
    end
    local passed = unitSuite.passed == unitSuite.total and #unitSuite.failures == 0 and 1 or 0
    for _, list in ipairs(context.entries.guidedTestLists) do
        local result = context.suite.guidedTestLists[list.id]
        if not IsValidResult(result, #list.guidedTests, list)
            or result.reviewId ~= reviewId or not IsCompleteResult(result)
            or (result.nextStepNumber ~= nil and result.nextStepNumber ~= #list.guidedTests + 1) then
            return
        end
        if result.passed == result.total and #result.failures == 0 then passed = passed + 1 end
    end
    local total = 1 + #context.entries.guidedTestLists
    local ok, failure = pcall(
        context.provider.writeReviewProgress, reviewId, context.report.apiVersion, passed, total)
    if not ok then
        SetResult("Could not complete the review report: " .. tostring(failure))
        return
    end
    context.report.state = "complete"
    context.report.line = context.suite.testReports
    context.provider.SetRemote({ advanceTestEntry = function() end })
    context.remoteBound = false
    addon.reviewId = nil
    addon.SetReviewRoundActive(false)
    addon.RefreshLibraryTests()
end

local function FindListId(context, guidedTestId)
    if type(guidedTestId) ~= "string" or guidedTestId == "" then
        error("Provider advanced a malformed guided-test entry ID.")
    end
    for _, list in ipairs(context.entries.guidedTestLists) do
        for _, step in ipairs(list.guidedTests) do
            if guidedTestId == list.id .. "." .. step.stepNumber then return list.id end
        end
    end
    error("Provider advanced an unknown guided-test entry: " .. tostring(guidedTestId))
end

function addon.AdvanceGuidedTestEntry(reviewId, guidedTestId)
    local context = activeContext
    if not context or context.report.state ~= "in-progress" or context.report.reviewId ~= reviewId then return end
    local listId = FindListId(context, guidedTestId)
    local state = addon.GetGuidedTestState(listId)
    local advanced = state.advance(reviewId, guidedTestId)
    if advanced then AggregateProgress(context, reviewId) end
    addon.RefreshLibraryTests()
end

function addon.GetActiveTestContext()
    return activeContext
end

local function MakeRemote(context, reviewId)
    return {
        advanceTestEntry = function(entryId)
            local current = activeContext
            if not current or current.target ~= context.target or current.report.reviewId ~= reviewId then return end
            if entryId == "unitTests" then
                local result = current.suite.unitSuite
                if not IsValidResult(result) or result.reviewId ~= reviewId or not IsCompleteResult(result) then
                    error("Provider completed unit tests with malformed results.")
                end
                AggregateProgress(current, reviewId)
                addon.RefreshLibraryTests()
                return
            end
            addon.AdvanceGuidedTestEntry(reviewId, entryId)
        end,
    }
end

local function BindInProgressContext(context)
    local current = activeContext
    if current and current.target == context.target
        and current.provider == context.provider
        and current.report.reviewId == context.report.reviewId
        and current.remoteBound then
        context.remoteBound = true
        activeContext = context
        return
    end
    InvalidateActiveContext()
    activeContext = context
    context.remoteBound = true
    context.remote = MakeRemote(context, context.report.reviewId)
    context.provider.SetRemote(context.remote)
    addon.reviewId = context.report.reviewId
    addon.SetReviewRoundActive(true)
end

local function ShowUnsupported(contextName, state, message)
    local window = TimsPrivateTestSuiteWindow
    InvalidateActiveContext()
    window:GetNamedChild("TargetName"):SetText(contextName)
    window:GetNamedChild("TargetStatus"):SetText(
        state == "unloaded" and (contextName .. " not loaded")
            or state == "unsupported" and "not enabled for testing"
            or state == "selection" and "Select one of your addons"
            or "Provider error")
    window:GetNamedChild("StartRound"):SetHidden(true)
    window:GetNamedChild("TestSectionHeading"):SetHidden(true)
    window:GetNamedChild("TestsList"):SetHidden(true)
    window:GetNamedChild("UtilitiesHeading"):SetHidden(true)
    window:GetNamedChild("UtilitiesList"):SetHidden(true)
    SetRowsHidden(testRows, 1)
    SetRowsHidden(utilityRows, 1)
    SetResult(state == "error" and message or "")
end

local function RefreshTargetDropdown()
    local container = TimsPrivateTestSuiteWindow:GetNamedChild("TargetDropdown")
    local combo = ZO_ComboBox_ObjectFromContainer(container)
    combo:ClearItems()
    combo:SetSortsItems(false)
    local selectedName = addon.GetSelectedTestTarget()
    local selectedItem
    local optedIn, notOptedIn = {}, {}
    for _, target in ipairs(addon.GetTestTargets()) do
        local diagnostics = target.loaded and _G[target.name .. "_Diagnostics"]
        local suite = type(diagnostics) == "table" and diagnostics.releaseSuite
        local group = type(suite) == "table" and suite.testEntries ~= nil and optedIn or notOptedIn
        group[#group + 1] = target
    end
    local function SortTargets(a, b)
        local left, right = string.lower(a.name), string.lower(b.name)
        return left == right and a.name < b.name or left < right
    end
    local function AddTargets(targets)
        table.sort(targets, SortTargets)
        for _, target in ipairs(targets) do
            local name = target.name
            local text = target.loaded and name or (name .. " (not loaded)")
            local item = combo:CreateItemEntry(text, function()
                addon.SetSelectedTestTarget(name)
                addon.RefreshLibraryTests()
            end)
            combo:AddItem(item)
            if name == selectedName then selectedItem = item end
        end
    end
    AddTargets(optedIn)
    if #optedIn > 0 and #notOptedIn > 0 then
        combo:AddItem(combo:CreateItemEntry("----------------", nil, false))
    end
    AddTargets(notOptedIn)
    if selectedItem then
        combo:SelectItem(selectedItem, true)
        return true
    end
    combo:SetSelectedItemText("Select an addon")
    return false
end

function addon.RunSelectedUnitTests()
    local context = activeContext
    if not context or context.report.state ~= "in-progress" or not addon.reviewId then
        SetResult("Start a review before running unit tests.")
        return
    end
    local ok, failure = pcall(context.provider.TriggerUnitTests, context.report.reviewId)
    if not ok then SetResult("Unit tests did not complete: " .. tostring(failure)) end
end

function addon.TriggerSelectedUtility(triggerId)
    local context = activeContext
    if not context then
        SetResult("The selected provider is unavailable.")
        return
    end
    local ok, failure = pcall(context.provider.TriggerUI, triggerId)
    if not ok then SetResult("The UI trigger failed: " .. tostring(failure)) end
end

local function IsReviewIdInUse(context, reviewId)
    if context.suite.testReportsReviewId == reviewId then return true end
    local unitSuite = context.suite.unitSuite
    if unitSuite and unitSuite.reviewId == reviewId then return true end
    for _, result in pairs(context.suite.guidedTestLists) do
        if result.reviewId == reviewId then return true end
    end
    return false
end

local function StartReviewRound()
    local context = activeContext
    if not context then
        SetResult("The selected provider is unavailable.")
        return
    end
    local apiVersion = GetAPIVersion()
    assert(type(apiVersion) == "number" and apiVersion % 1 == 0 and apiVersion > 0,
        "GetAPIVersion must return a positive integer")
    local timestamp, gameTime = GetTimeStamp(), GetGameTimeMilliseconds()
    assert(type(timestamp) == "number" and timestamp % 1 == 0 and timestamp >= 0,
        "GetTimeStamp must return a non-negative integer")
    assert(type(gameTime) == "number" and gameTime % 1 == 0 and gameTime >= 0,
        "GetGameTimeMilliseconds must return a non-negative integer")
    local reviewId
    repeat
        roundCounter = roundCounter + 1
        reviewId = string.format("%d-%d-%d", timestamp, gameTime, roundCounter)
    until not IsReviewIdInUse(context, reviewId)

    InvalidateActiveContext()
    local remoteContext = {
        target = context.target,
        library = context.library,
        diagnostics = context.diagnostics,
        suite = context.suite,
        provider = context.provider,
        entries = context.entries,
        report = { state = "in-progress", reviewId = reviewId, apiVersion = apiVersion },
        remoteBound = true,
    }
    remoteContext.remote = MakeRemote(remoteContext, reviewId)
    local ok, failure = pcall(remoteContext.provider.SetRemote, remoteContext.remote)
    if not ok then
        SetResult("Could not register the review callback: " .. tostring(failure))
        return
    end
    ok, failure = pcall(remoteContext.provider.beginReviewProgress, reviewId, apiVersion)
    if not ok then
        remoteContext.provider.SetRemote({ advanceTestEntry = function() end })
        SetResult("Could not start the review report: " .. tostring(failure))
        return
    end
    remoteContext.report.line = remoteContext.suite.testReports
    activeContext = remoteContext
    addon.reviewId = reviewId
    addon.SetReviewRoundActive(true)
    SetResult("Review started: " .. reviewId)
    addon.RefreshLibraryTests()
end

function addon.RefreshLibraryTests()
    local window = TimsPrivateTestSuiteWindow
    if not setupReady then
        ShowUnsupported("Test target", "error",
            "Invalid tester settings; repair the saved data before selecting a test target.")
        ZO_ComboBox_ObjectFromContainer(window:GetNamedChild("TargetDropdown")):SetEnabled(false)
        return
    end
    local hasSelection = RefreshTargetDropdown()
    ZO_ComboBox_ObjectFromContainer(window:GetNamedChild("TargetDropdown")):SetEnabled(true)
    if not hasSelection then
        ShowUnsupported("Test target", "selection")
        return
    end
    local targetName = addon.GetSelectedTestTarget()
    local context, state, message = ResolveProvider(targetName)
    if state ~= "valid" then
        ShowUnsupported(targetName, state, message)
        return
    end

    if context.report.state == "in-progress" then
        BindInProgressContext(context)
    else
        if activeContext then InvalidateActiveContext() end
        activeContext = context
        addon.reviewId = nil
    end

    window:GetNamedChild("TargetName"):SetText(targetName)
    window:GetNamedChild("TargetStatus"):SetText(context.report.line or "")
    local start = window:GetNamedChild("StartRound")
    start:SetHidden(false)
    start:SetEnabled(true)
    start:SetText(context.report.state == "in-progress" and "Restart Review"
        or context.report.state == "complete" and "Start New Review" or "Start Review")
    window:GetNamedChild("TestSectionHeading"):SetText("Tests")
    RefreshRows(context)
end

function addon.InitializeLibraryTests(isSetupReady, setupError)
    setupReady = isSetupReady
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("StartRound"):SetHandler("OnClicked", StartReviewRound)
    if not setupReady then
        ShowUnsupported("Test target", "error", setupError or "Invalid tester settings.")
        ZO_ComboBox_ObjectFromContainer(window:GetNamedChild("TargetDropdown")):SetEnabled(false)
        return
    end
    addon.RefreshLibraryTests()
end
