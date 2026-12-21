local addon = TimsPrivateTestSuite
local roundActive = false
local definitions, stepIndex
local finished = false
local attemptGeneration = 0
local actionMessage

local function Context()
    return addon.GetActiveTestContext()
end

local function ValidArray(values, validate)
    if type(values) ~= "table" then return false end
    local count = 0
    for key in pairs(values) do
        if type(key) ~= "number" or key % 1 ~= 0 or key < 1 then return false end
        count = count + 1
    end
    if count ~= #values then return false end
    for position = 1, #values do
        if not validate(values[position], position) then return false end
    end
    return true
end

function addon.ValidateGuidedTestEntries(entries)
    if type(entries) ~= "table" then return false, "The provider test-entry marker is malformed." end
    local triggerIds = {}
    if not ValidArray(entries.uiTriggers, function(trigger)
        if type(trigger) ~= "table" or type(trigger.id) ~= "string" or trigger.id == ""
            or type(trigger.label) ~= "string" or trigger.label == "" or triggerIds[trigger.id] then
            return false
        end
        triggerIds[trigger.id] = true
        return true
    end) then
        return false, "The provider returned invalid UI-trigger definitions."
    end
    local listIds = {}
    if not ValidArray(entries.guidedTestLists, function(list)
        if type(list) ~= "table" or type(list.id) ~= "string" or list.id == ""
            or list.id == "unitTests" or listIds[list.id]
            or type(list.label) ~= "string" or list.label == "" then
            return false
        end
        if not ValidArray(list.guidedTests, function(step, position)
            if type(step) ~= "table" or step.stepNumber ~= position
                or type(step.label) ~= "string" or step.label == ""
                or (step.triggerId ~= nil
                    and (type(step.triggerId) ~= "string" or not triggerIds[step.triggerId])) then
                return false
            end
            local actions = {}
            return ValidArray(step.actions, function(action)
                if (action ~= "run" and action ~= "pass" and action ~= "fail") or actions[action] then
                    return false
                end
                actions[action] = true
                return true
            end) and #step.actions > 0
        end) or #list.guidedTests == 0 then
            return false
        end
        listIds[list.id] = true
        return true
    end) then
        return false, "The provider returned an invalid guided-test list."
    end
    return true
end

