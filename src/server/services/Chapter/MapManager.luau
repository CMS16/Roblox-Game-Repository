--!strict
--[[
	MapManager.luau
	Server-side manager for loading and unloading chapter map environments.

	=============================================================================
	PLAIN-ENGLISH EXPLANATION OF MAP LOADING:
	=============================================================================
	1. Where maps come from:
	   In production, built chapter maps (models containing terrain, rooms, doors,
	   and prop models) are stored in `ServerStorage` to keep them unloaded until
	   specifically needed.
	2. How maps are loaded:
	   When a player begins a chapter, `MapManager:LoadMap(chapterId)` looks inside
	   `ServerStorage` for `Chapter<id>_Map`.
	   If found, it clones the map into `workspace`.
	   If testing in an environment where no pre-built model exists in ServerStorage yet
	   (such as our Chapter 2 test run), it automatically synthesizes a placeholder
	   baseplate map containing the designated objective parts so testing works out of the box!
	3. Clean unloading:
	   When a chapter completes or is aborted, `MapManager:UnloadMap()` destroys the cloned
	   map model, freeing memory and returning the workspace to its clean menu state.
	=============================================================================
--]]

local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local MapManager = {}
local currentMapModel: Model? = nil

--[[
	Synthesizes a clean placeholder baseplate map model containing the necessary
	objective targets and spawn parts for test chapters.
--]]
local function createPlaceholderMap(chapterId: number): Model
	local mapModel = Instance.new("Model")
	mapModel.Name = string.format("Chapter%d_PlaceholderMap", chapterId)

	-- 1. Baseplate platform
	local floor = Instance.new("Part")
	floor.Name = "ChapterFloor"
	floor.Size = Vector3.new(250, 4, 250)
	floor.Position = Vector3.new(0, -2, 70)
	floor.Anchored = true
	floor.Material = Enum.Material.Concrete
	floor.Color = Color3.fromRGB(45, 48, 47)
	floor.Parent = mapModel

	-- 2. Initial Player Spawn Location
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "SpawnLocation"
	spawn.Size = Vector3.new(12, 1, 12)
	spawn.Position = Vector3.new(0, 0.5, 0)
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
	local gotoPart = Instance.new("Part")
	gotoPart.Name = "Objective_GoTo_Part"
	gotoPart.Size = Vector3.new(16, 8, 16)
	gotoPart.Position = Vector3.new(0, 4, 45)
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
	local checkpointTerminal = Instance.new("Part")
	checkpointTerminal.Name = "Checkpoint_Terminal_Part"
	checkpointTerminal.Size = Vector3.new(8, 1, 8)
	checkpointTerminal.Position = Vector3.new(0, 0.5, 80)
	checkpointTerminal.Anchored = true
	checkpointTerminal.CanCollide = false
	checkpointTerminal.Transparency = 1
	checkpointTerminal.Parent = mapModel

	-- 5. Interact Objective Target (Terminal with ProximityPrompt)
	local interactPart = Instance.new("Part")
	interactPart.Name = "Objective_Interact_Part"
	interactPart.Size = Vector3.new(4, 6, 2)
	interactPart.Position = Vector3.new(0, 3, 90)
	interactPart.Anchored = true
	interactPart.CanCollide = true
	interactPart.Color = Color3.fromRGB(35, 42, 40)
	interactPart.Material = Enum.Material.Metal
	interactPart.Parent = mapModel

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ObjectivePrompt"
	prompt.ActionText = "Access"
	prompt.ObjectText = "[PLACEHOLDER: TERMINAL]"
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = interactPart

	-- 6. End Trigger Target (Extraction Region Part)
	local endPart = Instance.new("Part")
	endPart.Name = "Objective_End_Part"
	endPart.Size = Vector3.new(20, 8, 20)
	endPart.Position = Vector3.new(0, 4, 140)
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
	Loads a chapter map into Workspace.
	Checks ServerStorage first, falling back to procedural placeholder geometry.
--]]
function MapManager.LoadMap(chapterId: number): Model
	MapManager.UnloadMap()

	-- Look for pre-built map in ServerStorage
	local mapName = string.format("Chapter%d_Map", chapterId)
	local storedMap = ServerStorage:FindFirstChild(mapName)
	if not storedMap then
		local mapsFolder = ServerStorage:FindFirstChild("ChapterMaps")
		if mapsFolder then
			storedMap = mapsFolder:FindFirstChild(mapName)
		end
	end

	local loadedModel: Model
	if storedMap and storedMap:IsA("Model") then
		loadedModel = storedMap:Clone()
		print(string.format("[MapManager] Loaded pre-built map model '%s' from ServerStorage.", mapName))
	else
		print(string.format("[MapManager] No pre-built map in ServerStorage for Chapter %d. Generating placeholder map.", chapterId))
		loadedModel = createPlaceholderMap(chapterId)
	end

	loadedModel.Name = "ActiveChapterMap"
	loadedModel.Parent = Workspace
	currentMapModel = loadedModel

	return loadedModel
end

--[[
	Finds a target part in the currently active map by name.
--]]
function MapManager.GetPart(partName: string): BasePart?
	if not currentMapModel then return nil end
	local found = currentMapModel:FindFirstChild(partName, true)
	if found and found:IsA("BasePart") then
		return found
	end
	return nil
end

--[[
	Unloads the active map model from Workspace.
--]]
function MapManager.UnloadMap()
	if currentMapModel then
		currentMapModel:Destroy()
		currentMapModel = nil
		print("[MapManager] Active chapter map unloaded from Workspace.")
	end
end

--[[
	Returns the currently active map model, if any.
--]]
function MapManager.GetActiveMap(): Model?
	return currentMapModel
end

return MapManager
