--!strict
--[[
	ObjectiveManager.luau
	Server-side manager governing the chapter objective lifecycle and validation.

	=============================================================================
	PLAIN-ENGLISH EXPLANATION OF OBJECTIVES:
	=============================================================================
	1. Data-Driven List:
	   Objectives are defined sequentially per chapter (e.g. GoTo -> Interact -> End).
	   Each chapter progresses through its list until all goals are achieved.
	2. Server-Validated Security (Never trust the client!):
	   The client NEVER tells the server "I finished the objective".
	   Instead, the server monitors physical world interactions:
	   - GoTo: The server listens to Part.Touched and performs a server-side 3D distance
	     check on the player's HumanoidRootPart to ensure they are physically present.
	   - Interact: The server listens to ProximityPrompt.Triggered on the server and
	     verifies interaction proximity before triggering attached dialogue.
	   - Wait: The server runs a countdown timer.
	3. Checkpoint & Respawn Restoration:
	   When an objective specifies a checkpointId, CheckpointManager saves that position.
	   If the player respawns, `RestoreCurrentObjective()` re-syncs the active objective
	   HUD so progress continues smoothly from that checkpoint.
	=============================================================================
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))

type ChapterConfig = Types.ChapterConfig
type ObjectiveDefinition = Types.ObjectiveDefinition

local MapManager = require(script.Parent:WaitForChild("MapManager"))
local CheckpointManager = require(script.Parent:WaitForChild("CheckpointManager"))
local DialogueManager = require(script.Parent:WaitForChild("DialogueManager"))

local ObjectiveManager = {}

local activeConfig: ChapterConfig? = nil
local activePlayer: Player? = nil
local currentObjectiveIndex: number = 1
local activeConnections: { RBXScriptConnection } = {}
local onCompleteCallback: (() -> ())? = nil
local isObjectiveActive = false
local activePrompt: ProximityPrompt? = nil
local hasPromptTriggered = false

-- Remotes used by Objectives
local objectiveUpdateEvent: RemoteEvent

--[[
	Ensures the ObjectiveUpdate RemoteEvent exists in ReplicatedStorage.Remotes.
--]]
local function ensureRemotes()
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	objectiveUpdateEvent = folder:FindFirstChild("ObjectiveUpdate") :: RemoteEvent
	if not objectiveUpdateEvent then
		objectiveUpdateEvent = Instance.new("RemoteEvent")
		objectiveUpdateEvent.Name = "ObjectiveUpdate"
		objectiveUpdateEvent.Parent = folder
	end
end

ObjectiveManager.ensureRemotes = ensureRemotes

--[[
	Safely sends an ObjectiveUpdate payload to the client, guarding against nil/mock players.
--]]
local function fireClientUpdate(player: any, payload: any)
	if objectiveUpdateEvent and typeof(player) == "Instance" and player:IsA("Player") then
		objectiveUpdateEvent:FireClient(player, payload)
	end
end

--[[
	Clears all active script connections listening for objective completion.
--]]
local function clearConnections()
	for _, conn in ipairs(activeConnections) do
		conn:Disconnect()
	end
	table.clear(activeConnections)
end

--[[
	Cleans up all connections and reset state when unloading a chapter.
--]]
local function cleanup()
	clearConnections()
	if activePlayer then
		fireClientUpdate(activePlayer, {
			id = "",
			completed = true,
			marker = nil,
		})
	end
	isObjectiveActive = false
	activeConfig = nil
	activePlayer = nil
	onCompleteCallback = nil
	currentObjectiveIndex = 1
	activePrompt = nil
	hasPromptTriggered = false
end

ObjectiveManager.Cleanup = cleanup

