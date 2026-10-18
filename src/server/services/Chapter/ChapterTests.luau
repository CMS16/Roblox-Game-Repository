--!strict
--[[
	ChapterTests.luau
	Studio-only automated test suite and debug commands for Chapter systems.

	=============================================================================
	STUDIO-ONLY TESTING COMMANDS:
	=============================================================================
	  /testchapter  — Runs full automated test suite:
	                  a) Remotes existence (Dialogue, Objective, Chapter, Client ping/pong)
	                  b) Chapter 2 data structure and nextChapterId resolution
	                  c) DialogueManager state machine headless validation
	                  d) ObjectiveManager & respawn state machine headless validation
	                  e) Client controllers, listeners, and PlayerGui live ping validation
	                  Prints PASS or FAIL for each test directly to Output.

	  /testclient   — Pings the calling player's client via ClientPing/ClientPong
	                  to verify DialogueController, ObjectiveController, and PlayerGui
	                  are active and listening, printing a full diagnostic report.

	  /testdialogue — Immediately fires 'Dialogue_Terminal' to the calling player
	                  to test the dialogue UI, choice interaction, and player freeze
	                  without having to navigate the map. Asserts confirmation.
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

-- Command deduplication timestamp cache (prevents double-execution from TextChatCommand + Chatted)
local lastCommandExecution: { [string]: number } = {}

local function debounceCommand(userId: number, commandName: string): boolean
	local key = string.format("%d_%s", userId, commandName)
	local now = os.clock()
	if lastCommandExecution[key] and (now - lastCommandExecution[key]) < 0.8 then
		return false
	end
	lastCommandExecution[key] = now
	return true
end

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
	Test A: Verifies all Dialogue, Objective, Chapter, and Ping/Pong remotes exist in ReplicatedStorage.Remotes.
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
		{ name = "ContinueFromChapter", className = "RemoteEvent" },
		{ name = "ClientPing", className = "RemoteEvent" },
		{ name = "ClientPong", className = "RemoteEvent" },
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

	return true, "All Dialogue, Objective, Chapter, and Ping/Pong remotes exist in ReplicatedStorage.Remotes"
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
	Pings a client and waits for ClientPong response containing controller diagnostics.
--]]
local function pingClient(player: Player, timeout: number?): (boolean, any)
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotesFolder then
		return false, "Remotes folder missing"
	end

	local pingEvent = remotesFolder:FindFirstChild("ClientPing") :: RemoteEvent?
	local pongEvent = remotesFolder:FindFirstChild("ClientPong") :: RemoteEvent?
	if not pingEvent or not pongEvent then
		return false, "ClientPing or ClientPong RemoteEvent missing"
	end

	local receivedPong = nil
	local pongConn: RBXScriptConnection? = nil
	pongConn = pongEvent.OnServerEvent:Connect(function(fromPlayer: Player, data: any)
		if fromPlayer == player and typeof(data) == "table" then
			receivedPong = data
		end
	end)

	pingEvent:FireClient(player)

	local startTime = os.clock()
	local maxWait = timeout or 3.0
	while not receivedPong and (os.clock() - startTime) < maxWait do
		task.wait(0.05)
	end

	if pongConn then
		pongConn:Disconnect()
	end

	if not receivedPong then
		return false, "Timeout waiting for ClientPong"
	end

	return true, receivedPong
end

--[[
	Test E: Verifies client controllers and UI are alive via live ping.
--]]
local function testClientControllers(player: Player?): (boolean, string)
	if not player then
		return true, "Headless test run: no player present in Studio session (skipped client ping)"
	end

	local ok, report = pingClient(player, 3.0)
	if not ok then
		return false, "Client did not respond to ClientPing within 3.0s"
	end

	-- Verify DialogueController
	local dia = report.dialogueController
	if not dia or not dia.initialized or not dia.started or not dia.listening then
		return false, string.format("DialogueController invalid state: init=%s, start=%s, listening=%s",
			tostring(dia and dia.initialized), tostring(dia and dia.started), tostring(dia and dia.listening))
	end

	-- Verify ObjectiveController
	local obj = report.objectiveController
	if not obj or not obj.initialized or not obj.started or not obj.listening then
		return false, string.format("ObjectiveController invalid state: init=%s, start=%s, listening=%s",
			tostring(obj and obj.initialized), tostring(obj and obj.started), tostring(obj and obj.listening))
	end

	-- Verify ScreenGuis exist and are enabled
	local gui = report.gui
	if not gui or not gui.dialogueGuiExists or not gui.dialogueGuiEnabled then
		return false, "DialogueGui is missing or not enabled in PlayerGui"
	end
	if not gui.objectiveGuiExists or not gui.objectiveGuiEnabled then
		return false, "ObjectiveGui is missing or not enabled in PlayerGui"
	end

	return true, string.format("Client controllers (DialogueController, ObjectiveController) and PlayerGui verified active for %s", player.Name)
