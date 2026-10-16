--!strict
--[[
	SaveService.luau
	Server-side service responsible for persistent player progression and settings.

	=============================================================================
	PLAIN-ENGLISH GUIDE TO HOW SAVES WORK:
	=============================================================================
	1. IN-MEMORY CACHE (Speed & Reliability):
	   When players join, their save data is read from Roblox's cloud DataStore and
	   kept in RAM (`sessionCache`). All gameplay changes (unlocking a chapter, completing
	   a mission, setting a dialogue choice flag) modify this fast in-memory copy.
	   When the player leaves or the game shuts down, the cache is saved back to the cloud.

	2. DATASTORE RETRY MECHANISM (Network Resilience):
	   Communicating with Roblox DataStore servers happens over the internet and can
	   occasionally fail due to network blips or rate limits.
	   Every DataStore call (`GetAsync`, `SetAsync`) is wrapped in a protected call (`pcall`)
	   with up to 3 retries and an increasing delay (1s, 2s) between attempts.

	3. DATA-LOSS PROTECTION & THE "UNSAFE" RULE (Crucial Safety):
	   If a player joins and their data fails to load after all 3 retries (e.g. Roblox DataStore
	   is experiencing an outage), we mark their session as "UNSAFE".
	   We give them temporary default data so they can still play without crashing, but
	   we strictly DISABLE saving to the DataStore for that session.
	   This guarantees that temporary default data can NEVER overwrite or erase their
	   real, permanent progress in the cloud!

	4. SECURITY & CLIENT ISOLATION:
	   Clients can only read their own progress via the `GetProgress` RemoteFunction,
	   which sends back an independent clone/copy of their data table.
	   Clients can NEVER write or dictate progress values to the server. Only verified
	   server scripts can call `UnlockChapter`, `CompleteChapter`, and `SetChoiceFlag`.
--]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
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

-- Unsafe player tracker for data-loss protection: [userId] = true
local unsafePlayers: { [number]: boolean } = {}

-- Last saved timestamp tracker for per-player rate limiting / cooldown: [userId] = os.time()
local lastSaveTimes: { [number]: number } = {}

-- Lazy-loaded DataStore instance
local gameDataStore: GlobalDataStore? = nil

--[[
	Returns the game DataStore instance, creating the reference on first call.
	Using lazy initialization prevents errors if DataStoreService is temporarily unavailable
	during early module require.
--]]
local function getDataStore(): GlobalDataStore
	if not gameDataStore then
		gameDataStore = DataStoreService:GetDataStore(Constants.DATA_STORE_KEY)
	end
	return gameDataStore :: GlobalDataStore
end

--[[
	Deep-copies a table so that references are never shared between server cache and client returns.
	This prevents the client or external code from mutating server memory.
--]]
local function deepCopy<T>(original: T): T
	if typeof(original) ~= "table" then
		return original
	end
	local copy = {}
	for k, v in pairs(original :: any) do
		copy[deepCopy(k)] = deepCopy(v)
	end
	return copy :: any
end

--[[
	Returns default initial save data for a brand new player.
	Format:
	- version = 1 (enables schema migrations in future updates)
	- unlockedChapters = { 1 } (Chapter 1 is always unlocked by default)
	- completedChapters = {} (No chapters finished yet)
	- choiceFlags = {} (Empty story choices table)
	- settings = default volume levels
--]]
local function getDefaultSaveData(): PlayerSaveData
	return {
		version = 1,
		unlockedChapters = { 1 },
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

--[[
	Merges raw loaded data from the DataStore with default schema values.
	Why this exists:
	As the game develops and new fields are added (e.g. new chapters, inventory, choices),
	existing players' save files won't have those new keys yet.
	Merging guarantees that missing keys are filled in with defaults, so new code never
	crashes when accessing a field on an old save file.
--]]
local function mergeWithDefaults(loaded: any): PlayerSaveData
	local defaults = getDefaultSaveData()
	if typeof(loaded) ~= "table" then
		return defaults
	end

	local merged: PlayerSaveData = {
		version = tonumber(loaded.version) or defaults.version,
		unlockedChapters = {},
		completedChapters = {},
		choiceFlags = {},
		settings = defaults.settings,
		lastPlayedTimestamp = os.time(),
	}

	-- 1. Merge unlocked chapters (array of chapter IDs)
	if typeof(loaded.unlockedChapters) == "table" then
		for _, id in pairs(loaded.unlockedChapters) do
			if typeof(id) == "number" and not table.find(merged.unlockedChapters, id) then
				table.insert(merged.unlockedChapters, id)
			end
		end
	end
	-- Rule: Chapter 1 MUST always be unlocked
	if not table.find(merged.unlockedChapters, 1) then
		table.insert(merged.unlockedChapters, 1)
	end
	table.sort(merged.unlockedChapters)

	-- 2. Merge completed chapters (array of chapter IDs)
	if typeof(loaded.completedChapters) == "table" then
		for _, id in pairs(loaded.completedChapters) do
			if typeof(id) == "number" and not table.find(merged.completedChapters, id) then
				table.insert(merged.completedChapters, id)
			end
		end
		table.sort(merged.completedChapters)
	end

	-- 3. Merge story choice flags (key-value dictionary)
	if typeof(loaded.choiceFlags) == "table" then
		for k, v in pairs(loaded.choiceFlags) do
			if typeof(k) == "string" then
				merged.choiceFlags[k] = v
			end
		end
	end

	-- 4. Merge client settings
	if typeof(loaded.settings) == "table" and defaults.settings then
		merged.settings = {
			MasterVolume = math.clamp(tonumber(loaded.settings.MasterVolume) or defaults.settings.MasterVolume, 0, 1),
			MusicVolume = math.clamp(tonumber(loaded.settings.MusicVolume) or defaults.settings.MusicVolume, 0, 1),
			SfxVolume = math.clamp(tonumber(loaded.settings.SfxVolume) or defaults.settings.SfxVolume, 0, 1),
		}
	end

	return merged
end

--[[
	Retries a DataStore operation up to 3 times with an increasing delay between attempts.
	Why this exists:
	DataStore requests can fail due to momentary internet hiccups or Roblox backend throttling.
	Retrying with a delay (1s, 2s) gives the network time to recover before throwing an error.
--]]
local function retryDataStoreOperation<T>(operationName: string, operation: () -> T): (boolean, T?, string?)
	local attempts = 0
	local maxAttempts = 3
	local lastError: string? = nil

	while attempts < maxAttempts do
		attempts += 1
		local ok, result = pcall(operation)
		if ok then
			return true, result, nil
		end

		lastError = tostring(result)
		warn(string.format("[SaveService] DataStore %s attempt %d/%d failed: %s", operationName, attempts, maxAttempts, lastError))

		if attempts < maxAttempts then
			-- Increasing backoff delay: 1st retry waits 1s, 2nd retry waits 2s
			task.wait(attempts * 1.0)
		end
	end

	return false, nil, lastError
end

--[[
	Sets up the in-game chat listener for Studio debugging commands.
	Listens for `/resetsave` to wipe progress back to defaults when testing in Studio.
--]]
local function setupChatCommands(player: Player)
	player.Chatted:Connect(function(message: string)
		local cleanMessage = string.lower(string.match(message, "^%s*(.-)%s*$") or "")
		if cleanMessage == "/resetsave" then
			if RunService:IsStudio() then
				print(string.format("[SaveService] Studio chat command /resetsave received from %s.", player.Name))
				SaveService:ResetSave(player)
			else
				warn(string.format("[SaveService] Command /resetsave from %s ignored: command is Studio-only.", player.Name))
			end
		end
	end)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Service Lifecycle
-- ─────────────────────────────────────────────────────────────────────────────

function SaveService:Init()
	print("[SaveService] Initializing...")
end

function SaveService:Start()
	print("[SaveService] Starting...")

	-- 1. Initialize server remotes
	Remotes.InitServer()

	-- 2. Setup listener for volume and audio settings updates from client
	local updateSettingsEvent = Remotes.GetRemoteEvent(Constants.REMOTES.UPDATE_SETTINGS)
	updateSettingsEvent.OnServerEvent:Connect(function(player: Player, newSettings: any)
		if typeof(newSettings) ~= "table" then return end
		local data = sessionCache[player.UserId]
		if not data or not data.settings then return end

		local musicVol = math.clamp(tonumber(newSettings.MusicVolume) or data.settings.MusicVolume, 0, 1)
		local sfxVol = math.clamp(tonumber(newSettings.SfxVolume) or data.settings.SfxVolume, 0, 1)
		local masterVol = math.clamp(tonumber(newSettings.MasterVolume) or data.settings.MasterVolume, 0, 1)

		data.settings.MusicVolume = musicVol
		data.settings.SfxVolume = sfxVol
		data.settings.MasterVolume = masterVol
	end)

	-- 3. RemoteFunction: GetSettings (answers client requests for saved volume)
	local getSettingsFunc = Remotes.GetRemoteFunction(Constants.REMOTES.GET_SETTINGS)
	getSettingsFunc.OnServerInvoke = function(player: Player)
		local data = sessionCache[player.UserId]
		if data and data.settings then
			return deepCopy(data.settings)
		end
		return deepCopy(Constants.DEFAULT_SETTINGS)
	end

	-- 4. RemoteFunction: GetProgress (answers client queries for unlocked chapters & story choices)
	-- Security rule: Never accepts progress values from the client; only returns the authenticated player's own copy.
	local getProgressFunc = Remotes.GetRemoteFunction(Constants.REMOTES.GET_PROGRESS)
	getProgressFunc.OnServerInvoke = function(player: Player)
		return self:GetProgress(player)
	end

	-- 5. Player lifecycle connections
	for _, player in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			self:LoadData(player)
			setupChatCommands(player)
		end)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		self:LoadData(player)
		setupChatCommands(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		self:SaveData(player, true) -- Force save when leaving
		sessionCache[player.UserId] = nil
		unsafePlayers[player.UserId] = nil
		lastSaveTimes[player.UserId] = nil
	end)

	-- 6. Periodic auto-save loop: runs every 5 minutes (Constants.DEFAULT_AUTOSAVE_INTERVAL)
	task.spawn(function()
		while true do
			task.wait(Constants.DEFAULT_AUTOSAVE_INTERVAL)
			print("[SaveService] Periodic 5-minute auto-save triggered for all active players...")
			for _, player in ipairs(Players:GetPlayers()) do
				task.spawn(function()
					self:SaveData(player)
				end)
			end
		end
	end)

	-- 7. Game shutdown handler (BindToClose): saves all players before server terminates
	game:BindToClose(function()
		print("[SaveService] Server shutting down (BindToClose). Saving all active profiles...")
		local threads = {}
		for _, player in ipairs(Players:GetPlayers()) do
			local thread = task.spawn(function()
				self:SaveData(player, true) -- Force save bypassing cooldown
			end)
			table.insert(threads, thread)
		end
		task.wait(2.5)
	end)
end

-- ─────────────────────────────────────────────────────────────────────────────
-- DataStore Operations
-- ─────────────────────────────────────────────────────────────────────────────

--[[
	Loads player data from the DataStore with retry logic.
	Data-loss protection rule:
	If loading fails after all 3 retries, marks the player's profile as "unsafe".
	In this state, saving to the DataStore is strictly disabled for the rest of the
	session so temporary defaults can never overwrite real progress.
--]]
function SaveService:LoadData(player: Player): PlayerSaveData
	local userId = player.UserId
	local key = tostring(userId)

	local success, loadedData, err = retryDataStoreOperation("GetAsync", function()
		local ds = getDataStore()
		return ds:GetAsync(key)
	end)

	if success then
		local cleanData = mergeWithDefaults(loadedData)
		sessionCache[userId] = cleanData
		unsafePlayers[userId] = nil
		print(string.format("[SaveService] Successfully loaded profile for %s (%d) [v%d, %d unlocked chapters].",
			player.Name, userId, cleanData.version, #cleanData.unlockedChapters))
		return cleanData
	else
		-- Mark as unsafe: prevent accidental overwrite of existing cloud progress
		unsafePlayers[userId] = true
		local fallbackData = getDefaultSaveData()
		sessionCache[userId] = fallbackData
		warn(string.format("[SaveService] DATA-LOSS PROTECTION: Failed to load data for %s (%d) after 3 retries. Error: %s. Marked as UNSAFE (saving disabled for this session).",
			player.Name, userId, tostring(err)))
		return fallbackData
	end
end

--[[
	Saves the player's in-memory session data to the DataStore.
	- Respects the "unsafe" protection rule: never writes if loading failed.
	- Throttled by a short per-player cooldown (Constants.SAVE_COOLDOWN) to avoid DataStore quota exhaustion.
	- Can be forced (force = true) when leaving or during game:BindToClose.
--]]
function SaveService:SaveData(player: Player, force: boolean?): boolean
	local userId = player.UserId
	local key = tostring(userId)

	-- 1. Data-loss protection check
	if unsafePlayers[userId] then
		warn(string.format("[SaveService] DATA-LOSS PROTECTION: Save skipped for %s (%d) because profile is in an UNSAFE state.",
			player.Name, userId))
		return false
	end

	local data = sessionCache[userId]
	if not data then
		return false
	end

	-- 2. Per-player save cooldown check
	local now = os.time()
	local lastSave = lastSaveTimes[userId] or 0
	if not force and (now - lastSave < Constants.SAVE_COOLDOWN) then
		-- Cooldown still active; skip this save request
		return false
	end
	lastSaveTimes[userId] = now

	-- 3. Package data matching schema
	local dataToSave = {
		version = data.version or 1,
		unlockedChapters = data.unlockedChapters,
		completedChapters = data.completedChapters,
		choiceFlags = data.choiceFlags,
		settings = data.settings,
	}

	local success, _, err = retryDataStoreOperation("SetAsync", function()
		local ds = getDataStore()
		ds:SetAsync(key, dataToSave)
	end)

	if success then
		print(string.format("[SaveService] Successfully saved profile for %s (%d).", player.Name, userId))
		return true
	else
		warn(string.format("[SaveService] Failed to save profile for %s (%d) after 3 retries: %s",
			player.Name, userId, tostring(err)))
		return false
	end
end

-- ─────────────────────────────────────────────────────────────────────────────
-- Server-Side API (Callable ONLY by other server scripts, NOT clients)
-- ─────────────────────────────────────────────────────────────────────────────

--[[
	Returns a safe deep-copy of the calling player's progress.
	Never returns the live cache reference to prevent accidental or malicious mutation.
--]]
function SaveService:GetProgress(player: Player): PlayerSaveData
	local data = sessionCache[player.UserId]
	if not data then
		return getDefaultSaveData()
	end
	return deepCopy(data)
end

--[[
	Unlocks a specific chapter for the designated player.
	Chapter 1 is always unlocked; unlocking subsequent chapters adds them to the unlocked list.
--]]
function SaveService:UnlockChapter(player: Player, chapterId: number)
	local data = sessionCache[player.UserId]
	if data then
		if not table.find(data.unlockedChapters, chapterId) then
			table.insert(data.unlockedChapters, chapterId)
			table.sort(data.unlockedChapters)
			print(string.format("[SaveService] Unlocked Chapter %d for %s.", chapterId, player.Name))
		end
	end
end

--[[
	Marks a chapter as completed for the designated player.
--]]
function SaveService:CompleteChapter(player: Player, chapterId: number)
	local data = sessionCache[player.UserId]
	if data then
		if not table.find(data.completedChapters, chapterId) then
			table.insert(data.completedChapters, chapterId)
			table.sort(data.completedChapters)
			print(string.format("[SaveService] Marked Chapter %d COMPLETED for %s.", chapterId, player.Name))
		end
	end
end

--[[
	Stores a narrative decision or story choice flag into the player's persistent session data.
--]]
function SaveService:SetChoiceFlag(player: Player, key: string, value: any)
	local data = sessionCache[player.UserId]
	if data then
		data.choiceFlags[key] = value
		print(string.format("[SaveService] Set choice flag '%s' = %s for %s.", key, tostring(value), player.Name))
	end
end

--[[
	Resets the player's save data back to defaults in both memory and cloud DataStore.
	SECURITY: Only operates inside Roblox Studio (RunService:IsStudio()). In live games, this is a no-op.
--]]
function SaveService:ResetSave(player: Player): boolean
	if not RunService:IsStudio() then
		warn(string.format("[SaveService] ResetSave denied for %s: only permitted in Roblox Studio.", player.Name))
		return false
	end

	local userId = player.UserId
	local key = tostring(userId)
	local defaultData = getDefaultSaveData()

	sessionCache[userId] = defaultData
	unsafePlayers[userId] = nil
	lastSaveTimes[userId] = os.time()

	local success, _, err = retryDataStoreOperation("SetAsync", function()
		local ds = getDataStore()
		ds:SetAsync(key, defaultData)
	end)

	if success then
		print(string.format("[SaveService] Successfully reset save data in Studio for %s (%d).", player.Name, userId))
		return true
	else
		warn(string.format("[SaveService] Failed to reset DataStore save data in Studio for %s (%d): %s",
			player.Name, userId, tostring(err)))
		return false
	end
end

--[[
	Returns the cached player data for internal server queries.
--]]
function SaveService:GetData(player: Player): PlayerSaveData?
	return sessionCache[player.UserId]
end

return SaveService
