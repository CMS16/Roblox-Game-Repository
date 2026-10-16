--!strict
--[[
	ChapterTests.luau
	Studio-only automated test suite and debug commands for Chapter systems.

	=============================================================================
	STUDIO-ONLY TESTING COMMANDS:
	=============================================================================
	  /testchapter  — Runs full headless automated tests for:
	                  a) Remotes existence (Dialogue, Objective, Chapter)
	                  b) Chapter 2 data structure and nextChapterId resolution
	                  c) DialogueManager state machine headless validation
	                  d) ObjectiveManager progression sequence headless validation
	                  Prints PASS or FAIL for each test directly to Output.

	  /testdialogue — Immediately fires 'Dialogue_Terminal' to the calling player
	                  to test the dialogue UI, choice interaction, and player freeze
	                  without having to navigate the map.
	=============================================================================
--]]

local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- Strict Studio-only guard clause
if not RunService:IsStudio() then
	return {}
end

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChapterData = require(Shared:WaitForChild("ChapterData"))
local ChapterRegistry = require(script.Parent:WaitForChild("ChapterRegistry"))
local DialogueManager = require(script.Parent:WaitForChild("DialogueManager"))
local ObjectiveManager = require(script.Parent:WaitForChild("ObjectiveManager"))

local ChapterTests = {}
local isInitialized = false

--[[
	Finds or creates TextChatCommands folder inside TextChatService.
--]]
local function getTextChatCommandsFolder(): Instance
	local folder = TextChatService:FindFirstChild("TextChatCommands")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "TextChatCommands"
		folder.Parent = TextChatService
	end
	return folder
end

--[[
	Test A: Verifies all Dialogue, Objective, and Chapter remotes exist in ReplicatedStorage.Remotes.
--]]
local function testRemotes(): (boolean, string)
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotesFolder then
		return false, "ReplicatedStorage.Remotes folder is missing"
	end

	local expectedRemotes = {
		{ name = "StartDialogue", className = "RemoteEvent" },
		{ name = "SubmitDialogueChoice", className = "RemoteEvent" },
		{ name = "DialogueFinished", className = "RemoteEvent" },
		{ name = "DialogueOpened", className = "RemoteEvent" },
		{ name = "ObjectiveUpdate", className = "RemoteEvent" },
		{ name = "PlayChapter", className = "RemoteFunction" },
		{ name = "LeaveChapter", className = "RemoteFunction" },
		{ name = "ChapterLifecycle", className = "RemoteEvent" },
	}

	local missing: { string } = {}
	for _, expected in ipairs(expectedRemotes) do
		local inst = remotesFolder:FindFirstChild(expected.name)
		if not inst then
			table.insert(missing, string.format("%s (missing)", expected.name))
		elseif not inst:IsA(expected.className) then
			table.insert(missing, string.format("%s (expected %s, got %s)", expected.name, expected.className, inst.ClassName))
		end
	end

	if #missing > 0 then
		return false, "Missing or invalid remotes: " .. table.concat(missing, ", ")
	end

	return true, "All Dialogue, Objective, and Chapter remotes exist in ReplicatedStorage.Remotes"
end

--[[
	Test B: Validates Chapter 2 data structure and nextChapterId resolution.
--]]
local function testChapterData(): (boolean, string)
	local ok, config = pcall(function()
		return ChapterRegistry.GetConfig(2)
	end)
	if not ok or not config then
		return false, "Failed to load Chapter 2 config from ChapterRegistry"
	end

	if not config.objectives or #config.objectives == 0 then
		return false, "Chapter 2 has no objectives defined"
	end

	-- Verify every objective
	for idx, obj in ipairs(config.objectives) do
		if not obj.id or #obj.id == 0 then
			return false, string.format("Objective %d is missing an id", idx)
		end
		if not obj.description or #obj.description == 0 then
			return false, string.format("Objective '%s' is missing a description", obj.id)
		end
		if obj.objectiveType ~= "GoTo" and obj.objectiveType ~= "Interact" and obj.objectiveType ~= "Wait" then
			return false, string.format("Objective '%s' has invalid objectiveType '%s'", obj.id, tostring(obj.objectiveType))
		end
		if obj.objectiveType == "GoTo" and not obj.targetPartName then
			return false, string.format("GoTo Objective '%s' is missing targetPartName", obj.id)
		end
		if obj.objectiveType == "Interact" and not obj.promptPartName then
			return false, string.format("Interact Objective '%s' is missing promptPartName", obj.id)
		end
		if obj.dialogueId then
			if not config.dialogues or not config.dialogues[obj.dialogueId] then
				return false, string.format("Objective '%s' references nonexistent dialogueId '%s'", obj.id, obj.dialogueId)
			end
		end
	end

	-- Verify dialogues
	if not config.dialogues then
		return false, "Chapter 2 dialogues table is missing"
	end
	for dId, dDef in pairs(config.dialogues) do
		if not dDef.lines or #dDef.lines == 0 then
			return false, string.format("Dialogue '%s' has no lines", dId)
		end
		if dDef.choices then
			for cIdx, choice in ipairs(dDef.choices) do
				if not choice.id or not choice.text then
					return false, string.format("Dialogue '%s' choice %d missing id or text", dId, cIdx)
				end
			end
		end
	end

	-- Verify nextChapterId resolution
	local chapterMeta = ChapterData.GetChapterById(2)
	if not chapterMeta then
		return false, "Chapter 2 not found in ChapterData catalog"
	end
	if chapterMeta.nextChapterId ~= nil then
		local nextChapter = ChapterData.GetChapterById(chapterMeta.nextChapterId)
		if not nextChapter then
			return false, string.format("nextChapterId (%d) does not resolve to an existing chapter in ChapterData", chapterMeta.nextChapterId)
		end
	end

	return true, "Chapter 2 configuration, objectives, dialogues, and nextChapterId are valid"
