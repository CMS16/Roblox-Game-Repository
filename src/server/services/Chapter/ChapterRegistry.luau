--!strict
--[[
	ChapterRegistry.luau
	Data registry mapping chapter IDs to their respective data configurations.
	Never hard-codes any specific chapter in the framework: all chapter loading queries
	this registry dynamically.
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

type ChapterConfig = Types.ChapterConfig

local Chapter2Data = require(script.Parent:WaitForChild("Chapter2Data"))

local registry: { [number]: ChapterConfig } = {
	[2] = Chapter2Data,
}

local ChapterRegistry = {}

--[[
	Returns the ChapterConfig table for a given chapter ID.
	If a chapter does not have custom objective/dialogue data defined yet,
	synthesizes a valid default placeholder configuration so testing can proceed.
--]]
function ChapterRegistry.GetConfig(chapterId: number): ChapterConfig
	local existing = registry[chapterId]
	if existing then
		return existing
	end

	-- Generic fallback config for chapters awaiting detailed design
	local fallbackConfig: ChapterConfig = {
		chapterId = chapterId,
		defaultSpawnPartName = "SpawnLocation",
		checkpoints = {
			["Default_Start"] = {
				id = "Default_Start",
				partName = "SpawnLocation",
			},
		},
		objectives = {
			{
				id = string.format("Ch%d_Obj_Placeholder", chapterId),
				description = string.format("[PLACEHOLDER: Complete Chapter %d mission objectives]", chapterId),
				objectiveType = "GoTo",
				targetPartName = "Objective_End_Part",
				isEndTrigger = true,
			},
		},
		dialogues = {},
	}

	return fallbackConfig
end

return ChapterRegistry