--[[
	Computes guidance marker metadata for an active objective.
	Returns nil for objectives without spatial markers (e.g. Wait) or if marker is missing.
--]]
local function computeMarkerData(obj: ObjectiveDefinition): Types.ObjectiveMarkerData?
	local kind: Types.ObjectiveMarkerKind
	local partName: string?

	if obj.isEndTrigger then
		kind = "End"
		partName = obj.targetPartName or "Objective_End_Part"
	elseif obj.objectiveType == "Interact" then
		kind = "Interact"
		partName = obj.promptPartName or "Objective_Interact_Part"
	elseif obj.objectiveType == "GoTo" then
		kind = "GoTo"
		partName = obj.targetPartName or "Objective_GoTo_Part"
	else
		return nil
	end

	if not partName then return nil end

	local markerInst = MapManager.GetMarker(partName)
	if not markerInst then
		local part = MapManager.GetPart(partName)
		if part then
			markerInst = part
		else
			return nil
		end
	end

	local position: Vector3
	local size: Vector3

	if markerInst:IsA("Model") then
		local cf, bbSize = markerInst:GetBoundingBox()
		position = cf.Position
		size = bbSize
	elseif markerInst:IsA("BasePart") then
		position = markerInst.Position
		size = markerInst.Size
	else
		return nil
	end

	local defaultLabel = if kind == "GoTo" then "OBJECTIVE"
		elseif kind == "Interact" then "INTERACT"
		else "EXTRACTION"

	local label = obj.markerLabel or defaultLabel
	local style = obj.markerStyle or "beacon"

	return {
		kind = kind,
		position = position,
		size = size,
		label = label,
		style = style,
	}
end

--[[
	Forward declaration for recursive objective advancement.
--]]
local startObjective: (index: number) -> ()

