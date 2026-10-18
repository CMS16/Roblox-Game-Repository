--!strict
--[[
	CheckpointManager.luau
	Server-side manager tracking player checkpoint progress and respawn handling.

	=============================================================================
	PLAIN-ENGLISH EXPLANATION OF CHECKPOINTS:
	=============================================================================
	1. What is a checkpoint?
	   A checkpoint is a named location in the chapter map (e.g. "Checkpoint_Terminal").
	   As the player completes objectives, the active checkpoint advances so that if
	   the player dies, they don't have to start the chapter over from the beginning.
	2. How respawning works:
	   When the player's character spawns or dies during an active chapter,
	   `CheckpointManager` teleports their character to the last reached checkpoint
	   and works with `ObjectiveManager` so their objective state is preserved.
	=============================================================================
--]]

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

type ChapterConfig = Types.ChapterConfig

local MapManager = require(script.Parent:WaitForChild("MapManager"))

local CheckpointManager = {}
local activeConfig: ChapterConfig? = nil
local currentCheckpointId: string? = nil

--[[
	Initializes the checkpoint manager with a chapter configuration.
--]]
function CheckpointManager.Init(config: ChapterConfig)
	activeConfig = config
	currentCheckpointId = nil

	-- Set default start checkpoint if present
	for id, _ in pairs(config.checkpoints) do
		if string.find(string.lower(id), "start") then
			currentCheckpointId = id
			break
		end
	end
	if not currentCheckpointId then
		-- Use the first checkpoint key found
		for id, _ in pairs(config.checkpoints) do
			currentCheckpointId = id
			break
		end
	end

	print(string.format("[CheckpointManager] Initialized with checkpoint: %s", tostring(currentCheckpointId)))
end

--[[
	Registers a new checkpoint as reached.
	Only updates if the checkpoint exists in the chapter configuration.
--]]
function CheckpointManager.SetCheckpoint(checkpointId: string)
	if not activeConfig then return end
	if activeConfig.checkpoints[checkpointId] then
		currentCheckpointId = checkpointId
		print(string.format("[CheckpointManager] Active checkpoint updated to: '%s'", checkpointId))
	else
		warn(string.format("[CheckpointManager] Checkpoint '%s' not recognized in chapter config.", checkpointId))
	end
end

--[[
	Returns the world CFrame where the player should spawn based on the current checkpoint.
--]]
function CheckpointManager.GetSpawnCFrame(): CFrame
	if not activeConfig then
		return CFrame.new(0, 5, 0)
	end

	local targetPartName = activeConfig.defaultSpawnPartName
	if currentCheckpointId and activeConfig.checkpoints[currentCheckpointId] then
		targetPartName = activeConfig.checkpoints[currentCheckpointId].partName
	end

	local part = MapManager.GetPart(targetPartName)
	if part then
		return part.CFrame + Vector3.new(0, 3.5, 0)
	end

	-- Fallback to any spawn location in workspace
	local defaultSpawn = Workspace:FindFirstChild("SpawnLocation", true)
	if defaultSpawn and defaultSpawn:IsA("BasePart") then
		return defaultSpawn.CFrame + Vector3.new(0, 3.5, 0)
	end

	return CFrame.new(0, 5, 0)
end

--[[
	Teleports the player's character to the current checkpoint position.
--]]
function CheckpointManager.TeleportToCheckpoint(player: Player)
	local character = player.Character
	if not character then return end

	local rootPart = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
	if rootPart then
		local spawnCFrame = CheckpointManager.GetSpawnCFrame()
		character:PivotTo(spawnCFrame)
		print(string.format("[CheckpointManager] Teleported %s to checkpoint '%s' at %s",
			player.Name, tostring(currentCheckpointId), tostring(spawnCFrame.Position)))
	end
end

--[[
	Returns the current checkpoint ID.
--]]
function CheckpointManager.GetCurrentCheckpointId(): string?
	return currentCheckpointId
end

--[[
	Cleans up the checkpoint state when unloading a chapter.
--]]
function CheckpointManager.Cleanup()
	activeConfig = nil
	currentCheckpointId = nil
end

return CheckpointManager
