local addon = TimsPrivateTestSuite
local unitConfirmDialog = "TIMS_PRIVATE_TEST_SUITE_UNIT_CONFIRM"
local unitStatus

local function PickerAvailable()
    local library = LibTimsUtilities
    if type(library) ~= "table" or type(library.IconPicker) ~= "table" then return false end
    local picker = library.IconPicker
    return type(picker.Open) == "function" and type(picker.IsOpen) == "function"
end

local function SetResult(text)
    addon.lastPickerResult = text
    TimsPrivateTestSuiteWindow:GetNamedChild("Result"):SetText(text)
end

local function UnitTestsAvailable()
    local library = LibTimsUtilities
    return type(library) == "table" and type(library.RunReleaseUnitTests) == "function"
        and type(library.Diagnostics) == "table" and type(library.Diagnostics.releaseSuite) == "table"
end

local function UnitCounts(report)
    if type(report) ~= "string" then return nil end
    local passed, total = report:match("^%d+ | %d+%.%d+%.%d+ | (%d+)/(%d+) tests passed$")
    passed, total = tonumber(passed), tonumber(total)
    if not passed or not total or total < 1 or passed > total then return nil end
    return passed, total
end

local function UpdateAvailability()
    local available = PickerAvailable()
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("Picker"):SetEnabled(available)
    local unitAvailable = UnitTestsAvailable()
    window:GetNamedChild("UnitTests"):SetEnabled(unitAvailable)
    if unitAvailable and (unitStatus == nil or unitStatus == "Unavailable") then
        unitStatus = "Nothing new"
    end
    window:GetNamedChild("UnitResult"):SetText(unitAvailable and unitStatus or "Unavailable")
    addon.RefreshGuidedTests()
    if not available and LibTimsUtilities ~= nil then
        SetResult("LibTimsUtilities picker unavailable")
    end
    return available
end

function addon.RefreshLibraryTests()
    local window = TimsPrivateTestSuiteWindow
    local loaded = LibTimsUtilities ~= nil
    window:GetNamedChild("Picker"):SetHidden(not loaded)
    window:GetNamedChild("UnitTests"):SetHidden(not loaded)
    window:GetNamedChild("UnitResult"):SetHidden(not loaded)
    window:GetNamedChild("Guided"):SetHidden(not loaded)
    window:GetNamedChild("GuidedResult"):SetHidden(not loaded)
    UpdateAvailability()
end

function addon.OnPickerConfirmed(icon, color)
    assert(type(icon) == "string" and icon ~= "", "Picker returned an invalid icon")
    local colorText = "no colour (default)"
    if color ~= nil then
        assert(type(color) == "table" and #color == 4, "Picker returned an invalid colour")
        for index = 1, 4 do
            assert(type(color[index]) == "number", "Picker returned an invalid colour component")
        end
        colorText = string.format("RGBA: %.3f, %.3f, %.3f, %.3f", color[1], color[2], color[3], color[4])
    end
    SetResult("Selected: " .. icon .. "\n" .. colorText)
end

function addon.OnPickerCancelled()
    SetResult("Picker cancelled.")
end

function addon.OpenPickerTest()
    if not UpdateAvailability() then
        SetResult("LibTimsUtilities picker unavailable")
        return
    end
    local picker = LibTimsUtilities.IconPicker
    if picker.IsOpen() then
        SetResult("The icon picker is already in use.")
        return
    end
    picker.Open(
        GuiRoot,
        "Private picker test",
        "esoui/art/icons/item_generic_coinbag.dds",
        { 0.2, 0.6, 1, 1 },
        addon.OnPickerConfirmed,
        addon.OnPickerCancelled
    )
end

local function ShowUnitTestResult(message, status)
    unitStatus = status
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("UnitResult"):SetText(status)
    window:GetNamedChild("Result"):SetText(message)
end

local function RunUnitTestsConfirmed()
    if not UnitTestsAvailable() then
        ShowUnitTestResult("Unit tests did not run: the library test suite is unavailable.", "Unavailable")
        return
    end
    local suite = LibTimsUtilities.Diagnostics.releaseSuite
    local previous = suite.testReports
    local previousDetails = LibTimsUtilities.Diagnostics.unitTestResults
    suite.testReports = nil
    local ok, failure = pcall(LibTimsUtilities.RunReleaseUnitTests)
    local report = suite.testReports
    if not ok then
        suite.testReports = previous
        LibTimsUtilities.Diagnostics.unitTestResults = previousDetails
        ShowUnitTestResult("Unit tests did not complete: " .. tostring(failure), "Error")
        return
    end
    local passed, total = UnitCounts(report)
    if not passed then
        suite.testReports = previous
        LibTimsUtilities.Diagnostics.unitTestResults = previousDetails
        ShowUnitTestResult("Unit tests returned, but no new valid result was recorded.", "Error")
        return
    end
    local status = passed == total and "Passed" or "Failed"
    ShowUnitTestResult(string.format("%s: %d/%d tests passed.", status, passed, total),
        string.format("%d/%d passed", passed, total))
end

function addon.InitializeLibraryTests()
    local window = TimsPrivateTestSuiteWindow
    window:GetNamedChild("Picker"):SetHandler("OnClicked", addon.OpenPickerTest)
    window:GetNamedChild("UnitTests"):SetHandler("OnClicked", RunUnitTestsConfirmed)
    SetResult("Choose a test to begin.")
end
