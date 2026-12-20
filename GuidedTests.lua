local addon = TimsPrivateTestSuite
local ready = false
local definitions, index, inFlight, observed, finished
local chatHooked, hudHooked, captured
local inventoryScene, inventoryCallback
local actionMessage
local attemptGeneration = 0
local inventoryTest = {
    id = "tester-inventory",
    name = "Tester inventory action",
    instructions = "Open and close your inventory.",
    stopOnFailure = false,
}

local function Available()
    local library = LibTimsUtilities
    return ready and type(library) == "table" and type(library.Version) == "string"
        and library.Version ~= "" and type(library.GetObservedTestDefinitions) == "function"
        and type(library.RunObservedTest) == "function"
        and type(library.CancelObservedTest) == "function"
end

function addon.GuidedTestsAvailable()
    return Available() and not inFlight and (definitions == nil or finished)
end

function addon.GuidedTestsSupported()
    return Available()
end

local function SetStatus(text)
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function IsTestMessage(text)
    return type(text) == "string"
        and (text:find(captured.tag, 1, true) ~= nil or text == "|c00FF00TEST OVER|r")
end

local function InstallHooks()
    if not chatHooked then
        local original = ZO_PreHook(CHAT_ROUTER, "AddDebugMessage", function(_, text)
            if captured and IsTestMessage(text) then
                captured.chat[#captured.chat + 1] = text
            end
        end)
        assert(type(original) == "function", "Chat output hook is unavailable")
        chatHooked = true
    end
    if not hudHooked then
        local original = ZO_PreHook(CENTER_SCREEN_ANNOUNCE, "DisplayMessage", function(_, params)
            if captured then
                local text = params:GetMainText()
                if IsTestMessage(text) then
                    captured.hud[#captured.hud + 1] = { text = text, category = params:GetCategory() }
                end
            end
        end)
        assert(type(original) == "function", "HUD output hook is unavailable")
        hudHooked = true
    end
end

local function CompareOutputs(test, actual)
    for _, channel in ipairs({ "chat", "hud" }) do
        local expected = channel == "chat" and test.expectedChat or test.expectedHud
        local received = actual[channel]
        for position = 1, math.max(#expected, #received) do
            local want, got = expected[position], received[position]
            if channel == "hud" then
                if want and got and want.text == got.text and want.category == got.category then
                    want, got = nil, nil
                else
                    want = want and string.format("%s (category %s)", want.text, tostring(want.category)) or nil
                    got = got and string.format("%s (category %s)", got.text, tostring(got.category)) or nil
                end
            end
            if want ~= got then
                return string.format("%s item %d: expected %q; got %q",
                    channel, position, tostring(want), tostring(got))
            end
        end
    end
end

local function StopInventory()
    if inventoryScene then
        inventoryScene:UnregisterCallback("StateChange", inventoryCallback)
        inventoryScene, inventoryCallback = nil, nil
    end
end

local function UpdateControls()
    local window = TimsPrivateTestSuiteWindow
    local compact = TimsPrivateTestSuiteMinimized
    local active = definitions ~= nil
    local report = ready and addon.GetPrivateSettings().guidedReport
    local status
    if not Available() then
        status = "Unavailable"
    elseif report and report.state == "in-progress" then
        status = active and "In progress" or "Interrupted"
    elseif active and finished then
        local passed = 0
        for _, result in ipairs(report.tests) do
            if result.status == "pass" then passed = passed + 1 end
        end
        status = string.format("%d/%d passed", passed, #report.tests)
    else
        status = "Nothing new"
    end
    window:GetNamedChild("GuidedResult"):SetText(status)
    window:GetNamedChild("Guided"):SetEnabled(addon.GuidedTestsAvailable())
    local current = active and not finished
    local action = current and definitions[index] == inventoryTest
    compact:GetNamedChild("FailureNote"):SetHidden(not current)
    compact:GetNamedChild("FailureNoteBackdrop"):SetHidden(not current)
    for _, name in ipairs({ "Run", "Pass", "Fail" }) do
        compact:GetNamedChild(name):SetHidden(not current or action)
    end
    compact:GetNamedChild("ActionFail"):SetHidden(not action)
    if not current then
        compact:GetNamedChild("Title"):SetText(finished and ("Guided tests: " .. report.outcome)
            or "Tim's Private Test Suite")
        compact:GetNamedChild("Instructions"):SetText("")
        return
    end
    local test, result = definitions[index], report.tests[index]
    compact:GetNamedChild("Run"):SetEnabled(not inFlight)
    compact:GetNamedChild("Pass"):SetEnabled(not inFlight and observed and result.automaticStatus ~= "rate-limit")
    compact:GetNamedChild("Fail"):SetEnabled(not inFlight and observed)
    compact:GetNamedChild("ActionFail"):SetEnabled(action and (inFlight or observed))
    compact:GetNamedChild("Run"):SetText(observed and "Rerun" or "Run")
    local title = string.format("Test %d/%d: %s", index, #definitions, test.name)
    if result.automaticStatus == "pass" then
        title = title .. " | Auto: passed"
    elseif result.automaticStatus == "rate-limit" then
        title = title .. " | Rate limit hit"
    elseif result.automaticStatus == "fail" then
        title = title .. " | Auto: FAILED"
    elseif not action then
        title = title .. (inFlight and " | Auto: checking" or " | Auto: pending")
    end
    compact:GetNamedChild("Title"):SetText(title)
    compact:GetNamedChild("Instructions"):SetText(actionMessage
        or (action and result.automaticStatus == "fail" and result.automaticDetails)
        or test.instructions)
end

function addon.RefreshGuidedTests()
    UpdateControls()
end

local function Finish()
    local report = addon.GetPrivateSettings().guidedReport
    report.state = "complete"
    report.outcome = "pass"
    for _, result in ipairs(report.tests) do
        if result.status ~= "pass" then report.outcome = "fail"; break end
    end
    finished, inFlight, observed = true, false, false
    attemptGeneration = attemptGeneration + 1
    StopInventory()
    captured, actionMessage = nil, nil
    addon.SetGuidedMode(false, true)
    UpdateControls()
    if not TimsPrivateTestSuiteMinimized:IsControlHidden() then addon.ShowWindow() end
end

local RunCurrent

local function AdvanceTest()
    local report = addon.GetPrivateSettings().guidedReport
    local result = report.tests[index]
    local note = TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):GetText()
    result.note = note ~= "" and note or nil
    if index == #definitions or (result.status == "fail" and definitions[index].stopOnFailure) then
        Finish()
        return
    end
    index = index + 1
    observed, actionMessage = false, nil
    TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):SetText("")
    if definitions[index] == inventoryTest then
        RunCurrent()
    else
        addon.SetGuidedMode(true, true)
        UpdateControls()
    end
end

local function CompleteTest(passed)
    assert(definitions ~= nil and not finished and not inFlight and observed, "Guided test has not completed")
    local result = addon.GetPrivateSettings().guidedReport.tests[index]
    assert(not passed or result.automaticStatus ~= "rate-limit", "A rate-limited attempt cannot pass")
    result.humanStatus = passed and "pass" or "fail"
    result.status = passed and result.automaticStatus == "pass" and "pass" or "fail"
    AdvanceTest()
end

local function CompleteAttempt(status, details)
    assert(status == "pass" or type(details) == "string", "An incomplete automatic check requires details")
    inFlight, observed = false, true
    local result = addon.GetPrivateSettings().guidedReport.tests[index]
    result.automaticStatus = status
    result.automaticDetails = details
    captured, actionMessage = nil, nil
    addon.SetGuidedMode(true, true)
    UpdateControls()
end

local function StartInventory()
    if IsInGamepadPreferredMode() then
        CompleteAttempt("fail", "The inventory self-test requires keyboard mode.")
        return
    end
    local scene = SCENE_MANAGER:GetScene("inventory")
    if not scene then
        CompleteAttempt("fail", "The keyboard inventory scene is unavailable.")
        return
    end
    local alreadyOpen = scene:IsShowing()
    local sawShown = false
    local attempt = attemptGeneration
    inventoryScene = scene
    inventoryCallback = function(_, state)
        if attempt ~= attemptGeneration or not inFlight or inventoryScene ~= scene then return end
        if state == SCENE_SHOWN then
            sawShown = true
        elseif state == SCENE_HIDDEN and sawShown then
            StopInventory()
            inFlight = false
            local result = addon.GetPrivateSettings().guidedReport.tests[index]
            result.automaticStatus, result.status = "pass", "pass"
            AdvanceTest()
        elseif state == SCENE_HIDDEN and alreadyOpen then
            alreadyOpen, actionMessage = false, nil
            UpdateControls()
        end
    end
    scene:RegisterCallback("StateChange", inventoryCallback)
    addon.SetGuidedMode(true, false)
    if alreadyOpen then
        actionMessage = "Close, then open and close your inventory."
    elseif SCENE_MANAGER:IsLockedInUIMode() then
        actionMessage = "Close the other UI, then open and close inventory."
    end
    UpdateControls()
end

RunCurrent = function()
    assert(definitions ~= nil and not finished and not inFlight, "Guided test cannot run")
    local test = definitions[index]
    if test ~= inventoryTest and not Available() then
        actionMessage = "Guided tests are unavailable in the loaded library."
        UpdateControls()
        return
    end
    local result = addon.GetPrivateSettings().guidedReport.tests[index]
    result.automaticStatus, result.automaticDetails = nil, nil
    inFlight, observed, actionMessage = true, false, nil
    attemptGeneration = attemptGeneration + 1
    local attempt = attemptGeneration
    UpdateControls()
    if test == inventoryTest then
        StartInventory()
        return
    end
    captured = { chat = {}, hud = {}, tag = test.watchTag }
    local function OnComplete(ok, reason, metadata)
        if attempt ~= attemptGeneration or not inFlight then return end
        if not ok then
            CompleteAttempt("fail", "Test error: " .. tostring(reason))
            return
        end
        if type(metadata) ~= "table" or type(metadata.rateLimitHit) ~= "boolean" then
            CompleteAttempt("fail", "Test returned invalid rate-limit diagnostics.")
            return
        end
        if metadata.rateLimitHit then
            CompleteAttempt("rate-limit", "Rate limit hit")
            return
        end
        local mismatch = CompareOutputs(test, captured)
        CompleteAttempt(mismatch == nil and "pass" or "fail", mismatch)
    end
    local ok, failure = pcall(LibTimsUtilities.RunObservedTest, test.id, OnComplete)
    if not ok then OnComplete(false, failure) end
end

local function ValidArray(values, validate)
    if type(values) ~= "table" then return false end
    for position = 1, #values do
        if not validate(values[position]) then return false end
    end
    for position in pairs(values) do
        if type(position) ~= "number" or position % 1 ~= 0 or position < 1 or position > #values then
            return false
        end
    end
    return true
end

local function StartConfirmed()
    if not Available() then
        SetStatus("Guided tests are unavailable in the loaded library.")
        return
    end
    local ok, tests = pcall(LibTimsUtilities.GetObservedTestDefinitions)
    if not ok then
        SetStatus("Could not load guided tests: " .. tostring(tests))
        return
    end
    if type(tests) ~= "table" or #tests == 0 then
        SetStatus("The library returned no guided tests.")
        return
    end
    local results, ids = {}, {}
    for position = 1, #tests do
        local test = tests[position]
        if type(test) ~= "table" or type(test.id) ~= "string" or test.id == ""
            or type(test.name) ~= "string" or test.name == ""
            or type(test.instructions) ~= "string" or type(test.stopOnFailure) ~= "boolean"
            or type(test.watchTag) ~= "string" or test.watchTag == ""
            or ids[test.id]
            or not ValidArray(test.expectedChat, function(text) return type(text) == "string" end)
            or not ValidArray(test.expectedHud, function(alert)
                return type(alert) == "table" and type(alert.text) == "string"
                    and type(alert.category) == "number"
            end) then
            SetStatus("The library returned an invalid guided test at position " .. position .. ".")
            return
        end
        ids[test.id] = true
        results[position] = { id = test.id, status = "not-run" }
    end
    for position in pairs(tests) do
        if type(position) ~= "number" or position % 1 ~= 0 or position < 1 or position > #tests then
            SetStatus("The library returned an invalid guided test list.")
            return
        end
    end
    if ids[inventoryTest.id] then
        SetStatus("The library returned a conflicting tester inventory test ID.")
        return
    end
    local hooksOk, hookFailure = pcall(InstallHooks)
    if not hooksOk then
        SetStatus("Could not watch test output: " .. tostring(hookFailure))
        return
    end
    tests[#tests + 1] = inventoryTest
    results[#results + 1] = { id = inventoryTest.id, status = "not-run" }
    addon.GetPrivateSettings().guidedReport = {
        state = "in-progress",
        startedAt = GetTimeStamp(),
        libraryVersion = LibTimsUtilities.Version,
        outcome = "pending",
        tests = results,
    }
    definitions, index, inFlight, observed, finished = tests, 1, false, false, false
    attemptGeneration = attemptGeneration + 1
    captured, actionMessage = nil, nil
    StopInventory()
    TimsPrivateTestSuiteMinimized:GetNamedChild("FailureNote"):SetText("")
    addon.SetGuidedMode(true, true)
    UpdateControls()
end

function addon.InitializeGuidedTests(setupReady)
    ready = setupReady
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("Guided"):SetHandler("OnClicked", function()
        assert(definitions == nil or finished, "A guided run is already in progress")
        StartConfirmed()
    end)
    local compact = TimsPrivateTestSuiteMinimized
    compact:GetNamedChild("Run"):SetHandler("OnClicked", RunCurrent)
    compact:GetNamedChild("Pass"):SetHandler("OnClicked", function() CompleteTest(true) end)
    compact:GetNamedChild("Fail"):SetHandler("OnClicked", function() CompleteTest(false) end)
    compact:GetNamedChild("ActionFail"):SetHandler("OnClicked", function()
        assert(definitions ~= nil and definitions[index] == inventoryTest, "No action test is active")
        if inFlight then
            StopInventory()
            attemptGeneration = attemptGeneration + 1
            inFlight, observed, actionMessage = false, true, nil
        end
        CompleteTest(false)
    end)
    UpdateControls()
end
