--!strict
--[[
	ChoiceService.luau
	Server-side service responsible for narrative branching and player decisions:
	- Presenting interactive choice prompts during chapters
	- Validating choice selections
	- Storing decision flags into SaveService
	- Querying flags to determine altered story/dialogue paths
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

type ChoicePrompt = Types.ChoicePrompt
type ChoiceOption = Types.ChoiceOption

local ChoiceService = {}
ChoiceService.__index = ChoiceService

-- Registered choice prompt definitions: [promptId] = ChoicePrompt
local registeredPrompts: { [string]: ChoicePrompt } = {}

function ChoiceService:Init()
	print("[ChoiceService] Initializing...")
end

function ChoiceService:Start()
	print("[ChoiceService] Starting...")
end

--[[
	Registers a new narrative decision prompt definition.
--]]
function ChoiceService:RegisterPrompt(prompt: ChoicePrompt)
	registeredPrompts[prompt.promptId] = prompt
end

--[[
	Presents a choice prompt to the designated player.
--]]
function ChoiceService:PresentChoice(player: Player, promptId: string)
	local prompt = registeredPrompts[promptId]
	if not prompt then
		warn(string.format("[ChoiceService] Prompt '%s' not registered", promptId))
		return
	end
	
	print(string.format("[ChoiceService] Presenting choice '%s' to %s", promptId, player.Name))
	-- RemoteEvent trigger to client UI will be implemented in Phase 5
end

--[[
	Records a player's chosen option and passes the flag to SaveService.
--]]
function ChoiceService:RecordPlayerChoice(player: Player, promptId: string, optionId: string)
	local prompt = registeredPrompts[promptId]
	if not prompt then
		return
	end

	for _, option in ipairs(prompt.options) do
		if option.id == optionId then
			print(string.format("[ChoiceService] %s picked option '%s' for '%s'", player.Name, optionId, promptId))
			-- SaveService integration will be hooked in Phase 4 & 5
			return
		end
	end
end

return ChoiceService

