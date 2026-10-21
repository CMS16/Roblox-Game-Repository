--!strict
--[[
	MapManager.luau
	Server-side manager for loading, validating, and unloading chapter map environments.

	=============================================================================
	PLAIN-ENGLISH EXPLANATION OF MAP LOADING & CONTENT PIPELINE:
	=============================================================================
	1. Where maps come from:
	   Pre-built maps hand-crafted in Studio live in `ServerStorage.ChapterMaps.<mapName>`
	   (synced from `src/server/ChapterMaps/*.rbxm` via Rojo).
	   `<mapName>` defaults to "Chapter_" .. chapterId, or is specified by `mapName` in
	   ChapterData / ChapterConfig.

	2. Model or Folder representation:
	   MapManager accepts either a `Model` named `<mapName>`, or a `Folder` containing
	   exactly one `Model`.

	3. Validation & Content Safety (ValidateMap):
	   Before launching a pre-built map, MapManager derives all required markers from
	   the chapter's data-driven configuration (spawn, checkpoints, GoTo zones, interact
	   targets, end trigger) and checks:
	   - Errors: missing markers, duplicate marker names, non-part/non-model markers,
	     GoTo/end zones with any size axis below 1 stud.
	   - Warnings: unanchored BaseParts outside markers, absence of a collidable floor,
	     or part counts exceeding 5,000 for mobile memory risk.
	   If validation fails, the launch is cleanly rejected: all errors are printed with
	   warn(), the client resets PLAY, and the game stays on the menu without crashing.

	4. Studio vs Live Server Fallback:
	   If NO pre-built map exists in ServerStorage:
	   - In Studio (`RunService:IsStudio()`): Generates a placeholder map with a warn().
	   - In Live Servers: Rejects the launch cleanly with a fatal warn().

	5. Marker Normalization:
	   At load time, code automatically hides GoTo regions and end triggers
	   (Anchored=true, CanCollide=false, CanTouch=true, Transparency=1, hides BillboardGuis),
	   anchors checkpoints, and ensures the ProximityPrompt exists on interact targets.
	   World builders can leave zones visible in edit mode; the engine normalizes them.

	6. Clean Unloading:
	   When a chapter ends or is aborted, MapManager destroys the cloned `Workspace.ChapterMap`
	   and restores the default workspace `Baseplate` if hidden.
	=============================================================================
--]]

local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Types"))
local ChapterData = require(Shared:WaitForChild("ChapterData"))
local LightingProfiles = require(Shared:WaitForChild("LightingProfiles"))
local ChapterRegistry = require(script.Parent:WaitForChild("ChapterRegistry"))

type ChapterConfig = Types.ChapterConfig

local MapManager = {}
local currentMapModel: Model? = nil
local hiddenBaseplate: Part? = nil

-- Marker requirements metadata
type MarkerInfo = {
	name: string,
	isGoToOrEndZone: boolean,
	isInteract: boolean,
	isStartCheckpoint: boolean,
	isCheckpoint: boolean,
	sources: { string },
}

--[[
	Derives the map name string for a given chapter ID.
	Defaults to "Chapter_" .. chapterId.
--]]
local function getMapName(chapterId: number, config: ChapterConfig?): string
	if config and config.mapName and #config.mapName > 0 then
		return config.mapName
	end
	local chapterMeta = ChapterData.GetChapterById(chapterId)
	if chapterMeta and chapterMeta.mapName and #chapterMeta.mapName > 0 then
		return chapterMeta.mapName
	end
	return "Chapter_" .. tostring(chapterId)
end

