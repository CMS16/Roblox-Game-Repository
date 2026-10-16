--!strict
--[[
	Chapter2Data.luau
	Data registry definition for Chapter 2 (Test Chapter).
	
	Strictly compliant with the project guidelines:
	- All dialogue and objective strings use "[PLACEHOLDER]" text only.
	- Zero story spoilers or narrative inventions.
	- Data-driven objective flow: GoTo -> Interact (with dialogue + choice) -> EndTrigger.
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

type ChapterConfig = Types.ChapterConfig

local Chapter2Data: ChapterConfig = {
	chapterId = 2,
	defaultSpawnPartName = "SpawnLocation",

	checkpoints = {
		["Checkpoint_Start"] = {
			id = "Checkpoint_Start",
			partName = "SpawnLocation",
		},
		["Checkpoint_Terminal"] = {
			id = "Checkpoint_Terminal",
			partName = "Checkpoint_Terminal_Part",
		},
	},

	objectives = {
		{
			id = "Obj_1_GoTo",
			description = "[PLACEHOLDER: Reach designated area]",
			objectiveType = "GoTo",
			targetPartName = "Objective_GoTo_Part",
			checkpointId = "Checkpoint_Start",
		},
		{
			id = "Obj_2_Interact",
			description = "[PLACEHOLDER: Investigate terminal]",
			objectiveType = "Interact",
			promptPartName = "Objective_Interact_Part",
			checkpointId = "Checkpoint_Terminal",
			dialogueId = "Dialogue_Terminal",
		},
		{
			id = "Obj_3_EndTrigger",
			description = "[PLACEHOLDER: Proceed to extraction point]",
			objectiveType = "GoTo",
			targetPartName = "Objective_End_Part",
			isEndTrigger = true,
		},
	},

	dialogues = {
		["Dialogue_Terminal"] = {
			id = "Dialogue_Terminal",
			lines = {
				{
					speaker = "[PLACEHOLDER: OPERATOR]",
					text = "[PLACEHOLDER: Secure terminal link established. Select protocol.]",
				},
				{
					speaker = "[PLACEHOLDER: YOU]",
					text = "[PLACEHOLDER: Awaiting authorization choice.]",
				},
			},
			choices = {
				{
					id = "choice_archive",
					text = "[PLACEHOLDER: Option A: Transmit archive logs]",
					flagKey = "ch2_terminal_action",
					flagValue = "archive",
				},
				{
					id = "choice_purge",
					text = "[PLACEHOLDER: Option B: Purge local records]",
					flagKey = "ch2_terminal_action",
					flagValue = "purge",
				},
			},
		},
	},
}

return table.freeze(Chapter2Data)
