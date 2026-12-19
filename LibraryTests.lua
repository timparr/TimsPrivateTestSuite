local addon = TimsPrivateTestSuite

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

local function UpdateAvailability()
    local available = PickerAvailable()
    TimsPrivateTestSuiteWindow:GetNamedChild("Picker"):SetEnabled(available)
    if not available then SetResult("LibTimsUtilities picker unavailable") end
    return available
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
    if not UpdateAvailability() then return end
    local picker = LibTimsUtilities.IconPicker
    if picker.IsOpen() then
        SetResult("The icon picker is already in use.")
        return
    end
    picker.Open(
        TimsPrivateTestSuiteWindow,
        "Private picker test",
        "esoui/art/icons/item_generic_coinbag.dds",
        { 0.2, 0.6, 1, 1 },
        addon.OnPickerConfirmed,
        addon.OnPickerCancelled
    )
end

function addon.InitializeLibraryTests()
    TimsPrivateTestSuiteWindow:GetNamedChild("Picker"):SetHandler("OnClicked", addon.OpenPickerTest)
    if UpdateAvailability() then SetResult("Choose a test to begin.") end
end
