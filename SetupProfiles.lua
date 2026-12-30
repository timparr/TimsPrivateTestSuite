local addon = TimsPrivateTestSuite

addon.SetupProfiles = {
    own = {
        { name = "InventoryCompanion", label = "InventoryCompanion" },
        { name = "InventoryCompanionTests", label = "InventoryCompanion tests" },
        { name = "AutoNomNom", label = "AutoNomNom" },
        { name = "FlobotsBlameGame", label = "Flobot's Blame Game" },
        { name = "LibTimsUtilities", label = "LibTimsUtilities" },
        { name = "AssistantsAndMore", label = "AssistantsAndMore", unbuilt = true },
        { name = "QuestBlocker", label = "QuestBlocker" },
        { name = "TimCollectibles", label = "TimCollectibles" },
    },
    other = {
        { name = "PerfectPixel", label = "PerfectPixel" },
        { name = "PersonalAssistantBanking", label = "PA Banking" },
        { name = "PersonalAssistantJunk", label = "PA Junk" },
        { name = "PersonalAssistantWorker", label = "PA Worker" },
        { name = "LootLog", label = "Loot Log" },
        { name = "FCOChangeStuff", label = "FCO Change Stuff" },
        { name = "DolgubonsLazyWritCreator", label = "Lazy Writ Creator" },
        { name = "rChat", label = "rChat" },
        { name = "ChatLogger", label = "ChatLogger" },
        { name = "BugCatcher", label = "BugCatcher" },
        { name = "AddonSelector", label = "Addon Selector" },
        { name = "IIfA", label = "Inventory Insight" },
        { name = "CraftStoreFixedAndImproved", label = "CraftStore" },
        { name = "WritWorthy", label = "WritWorthy" },
    },
    optional = {
        FlobotsBlameGame = { "LibTimsUtilities" },
        InventoryCompanion = { "AutoCategory", "TamrielTradeCentre", "FCOItemSaver" },
        TimCollectibles = { "VotansKeybinder" },
    },
}
