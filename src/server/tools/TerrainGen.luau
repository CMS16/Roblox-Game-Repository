--!strict
--[[
	TerrainGen.luau
	Deterministic Studio-only terrain generator for Chapter 2: Misty Forest Valley at Dusk.
	Conforms to the canonical layout in docs/CHAPTER2_WORLD_SPEC.md.

	Usage (in Roblox Studio Command Bar while in Edit Mode):
		require(game.ServerScriptService.tools.TerrainGen).Generate()
--]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TerrainGen = {}

-- Canonical Terrain Configuration
local TerrainConfig = {
	seed = 20261019,
	bounds = {
		minX = -1500,
		maxX = 1500,
		minZ = -1200,
		maxZ = 1200,
		minY = -40,
		maxY = 220,
	},
	chunkSize = 120, -- studs per chunk (30x30 voxels horizontally)
	voxelResolution = 4, -- studs per voxel
	waterLevel = -2,
	riverBedNormal = -6,
	riverBedLogCrossing = -3.8,
}

TerrainGen.Config = TerrainConfig

-- Corridor Waypoint Data
type Waypoint = { x: number, z: number, y: number }

local RAIL_CORRIDOR: { Waypoint } = {
	{ x = -1300, z = -900, y = 95 },
	{ x = -1050, z = -780, y = 80 },
	{ x = -850, z = -620, y = 62 },
	{ x = -700, z = -480, y = 45 },
	{ x = -620, z = -420, y = 38 }, -- Blackpine Halt
}

local TRAIL_CORRIDOR: { Waypoint } = {
	{ x = -620, z = -420, y = 38 },
	{ x = -560, z = -300, y = 18 },
	{ x = -520, z = -90, y = -3.8 }, -- Log crossing shallows
	{ x = -380, z = -20, y = 0 },
	{ x = -120, z = 30, y = 0 },
	{ x = -80, z = 50, y = 0 }, -- Village NW edge
}

local ROAD_CORRIDOR: { Waypoint } = {
	{ x = -620, z = -420, y = 38 }, -- Blackpine Halt
	{ x = -300, z = -420, y = 30 },
	{ x = -250, z = -250, y = 16 },
	{ x = -250, z = -110, y = 3 }, -- Road bridge crossing
	{ x = -100, z = 0, y = 1 },
	{ x = 0, z = 60, y = 0 }, -- Village centre
}

local EAST_ROAD_CORRIDOR: { Waypoint } = {
	{ x = 80, z = 50, y = 0 }, -- Village east edge
	{ x = 300, z = 20, y = 15 },
	{ x = 500, z = 30, y = 32 },
	{ x = 760, z = 40, y = 55 }, -- Station Plateau
}

local RIVER_POINTS: { { x: number, z: number } } = {
	{ x = -1400, z = -70 },
	{ x = -520, z = -90 }, -- Log crossing
	{ x = -250, z = -110 }, -- Road bridge crossing
	{ x = 100, z = -100 },
	{ x = 600, z = -150 },
	{ x = 1400, z = -110 },
}

-- Mathematical Utilities
local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Distance from point P(x, z) to line segment A-B
local function distToSegment(
	px: number,
	pz: number,
	ax: number,
	az: number,
	bx: number,
	bz: number
): (number, number)
	local vx = bx - ax
	local vz = bz - az
	local l2 = vx * vx + vz * vz
	if l2 == 0 then
		local d = math.sqrt((px - ax) * (px - ax) + (pz - az) * (pz - az))
		return d, 0
	end
	local t = math.clamp(((px - ax) * vx + (pz - az) * vz) / l2, 0, 1)
	local projX = ax + t * vx
	local projZ = az + t * vz
	local d = math.sqrt((px - projX) * (px - projX) + (pz - projZ) * (pz - projZ))
	return d, t
end

-- Distance and interpolated target Y from point P(x, z) to polyline
local function distToPolyline(px: number, pz: number, waypoints: { Waypoint }): (number, number)
	local minDist = math.huge
	local bestTargetY = 0
	for i = 1, #waypoints - 1 do
		local a = waypoints[i]
		local b = waypoints[i + 1]
		local d, t = distToSegment(px, pz, a.x, a.z, b.x, b.z)
		if d < minDist then
			minDist = d
			bestTargetY = a.y + t * (b.y - a.y)
		end
	end
	return minDist, bestTargetY
end

-- Deterministic 2D natural undulation noise
local function naturalNoise(x: number, z: number): number
	local n1 = math.noise(x * 0.005 + 2026.1019, z * 0.005, 12.34) * 4.5
	local n2 = math.noise(x * 0.015, z * 0.015 + 56.78, 90.12) * 1.5
	return n1 + n2
end

--[[
	Evaluates the canonical Chapter 2 heightfield elevation at world coordinate (x, z).
--]]
local function getHeight(x: number, z: number): number
	-- 1. Base terrain & Skirt (playable core ~1800x1400: X in [-900, 900], Z in [-700, 700])
	local dx = math.max(0, math.abs(x) - 850) / (1500 - 850)
	local dz = math.max(0, math.abs(z) - 650) / (1200 - 650)
	local skirtT = math.max(dx, dz)
	local skirtHeight = 220 * (skirtT ^ 2.2)

	local noise = naturalNoise(x, z)
	local baseY = noise * (1 - math.min(1, skirtT)) + skirtHeight

	-- 2. Ridges
	-- North Ridge: around Z = -900, rises to +120
	local northDist = math.abs(z - (-900))
	if northDist < 350 and math.abs(x) < 1100 then
		local northW = (1 - smoothstep(0, 350, northDist)) * (1 - smoothstep(700, 1100, math.abs(x)))
		baseY = math.max(baseY, 120 * northW)
	end

	-- NW Rail Ridge: around (-1300, -900), peaks at +95
	local nwDist = math.sqrt((x - (-1300)) ^ 2 + (z - (-900)) ^ 2)
	if nwDist < 400 then
		local nwW = 1 - smoothstep(0, 400, nwDist)
		baseY = math.max(baseY, 95 * nwW)
	end

	-- South Ridge: around Z = +1000, rises to +90
	local southDist = math.abs(z - 1000)
	if southDist < 300 and math.abs(x) < 1100 then
		local southW = (1 - smoothstep(0, 300, southDist)) * (1 - smoothstep(700, 1100, math.abs(x)))
		baseY = math.max(baseY, 90 * southW)
	end

	-- East Hill: around (760, 40), crests at +70
	local eastDist = math.sqrt((x - 760) ^ 2 + (z - 40) ^ 2)
	if eastDist < 300 then
		local eastW = 1 - smoothstep(0, 300, eastDist)
		baseY = math.max(baseY, 70 * eastW)
	end

	-- 3. Terraces / Plateaus
	-- Village Plateau: center (0, 60), flat at Y=0, radius 220, blend 120
	local vDist = math.sqrt(x ^ 2 + (z - 60) ^ 2)
	if vDist < 340 then
		local vW = 1 - smoothstep(220, 340, vDist)
		baseY = lerp(baseY, 0, vW)
	end

	-- Blackpine Halt Terrace: center (-620, -420), 90x50 at Y=38, blend 40
	local hx = math.max(0, math.abs(x - (-620)) - 45)
	local hz = math.max(0, math.abs(z - (-420)) - 25)
	local hDist = math.sqrt(hx ^ 2 + hz ^ 2)
	if hDist < 40 then
		local hW = 1 - smoothstep(0, 40, hDist)
		baseY = lerp(baseY, 38, hW)
	end

	-- Station Plateau: center (760, 40), 140x140 at Y=55, blend 40
	local sx = math.max(0, math.abs(x - 760) - 70)
	local sz = math.max(0, math.abs(z - 40) - 70)
	local sDist = math.sqrt(sx ^ 2 + sz ^ 2)
	if sDist < 40 then
		local sW = 1 - smoothstep(0, 40, sDist)
		baseY = lerp(baseY, 55, sW)
	end

	-- South Fields: center (0, 400), rolling meadow at Y=5, radius 200, blend 100
	local sfDist = math.sqrt(x ^ 2 + (z - 400) ^ 2)
	if sfDist < 300 then
		local sfW = 1 - smoothstep(200, 300, sfDist)
		baseY = lerp(baseY, 5, sfW)
	end

	-- 4. River Channel (carved down before corridor blending so crossings grade cleanly)
	local riverDist = math.huge
	for i = 1, #RIVER_POINTS - 1 do
		local a = RIVER_POINTS[i]
		local b = RIVER_POINTS[i + 1]
		local d, _ = distToSegment(x, z, a.x, a.z, b.x, b.z)
		if d < riverDist then
			riverDist = d
		end
	end

	if riverDist < 24 then
		-- Log crossing shallows: near (-520, -90) across X in [-535, -505]
		local crossingDist = math.sqrt((x - (-520)) ^ 2 + (z - (-90)) ^ 2)
		local bedY: number
		if crossingDist < 20 then
			bedY = TerrainConfig.riverBedLogCrossing -- -3.8 (wadeable depth 1.8 studs <= 2.0)
		elseif crossingDist < 45 then
			bedY = lerp(TerrainConfig.riverBedLogCrossing, TerrainConfig.riverBedNormal, smoothstep(20, 45, crossingDist))
		else
			bedY = TerrainConfig.riverBedNormal -- -6.0
		end

		if riverDist <= 12 then
			baseY = bedY
		else
			local bankW = smoothstep(12, 22, riverDist)
			baseY = lerp(bedY, baseY, bankW)
		end
	end

	-- 5. Corridors (blend terrain smoothly toward corridor elevation)
	-- Rail Corridor: width 14 (half-width 7), blend margin 11
	local railDist, railY = distToPolyline(x, z, RAIL_CORRIDOR)
	if railDist < 18 then
		local w = 1 - smoothstep(7, 18, railDist)
		baseY = lerp(baseY, railY, w)
	end

	-- Road Corridor: width 14 (half-width 7), blend margin 11
	local roadDist, roadY = distToPolyline(x, z, ROAD_CORRIDOR)
	if roadDist < 18 then
		local w = 1 - smoothstep(7, 18, roadDist)
		baseY = lerp(baseY, roadY, w)
	end

	-- East Road Corridor: width 14 (half-width 7), blend margin 11
	local erDist, erY = distToPolyline(x, z, EAST_ROAD_CORRIDOR)
	if erDist < 18 then
		local w = 1 - smoothstep(7, 18, erDist)
		baseY = lerp(baseY, erY, w)
	end

	-- Trail Corridor: width 5 (half-width 2.5), blend margin 5.5
	local trailDist, trailY = distToPolyline(x, z, TRAIL_CORRIDOR)
	if trailDist < 8 then
		local w = 1 - smoothstep(2.5, 8, trailDist)
		baseY = lerp(baseY, trailY, w)
	end

	return baseY
end

TerrainGen.GetHeight = getHeight

--[[
	Determines the surface material based on position, height, and slope.
--]]
local function getMaterial(x: number, z: number, h: number): Enum.Material
	-- Finite difference slope calculation
	local dhdx = (getHeight(x + 2, z) - getHeight(x - 2, z)) / 4
	local dhdz = (getHeight(x, z + 2) - getHeight(x, z - 2)) / 4
	local slopeGrad = math.sqrt(dhdx * dhdx + dhdz * dhdz)
	local slopeDeg = math.deg(math.atan(slopeGrad))

	if slopeDeg > 50 then
		return Enum.Material.Slate
	elseif slopeDeg > 35 then
		return Enum.Material.Rock
	end

	-- River bed and muddy banks (unless on elevated road bridge crossing)
	local riverDist = math.huge
	for i = 1, #RIVER_POINTS - 1 do
		local a = RIVER_POINTS[i]
		local b = RIVER_POINTS[i + 1]
		local d, _ = distToSegment(x, z, a.x, a.z, b.x, b.z)
		if d < riverDist then
			riverDist = d
		end
	end

	if riverDist <= 18 and h < 0.5 then
		return Enum.Material.Mud
	end

	-- Check corridors (trodden Ground material)
	local railDist, _ = distToPolyline(x, z, RAIL_CORRIDOR)
	if railDist <= 8 then
		return Enum.Material.Ground
	end

	local roadDist, _ = distToPolyline(x, z, ROAD_CORRIDOR)
	if roadDist <= 8 then
		return Enum.Material.Ground
	end

	local erDist, _ = distToPolyline(x, z, EAST_ROAD_CORRIDOR)
	if erDist <= 8 then
		return Enum.Material.Ground
	end

	local trailDist, _ = distToPolyline(x, z, TRAIL_CORRIDOR)
	if trailDist <= 3.5 then
		return Enum.Material.Ground
	end

	-- Check plateaus and terraces
	local vDist = math.sqrt(x ^ 2 + (z - 60) ^ 2)
	if vDist <= 220 then
		return Enum.Material.Ground
	end

	local hx = math.max(0, math.abs(x - (-620)) - 45)
	local hz = math.max(0, math.abs(z - (-420)) - 25)
	if math.sqrt(hx ^ 2 + hz ^ 2) <= 15 then
		return Enum.Material.Ground
	end

	local sx = math.max(0, math.abs(x - 760) - 70)
	local sz = math.max(0, math.abs(z - 40) - 70)
	if math.sqrt(sx ^ 2 + sz ^ 2) <= 20 then
		return Enum.Material.Ground
	end

	-- Default forest ground cover
	return Enum.Material.LeafyGrass
end

TerrainGen.GetMaterial = getMaterial

--[[
	Pre-clears existing terrain inside the canonical bounding volume using sub-blocks
	<= 1000 studs to safely comply with Roblox FillBlock dimension limits.
--]]
local function clearBounds()
	local terrain = Workspace.Terrain
	print("[TerrainGen] Pre-clearing terrain volume (X: -1500..1500, Z: -1200..1200, Y: -40..220)...")
	for x = -1500, 500, 1000 do
		for z = -1200, 400, 800 do
			local center = Vector3.new(x + 500, 90, z + 400)
			local size = Vector3.new(1000, 260, 800)
			terrain:FillBlock(CFrame.new(center), size, Enum.Material.Air)
		end
	end
	task.wait()
end

--[[
	Samples the physical terrain surface via raycasting, falling back to analytical height.
--]]
local function sampleSurfaceHeight(x: number, z: number, ignoreWater: boolean): number
	local rayOrigin = Vector3.new(x, 230, z)
	local rayDir = Vector3.new(0, -280, 0)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { Workspace.Terrain }
	rayParams.IgnoreWater = ignoreWater

	local hit = Workspace:Raycast(rayOrigin, rayDir, rayParams)
	if hit then
		return hit.Position.Y
	end
	return getHeight(x, z)
end

--[[
	Runs the verification pass over corridors, river crossing depth, and key landmarks.
--]]
local function runVerificationPass(): (number, number)
	print("[TerrainGen] Running verification pass...")
	local passedChecks = 0
	local warningsCount = 0

	-- 1. Key Heights Verification
	local haltY = sampleSurfaceHeight(-620, -420, true)
	if math.abs(haltY - 38) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Blackpine Halt (-620, -420): Y=%.2f (target 38)", haltY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Blackpine Halt height mismatch: Y=%.2f (target 38)", haltY))
	end

	local villageY = sampleSurfaceHeight(0, 60, true)
	if math.abs(villageY - 0) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Village Centre (0, 60): Y=%.2f (target 0)", villageY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Village Centre height mismatch: Y=%.2f (target 0)", villageY))
	end

	local stationY = sampleSurfaceHeight(760, 40, true)
	if math.abs(stationY - 55) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Station Plateau (760, 40): Y=%.2f (target 55)", stationY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Station Plateau height mismatch: Y=%.2f (target 55)", stationY))
	end

	-- 2. River Log Crossing Wadeability Verification
	local bedY = sampleSurfaceHeight(-520, -90, true)
	local waterDepth = TerrainConfig.waterLevel - bedY
	if waterDepth <= 2.0 and waterDepth >= 0 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Log Crossing (-520, -90): Bed Y=%.2f, Water Depth=%.2f studs (wadeable <= 2.0)", bedY, waterDepth))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Log Crossing water depth not wadeable: Bed Y=%.2f, Depth=%.2f studs (expected <= 2.0)", bedY, waterDepth))
	end

	-- 3. Corridor Slope Gradients Verification (sampled every 20 studs)
	local corridors = {
		{ name = "Rail", waypoints = RAIL_CORRIDOR, maxSlope = 12 },
		{ name = "Road", waypoints = ROAD_CORRIDOR, maxSlope = 12 },
		{ name = "East Road", waypoints = EAST_ROAD_CORRIDOR, maxSlope = 12 },
		{ name = "Trail", waypoints = TRAIL_CORRIDOR, maxSlope = 20 },
	}

	for _, c in ipairs(corridors) do
		local samples: { { x: number, z: number } } = {}
		for i = 1, #c.waypoints - 1 do
			local a = c.waypoints[i]
			local b = c.waypoints[i + 1]
			local segLen = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
			local steps = math.max(1, math.ceil(segLen / 20))
			for s = 0, steps - 1 do
				local t = s / steps
				table.insert(samples, {
					x = a.x + t * (b.x - a.x),
					z = a.z + t * (b.z - a.z),
				})
			end
		end
		local lastPt = c.waypoints[#c.waypoints]
		table.insert(samples, { x = lastPt.x, z = lastPt.z })

		local corridorViolations = 0
		for i = 1, #samples - 1 do
			local p1 = samples[i]
			local p2 = samples[i + 1]
			local h1 = sampleSurfaceHeight(p1.x, p1.z, false)
			local h2 = sampleSurfaceHeight(p2.x, p2.z, false)
			local dist = math.sqrt((p2.x - p1.x) ^ 2 + (p2.z - p1.z) ^ 2)
			if dist > 0 then
				local slopeDeg = math.deg(math.atan2(math.abs(h2 - h1), dist))
				passedChecks += 1
				if slopeDeg > c.maxSlope then
					corridorViolations += 1
					warningsCount += 1
					warn(string.format("[TerrainGen] Slope violation on %s at (%.1f, %.1f) -> (%.1f, %.1f): %.1f deg > %.1f deg limit",
						c.name, p1.x, p1.z, p2.x, p2.z, slopeDeg, c.maxSlope))
				end
			end
		end

		if corridorViolations == 0 then
			print(string.format("[TerrainGen] [PASS] %s Corridor: All %d sample segments slope within limit (< %d deg).",
				c.name, #samples - 1, c.maxSlope))
		end
	end

	return passedChecks, warningsCount
end

--[[
	Public entry point: Generates Chapter 2 terrain and writes to Workspace.Terrain.
	Studio Edit Mode only.
--]]
function TerrainGen.Generate()
	-- 1. Studio Edit Mode Guard
	if not RunService:IsStudio() or RunService:IsRunning() then
		error("TerrainGen can only be run in Studio edit mode.")
	end

	local startTime = os.clock()
	print(string.format("[TerrainGen] Initializing terrain generation with seed %d...", TerrainConfig.seed))

	-- 2. ChangeHistoryService Recording for Ctrl+Z Undo support
	local recording = ChangeHistoryService:TryBeginRecording("Generate Chapter 2 Terrain")

	-- 3. Clear Bounding Volume
	clearBounds()

	-- 4. Chunked Voxel Generation
	local terrain = Workspace.Terrain
	local chunkSize = TerrainConfig.chunkSize
	local voxelRes = TerrainConfig.voxelResolution

	local minX = TerrainConfig.bounds.minX
	local maxX = TerrainConfig.bounds.maxX
	local minZ = TerrainConfig.bounds.minZ
	local maxZ = TerrainConfig.bounds.maxZ
	local minY = TerrainConfig.bounds.minY

	local chunksX = (maxX - minX) / chunkSize
	local chunksZ = (maxZ - minZ) / chunkSize
	local totalChunks = chunksX * chunksZ
	local chunkIndex = 0
	local totalVoxelsWritten = 0

	print(string.format("[TerrainGen] Generating %d horizontal chunks (%dx%d studs each)...", totalChunks, chunkSize, chunkSize))

	for cx = 0, chunksX - 1 do
		local chunkX0 = minX + cx * chunkSize
		local chunkX1 = chunkX0 + chunkSize

		for cz = 0, chunksZ - 1 do
			chunkIndex += 1
			local chunkZ0 = minZ + cz * chunkSize
			local chunkZ1 = chunkZ0 + chunkSize

			-- Pre-evaluate column heights and materials across the 30x30 chunk grid
			local sizeX = chunkSize / voxelRes
			local sizeZ = chunkSize / voxelRes

			local columnH: { { number } } = table.create(sizeX)
			local columnMat: { { Enum.Material } } = table.create(sizeX)
			local chunkMaxH = minY

			for ix = 1, sizeX do
				local rowH = table.create(sizeZ)
				local rowMat = table.create(sizeZ)
				columnH[ix] = rowH
				columnMat[ix] = rowMat
				local worldX = chunkX0 + (ix - 0.5) * voxelRes

				for iz = 1, sizeZ do
					local worldZ = chunkZ0 + (iz - 0.5) * voxelRes
					local h = getHeight(worldX, worldZ)
					local mat = getMaterial(worldX, worldZ, h)
					rowH[iz] = h
					rowMat[iz] = mat
					if h > chunkMaxH then
						chunkMaxH = h
					end
				end
			end

			-- Dynamic vertical slice clamped to 4-stud grid for efficiency
			local chunkY0 = minY -- -40 (ensures solid ground all the way to base)
			local effectiveMaxH = math.max(chunkMaxH, TerrainConfig.waterLevel)
			local chunkY1 = math.min(TerrainConfig.bounds.maxY, math.ceil((effectiveMaxH + 4) / voxelRes) * voxelRes)
			chunkY1 = math.max(minY + voxelRes, chunkY1)

			local sizeY = (chunkY1 - chunkY0) / voxelRes
			local chunkVoxels = sizeX * sizeY * sizeZ
			totalVoxelsWritten += chunkVoxels

			-- Construct 3D voxel arrays
			local materials = table.create(sizeX)
			local occupancies = table.create(sizeX)

			for ix = 1, sizeX do
				local matY = table.create(sizeY)
				local occY = table.create(sizeY)
				materials[ix] = matY
				occupancies[ix] = occY

				local rowH = columnH[ix]
				local rowMat = columnMat[ix]

				for iy = 1, sizeY do
					local matZ = table.create(sizeZ)
					local occZ = table.create(sizeZ)
					matY[iy] = matZ
					occY[iy] = occZ

					local botY = chunkY0 + (iy - 1) * voxelRes
					local topY = chunkY0 + iy * voxelRes

					for iz = 1, sizeZ do
						local h = rowH[iz]
						local mat = rowMat[iz]

						if topY <= h then
							-- Fully solid terrain
							matZ[iz] = mat
							occZ[iz] = 1.0
						elseif botY < h and h < topY then
							-- Terrain surface boundary
							local occ = math.clamp((h - botY) / voxelRes, 0.05, 1.0)
							if h >= TerrainConfig.waterLevel then
								matZ[iz] = mat
								occZ[iz] = occ
							else
								matZ[iz] = if occ >= 0.5 then mat else Enum.Material.Water
								occZ[iz] = 1.0
							end
						else
							-- Above terrain surface
							if h < TerrainConfig.waterLevel then
								if topY <= TerrainConfig.waterLevel then
									-- Fully submerged water
									matZ[iz] = Enum.Material.Water
									occZ[iz] = 1.0
								elseif botY < TerrainConfig.waterLevel then
									-- Water surface boundary at Y = -2
									matZ[iz] = Enum.Material.Water
									occZ[iz] = math.clamp((TerrainConfig.waterLevel - botY) / voxelRes, 0.05, 1.0)
								else
									-- Air
									matZ[iz] = Enum.Material.Air
									occZ[iz] = 0.0
								end
							else
								-- Air
								matZ[iz] = Enum.Material.Air
								occZ[iz] = 0.0
							end
						end
					end
				end
			end

			-- Write chunk voxels to Workspace.Terrain
			local regionMin = Vector3.new(chunkX0, chunkY0, chunkZ0)
			local regionMax = Vector3.new(chunkX1, chunkY1, chunkZ1)
			local region = Region3.new(regionMin, regionMax)

			terrain:WriteVoxels(region, voxelRes, materials, occupancies)

			-- Yield periodically and log progress
			if chunkIndex % 25 == 0 or chunkIndex == totalChunks then
				local progressPct = math.floor((chunkIndex / totalChunks) * 100)
				print(string.format("[TerrainGen] Generating terrain... %d%% (chunk %d/%d)", progressPct, chunkIndex, totalChunks))
				task.wait()
			end
		end
	end

	-- 5. Complete Undo Recording
	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end

	local elapsed = os.clock() - startTime
	print(string.format("[TerrainGen] Done: %d voxels written in %.1fs.", totalVoxelsWritten, elapsed))

	-- 6. Verification Pass
	local passed, warnings = runVerificationPass()
	if warnings == 0 then
		print(string.format("[TerrainGen] Verification complete: %d checks passed, 0 warnings. Corridor slopes all within limits. Key heights verified.", passed))
	else
		warn(string.format("[TerrainGen] Verification completed with %d warnings (%d checks passed).", warnings, passed))
	end
end

return TerrainGen