end

--[[
	Runs the entire /testchapter suite and logs results clearly.
--]]
function ChapterTests.RunChapterTests()
	print("\n========================================================")
	print("[ChapterTests] RUNNING CHAPTER AUTOMATED TEST SUITE")
	print("========================================================")

	local allPassed = true

	-- Test A: Remotes
	local remotesOk, remotesMsg = testRemotes()
	if remotesOk then
		print("[PASS] Test A (Remotes): " .. remotesMsg)
	else
		allPassed = false
		warn("[FAIL] Test A (Remotes): " .. remotesMsg)
	end

	-- Test B: Chapter Data
	local dataOk, dataMsg = testChapterData()
	if dataOk then
		print("[PASS] Test B (Chapter Data): " .. dataMsg)
	else
		allPassed = false
		warn("[FAIL] Test B (Chapter Data): " .. dataMsg)
	end

	-- Test C: Dialogue State Machine
	local diaOk, diaMsg = DialogueManager.RunHeadlessTest()
	if diaOk then
		print("[PASS] Test C (Dialogue State Machine): " .. diaMsg)
	else
		allPassed = false
		warn("[FAIL] Test C (Dialogue State Machine): " .. diaMsg)
	end

	-- Test D: Objective Sequence
	local config = ChapterRegistry.GetConfig(2)
	local objOk, objMsg = ObjectiveManager.RunHeadlessTest(config)
	if objOk then
		print("[PASS] Test D (Objective Sequence): " .. objMsg)
	else
		allPassed = false
		warn("[FAIL] Test D (Objective Sequence): " .. objMsg)
	end

	print("========================================================")
	if allPassed then
		print("[ChapterTests] ALL 4 TESTS PASSED SUCCESSFULLY!")
	else
		warn("[ChapterTests] SOME TESTS FAILED. See output above for details.")
	end
	print("========================================================\n")
end

--[[
	Runs /testdialogue for calling player.
--]]
function ChapterTests.RunTestDialogue(player: Player)
	print(string.format("[ChapterTests] Triggering test dialogue 'Dialogue_Terminal' for %s...", player.Name))

	-- Ensure dialogue remotes exist
	DialogueManager.ensureRemotes()

	-- Ensure Chapter 2 is active in DialogueManager so dialogues table is loaded
	local config = ChapterRegistry.GetConfig(2)
	local mockSave = {
		SetChoiceFlag = function(_self: any, p: Player, k: string, v: any)
			print(string.format("[ChapterTests] [TEST CHOICE] Player %s set flag '%s' = %s", p.Name, k, tostring(v)))
		end,
	}
	DialogueManager.Init(config, mockSave)

	DialogueManager.PlayDialogue(player, "Dialogue_Terminal", function()
		print(string.format("[ChapterTests] Dialogue_Terminal completed successfully for %s.", player.Name))
	end, function()
		warn(string.format("[ChapterTests] Dialogue_Terminal timeout fallback triggered for %s.", player.Name))
	end)
end

--[[
	Registers /testchapter and /testdialogue chat commands.
--]]
function ChapterTests.Init()
	if isInitialized then return end
	isInitialized = true

	print("[ChapterTests] Initializing Studio test commands (/testchapter, /testdialogue)...")

	local commandsFolder = getTextChatCommandsFolder()

	-- 1. /testchapter command
	local testChapterCmd = commandsFolder:FindFirstChild("TestChapterCommand") :: TextChatCommand?
	if not testChapterCmd then
		testChapterCmd = Instance.new("TextChatCommand")
		testChapterCmd.Name = "TestChapterCommand"
		testChapterCmd.PrimaryAlias = "/testchapter"
		testChapterCmd.SecondaryAlias = "/runtests"
		testChapterCmd.Parent = commandsFolder
	end

	testChapterCmd.Triggered:Connect(function(_textSource: TextSource, _rawText: string)
		ChapterTests.RunChapterTests()
	end)

	-- 2. /testdialogue command
	local testDialogueCmd = commandsFolder:FindFirstChild("TestDialogueCommand") :: TextChatCommand?
	if not testDialogueCmd then
		testDialogueCmd = Instance.new("TextChatCommand")
		testDialogueCmd.Name = "TestDialogueCommand"
		testDialogueCmd.PrimaryAlias = "/testdialogue"
		testDialogueCmd.SecondaryAlias = ""
		testDialogueCmd.Parent = commandsFolder
	end

	testDialogueCmd.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		ChapterTests.RunTestDialogue(player)
	end)

	-- 3. Fallback listener via player.Chatted (for LegacyChat compatibility in Studio)
	local function hookPlayerChatted(player: Player)
		player.Chatted:Connect(function(message: string)
			local clean = string.lower(string.gsub(message, "^%s*(.-)%s*$", "%1"))
			if clean == "/testchapter" or clean == "/runtests" then
				ChapterTests.RunChapterTests()
			elseif clean == "/testdialogue" then
				ChapterTests.RunTestDialogue(player)
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayerChatted(player)
	end
	Players.PlayerAdded:Connect(hookPlayerChatted)

	print("[ChapterTests] Registered: /testchapter, /testdialogue (Studio-only)")
end

return ChapterTests