--[[
	Searches ServerStorage.ChapterMaps (and ServerStorage root as fallback)
	for a pre-built map. Accepts either a Model or a Folder containing exactly one Model.
--]]
local function findPrebuiltMap(mapName: string): (Model?, string?)
	local mapsFolder = ServerStorage:FindFirstChild("ChapterMaps")
	local candidate: Instance? = nil
	if mapsFolder then
		candidate = mapsFolder:FindFirstChild(mapName)
	end

	if not candidate then
		candidate = ServerStorage:FindFirstChild(mapName)
	end

	if not candidate then
		return nil, nil
	end

	if candidate:IsA("Model") then
		return candidate, mapName
	elseif candidate:IsA("Folder") then
		local models: { Model } = {}
		for _, child in ipairs(candidate:GetChildren()) do
			if child:IsA("Model") then
				table.insert(models, child)
			end
		end
		if #models == 1 then
			return models[1], mapName
		else
			warn(string.format("[MapManager] Folder '%s' in ChapterMaps contains %d models (expected exactly 1).", mapName, #models))
			return nil, mapName
		end
	else
		warn(string.format("[MapManager] Found '%s' in ServerStorage, but it is a %s (expected Model or one-Model Folder).", mapName, candidate.ClassName))
		return nil, mapName
	end
end

--[[
	Extracts required marker names dynamically from the chapter configuration.
--]]
local function getRequiredMarkers(config: ChapterConfig): { [string]: MarkerInfo }
	local markers: { [string]: MarkerInfo } = {}

	local function registerMarker(name: string, source: string, isGoToOrEnd: boolean, isInteract: boolean, isStart: boolean, isCheckpoint: boolean)
		if not markers[name] then
			markers[name] = {
				name = name,
				isGoToOrEndZone = isGoToOrEnd,
				isInteract = isInteract,
				isStartCheckpoint = isStart,
				isCheckpoint = isCheckpoint,
				sources = { source },
			}
		else
			local m = markers[name]
			table.insert(m.sources, source)
			if isGoToOrEnd then m.isGoToOrEndZone = true end
			if isInteract then m.isInteract = true end
			if isStart then m.isStartCheckpoint = true end
			if isCheckpoint then m.isCheckpoint = true end
		end
	end

	-- 1. Start spawn checkpoint
	if config.defaultSpawnPartName and #config.defaultSpawnPartName > 0 then
		registerMarker(config.defaultSpawnPartName, "defaultSpawnPartName", false, false, true, true)
	end

	-- 2. Checkpoints
	if config.checkpoints then
		for cpId, cpDef in pairs(config.checkpoints) do
			if cpDef.partName and #cpDef.partName > 0 then
				registerMarker(cpDef.partName, "checkpoint " .. cpId, false, false, false, true)
			end
		end
	end

	-- 3. Objectives
	if config.objectives then
		for _, obj in ipairs(config.objectives) do
			if obj.objectiveType == "GoTo" and obj.targetPartName and #obj.targetPartName > 0 then
				registerMarker(obj.targetPartName, "objective " .. obj.id .. " (GoTo)", true, false, false, false)
			elseif obj.objectiveType == "Interact" and obj.promptPartName and #obj.promptPartName > 0 then
				registerMarker(obj.promptPartName, "objective " .. obj.id .. " (Interact)", false, true, false, false)
			end

			if obj.isEndTrigger and obj.targetPartName and #obj.targetPartName > 0 then
				registerMarker(obj.targetPartName, "objective " .. obj.id .. " (EndTrigger)", true, false, false, false)
			end
		end
	end

	return markers
end

--[[
	Validates a map model against a chapter's required data-driven markers.
	Returns:
	  errors: list of blocking problems that prevent chapter launch
	  warnings: list of non-blocking advice for world builders
--]]
local function validateMap(model: Instance, config: ChapterConfig): ({ string }, { string })
	local errors: { string } = {}
	local warnings: { string } = {}

	local requiredMarkers = getRequiredMarkers(config)

	-- 1. Index all descendants by name to check presence and duplicates
	local descendantsByName: { [string]: { Instance } } = {}
	local totalBaseParts = 0
	local floorPartFound = false
	local unanchoredPartsOutsideMarkers: { BasePart } = {}

	for _, descendant in ipairs(model:GetDescendants()) do
		local name = descendant.Name
		if not descendantsByName[name] then
			descendantsByName[name] = {}
		end
		table.insert(descendantsByName[name], descendant)

		if descendant:IsA("BasePart") then
			totalBaseParts += 1

			-- Floor check: collidable and named floor-like or large horizontal surface
			if descendant.CanCollide then
				local lowerName = string.lower(name)
				if string.find(lowerName, "floor")
					or string.find(lowerName, "ground")
					or string.find(lowerName, "base")
					or string.find(lowerName, "road")
					or string.find(lowerName, "walkway")
					or string.find(lowerName, "platform")
					or (descendant.Size.X >= 20 and descendant.Size.Z >= 20 and descendant.Size.Y <= 10)
				then
					floorPartFound = true
				end
			end
		end
	end

	-- 2. Validate each required marker
	for markerName, info in pairs(requiredMarkers) do
		local matches = descendantsByName[markerName]
		if not matches or #matches == 0 then
			table.insert(errors, string.format("Required marker '%s' is missing from map '%s' (required by: %s).",
				markerName, model.Name, table.concat(info.sources, ", ")))
			continue
		end

		if #matches > 1 then
			table.insert(errors, string.format("Marker name '%s' appears %d times in map '%s' (marker names must be unique).",
				markerName, #matches, model.Name))
		end

		local markerInst = matches[1]
		local primaryBasePart: BasePart? = nil

		if markerInst:IsA("BasePart") then
			primaryBasePart = markerInst
		elseif markerInst:IsA("Model") then
			primaryBasePart = markerInst.PrimaryPart or markerInst:FindFirstChildWhichIsA("BasePart", true)
			if not primaryBasePart then
				table.insert(errors, string.format("Marker '%s' is a Model but contains no BasePart descendants.", markerName))
			end
		else
			table.insert(errors, string.format("Marker '%s' is of class '%s' (must be a BasePart or a Model containing at least one BasePart).",
				markerName, markerInst.ClassName))
		end

		-- Check zone dimensions for GoTo and End triggers: any size axis below 1 stud is an error
		if info.isGoToOrEndZone and primaryBasePart then
			local sz = primaryBasePart.Size
			if sz.X < 1 or sz.Y < 1 or sz.Z < 1 then
				table.insert(errors, string.format("GoTo/End trigger '%s' has size (%.2f, %.2f, %.2f) with an axis below 1 stud (must be >= 1 stud on all axes).",
					markerName, sz.X, sz.Y, sz.Z))
			end
		end
	end

	-- 3. Check for unanchored BaseParts outside markers
	local function isPartInsideMarker(part: BasePart): boolean
		if requiredMarkers[part.Name] then
			return true
		end
		local parent = part.Parent
		while parent and parent ~= model do
			if requiredMarkers[parent.Name] then
				return true
			end
			parent = parent.Parent
		end
		return false
	end

	for _, descendant in ipairs(model:GetDescendants()) do
		if descendant:IsA("BasePart") and not descendant.Anchored then
			if not isPartInsideMarker(descendant) then
				table.insert(unanchoredPartsOutsideMarkers, descendant)
			end
		end
	end

	if #unanchoredPartsOutsideMarkers > 0 then
		local samplePaths: { string } = {}
		for i = 1, math.min(#unanchoredPartsOutsideMarkers, 5) do
			table.insert(samplePaths, unanchoredPartsOutsideMarkers[i]:GetFullName())
		end
		table.insert(warnings, string.format("%d unanchored BasePart(s) found outside markers (they will fall or drift under physics). First %d: %s",
			#unanchoredPartsOutsideMarkers, #samplePaths, table.concat(samplePaths, "; ")))
	end

	-- 4. Floor warning (check model parts or Workspace.Terrain)
	if not floorPartFound then
		local terrainParams = RaycastParams.new()
		terrainParams.FilterType = Enum.RaycastFilterType.Include
		terrainParams.FilterDescendantsInstances = { Workspace.Terrain }
		terrainParams.IgnoreWater = true
		local terrainHit = Workspace:Raycast(Vector3.new(0, 250, 0), Vector3.new(0, -300, 0), terrainParams)

		if not terrainHit then
			table.insert(warnings, "The map has no BasePart floor-like part at all (expected a collidable BasePart named *Floor*, a large horizontal platform, or Workspace.Terrain).")
		end
	end

	-- 5. Part count warning (mobile performance risk)
	if totalBaseParts > 5000 then
		table.insert(warnings, string.format("Very high part count: %d BaseParts (exceeds recommended 5000 limit for mobile device memory and performance).", totalBaseParts))
	end

	return errors, warnings
end

--[[
	Normalizes markers at runtime:
	- Hides GoTo and End trigger zones (Anchored=true, CanCollide=false, CanTouch=true, Transparency=1, hides BillboardGuis)
	- Anchors start spawn and checkpoints
	- Ensures ProximityPrompt exists on Interact targets
--]]
local function normalizeMarkers(model: Model, config: ChapterConfig)
	local markers = getRequiredMarkers(config)

	for markerName, info in pairs(markers) do
		local found = model:FindFirstChild(markerName, true)
		if not found then continue end

		-- 1. GoTo regions and End triggers: hide and set physics flags
		if info.isGoToOrEndZone then
			if found:IsA("BasePart") then
				found.Anchored = true
				found.CanCollide = false
				found.CanTouch = true
				found.Transparency = 1
				for _, child in ipairs(found:GetChildren()) do
					if child:IsA("BillboardGui") then
						child.Enabled = false
					end
				end
			elseif found:IsA("Model") then
				for _, part in ipairs(found:GetDescendants()) do
					if part:IsA("BasePart") then
						part.Anchored = true
						part.CanCollide = false
						part.CanTouch = true
						part.Transparency = 1
					elseif part:IsA("BillboardGui") then
						part.Enabled = false
					end
				end
			end
		end

		-- 2. Spawn and checkpoints: anchor
		if info.isStartCheckpoint then
			if found:IsA("BasePart") then
				found.Anchored = true
			elseif found:IsA("Model") and found.PrimaryPart then
				found.PrimaryPart.Anchored = true
			end
		end

		if info.isCheckpoint and not info.isStartCheckpoint then
			if found:IsA("BasePart") then
				found.Anchored = true
				-- Hide invisible checkpoint boundary parts
				if string.find(string.lower(found.Name), "checkpoint") then
					found.CanCollide = false
					found.Transparency = 1
				end
			end
		end

		-- 3. Interact target: ensure ProximityPrompt exists on PrimaryPart (or first BasePart)
		if info.isInteract then
			local primaryPart: BasePart? = nil
			if found:IsA("BasePart") then
				primaryPart = found
			elseif found:IsA("Model") then
				primaryPart = found.PrimaryPart or found:FindFirstChildWhichIsA("BasePart", true)
			end

			if primaryPart then
				local prompt = found:FindFirstChildWhichIsA("ProximityPrompt", true)
				if not prompt then
					prompt = Instance.new("ProximityPrompt")
					prompt.Name = "ObjectivePrompt"
					prompt.ActionText = "Interact"
					prompt.ObjectText = "Terminal"
					prompt.HoldDuration = 0.6
					prompt.MaxActivationDistance = 10
					prompt.RequiresLineOfSight = false
					prompt.Enabled = false
					prompt.Parent = primaryPart
				else
					prompt.Enabled = false
				end
			end
		end
	end
end

--[[
	Synthesizes a clean placeholder baseplate map model containing the necessary
	objective targets and spawn parts for test chapters.
	Named "ChapterMap" so it functions directly as a template when copied from Workspace.
--]]
local function createPlaceholderMap(chapterId: number): Model
	local mapModel = Instance.new("Model")
	mapModel.Name = "ChapterMap"

	-- Raycast down at spawn location (0, 0) to detect whether Workspace.Terrain is present
	local terrainRayParams = RaycastParams.new()
	terrainRayParams.FilterType = Enum.RaycastFilterType.Include
	terrainRayParams.FilterDescendantsInstances = { Workspace.Terrain }
	terrainRayParams.IgnoreWater = true

	local spawnTerrainHit = Workspace:Raycast(Vector3.new(0, 250, 0), Vector3.new(0, -300, 0), terrainRayParams)
	local useTerrain = (spawnTerrainHit ~= nil)

	local function getGroundY(x: number, z: number, fallbackY: number): number
		if not useTerrain then
			return fallbackY
		end
		local hit = Workspace:Raycast(Vector3.new(x, 250, z), Vector3.new(0, -300, 0), terrainRayParams)
		if hit then
			return hit.Position.Y
		end
		return fallbackY
	end

	-- 1. Baseplate platform (built ONLY if no terrain exists at spawn)
	if not useTerrain then
		local floor = Instance.new("Part")
		floor.Name = "ChapterFloor"
		floor.Size = Vector3.new(300, 4, 300)
		floor.Position = Vector3.new(0, -2, 70)
		floor.Anchored = true
		floor.CanCollide = true
		floor.Material = Enum.Material.Concrete
		floor.Color = Color3.fromRGB(42, 45, 44)
		floor.Parent = mapModel
	else
		print("[MapManager] Terrain detected at spawn: placing placeholder markers directly on terrain surface (omitting ChapterFloor).")
	end

	-- 2. Initial Player Spawn Location (positioned cleanly on ground surface)
	local spawnY = getGroundY(0, 0, 0)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "SpawnLocation"
	spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = Vector3.new(0, spawnY + 0.5, 0)
	spawn.Anchored = true
	spawn.CanCollide = true
	spawn.Duration = 0
	spawn.Color = Color3.fromRGB(30, 80, 50)
	spawn.Material = Enum.Material.DiamondPlate
	spawn.Parent = mapModel

	local spawnDecal = Instance.new("Decal")
	spawnDecal.Face = Enum.NormalId.Top
	spawnDecal.Texture = "rbxasset://textures/SpawnLocation.png"
	spawnDecal.Parent = spawn

	-- 3. GoTo Objective Target (Region Part)
	local gotoY = getGroundY(0, 45, 0)
	local gotoPart = Instance.new("Part")
	gotoPart.Name = "Objective_GoTo_Part"
	gotoPart.Size = Vector3.new(16, 8, 16)
	gotoPart.Position = Vector3.new(0, gotoY + 4, 45)
	gotoPart.Anchored = true
	gotoPart.CanCollide = false
	gotoPart.Transparency = 0.65
	gotoPart.Color = Color3.fromRGB(229, 168, 59) -- Theme Accent
	gotoPart.Material = Enum.Material.Neon
	gotoPart.Parent = mapModel

	local gotoLabel = Instance.new("BillboardGui")
	gotoLabel.Size = UDim2.new(0, 200, 0, 50)
	gotoLabel.StudsOffset = Vector3.new(0, 6, 0)
	gotoLabel.AlwaysOnTop = true
	gotoLabel.Parent = gotoPart

	local gotoText = Instance.new("TextLabel")
	gotoText.Size = UDim2.fromScale(1, 1)
	gotoText.BackgroundTransparency = 1
	gotoText.Font = Enum.Font.Oswald
	gotoText.TextSize = 20
	gotoText.TextColor3 = Color3.fromRGB(229, 168, 59)
	gotoText.Text = "[OBJECTIVE 1: REACH AREA]"
	gotoText.Parent = gotoLabel

	-- 4. Checkpoint Part (near terminal)
	local cpY = getGroundY(0, 80, 0)
	local checkpointTerminal = Instance.new("Part")
	checkpointTerminal.Name = "Checkpoint_Terminal_Part"
	checkpointTerminal.Size = Vector3.new(8, 1, 8)
	checkpointTerminal.Position = Vector3.new(0, cpY + 0.5, 80)
	checkpointTerminal.Anchored = true
	checkpointTerminal.CanCollide = false
	checkpointTerminal.Transparency = 1
	checkpointTerminal.Parent = mapModel

	-- 5. Interact Objective Target (Terminal with ProximityPrompt)
	local interactY = getGroundY(0, 90, 0)
	local interactPart = Instance.new("Part")
	interactPart.Name = "Objective_Interact_Part"
	interactPart.Size = Vector3.new(4, 6, 2)
	interactPart.Position = Vector3.new(0, interactY + 3, 90)
	interactPart.Anchored = true
	interactPart.CanCollide = true
	interactPart.Color = Color3.fromRGB(130, 135, 140) -- Lighter grey for visibility
	interactPart.Material = Enum.Material.Metal
	interactPart.Parent = mapModel

	-- Emissive neon accent strip across the terminal
	local accentStrip = Instance.new("Part")
	accentStrip.Name = "TerminalAccent"
	accentStrip.Size = Vector3.new(3.8, 0.4, 0.2)
	accentStrip.Position = Vector3.new(0, interactY + 5.5, 89.05)
	accentStrip.Anchored = true
	accentStrip.CanCollide = false
	accentStrip.Material = Enum.Material.Neon
	accentStrip.Color = Color3.fromRGB(229, 168, 59) -- Theme accent
	accentStrip.Parent = mapModel

	local light = Instance.new("PointLight")
	light.Name = "TerminalLight"
	light.Color = Color3.fromRGB(229, 168, 59)
	light.Brightness = 1.5
	light.Range = 12
	light.Parent = accentStrip

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ObjectivePrompt"
	prompt.ActionText = "Interact"
	prompt.ObjectText = "Terminal"
	prompt.HoldDuration = 0.6
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt.Enabled = false -- Start disabled; enabled only when Interact objective becomes active
	prompt.Parent = interactPart

	-- 6. End Trigger Target (Extraction Region Part)
	local endY = getGroundY(0, 140, 0)
	local endPart = Instance.new("Part")
	endPart.Name = "Objective_End_Part"
	endPart.Size = Vector3.new(20, 8, 20)
	endPart.Position = Vector3.new(0, endY + 4, 140)
	endPart.Anchored = true
	endPart.CanCollide = false
	endPart.Transparency = 0.65
	endPart.Color = Color3.fromRGB(60, 180, 90)
	endPart.Material = Enum.Material.Neon
	endPart.Parent = mapModel

	local endLabel = Instance.new("BillboardGui")
	endLabel.Size = UDim2.new(0, 200, 0, 50)
	endLabel.StudsOffset = Vector3.new(0, 6, 0)
	endLabel.AlwaysOnTop = true
	endLabel.Parent = endPart

	local endText = Instance.new("TextLabel")
	endText.Size = UDim2.fromScale(1, 1)
	endText.BackgroundTransparency = 1
	endText.Font = Enum.Font.Oswald
	endText.TextSize = 20
	endText.TextColor3 = Color3.fromRGB(60, 180, 90)
	endText.Text = "[EXTRACTION POINT]"
	endText.Parent = endLabel

	return mapModel
end

--[[
	Unloads the active map model from Workspace and restores workspace Baseplate.
--]]
local function unloadMap()
	if currentMapModel then
		currentMapModel:Destroy()
		currentMapModel = nil
		print("[MapManager] Active chapter map unloaded from Workspace.")
	end

	-- Restore default workspace Baseplate if it was hidden
	if hiddenBaseplate and hiddenBaseplate.Parent then
		hiddenBaseplate.Transparency = 0
		hiddenBaseplate.CanCollide = true
		hiddenBaseplate = nil
		print("[MapManager] Default Workspace.Baseplate restored (Transparency=0, CanCollide=true).")
	else
		hiddenBaseplate = nil
	end

	-- Restore default menu lighting profile and cleanup chapter lighting effects
	pcall(LightingProfiles.RestoreMenuProfile)
end

MapManager.UnloadMap = unloadMap

-- Expose public validation, placeholder generation, and naming methods
MapManager.ValidateMap = validateMap
MapManager.CreatePlaceholderMap = createPlaceholderMap
MapManager.GetMapName = getMapName

--[[
	Returns a pre-built map instance (if available) and the derived map name.
--]]
function MapManager.GetPrebuiltMap(chapterId: number, config: ChapterConfig?): (Model?, string)
	local mapName = getMapName(chapterId, config)
	local storedMap = findPrebuiltMap(mapName)
	return storedMap, mapName
end

--[[
	Loads a chapter map into Workspace.
	Checks ServerStorage.ChapterMaps.<mapName> first.
	Validates pre-built maps with MapManager.ValidateMap:
	- If pre-built map exists and is valid: clones into Workspace as "ChapterMap"
	- If pre-built map exists but fails validation: warns every error and aborts launch cleanly
	- If NO pre-built map exists:
	  - In Studio: warns and generates placeholder template
	  - In Live Server: warns and aborts launch cleanly
--]]
function MapManager.LoadMap(chapterId: number, optionalConfig: ChapterConfig?): Model
	unloadMap()

	local chapterConfig = optionalConfig or ChapterRegistry.GetConfig(chapterId)
	local mapName = getMapName(chapterId, chapterConfig)
	local storedMap, _foundName = findPrebuiltMap(mapName)

	local loadedModel: Model
	if storedMap then
		print(string.format("[MapManager] Using pre-built map '%s'", mapName))

		-- Validate pre-built map
		local errors, warnings = validateMap(storedMap, chapterConfig)
		print(string.format("[MapManager] Validation: %d errors, %d warnings", #errors, #warnings))

		if #warnings > 0 then
			for _, w in ipairs(warnings) do
				warn(string.format("[MapManager] [WARNING] %s", w))
			end
		end

		if #errors > 0 then
			for _, err in ipairs(errors) do
				warn(string.format("[MapManager] [ERROR] %s", err))
			end
			error(string.format("Map validation failed for '%s' with %d error(s). Aborting chapter launch.", mapName, #errors))
		end

		loadedModel = storedMap:Clone()
	else
		if RunService:IsStudio() then
			warn(string.format("[MapManager] No pre-built map in ServerStorage for Chapter %d ('%s'). Generating placeholder map (Studio fallback).", chapterId, mapName))
			loadedModel = createPlaceholderMap(chapterId)

			local errors, warnings = validateMap(loadedModel, chapterConfig)
			print(string.format("[MapManager] Validation: %d errors, %d warnings", #errors, #warnings))
			if #errors > 0 then
				for _, err in ipairs(errors) do
					warn(string.format("[MapManager] [ERROR in placeholder] %s", err))
				end
			end
		else
			warn(string.format("[MapManager] FATAL: No pre-built map found in ServerStorage for Chapter %d ('%s') on live server! Aborting launch.", chapterId, mapName))
			error(string.format("No pre-built map in ServerStorage for Chapter %d ('%s')", chapterId, mapName))
		end
	end

	loadedModel.Name = "ChapterMap"
	normalizeMarkers(loadedModel, chapterConfig)
	loadedModel.Parent = Workspace
	currentMapModel = loadedModel

	-- Prevent z-fighting: If default workspace Baseplate is present, hide it while chapter map is loaded
	local defaultBaseplate = Workspace:FindFirstChild("Baseplate") :: Part?
	if defaultBaseplate and defaultBaseplate:IsA("Part") then
		hiddenBaseplate = defaultBaseplate
		defaultBaseplate.Transparency = 1
		defaultBaseplate.CanCollide = false
		print("[MapManager] Default Workspace.Baseplate hidden (Transparency=1, CanCollide=false) to prevent coplanar z-fighting with ChapterFloor.")
	end

	-- Apply chapter lighting profile if configured
	local lightingProfileName = chapterConfig and chapterConfig.lightingProfile
	if not lightingProfileName then
		local chapterMeta = ChapterData.GetChapterById(chapterId)
		if chapterMeta then
			lightingProfileName = chapterMeta.lightingProfile
		end
	end

	if lightingProfileName then
		pcall(LightingProfiles.ApplyProfile, lightingProfileName)
	end

	return loadedModel
end

--[[
	Finds a target part in the currently active map by name.
	Supports both BaseParts and Models (returning the Model's PrimaryPart or first BasePart).
--]]
function MapManager.GetPart(partName: string): BasePart?
	if not currentMapModel then return nil end
	local found = currentMapModel:FindFirstChild(partName, true)
	if not found then return nil end
	if found:IsA("BasePart") then
		return found
	elseif found:IsA("Model") then
		return found.PrimaryPart or found:FindFirstChildWhichIsA("BasePart", true)
	end
	return nil
end

--[[
	Returns the raw marker Instance in the active map by name (BasePart or Model).
--]]
function MapManager.GetMarker(markerName: string): Instance?
	if not currentMapModel then return nil end
	return currentMapModel:FindFirstChild(markerName, true)
end

--[[
	Returns the currently active map model, if any.
--]]
function MapManager.GetActiveMap(): Model?
	return currentMapModel
end

return MapManager
