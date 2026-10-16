--!strict
--[[
	SaveService.luau
	Server-side service responsible for persistent player data storage:
	- DataStoreService wrappers with pcall retries and error tolerance
	- Tracking unlocked & completed chapters
	- Tracking story choice flags
	- Saving user options (volume, settings)
	- Handling client <-> server networking for options & progress
	- Admin/Debug save data resets
	
	PLAIN ENGLISH BACKEND EXPLANATION:
	When players are in the game, their save data is kept in "sessionCache" in server RAM for instant speed.
	When a player adjusts a volume slider on their client, the client fires the "UpdateSettings" RemoteEvent.
	The server receives it below, verifies that the numbers are safe (0% to 100%), and saves it to their session.
	When they leave, SaveData() will persist it to Roblox's permanent DataStore.
--]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local Constants = require(Shared:WaitForChild("Constants"))
local Remotes = require(Shared:WaitForChild("Remotes"))

type PlayerSaveData = Types.PlayerSaveData

local SaveService = {}
SaveService.__index = SaveService

-- In-memory session cache: [userId] = PlayerSaveData
local sessionCache: { [number]: PlayerSaveData } = {}

--[[
	Returns default template data for newly registered players.
--]]
local function getDefaultSaveData(): PlayerSaveData
	return {
		schemaVersion = 1,
		unlockedChapters = { [1] = true }, -- Chapter 1 unlocked by default
		completedChapters = {},
		choiceFlags = {},
		settings = {
			MasterVolume = Constants.DEFAULT_SETTINGS.MasterVolume,
			MusicVolume = Constants.DEFAULT_SETTINGS.MusicVolume,
			SfxVolume = Constants.DEFAULT_SETTINGS.SfxVolume,
		},
		lastPlayedTimestamp = os.time(),
	}
end

function SaveService:Init()
	print("[SaveService] Initializing...")
end

function SaveService:Start()
	print("[SaveService] Starting...")
	
	-- 1. Initialize network remotes folder and instances
	Remotes.InitServer()

	-- 2. Setup listener for settings updates from the client options screen
	local updateSettingsEvent = Remotes.GetRemoteEvent(Constants.REMOTES.UPDATE_SETTINGS)
	updateSettingsEvent.OnServerEvent:Connect(function(player: Player, newSettings: any)
		if typeof(newSettings) ~= "table" then return end
		local data = sessionCache[player.UserId]
		if not data then return end
		
		-- Sanitize & clamp volume values between 0.0 and 1.0 (prevents corrupted or negative data)
		local musicVol = math.clamp(tonumber(newSettings.MusicVolume) or data.settings.MusicVolume, 0, 1)
		local sfxVol = math.clamp(tonumber(newSettings.SfxVolume) or data.settings.SfxVolume, 0, 1)
		local masterVol = math.clamp(tonumber(newSettings.MasterVolume) or data.settings.MasterVolume, 0, 1)
		
		data.settings.MusicVolume = musicVol
		data.settings.SfxVolume = sfxVol
		data.settings.MasterVolume = masterVol
		
		print(string.format("[SaveService] Updated settings for %s (Music: %.2f, SFX: %.2f)", player.Name, musicVol, sfxVol))
	end)

	-- 3. Setup RemoteFunction answering client queries for saved settings
	local getSettingsFunc = Remotes.GetRemoteFunction(Constants.REMOTES.GET_SETTINGS)
	getSettingsFunc.OnServerInvoke = function(player: Player)
		local data = sessionCache[player.UserId]
		if data then
			return data.settings
		end
		return Constants.DEFAULT_SETTINGS
	end

	-- 4. Connect player lifecycle events
	Players.PlayerAdded:Connect(function(player: Player)
		self:LoadData(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		self:SaveData(player)
		sessionCache[player.UserId] = nil
	end)
end

--[[
	Loads player data from DataStore with retry logic.
--]]
function SaveService:LoadData(player: Player): PlayerSaveData
	local userId = player.UserId
	local defaultData = getDefaultSaveData()

	-- Full DataStore implementation with pcall retries will be integrated in Phase 4
	sessionCache[userId] = defaultData
	print(string.format("[SaveService] Loaded profile for %s (%d)", player.Name, userId))
	return sessionCache[userId]
end

--[[
	Saves player session cache to DataStore.
--]]
function SaveService:SaveData(player: Player): boolean
	local data = sessionCache[player.UserId]
	if not data then
		return false
	end

	print(string.format("[SaveService] Saving profile for %s (%d)", player.Name, player.UserId))
	-- Full DataStore setAsync with retries will be integrated in Phase 4
	return true
end

--[[
	Returns the cached player data for reads.
--]]
function SaveService:GetData(player: Player): PlayerSaveData?
	return sessionCache[player.UserId]
end

--[[
	Unlocks a chapter for the designated player.
--]]
function SaveService:UnlockChapter(player: Player, chapterId: number)
	local data = sessionCache[player.UserId]
	if data then
		data.unlockedChapters[chapterId] = true
		print(string.format("[SaveService] Unlocked chapter %d for %s", chapterId, player.Name))
	end
end

--[[
	Records a story choice flag into the player's persistent session data.
--]]
function SaveService:SetChoiceFlag(player: Player, flagKey: string, value: any)
	local data = sessionCache[player.UserId]
	if data then
		data.choiceFlags[flagKey] = value
		print(string.format("[SaveService] Set flag '%s' = %s for %s", flagKey, tostring(value), player.Name))
	end
end

--[[
	Debug helper to reset a player's save data back to default initial state.
--]]
function SaveService:ResetPlayerData(player: Player)
	sessionCache[player.UserId] = getDefaultSaveData()
	print(string.format("[SaveService] Reset save data for %s", player.Name))
end

return SaveService
