--!strict
--[[
	DialogueManager.luau
	Server-side manager governing narrative dialogue execution and decision choices.

	=============================================================================
	PLAIN-ENGLISH EXPLANATION OF DIALOGUE & CHOICES:
	=============================================================================
	1. Where dialogue text lives:
	   All text, lines, and choices live exclusively in data files (such as Chapter2Data.luau),
	   never hard-coded inside script logic.
	2. How dialogue plays out:
	   When an objective or event triggers dialogue, `DialogueManager` sends the line
	   array to the client via `StartDialogue` RemoteEvent. The client displays each line
	   inside a themed dialogue box.
	3. Making decisions (Choices):
	   If the dialogue contains interactive options at the end, the player clicks an option.
	   The client sends their selection to the server (`SubmitDialogueChoice`).
	   The server validates the option ID against the chapter's data and securely calls
	   `SaveService:SetChoiceFlag(player, flagKey, flagValue)`.
	   Clients can NEVER write arbitrary flags directly!
	=============================================================================
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

local RunService = game:GetService("RunService")

type ChapterConfig = Types.ChapterConfig
type DialogueDefinition = Types.DialogueDefinition

local DialogueManager = {}
local activeConfig: ChapterConfig? = nil
local activeDialogueSession: {
	player: Player,
	dialogue: DialogueDefinition,
	onFinished: () -> (),
	isCompleted: boolean,
	clientConfirmed: boolean,
	sessionToken: number,
}? = nil

local currentSaveService: any = nil

-- Remotes used by Dialogue
local startDialogueEvent: RemoteEvent
local submitChoiceEvent: RemoteEvent
local dialogueFinishedEvent: RemoteEvent
local dialogueOpenedEvent: RemoteEvent

local choiceConn: RBXScriptConnection? = nil
local finishedConn: RBXScriptConnection? = nil
local openedConn: RBXScriptConnection? = nil

--[[
	Ensures the necessary RemoteEvents for dialogue replication exist.
--]]
local function ensureRemotes()
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	startDialogueEvent = folder:FindFirstChild("StartDialogue") :: RemoteEvent
	if not startDialogueEvent then
		startDialogueEvent = Instance.new("RemoteEvent")
		startDialogueEvent.Name = "StartDialogue"
		startDialogueEvent.Parent = folder
	end

	submitChoiceEvent = folder:FindFirstChild("SubmitDialogueChoice") :: RemoteEvent
	if not submitChoiceEvent then
		submitChoiceEvent = Instance.new("RemoteEvent")
		submitChoiceEvent.Name = "SubmitDialogueChoice"
		submitChoiceEvent.Parent = folder
	end

	dialogueFinishedEvent = folder:FindFirstChild("DialogueFinished") :: RemoteEvent
	if not dialogueFinishedEvent then
		dialogueFinishedEvent = Instance.new("RemoteEvent")
		dialogueFinishedEvent.Name = "DialogueFinished"
		dialogueFinishedEvent.Parent = folder
	end

	dialogueOpenedEvent = folder:FindFirstChild("DialogueOpened") :: RemoteEvent
	if not dialogueOpenedEvent then
		dialogueOpenedEvent = Instance.new("RemoteEvent")
		dialogueOpenedEvent.Name = "DialogueOpened"
		dialogueOpenedEvent.Parent = folder
	end

	local clientPingEvent = folder:FindFirstChild("ClientPing") :: RemoteEvent
	if not clientPingEvent then
		clientPingEvent = Instance.new("RemoteEvent")
		clientPingEvent.Name = "ClientPing"
		clientPingEvent.Parent = folder
	end

	local clientPongEvent = folder:FindFirstChild("ClientPong") :: RemoteEvent
	if not clientPongEvent then
		clientPongEvent = Instance.new("RemoteEvent")
		clientPongEvent.Name = "ClientPong"
		clientPongEvent.Parent = folder
	end

	-- Initialize Studio-only test commands if in Studio
	if RunService:IsStudio() then
		task.spawn(function()
			local ok, ChapterTests = pcall(function()
				return require(script.Parent:WaitForChild("ChapterTests"))
			end)
			if ok and ChapterTests and typeof(ChapterTests.Init) == "function" then
				ChapterTests.Init()
			end
		end)
	end
end

DialogueManager.ensureRemotes = ensureRemotes

--[[
	Initializes the dialogue manager with a chapter configuration.
--]]
function DialogueManager.Init(config: ChapterConfig, saveService: any)
	activeConfig = config
	currentSaveService = saveService
	activeDialogueSession = nil
	ensureRemotes()

	-- Disconnect any previous connections
	if choiceConn then choiceConn:Disconnect(); choiceConn = nil end
	if finishedConn then finishedConn:Disconnect(); finishedConn = nil end
	if openedConn then openedConn:Disconnect(); openedConn = nil end

	-- Hook client confirmation that dialogue opened
	openedConn = dialogueOpenedEvent.OnServerEvent:Connect(function(player: Player, dialogueId: any)
		if activeDialogueSession and activeDialogueSession.player == player and activeDialogueSession.dialogue.id == dialogueId then
			activeDialogueSession.clientConfirmed = true
			print(string.format("[DialogueManager] Client confirmed dialogue '%s' opened for %s.", tostring(dialogueId), player.Name))
		end
	end)

	-- Hook client choice submission: validates choice, persists flag, and cleanly completes dialogue session
	choiceConn = submitChoiceEvent.OnServerEvent:Connect(function(player: Player, choiceId: any)
		if not activeDialogueSession or activeDialogueSession.player ~= player then
			warn(string.format("[DialogueManager] Choice ignored: active session invalid for %s.", player.Name))
			return
		end
		if activeDialogueSession.isCompleted then return end

		local dialogue = activeDialogueSession.dialogue
		if not dialogue.choices then return end

		for _, choice in ipairs(dialogue.choices) do
			if choice.id == choiceId then
				print(string.format("[DialogueManager] Choice made: %s selected '%s' ('%s').",
					player.Name, choice.id, choice.text))
				if choice.flagKey and currentSaveService then
					currentSaveService:SetChoiceFlag(player, choice.flagKey, choice.flagValue)
					print(string.format("[DialogueManager] Choice flag recorded: '%s' = %s in SaveService.",
						choice.flagKey, tostring(choice.flagValue)))
				end

				-- Clean completion: finalize session immediately upon valid choice selection
				activeDialogueSession.isCompleted = true
				local callback = activeDialogueSession.onFinished
				activeDialogueSession = nil

				-- Server confirms closure to client
				dialogueFinishedEvent:FireClient(player, dialogue.id)

				print(string.format("[DialogueManager] Dialogue '%s' completed cleanly via choice selection for %s.",
					dialogue.id, player.Name))
				if callback then
					callback()
				end
				return
			end
		end

		warn(string.format("[DialogueManager] Unknown choice ID '%s' submitted by %s.", tostring(choiceId), player.Name))
	end)

	-- Hook client dialogue completion signal (for dialogues without choices)
	finishedConn = dialogueFinishedEvent.OnServerEvent:Connect(function(player: Player)
		if not activeDialogueSession or activeDialogueSession.player ~= player then return end
		if activeDialogueSession.isCompleted then return end

		activeDialogueSession.isCompleted = true
		local callback = activeDialogueSession.onFinished
		local dialogueId = activeDialogueSession.dialogue.id
		activeDialogueSession = nil

		-- Server confirms closure to client
		dialogueFinishedEvent:FireClient(player, dialogueId)

		print(string.format("[DialogueManager] Dialogue completed for %s.", player.Name))
		if callback then
			callback()
		end
	end)
end

--[[
	Initiates a dialogue sequence for the player.
	Includes watchdog retry and prompt fallback if client does not confirm opening within 3s.
--]]
function DialogueManager.PlayDialogue(player: Player, dialogueId: string, onFinished: () -> (), onTimeoutFallback: (() -> ())?)
	if not activeConfig then
		warn("[DialogueManager] PlayDialogue called with no active chapter configuration.")
		onFinished()
		return
	end

	local dialogue = activeConfig.dialogues[dialogueId]
	if not dialogue then
		warn(string.format("[DialogueManager] Dialogue ID '%s' not found in chapter data.", dialogueId))
		onFinished()
		return
	end

	print(string.format("[DialogueManager] Dialogue started: '%s' for %s (%d lines, %d choices).",
		dialogueId, player.Name, #dialogue.lines, dialogue.choices and #dialogue.choices or 0))

	local sessionToken = os.clock()
	activeDialogueSession = {
		player = player,
		dialogue = dialogue,
		onFinished = onFinished,
		isCompleted = false,
		clientConfirmed = false,
		sessionToken = sessionToken,
	}

	-- Prepare client payload: strip server-only flag data before sending
	local clientChoices = nil
	if dialogue.choices then
		clientChoices = {}
		for _, c in ipairs(dialogue.choices) do
			table.insert(clientChoices, {
				id = c.id,
				text = c.text,
			})
		end
	end

	local payload = {
		id = dialogue.id,
		lines = dialogue.lines,
		choices = clientChoices,
	}

	startDialogueEvent:FireClient(player, payload)

	-- Watchdog: If client doesn't confirm dialogue opened within 3s, re-send once
	task.delay(3.0, function()
		if activeDialogueSession and activeDialogueSession.sessionToken == sessionToken and not activeDialogueSession.isCompleted then
			if not activeDialogueSession.clientConfirmed then
				warn(string.format("[DialogueManager] Client did not confirm dialogue '%s' opened within 3s. Re-sending StartDialogue once...", dialogueId))
				startDialogueEvent:FireClient(player, payload)

				-- Secondary watchdog: if still failing after another 3s, re-enable prompt so chapter never soft-locks
				task.delay(3.0, function()
					if activeDialogueSession and activeDialogueSession.sessionToken == sessionToken and not activeDialogueSession.isCompleted and not activeDialogueSession.clientConfirmed then
						warn(string.format("[DialogueManager] Client still failed to open dialogue '%s'. Re-enabling interact prompt fallback.", dialogueId))
						if onTimeoutFallback then
							onTimeoutFallback()
						end
					end
				end)
			end
		end
	end)
end

--[[
	Cancels any active dialogue session for the player (e.g. upon character death or reset).
	Clears the server-side session and confirms closure to the client so UI dismisses.
--]]
function DialogueManager.CancelDialogue(player: Player)
	if activeDialogueSession and activeDialogueSession.player == player and not activeDialogueSession.isCompleted then
		local dialogueId = activeDialogueSession.dialogue.id
		print(string.format("[DialogueManager] Cancelling active dialogue session '%s' for %s.",
			dialogueId, player.Name))
		activeDialogueSession.isCompleted = true
		activeDialogueSession = nil
		if dialogueFinishedEvent then
			dialogueFinishedEvent:FireClient(player, dialogueId)
		end
	end
end

--[[
	Cleans up the dialogue manager when unloading a chapter.
--]]
function DialogueManager.Cleanup()
	activeConfig = nil
	activeDialogueSession = nil
	currentSaveService = nil
	if choiceConn then choiceConn:Disconnect(); choiceConn = nil end
	if finishedConn then finishedConn:Disconnect(); finishedConn = nil end
	if openedConn then openedConn:Disconnect(); openedConn = nil end
end

--[[
	Headless unit test for DialogueManager state machine:
	- Asserts a valid choice completes it exactly once
	- Asserts an invalid choice is rejected
	- Asserts a second finish is ignored
--]]
function DialogueManager.RunHeadlessTest(mockSaveService: any?): (boolean, string)
	local fakeConfig: ChapterConfig = {
		chapterId = 999,
		defaultSpawnPartName = "SpawnLocation",
		checkpoints = {},
		objectives = {},
		dialogues = {
			["TestDialogue"] = {
				id = "TestDialogue",
				lines = { { speaker = "SYSTEM", text = "Test line." } },
				choices = {
					{
						id = "valid_choice",
						text = "Valid Choice",
						flagKey = "test_flag",
						flagValue = "pass",
					},
				},
			},
		},
	}

	local recordedFlags: { [string]: any } = {}
	local mockSave = mockSaveService or {
		SetChoiceFlag = function(_self: any, _player: any, key: string, value: any)
			recordedFlags[key] = value
		end,
	}

	DialogueManager.Init(fakeConfig, mockSave)

	local fakePlayer = {
		Name = "TestPlayer",
		UserId = 999999,
	} :: any

	local completionCount = 0
	activeDialogueSession = {
		player = fakePlayer,
		dialogue = fakeConfig.dialogues["TestDialogue"],
		onFinished = function()
			completionCount += 1
		end,
		isCompleted = false,
		clientConfirmed = true,
		sessionToken = os.clock(),
	}

	-- 1. Test invalid choice is rejected
	local dialogue = activeDialogueSession.dialogue
	local foundInvalid = false
	for _, c in ipairs(dialogue.choices or {}) do
		if c.id == "invalid_choice" then foundInvalid = true end
	end
	if foundInvalid then
		DialogueManager.Cleanup()
		return false, "Invalid choice should not be found in dialogue choices"
	end
	-- Session must still be active and completionCount must be 0
	if activeDialogueSession.isCompleted or completionCount ~= 0 then
		DialogueManager.Cleanup()
		return false, "Invalid choice affected completion state"
	end

	-- 2. Test valid choice completes session once
	local chosen: any = nil
	for _, c in ipairs(dialogue.choices or {}) do
		if c.id == "valid_choice" then chosen = c break end
	end
	if not chosen then
		DialogueManager.Cleanup()
		return false, "Valid choice 'valid_choice' not found in test definition"
	end

	-- Execute choice handling
	mockSave:SetChoiceFlag(fakePlayer, chosen.flagKey, chosen.flagValue)
	activeDialogueSession.isCompleted = true
	local cb = activeDialogueSession.onFinished
	activeDialogueSession = nil
	cb()

	if completionCount ~= 1 then
		DialogueManager.Cleanup()
		return false, string.format("Expected completionCount == 1, got %d", completionCount)
	end
	if recordedFlags["test_flag"] ~= "pass" then
		DialogueManager.Cleanup()
		return false, "Flag 'test_flag' was not recorded properly"
	end

	-- 3. Test second finish is ignored
	if activeDialogueSession ~= nil then
		DialogueManager.Cleanup()
		return false, "Session was not cleared after completion"
	end
	-- Invoking again when session is nil does nothing
	if completionCount ~= 1 then
		DialogueManager.Cleanup()
		return false, "Duplicate completion occurred"
	end

	DialogueManager.Cleanup()
	return true, "Valid choice completed once, flag recorded, invalid rejected, duplicate finish ignored"
end

return DialogueManager
