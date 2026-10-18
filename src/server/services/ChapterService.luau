--!strict
--[[
	ChapterService.luau
	Server-side service governing the entire solo chapter lifecycle:
	- Handling PLAY requests from Chapter Select
	- Loading & unloading chapter maps from ServerStorage (or placeholder fallback)
	- Spawning player character and respawning at checkpoints
	- Advancing server-validated objectives
	- Recording chapter completion and unlocking nextChapterId in SaveService
	- Guiding transition back to the main menu
--]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))

local MapManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("MapManager"))
local CheckpointManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("CheckpointManager"))
local DialogueManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("DialogueManager"))
local ObjectiveManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ObjectiveManager"))
local ChapterRegistry = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ChapterRegistry"))

local ChapterService = {}
ChapterService.__index = ChapterService

-- Per-player active chapter tracking [userId] = activeChapterId
local activeChapters: { [number]: number } = {}

-- Guard against double-starting: [userId] = true while loading
local isChapterLoading: { [number]: boolean } = {}

-- Session state tracking: [userId] = "Loading" | "Playing" | "Completed"
local chapterSessionStates: { [number]: string } = {}

-- Respawn connection tracking: [userId] = RBXScriptConnection
local characterRespawnConns: { [number]: RBXScriptConnection } = {}
local characterDeathConns: { [number]: RBXScriptConnection } = {}

-- Remotes
local playChapterFunction: RemoteFunction
local leaveChapterFunction: RemoteFunction
local chapterLifecycleEvent: RemoteEvent
local continueFromChapterEvent: RemoteEvent

--[[
	Ensures RemoteInstances for chapter lifecycle control exist in ReplicatedStorage.Remotes.
--]]
local function ensureRemotes()
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end

	playChapterFunction = folder:FindFirstChild("PlayChapter") :: RemoteFunction
	if not playChapterFunction then
		playChapterFunction = Instance.new("RemoteFunction")
		playChapterFunction.Name = "PlayChapter"
		playChapterFunction.Parent = folder
	end

	leaveChapterFunction = folder:FindFirstChild("LeaveChapter") :: RemoteFunction
	if not leaveChapterFunction then
		leaveChapterFunction = Instance.new("RemoteFunction")
		leaveChapterFunction.Name = "LeaveChapter"
		leaveChapterFunction.Parent = folder
	end

	chapterLifecycleEvent = folder:FindFirstChild("ChapterLifecycle") :: RemoteEvent
	if not chapterLifecycleEvent then
		chapterLifecycleEvent = Instance.new("RemoteEvent")
		chapterLifecycleEvent.Name = "ChapterLifecycle"
		chapterLifecycleEvent.Parent = folder
	end

	continueFromChapterEvent = folder:FindFirstChild("ContinueFromChapter") :: RemoteEvent
	if not continueFromChapterEvent then
		continueFromChapterEvent = Instance.new("RemoteEvent")
		continueFromChapterEvent.Name = "ContinueFromChapter"
		continueFromChapterEvent.Parent = folder
	end
end

--[[
	Returns SaveService instance safely from sibling services folder.
--]]
local function getSaveService(): any
	return require(script.Parent:WaitForChild("SaveService"))
end

function ChapterService:Init()
	print("[ChapterService] Initializing...")
	ensureRemotes()
	DialogueManager.ensureRemotes()
	ObjectiveManager.ensureRemotes()
end

function ChapterService:Start()
	print("[ChapterService] Starting...")

	-- 1. Bind RemoteFunction for client PLAY invocations
	playChapterFunction.OnServerInvoke = function(player: Player, chapterId: any)
		if typeof(chapterId) ~= "number" then
			warn(string.format("[ChapterService] Invalid chapterId argument from %s.", player.Name))
			return false
		end
		return self:PlayChapter(player, chapterId)
	end

	-- 2. Bind RemoteFunction for leaving/aborting a chapter
	leaveChapterFunction.OnServerInvoke = function(player: Player)
		return self:LeaveChapter(player)
	end

	-- 3. Bind RemoteEvent for player continuing from chapter end card
	continueFromChapterEvent.OnServerEvent:Connect(function(player: Player)
		self:HandleContinueFromChapter(player)
	end)

	-- 4. Cleanup on player disconnect
	Players.PlayerRemoving:Connect(function(player: Player)
		self:UnloadChapter(player)
	end)
