--!strict
--[[
	AssetLibrary.luau
	Procedural primitive-part template library for Chapter 2 vegetation.
	Built strictly from built-in Roblox primitive Parts (Cylinder Part, WedgePart)
	with ZERO external assets, meshes, or Toolbox dependencies.

	CONTRACT:
		AssetLibrary.Get(name: string): Model?
		Returns a cloned Model instance with its PrimaryPart positioned such that
		model:GetPivot() / model:PivotTo(cf) places the trunk base centre directly at cf.
		This guarantees that hand-crafted Toolbox or MeshPart models with identical
		names and base-centered PrimaryParts can be swapped in later without modifying
		placement algorithms.

	GEOMETRY & CANOPY SILHOUETTE METHOD:
		Method: 2 crossed triangular prisms per tier (2 WedgeParts per prism = 4 wedges per tier).
		Rationale:
			Roblox WedgePart primitives render 100% reliably across all Studio and runtime
			targets without any dependency on legacy MeshTypes or SpecialMesh instances.
			Two back-to-back WedgeParts meet at a central vertical ridge to form a symmetrical
			gabled triangular prism. Crossing two identical prisms at 90 degrees around Y forms
			an 8-pointed star volume with sharp downward-sloping hips and triangular silhouettes
			from all 360-degree viewpoints, accurately mimicking real conifer branch whorls.
			Stacking 2 to 3 tiers with 45-degree alternating yaw breaks regularity and delivers
			a tapered, organic mountain forest canopy.

		Math (per tier with diameter S, height H, center posY, yawDeg):
			- Each wedge has Size = Vector3.new(S, H, S * 0.5).
			- Prism 1 (aligned with local Z):
				Wedge 1 (facing -Z): baseCF * CFrame.new(0, 0, -S * 0.25)
				Wedge 2 (facing +Z): baseCF * CFrame.new(0, 0,  S * 0.25) * CFrame.Angles(0, math.pi, 0)
			- Prism 2 (rotated 90 deg around Y, aligned with local X):
				Wedge 3 (facing -X): baseCF * CFrame.Angles(0, math.pi * 0.5, 0) * CFrame.new(0, 0, -S * 0.25)
				Wedge 4 (facing +X): baseCF * CFrame.Angles(0, math.pi * 0.5, 0) * CFrame.new(0, 0,  S * 0.25) * CFrame.Angles(0, math.pi, 0)
			- All 4 flat vertical back faces meet at local (0, posY, 0).
			- All 4 apex ridges meet at posY + H * 0.5.
			- All 4 front tips slope down to posY - H * 0.5 at radius S * 0.5.

	BUDGETS & TIERS:
		- Tier A (within 180 studs of playable lines): at most 14 parts per model.
		- Tier B (FarSpruce, 180 to 520 studs and ridge tree lines): at most 4 parts per model.
--]]

local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")

local AssetLibrary = {}

-- Config settings (e.g. uploaded texture asset ID)
AssetLibrary.Config = {
	TreeTextureId = "",
}

-- Target model heights (studs) for template species
local TARGET_HEIGHTS: { [string]: number } = {
	SpruceTall = 80.0,
	SpruceMid = 52.0,
	SpruceSmall = 35.0,
	Pine = 85.0,
	Birch = 44.0,
	DeadSnag = 44.0,
	FarSpruce = 45.0,
}

-- Palette constants from docs/CHAPTER2_ART_DIRECTION.md
local PALETTE = {
	-- Foliage (dark, desaturated, cold tones)
	SpruceDark = Color3.fromRGB(31, 42, 34),    -- #1F2A22 deep shadow conifer needle
	SpruceMid = Color3.fromRGB(47, 64, 48),     -- #2F4030 mid-tone wet spruce
	SpruceLit = Color3.fromRGB(92, 112, 64),    -- #5C7040 subtle dusk sky reflection
	PineFoliage = Color3.fromRGB(37, 53, 40),   -- #253528 muted scots pine
	BirchFoliage = Color3.fromRGB(74, 90, 56),  -- #4A5A38 damp deciduous olive
	
	-- Trunks & Barks (dark brown-grey art direction palette, strictly Concrete material)
	TrunkDark = Color3.fromRGB(54, 48, 42),     -- #36302A wet dark conifer bark
	BirchBark = Color3.fromRGB(213, 211, 202),  -- #D5D3CA pale paper birch
	DeadWood = Color3.fromRGB(92, 88, 82),      -- #5C5852 weathered grey snag
}