--[[
	Completes the current objective and advances to the next.
--]]
local function completeCurrentObjective()
	if not isObjectiveActive or not activeConfig or not activePlayer then return end
	isObjectiveActive = false
	clearConnections()

	local obj = activeConfig.objectives[currentObjectiveIndex]
	print(string.format("[ObjectiveManager] Objective completed: [%d/%d] '%s' (%s) by %s.",
		currentObjectiveIndex, #activeConfig.objectives, obj.id, obj.objectiveType, activePlayer.Name))

	-- Send marker = nil when objective completes or chapter ends
	fireClientUpdate(activePlayer, {
		id = obj.id,
		description = obj.description,
		index = currentObjectiveIndex,
		total = #activeConfig.objectives,
		completed = true,
		marker = nil,
	})

	-- Check if this was an end trigger
	if obj.isEndTrigger or currentObjectiveIndex >= #activeConfig.objectives then
		print(string.format("[ObjectiveManager] Chapter end trigger reached by %s! Completing chapter...", activePlayer.Name))
		if onCompleteCallback then
			onCompleteCallback()
		end
		return
	end

	-- Advance to next objective
	startObjective(currentObjectiveIndex + 1)
end

--[[
	Binds server-side listeners for a specific objective definition.
--]]
startObjective = function(index: number)
	if not activeConfig or not activePlayer then return end
	if index > #activeConfig.objectives then
		if onCompleteCallback then onCompleteCallback() end
		return
	end

	currentObjectiveIndex = index
	isObjectiveActive = true
	clearConnections()

	local obj = activeConfig.objectives[index]
	print(string.format("[ObjectiveManager] Starting Objective [%d/%d]: '%s' (%s) for %s.",
		index, #activeConfig.objectives, obj.id, obj.objectiveType, activePlayer.Name))

	-- 1. Advance checkpoint if specified
	if obj.checkpointId then
		CheckpointManager.SetCheckpoint(obj.checkpointId)
	end

	-- 2. Notify client of current objective details and guidance marker
	local markerData = computeMarkerData(obj)
	fireClientUpdate(activePlayer, {
		id = obj.id,
		description = obj.description,
		index = index,
		total = #activeConfig.objectives,
		completed = false,
		marker = markerData,
	})

	-- 3. Bind server-side validation according to objective type
	if obj.objectiveType == "GoTo" then
		-- Region part touch validation
		local partName = obj.targetPartName or "Objective_GoTo_Part"
		local targetPart = MapManager.GetPart(partName)

		if not targetPart then
			warn(string.format("[ObjectiveManager] GoTo target part '%s' not found in active map! Auto-completing fallback.", partName))
			task.delay(1.0, completeCurrentObjective)
			return
		end

		local conn = targetPart.Touched:Connect(function(hit)
			if not isObjectiveActive or not activePlayer then return end
			local character = activePlayer.Character
			if not character or not hit:IsDescendantOf(character) then return end

			local hrp = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not hrp then return end

			-- Anti-exploit spatial proximity check
			local dist = (hrp.Position - targetPart.Position).Magnitude
			local maxDistance = math.max(targetPart.Size.Magnitude, 24)
			if dist <= maxDistance then
				if obj.isEndTrigger then
					print(string.format("[ObjectiveManager] Chapter end trigger reached: %s touched '%s'.",
						activePlayer.Name, partName))
				end
				completeCurrentObjective()
			end
		end)
		table.insert(activeConnections, conn)

	elseif obj.objectiveType == "Interact" then
		-- ProximityPrompt interaction validation
		local partName = obj.promptPartName or "Objective_Interact_Part"
		local interactPart = MapManager.GetPart(partName)

		if not interactPart then
			warn(string.format("[ObjectiveManager] Interact target part '%s' not found! Auto-completing fallback.", partName))
			task.delay(1.0, completeCurrentObjective)
			return
		end

		local prompt = interactPart:FindFirstChildWhichIsA("ProximityPrompt", true)
		if not prompt then
			prompt = Instance.new("ProximityPrompt")
			prompt.Name = "ObjectivePrompt"
			prompt.ActionText = "Interact"
			prompt.ObjectText = "Terminal"
			prompt.HoldDuration = 0.6
			prompt.MaxActivationDistance = 10
			prompt.RequiresLineOfSight = false
			prompt.Parent = interactPart
			print(string.format("[ObjectiveManager] ProximityPrompt created on '%s' (fallback).", partName))
		end

		-- Ensure prompt settings match requirements and enable only now
		prompt.HoldDuration = 0.6
		prompt.MaxActivationDistance = 10
		prompt.RequiresLineOfSight = false
		prompt.ActionText = "Interact"
		prompt.ObjectText = "Terminal"
		prompt.Enabled = true
		activePrompt = prompt
		hasPromptTriggered = false
		print(string.format("[ObjectiveManager] ProximityPrompt enabled on '%s' for objective [%d/%d] ('%s').",
			partName, index, #activeConfig.objectives, obj.id))

		local conn = prompt.Triggered:Connect(function(triggeringPlayer)
			print(string.format("[ObjectiveManager] ProximityPrompt triggered on '%s' by %s.",
				partName, triggeringPlayer.Name))

			-- Validation 1: Objective state and active player
			if not isObjectiveActive or triggeringPlayer ~= activePlayer then
				warn(string.format("[ObjectiveManager] Prompt trigger rejected: isObjectiveActive=%s, triggeringPlayer=%s, activePlayer=%s",
					tostring(isObjectiveActive), triggeringPlayer.Name, activePlayer and activePlayer.Name or "nil"))
				return
			end

			-- Validation 2: Debounce against triggering twice
			if hasPromptTriggered then
				print(string.format("[ObjectiveManager] Ignoring duplicate prompt trigger from %s.", triggeringPlayer.Name))
				return
			end

			-- Validation 3: Character and HumanoidRootPart presence
			local character = activePlayer.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if not hrp then
				warn("[ObjectiveManager] Prompt trigger rejected: HumanoidRootPart missing.")
				return
			end

			-- Validation 4: Distance check
			local dist = (hrp.Position - interactPart.Position).Magnitude
			local maxDist = prompt.MaxActivationDistance + 8
			if dist > maxDist then
				warn(string.format("[ObjectiveManager] Prompt trigger rejected: distance %.1f exceeds allowed %.1f studs.",
					dist, maxDist))
				return
			end

			-- Lock debounce and disable prompt immediately
			hasPromptTriggered = true
			prompt.Enabled = false
			print(string.format("[ObjectiveManager] Server validated prompt trigger on '%s' for %s (dist=%.1f). Prompt disabled.",
				partName, activePlayer.Name, dist))

			if obj.dialogueId then
				print(string.format("[ObjectiveManager] Dialogue started: starting '%s' for %s.", obj.dialogueId, activePlayer.Name))
				DialogueManager.PlayDialogue(activePlayer, obj.dialogueId, function()
					print(string.format("[ObjectiveManager] Dialogue '%s' completed. Completing objective '%s'.",
						obj.dialogueId, obj.id))
					completeCurrentObjective()
				end, function()
					-- Fallback if client fails to open dialogue
					if isObjectiveActive and prompt and prompt.Parent then
						hasPromptTriggered = false
						prompt.Enabled = true
						warn(string.format("[ObjectiveManager] Re-enabled prompt on '%s' after dialogue confirmation timeout fallback.", partName))
					end
				end)
			else
				completeCurrentObjective()
			end
		end)
		table.insert(activeConnections, conn)

	elseif obj.objectiveType == "Wait" then
		-- Server-side countdown timer
		local duration = obj.durationSeconds or 3.0
		task.delay(duration, function()
			if isObjectiveActive and activeConfig and activeConfig.objectives[currentObjectiveIndex] == obj then
				completeCurrentObjective()
			end
		end)
	end
end

--[[
	Initializes and starts the objective manager for a player and chapter configuration.
--]]
function ObjectiveManager.Start(player: Player, config: ChapterConfig, onComplete: () -> ())
	cleanup()
	ensureRemotes()

	activePlayer = player
	activeConfig = config
	currentObjectiveIndex = 1
	onCompleteCallback = onComplete

	startObjective(1)

	print("[ObjectiveManager] Started, Objective 1 active")
end

--[[
	Restores the current active objective on client reconnect / respawn.
--]]
function ObjectiveManager.RestoreCurrentObjective(player: Player)
	if not activeConfig or not activePlayer or activePlayer ~= player then return end
	local obj = activeConfig.objectives[currentObjectiveIndex]
	if not obj then return end

	print(string.format("[ObjectiveManager] Restoring objective [%d/%d] ('%s') for %s on respawn.",
		currentObjectiveIndex, #activeConfig.objectives, obj.id, player.Name))

	-- If active objective is Interact, reset debounce and re-enable prompt
	if obj.objectiveType == "Interact" then
		hasPromptTriggered = false
		local prompt = activePrompt
		if not prompt or not prompt.Parent then
			local partName = obj.promptPartName or "Objective_Interact_Part"
			local interactPart = MapManager.GetPart(partName)
			if interactPart then
				prompt = interactPart:FindFirstChildWhichIsA("ProximityPrompt", true)
				activePrompt = prompt
			end
		end

		if prompt and prompt.Parent then
			prompt.Enabled = true
			print(string.format("[ObjectiveManager] Re-enabled ProximityPrompt on '%s' for respawned player %s.",
				prompt.Parent.Name, player.Name))
		end
	end

	local markerData = computeMarkerData(obj)
	fireClientUpdate(player, {
		id = obj.id,
		description = obj.description,
		index = currentObjectiveIndex,
		total = #activeConfig.objectives,
		completed = false,
		marker = markerData,
	})
end

--[[
	Returns the index of the currently active objective.
--]]
function ObjectiveManager.GetCurrentIndex(): number
	return currentObjectiveIndex
end

--[[
	Studio test helper: Simulates full objective advancement sequence headless.
--]]
function ObjectiveManager.RunHeadlessTest(config: ChapterConfig): (boolean, string)
	local completionFiredCount = 0
	local sequenceLog: { string } = {}

	local fakePlayer = {
		Name = "TestPlayer",
		UserId = 999999,
		Character = nil,
	} :: any

	ObjectiveManager.Start(fakePlayer, config, function()
		completionFiredCount += 1
		table.insert(sequenceLog, "ChapterCompleted")
	end)

	if currentObjectiveIndex ~= 1 then
		cleanup()
		return false, string.format("Expected start at Objective 1, got %d", currentObjectiveIndex)
	end
	table.insert(sequenceLog, config.objectives[1].id)

	-- 1. Simulate GoTo complete
	completeCurrentObjective()
	if currentObjectiveIndex ~= 2 then
		cleanup()
		return false, string.format("Expected advance to Objective 2, got %d", currentObjectiveIndex)
	end
	table.insert(sequenceLog, config.objectives[2].id)

	-- Verify RestoreCurrentObjective during Objective 2 resets debounce and preserves index
	hasPromptTriggered = true
	ObjectiveManager.RestoreCurrentObjective(fakePlayer)
	if hasPromptTriggered ~= false then
		cleanup()
		return false, "RestoreCurrentObjective failed to reset hasPromptTriggered debounce"
	end
	if currentObjectiveIndex ~= 2 then
		cleanup()
		return false, string.format("RestoreCurrentObjective corrupted index: expected 2, got %d", currentObjectiveIndex)
	end

	-- 2. Simulate Interact + Dialogue complete
	completeCurrentObjective()
	if currentObjectiveIndex ~= 3 then
		cleanup()
		return false, string.format("Expected advance to Objective 3, got %d", currentObjectiveIndex)
	end
	table.insert(sequenceLog, config.objectives[3].id)

	-- 3. Simulate EndTrigger complete
	completeCurrentObjective()
	cleanup()

	if completionFiredCount ~= 1 then
		return false, string.format("Expected completion callback to fire exactly once, fired %d times", completionFiredCount)
	end

	return true, "Objective sequence GoTo -> Interact -> EndTrigger validated; respawn restore verified; completion fired once"
end

return ObjectiveManager
