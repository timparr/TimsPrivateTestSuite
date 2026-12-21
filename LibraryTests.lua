local addon = TimsPrivateTestSuite
local roundCounter = 0
local unitStatus = "Nothing new"

local function Library()
    local library = LibTimsUtilities
    if type(library) ~= "table" or type(library.reviewtests) ~= "table"
        or type(library.Diagnostics) ~= "table" or type(library.Diagnostics.releaseSuite) ~= "table" then
        return nil
    end
    local provider = library.reviewtests
    if type(provider.SetRemote) ~= "function" or type(provider.TriggerUI) ~= "function"
        or type(provider.TriggerUnitTests) ~= "function" or type(provider.TriggerTestStep) ~= "function"
        or type(provider.onPass) ~= "function" or type(provider.onFail) ~= "function"
        or type(provider.writeReviewProgress) ~= "function" or type(library.CancelObservedTest) ~= "function" then
        return nil
    end
    return library, provider
end

local function Definitions()
    local library = Library()
    if not library then return nil end
    local entries = library.Diagnostics.releaseSuite.testEntries
    if type(entries) ~= "table" or type(entries.guidedTestLists) ~= "table"
        or type(entries.uiTriggers) ~= "table" then
        return nil
    end
    return entries
end

local function HasPickerTrigger()
    local entries = Definitions()
    if not entries then return false end
    for _, trigger in ipairs(entries.uiTriggers) do
        if type(trigger) == "table" and trigger.id == "picker" then return true end
    end
    return false
end

local function SetResult(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function IsValidResult(result, reviewId)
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

local function IsPassingResult(result, reviewId)
    return IsValidResult(result, reviewId) and result.passed == result.total and #result.failures == 0
end

local function AggregateProgress(library, provider, reviewId, apiVersion)
    local releaseSuite = library.Diagnostics.releaseSuite
    local entries = releaseSuite.testEntries
    local passed = 0
    local unitSuite = releaseSuite.unitSuite
    if IsPassingResult(unitSuite, reviewId) then
        passed = passed + 1
    end
    for _, list in ipairs(entries.guidedTestLists) do
        local result = releaseSuite.guidedTestLists[list.id]
        if IsPassingResult(result, reviewId) then
            passed = passed + 1
        end
    end
    provider.writeReviewProgress(reviewId, apiVersion, passed, 1 + #entries.guidedTestLists)
end

function addon.AdvanceGuidedTestEntry(reviewId, guidedTestId, apiVersion)
    if addon.reviewId ~= reviewId then return end
    local guided = addon.GetGuidedTestState()
    if not guided then return end
    local advanced, passedEntry = guided.advance(reviewId, guidedTestId)
    if advanced and passedEntry then
        local library, provider = Library()
        AggregateProgress(library, provider, reviewId, apiVersion)
    end
end

local function StartReviewRound()
    local library, provider = Library()
    if not library then
        SetResult("LibTimsUtilities review-test provider is unavailable.")
        return
    end
    local apiVersion = GetAPIVersion()
    assert(type(apiVersion) == "number" and apiVersion % 1 == 0 and apiVersion > 0,
        "GetAPIVersion must return a positive integer")
    roundCounter = roundCounter + 1
    local reviewId = string.format("%d-%d-%d", GetTimeStamp(), GetGameTimeMilliseconds(), roundCounter)
    addon.reviewId = reviewId
    addon.attemptGeneration = (addon.attemptGeneration or 0) + 1
    unitStatus = "Nothing new"
    local remote = {}
    function remote.advanceTestEntry(stepId)
        if addon.reviewId ~= reviewId then return end
        if stepId == "unitTests" then
            local result = library.Diagnostics.releaseSuite.unitSuite
            if not IsValidResult(result, reviewId) then return end
            local status = result.passed == result.total and "Passed" or "Failed"
            unitStatus = string.format("%s: %d/%d tests passed", status, result.passed, result.total)
            TimsPrivateTestSuiteWindow:GetNamedChild("UnitResult"):SetText(unitStatus)
            if result.passed == result.total then
                AggregateProgress(library, provider, reviewId, apiVersion)
            end
            return
        end
        addon.AdvanceGuidedTestEntry(reviewId, stepId, apiVersion)
    end
    provider.SetRemote(remote)
    library.CancelObservedTest()
    addon.SetReviewRoundActive(true)
    addon.RefreshLibraryTests()
    SetResult("Review round started: " .. reviewId)
end

local function RunUnitTests()
    local library, provider = Library()
    if not library or not addon.reviewId then
        SetResult("Start a review round before running unit tests.")
        return
    end
    local ok, failure = pcall(provider.TriggerUnitTests, addon.reviewId)
    if not ok then
        unitStatus = "Error"
        TimsPrivateTestSuiteWindow:GetNamedChild("UnitResult"):SetText(unitStatus)
        SetResult("Unit tests did not complete: " .. tostring(failure))
    end
end

local function TriggerPicker()
    local _, provider = Library()
    if not provider or not HasPickerTrigger() then
        SetResult("The picker UI trigger is unavailable.")
        return
    end
    local ok, failure = pcall(provider.TriggerUI, "picker")
    if not ok then SetResult("The picker trigger failed: " .. tostring(failure)) end
end

function addon.RefreshLibraryTests()
    local library = Library()
    local loaded = library ~= nil
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("StartRound"):SetEnabled(loaded)
    window:GetNamedChild("Picker"):SetEnabled(loaded and HasPickerTrigger())
    window:GetNamedChild("UnitTests"):SetEnabled(loaded and addon.reviewId ~= nil)
    window:GetNamedChild("UnitResult"):SetText(loaded and unitStatus or "Unavailable")
    window:GetNamedChild("Picker"):SetHidden(not loaded)
    window:GetNamedChild("UnitTests"):SetHidden(not loaded)
    window:GetNamedChild("UnitResult"):SetHidden(not loaded)
    window:GetNamedChild("Guided"):SetHidden(not loaded)
    window:GetNamedChild("GuidedResult"):SetHidden(not loaded)
    addon.RefreshGuidedTests()
end

function addon.InitializeLibraryTests()
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("StartRound"):SetHandler("OnClicked", StartReviewRound)
    window:GetNamedChild("Picker"):SetHandler("OnClicked", TriggerPicker)
    window:GetNamedChild("UnitTests"):SetHandler("OnClicked", RunUnitTests)
    SetResult("Choose a test to begin.")
    addon.RefreshLibraryTests()
end
