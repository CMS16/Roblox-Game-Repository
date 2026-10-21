--!strict
--[[
	AssetLibrary.luau
	Procedural primitive-part template library for Chapter 2 vegetation.
	Built strictly from built-in Roblox primitive Parts (SpecialMesh Pyramid/Sphere/Cylinder)
	with ZERO external assets, meshes, or Toolbox dependencies.

	CONTRACT:
		AssetLibrary.Get(name: string): Model?
		Returns a cloned Model instance with its PrimaryPart positioned such that
		model:GetPivot() / model:PivotTo(cf) places the trunk base centre directly at cf.
		This guarantees that hand-crafted Toolbox or MeshPart models with identical
		names and base-centered PrimaryParts can be swapped in later without modifying
		placement algorithms.

	BUDGETS & TIERS:
		- Tier A (within 180 studs of playable lines): at most 8 parts per model.
		- Tier B (FarSpruce, 180 to 520 studs and ridge tree lines): at most 2 parts per model.
--]]

local AssetLibrary = {}

-- Palette constants from docs/CHAPTER2_ART_DIRECTION.md
local PALETTE = {
	-- Foliage (dark, desaturated, cold tones)
	SpruceDark = Color3.fromRGB(31, 42, 34),    -- #1F2A22 deep shadow conifer needle
	SpruceMid = Color3.fromRGB(47, 64, 48),     -- #2F4030 mid-tone wet spruce
	SpruceLit = Color3.fromRGB(92, 112, 64),    -- #5C7040 subtle dusk sky reflection
	PineFoliage = Color3.fromRGB(37, 53, 40),   -- #253528 muted scots pine
	BirchFoliage = Color3.fromRGB(74, 90, 56),  -- #4A5A38 damp deciduous olive
	
	-- Trunks & Barks
	TrunkDark = Color3.fromRGB(59, 46, 36),     -- #3B2E24 wet conifer bark
	BirchBark = Color3.fromRGB(213, 211, 202),  -- #D5D3CA pale paper birch
	DeadWood = Color3.fromRGB(92, 88, 82),      -- #5C5852 weathered grey snag
}

--[[
	Helper to construct an anchored trunk cylinder / block.
	Sets PivotOffset so that the part's pivot sits at the base centre (0, -h/2, 0).
--]]
local function createTrunk(name: string, size: Vector3, color: Color3, material: Enum.Material): Part
	local trunk = Instance.new("Part")
	trunk.Name = name
	trunk.Size = size
	trunk.Color = color
	trunk.Material = material
	trunk.Anchored = true
	trunk.CanCollide = true
	trunk.CanQuery = true
	trunk.CanTouch = true
	trunk.CastShadow = true
	-- Center trunk at (0, h/2, 0) and offset its pivot to base (0, -h/2, 0)
	trunk.CFrame = CFrame.new(0, size.Y * 0.5, 0)
	trunk.PivotOffset = CFrame.new(0, -size.Y * 0.5, 0)
	return trunk
end

--[[
	Helper to construct a non-colliding foliage tier using SpecialMesh (Pyramid or Sphere).
	Pyramids provide lightweight upward-tapering cone canopies with 0 HTTP asset dependencies.
--]]
local function createFoliageTier(
	name: string,
	size: Vector3,
	posY: number,
	rotDegY: number,
	color: Color3,
	meshType: Enum.MeshType?
): Part
	local tier = Instance.new("Part")
	tier.Name = name
	tier.Size = size
	tier.Color = color
	tier.Material = Enum.Material.LeafyGrass
	tier.Anchored = true
	tier.CanCollide = false
	tier.CanQuery = false
	tier.CanTouch = false
	tier.CastShadow = true
	tier.CFrame = CFrame.new(0, posY, 0) * CFrame.Angles(0, math.rad(rotDegY), 0)

	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = meshType or Enum.MeshType.Pyramid
	mesh.Parent = tier

	return tier
end

-- =========================================================================
-- BUILDERS FOR THE 7 SPECIFIED TEMPLATES
-- =========================================================================