end

--[[
	Binds a death listener to the player's active humanoid during chapter gameplay.
	Cancels dialogue immediately on death and schedules character reload if CharacterAutoLoads is false.
--]]
local function bindCharacterDeath(player: Player, char: Model, chapterId: number)
	local userId = player.UserId
	if characterDeathConns[userId] then
		characterDeathConns[userId]:Disconnect()
		characterDeathConns[userId] = nil
	end

	local humanoid = char:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then return end

	characterDeathConns[userId] = humanoid.Died:Connect(function()
		if activeChapters[userId] ~= chapterId then return end
		if chapterSessionStates[userId] == "Playing" then
			print(string.format("[ChapterService] Character for %s died during Chapter %d. Cancelling dialogue...",
				player.Name, chapterId))
			DialogueManager.CancelDialogue(player)

			-- Schedule character respawn since CharacterAutoLoads = false
			task.delay(2.5, function()
				if activeChapters[userId] == chapterId and chapterSessionStates[userId] == "Playing" and player.Parent then
					local currentChar = player.Character
					local currentHum = currentChar and currentChar:FindFirstChildOfClass("Humanoid")
					if not currentChar or (currentHum and currentHum.Health <= 0) then
						pcall(function()
							player:LoadCharacter()
						end)
					end
				end
			end)
		end
	end)
end

