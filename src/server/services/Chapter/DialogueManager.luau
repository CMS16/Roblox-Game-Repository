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

type ChapterConfig = Types.ChapterConfig
type DialogueDefinition = Types.DialogueDefinition

local DialogueManager = {}
local activeConfig: ChapterConfig? = nil
local activeDialogueSession: {
	player: Player,
	dialogue: DialogueDefinition,
	onFinished: () -> (),
	isCompleted: boolean,
}? = nil

-- Remotes used by Dialogue
local startDialogueEvent: RemoteEvent
local submitChoiceEvent: RemoteEvent
local dialogueFinishedEvent: RemoteEvent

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
end

--[[
	Initializes the dialogue manager with a chapter configuration.
--]]
function DialogueManager.Init(config: ChapterConfig, saveService: any)
	activeConfig = config
	activeDialogueSession = nil
	ensureRemotes()

	-- Hook client choice submission
	submitChoiceEvent.OnServerEvent:Connect(function(player: Player, choiceId: any)
		if not activeDialogueSession or activeDialogueSession.player ~= player then return end
		if activeDialogueSession.isCompleted then return end

		local dialogue = activeDialogueSession.dialogue
		if not dialogue.choices then return end

		for _, choice in ipairs(dialogue.choices) do
			if choice.id == choiceId then
				print(string.format("[DialogueManager] Player %s picked choice '%s' (%s)", player.Name, choice.id, choice.text))
				if choice.flagKey then
					saveService:SetChoiceFlag(player, choice.flagKey, choice.flagValue)
					print(string.format("[DialogueManager] Recorded choice flag '%s' = %s in SaveService.",
						choice.flagKey, tostring(choice.flagValue)))
				end
				break
			end
		end
	end)

	-- Hook client dialogue completion signal
	dialogueFinishedEvent.OnServerEvent:Connect(function(player: Player)
		if not activeDialogueSession or activeDialogueSession.player ~= player then return end
		if activeDialogueSession.isCompleted then return end

		activeDialogueSession.isCompleted = true
		local callback = activeDialogueSession.onFinished
		activeDialogueSession = nil
		print(string.format("[DialogueManager] Dialogue completed for %s.", player.Name))
		if callback then
			callback()
		end
	end)
end

--[[
	Initiates a dialogue sequence for the player.
--]]
function DialogueManager.PlayDialogue(player: Player, dialogueId: string, onFinished: () -> ())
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

	print(string.format("[DialogueManager] Playing dialogue '%s' for %s (%d lines, %d choices)",
		dialogueId, player.Name, #dialogue.lines, dialogue.choices and #dialogue.choices or 0))

	activeDialogueSession = {
		player = player,
		dialogue = dialogue,
		onFinished = onFinished,
		isCompleted = false,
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

	startDialogueEvent:FireClient(player, {
		id = dialogue.id,
		lines = dialogue.lines,
		choices = clientChoices,
	})
end

--[[
	Cleans up the dialogue manager when unloading a chapter.
--]]
function DialogueManager.Cleanup()
	activeConfig = nil
	activeDialogueSession = nil
end

return DialogueManager