-- 1. SpruceTall (Tier A, 5 parts <= 8)
local function buildSpruceTall(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceTall"

	local trunkHeight = 42
	local trunk = createTrunk("Trunk", Vector3.new(2.0, trunkHeight, 2.0), PALETTE.TrunkDark, Enum.Material.WoodPlanks)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- 4 stacked tapering conifer tiers alternating yaw by 45 degrees
	local t1 = createFoliageTier("Foliage_Tier1", Vector3.new(18, 14, 18), 16, 0, PALETTE.SpruceDark)
	local t2 = createFoliageTier("Foliage_Tier2", Vector3.new(15, 13, 15), 24, 45, PALETTE.SpruceMid)
	local t3 = createFoliageTier("Foliage_Tier3", Vector3.new(12, 12, 12), 32, 0, PALETTE.SpruceMid)
	local t4 = createFoliageTier("Foliage_Tier4", Vector3.new(8, 11, 8), 38, 45, PALETTE.SpruceLit)

	t1.Parent = model
	t2.Parent = model
	t3.Parent = model
	t4.Parent = model

	return model
end

-- 2. SpruceMid (Tier A, 4 parts <= 8)
local function buildSpruceMid(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceMid"

	local trunkHeight = 30
	local trunk = createTrunk("Trunk", Vector3.new(1.6, trunkHeight, 1.6), PALETTE.TrunkDark, Enum.Material.WoodPlanks)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- 3 stacked conifer tiers
	local t1 = createFoliageTier("Foliage_Tier1", Vector3.new(14, 12, 14), 12, 0, PALETTE.SpruceDark)
	local t2 = createFoliageTier("Foliage_Tier2", Vector3.new(11, 11, 11), 19, 45, PALETTE.SpruceMid)
	local t3 = createFoliageTier("Foliage_Tier3", Vector3.new(7, 10, 7), 26, 0, PALETTE.SpruceLit)

	t1.Parent = model
	t2.Parent = model
	t3.Parent = model

	return model
end

-- 3. SpruceSmall (Tier A, 3 parts <= 8)
local function buildSpruceSmall(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceSmall"

	local trunkHeight = 18
	local trunk = createTrunk("Trunk", Vector3.new(1.2, trunkHeight, 1.2), PALETTE.TrunkDark, Enum.Material.WoodPlanks)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- 2 conifer tiers
	local t1 = createFoliageTier("Foliage_Tier1", Vector3.new(10, 10, 10), 8, 0, PALETTE.SpruceDark)
	local t2 = createFoliageTier("Foliage_Tier2", Vector3.new(6, 9, 6), 14, 45, PALETTE.SpruceMid)

	t1.Parent = model
	t2.Parent = model

	return model
end

-- 4. Pine (Tier A, 4 parts <= 8)
local function buildPine(): Model
	local model = Instance.new("Model")
	model.Name = "Pine"

	-- Scots Pine: tall bare trunk with high, compact crown
	local trunkHeight = 38
	local trunk = createTrunk("Trunk", Vector3.new(1.8, trunkHeight, 1.8), PALETTE.TrunkDark, Enum.Material.WoodPlanks)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- High crown clustered above Y = 22
	local t1 = createFoliageTier("Foliage_Crown1", Vector3.new(14, 8, 14), 25, 0, PALETTE.PineFoliage)
	local t2 = createFoliageTier("Foliage_Crown2", Vector3.new(12, 8, 12), 30, 30, PALETTE.PineFoliage)
	local t3 = createFoliageTier("Foliage_Crown3", Vector3.new(9, 7, 9), 35, 60, PALETTE.PineFoliage)

	t1.Parent = model
	t2.Parent = model
	t3.Parent = model

	return model
end

-- 5. Birch (Tier A, 4 parts <= 8)
local function buildBirch(): Model
	local model = Instance.new("Model")
	model.Name = "Birch"

	-- Pale white/grey paper birch trunk
	local trunkHeight = 26
	local trunk = createTrunk("Trunk", Vector3.new(1.4, trunkHeight, 1.4), PALETTE.BirchBark, Enum.Material.Wood)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- Rounded leafy foliage tiers
	local t1 = createFoliageTier("Foliage_Tier1", Vector3.new(9, 8, 9), 14, 0, PALETTE.BirchFoliage, Enum.MeshType.Sphere)
	local t2 = createFoliageTier("Foliage_Tier2", Vector3.new(8, 7, 8), 19, 45, PALETTE.BirchFoliage, Enum.MeshType.Sphere)
	local t3 = createFoliageTier("Foliage_Tier3", Vector3.new(6, 6, 6), 23, 15, PALETTE.BirchFoliage, Enum.MeshType.Sphere)

	t1.Parent = model
	t2.Parent = model
	t3.Parent = model

	return model
end

-- 6. DeadSnag (Tier A, 3 parts <= 8)
local function buildDeadSnag(): Model
	local model = Instance.new("Model")
	model.Name = "DeadSnag"

	-- Weathered, broken dead conifer trunk with jagged broken limb stubs
	local trunkHeight = 24
	local trunk = createTrunk("Trunk", Vector3.new(2.2, trunkHeight, 2.2), PALETTE.DeadWood, Enum.Material.Wood)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- Broken limb stubs
	local b1 = Instance.new("Part")
	b1.Name = "Branch1"
	b1.Size = Vector3.new(0.8, 6.0, 0.8)
	b1.Color = PALETTE.DeadWood
	b1.Material = Enum.Material.Wood
	b1.Anchored = true
	b1.CanCollide = false
	b1.CanQuery = false
	b1.CanTouch = false
	b1.CastShadow = true
	b1.CFrame = CFrame.new(1.8, 14, 0) * CFrame.Angles(0, 0, math.rad(-40))
	b1.Parent = model

	local b2 = Instance.new("Part")
	b2.Name = "Branch2"
	b2.Size = Vector3.new(0.8, 5.0, 0.8)
	b2.Color = PALETTE.DeadWood
	b2.Material = Enum.Material.Wood
	b2.Anchored = true
	b2.CanCollide = false
	b2.CanQuery = false
	b2.CanTouch = false
	b2.CastShadow = true
	b2.CFrame = CFrame.new(-1.6, 18, 0.5) * CFrame.Angles(math.rad(25), 0, math.rad(45))
	b2.Parent = model

	return model
end

-- 7. FarSpruce (Tier B, strictly 2 parts <= 2)
local function buildFarSpruce(): Model
	local model = Instance.new("Model")
	model.Name = "FarSpruce"

	local trunkHeight = 32
	local trunk = createTrunk("Trunk", Vector3.new(1.4, trunkHeight, 1.4), PALETTE.TrunkDark, Enum.Material.WoodPlanks)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- Single tall tapering pyramid canopy encompassing the upper 26 studs
	local foliage = createFoliageTier("Foliage", Vector3.new(12, 26, 12), 19, 0, PALETTE.SpruceDark)
	foliage.Parent = model

	return model
end

-- Registry of builders
local BUILDERS: { [string]: () -> Model } = {
	SpruceTall = buildSpruceTall,
	SpruceMid = buildSpruceMid,
	SpruceSmall = buildSpruceSmall,
	Pine = buildPine,
	Birch = buildBirch,
	DeadSnag = buildDeadSnag,
	FarSpruce = buildFarSpruce,
}

-- Cached template instances (lazily populated and cloned on Get)
local cachedTemplates: { [string]: Model } = {}

--[[
	Returns a fresh Model instance for the named asset.
	Conforms to contract: PrimaryPart is base-centered.
--]]
function AssetLibrary.Get(name: string): Model?
	local template = cachedTemplates[name]
	if not template then
		local builder = BUILDERS[name]
		if not builder then
			warn(string.format("[AssetLibrary] Template '%s' not found. Available: SpruceTall, SpruceMid, SpruceSmall, Pine, Birch, DeadSnag, FarSpruce", name))
			return nil
		end
		template = builder()
		cachedTemplates[name] = template
	end
	return template:Clone()
end

--[[
	Returns the list of all supported template names.
--]]
function AssetLibrary.GetNames(): { string }
	return { "SpruceTall", "SpruceMid", "SpruceSmall", "Pine", "Birch", "DeadSnag", "FarSpruce" }
end

--[[
	Returns the part count of a specific template model.
--]]
function AssetLibrary.GetPartCount(name: string): number
	local builder = BUILDERS[name]
	if not builder then
		return 0
	end
	local m = AssetLibrary.Get(name)
	if not m then
		return 0
	end
	local count = 0
	for _, child in ipairs(m:GetDescendants()) do
		if child:IsA("BasePart") then
			count += 1
		end
	end
	return count
end

--[[
	Validates all templates against budget constraints and contracts:
	- All 7 templates exist
	- PrimaryPart is set on every template
	- Tier A <= 8 parts
	- Tier B (FarSpruce) <= 2 parts
--]]
function AssetLibrary.SelfTest(): boolean
	print("[AssetLibrary] Running SelfTest...")
	local passed = true
	for _, name in ipairs(AssetLibrary.GetNames()) do
		local m = AssetLibrary.Get(name)
		if not m then
			warn(string.format("[AssetLibrary] SelfTest FAIL: could not build '%s'", name))
			passed = false
			continue
		end

		if not m.PrimaryPart then
			warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' has no PrimaryPart", name))
			passed = false
		end

		local parts = 0
		for _, child in ipairs(m:GetDescendants()) do
			if child:IsA("BasePart") then
				parts += 1
			end
		end

		local maxAllowed = if name == "FarSpruce" then 2 else 8
		if parts > maxAllowed then
			warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' has %d parts (max %d allowed)", name, parts, maxAllowed))
			passed = false
		else
			print(string.format("[AssetLibrary] [PASS] '%s': %d parts (limit <= %d)", name, parts, maxAllowed))
		end
	end

	return passed
end

return AssetLibrary
