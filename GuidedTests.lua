local addon = TimsPrivateTestSuite
local ready = false
local roundActive = false
local definitions, listIndex, stepIndex
local finished = false
local attemptGeneration = 0
local actionMessage

local function Provider()
    local library = LibTimsUtilities
    if not ready or type(library) ~= "table" or type(library.reviewtests) ~= "table"
        or type(library.Diagnostics) ~= "table" or type(library.Diagnostics.releaseSuite) ~= "table" then
        return nil
    end
    local provider = library.reviewtests
    if type(provider.TriggerTestStep) ~= "function" or type(provider.onPass) ~= "function"
        or type(provider.onFail) ~= "function" then
        return nil
    end
    return library, provider
end

local function CurrentStep()
    if not definitions or finished then return nil end
    local list = definitions[listIndex]
    return list, list and list.guidedTests[stepIndex]
end

function addon.GuidedTestsSupported()
    local library = Provider()
    if not library then return false end
    local entries = library.Diagnostics.releaseSuite.testEntries
    return type(entries) == "table" and type(entries.guidedTestLists) == "table"
        and #entries.guidedTestLists > 0
end

function addon.GuidedTestsAvailable()
    return addon.GuidedTestsSupported() and roundActive and (not definitions or finished)
end

local function SetStatus(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function ValidResult(result, reviewId)
    if type(result) ~= "table" or result.reviewId ~= reviewId
        or type(result.passed) ~= "number" or result.passed % 1 ~= 0 or result.passed < 0
        or type(result.total) ~= "number" or result.total % 1 ~= 0 or result.total < 1
        or result.passed > result.total or type(result.failures) ~= "table" then
        return false
    end
    for index = 1, #result.failures do
        if type(result.failures[index]) ~= "string" or result.failures[index] == "" then return false end
    end
    for index in pairs(result.failures) do
        if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #result.failures then
            return false
        end
    end
    return #result.failures <= result.total - result.passed
end

local function UpdateControls()
    local window = TimsPrivateTestSuiteWindow
    local compact = TimsPrivateTestSuiteMinimized
    local available = addon.GuidedTestsAvailable()
    local list, step = CurrentStep()
    local current = step ~= nil
    local library = Provider()
    local status = "Nothing new"
    if not Provider() then
        status = "Unavailable"
    elseif definitions and finished then
        local passed = 0
        for _, testList in ipairs(definitions) do
            local result = library.Diagnostics.releaseSuite.guidedTestLists[testList.id]
            if ValidResult(result, addon.reviewId) then
                passed = passed + result.passed
            end
        end
        status = string.format("%d guided tests passed", passed)
    elseif current then
        local result = library.Diagnostics.releaseSuite.guidedTestLists[list.id]
        if ValidResult(result, addon.reviewId) then
            status = string.format("%d/%d passed", result.passed, result.total)
        elseif type(result) == "table" and result.reviewId == addon.reviewId then
            status = "Invalid result data"
        end
    end
    window:GetNamedChild("GuidedResult"):SetText(status)
    window:GetNamedChild("Guided"):SetEnabled(available)
    local actions = step and step.actions or {}
    local canRun, canPass, canFail = false, false, false
    for _, action in ipairs(actions) do
        if action == "run" then canRun = true end
        if action == "pass" then canPass = true end
        if action == "fail" then canFail = true end
    end
    compact:GetNamedChild("FailureNote"):SetHidden(not current or not canFail)
    compact:GetNamedChild("FailureNoteBackdrop"):SetHidden(not current or not canFail)
    compact:GetNamedChild("Run"):SetHidden(not current or not canRun)
    compact:GetNamedChild("Pass"):SetHidden(not current or not canPass)
    compact:GetNamedChild("Fail"):SetHidden(not current or not canFail)
    if not current then
        compact:GetNamedChild("Title"):SetText(finished and "Guided tests complete" or "Tim's Private Test Suite")
        compact:GetNamedChild("Instructions"):SetText("")
        return
    end
    compact:GetNamedChild("Run"):SetEnabled(true)
    compact:GetNamedChild("Pass"):SetEnabled(true)
    compact:GetNamedChild("Fail"):SetEnabled(true)
    compact:GetNamedChild("Run"):SetText("Run")
    compact:GetNamedChild("Title"):SetText(string.format(
        "List %d/%d - Test %d/%d: %s", listIndex, #definitions, stepIndex, #list.guidedTests, list.label))
    compact:GetNamedChild("Instructions"):SetText(actionMessage or step.label)
end

function addon.RefreshGuidedTests()
    UpdateControls()
end

local function Finish()
    finished = true
    attemptGeneration = attemptGeneration + 1
    actionMessage = nil
    addon.SetGuidedMode(false, true)
    UpdateControls()
    if not TimsPrivateTestSuiteMinimized:IsControlHidden() then addon.ShowWindow() end
end

local function ValidArray(values, validate)
    if type(values) ~= "table" then return false end
    for position = 1, #values do
        if not validate(values[position], position) then return false end
    end
    for position in pairs(values) do
        if type(position) ~= "number" or position % 1 ~= 0 or position < 1 or position > #values then
            return false
        end
    end
    return true
end

local function ValidateDefinitions(entries)
    if type(entries) ~= "table" or type(entries.guidedTestLists) ~= "table"
        or type(entries.uiTriggers) ~= "table" then
        return false, "The library returned malformed test entries."
    end
    local triggerIds = {}
    if not ValidArray(entries.uiTriggers, function(trigger)
        if type(trigger) ~= "table" or type(trigger.id) ~= "string" or trigger.id == ""
            or type(trigger.label) ~= "string" or trigger.label == "" or triggerIds[trigger.id] then
            return false
        end
        triggerIds[trigger.id] = true
        return true
    end) then
        return false, "The library returned invalid UI-trigger definitions."
    end
    local lists, ids = entries.guidedTestLists, {}
    if not ValidArray(lists, function(list)
        if type(list) ~= "table" or type(list.id) ~= "string" or list.id == "unitTests"
            or list.id == "" or ids[list.id] or type(list.label) ~= "string" or list.label == ""
            or not ValidArray(list.guidedTests, function(step, position)
                return type(step) == "table" and step.stepNumber == position
                    and type(step.label) == "string" and step.label ~= ""
                    and (step.triggerId == nil
                        or (type(step.triggerId) == "string" and triggerIds[step.triggerId]))
                    and ValidArray(step.actions, function(action)
                        return action == "run" or action == "pass" or action == "fail"
                    end) and #step.actions > 0
            end) or #list.guidedTests == 0 then
            return false
        end
        ids[list.id] = true
        return true
    end) then
        return false, "The library returned an invalid guided-test list."
    end
    return true
end

local function StartCurrentStep()
    local list, step = CurrentStep()
    if not step then Finish(); return end
    local library, provider = Provider()
    assert(library ~= nil and provider ~= nil, "Guided test provider became unavailable")
    local reviewId = addon.reviewId
    local guidedTestId = list.id .. "." .. step.stepNumber
    attemptGeneration = attemptGeneration + 1
    local attempt = attemptGeneration
    actionMessage = nil
    TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):SetText("")
    addon.SetGuidedMode(true, true)
    UpdateControls()
    local ok, failure = pcall(provider.TriggerTestStep, reviewId, guidedTestId)
    if not ok and attempt == attemptGeneration and addon.reviewId == reviewId then
        actionMessage = "Could not start guided test: " .. tostring(failure)
        UpdateControls()
    end
end

function addon.GetGuidedTestState()
    return {
        advance = function(reviewId, guidedTestId)
            if addon.reviewId ~= reviewId or not roundActive or finished then return false, false end
            local list, step = CurrentStep()
            if not step or guidedTestId ~= list.id .. "." .. step.stepNumber then return false, false end
            local library = Provider()
            if not library then return false, false end
            local result = library.Diagnostics.releaseSuite.guidedTestLists[list.id]
            if not ValidResult(result, reviewId)
                or result.passed + #result.failures ~= step.stepNumber then
                return false, false
            end
            local passedEntry = stepIndex == #list.guidedTests and result.passed == result.total
            if stepIndex < #list.guidedTests then
                stepIndex = stepIndex + 1
            elseif listIndex < #definitions then
                listIndex, stepIndex = listIndex + 1, 1
            else
                Finish()
                return true, passedEntry
            end
            StartCurrentStep()
            return true, passedEntry
        end,
    }
end

local function RunCurrent()
    local list, step = CurrentStep()
    if not step or not addon.reviewId then return end
    local hasRun = false
    for _, action in ipairs(step.actions) do
        if action == "run" then hasRun = true end
    end
    if not hasRun then return end
    local _, provider = Provider()
    assert(provider ~= nil, "Guided test provider became unavailable")
    local guidedTestId = list.id .. "." .. step.stepNumber
    attemptGeneration = attemptGeneration + 1
    actionMessage = nil
    UpdateControls()
    local ok, failure = pcall(provider.TriggerTestStep, addon.reviewId, guidedTestId)
    if not ok then
        actionMessage = "Could not rerun guided test: " .. tostring(failure)
        UpdateControls()
    end
end

local function CompleteTest(action)
    local list, step = CurrentStep()
    if not step or not addon.reviewId then return end
    local _, provider = Provider()
    assert(provider ~= nil, "Guided test provider became unavailable")
    local guidedTestId = list.id .. "." .. step.stepNumber
    if action == "pass" then
        local accepted, reason = provider.onPass(addon.reviewId, guidedTestId)
        if not accepted then
            actionMessage = reason
            UpdateControls()
        end
        return
    end
    local text = TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):GetText()
    local accepted, reason = provider.onFail(addon.reviewId, guidedTestId, text)
    if not accepted then
        actionMessage = reason
        UpdateControls()
    end
end

function addon.SetReviewRoundActive(active)
    assert(type(active) == "boolean", "Review-round state must be boolean")
    if not active or definitions then addon.SetGuidedMode(false, true) end
    roundActive = active
    definitions, listIndex, stepIndex = nil, nil, nil
    finished = false
    actionMessage = nil
    attemptGeneration = attemptGeneration + 1
    UpdateControls()
end

local function StartConfirmed()
    if not addon.reviewId or not roundActive then
        SetStatus("Start a review round before running guided tests.")
        return
    end
    local library = Provider()
    if not library then
        SetStatus("Guided tests are unavailable in the loaded library.")
        return
    end
    local entries = library.Diagnostics.releaseSuite.testEntries
    local valid, failure = ValidateDefinitions(entries)
    if not valid then
        SetStatus(failure)
        return
    end
    if #entries.guidedTestLists == 0 then
        SetStatus("The library exposes no guided test lists.")
        return
    end
    definitions = entries.guidedTestLists
    listIndex, stepIndex = 1, 1
    finished = false
    StartCurrentStep()
end

function addon.InitializeGuidedTests(setupReady)
    ready = setupReady
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("Guided"):SetHandler("OnClicked", StartConfirmed)
    local compact = TimsPrivateTestSuiteMinimized
    compact:GetNamedChild("Run"):SetHandler("OnClicked", RunCurrent)
    compact:GetNamedChild("Pass"):SetHandler("OnClicked", function() CompleteTest("pass") end)
    compact:GetNamedChild("Fail"):SetHandler("OnClicked", function() CompleteTest("fail") end)
    UpdateControls()
end