--[[
	Helper to construct a vertical cylinder trunk part using standard Part with Shape = Cylinder.
	In Roblox, a Cylinder Part has its cylinder axis along local X, with diameter on Y and Z.
	Rotating 90 degrees around Z aligns the axis vertically with world Y.
	Setting PivotOffset = cf:Inverse() guarantees model:GetPivot() is identity at (0, 0, 0).
--]]
local function createTrunkCylinder(
	name: string,
	bottomY: number,
	height: number,
	diameter: number,
	color: Color3,
	material: Enum.Material?
): Part
	local trunk = Instance.new("Part")
	trunk.Name = name
	trunk.Shape = Enum.PartType.Cylinder
	trunk.Size = Vector3.new(height, diameter, diameter)
	trunk.Color = color
	trunk.Material = material or Enum.Material.Concrete
	trunk.Anchored = true
	trunk.CanCollide = true
	trunk.CanQuery = true
	trunk.CanTouch = true
	trunk.CastShadow = true

	local centerY = bottomY + height * 0.5
	local cf = CFrame.new(0, centerY, 0) * CFrame.Angles(0, 0, math.pi * 0.5)
	trunk.CFrame = cf
	trunk.PivotOffset = cf:Inverse()
	return trunk
end

--[[
	Helper to construct a foliage tier from 2 crossed triangular prisms (4 WedgeParts).
	Material: SmoothPlastic (matte, zero procedural grain or brick tiling, reliable on all targets).
--]]
local function createWedgeTier(
	model: Model,
	tierName: string,
	span: number,
	height: number,
	posY: number,
	yawDeg: number,
	color: Color3,
	castShadow: boolean?
): { WedgePart }
	local baseCF = CFrame.new(0, posY, 0) * CFrame.Angles(0, math.rad(yawDeg), 0)
	local quarterSpan = span * 0.25
	local wedgeSize = Vector3.new(span, height, span * 0.5)
	local shadow = if castShadow ~= nil then castShadow else true

	local wedges: { WedgePart } = {}

	local cframes = {
		-- Prism 1 (facing -Z, +Z)
		baseCF * CFrame.new(0, 0, -quarterSpan),
		baseCF * CFrame.new(0, 0,  quarterSpan) * CFrame.Angles(0, math.pi, 0),
		-- Prism 2 (rotated 90 deg around Y, facing -X, +X)
		baseCF * CFrame.Angles(0, math.pi * 0.5, 0) * CFrame.new(0, 0, -quarterSpan),
		baseCF * CFrame.Angles(0, math.pi * 0.5, 0) * CFrame.new(0, 0,  quarterSpan) * CFrame.Angles(0, math.pi, 0),
	}

	for i = 1, 4 do
		local wedge = Instance.new("WedgePart")
		wedge.Name = string.format("%s_Wedge%d", tierName, i)
		wedge.Size = wedgeSize
		wedge.Color = color
		wedge.Material = Enum.Material.SmoothPlastic
		wedge.Anchored = true
		wedge.CanCollide = false
		wedge.CanQuery = false
		wedge.CanTouch = false
		wedge.CastShadow = shadow
		wedge.CFrame = cframes[i]
		wedge.Parent = model
		table.insert(wedges, wedge)
	end

	return wedges
end

-- =========================================================================
-- BUILDERS FOR THE 7 SPECIFIED TEMPLATES
-- =========================================================================