end

--[[
	Runs the entire /testchapter suite (Tests A, B, C, E) and logs results clearly.
--]]
function ChapterTests.RunChapterTests(callingPlayer: Player?)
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

	-- Test D: Objective & Respawn State Machine
	local objConfig = ChapterRegistry.GetConfig(2)
	local objOk, objMsg = ObjectiveManager.RunHeadlessTest(objConfig)
	if objOk then
		print("[PASS] Test D (Objectives & Respawn): " .. objMsg)
	else
		allPassed = false
		warn("[FAIL] Test D (Objectives & Respawn): " .. objMsg)
	end

	-- Test E: Client Controllers & UI Live Check
	local clientPlayer = callingPlayer or Players:GetPlayers()[1]
	local clientOk, clientMsg = testClientControllers(clientPlayer)
	if clientOk then
		print("[PASS] Test E (Client Controllers & UI): " .. clientMsg)
	else
		allPassed = false
		warn("[FAIL] Test E (Client Controllers & UI): " .. clientMsg)
	end

	print("========================================================")
	if allPassed then
		print("[ChapterTests] ALL 5 TESTS PASSED SUCCESSFULLY!")
	else
		warn("[ChapterTests] SOME TESTS FAILED. See output above for details.")
	end
	print("========================================================\n")
end

--[[
	Runs /testclient for calling player, pinging client and printing diagnostic report.
--]]
function ChapterTests.RunTestClient(player: Player)
	print(string.format("\n[ChapterTests] Pinging client controllers for %s...", player.Name))

	DialogueManager.ensureRemotes()

	local ok, report = pingClient(player, 3.0)
	print("────────────────────────────────────────────────────────")
	print(string.format("[ChapterTests] CLIENT DIAGNOSTIC REPORT: %s (UserId: %d)", player.Name, player.UserId))

	if not ok or not report then
		warn(string.format("[FAIL] /testclient: Client failed to respond to ClientPing within 3.0s (%s)", tostring(report)))
		print("────────────────────────────────────────────────────────\n")
		return
	end

	local p = report.player or {}
	local dia = report.dialogueController or {}
	local obj = report.objectiveController or {}
	local gui = report.gui or {}

	print(string.format("  Player: Character: %s | Humanoid: %s",
		p.hasCharacter and "OK" or "None", p.hasHumanoid and "OK" or "None"))
	print(string.format("  DialogueController: Init: %s | Start: %s | Listening: %s | Active: %s",
		dia.initialized and "OK" or "FAIL",
		dia.started and "OK" or "FAIL",
		dia.listening and "OK" or "FAIL",
		tostring(dia.isDialogueActive)))
	print(string.format("  ObjectiveController: Init: %s | Start: %s | Listening: %s | Visible: %s",
		obj.initialized and "OK" or "FAIL",
		obj.started and "OK" or "FAIL",
		obj.listening and "OK" or "FAIL",
		tostring(obj.isVisible)))
	print(string.format("  DialogueGui: Exists: %s | Enabled: %s | Box: %s",
		gui.dialogueGuiExists and "OK" or "FAIL",
		gui.dialogueGuiEnabled and "OK" or "FAIL",
		gui.dialogueBoxExists and "OK" or "FAIL"))
	print(string.format("  ObjectiveGui: Exists: %s | Enabled: %s | HUD: %s",
		gui.objectiveGuiExists and "OK" or "FAIL",
		gui.objectiveGuiEnabled and "OK" or "FAIL",
		gui.objectiveHUDExists and "OK" or "FAIL"))

	local passed = dia.initialized and dia.started and dia.listening
		and obj.initialized and obj.started and obj.listening
		and gui.dialogueGuiExists and gui.dialogueGuiEnabled
		and gui.objectiveGuiExists and gui.objectiveGuiEnabled

	if passed then
		print("[PASS] /testclient: All client controllers, listeners, and UIs verified active.")
	else
		warn("[FAIL] /testclient: One or more client components failed diagnostics.")
	end
	print("────────────────────────────────────────────────────────\n")