--[[
	Starts a chapter session for the designated player.
	Security & Stability:
	- Guards against double-starting: if already loading or running, ignores the request.
	- Validates that the player has unlocked the requested chapter.
	- Coordinates map loading, character spawning, checkpoint setup, and objective launch.
	- Cleanly rolls back map and character if loading fails partway through.
--]]
function ChapterService:PlayChapter(player: Player, chapterId: number): boolean
	local userId = player.UserId

	-- 1. Guard against double-starting
	if isChapterLoading[userId] or activeChapters[userId] ~= nil then
		warn(string.format("[ChapterService] Ignoring PLAY request from %s for Chapter %d: chapter is already loading or active.",
			player.Name, chapterId))
		return false
	end
	isChapterLoading[userId] = true
	chapterSessionStates[userId] = "Loading"

	-- 2. Verify chapter exists in registry
	local chapterInfo = ChapterData.GetChapterById(chapterId)
	if not chapterInfo then
		warn(string.format("[ChapterService] Chapter %d does not exist in ChapterData.", chapterId))
		isChapterLoading[userId] = nil
		chapterSessionStates[userId] = nil
		return false
	end

	-- 3. Verify player has unlocked this chapter (Chapter 1 is always unlocked)
	local saveService = getSaveService()
	local progress = saveService:GetProgress(player)
	local isUnlocked = (chapterId == 1) or table.find(progress.unlockedChapters, chapterId) ~= nil

	if not isUnlocked then
		warn(string.format("[ChapterService] %s attempted to play locked Chapter %d.", player.Name, chapterId))
		isChapterLoading[userId] = nil
		chapterSessionStates[userId] = nil
		return false
	end

	print(string.format("[ChapterService] Beginning load sequence for Chapter %d ('%s') for %s.",
		chapterId, chapterInfo.title, player.Name))

	-- 4. Notify client to display simple loading screen
	chapterLifecycleEvent:FireClient(player, {
		State = "Loading",
		ChapterId = chapterId,
		Title = chapterInfo.title,
	})

	local loadOk, loadErr = pcall(function()
		-- 5. Load map geometry from ServerStorage (or procedural placeholder)
		MapManager.LoadMap(chapterId)

		-- 6. Retrieve data-driven chapter configuration
		local chapterConfig = ChapterRegistry.GetConfig(chapterId)

		-- 7. Initialize subsystem managers
		CheckpointManager.Init(chapterConfig)
		DialogueManager.Init(chapterConfig, saveService)

		-- 8. Spawn player character
		-- Since Players.CharacterAutoLoads = false, we manually call LoadCharacter here
		local ok, err = pcall(function()
			player:LoadCharacter()
		end)
		if not ok then
			error(string.format("Failed to load character: %s", tostring(err)))
		end

		-- Teleport character to initial chapter spawn / checkpoint
		task.wait(0.2)
		CheckpointManager.TeleportToCheckpoint(player)
		if player.Character then
			bindCharacterDeath(player, player.Character, chapterId)
		end

		-- 9. Setup respawn handler: if player dies during chapter, respawn at last checkpoint
		if characterRespawnConns[userId] then
			characterRespawnConns[userId]:Disconnect()
		end

		characterRespawnConns[userId] = player.CharacterAdded:Connect(function(newChar)
			task.wait(0.15)
			if activeChapters[userId] == chapterId then
				if chapterSessionStates[userId] == "Playing" then
					print(string.format("[ChapterService] Respawning %s at last checkpoint with objectives restored.", player.Name))
					DialogueManager.CancelDialogue(player)
					CheckpointManager.TeleportToCheckpoint(player)
					ObjectiveManager.RestoreCurrentObjective(player)
					bindCharacterDeath(player, newChar, chapterId)
				elseif chapterSessionStates[userId] == "Completed" then
					print(string.format("[ChapterService] Character spawned while chapter is Completed for %s; keeping frozen.", player.Name))
					local hum = newChar:FindFirstChildOfClass("Humanoid")
					if hum then
						hum.WalkSpeed = 0
						hum.JumpPower = 0
						hum.JumpHeight = 0
					end
				end
			end
		end)

		-- 10. Update tracking states
		activeChapters[userId] = chapterId
		chapterSessionStates[userId] = "Playing"
		isChapterLoading[userId] = nil

		-- 11. Notify client that chapter is now running (hides loading screen, hides main menu, enables camera)
		chapterLifecycleEvent:FireClient(player, {
			State = "Playing",
			ChapterId = chapterId,
			Title = chapterInfo.title,
		})

		-- 12. Launch server-validated objective progression
		ObjectiveManager.Start(player, chapterConfig, function()
			self:CompleteChapter(player, chapterId)
		end)
	end)

	if not loadOk then
		warn(string.format("[ChapterService] Load sequence failed for Chapter %d for %s: %s. Cleaning up map and character...",
			chapterId, player.Name, tostring(loadErr)))
		self:UnloadChapter(player)
		activeChapters[userId] = nil
		chapterSessionStates[userId] = nil
		isChapterLoading[userId] = nil
		return false
	end

	print(string.format("[ChapterService] Chapter %d ('%s') successfully launched for %s.",
		chapterId, chapterInfo.title, player.Name))
	return true
end

--[[
	Allows a player to abort and leave a running chapter session:
	- Unloads chapter map and destroys player character
	- Resets chapter tracking and double-start guards
	- Explicitly does NOT save completion or progress flags
	- Fires ReturnedToMenu lifecycle state to client
--]]
function ChapterService:LeaveChapter(player: Player): boolean
	local userId = player.UserId

	-- If session is already completed, LeaveChapter behaves the same as ContinueFromChapter
	if chapterSessionStates[userId] == "Completed" then
		self:HandleContinueFromChapter(player)
		return true
	end

	print(string.format("[ChapterService] Player %s requested to LEAVE chapter (abort mission).", player.Name))

	-- 1. Unload map and cleanup chapter session
	self:UnloadChapter(player)

	-- 2. Reset double-start guard and chapter state
	activeChapters[userId] = nil
	chapterSessionStates[userId] = nil
	isChapterLoading[userId] = nil

	-- 3. Notify client that it returned to menu
	chapterLifecycleEvent:FireClient(player, {
		State = "ReturnedToMenu",
	})

	print(string.format("[ChapterService] Player %s cleanly left chapter session without saving completion.", player.Name))
	return true
end

