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
--[[
	Helper to determine the target chapter ID (current active chapter or default 2).
--]]
local function getTargetChapterNumber(player: Player): number
	local okCS, ChapterService = pcall(function()
		return require(script.Parent:WaitForChild("ChapterService"))
	end)
	local activeChapter = if okCS and ChapterService then ChapterService:GetCurrentChapter(player) else nil
	return activeChapter or 2
end

--[[
	Handles the `/validatemap [n]` command logic.
	Validates the pre-built map for chapter n (or current chapter if omitted) WITHOUT launching,
	and prints PASS or each error/warning.
	If no pre-built map exists, generates the placeholder in memory, validates it,
	prints the result labelled "(placeholder)", and destroys it.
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
		chapterNum = getTargetChapterNumber(player)
	end

	local ChapterRegistry = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ChapterRegistry"))
	local MapManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("MapManager"))

	local chapterConfig = ChapterRegistry.GetConfig(chapterNum)
	local prebuiltMap, mapName = MapManager.GetPrebuiltMap(chapterNum, chapterConfig)

	print(string.format("[MapManager] /validatemap running for Chapter %d ('%s')...", chapterNum, mapName))

	if not prebuiltMap then
		print(string.format("[MapManager] /validatemap: No pre-built map found in ServerStorage.ChapterMaps for Chapter %d ('%s'). Validating generated placeholder map...",
			chapterNum, mapName))
		local placeholder = MapManager.CreatePlaceholderMap(chapterNum)
		local errors, warnings = MapManager.ValidateMap(placeholder, chapterConfig)
		print(string.format("[MapManager] Validation report for '%s' (Chapter %d) (placeholder):", mapName, chapterNum))
		if #errors == 0 then
			print(string.format("  PASS: 0 errors, %d warning(s) (placeholder).", #warnings))
		else
			warn(string.format("  FAIL: %d error(s), %d warning(s) (placeholder):", #errors, #warnings))
			for _, err in ipairs(errors) do
				warn(string.format("    [ERROR] %s", err))
			end
		end
		if #warnings > 0 then
			for _, w in ipairs(warnings) do
				warn(string.format("    [WARNING] %s", w))
			end
		end
		placeholder:Destroy()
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
	Handles the `/buildtestmap [broken]` command.
	Builds a small forest test map in ServerStorage.ChapterMaps containing all required markers,
	a large floor, ~60 simple trees, and ~15 rocks scattered with fixed random seed (all anchored, under 600 parts).
	If "broken" is passed, omits the end-trigger marker.
--]]
local function handleBuildTestMapCommand(player: Player, argStr: string?)
	local chapterNum = getTargetChapterNumber(player)
	local isBroken = if argStr then (string.find(string.lower(argStr), "broken") ~= nil) else false

	local ChapterRegistry = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ChapterRegistry"))
	local MapManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("MapManager"))
	local ServerStorage = game:GetService("ServerStorage")

	local chapterConfig = ChapterRegistry.GetConfig(chapterNum)
	local mapName = MapManager.GetMapName(chapterNum, chapterConfig)

	local chapterMapsFolder = ServerStorage:FindFirstChild("ChapterMaps") :: Folder?
	if not chapterMapsFolder then
		chapterMapsFolder = Instance.new("Folder")
		chapterMapsFolder.Name = "ChapterMaps"
		chapterMapsFolder.Parent = ServerStorage
	end

	-- Remove any existing test map model with this name
	local existing = chapterMapsFolder:FindFirstChild(mapName)
	if existing then
		existing:Destroy()
	end

	local mapModel = Instance.new("Model")
	mapModel.Name = mapName

	-- 1. Large flat floor (anchored, collidable, large surface)
	local floor = Instance.new("Part")
	floor.Name = "ForestFloor"
	floor.Size = Vector3.new(400, 4, 400)
	floor.Position = Vector3.new(0, -2, 80)
	floor.Anchored = true
	floor.CanCollide = true
	floor.Material = Enum.Material.Grass
	floor.Color = Color3.fromRGB(45, 75, 40)
	floor.Parent = mapModel

	-- 2. Markers from chapter data (spread out >= 40 studs apart on the floor)
	-- SpawnLocation
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = chapterConfig.defaultSpawnPartName or "SpawnLocation"
	spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = Vector3.new(0, 0.5, 0)
	spawn.Anchored = true
	spawn.CanCollide = true
	spawn.Duration = 0
	spawn.Color = Color3.fromRGB(35, 70, 45)
	spawn.Material = Enum.Material.DiamondPlate
	spawn.Parent = mapModel

	-- GoTo Objective Target (Z = 50, 50 studs from spawn)
	local gotoPart = Instance.new("Part")
	gotoPart.Name = "Objective_GoTo_Part"
	gotoPart.Size = Vector3.new(16, 8, 16)
	gotoPart.Position = Vector3.new(0, 4, 50)
	gotoPart.Anchored = true
	gotoPart.CanCollide = false
	gotoPart.Transparency = 0.6
	gotoPart.Color = Color3.fromRGB(235, 175, 65)
	gotoPart.Material = Enum.Material.Neon
	gotoPart.Parent = mapModel

	-- Checkpoint near terminal (Z = 95, 45 studs from GoTo)
	local cpTerminal = Instance.new("Part")
	cpTerminal.Name = "Checkpoint_Terminal_Part"
	cpTerminal.Size = Vector3.new(8, 1, 8)
	cpTerminal.Position = Vector3.new(0, 0.5, 95)
	cpTerminal.Anchored = true
	cpTerminal.CanCollide = false
	cpTerminal.Transparency = 1
	cpTerminal.Parent = mapModel

	-- Interact Terminal (Z = 100, 50 studs from GoTo, 5 studs from checkpoint)
	local interactPart = Instance.new("Part")
	interactPart.Name = "Objective_Interact_Part"
	interactPart.Size = Vector3.new(4, 6, 2)
	interactPart.Position = Vector3.new(0, 3, 100)
	interactPart.Anchored = true
	interactPart.CanCollide = true
	interactPart.Color = Color3.fromRGB(130, 135, 140)
	interactPart.Material = Enum.Material.Metal
	interactPart.Parent = mapModel

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ObjectivePrompt"
	prompt.ActionText = "Interact"
	prompt.ObjectText = "Terminal"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false
	prompt.Parent = interactPart

	-- End Trigger Target (Z = 160, 60 studs from terminal)
	-- Omitted when broken
	if not isBroken then
		local endPart = Instance.new("Part")
		endPart.Name = "Objective_End_Part"
		endPart.Size = Vector3.new(20, 8, 20)
		endPart.Position = Vector3.new(0, 4, 160)
		endPart.Anchored = true
		endPart.CanCollide = false
		endPart.Transparency = 0.6
		endPart.Color = Color3.fromRGB(60, 180, 90)
		endPart.Material = Enum.Material.Neon
		endPart.Parent = mapModel
	end

	-- 3. Scatter 60 trees and 15 rocks with fixed random seed
	-- Ensure no overlap with markers or the central path corridor between them
	local rng = Random.new(98765)
	local markerPoints = {
		Vector3.new(0, 0, 0),
		Vector3.new(0, 0, 50),
		Vector3.new(0, 0, 95),
		Vector3.new(0, 0, 100),
		Vector3.new(0, 0, 160),
	}

	local function isPositionBlocked(x: number, z: number): boolean
		if math.abs(x) < 20 and z >= -20 and z <= 180 then
			return true
		end
		for _, mPos in ipairs(markerPoints) do
			local dx = x - mPos.X
			local dz = z - mPos.Z
			if (dx * dx + dz * dz) < (22 * 22) then
				return true
			end
		end
		return false
	end

	local treesCreated = 0
	local attempts = 0
	while treesCreated < 60 and attempts < 1000 do
		attempts += 1
		local x = rng:NextNumber(-160, 160)
		local z = rng:NextNumber(-60, 220)
		if not isPositionBlocked(x, z) then
			treesCreated += 1
			local treeModel = Instance.new("Model")
			treeModel.Name = string.format("Tree_%d", treesCreated)

			local trunkHeight = rng:NextNumber(9, 14)
			local trunkRadius = rng:NextNumber(1.2, 1.8)
			local trunk = Instance.new("Part")
			trunk.Name = "Trunk"
			trunk.Shape = Enum.PartType.Cylinder
			trunk.Size = Vector3.new(trunkHeight, trunkRadius * 2, trunkRadius * 2)
			trunk.CFrame = CFrame.new(x, trunkHeight / 2, z) * CFrame.Angles(0, 0, math.rad(90))
			trunk.Anchored = true
			trunk.CanCollide = true
			trunk.Material = Enum.Material.Wood
			trunk.Color = Color3.fromRGB(90, 60, 35)
			trunk.Parent = treeModel

			local foliage = Instance.new("Part")
			foliage.Name = "Foliage"
			foliage.Shape = Enum.PartType.Ball
			local fRadius = rng:NextNumber(7, 11)
			foliage.Size = Vector3.new(fRadius, fRadius, fRadius)
			foliage.Position = Vector3.new(x, trunkHeight + fRadius * 0.4, z)
			foliage.Anchored = true
			foliage.CanCollide = false
			foliage.Material = Enum.Material.Grass
			local gVal = rng:NextInteger(55, 80)
			foliage.Color = Color3.fromRGB(30, gVal, 35)
			foliage.Parent = treeModel

			treeModel.Parent = mapModel
		end
	end

	local rocksCreated = 0
	attempts = 0
	while rocksCreated < 15 and attempts < 1000 do
		attempts += 1
		local x = rng:NextNumber(-160, 160)
		local z = rng:NextNumber(-60, 220)
		if not isPositionBlocked(x, z) then
			rocksCreated += 1
			local rock = Instance.new("Part")
			rock.Name = string.format("Rock_%d", rocksCreated)
			local rx = rng:NextNumber(3, 6)
			local ry = rng:NextNumber(2, 4)
			local rz = rng:NextNumber(3, 6)
			rock.Size = Vector3.new(rx, ry, rz)
			rock.Position = Vector3.new(x, ry / 2 - 0.5, z)
			rock.Rotation = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(0, 360), rng:NextNumber(-12, 12))
			rock.Anchored = true
			rock.CanCollide = true
			rock.Material = Enum.Material.Slate
			local shade = rng:NextInteger(90, 120)
			rock.Color = Color3.fromRGB(shade, shade, shade)
			rock.Parent = mapModel
		end
	end

	mapModel.Parent = chapterMapsFolder
	print(string.format("[TestMap] Built at %s", mapModel:GetFullName()))
	print("[TestMap] Built")
end

--[[
	Handles the `/cleartestmap` command.
	Removes the test map model from ServerStorage.ChapterMaps.
--]]
local function handleClearTestMapCommand(player: Player)
	local chapterNum = getTargetChapterNumber(player)

	local ChapterRegistry = require(script.Parent:WaitForChild("Chapter"):WaitForChild("ChapterRegistry"))
	local MapManager = require(script.Parent:WaitForChild("Chapter"):WaitForChild("MapManager"))
	local ServerStorage = game:GetService("ServerStorage")

	local chapterConfig = ChapterRegistry.GetConfig(chapterNum)
	local mapName = MapManager.GetMapName(chapterNum, chapterConfig)

	local mapsFolder = ServerStorage:FindFirstChild("ChapterMaps")
	local target = if mapsFolder then mapsFolder:FindFirstChild(mapName) else nil
	if target then
		target:Destroy()
		print(string.format("[TestMap] Cleared '%s' from ServerStorage.ChapterMaps", mapName))
	else
		print(string.format("[TestMap] No test map '%s' found in ServerStorage.ChapterMaps", mapName))
	end
end

--[[
	Pre-defined landmark places for the Studio-only /goto command.
--]]
type GotoPlaceInfo = {
	x: number,
	z: number,
	name: string,
}

local GOTO_PLACES: { [string]: GotoPlaceInfo } = {
	["halt"] = { x = -620, z = -420, name = "Blackpine Halt (-620, -420)" },
	["village"] = { x = 0, z = 60, name = "Village Centre (0, 60)" },
	["station"] = { x = 760, z = 40, name = "Station Plateau (760, 40)" },
	["bridge"] = { x = -250, z = -110, name = "Road Bridge Crossing (-250, -110)" },
	["crossing"] = { x = -520, z = -90, name = "Log Crossing Shallows (-520, -90)" },
	["ridge"] = { x = -1300, z = -900, name = "NW Rail Ridge (-1300, -900)" },
	["hamlet"] = { x = -1100, z = 700, name = "Hamlet Terrace (-1100, 700)" },
}

--[[
	Handles the `/goto <place>` command logic.
	Teleports player's character to 4 studs above the terrain/map surface at the named point.
	If argument is omitted, prints the list of available places.
--]]
local function handleGotoCommand(player: Player, argStr: string?)
	local trimmed = if argStr then string.lower(string.match(argStr, "^%s*(.-)%s*$") or "") else ""
	if trimmed == "" then
		print("[DebugCommands] /goto places: halt (-620,-420), village (0,60), station (760,40), bridge (-250,-110), crossing (-520,-90), ridge (-1300,-900), hamlet (-1100,700). Usage: /goto <place>")
		return
	end

	local place = GOTO_PLACES[trimmed]
	if not place then
		warn(string.format("[DebugCommands] Unknown place '%s'. Valid places: halt, village, station, bridge, crossing, ridge, hamlet. Usage: /goto <place>", trimmed))
		return
	end

	local char = player.Character
	if not char then
		warn(string.format("[DebugCommands] /goto failed for %s: character not found.", player.Name))
		return
	end

	local rootPart = char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		warn(string.format("[DebugCommands] /goto failed for %s: HumanoidRootPart not found.", player.Name))
		return
	end

	-- Raycast down to find ground surface height
	local Workspace = game:GetService("Workspace")
	local rayOrigin = Vector3.new(place.x, 250, place.z)
	local rayDir = Vector3.new(0, -300, 0)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include

	local filterTargets: { Instance } = { Workspace.Terrain }
	local activeMap = Workspace:FindFirstChild("ChapterMap")
	if activeMap then
		table.insert(filterTargets, activeMap)
	end
	rayParams.FilterDescendantsInstances = filterTargets
	rayParams.IgnoreWater = false

	local hit = Workspace:Raycast(rayOrigin, rayDir, rayParams)
	local groundY = if hit then hit.Position.Y else 0

	local targetPosition = Vector3.new(place.x, groundY + 4, place.z)
	rootPart.CFrame = CFrame.new(targetPosition)

	print(string.format("[DebugCommands] Teleported %s to %s -> (%.1f, %.1f, %.1f).",
		player.Name, place.name, place.x, groundY + 4, place.z))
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

	-- 5. Create TextChatCommand for /buildtestmap
	local buildTestMapCommand = commandsFolder:FindFirstChild("BuildTestMapCommand") :: TextChatCommand?
	if not buildTestMapCommand then
		buildTestMapCommand = Instance.new("TextChatCommand")
		buildTestMapCommand.Name = "BuildTestMapCommand"
		buildTestMapCommand.PrimaryAlias = "/buildtestmap"
		buildTestMapCommand.Parent = commandsFolder
	end

	buildTestMapCommand.Triggered:Connect(function(textSource: TextSource, rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "buildtestmap") then return end

		local cleanText = string.gsub(rawText, "%s+", " ")
		local _, argStr = string.match(cleanText, "^(%S+)%s*(.*)$")
		handleBuildTestMapCommand(player, argStr)
	end)

	-- 6. Create TextChatCommand for /cleartestmap
	local clearTestMapCommand = commandsFolder:FindFirstChild("ClearTestMapCommand") :: TextChatCommand?
	if not clearTestMapCommand then
		clearTestMapCommand = Instance.new("TextChatCommand")
		clearTestMapCommand.Name = "ClearTestMapCommand"
		clearTestMapCommand.PrimaryAlias = "/cleartestmap"
		clearTestMapCommand.Parent = commandsFolder
	end

	clearTestMapCommand.Triggered:Connect(function(textSource: TextSource, _rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "cleartestmap") then return end

		handleClearTestMapCommand(player)
	end)

	-- 7. Create TextChatCommand for /goto
	local gotoCommand = commandsFolder:FindFirstChild("GotoCommand") :: TextChatCommand?
	if not gotoCommand then
		gotoCommand = Instance.new("TextChatCommand")
		gotoCommand.Name = "GotoCommand"
		gotoCommand.PrimaryAlias = "/goto"
		gotoCommand.Parent = commandsFolder
	end

	gotoCommand.Triggered:Connect(function(textSource: TextSource, rawText: string)
		if not textSource then return end
		local player = Players:GetPlayerByUserId(textSource.UserId)
		if not player then return end
		if not debounceCommand(player.UserId, "goto") then return end

		local cleanText = string.gsub(rawText, "%s+", " ")
		local _, argStr = string.match(cleanText, "^(%S+)%s*(.*)$")
		handleGotoCommand(player, argStr)
	end)


	-- 7. Fallback listener via player.Chatted (ensures commands work in Studio even if LegacyChat is active)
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
			elseif string.sub(lowerClean, 1, 14) == "/buildtestmap " or lowerClean == "/buildtestmap" then
				if not debounceCommand(player.UserId, "buildtestmap") then return end
				local argStr = string.sub(clean, 15)
				handleBuildTestMapCommand(player, argStr)
			elseif lowerClean == "/cleartestmap" then
				if not debounceCommand(player.UserId, "cleartestmap") then return end
				handleClearTestMapCommand(player)
			elseif string.sub(lowerClean, 1, 6) == "/goto " or lowerClean == "/goto" then
				if not debounceCommand(player.UserId, "goto") then return end
				local argStr = string.sub(clean, 7)
				handleGotoCommand(player, argStr)
			end
		end)
	end

	for _, player in ipairs(Players:GetPlayers()) do
		hookPlayerChatted(player)
	end
	Players.PlayerAdded:Connect(hookPlayerChatted)

	print("[DebugCommands] Studio debug commands registered successfully (/unlock, /resetsave, /finishchapter, /validatemap, /buildtestmap, /cleartestmap, /goto).")
end

return DebugCommands