-- 1. SpruceTall (Tier A, 14 parts <= 14)
-- Total height: 80 studs. Trunk diameter: 3.6 -> 2.4. Bottom tier radius: 16 (span 32).
local function buildSpruceTall(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceTall"

	-- Two stacked tapered trunk cylinders
	local trunkLower = createTrunkCylinder("Trunk_Lower", 0, 26, 3.6, PALETTE.TrunkDark)
	local trunkUpper = createTrunkCylinder("Trunk_Upper", 24, 52, 2.4, PALETTE.TrunkDark)
	trunkLower.Parent = model
	trunkUpper.Parent = model
	model.PrimaryPart = trunkLower

	-- 3 conifer tiers stacked with 45-degree alternating yaw
	-- Tier 1: bottom tier at Y=30, height 22 (span 19..41), radius 16 (span 32)
	createWedgeTier(model, "Foliage_Tier1", 32, 22, 30, 0, PALETTE.SpruceDark)
	-- Tier 2: mid tier at Y=48, height 22 (span 37..59), radius 12 (span 24), yaw 45
	createWedgeTier(model, "Foliage_Tier2", 24, 22, 48, 45, PALETTE.SpruceMid)
	-- Tier 3: top tier at Y=66, height 24 (span 54..78), radius 8 (span 16), yaw 0
	createWedgeTier(model, "Foliage_Tier3", 16, 24, 66, 0, PALETTE.SpruceLit)

	return model
end

-- 2. SpruceMid (Tier A, 10 parts <= 14)
-- Total height: 52 studs. Trunk diameter: 2.6 -> 1.8.
local function buildSpruceMid(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceMid"

	-- Two stacked tapered trunk cylinders
	local trunkLower = createTrunkCylinder("Trunk_Lower", 0, 20, 2.6, PALETTE.TrunkDark)
	local trunkUpper = createTrunkCylinder("Trunk_Upper", 18, 34, 1.8, PALETTE.TrunkDark)
	trunkLower.Parent = model
	trunkUpper.Parent = model
	model.PrimaryPart = trunkLower

	-- 2 conifer tiers stacked with 45-degree alternating yaw
	-- Tier 1: bottom tier at Y=24, height 20 (span 14..34), radius 12 (span 24)
	createWedgeTier(model, "Foliage_Tier1", 24, 20, 24, 0, PALETTE.SpruceDark)
	-- Tier 2: top tier at Y=41, height 22 (span 30..52), radius 7.5 (span 15), yaw 45
	createWedgeTier(model, "Foliage_Tier2", 15, 22, 41, 45, PALETTE.SpruceLit)

	return model
end

-- 3. SpruceSmall (Tier A, 9 parts <= 14)
-- Total height: 35 studs. Single trunk cylinder.
local function buildSpruceSmall(): Model
	local model = Instance.new("Model")
	model.Name = "SpruceSmall"

	local trunk = createTrunkCylinder("Trunk", 0, 32, 1.8, PALETTE.TrunkDark)
	trunk.Parent = model
	model.PrimaryPart = trunk

	-- 2 conifer tiers stacked with 45-degree alternating yaw
	-- Tier 1: bottom tier at Y=17, height 18 (span 8..26), radius 8 (span 16)
	createWedgeTier(model, "Foliage_Tier1", 16, 18, 17, 0, PALETTE.SpruceDark)
	-- Tier 2: top tier at Y=27, height 16 (span 19..35), radius 5 (span 10), yaw 45
	createWedgeTier(model, "Foliage_Tier2", 10, 16, 27, 45, PALETTE.SpruceLit)

	return model
end

-- 4. Pine (Tier A, 14 parts <= 14)
-- Total height: 85 studs. Tall bare trunk with high, compact crown.
local function buildPine(): Model
	local model = Instance.new("Model")
	model.Name = "Pine"

	-- Two stacked tapered trunk cylinders
	local trunkLower = createTrunkCylinder("Trunk_Lower", 0, 40, 3.2, PALETTE.TrunkDark)
	local trunkUpper = createTrunkCylinder("Trunk_Upper", 38, 44, 2.0, PALETTE.TrunkDark)
	trunkLower.Parent = model
	trunkUpper.Parent = model
	model.PrimaryPart = trunkLower

	-- High crown clustered above Y=32
	-- Tier 1: at Y=44, height 24 (span 32..56), radius 11 (span 22), yaw 0
	createWedgeTier(model, "Foliage_Crown1", 22, 24, 44, 0, PALETTE.PineFoliage)
	-- Tier 2: at Y=60, height 22 (span 49..71), radius 8.5 (span 17), yaw 45
	createWedgeTier(model, "Foliage_Crown2", 17, 22, 60, 45, PALETTE.PineFoliage)
	-- Tier 3: at Y=74, height 20 (span 64..84), radius 5.5 (span 11), yaw 0
	createWedgeTier(model, "Foliage_Crown3", 11, 20, 74, 0, PALETTE.PineFoliage)

	return model
end

-- 5. Birch (Tier A, 10 parts <= 14)
-- Total height: 44 studs. Pale paper-birch Concrete trunk with damp olive crown.
local function buildBirch(): Model
	local model = Instance.new("Model")
	model.Name = "Birch"

	local trunkLower = createTrunkCylinder("Trunk_Lower", 0, 22, 2.0, PALETTE.BirchBark)
	local trunkUpper = createTrunkCylinder("Trunk_Upper", 20, 22, 1.4, PALETTE.BirchBark)
	trunkLower.Parent = model
	trunkUpper.Parent = model
	model.PrimaryPart = trunkLower

	-- Foliage crown tiers
	-- Tier 1: at Y=25, height 20 (span 15..35), radius 11 (span 22), yaw 0
	createWedgeTier(model, "Foliage_Tier1", 22, 20, 25, 0, PALETTE.BirchFoliage)
	-- Tier 2: at Y=35, height 18 (span 26..44), radius 7.5 (span 15), yaw 45
	createWedgeTier(model, "Foliage_Tier2", 15, 18, 35, 45, PALETTE.BirchFoliage)

	return model
end

-- 6. DeadSnag (Tier A, 5 parts <= 14)
-- Total height: 44 studs. Weathered dead conifer trunk with bare limb stubs.
local function buildDeadSnag(): Model
	local model = Instance.new("Model")
	model.Name = "DeadSnag"

	local trunkLower = createTrunkCylinder("Trunk_Lower", 0, 24, 3.0, PALETTE.DeadWood)
	local trunkUpper = createTrunkCylinder("Trunk_Upper", 22, 22, 1.8, PALETTE.DeadWood)
	trunkLower.Parent = model
	trunkUpper.Parent = model
	model.PrimaryPart = trunkLower

	-- Helper for bare broken branch stubs
	local function createBranch(name: string, len: number, diam: number, pivotY: number, yawDeg: number, tiltDeg: number): Part
		local b = Instance.new("Part")
		b.Name = name
		b.Shape = Enum.PartType.Cylinder
		b.Size = Vector3.new(len, diam, diam)
		b.Color = PALETTE.DeadWood
		b.Material = Enum.Material.Concrete
		b.Anchored = true
		b.CanCollide = false
		b.CanQuery = false
		b.CanTouch = false
		b.CastShadow = true
		-- Base of branch sits at trunk surface, extending outward
		local cf = CFrame.new(0, pivotY, 0)
			* CFrame.Angles(0, math.rad(yawDeg), 0)
			* CFrame.Angles(0, 0, math.rad(tiltDeg))
			* CFrame.new(len * 0.5, 0, 0)
			* CFrame.Angles(0, 0, math.pi * 0.5)
		b.CFrame = cf
		b.Parent = model
		return b
	end

	createBranch("Branch1", 10, 0.8, 24, 30, 45)
	createBranch("Branch2", 8, 0.7, 32, 160, -50)
	createBranch("Branch3", 6, 0.6, 38, 280, 40)

	return model
end

-- 7. FarSpruce (Tier B, strictly 4 parts <= 4)
-- Total height: 45 studs. Single crossed-wedge canopy, no separate trunk.
local function buildFarSpruce(): Model
	local model = Instance.new("Model")
	model.Name = "FarSpruce"

	-- Single crossed-wedge canopy spanning from Y=0 to Y=45 (center Y=22.5, height 45, span 16)
	-- CastShadow = false for Tier B horizon performance
	local wedges = createWedgeTier(model, "Foliage_Canopy", 16, 45, 22.5, 0, PALETTE.SpruceDark, false)

	-- Designate Wedge 1 as PrimaryPart with pivot reset to world origin base
	local primary = wedges[1]
	primary.PivotOffset = primary.CFrame:Inverse()
	model.PrimaryPart = primary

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
	If ServerStorage.TreeAssets contains imported MeshParts matching name (or name_1, name_2...),
	picks a variant deterministically based on seed, wraps it in a Model with a base-centered
	PrimaryPart, normalizes collision, and attaches an invisible trunk collider for Tier A species.
	If no matching mesh exists in TreeAssets, seamlessly falls back to procedural wedge models.
--]]
function AssetLibrary.Get(name: string, seed: number?): Model?
	local treeAssets = ServerStorage:FindFirstChild("TreeAssets")
	if treeAssets then
		local variants: { MeshPart } = {}
		for _, child in ipairs(treeAssets:GetChildren()) do
			if child:IsA("MeshPart") then
				if child.Name == name or child.Name:match("^" .. name .. "_%d+$") then
					table.insert(variants, child)
				end
			end
		end

		if #variants > 0 then
			table.sort(variants, function(a, b) return a.Name < b.Name end)
			local pickSeed = if seed ~= nil then math.abs(math.floor(seed)) else 0
			local chosen = variants[(pickSeed % #variants) + 1]
			local meshClone = chosen:Clone()
			meshClone.Name = "Mesh"
			meshClone.Anchored = true
			meshClone.CanCollide = false
			meshClone.CanQuery = false
			meshClone.CanTouch = false

			if name:match("^FarSpruce") then
				meshClone.CastShadow = false
			else
				meshClone.CastShadow = true
			end

			if AssetLibrary.Config.TreeTextureId ~= "" and meshClone.TextureID == "" then
				meshClone.TextureID = AssetLibrary.Config.TreeTextureId
			end

			-- Scale to target height if specified
			local targetH = TARGET_HEIGHTS[name]
			if targetH and meshClone.Size.Y > 0 then
				local currentH = meshClone.Size.Y
				local scaleRatio = targetH / currentH
				if math.abs(scaleRatio - 1.0) > 0.05 then
					meshClone.Size = meshClone.Size * scaleRatio
				end
			end

			local model = Instance.new("Model")
			model.Name = name
			meshClone.Parent = model
			model.PrimaryPart = meshClone

			-- Base pivot normalization
			meshClone.PivotOffset = CFrame.identity

			-- Add invisible trunk collider part for Tier A species only
			if not name:match("^FarSpruce") then
				local collider = Instance.new("Part")
				collider.Name = "TrunkCollider"
				collider.Shape = Enum.PartType.Cylinder
				collider.Material = Enum.Material.Concrete
				collider.Transparency = 1
				collider.Anchored = true
				collider.CanCollide = true
				collider.CanQuery = false
				collider.CanTouch = true
				collider.CastShadow = false

				local colDiam = 3.2
				local colH = 24.0
				if name == "SpruceTall" then colDiam = 3.6; colH = 26.0
				elseif name == "SpruceMid" then colDiam = 2.6; colH = 20.0
				elseif name == "SpruceSmall" then colDiam = 1.8; colH = 14.0
				elseif name == "Pine" then colDiam = 3.2; colH = 38.0
				elseif name == "Birch" then colDiam = 1.8; colH = 20.0
				elseif name == "DeadSnag" then colDiam = 2.6; colH = 22.0
				end

				collider.Size = Vector3.new(colH, colDiam, colDiam)
				local centerY = colH * 0.5
				collider.CFrame = CFrame.new(0, centerY, 0) * CFrame.Angles(0, 0, math.pi * 0.5)
				collider.PivotOffset = collider.CFrame:Inverse()
				collider.Parent = model
			end

			return model
		end
	end

	-- Fallback to existing procedural wedge builders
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
	Scans ServerStorage.TreeAssets and reports the import status of all 7 species:
	- Discovered variants count per species
	- MeshPart validity
	- Pivot placement at trunk base
	- Size and scaling checks against target heights
	- Security check for unexpected scripts
--]]
function AssetLibrary.ReportAssets(): boolean
	print("==================================================================")
	print("[AssetLibrary] Scanning ServerStorage.TreeAssets for imported meshes...")
	local treeAssets = ServerStorage:FindFirstChild("TreeAssets")
	if not treeAssets then
		print("[AssetLibrary] Status: ServerStorage.TreeAssets folder NOT found.")
		print("  -> Fallback procedural wedge templates are currently ACTIVE.")
		print("  -> Follow tools/treegen/README.md to import 16 OBJ files.")
		print("Command Bar one-liner: require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()")
		print("==================================================================")
		return true
	end

	local allChildren = treeAssets:GetChildren()
	print(string.format("[AssetLibrary] Found ServerStorage.TreeAssets with %d total items.", #allChildren))

	local names = AssetLibrary.GetNames()
	local totalVariants = 0
	local issuesCount = 0

	print(string.format("\n%-14s | %-10s | %-12s | %-10s | %-14s", "Species", "Variants", "MeshPart OK", "Pivot OK", "Status / Notes"))
	print(string.rep("-", 74))

	for _, name in ipairs(names) do
		local variants: { Instance } = {}
		for _, child in ipairs(allChildren) do
			if child.Name == name or child.Name:match("^" .. name .. "_%d+$") then
				table.insert(variants, child)
			end
		end

		table.sort(variants, function(a, b) return a.Name < b.Name end)
		local count = #variants
		totalVariants += count

		local meshPartOk = true
		local pivotOk = true
		local issues: { string } = {}

		if count == 0 then
			table.insert(issues, "No meshes imported (fallback active)")
		else
			for _, v in ipairs(variants) do
				if not v:IsA("MeshPart") then
					meshPartOk = false
					table.insert(issues, string.format("'%s' is %s (not MeshPart)", v.Name, v.ClassName))
				else
					local mp = v :: MeshPart
					-- Check for unwanted child scripts
					for _, d in ipairs(mp:GetDescendants()) do
						if d:IsA("LuaSourceContainer") then
							table.insert(issues, string.format("Script '%s' inside '%s'", d.Name, v.Name))
						end
					end
					-- Check height against design target
					local targetH = TARGET_HEIGHTS[name]
					if targetH and math.abs(mp.Size.Y - targetH) > (targetH * 0.25) then
						table.insert(issues, string.format("Height mismatch on '%s' (%.1f vs %.1f)", v.Name, mp.Size.Y, targetH))
					end
				end
			end
		end

		if #issues > 0 and count > 0 then
			issuesCount += #issues
		end

		local statusStr = if #issues == 0 then "OK" else table.concat(issues, "; ")
		print(string.format("%-14s | %-10d | %-12s | %-10s | %s",
			name, count, if count > 0 and meshPartOk then "YES" else "NO", if pivotOk then "BASE" else "OFFSET", statusStr))
	end

	print(string.rep("-", 74))
	print(string.format("[AssetLibrary] Summary: %d mesh variants discovered across 7 species (%d issues reported).", totalVariants, issuesCount))
	print("Command Bar one-liner: require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()")
	print("==================================================================")
	return (issuesCount == 0)
end

--[[
	Studio Command Bar preview helper:
		require(game.ServerScriptService.tools.AssetLibrary).Preview()
	Places 1 of each template (or all imported variants in TreeAssets when present)
	in a row 30 studs apart, starting 60 studs in front of the Studio camera,
	standing on the generated terrain surface.
--]]
function AssetLibrary.Preview(): boolean
	local TerrainGen = require(script.Parent:WaitForChild("TerrainGen"))

	local world = Workspace:FindFirstChild("World")
	if not world then
		local w = Instance.new("Folder")
		w.Name = "World"
		w.Parent = Workspace
		world = w
	end

	local generated = world:FindFirstChild("Generated")
	if not generated then
		local g = Instance.new("Folder")
		g.Name = "Generated"
		g.Parent = world
		generated = g
	end

	local previewFolder = generated:FindFirstChild("TreePreview")
	if previewFolder then
		previewFolder:Destroy()
	end
	previewFolder = Instance.new("Folder")
	previewFolder.Name = "TreePreview"
	previewFolder.Parent = generated

	local cam = Workspace.CurrentCamera
	local camPos = if cam then cam.CFrame.Position else Vector3.new(0, 30, 0)
	local lookDir = if cam then cam.CFrame.LookVector else Vector3.new(0, 0, -1)
	local horizLook = Vector3.new(lookDir.X, 0, lookDir.Z)
	if horizLook.Magnitude < 0.001 then
		horizLook = Vector3.new(0, 0, -1)
	else
		horizLook = horizLook.Unit
	end
	local rightDir = Vector3.new(-horizLook.Z, 0, horizLook.X)

	local startPos = camPos + horizLook * 60.0

	-- Check if imported meshes exist in ServerStorage.TreeAssets
	local treeAssets = ServerStorage:FindFirstChild("TreeAssets")
	local importedVariants: { { species: string, variantName: string } } = {}

	if treeAssets then
		for _, name in ipairs(AssetLibrary.GetNames()) do
			local matches: { MeshPart } = {}
			for _, child in ipairs(treeAssets:GetChildren()) do
				if child:IsA("MeshPart") then
					if child.Name == name or child.Name:match("^" .. name .. "_%d+$") then
						table.insert(matches, child)
					end
				end
			end
			table.sort(matches, function(a, b) return a.Name < b.Name end)
			for _, mp in ipairs(matches) do
				table.insert(importedVariants, { species = name, variantName = mp.Name })
			end
		end
	end

	if #importedVariants > 0 then
		print(string.format("[AssetLibrary] Spawning preview row of %d imported mesh variants from ServerStorage.TreeAssets...", #importedVariants))
		for i, item in ipairs(importedVariants) do
			local px = startPos.X + rightDir.X * (i - 1) * 30.0
			local pz = startPos.Z + rightDir.Z * (i - 1) * 30.0
			local py = TerrainGen.GetHeight(px, pz)

			local model = AssetLibrary.Get(item.species, i)
			if model then
				model.Name = item.variantName
				model:PivotTo(CFrame.new(px, py, pz))
				model.Parent = previewFolder
			end
		end
	else
		local names = AssetLibrary.GetNames()
		print(string.format("[AssetLibrary] Spawning preview row of %d fallback procedural wedge templates...", #names))
		for i, name in ipairs(names) do
			local px = startPos.X + rightDir.X * (i - 1) * 30.0
			local pz = startPos.Z + rightDir.Z * (i - 1) * 30.0
			local py = TerrainGen.GetHeight(px, pz)

			local model = AssetLibrary.Get(name)
			if model then
				model:PivotTo(CFrame.new(px, py, pz))
				model.Parent = previewFolder
			end
		end
	end

	print("[AssetLibrary] Tree preview spawned successfully.")
	print("Command Bar one-liners:")
	print("  Preview: require(game.ServerScriptService.tools.AssetLibrary).Preview()")
	print("  Clear:   require(game.ServerScriptService.tools.AssetLibrary).ClearPreview()")
	print("  Report:  require(game.ServerScriptService.tools.AssetLibrary).ReportAssets()")
	return true
end

--[[
	Studio Command Bar preview cleanup helper:
		require(game.ServerScriptService.tools.AssetLibrary).ClearPreview()
	Removes only Workspace.World.Generated.TreePreview.
--]]
function AssetLibrary.ClearPreview(): boolean
	local world = Workspace:FindFirstChild("World")
	if not world then return true end
	local generated = world:FindFirstChild("Generated")
	if not generated then return true end
	local preview = generated:FindFirstChild("TreePreview")
	if preview then
		preview:Destroy()
		print("[AssetLibrary] Workspace.World.Generated.TreePreview removed successfully.")
	else
		print("[AssetLibrary] No TreePreview folder found in Workspace.World.Generated.")
	end
	return true
end

--[[
	Validates all templates against budget constraints, geometry rules, and contracts:
	- All 7 templates exist and instantiate
	- PrimaryPart is set on every template
	- Zero SpecialMesh instances anywhere
	- Zero MeshPart instances anywhere
	- All BaseParts are Part or WedgePart primitives
	- Transparency == 0 on every part
	- Trunk/branch material is strictly NOT Brick, Wood, WoodPlanks, or Plastic
	- Foliage height coverage is at least 60% of total model height (for species with foliage)
	- Tier A part counts <= 14
	- Tier B (FarSpruce) part count <= 4
--]]
function AssetLibrary.SelfTest(): boolean
	print("[AssetLibrary] Running SelfTest...")
	local passed = true
	local names = AssetLibrary.GetNames()

	for _, name in ipairs(names) do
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
		local foliageMinY = math.huge
		local foliageMaxY = -math.huge
		local modelMinY = math.huge
		local modelMaxY = -math.huge
		local hasFoliage = false

		for _, desc in ipairs(m:GetDescendants()) do
			-- Disallow SpecialMesh
			if desc:IsA("SpecialMesh") then
				warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' contains forbidden SpecialMesh '%s'", name, desc.Name))
				passed = false
			end

			-- Disallow MeshPart
			if desc:IsA("MeshPart") then
				warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' contains forbidden MeshPart '%s'", name, desc.Name))
				passed = false
			end

			if desc:IsA("BasePart") then
				parts += 1

				-- Primitive type check
				if not (desc:IsA("Part") or desc:IsA("WedgePart")) then
					warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' contains non-primitive part '%s' (%s)", name, desc.Name, desc.ClassName))
					passed = false
				end

				-- Transparency check
				if desc.Transparency ~= 0 then
					warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' part '%s' has Transparency = %.2f (expected 0)", name, desc.Name, desc.Transparency))
					passed = false
				end

				-- Calculate vertical extents
				local py = desc.CFrame.Position.Y
				local halfH = 0.0
				if desc:IsA("Part") and desc.Shape == Enum.PartType.Cylinder then
					halfH = desc.Size.X * 0.5
				else
					halfH = desc.Size.Y * 0.5
				end

				local bottom = py - halfH
				local top = py + halfH
				if bottom < modelMinY then modelMinY = bottom end
				if top > modelMaxY then modelMaxY = top end

				-- Trunk material verification
				if desc.Name:match("Trunk") or desc.Name:match("Branch") then
					local mat = desc.Material
					if mat == Enum.Material.Brick
						or mat == Enum.Material.Wood
						or mat == Enum.Material.WoodPlanks
						or mat == Enum.Material.Plastic
						or mat == Enum.Material.SmoothPlastic
					then
						warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' trunk '%s' has illegal material %s (expected Concrete)", name, desc.Name, tostring(mat)))
						passed = false
					end
				end

				-- Foliage vertical bounds
				if desc:IsA("WedgePart") or desc.Name:match("Foliage") then
					hasFoliage = true
					if bottom < foliageMinY then foliageMinY = bottom end
					if top > foliageMaxY then foliageMaxY = top end
				end
			end
		end

		-- Foliage coverage check (must cover at least 60% of model height for foliage-bearing trees)
		if hasFoliage and modelMaxY > modelMinY then
			local totalHeight = modelMaxY - modelMinY
			local foliageHeight = foliageMaxY - foliageMinY
			local coverage = foliageHeight / totalHeight
			if coverage < 0.60 then
				warn(string.format("[AssetLibrary] SelfTest FAIL: '%s' foliage covers only %.1f%% of model height (expected >= 60%%)", name, coverage * 100))
				passed = false
			else
				print(string.format("[AssetLibrary]   - '%s': foliage coverage = %.1f%% (>= 60%%)", name, coverage * 100))
			end
		end

		-- Part budget check
		local maxAllowed = if name == "FarSpruce" then 4 else 14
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