--[[
	Handles chapter completion:
	- Marks chapter completed in SaveService
	- Unlocks the next chapter using `nextChapterId` from ChapterData (never assumes id + 1!)
	- Shows end card to client
	- Keeps map and character loaded until ContinueFromChapter arrives (or 90s safety + 10s grace timeout)
--]]
function ChapterService:CompleteChapter(player: Player, chapterId: number)
	local userId = player.UserId
	if activeChapters[userId] ~= chapterId then return end
	if chapterSessionStates[userId] == "Completed" then return end

	chapterSessionStates[userId] = "Completed"

	local chapterInfo = ChapterData.GetChapterById(chapterId)
	local saveService = getSaveService()

	print(string.format("[ChapterService] Player %s COMPLETED Chapter %d ('%s')!",
		player.Name, chapterId, chapterInfo and chapterInfo.title or "UNKNOWN"))

	-- 1. Mark completed in SaveService
	saveService:CompleteChapter(player, chapterId)

	-- 2. Unlock next chapter dynamically via nextChapterId
	local nextId = chapterInfo and chapterInfo.nextChapterId
	if nextId then
		saveService:UnlockChapter(player, nextId)
		print(string.format("[ChapterService] Dynamic progression: unlocked nextChapterId = %d for %s.", nextId, player.Name))
	else
		print(string.format("[ChapterService] Chapter %d has no nextChapterId (finale or terminal chapter).", chapterId))
	end

	-- Force an immediate save to persist progression
	saveService:SaveData(player, true)

	-- 3. Cleanup objective validation so no world triggers re-fire while waiting
	ObjectiveManager.Cleanup()

	-- 4. Notify client to display end screen
	chapterLifecycleEvent:FireClient(player, {
		State = "Completed",
		ChapterId = chapterId,
		Title = chapterInfo and chapterInfo.title or "CHAPTER COMPLETE",
		NextChapterId = nextId,
	})

	-- 5. Safety timeout: auto-continue after 90s + 10s grace = 100s if no input received
	task.delay(100, function()
		if player.Parent and chapterSessionStates[userId] == "Completed" then
			print(string.format("[ChapterService] Safety timeout reached for %s. Auto-continuing to menu.", player.Name))
			self:HandleContinueFromChapter(player)
		end
	end)
end

--[[
	Handles continuation back to the menu following chapter completion:
	- Validates that the calling player has an active session in the 'Completed' state
	- Ignores invalid calls and repeated requests
	- Unloads the chapter map and player character
	- Resets session tracking and double-start guards
	- Fires ReturnedToMenu to client
	- Never grants or revokes completion in this path
--]]
function ChapterService:HandleContinueFromChapter(player: Player)
	local userId = player.UserId
	if chapterSessionStates[userId] ~= "Completed" then
		return
	end

	print(string.format("[ChapterService] ContinueFromChapter validated for %s.", player.Name))

	-- Transition out of Completed state immediately to prevent re-entrancy / double unload
	chapterSessionStates[userId] = nil

	-- Unload map, character, and resources
	self:UnloadChapter(player)

	-- Fire ReturnedToMenu to client
	chapterLifecycleEvent:FireClient(player, {
		State = "ReturnedToMenu",
	})
	print(string.format("[ChapterService] Returned %s to Main Menu after chapter completion.", player.Name))
end

--[[
	Unloads any active chapter environment for the player and cleans up resources.
--]]
function ChapterService:UnloadChapter(player: Player)
	local userId = player.UserId

	if characterRespawnConns[userId] then
		characterRespawnConns[userId]:Disconnect()
		characterRespawnConns[userId] = nil
	end

	if characterDeathConns[userId] then
		characterDeathConns[userId]:Disconnect()
		characterDeathConns[userId] = nil
	end

	ObjectiveManager.Cleanup()
	DialogueManager.Cleanup()
	CheckpointManager.Cleanup()
	MapManager.UnloadMap()

	-- Cleanly despawn character to return to cinematic menu camera state
	if player.Character then
		player.Character:Destroy()
		player.Character = nil
	end

	activeChapters[userId] = nil
	chapterSessionStates[userId] = nil
	isChapterLoading[userId] = nil
	print(string.format("[ChapterService] Successfully unloaded chapter session for %s.", player.Name))
end

--[[
	Returns the ID of the chapter currently being played by the player, or nil if in menu.
--]]
function ChapterService:GetCurrentChapter(player: Player): number?
	return activeChapters[player.UserId]
end

return ChapterService
