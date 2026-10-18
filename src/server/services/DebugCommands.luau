--!strict
--[[
	DebugCommands.luau
	Server-side Studio-only debugging commands module.

	=============================================================================
	WHERE COMMANDS ARE REGISTERED AND WHY THEY ARE STUDIO-ONLY:
	=============================================================================
	1. REGISTRATION LOCATION:
	   Commands are created as `TextChatCommand` instances under Roblox's modern
	   `TextChatService` (specifically parented inside `TextChatService.TextChatCommands`).
	   When a player types a registered command alias (e.g. `/unlock` or `/resetsave`),
	   TextChatService intercepts it, prevents it from sending as a public chat message,
	   and fires the server-side `Triggered` event.

	2. WHY THEY ARE STRICTLY STUDIO-ONLY:
	   - Cheating Prevention: Allowing `/unlock <n>` or `/resetsave` in live games
	     would let players bypass story progression or accidentally wipe their progress.
	   - Security Boundary: By wrapping the entire command creation inside a check for
	     `RunService:IsStudio()`, the `TextChatCommand` instances and chat listeners
	     are NEVER instantiated in production builds. In production, this module is an
	     inert no-op.
	=============================================================================
--]]

local TextChatService = game:GetService("TextChatService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ChapterData = require(Shared:WaitForChild("ChapterData"))

local DebugCommands = {}
local isInitialized = false

--[[
	Finds or creates the TextChatCommands folder inside TextChatService.
	Roblox TextChatService registers commands located in this folder.
--]]
local function getTextChatCommandsFolder(): Instance
	local folder = TextChatService:FindFirstChild("TextChatCommands")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "TextChatCommands"
		folder.Parent = TextChatService
	end
	return folder
end

--[[
	Handles the `/unlock <n>` command logic for a given player.
	Validates that:
	1. The argument is provided and parses into a positive integer.
	2. The chapter exists in ChapterData registry.
	Then calls SaveService:UnlockChapter for the calling player only.
--]]
local function handleUnlockCommand(player: Player, argStr: string?, saveService: any)
	local trimmedArg = if argStr then string.match(argStr, "^%s*(.-)%s*$") else nil
	if not trimmedArg or #trimmedArg == 0 then
		warn(string.format("[DebugCommands] /unlock missing argument for %s. Usage: /unlock <chapterNumber>", player.Name))
		return
	end

	local chapterNum = tonumber(trimmedArg)
	if not chapterNum or chapterNum < 1 or (chapterNum % 1 ~= 0) then
		warn(string.format("[DebugCommands] /unlock failed for %s: '%s' is not a valid chapter number. Must be a positive integer.",
			player.Name, tostring(trimmedArg)))
		return
	end

	local chapterInfo = ChapterData.GetChapterById(chapterNum)
	if not chapterInfo then
		local totalChapters = #ChapterData.GetAllChapters()
		warn(string.format("[DebugCommands] /unlock failed for %s: Chapter %d does not exist in ChapterData (valid chapters: 1-%d).",
			player.Name, chapterNum, totalChapters))
		return
	end

	saveService:UnlockChapter(player, chapterNum)
	print(string.format("[DebugCommands] [STUDIO] Successfully unlocked Chapter %d ('%s') for %s (%d). Note: If Chapter Select is currently open, close and reopen it to view the updated cards.",
		chapterNum, chapterInfo.title, player.Name, player.UserId))
end

--[[
	Handles the `/resetsave` command logic for a given player.
	Resets both in-memory cache and DataStore progress back to initial schema defaults.
--]]
local function handleResetSaveCommand(player: Player, saveService: any)
	print(string.format("[DebugCommands] [STUDIO] /resetsave initiated for %s (%d)...", player.Name, player.UserId))
	local ok = saveService:ResetSave(player)
	if ok then
		print(string.format("[DebugCommands] [STUDIO] Save profile reset successfully for %s (%d). Note: If Chapter Select is open, close and reopen it to view the reset cards.",
			player.Name, player.UserId))
	else
		warn(string.format("[DebugCommands] [STUDIO] Failed to reset save profile for %s (%d).", player.Name, player.UserId))
	end
end

--[[
	Handles the `/finishchapter` command logic for a given player.
	Instantly triggers completion of the player's active chapter session
	via the identical code path as the real chapter end trigger.
--]]
local function handleFinishChapterCommand(player: Player)
	local ok, ChapterService = pcall(function()
		return require(script.Parent:WaitForChild("ChapterService"))
	end)
	if not ok or not ChapterService then
		warn("[DebugCommands] /finishchapter failed: ChapterService not found.")
		return
	end

	local activeChapterId = ChapterService:GetCurrentChapter(player)
	if not activeChapterId then
		warn(string.format("[DebugCommands] /finishchapter failed for %s: player is not in an active chapter session.", player.Name))
		return
	end

	print(string.format("[DebugCommands] [STUDIO] /finishchapter triggered for %s (Chapter %d). Completing chapter...",
		player.Name, activeChapterId))
	ChapterService:CompleteChapter(player, activeChapterId)
end

--[[
	Handles the `/validatemap [n]` command logic.
	Validates the pre-built map for chapter n (or current chapter if omitted) WITHOUT launching,
	and prints PASS or each error/warning.
--]]
local function handleValidateMapCommand(player: Player, argStr: string?)
	local trimmed = if argStr then string.match(argStr, "^%s*(.-)%s*$") else nil
	local chapterNum: number? = nil

	if trimmed and #trimmed > 0 then
		local parsed = tonumber(trimmed)
		if not parsed or parsed < 1 or (parsed % 1 ~= 0) then
			warn(string.format("[DebugCommands] /validatemap failed for %s: '%s' is not a valid chapter number. Must be a positive integer.",
				player.Name, tostring(trimmed)))
			return
		end
		local chapterInfo = ChapterData.GetChapterById(parsed)
		if not chapterInfo then
			local total = #ChapterData.GetAllChapters()
			warn(string.format("[DebugCommands] /validatemap failed for %s: Chapter %d does not exist in ChapterData (valid chapters: 1-%d).",
				player.Name, parsed, total))
			return
		end
		chapterNum = parsed
	else
		-- When omitted, use current chapter if player is in a session, else default to Chapter 2
		local okCS, ChapterService = pcall(function()
			return require(script.Parent:WaitForChild("ChapterService"))
		end)
		local activeChapter = if okCS and ChapterService then ChapterService:GetCurrentChapter(player) else nil
		chapterNum = activeChapter or 2
	end

	local ChapterRegistry = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ChapterRegistry"))
	local MapManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("MapManager"))

	local chapterConfig = ChapterRegistry.GetConfig(chapterNum)
	local prebuiltMap, mapName = MapManager.GetPrebuiltMap(chapterNum, chapterConfig)

	print(string.format("[MapManager] /validatemap running for Chapter %d ('%s')...", chapterNum, mapName))

	if not prebuiltMap then
		warn(string.format("[MapManager] /validatemap: FAIL — No pre-built map found in ServerStorage.ChapterMaps for Chapter %d ('%s').",
			chapterNum, mapName))
		return
	end

	local errors, warnings = MapManager.ValidateMap(prebuiltMap, chapterConfig)
	print(string.format("[MapManager] Validation report for '%s' (Chapter %d):", mapName, chapterNum))

	if #errors == 0 then
		print(string.format("  PASS: 0 errors, %d warning(s).", #warnings))
	else
		warn(string.format("  FAIL: %d error(s), %d warning(s):", #errors, #warnings))
		for _, err in ipairs(errors) do
			warn(string.format("    [ERROR] %s", err))
		end
	end

	if #warnings > 0 then
		for _, w in ipairs(warnings) do
			warn(string.format("    [WARNING] %s", w))
		end
	end
end

--[[
	Initializes the Studio debug commands using TextChatService.TextChatCommand.
	Outside Studio, this function exits immediately and registers nothing.
--]]
function DebugCommands.Init(saveService: any)
	-- Guard clause: commands MUST ONLY exist in Studio
	if not RunService:IsStudio() then
		print("[DebugCommands] Production environment detected: DebugCommands disabled.")
		return
	end

	if isInitialized then return end
	isInitialized = true

	print("[DebugCommands] Registering Studio debug commands (/unlock <n>, /resetsave, /finishchapter)...")

	local commandsFolder = getTextChatCommandsFolder()
	local lastExecution: { [string]: number } = {}

	local function debounceCommand(userId: number, commandName: string): boolean
		local key = string.format("%d_%s", userId, commandName)
		local now = os.clock()
		if lastExecution[key] and (now - lastExecution[key]) < 0.8 then
			return false
		end
		lastExecution[key] = now
		return true
	end

	-- 1. Create TextChatCommand for /unlock
	local unlockCommand = commandsFolder:FindFirstChild("UnlockCommand") :: TextChatCommand?
	if not unlockCommand then
		unlockCommand = Instance.new("TextChatCommand")
		unlockCommand.Name = "UnlockCommand"
		unlockCommand.PrimaryAlias = "/unlock"
		unlockCommand.SecondaryAlias = "/unlockchapter"
		unlockCommand.Parent = commandsFolder
	end

	unlockCommand.Triggered:Connect(function(textSource: TextSource, rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "unlock") then return end

		-- Extract chapter number after the command alias
		local cleanText = string.gsub(rawText, "%s+", " ")
		local _, argStr = string.match(cleanText, "^(%S+)%s*(.*)$")
		handleUnlockCommand(player, argStr, saveService)
	end)

	-- 2. Create TextChatCommand for /resetsave
	local resetSaveCommand = commandsFolder:FindFirstChild("ResetSaveCommand") :: TextChatCommand?
	if not resetSaveCommand then
		resetSaveCommand = Instance.new("TextChatCommand")
		resetSaveCommand.Name = "ResetSaveCommand"
		resetSaveCommand.PrimaryAlias = "/resetsave"
		resetSaveCommand.Parent = commandsFolder
	end

	resetSaveCommand.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "resetsave") then return end

		handleResetSaveCommand(player, saveService)
	end)

	-- 3. Create TextChatCommand for /finishchapter
	local finishChapterCommand = commandsFolder:FindFirstChild("FinishChapterCommand") :: TextChatCommand?
	if not finishChapterCommand then
		finishChapterCommand = Instance.new("TextChatCommand")
		finishChapterCommand.Name = "FinishChapterCommand"
		finishChapterCommand.PrimaryAlias = "/finishchapter"
		finishChapterCommand.SecondaryAlias = "/completechapter"
		finishChapterCommand.Parent = commandsFolder
	end

	finishChapterCommand.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "finishchapter") then return end

		handleFinishChapterCommand(player)
	end)

	-- 4. Create TextChatCommand for /validatemap
	local validateMapCommand = commandsFolder:FindFirstChild("ValidateMapCommand") :: TextChatCommand?
	if not validateMapCommand then
		validateMapCommand = Instance.new("TextChatCommand")
		validateMapCommand.Name = "ValidateMapCommand"
		validateMapCommand.PrimaryAlias = "/validatemap"
		validateMapCommand.Parent = commandsFolder
	end

	validateMapCommand.Triggered:Connect(function(textSource: TextSource, rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "validatemap") then return end

		local cleanText = string.gsub(rawText, "%s+", " ")
		local _, argStr = string.match(cleanText, "^(%S+)%s*(.*)$")
		handleValidateMapCommand(player, argStr)
	end)

	-- 5. Fallback listener via player.Chatted (ensures commands work in Studio even if LegacyChat is active)
	local function hookPlayerChatted(player: Player)
		player.Chatted:Connect(function(message: string)
			local clean = string.gsub(message, "^%s*(.-)%s*$", "%1")
			local lowerClean = string.lower(clean)

			if string.sub(lowerClean, 1, 8) == "/unlock " or lowerClean == "/unlock" then
				if not debounceCommand(player.UserId, "unlock") then return end
				local argStr = string.sub(clean, 9)
				handleUnlockCommand(player, argStr, saveService)
			elseif lowerClean == "/resetsave" then
				if not debounceCommand(player.UserId, "resetsave") then return end
				handleResetSaveCommand(player, saveService)
			elseif lowerClean == "/finishchapter" or lowerClean == "/completechapter" then
				if not debounceCommand(player.UserId, "finishchapter") then return end
				handleFinishChapterCommand(player)
			elseif string.sub(lowerClean, 1, 13) == "/validatemap " or lowerClean == "/validatemap" then
				if not debounceCommand(player.UserId, "validatemap") then return end
				local argStr = string.sub(clean, 14)
				handleValidateMapCommand(player, argStr)
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayerChatted(player)
	end
	Players.PlayerAdded:Connect(hookPlayerChatted)

	print("[DebugCommands] Studio debug commands registered successfully (/unlock, /resetsave, /finishchapter, /validatemap).")
end

return DebugCommands