end

--[[
	Runs /testdialogue for calling player and validates client confirmation.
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

	local confirmed = false
	local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
	local openedEvent = remotesFolder and remotesFolder:FindFirstChild("DialogueOpened") :: RemoteEvent?
	local openedConn: RBXScriptConnection? = nil

	if openedEvent then
		openedConn = openedEvent.OnServerEvent:Connect(function(fromPlayer: Player, dialogueId: any)
			if fromPlayer == player and dialogueId == "Dialogue_Terminal" then
				confirmed = true
			end
		end)
	end

	DialogueManager.PlayDialogue(player, "Dialogue_Terminal", function()
		print(string.format("[ChapterTests] Dialogue_Terminal completed successfully for %s.", player.Name))
	end, function()
		warn(string.format("[ChapterTests] Dialogue_Terminal timeout fallback triggered for %s.", player.Name))
	end)

	task.spawn(function()
		local start = os.clock()
		while not confirmed and (os.clock() - start) < 3.0 do
			task.wait(0.05)
		end
		if openedConn then
			openedConn:Disconnect()
		end

		if confirmed then
			print("[PASS] /testdialogue: client confirmed dialogue box visible")
		else
			warn("[FAIL] /testdialogue: NO confirmation within 3s")
		end
	end)
end

--[[
	Registers /testchapter, /testclient, and /testdialogue chat commands.
--]]
function ChapterTests.Init()
	if isInitialized then return end
	isInitialized = true

	print("[ChapterTests] Initializing Studio test commands (/testchapter, /testclient, /testdialogue)...")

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

	testChapterCmd.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		local player = textSource and Players:GetPlayerByUserId(textSource.UserId) or nil
		local userId = player and player.UserId or (textSource and textSource.UserId or 0)
		if not debounceCommand(userId, "testchapter") then return end
		ChapterTests.RunChapterTests(player)
	end)

	-- 2. /testclient command
	local testClientCmd = commandsFolder:FindFirstChild("TestClientCommand") :: TextChatCommand?
	if not testClientCmd then
		testClientCmd = Instance.new("TextChatCommand")
		testClientCmd.Name = "TestClientCommand"
		testClientCmd.PrimaryAlias = "/testclient"
		testClientCmd.SecondaryAlias = "/pingclient"
		testClientCmd.Parent = commandsFolder
	end

	testClientCmd.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "testclient") then return end
		ChapterTests.RunTestClient(player)
	end)

	-- 3. /testdialogue command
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
		if not debounceCommand(player.UserId, "testdialogue") then return end
		ChapterTests.RunTestDialogue(player)
	end)

	-- 4. Fallback listener via player.Chatted (for LegacyChat compatibility in Studio)
	local function hookPlayerChatted(player: Player)
		player.Chatted:Connect(function(message: string)
			local clean = string.lower(string.gsub(message, "^%s*(.-)%s*$", "%1"))
			if clean == "/testchapter" or clean == "/runtests" then
				if not debounceCommand(player.UserId, "testchapter") then return end
				ChapterTests.RunChapterTests(player)
			elseif clean == "/testclient" or clean == "/pingclient" then
				if not debounceCommand(player.UserId, "testclient") then return end
				ChapterTests.RunTestClient(player)
			elseif clean == "/testdialogue" then
				if not debounceCommand(player.UserId, "testdialogue") then return end
				ChapterTests.RunTestDialogue(player)
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayerChatted(player)
	end
	Players.PlayerAdded:Connect(hookPlayerChatted)

	print("[ChapterTests] Registered: /testchapter, /testclient, /testdialogue (Studio-only)")
end

return ChapterTests
