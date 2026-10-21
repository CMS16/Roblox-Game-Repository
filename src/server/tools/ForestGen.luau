--!strict
--[[
	ForestGen.luau
	Deterministic Studio-only procedural forest generator for Chapter 2: Misty Forest Valley at Dusk.
	Conforms to docs/CHAPTER2_ART_DIRECTION.md and docs/CHAPTER2_WORLD_SPEC.md.

	Usage (in Roblox Studio Command Bar while in Edit Mode):
		require(game.ServerScriptService.tools.ForestGen:Clone()).Generate()
		require(game.ServerScriptService.tools.ForestGen:Clone()).DryRun()
		require(game.ServerScriptService.tools.ForestGen:Clone()).Clear()
		require(game.ServerScriptService.tools.ForestGen:Clone()).SelfTest()

	HIERARCHY & SAFETY:
		- Target container: Workspace.World.Generated.Forest
		- Tiles: Subdivided into 240-stud tile folders (Tile_X_Z)
		- Tag: CollectionService tag "GeneratedForest" on all generated trees
		- Safety: Never touches Workspace.World.Authored (hand edits live there)
		- ChangeHistoryService: Undo / Redo atomic transaction support
--]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ServerScriptService = game:GetService("ServerScriptService")
local toolsFolder = ServerScriptService:WaitForChild("tools")
local TerrainGen = require(toolsFolder:WaitForChild("TerrainGen") :: ModuleScript)
local AssetLibrary = require(toolsFolder:WaitForChild("AssetLibrary") :: ModuleScript)

local ForestGen = {}

-- Canonical Forest Configuration
local ForestConfig = {
	seed = 20261019, -- Deterministic seed matching TerrainGen
	cellSize = 12, -- studs per jittered grid cell
	jitterMax = 4.5, -- studs max jitter displacement (+-4.5)
	baseSink = 0.4, -- studs to sink trunk base into terrain

	-- Exclusion Distances (density = 0)
	exclusions = {
		railDist = 16.0,
		roadDist = 14.0,
		trailDist = 6.0,
		riverDist = 22.0,
		villageCoreRadius = 120.0,
		villagePlateauRadius = 220.0,
		villageOuterDensity = 0.15, -- 15% density between r=120 and r=220
		haltRadius = 40.0,
		stationRadius = 70.0,
		maxSlopeDeg = 32.0,
	},

	-- Density & Proximity Bands
	corridorWall = {
		minDist = 16.0,
		maxDist = 60.0,
		boost = 1.6, -- 1.6x density forming dark conifer tunnels
	},
	ridgeBoost = 1.4, -- 1.4x density on ridges and outer mountain skirts

	-- LOD Tiers (distance to nearest playable line: any corridor or POI)
	lod = {
		tierAMaxDist = 180.0, -- Tier A full-detail trees within 180 studs
		tierBMaxDist = 520.0, -- Tier B FarSpruce at half density between 180 and 520 studs
		farDensity = 0.50,    -- 50% spawn chance in Tier B zone
		horizonDensity = 0.40, -- 40% spawn chance on far ridge tree lines beyond 520 studs
	},

	-- Technical Budgets (Art Direction Section 5)
	budgets = {
		maxTierA = 6000,
		maxTierB = 12000,
		maxTotalParts = 110000,
	},
}

ForestGen.Config = ForestConfig

-- Internal placement sample definition
type TreeCandidate = {
	x: number,
	z: number,
	groundY: number,
	species: string,
	tier: string, -- "TierA" | "TierB"
	scale: number,
	yawDeg: number,
	tiltXDeg: number,
	tiltZDeg: number,
	parts: number,
}

--[[
	Evaluates terrain slope at world coordinates (x, z) using finite differences.
--]]
local function getSlopeDegrees(x: number, z: number): number
	local hR = TerrainGen.GetHeight(x + 2, z)
	local hL = TerrainGen.GetHeight(x - 2, z)
	local hD = TerrainGen.GetHeight(x, z + 2)
	local hU = TerrainGen.GetHeight(x, z - 2)
	local dhdx = (hR - hL) / 4
	local dhdz = (hD - hU) / 4
	local grad = math.sqrt(dhdx * dhdx + dhdz * dhdz)
	return math.deg(math.atan(grad))
end

--[[
	Checks if point (x, z) is on a designated high-elevation ridge or mountain skirt.
--]]
local function isRidgeOrSkirt(x: number, z: number): boolean
	local dx = math.max(0, math.abs(x) - 850) / (1500 - 850)
	local dz = math.max(0, math.abs(z) - 650) / (1200 - 650)
	local skirtT = math.max(dx, dz)
	if skirtT > 0.2 then
		return true
	end

	-- North Ridge around Z = -900
	if math.abs(z - (-900)) < 250 and math.abs(x) < 1000 then
		return true
	end

	-- NW Rail Ridge around (-1300, -900)
	if math.sqrt((x - (-1300)) ^ 2 + (z - (-900)) ^ 2) < 300 then
		return true
	end

	-- South Ridge around Z = 1000
	if math.abs(z - 1000) < 200 and math.abs(x) < 1000 then
		return true
	end

	return false
end

--[[
	Determines candidate tree species based on location, map edges, and pseudo-random roll.
--]]
local function chooseSpecies(x: number, z: number, roll: number): string
	-- Higher concentration of dead snags near map edges and radio mast area
	local isEdgeOrMast = (math.abs(x) > 1100 or math.abs(z) > 900)
	if isEdgeOrMast and roll < 0.20 then
		return "DeadSnag"
	end

	-- Standard species mix per art direction:
	-- ~75% Spruce (three sizes), ~15% Pine, ~5% Birch, ~5% DeadSnag
	if roll < 0.25 then
		return "SpruceTall"
	elseif roll < 0.55 then
		return "SpruceMid"
	elseif roll < 0.75 then
		return "SpruceSmall"
	elseif roll < 0.90 then
		return "Pine"
	elseif roll < 0.95 then
		return "Birch"
	else
		return "DeadSnag"
	end
end

--[[
	Collects all deterministic tree candidates across the playable world volume.
	Performs hard exclusion checks, density filtering, LOD tier assignment, and auto-thinning.
--]]
local function evaluateCandidates(): ({ TreeCandidate }, { [string]: number }, { [string]: number }, number, number)
	local rng = Random.new(ForestConfig.seed)
	local candidates: { TreeCandidate } = {}

	local speciesCounts: { [string]: number } = {
		SpruceTall = 0,
		SpruceMid = 0,
		SpruceSmall = 0,
		Pine = 0,
		Birch = 0,
		DeadSnag = 0,
		FarSpruce = 0,
	}
	local tierCounts: { [string]: number } = {
		TierA = 0,
		TierB = 0,
	}
	local totalParts = 0

	local minX = TerrainGen.Config.bounds.minX
	local maxX = TerrainGen.Config.bounds.maxX
	local minZ = TerrainGen.Config.bounds.minZ
	local maxZ = TerrainGen.Config.bounds.maxZ
	local cellSize = ForestConfig.cellSize

	for xi = minX, maxX - cellSize, cellSize do
		for zi = minZ, maxZ - cellSize, cellSize do
			local cx = xi + cellSize * 0.5
			local cz = zi + cellSize * 0.5

			-- Jitter within cell
			local jx = (rng:NextNumber() - 0.5) * (ForestConfig.jitterMax * 2)
			local jz = (rng:NextNumber() - 0.5) * (ForestConfig.jitterMax * 2)
			local x = cx + jx
			local z = cz + jz

			-- =============================================================
			-- HARD EXCLUSIONS (Density = 0)
			-- =============================================================
			-- 1. River Exclusion
			local riverDist = TerrainGen.GetRiverDistance(x, z)
			if riverDist < ForestConfig.exclusions.riverDist then
				continue
			end

			-- 2. Corridor Exclusions
			local corridorDist, corridorType = TerrainGen.GetNearestCorridor(x, z)
			if corridorType == "Rail" and corridorDist < ForestConfig.exclusions.railDist then
				continue
			elseif (corridorType == "Road" or corridorType == "EastRoad") and corridorDist < ForestConfig.exclusions.roadDist then
				continue
			elseif corridorType == "Trail" and corridorDist < ForestConfig.exclusions.trailDist then
				continue
			end

			-- 3. Landmark & Plateau Exclusions
			local vDist = math.sqrt(x * x + (z - 60) * (z - 60))
			if vDist < ForestConfig.exclusions.villageCoreRadius then
				continue
			end
			if vDist <= ForestConfig.exclusions.villagePlateauRadius then
				if rng:NextNumber() > ForestConfig.exclusions.villageOuterDensity then
					continue
				end
			end

			local haltDist = math.sqrt((x - (-620)) ^ 2 + (z - (-420)) ^ 2)
			if haltDist < ForestConfig.exclusions.haltRadius then
				continue
			end

			local stationDist = math.sqrt((x - 760) ^ 2 + (z - 40) ^ 2)
			if stationDist < ForestConfig.exclusions.stationRadius then
				continue
			end

			-- 4. Slope Limit Exclusion
			local slope = getSlopeDegrees(x, z)
			if slope > ForestConfig.exclusions.maxSlopeDeg then
				continue
			end

			-- 5. Water Level Check (never spawn submerged)
			local groundY = TerrainGen.GetHeight(x, z)
			local waterY = TerrainGen.GetWaterLevel(x, z)
			if groundY < waterY + 0.5 then
				continue
			end

			-- =============================================================
			-- DENSITY & BOOST CALCULATIONS
			-- =============================================================
			-- Mid-to-low frequency Perlin noise creating forest clumps & clearings
			local n1 = math.noise(x * 0.0035 + 12.34, z * 0.0035 + 56.78, 90.12)
			local baseDensity = math.clamp((n1 + 0.5) * 0.8 + 0.2, 0.1, 0.9)

			-- Corridor tree-line "wall" boost (16 to 60 studs)
			local wallBoost = 1.0
			if corridorDist >= ForestConfig.corridorWall.minDist and corridorDist <= ForestConfig.corridorWall.maxDist then
				wallBoost = ForestConfig.corridorWall.boost
			end

			-- Ridge / horizon boost
			local onRidge = isRidgeOrSkirt(x, z)
			local ridgeBoost = if onRidge then ForestConfig.ridgeBoost else 1.0

			local finalDensity = math.clamp(baseDensity * wallBoost * ridgeBoost, 0.0, 0.95)
			if rng:NextNumber() > finalDensity then
				continue
			end

			-- =============================================================
			-- LOD TIER ASSIGNMENT
			-- =============================================================
			local dPlayable = TerrainGen.GetDistanceToPlayable(x, z)
			local tier: string
			local species: string
			local parts: number

			if dPlayable <= ForestConfig.lod.tierAMaxDist then
				-- Tier A (full-detail models)
				tier = "TierA"
				species = chooseSpecies(x, z, rng:NextNumber())
				parts = AssetLibrary.GetPartCount(species)
			elseif dPlayable <= ForestConfig.lod.tierBMaxDist then
				-- Tier B (FarSpruce at half density)
				if rng:NextNumber() > ForestConfig.lod.farDensity then
					continue
				end
				tier = "TierB"
				species = "FarSpruce"
				parts = AssetLibrary.GetPartCount("FarSpruce")
			else
				-- Beyond 520 studs: only ridge and skirt tree line
				if not onRidge then
					continue
				end
				if rng:NextNumber() > ForestConfig.lod.horizonDensity then
					continue
				end
				tier = "TierB"
				species = "FarSpruce"
				parts = AssetLibrary.GetPartCount("FarSpruce")
			end

			-- Natural variation
			local scale = 0.7 + rng:NextNumber() * 0.8 -- 0.7 to 1.5
			local yawDeg = rng:NextNumber() * 360
			local tiltXDeg = (rng:NextNumber() - 0.5) * 6.0 -- up to +-3 deg
			local tiltZDeg = (rng:NextNumber() - 0.5) * 6.0

			local cand: TreeCandidate = {
				x = x,
				z = z,
				groundY = groundY,
				species = species,
				tier = tier,
				scale = scale,
				yawDeg = yawDeg,
				tiltXDeg = tiltXDeg,
				tiltZDeg = tiltZDeg,
				parts = parts,
			}
			table.insert(candidates, cand)

			speciesCounts[species] += 1
			tierCounts[tier] += 1
			totalParts += parts
		end
	end

	-- =============================================================
	-- BUDGET CHECK & DETERMINISTIC AUTO-THINNING
	-- =============================================================
	local maxA = ForestConfig.budgets.maxTierA
	local maxB = ForestConfig.budgets.maxTierB
	local maxParts = ForestConfig.budgets.maxTotalParts
	local thinFactorB = 1.0
	local thinFactorA = 1.0

	if tierCounts.TierA > maxA or tierCounts.TierB > maxB or totalParts > maxParts then
		-- Prioritize thinning Tier B first to preserve foreground density along playable lines
		local excessParts = math.max(0, totalParts - maxParts)
		local excessB = math.max(0, tierCounts.TierB - maxB)
		local partsB = tierCounts.TierB * AssetLibrary.GetPartCount("FarSpruce")

		if excessB > 0 or (excessParts > 0 and partsB > 0) then
			local countFactorB = if tierCounts.TierB > maxB then (maxB / tierCounts.TierB) else 1.0
			local targetBParts = math.max(0, partsB - excessParts)
			local partsFactorB = if partsB > 0 then (targetBParts / partsB) else 1.0
			thinFactorB = math.min(countFactorB, partsFactorB) * 0.98
		end

		-- If thinning Tier B entirely is still not enough, or Tier A exceeds maxTierA, thin Tier A
		local remainingExcess = excessParts - (partsB * (1 - thinFactorB))
		if tierCounts.TierA > maxA or remainingExcess > 0 then
			local countFactorA = if tierCounts.TierA > maxA then (maxA / tierCounts.TierA) else 1.0
			local partsA = totalParts - partsB
			local partsFactorA = if partsA > 0 and remainingExcess > 0 then math.max(0.1, (partsA - remainingExcess) / partsA) else 1.0
			thinFactorA = math.min(countFactorA, partsFactorA) * 0.98
		end

		local thinnedCandidates: { TreeCandidate } = {}
		local thinnedSpeciesCounts: { [string]: number } = {
			SpruceTall = 0, SpruceMid = 0, SpruceSmall = 0, Pine = 0, Birch = 0, DeadSnag = 0, FarSpruce = 0
		}
		local thinnedTierCounts: { [string]: number } = { TierA = 0, TierB = 0 }
		local thinnedTotalParts = 0

		local thinRng = Random.new(ForestConfig.seed + 101)
		for _, c in ipairs(candidates) do
			local threshold = if c.tier == "TierB" then thinFactorB else thinFactorA
			if thinRng:NextNumber() <= threshold then
				table.insert(thinnedCandidates, c)
				thinnedSpeciesCounts[c.species] += 1
				thinnedTierCounts[c.tier] += 1
				thinnedTotalParts += c.parts
			end
		end

		candidates = thinnedCandidates
		speciesCounts = thinnedSpeciesCounts
		tierCounts = thinnedTierCounts
		totalParts = thinnedTotalParts
	end

	local effectiveThinFactor = math.min(thinFactorA, thinFactorB)
	return candidates, speciesCounts, tierCounts, totalParts, effectiveThinFactor
end

--[[
	Samples physical terrain surface elevation via raycasting down from y=230 to y=-50.
--]]
local function samplePhysicalHeight(x: number, z: number): number?
	local rayOrigin = Vector3.new(x, 230, z)
	local rayDir = Vector3.new(0, -280, 0)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { Workspace.Terrain }
	rayParams.IgnoreWater = false

	local hit = Workspace:Raycast(rayOrigin, rayDir, rayParams)
	if hit then
		return hit.Position.Y
	end
	return nil
end

--[[
	Runs verification checks over placed/evaluated trees:
	1. Exclusion rules verification (expected 0 violations)
	2. Raycast height check on 30 random sample trees (warn if error > 1.0 stud)
	3. Technical budget verification
--]]
local function runVerificationPass(candidates: { TreeCandidate }): (boolean, number, number)
	print("[ForestGen] Running verification pass...")
	local exclusionViolations = 0
	local raycastWarnings = 0
	local maxRaycastError = 0.0

	-- 1. Check all candidates against exclusion rules
	for _, c in ipairs(candidates) do
		local rDist = TerrainGen.GetRiverDistance(c.x, c.z)
		if rDist < ForestConfig.exclusions.riverDist then
			exclusionViolations += 1
			warn(string.format("[ForestGen] Exclusion violation: tree at (%.1f, %.1f) inside river (dist=%.1f < %.1f)",
				c.x, c.z, rDist, ForestConfig.exclusions.riverDist))
		end

		local cDist, cType = TerrainGen.GetNearestCorridor(c.x, c.z)
		local limit = if cType == "Rail" then ForestConfig.exclusions.railDist
			elseif cType == "Trail" then ForestConfig.exclusions.trailDist
			else ForestConfig.exclusions.roadDist
		if cDist < limit then
			exclusionViolations += 1
			warn(string.format("[ForestGen] Exclusion violation: tree at (%.1f, %.1f) inside %s corridor (dist=%.1f < %.1f)",
				c.x, c.z, cType, cDist, limit))
		end

		local vDist = math.sqrt(c.x * c.x + (c.z - 60) * (c.z - 60))
		if vDist < ForestConfig.exclusions.villageCoreRadius then
			exclusionViolations += 1
			warn(string.format("[ForestGen] Exclusion violation: tree at (%.1f, %.1f) inside village core (dist=%.1f < %.1f)",
				c.x, c.z, vDist, ForestConfig.exclusions.villageCoreRadius))
		end

		local hDist = math.sqrt((c.x - (-620)) ^ 2 + (c.z - (-420)) ^ 2)
		if hDist < ForestConfig.exclusions.haltRadius then
			exclusionViolations += 1
			warn(string.format("[ForestGen] Exclusion violation: tree at (%.1f, %.1f) inside halt (dist=%.1f < %.1f)",
				c.x, c.z, hDist, ForestConfig.exclusions.haltRadius))
		end

		local sDist = math.sqrt((c.x - 760) ^ 2 + (c.z - 40) ^ 2)
		if sDist < ForestConfig.exclusions.stationRadius then
			exclusionViolations += 1
			warn(string.format("[ForestGen] Exclusion violation: tree at (%.1f, %.1f) inside station (dist=%.1f < %.1f)",
				c.x, c.z, sDist, ForestConfig.exclusions.stationRadius))
		end
	end

	if exclusionViolations == 0 then
		print("[ForestGen] [PASS] Exclusions: 0 rule violations across all candidates.")
	else
		warn(string.format("[ForestGen] [WARN] Exclusions: %d rule violations detected!", exclusionViolations))
	end

	-- 2. Raycast surface height comparison on 30 random sample trees
	if #candidates > 0 then
		local sampleIndices = {}
		local step = math.max(1, math.floor(#candidates / 30))
		for i = 1, #candidates, step do
			table.insert(sampleIndices, i)
			if #sampleIndices >= 30 then
				break
			end
		end

		for _, idx in ipairs(sampleIndices) do
			local c = candidates[idx]
			local physY = samplePhysicalHeight(c.x, c.z)
			if physY ~= nil then
				local err = math.abs(physY - c.groundY)
				if err > maxRaycastError then
					maxRaycastError = err
				end
				if err > 1.0 then
					raycastWarnings += 1
					warn(string.format("[ForestGen] [WARN] Raycast elevation mismatch at (%.1f, %.1f): analytical=%.2f, physical=%.2f, error=%.2f studs (> 1.0)",
						c.x, c.z, c.groundY, physY, err))
				end
			end
		end

		if raycastWarnings == 0 then
			print(string.format("[ForestGen] [PASS] Raycast surface elevation check: 30 sample trees verified, max delta = %.2f studs (expected <= 1.0).", maxRaycastError))
		else
			warn(string.format("[ForestGen] [WARN] Raycast surface check: %d elevation mismatches > 1.0 stud (max delta = %.2f studs).", raycastWarnings, maxRaycastError))
		end
	end

	local allPassed = (exclusionViolations == 0 and raycastWarnings == 0)
	return allPassed, exclusionViolations, raycastWarnings
end

-- =========================================================================
-- PUBLIC MODULE INTERFACE
-- =========================================================================

--[[
	Simulates forest placement without creating instances in Workspace.
	Reports counts per species, tier counts, and total parts against technical budgets.
--]]
function ForestGen.DryRun(): (boolean, { [string]: number }, { [string]: number }, number)
	print("[ForestGen] Running DryRun simulation...")
	local startTime = os.clock()
	local candidates, speciesCounts, tierCounts, totalParts, thinFactor = evaluateCandidates()
	local elapsed = os.clock() - startTime

	print("==================================================================")
	print(string.format("[ForestGen] DRY RUN RESULTS (evaluated in %.2fs):", elapsed))
	print(string.format("  Tier A Trees: %d (budget <= %d) [%s]",
		tierCounts.TierA, ForestConfig.budgets.maxTierA, if tierCounts.TierA <= ForestConfig.budgets.maxTierA then "OK" else "EXCEEDED"))
	print(string.format("  Tier B Trees: %d (budget <= %d) [%s]",
		tierCounts.TierB, ForestConfig.budgets.maxTierB, if tierCounts.TierB <= ForestConfig.budgets.maxTierB then "OK" else "EXCEEDED"))
	print(string.format("  Total Trees:  %d", #candidates))
	print(string.format("  Total Parts:  %d (budget <= %d) [%s]",
		totalParts, ForestConfig.budgets.maxTotalParts, if totalParts <= ForestConfig.budgets.maxTotalParts then "OK" else "EXCEEDED"))
	if thinFactor < 1.0 then
		print(string.format("  Auto-Thinning: Applied factor %.3f to respect budgets", thinFactor))
	else
		print("  Auto-Thinning: None needed (placement naturally within budgets)")
	end
	print("  Species Breakdown:")
	for name, count in pairs(speciesCounts) do
		local pct = if #candidates > 0 then (count / #candidates) * 100 else 0
		print(string.format("    - %-12s: %5d (%4.1f%%)", name, count, pct))
	end
	print("==================================================================")

	local ok, _, _ = runVerificationPass(candidates)
	local withinBudget = (tierCounts.TierA <= ForestConfig.budgets.maxTierA)
		and (tierCounts.TierB <= ForestConfig.budgets.maxTierB)
		and (totalParts <= ForestConfig.budgets.maxTotalParts)

	return (withinBudget and ok), speciesCounts, tierCounts, totalParts
end

--[[
	Clears only Workspace.World.Generated.Forest.
	Guaranteed NEVER to touch Workspace.World.Authored.
--]]
function ForestGen.Clear(): boolean
	local world = Workspace:FindFirstChild("World")
	if not world then
		print("[ForestGen] Clear: Workspace.World does not exist, nothing to clear.")
		return true
	end

	local generated = world:FindFirstChild("Generated")
	if not generated then
		print("[ForestGen] Clear: Workspace.World.Generated does not exist, nothing to clear.")
		return true
	end

	local forest = generated:FindFirstChild("Forest")
	if forest then
		forest:Destroy()
		print("[ForestGen] Clear: Removed Workspace.World.Generated.Forest successfully.")
	else
		print("[ForestGen] Clear: Workspace.World.Generated.Forest does not exist, nothing to clear.")
	end

	-- Also remove any stray tagged instances
	local tagged = CollectionService:GetTagged("GeneratedForest")
	if #tagged > 0 then
		for _, inst in ipairs(tagged) do
			inst:Destroy()
		end
		print(string.format("[ForestGen] Clear: Cleaned up %d stray 'GeneratedForest' tagged instances.", #tagged))
	end

	return true
end

--[[
	Generates Chapter 2 forest in Workspace.World.Generated.Forest.
	Studio Edit Mode only.
--]]
function ForestGen.Generate(): boolean
	if not RunService:IsStudio() or RunService:IsRunning() then
		error("ForestGen can only be run in Studio edit mode.")
	end

	local startTime = os.clock()
	print(string.format("[ForestGen] Initializing forest generation with seed %d...", ForestConfig.seed))

	-- Safety: Clear existing generated forest before generating
	ForestGen.Clear()

	-- Ensure folder hierarchy exists without touching Authored
	local world = Workspace:FindFirstChild("World")
	if not world then
		local w = Instance.new("Folder")
		w.Name = "World"
		w.Parent = Workspace
		world = w
	end

	local authored = world:FindFirstChild("Authored")
	if not authored then
		local a = Instance.new("Folder")
		a.Name = "Authored"
		a.Parent = world
	end

	local generated = world:FindFirstChild("Generated")
	if not generated then
		local g = Instance.new("Folder")
		g.Name = "Generated"
		g.Parent = world
		generated = g
	end

	local forestFolder = Instance.new("Folder")
	forestFolder.Name = "Forest"
	forestFolder.Parent = generated

	-- Undo recording support
	local recording = ChangeHistoryService:TryBeginRecording("Generate Chapter 2 Forest")

	local success, err = xpcall(function()
		local candidates, speciesCounts, tierCounts, totalParts, thinFactor = evaluateCandidates()
		local totalTrees = #candidates

		print(string.format("[ForestGen] Placing %d trees (%d parts) across 240-stud spatial tiles...", totalTrees, totalParts))

		local tiles: { [string]: Folder } = {}
		local function getTile(tileName: string): Folder
			local f = tiles[tileName]
			if not f then
				f = Instance.new("Folder")
				f.Name = tileName
				f.Parent = forestFolder
				tiles[tileName] = f
			end
			return f
		end

		for i, c in ipairs(candidates) do
			local treeSeed = math.floor(c.x * 73856093) + math.floor(c.z * 19349663)
			local model = AssetLibrary.Get(c.species, treeSeed)
			if model then
				-- Scale model
				model:ScaleTo(c.scale)

				-- Base CFrame with ground sink and random yaw/tilt
				local cf = CFrame.new(c.x, c.groundY - ForestConfig.baseSink, c.z)
					* CFrame.Angles(0, math.rad(c.yawDeg), 0)
					* CFrame.Angles(math.rad(c.tiltXDeg), 0, math.rad(c.tiltZDeg))

				model:PivotTo(cf)
				CollectionService:AddTag(model, "GeneratedForest")

				-- Parent into spatial tile folder
				local tileX = math.floor(c.x / 240) * 240
				local tileZ = math.floor(c.z / 240) * 240
				local tileName = string.format("Tile_%d_%d", tileX, tileZ)
				local tileFolder = getTile(tileName)
				model.Parent = tileFolder
			end

			-- Yield periodically with progress reporting
			if i % 400 == 0 or i == totalTrees then
				local progress = math.floor((i / totalTrees) * 100)
				print(string.format("[ForestGen] Placing trees... %d%% (%d/%d trees placed)", progress, i, totalTrees))
				task.wait()
			end
		end

		-- Verification Pass
		runVerificationPass(candidates)
	end, debug.traceback)

	if not success then
		if recording then
			ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
		end
		warn(string.format("[ForestGen] Generation error occurred:\n%s", tostring(err)))
		warn("[ForestGen] Generation cancelled and rolled back via ChangeHistoryService.")
		return false
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end

	local elapsed = os.clock() - startTime
	print(string.format("[ForestGen] Complete: Forest successfully generated in %.2fs.", elapsed))
	return true
end

--[[
	Self-test function callable from Studio Command Bar:
		require(game.ServerScriptService.tools.ForestGen:Clone()).SelfTest()
	Validates AssetLibrary and runs mathematical DryRun without touching Workspace.
--]]
function ForestGen.SelfTest(): boolean
	print("[ForestGen] Running SelfTest...")

	-- 1. Validate AssetLibrary templates
	local assetOk = AssetLibrary.SelfTest()
	if not assetOk then
		warn("[ForestGen] SelfTest FAIL: AssetLibrary validation failed.")
		return false
	end

	-- 2. Validate DryRun simulation
	local dryRunOk, speciesCounts, tierCounts, totalParts = ForestGen.DryRun()
	if not dryRunOk then
		warn("[ForestGen] SelfTest FAIL: DryRun budget or exclusion check failed.")
		return false
	end

	print(string.format("[ForestGen] SelfTest: PASS (Tier A: %d, Tier B: %d, Total Parts: %d)",
		tierCounts.TierA, tierCounts.TierB, totalParts))
	return true
end

return ForestGen