local function IsValidResult(result, list)
    if type(result) ~= "table" or type(result.reviewId) ~= "string" or result.reviewId == ""
        or type(result.passed) ~= "number" or result.passed % 1 ~= 0 or result.passed < 0
        or type(result.total) ~= "number" or result.total % 1 ~= 0 or result.total < 1
        or result.total ~= #list.guidedTests or result.passed > result.total
        or not ValidArray(result.failures, function(failure)
            return type(failure) == "string" and failure ~= ""
        end) or #result.failures > result.total - result.passed then
        return false
    end
    return result.nextStepNumber == nil
        or (type(result.nextStepNumber) == "number" and result.nextStepNumber % 1 == 0
            and result.nextStepNumber >= 1 and result.nextStepNumber <= #list.guidedTests + 1
            and result.nextStepNumber - 1 == result.passed + #result.failures)
end

local function CurrentStep()
    if not definitions or finished then return nil end
    return definitions.guidedTests[stepIndex]
end

local function SetStatus(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function UpdateControls()
    local window = TimsPrivateTestSuiteWindow
    local compact = TimsPrivateTestSuiteMinimized
    local step = CurrentStep()
    local actions = step and step.actions or {}
    local canRun, canPass, canFail = false, false, false
    for _, action in ipairs(actions) do
        if action == "run" then canRun = true end
        if action == "pass" then canPass = true end
        if action == "fail" then canFail = true end
    end
    compact:GetNamedChild("FailureNote"):SetHidden(not step or not canFail)
    compact:GetNamedChild("FailureNoteBackdrop"):SetHidden(not step or not canFail)
    compact:GetNamedChild("Run"):SetHidden(not step or not canRun)
    compact:GetNamedChild("Pass"):SetHidden(not step or not canPass)
    compact:GetNamedChild("Fail"):SetHidden(not step or not canFail)
    if not step then
        compact:GetNamedChild("Title"):SetText(finished and "Guided tests complete" or "Tim's Private Test Suite")
        compact:GetNamedChild("Instructions"):SetText("")
        return
    end
    compact:GetNamedChild("Run"):SetEnabled(true)
    compact:GetNamedChild("Pass"):SetEnabled(true)
    compact:GetNamedChild("Fail"):SetEnabled(true)
    compact:GetNamedChild("Run"):SetText("Run")
    compact:GetNamedChild("Title"):SetText(string.format(
        "Test %d/%d: %s", stepIndex, #definitions.guidedTests, definitions.label))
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

local function StartCurrentStep()
    local step = CurrentStep()
    if not step then Finish(); return end
    local context = Context()
    assert(context and roundActive and addon.reviewId == context.report.reviewId,
        "Guided test provider became unavailable")
    local guidedTestId = definitions.id .. "." .. step.stepNumber
    attemptGeneration = attemptGeneration + 1
    local attempt = attemptGeneration
    actionMessage = nil
    TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):SetText("")
    addon.SetGuidedMode(true, true)
    UpdateControls()
    local ok, failure = pcall(context.provider.TriggerTestStep, addon.reviewId, guidedTestId)
    if not ok and attempt == attemptGeneration and addon.reviewId == context.report.reviewId then
        actionMessage = "Could not start guided test: " .. tostring(failure)
        UpdateControls()
    end
end

function addon.StartGuidedTestList(listId)
    local context = Context()
    if not context or context.report.state ~= "in-progress" or not roundActive then
        SetStatus("Start a review before running guided tests.")
        return
    end
    local selected
    for _, list in ipairs(context.entries.guidedTestLists) do
        if list.id == listId then selected = list; break end
    end
    assert(selected ~= nil, "The selected guided-test list is not declared by its provider.")

    definitions = selected
    actionMessage = nil
    finished = false
    local result = context.suite.guidedTestLists[listId]
    if result and result.reviewId == addon.reviewId then
        assert(IsValidResult(result, selected), "The matching guided-test result is malformed.")
        assert(result.nextStepNumber ~= nil,
            "The matching in-progress guided-test result has no migrated cursor.")
        stepIndex = result.nextStepNumber
    else
        stepIndex = 1
    end
    if stepIndex > #definitions.guidedTests then
        finished = true
        attemptGeneration = attemptGeneration + 1
        addon.SetGuidedMode(false, true)
        UpdateControls()
        return
    end
    if not TimsPrivateTestSuiteWindow:IsControlHidden() then
        addon.SetGuidedMode(false, true)
    end
    StartCurrentStep()
end

function addon.GetGuidedTestState(listId)
    return {
        advance = function(reviewId, guidedTestId)
            if addon.reviewId ~= reviewId or not roundActive then return false, false end
            if not definitions or definitions.id ~= listId then return false, false end
            local step = CurrentStep()
            if not step or guidedTestId ~= listId .. "." .. step.stepNumber then return false, false end
            local context = Context()
            assert(context and context.report.reviewId == reviewId,
                "The active guided-test context changed during a callback.")
            local result = context.suite.guidedTestLists[listId]
            assert(IsValidResult(result, definitions) and result.reviewId == reviewId
                and result.nextStepNumber == step.stepNumber + 1,
                "Provider completed a guided step with malformed results or cursor.")
            local passedEntry = result.nextStepNumber == #definitions.guidedTests + 1
                and result.passed == result.total and #result.failures == 0
            if result.nextStepNumber <= #definitions.guidedTests then
                stepIndex = result.nextStepNumber
                StartCurrentStep()
            else
                Finish()
            end
            return true, passedEntry
        end,
    }
end

local function RunCurrent()
    local step = CurrentStep()
    if not step or not addon.reviewId then return end
    local hasRun = false
    for _, action in ipairs(step.actions) do
        if action == "run" then hasRun = true end
    end
    if not hasRun then return end
    local context = Context()
    assert(context ~= nil, "Guided test provider became unavailable")
    local guidedTestId = definitions.id .. "." .. step.stepNumber
    attemptGeneration = attemptGeneration + 1
    actionMessage = nil
    UpdateControls()
    local ok, failure = pcall(context.provider.TriggerTestStep, addon.reviewId, guidedTestId)
    if not ok then
        actionMessage = "Could not rerun guided test: " .. tostring(failure)
        UpdateControls()
    end
end

local function CompleteTest(action)
    local step = CurrentStep()
    if not step or not addon.reviewId then return end
    local context = Context()
    assert(context ~= nil, "Guided test provider became unavailable")
    local guidedTestId = definitions.id .. "." .. step.stepNumber
    local ok, accepted, reason
    if action == "pass" then
        ok, accepted, reason = pcall(context.provider.onPass, addon.reviewId, guidedTestId)
    else
        local text = TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):GetText()
        ok, accepted, reason = pcall(context.provider.onFail, addon.reviewId, guidedTestId, text)
    end
    if not ok then
        actionMessage = "Could not record guided-test outcome: " .. tostring(accepted)
    elseif not accepted then
        actionMessage = reason
    else
        return
    end
    UpdateControls()
end

function addon.SetReviewRoundActive(active)
    assert(type(active) == "boolean", "Review-round state must be boolean")
    if not active or definitions then addon.SetGuidedMode(false, true) end
    roundActive = active
    definitions, stepIndex = nil, nil
    finished = false
    actionMessage = nil
    attemptGeneration = attemptGeneration + 1
    UpdateControls()
end

function addon.InitializeGuidedTests()
    local compact = TimsPrivateTestSuiteMinimized
    compact:GetNamedChild("Run"):SetHandler("OnClicked", RunCurrent)
    compact:GetNamedChild("Pass"):SetHandler("OnClicked", function() CompleteTest("pass") end)
    compact:GetNamedChild("Fail"):SetHandler("OnClicked", function() CompleteTest("fail") end)
    UpdateControls()
end
