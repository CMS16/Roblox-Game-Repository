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
	waterLevel = -2, -- water surface elevation in studs
	riverBedNormal = -6, -- standard river bed elevation in studs

	-- Measured physical voxel grid shift (real voxel boundaries sit at 4k+2)
	-- Compensates for +2.0 stud rendered surface offset without changing design coordinates.
	-- Measured horizontal deltas: river water center (+0.1) and road center (0.0) are < 0.75 studs.
	gridShift = {
		x = 0.0,
		y = 2.0,
		z = 0.0,
	},

	-- Log crossing ford shallow zone near (-520, -90)
	-- Bed is kept at -6.0. Water level is -4.0 in this zone (depth 2.0 studs <= 2.0).
	-- Voxel [-8, -4] holds Water (occ 0.5); voxel [-12, -8] holds solid Mud (occ 1.0).
	ford = {
		centerX = -520,
		centerZ = -90,
		halfWidthX = 15.0,
		maxRiverDist = 24.0,
		waterLevel = -4.0,
	},

	-- River channel and two-stage bank profile
	river = {
		waterLevel = -2.0, -- standard water level
		bedY = -6.0, -- standard river bed elevation
		bedWidth = 11.0, -- half-width of flat river bed
		stage1Dist = 13.0, -- transition distance to just above waterline
		stage1Y = -1.0, -- elevation just above waterline (-2.0)
		maxValleySlope = 20.0, -- maximum slope degrees in open valley
		maxSkirtSlope = 35.0, -- maximum slope degrees in mountain skirts
		maxBankWidth = 160.0, -- maximum horizontal bank width clamp
		skirtTaperDist = 250.0, -- distance to taper outer skirts near river mouth passes
		skirtTaperMinY = 25.0, -- minimum skirt elevation at map boundary river passes
	},

	-- Open Forest Relief Parameters (Task 2)
	relief = {
		rollingHillsAmplitude = 18, -- studs (configurable range 12 to 25)
		rollingHillsWavelength = 280, -- studs (configurable range 200 to 350)
		knolls = {
			{ name = "NorthKnoll", x = -350, z = -320, height = 16, radius = 90 },
			{ name = "SouthKnoll", x = 300, z = 280, height = 20, radius = 110 },
			{ name = "WestMeadowKnoll", x = -850, z = 150, height = 18, radius = 100 },
			{ name = "EastRidgeKnoll", x = 550, z = -250, height = 22, radius = 95 },
		},
		gully = {
			depth = 4.5,
			width = 14,
			waypoints = {
				{ x = 250, z = -450 },
				{ x = 200, z = -320 },
				{ x = 160, z = -200 },
				{ x = 100, z = -100 },
			},
		},
	},

	-- Muted Material Colors Palette (Task 3)
	materialColors = {
		LeafyGrass = Color3.fromRGB(86, 112, 84),
		Grass = Color3.fromRGB(92, 116, 82),
		Ground = Color3.fromRGB(104, 90, 74),
		Mud = Color3.fromRGB(74, 62, 52),
		Rock = Color3.fromRGB(98, 100, 104),
		Slate = Color3.fromRGB(74, 78, 86),
	},

	-- Water Visual Properties (Task 3)
	waterProperties = {
		Color = Color3.fromRGB(58, 88, 110),
		Transparency = 0.75,
		Reflectance = 0.15,
		WaveSize = 0.1,
		WaveSpeed = 8,
	},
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
	{ x = -520, z = -90, y = -6.0 }, -- Log crossing shallows (bed at -6.0)
	{ x = -380, z = -20, y = 0 },
	{ x = -120, z = 30, y = 0 },
	{ x = -80, z = 50, y = 0 }, -- Village NW edge
}

local ROAD_CORRIDOR: { Waypoint } = {
	{ x = -620, z = -420, y = 38 }, -- Blackpine Halt
	{ x = -300, z = -420, y = 30 },
	{ x = -250, z = -250, y = 16 },
	{ x = -250, z = -125, y = 3 }, -- North bridge abutment
	{ x = -250, z = -95, y = 3 }, -- South bridge abutment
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
	{ x = -1500, z = -70 },
	{ x = -1400, z = -70 },
	{ x = -520, z = -90 }, -- Log crossing
	{ x = -250, z = -110 }, -- Road bridge crossing
	{ x = 100, z = -100 },
	{ x = 600, z = -150 },
	{ x = 1400, z = -110 },
	{ x = 1500, z = -110 },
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
local function distToPolyline(px: number, pz: number, waypoints: { any }): (number, number)
	local minDist = math.huge
	local bestTargetY = 0
	for i = 1, #waypoints - 1 do
		local a = waypoints[i]
		local b = waypoints[i + 1]
		local ay = if a.y then a.y else (if a[3] then a[3] else 0)
		local by = if b.y then b.y else (if b[3] then b[3] else 0)
		local ax = if a.x then a.x else a[1]
		local az = if a.z then a.z else a[2]
		local bx = if b.x then b.x else b[1]
		local bz = if b.z then b.z else b[2]
		local d, t = distToSegment(px, pz, ax, az, bx, bz)
		if d < minDist then
			minDist = d
			bestTargetY = ay + t * (by - ay)
		end
	end
	return minDist, bestTargetY
end

-- Exported Corridor & River polyline definitions
TerrainGen.Corridors = {
	Rail = RAIL_CORRIDOR,
	Trail = TRAIL_CORRIDOR,
	Road = ROAD_CORRIDOR,
	EastRoad = EAST_ROAD_CORRIDOR,
}
TerrainGen.RiverPoints = RIVER_POINTS

--[[
	Returns distance from world coordinate (x, z) to the canonical river centerline polyline.
--]]
function TerrainGen.GetRiverDistance(x: number, z: number): number
	local d, _ = distToPolyline(x, z, RIVER_POINTS)
	return d
end

--[[
	Returns (minDist, corridorType) for the nearest corridor to world coordinate (x, z).
	corridorType is one of "Rail", "Road", "EastRoad", "Trail".
--]]
function TerrainGen.GetNearestCorridor(x: number, z: number): (number, string)
	local railD, _ = distToPolyline(x, z, RAIL_CORRIDOR)
	local trailD, _ = distToPolyline(x, z, TRAIL_CORRIDOR)
	local roadD, _ = distToPolyline(x, z, ROAD_CORRIDOR)
	local erD, _ = distToPolyline(x, z, EAST_ROAD_CORRIDOR)

	local minD = railD
	local cType = "Rail"
	if roadD < minD then
		minD = roadD
		cType = "Road"
	end
	if erD < minD then
		minD = erD
		cType = "EastRoad"
	end
	if trailD < minD then
		minD = trailD
		cType = "Trail"
	end
	return minD, cType
end

-- Canonical key landmarks for playable distance evaluation
local PLAYABLE_POIS = {
	{ name = "Village", x = 0, z = 60 },
	{ name = "Halt", x = -620, z = -420 },
	{ name = "Station", x = 760, z = 40 },
	{ name = "Bridge", x = -250, z = -110 },
	{ name = "LogCrossing", x = -520, z = -90 },
}
TerrainGen.POIs = PLAYABLE_POIS

--[[
	Returns distance from world coordinate (x, z) to the nearest playable line
	(corridors: Rail, Trail, Road, East Road; or POIs: Village, Halt, Station, Bridge, Log Crossing).
--]]
function TerrainGen.GetDistanceToPlayable(x: number, z: number): number
	local corridorD, _ = TerrainGen.GetNearestCorridor(x, z)
	local minD = corridorD
	for _, poi in ipairs(PLAYABLE_POIS) do
		local dx = x - poi.x
		local dz = z - poi.z
		local d = math.sqrt(dx * dx + dz * dz)
		if d < minD then
			minD = d
		end
	end
	return minD
end

-- Deterministic rolling hills relief noise (wavelength 200-350 studs, amplitude 12-25 studs)
local function getRollingHillsNoise(x: number, z: number): number
	local freq = 1 / TerrainConfig.relief.rollingHillsWavelength
	local amp = TerrainConfig.relief.rollingHillsAmplitude
	local n1 = math.noise(x * freq + 2026.1019, z * freq, 12.34) * (amp * 0.67)
	local n2 = math.noise(x * (freq * 1.6) + 78.9, z * (freq * 1.6) + 45.6, 90.12) * (amp * 0.33)
	return n1 + n2
end

--[[
	Evaluates water surface elevation at world coordinates (x, z).
	Pure mathematical function returning normal water level (-2.0),
	except in the ford zone (|x + 520| <= 15 and riverDist <= 24) where it returns -4.0.
--]]
local function getWaterLevel(x: number, z: number): number
	local ford = TerrainConfig.ford
	local riverDist, _ = distToPolyline(x, z, RIVER_POINTS)
	if math.abs(x - ford.centerX) <= ford.halfWidthX and riverDist <= ford.maxRiverDist then
		return ford.waterLevel
	end
	return TerrainConfig.waterLevel
end

TerrainGen.GetWaterLevel = getWaterLevel

--[[
	Evaluates the canonical Chapter 2 heightfield elevation at world coordinate (x, z).
--]]
local function getHeight(x: number, z: number): number
	-- 1. Base terrain & Skirt (playable core ~1800x1400: X in [-900, 900], Z in [-700, 700])
	local dx = math.max(0, math.abs(x) - 850) / (1500 - 850)
	local dz = math.max(0, math.abs(z) - 650) / (1200 - 650)
	local skirtT = math.max(dx, dz)
	local skirtHeight = 220 * (skirtT ^ 2.2)

	-- Taper outer skirt near river pass (eliminates sheer slot canyons at map ends)
	local riverDist, _ = distToPolyline(x, z, RIVER_POINTS)
	if riverDist < TerrainConfig.river.skirtTaperDist and skirtT > 0 then
		local taper = smoothstep(0, TerrainConfig.river.skirtTaperDist, riverDist)
		local passMinY = TerrainConfig.river.skirtTaperMinY
		skirtHeight = lerp(passMinY * (skirtT ^ 1.5), skirtHeight, taper)
	end

	-- Rolling hills relief (fades out at skirts)
	local relief = getRollingHillsNoise(x, z)
	relief *= (1 - math.min(1, skirtT))

	-- Scale relief to 0 on flat zones (Village plateau, Halt terrace, Station plateau)
	local vDist = math.sqrt(x ^ 2 + (z - 60) ^ 2)
	local vMask = smoothstep(180, 300, vDist)

	local hx = math.max(0, math.abs(x - (-620)) - 45)
	local hz = math.max(0, math.abs(z - (-420)) - 25)
	local hMask = smoothstep(10, 50, math.sqrt(hx ^ 2 + hz ^ 2))

	local sx = math.max(0, math.abs(x - 760) - 70)
	local sz = math.max(0, math.abs(z - 40) - 70)
	local sMask = smoothstep(15, 60, math.sqrt(sx ^ 2 + sz ^ 2))

	local flatMask = math.min(vMask, hMask, sMask)
	relief *= flatMask

	-- Scale relief to 0 along corridors so slope limits strictly hold
	local railDist, railY = distToPolyline(x, z, RAIL_CORRIDOR)
	local trailDist, trailY = distToPolyline(x, z, TRAIL_CORRIDOR)
	local roadDist, roadY = distToPolyline(x, z, ROAD_CORRIDOR)
	local erDist, erY = distToPolyline(x, z, EAST_ROAD_CORRIDOR)

	local corridorMask = math.min(
		smoothstep(7, 35, railDist),
		smoothstep(2.5, 18, trailDist),
		smoothstep(7, 35, roadDist),
		smoothstep(7, 35, erDist)
	)
	relief *= corridorMask

	-- Fade relief near river channel so river banks stay strictly controlled
	local riverBankFade = smoothstep(14, 45, riverDist)
	relief *= riverBankFade

	-- Valley floor along river is maintained at >= 1.5 studs so water never overflows into low terrain
	local valleyFloor = math.max(1.5, 1.5 + relief) * (1 - riverBankFade) + (relief * riverBankFade)
	local baseY = valleyFloor * (1 - math.min(1, skirtT)) + skirtHeight
	baseY = math.max(baseY, 1.5 * (1 - riverBankFade) * (1 - math.min(1, skirtT)))

	-- Knolls (isolated rounded hills in open valley)
	for _, k in ipairs(TerrainConfig.relief.knolls) do
		local kd = math.sqrt((x - k.x) ^ 2 + (z - k.z) ^ 2)
		if kd < k.radius then
			local kw = (1 - smoothstep(0, k.radius, kd)) ^ 2
			baseY += k.height * kw * corridorMask
		end
	end

	-- Shallow Gully System draining from north woods into river at (100, -100)
	local gullyDist, _ = distToPolyline(x, z, TerrainConfig.relief.gully.waypoints)
	if gullyDist < TerrainConfig.relief.gully.width + 4 then
		local gw = 1 - smoothstep(TerrainConfig.relief.gully.width * 0.3, TerrainConfig.relief.gully.width + 4, gullyDist)
		local distToMouth = math.sqrt((x - 100) ^ 2 + (z - (-100)) ^ 2)
		local mouthFade = smoothstep(10, 60, distToMouth)
		baseY -= TerrainConfig.relief.gully.depth * gw * mouthFade
	end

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
	if vDist < 340 then
		local vW = 1 - smoothstep(220, 340, vDist)
		baseY = lerp(baseY, 0, vW)
	end

	-- Blackpine Halt Terrace: center (-620, -420), 90x50 at Y=38, blend 40
	local hDist = math.sqrt(hx ^ 2 + hz ^ 2)
	if hDist < 40 then
		local hW = 1 - smoothstep(0, 40, hDist)
		baseY = lerp(baseY, 38, hW)
	end

	-- Station Plateau: center (760, 40), 140x140 at Y=55, blend 40
	local sDist = math.sqrt(sx ^ 2 + sz ^ 2)
	if sDist < 40 then
		local sW = 1 - smoothstep(0, 40, sDist)
		baseY = lerp(baseY, 55, sW)
	end

	-- 4. River Channel & Two-Stage Reshaping (Task 5)
	local rCfg = TerrainConfig.river
	if riverDist <= rCfg.stage1Dist then
		-- Stage (a): Bed to just above waterline (-1.0)
		local bedY = rCfg.bedY
		if riverDist <= rCfg.bedWidth then
			baseY = bedY
		else
			local w = smoothstep(rCfg.bedWidth, rCfg.stage1Dist, riverDist)
			baseY = lerp(bedY, rCfg.stage1Y, w)
		end
	else
		-- Stage (b): Slope-limited rise to surrounding ground
		local surroundingY = baseY
		if surroundingY > rCfg.stage1Y then
			local deltaY = surroundingY - rCfg.stage1Y
			local isSkirt = (skirtT > 0.05)
			local maxSlopeDeg = if isSkirt then rCfg.maxSkirtSlope else rCfg.maxValleySlope
			local targetTan = math.tan(math.rad(maxSlopeDeg))
			local neededWidth = (deltaY / targetTan) * 1.5
			local bankWidth = math.clamp(neededWidth, 12, rCfg.maxBankWidth)

			local bankEndDist = rCfg.stage1Dist + bankWidth
			if riverDist < bankEndDist then
				local w = smoothstep(rCfg.stage1Dist, bankEndDist, riverDist)
				baseY = lerp(rCfg.stage1Y, surroundingY, w)
			end
		end
	end

	-- 5. Corridors: inside the river channel (riverDist < 24), NO corridor blend applies
	if riverDist >= 24 then
		-- Rail Corridor: width 14 (half-width 7), blend margin 11
		if railDist < 18 then
			local w = 1 - smoothstep(7, 18, railDist)
			baseY = lerp(baseY, railY, w)
		end

		-- Road Corridor: width 14 (half-width 7), blend margin 11
		if roadDist < 18 then
			local w = 1 - smoothstep(7, 18, roadDist)
			baseY = lerp(baseY, roadY, w)
		end

		-- East Road Corridor: width 14 (half-width 7), blend margin 11
		if erDist < 18 then
			local w = 1 - smoothstep(7, 18, erDist)
			baseY = lerp(baseY, erY, w)
		end

		-- Trail Corridor: width 5 (half-width 2.5), blend margin 5.5
		if trailDist < 8 then
			local w = 1 - smoothstep(2.5, 8, trailDist)
			baseY = lerp(baseY, trailY, w)
		end
	end

	-- Clamping to canonical bounds guarantees elevation is strictly within [-40, 220]
	return math.clamp(baseY, TerrainConfig.bounds.minY, TerrainConfig.bounds.maxY)
end

TerrainGen.GetHeight = getHeight

--[[
	Determines the surface material based on position, height, and slope.
	Pure mathematical function of (x, z) with optional precomputed height h.
--]]
local function getMaterial(x: number, z: number, h: number?): Enum.Material
	local currentH = if h ~= nil then h else getHeight(x, z)

	-- Finite difference slope calculation
	local dhdx = (getHeight(x + 2, z) - getHeight(x - 2, z)) / 4
	local dhdz = (getHeight(x, z + 2) - getHeight(x, z - 2)) / 4
	local slopeGrad = math.sqrt(dhdx * dhdx + dhdz * dhdz)
	local slopeDeg = math.deg(math.atan(slopeGrad))

	-- Task 3: Rock outcrops on slopes over 30 degrees, Slate on steep cliffs > 50 degrees
	if slopeDeg > 50 then
		return Enum.Material.Slate
	elseif slopeDeg > 30 then
		return Enum.Material.Rock
	end

	-- River bed and muddy banks (Mud near water, blends to LeafyGrass on gentle banks)
	local riverDist, _ = distToPolyline(x, z, RIVER_POINTS)
	if riverDist <= 16 and currentH < 2.0 then
		return Enum.Material.Mud
	end

	-- Shallow gully channel bed (Mud and trodden soil)
	local gullyDist, _ = distToPolyline(x, z, TerrainConfig.relief.gully.waypoints)
	if gullyDist <= 6 then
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

	-- Task 3: Subtle ground variation in open forest (patches of Ground and Mud)
	local patchNoise = math.noise(x * 0.03 + 100, z * 0.03 + 200, 45.67)
	if patchNoise > 0.45 then
		return Enum.Material.Ground
	elseif patchNoise < -0.52 then
		return Enum.Material.Mud
	end

	-- Default forest ground cover
	return Enum.Material.LeafyGrass
end

TerrainGen.GetMaterial = getMaterial

--[[
	Collects sample points across the canonical terrain bounding volume:
	- Coarse grid every 40 studs across [-1500, 1500] x [-1200, 1200] (including exact corners and edges)
	- Named spec locations: Halt, Village, Station, Bridge, Crossing, Ridge, Hamlet
	- Knolls, gully waypoints, river points, and corridor waypoints
--]]
type DryRunPoint = { x: number, z: number, label: string }

local function collectDryRunPoints(): { DryRunPoint }
	local points: { DryRunPoint } = {}

	-- 1. Full bounds coarse grid (every 40 studs, covering corners and edges)
	local minX = TerrainConfig.bounds.minX
	local maxX = TerrainConfig.bounds.maxX
	local minZ = TerrainConfig.bounds.minZ
	local maxZ = TerrainConfig.bounds.maxZ

	for x = minX, maxX, 40 do
		for z = minZ, maxZ, 40 do
			table.insert(points, { x = x, z = z, label = string.format("Grid (%.0f, %.0f)", x, z) })
		end
	end

	-- 2. Spec locations
	local specLocations: { { name: string, x: number, z: number } } = {
		{ name = "Blackpine Halt", x = -620, z = -420 },
		{ name = "Village Centre", x = 0, z = 60 },
		{ name = "Station Plateau", x = 760, z = 40 },
		{ name = "Road Bridge", x = -250, z = -110 },
		{ name = "Log Crossing", x = -520, z = -90 },
		{ name = "NW Ridge", x = -1300, z = -900 },
		{ name = "Hamlet", x = -1100, z = 700 },
	}
	for _, loc in ipairs(specLocations) do
		table.insert(points, { x = loc.x, z = loc.z, label = loc.name })
	end

	-- 3. Knolls
	for _, k in ipairs(TerrainConfig.relief.knolls) do
		table.insert(points, { x = k.x, z = k.z, label = "Knoll: " .. k.name })
	end

	-- 4. Gully waypoints
	for i, pt in ipairs(TerrainConfig.relief.gully.waypoints) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("Gully pt %d", i) })
	end

	-- 5. River centerline points
	for i, pt in ipairs(RIVER_POINTS) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("River pt %d", i) })
	end

	-- 6. Corridor waypoints
	for i, pt in ipairs(RAIL_CORRIDOR) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("Rail pt %d", i) })
	end
	for i, pt in ipairs(ROAD_CORRIDOR) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("Road pt %d", i) })
	end
	for i, pt in ipairs(EAST_ROAD_CORRIDOR) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("East Road pt %d", i) })
	end
	for i, pt in ipairs(TRAIL_CORRIDOR) do
		table.insert(points, { x = pt.x, z = pt.z, label = string.format("Trail pt %d", i) })
	end

	return points
end

--[[
	Executes a safety dry run evaluating getHeight and getMaterial on all collected points.
	Validates that:
	- No errors are thrown
	- Height is a valid number, not NaN, and within [-40, 220]
	- Material returns a valid Enum.Material
	Returns: (passed: boolean, totalSamples: number, errorCount: number, firstInput: string?, firstErr: string?, firstStack: string?)
--]]
local function runDryRun(): (boolean, number, number, string?, string?, string?)
	local points = collectDryRunPoints()
	local totalSamples = #points
	local errorCount = 0
	local firstInput: string? = nil
	local firstErr: string? = nil
	local firstStack: string? = nil

	for _, pt in ipairs(points) do
		local x = pt.x
		local z = pt.z
		local label = pt.label

		local hVal: number? = nil
		local hOk, hErr = xpcall(function()
			local h = getHeight(x, z)
			if typeof(h) ~= "number" then
				error(string.format("returned non-number type '%s'", typeof(h)))
			end
			if h ~= h then
				error("returned NaN")
			end
			if h < TerrainConfig.bounds.minY or h > TerrainConfig.bounds.maxY then
				error(string.format("elevation %.2f outside allowed range [%.1f, %.1f]",
					h, TerrainConfig.bounds.minY, TerrainConfig.bounds.maxY))
			end
			hVal = h
		end, debug.traceback)

		if not hOk then
			errorCount += 1
			if firstErr == nil then
				firstInput = string.format("%s at (%.1f, %.1f)", label, x, z)
				firstErr = tostring(hErr)
				firstStack = debug.traceback()
			end
			warn(string.format("[TerrainGen] Dry run sample failure at %s (%.1f, %.1f):\n%s",
				label, x, z, tostring(hErr)))
		else
			local matOk, matErr = xpcall(function()
				local mat = getMaterial(x, z, hVal)
				if mat == nil or typeof(mat) ~= "EnumItem" then
					error(string.format("returned invalid material: %s", tostring(mat)))
				end
			end, debug.traceback)

			if not matOk then
				errorCount += 1
				if firstErr == nil then
					firstInput = string.format("%s at (%.1f, %.1f)", label, x, z)
					firstErr = tostring(matErr)
					firstStack = debug.traceback()
				end
				warn(string.format("[TerrainGen] Dry run sample failure at %s (%.1f, %.1f):\n%s",
					label, x, z, tostring(matErr)))
			end
		end
	end

	local success = (errorCount == 0)
	return success, totalSamples, errorCount, firstInput, firstErr, firstStack
end

--[[
	Public dry run self-test callable from Studio Command Bar:
		require(game.ServerScriptService.tools.TerrainGen).SelfTest()
	Verifies getHeight and getMaterial across all sample points without clearing or modifying any terrain.
--]]
function TerrainGen.SelfTest(): boolean
	print("[TerrainGen] Running SelfTest (mathematical dry run)...")
	local success, totalSamples, errorCount = runDryRun()
	if success then
		print(string.format("[TerrainGen] SelfTest: PASS (%d samples checked, 0 errors)", totalSamples))
		return true
	else
		warn(string.format("[TerrainGen] SelfTest: FAIL (%d samples checked, %d errors)", totalSamples, errorCount))
		return false
	end
end

--[[
	Shared voxel construction rule: converts 2D column heightfield (sizeX x sizeZ)
	into 3D materials and occupancies arrays across sizeY vertical voxel slices.
	Used identically by chunked generation and the calibration test harness.
	Applies vertical grid offset compensation (effH = h - shiftY, effWater = wLevel - shiftY)
	so that rendered collision surface aligns with design heights on a (4k+2) voxel grid.
--]]
local function buildVoxelArrays(
	sizeX: number,
	sizeY: number,
	sizeZ: number,
	chunkY0: number,
	voxelRes: number,
	columnH: { { number } },
	columnMat: { { Enum.Material } },
	waterLevelInput: number | { { number } }
): ({ { { Enum.Material } } }, { { { number } } })
	local shiftY = TerrainConfig.gridShift.y
	local isWaterTable = typeof(waterLevelInput) == "table"

	local materials = table.create(sizeX)
	local occupancies = table.create(sizeX)

	for ix = 1, sizeX do
		local matY = table.create(sizeY)
		local occY = table.create(sizeY)
		materials[ix] = matY
		occupancies[ix] = occY

		local rowH = columnH[ix]
		local rowMat = columnMat[ix]
		local rowWater = if isWaterTable then (waterLevelInput :: { { number } })[ix] else nil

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
				local wLevel = if rowWater then rowWater[iz] else (waterLevelInput :: number)

				-- Offset compensation: effective heights in voxel space
				local effH = h - shiftY
				local effWater = wLevel - shiftY

				if topY <= effH then
					-- Fully solid terrain
					matZ[iz] = mat
					occZ[iz] = 1.0
				elseif botY < effH and effH < topY then
					-- Terrain surface boundary
					local occ = math.clamp((effH - botY) / voxelRes, 0.05, 1.0)
					matZ[iz] = mat
					occZ[iz] = occ
				else
					-- Above terrain surface
					if effH < effWater and botY < effWater then
						if topY <= effWater then
							-- Fully submerged water
							matZ[iz] = Enum.Material.Water
							occZ[iz] = 1.0
						else
							-- Water surface boundary at effWater
							matZ[iz] = Enum.Material.Water
							occZ[iz] = math.clamp((effWater - botY) / voxelRes, 0.05, 1.0)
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

	return materials, occupancies
end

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
	Applies the muted material colour palette and water visual properties to Workspace.Terrain.
--]]
local function applyTerrainStyling()
	local terrain = Workspace.Terrain
	local colors = TerrainConfig.materialColors
	terrain:SetMaterialColor(Enum.Material.LeafyGrass, colors.LeafyGrass)
	terrain:SetMaterialColor(Enum.Material.Grass, colors.Grass)
	terrain:SetMaterialColor(Enum.Material.Ground, colors.Ground)
	terrain:SetMaterialColor(Enum.Material.Mud, colors.Mud)
	terrain:SetMaterialColor(Enum.Material.Rock, colors.Rock)
	terrain:SetMaterialColor(Enum.Material.Slate, colors.Slate)

	local water = TerrainConfig.waterProperties
	terrain.WaterColor = water.Color
	terrain.WaterTransparency = water.Transparency
	terrain.WaterReflectance = water.Reflectance
	terrain.WaterWaveSize = water.WaveSize
	terrain.WaterWaveSpeed = water.WaveSpeed

	print("[TerrainGen] Applied muted terrain material colours and water properties.")
end

--[[
	Samples the physical terrain surface via raycasting, falling back to analytical height.
--]]
local function sampleSurfaceHeight(x: number, z: number, ignoreWater: boolean): (number, Enum.Material?)
	local rayOrigin = Vector3.new(x, 230, z)
	local rayDir = Vector3.new(0, -280, 0)
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { Workspace.Terrain }
	rayParams.IgnoreWater = ignoreWater

	local hit = Workspace:Raycast(rayOrigin, rayDir, rayParams)
	if hit then
		return hit.Position.Y, hit.Material
	end
	return getHeight(x, z), nil
end

--[[
	Task 1: Verification pass for river continuity, width measurements, and wadeable log crossing.
--]]
local function verifyRiver(): (number, number)
	print("[TerrainGen] Running river verification pass...")
	local totalSamples = 0
	local gapCount = 0
	local widthWarnCount = 0

	-- Sample centerline every 20 studs along entire polyline
	local samples: { { x: number, z: number, nx: number, nz: number } } = {}
	for i = 1, #RIVER_POINTS - 1 do
		local a = RIVER_POINTS[i]
		local b = RIVER_POINTS[i + 1]
		local segLen = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
		local steps = math.max(1, math.ceil(segLen / 20))
		for s = 0, steps - 1 do
			local t = s / steps
			local sx = a.x + t * (b.x - a.x)
			local sz = a.z + t * (b.z - a.z)
			local tx = (b.x - a.x) / segLen
			local tz = (b.z - a.z) / segLen
			table.insert(samples, { x = sx, z = sz, nx = -tz, nz = tx })
		end
	end
	local lastPt = RIVER_POINTS[#RIVER_POINTS]
	table.insert(samples, { x = lastPt.x, z = lastPt.z, nx = 0, nz = 1 })

	for _, s in ipairs(samples) do
		totalSamples += 1
		local h, mat = sampleSurfaceHeight(s.x, s.z, false)
		local targetWaterY = getWaterLevel(s.x, s.z)
		if mat ~= Enum.Material.Water and h >= targetWaterY then
			gapCount += 1
			warn(string.format("[TerrainGen] River gap at (%.1f, %.1f): no water detected (height=%.2f, mat=%s)",
				s.x, s.z, h, if mat then mat.Name else "nil"))
		end

		-- Measure river width along normal vector across channel
		local wPos = 0
		while wPos < 35 do
			local _, stepMat = sampleSurfaceHeight(s.x + (wPos + 1) * s.nx, s.z + (wPos + 1) * s.nz, false)
			if stepMat == Enum.Material.Water then
				wPos += 1
			else
				break
			end
		end

		local wNeg = 0
		while wNeg < 35 do
			local _, stepMat = sampleSurfaceHeight(s.x - (wNeg + 1) * s.nx, s.z - (wNeg + 1) * s.nz, false)
			if stepMat == Enum.Material.Water then
				wNeg += 1
			else
				break
			end
		end

		local width = wPos + wNeg
		if math.abs(s.x) < 1470 then
			if width < 18 or width > 32 then
				widthWarnCount += 1
				warn(string.format("[TerrainGen] River width abnormal at (%.1f, %.1f): %.1f studs (expected 18 to 32)",
					s.x, s.z, width))
			end
		end
	end

	-- Log crossing wade depth check (expected <= 2.0)
	local waterY, _ = sampleSurfaceHeight(-520, -90, false)
	local bedY, _ = sampleSurfaceHeight(-520, -90, true)
	local wadeDepth = waterY - bedY
	if wadeDepth <= 2.0 and wadeDepth >= 0 then
		print(string.format("[TerrainGen] [PASS] Log Crossing (-520, -90): Water Y=%.2f, Bed Y=%.2f, Wade Depth=%.2f studs (expected <= 2.0)",
			waterY, bedY, wadeDepth))
	else
		warn(string.format("[TerrainGen] [WARN] Log Crossing wade depth violation: Water Y=%.2f, Bed Y=%.2f, Depth=%.2f studs (expected <= 2.0)",
			waterY, bedY, wadeDepth))
	end

	-- River banks slope verification (sample both banks every 40 studs along RIVER_POINTS)
	local maxBankSlope = 0.0
	local bankSlopeWarnCount = 0
	for i = 1, #RIVER_POINTS - 1 do
		local a = RIVER_POINTS[i]
		local b = RIVER_POINTS[i + 1]
		local segLen = math.sqrt((b.x - a.x) ^ 2 + (b.z - a.z) ^ 2)
		local steps = math.max(1, math.ceil(segLen / 40))
		local tx = (b.x - a.x) / segLen
		local tz = (b.z - a.z) / segLen
		local nx = -tz
		local nz = tx

		for s = 0, steps - 1 do
			local t = s / steps
			local px = a.x + t * (b.x - a.x)
			local pz = a.z + t * (b.z - a.z)

			for _, side in ipairs({ 1.0, -1.0 }) do
				local p1x = px + 13.0 * nx * side
				local p1z = pz + 13.0 * nz * side
				local p2x = px + 28.0 * nx * side
				local p2z = pz + 28.0 * nz * side

				local h1, _ = sampleSurfaceHeight(p1x, p1z, true)
				local h2, _ = sampleSurfaceHeight(p2x, p2z, true)
				local slopeDeg = math.deg(math.atan2(math.abs(h2 - h1), 15.0))
				if slopeDeg > maxBankSlope then
					maxBankSlope = slopeDeg
				end

				if slopeDeg > 35.0 then
					bankSlopeWarnCount += 1
					warn(string.format("[TerrainGen] River bank slope violation at (%.1f, %.1f) side %.0f: %.1f deg (expected <= 35 deg)",
						px, pz, side, slopeDeg))
				end
			end
		end
	end

	if bankSlopeWarnCount == 0 then
		print(string.format("[TerrainGen] [PASS] River Banks: Sampled both banks every 40 studs, max slope = %.1f deg (expected <= 35 deg).", maxBankSlope))
	else
		warn(string.format("[TerrainGen] [WARN] River Banks: %d bank slope violations > 35 deg (max slope = %.1f deg).", bankSlopeWarnCount, maxBankSlope))
	end

	print(string.format("[TerrainGen] River verified: %d samples, %d gaps", totalSamples, gapCount))
	return gapCount, widthWarnCount, bankSlopeWarnCount
end

--[[
	Runs the verification pass over corridors, river crossing depth, and key landmarks.
--]]
local function runVerificationPass(): (number, number)
	print("[TerrainGen] Running full verification pass...")
	local passedChecks = 0
	local warningsCount = 0

	-- 1. Key Heights Verification
	local haltY, _ = sampleSurfaceHeight(-620, -420, true)
	if math.abs(haltY - 38) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Blackpine Halt (-620, -420): Y=%.2f (target 38)", haltY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Blackpine Halt height mismatch: Y=%.2f (target 38)", haltY))
	end

	local villageY, _ = sampleSurfaceHeight(0, 60, true)
	if math.abs(villageY - 0) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Village Centre (0, 60): Y=%.2f (target 0)", villageY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Village Centre height mismatch: Y=%.2f (target 0)", villageY))
	end

	local stationY, _ = sampleSurfaceHeight(760, 40, true)
	if math.abs(stationY - 55) <= 1.5 then
		passedChecks += 1
		print(string.format("[TerrainGen] [PASS] Station Plateau (760, 40): Y=%.2f (target 55)", stationY))
	else
		warningsCount += 1
		warn(string.format("[TerrainGen] [WARN] Station Plateau height mismatch: Y=%.2f (target 55)", stationY))
	end

	-- 2. River Verification (Task 1 & Task 6)
	local riverGaps, riverWidthWarns, bankSlopeWarns = verifyRiver()
	if riverGaps == 0 then
		passedChecks += 1
	else
		warningsCount += riverGaps
	end
	if riverWidthWarns > 0 then
		warningsCount += riverWidthWarns
	end
	if bankSlopeWarns == 0 then
		passedChecks += 1
	else
		warningsCount += bankSlopeWarns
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

			-- Road bridge deck crossing over river channel is at elevation Y = 3
			local function getCorridorSampleY(p: { x: number, z: number }): number
				if c.name == "Road" and math.abs(p.x - (-250)) <= 8 and p.z >= -125 and p.z <= -95 then
					return 3.0 -- road bridge deck
				end
				local h, _ = sampleSurfaceHeight(p.x, p.z, false)
				return h
			end

			local h1 = getCorridorSampleY(p1)
			local h2 = getCorridorSampleY(p2)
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
function TerrainGen.Generate(): boolean
	-- 1. Studio Edit Mode Guard
	if not RunService:IsStudio() or RunService:IsRunning() then
		error("TerrainGen can only be run in Studio edit mode.")
	end

	local startTime = os.clock()
	print(string.format("[TerrainGen] Initializing terrain generation with seed %d...", TerrainConfig.seed))

	-- 2. Pre-generation Dry Run Safety Guard (validates math BEFORE touching terrain)
	print("[TerrainGen] Running pre-generation dry run safety checks...")
	local dryRunPassed, sampleCount, errorCount, firstInput, firstErr, firstStack = runDryRun()
	if not dryRunPassed then
		warn(string.format("[TerrainGen] Dry run sample failure at %s:\n%s\nStack:\n%s",
			tostring(firstInput),
			tostring(firstErr),
			tostring(firstStack)))
		print("[TerrainGen] Dry run FAILED - terrain untouched")
		return false
	end
	print(string.format("[TerrainGen] Dry run PASSED (%d samples verified, 0 errors). Proceeding with generation.", sampleCount))

	-- 3. ChangeHistoryService Recording for Undo / Rollback support
	local recording = ChangeHistoryService:TryBeginRecording("Generate Chapter 2 Terrain")

	-- 4. Generation Phase wrapped in xpcall for atomic rollback on error
	local totalVoxelsWritten = 0
	local genSuccess, genErr = xpcall(function()
		-- Pre-clear bounding volume
		clearBounds()

		-- Apply muted material colors and water properties
		applyTerrainStyling()

		-- Chunked voxel generation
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

		print(string.format("[TerrainGen] Generating %d horizontal chunks (%dx%d studs each)...", totalChunks, chunkSize, chunkSize))

		for cx = 0, chunksX - 1 do
			local chunkX0 = minX + cx * chunkSize
			local chunkX1 = chunkX0 + chunkSize

			for cz = 0, chunksZ - 1 do
				chunkIndex += 1
				local chunkZ0 = minZ + cz * chunkSize
				local chunkZ1 = chunkZ0 + chunkSize

				-- Check if chunk intersects river footprint (center within 28 studs of river polyline)
				local chunkMidX = (chunkX0 + chunkX1) * 0.5
				local chunkMidZ = (chunkZ0 + chunkZ1) * 0.5
				local chunkRiverDist, _ = distToPolyline(chunkMidX, chunkMidZ, RIVER_POINTS)
				local isRiverChunk = (chunkRiverDist <= (chunkSize * 0.75 + 24))

				-- Pre-evaluate column heights and materials across the 30x30 chunk grid
				local sizeX = chunkSize / voxelRes
				local sizeZ = chunkSize / voxelRes

				local columnH: { { number } } = table.create(sizeX)
				local columnMat: { { Enum.Material } } = table.create(sizeX)
				local columnWater: { { number } } = table.create(sizeX)
				local chunkMaxH = minY

				local shiftX = TerrainConfig.gridShift.x
				local shiftZ = TerrainConfig.gridShift.z

				for ix = 1, sizeX do
					local rowH = table.create(sizeZ)
					local rowMat = table.create(sizeZ)
					local rowWater = table.create(sizeZ)
					columnH[ix] = rowH
					columnMat[ix] = rowMat
					columnWater[ix] = rowWater
					local cx = chunkX0 + (ix - 0.5) * voxelRes
					local sampleX = cx + shiftX

					for iz = 1, sizeZ do
						local cz = chunkZ0 + (iz - 0.5) * voxelRes
						local sampleZ = cz + shiftZ
						local h = getHeight(sampleX, sampleZ)
						local mat = getMaterial(sampleX, sampleZ, h)
						local wLevel = getWaterLevel(sampleX, sampleZ)
						rowH[iz] = h
						rowMat[iz] = mat
						rowWater[iz] = wLevel
						if h > chunkMaxH then
							chunkMaxH = h
						end
					end
				end

				-- Dynamic vertical slice: if chunk intersects river, ensure range includes water surface level (Y = -2)
				local chunkY0 = minY -- -40 (ensures solid ground all the way to base)
				local effectiveMaxH = if isRiverChunk then math.max(chunkMaxH, TerrainConfig.waterLevel + 4) else chunkMaxH
				local chunkY1 = math.min(TerrainConfig.bounds.maxY, math.ceil((effectiveMaxH + 4) / voxelRes) * voxelRes)
				chunkY1 = math.max(minY + voxelRes, chunkY1)

				local sizeY = (chunkY1 - chunkY0) / voxelRes
				local chunkVoxels = sizeX * sizeY * sizeZ
				totalVoxelsWritten += chunkVoxels

				-- Construct 3D voxel arrays using shared voxel construction rule
				local materials, occupancies = buildVoxelArrays(
					sizeX,
					sizeY,
					sizeZ,
					chunkY0,
					voxelRes,
					columnH,
					columnMat,
					columnWater
				)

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
	end, debug.traceback)

	if not genSuccess then
		local rolledBack = false
		if recording then
			ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Cancel)
			rolledBack = true
		end

		warn(string.format("[TerrainGen] Generation error occurred:\n%s", tostring(genErr)))
		if rolledBack then
			warn("[TerrainGen] Terrain generation rolled back via ChangeHistoryService:Cancel. Terrain restored to prior state.")
		else
			warn("[TerrainGen] Terrain generation failed and could not be rolled back (recording was nil).")
		end
		return false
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

	return true
end

--[[
	Pre-clears / restores the scratch calibration volume outside playable bounds:
	X: 1800..2200, Z: -200..200, Y: -40..100.
--]]
local function clearScratchArea()
	local terrain = Workspace.Terrain
	local center = Vector3.new(2000, 30, 0)
	local size = Vector3.new(400, 140, 400)
	terrain:FillBlock(CFrame.new(center), size, Enum.Material.Air)
	task.wait()
end

--[[
	Safe wrapper for WriteVoxels used by all Calibrate writes.
	Asserts min and max are integer multiples of voxelRes (4 studs) and array dimensions
	match the region (size / 4) before calling WriteVoxels, with a clear warn() message on failure.
--]]
local function safeWriteVoxels(
	terrain: Terrain,
	region: Region3,
	voxelRes: number,
	materials: { { { Enum.Material } } },
	occupancies: { { { number } } }
)
	local min = region.CFrame.Position - region.Size * 0.5
	local max = region.CFrame.Position + region.Size * 0.5

	local function isMultipleOf4(val: number): boolean
		local r = math.abs(val) % voxelRes
		return r < 0.001 or math.abs(r - voxelRes) < 0.001
	end

	local minOk = isMultipleOf4(min.X) and isMultipleOf4(min.Y) and isMultipleOf4(min.Z)
	local maxOk = isMultipleOf4(max.X) and isMultipleOf4(max.Y) and isMultipleOf4(max.Z)

	local expSizeX = math.round(region.Size.X / voxelRes)
	local expSizeY = math.round(region.Size.Y / voxelRes)
	local expSizeZ = math.round(region.Size.Z / voxelRes)

	local actualSizeX = #materials
	local actualSizeY = if actualSizeX > 0 and materials[1] then #materials[1] else 0
	local actualSizeZ = if actualSizeY > 0 and materials[1][1] then #materials[1][1] else 0

	local dimsMatch = (actualSizeX == expSizeX and actualSizeY == expSizeY and actualSizeZ == expSizeZ)

	if not (minOk and maxOk and dimsMatch) then
		warn(string.format(
			"[TerrainGen] safeWriteVoxels alignment or dimension mismatch!\n" ..
			"  Region Min: (%.2f, %.2f, %.2f) [Multiples of 4: %s]\n" ..
			"  Region Max: (%.2f, %.2f, %.2f) [Multiples of 4: %s]\n" ..
			"  Region Size: (%.2f, %.2f, %.2f)\n" ..
			"  Expected Dims (Size / %d): [%d, %d, %d]\n" ..
			"  Actual Array Dims: [%d, %d, %d]",
			min.X, min.Y, min.Z, tostring(minOk),
			max.X, max.Y, max.Z, tostring(maxOk),
			region.Size.X, region.Size.Y, region.Size.Z,
			voxelRes, expSizeX, expSizeY, expSizeZ,
			actualSizeX, actualSizeY, actualSizeZ
		))
		assert(minOk and maxOk, string.format("Region3 min (%.2f, %.2f, %.2f) and max (%.2f, %.2f, %.2f) must be multiples of 4",
			min.X, min.Y, min.Z, max.X, max.Y, max.Z))
		assert(dimsMatch, string.format("Array dimensions [%d, %d, %d] must match region size / 4 [%d, %d, %d]",
			actualSizeX, actualSizeY, actualSizeZ, expSizeX, expSizeY, expSizeZ))
	end

	terrain:WriteVoxels(region, voxelRes, materials, occupancies)
end

--[[
	Studio-only calibration test harness.
	Executes controlled voxel tests inside the scratch area (X: 1800..2200, Z: -200..200, Y: -40..100)
	using the identical voxel construction rule (buildVoxelArrays) as Generate().
	Always cleans up the scratch area when complete or on failure.
--]]
function TerrainGen.Calibrate(): boolean
	-- 1. Studio Edit Mode Guard
	if not RunService:IsStudio() or RunService:IsRunning() then
		error("TerrainGen can only be run in Studio edit mode.")
	end

	print("[TerrainGen] Starting calibration run in scratch area (X: 1800..2200, Z: -200..200, Y: -40..100)...")
	local terrain = Workspace.Terrain

	-- Pre-clear scratch area
	clearScratchArea()

	local ok, err = xpcall(function()
		local voxelRes = TerrainConfig.voxelResolution

		-- =========================================================================
		-- TEST A: Height Offset Calibration
		-- Flat 32x32 stud patches at target heights:
		-- -6, -5, -4, -3.8, -3, -2, -1, 0, 1, 2, 3, 4, 10, 38, 55
		-- Raycast down at each patch center (IgnoreWater = true).
		-- =========================================================================
		local testAHeights = { -6, -5, -4, -3.8, -3, -2, -1, 0, 1, 2, 3, 4, 10, 38, 55 }
		local testARows: { { target: number, measured: number?, delta: number?, cx: number, cz: number } } = {}

		local patchSize = 32

		for i, targetH in ipairs(testAHeights) do
			local col = (i - 1) % 5
			local row = math.floor((i - 1) / 5)
			local x0 = 1820 + col * 72 -- Multiple of 4 (72 = 18 * 4)
			local z0 = -160 + row * 80 -- Multiple of 4 (80 = 20 * 4)
			local x1 = x0 + patchSize
			local z1 = z0 + patchSize

			local chunkY0 = -40
			local effectiveMaxH = math.max(targetH, TerrainConfig.waterLevel + 4)
			local chunkY1 = math.min(100, math.ceil((effectiveMaxH + 4) / voxelRes) * voxelRes)
			chunkY1 = math.max(chunkY0 + voxelRes, chunkY1)

			local rawRegion = Region3.new(Vector3.new(x0, chunkY0, z0), Vector3.new(x1, chunkY1, z1))
			local region = rawRegion:ExpandToGrid(voxelRes)
			local sizeX = math.round(region.Size.X / voxelRes)
			local sizeY = math.round(region.Size.Y / voxelRes)
			local sizeZ = math.round(region.Size.Z / voxelRes)

			local colH: { { number } } = table.create(sizeX)
			local colMat: { { Enum.Material } } = table.create(sizeX)
			for ix = 1, sizeX do
				local rowH = table.create(sizeZ)
				local rowMat = table.create(sizeZ)
				colH[ix] = rowH
				colMat[ix] = rowMat
				for iz = 1, sizeZ do
					rowH[iz] = targetH
					rowMat[iz] = Enum.Material.Ground
				end
			end

			local mats, occs = buildVoxelArrays(sizeX, sizeY, sizeZ, chunkY0, voxelRes, colH, colMat, TerrainConfig.waterLevel)
			safeWriteVoxels(terrain, region, voxelRes, mats, occs)

			-- Raycast at patch center
			local cx = x0 + patchSize * 0.5
			local cz = z0 + patchSize * 0.5
			local rayOrigin = Vector3.new(cx, 120, cz)
			local rayDir = Vector3.new(0, -180, 0)
			local rayParams = RaycastParams.new()
			rayParams.FilterType = Enum.RaycastFilterType.Include
			rayParams.FilterDescendantsInstances = { terrain }
			rayParams.IgnoreWater = true

			local hit = Workspace:Raycast(rayOrigin, rayDir, rayParams)
			if hit then
				local measY = hit.Position.Y
				table.insert(testARows, { target = targetH, measured = measY, delta = measY - targetH, cx = cx, cz = cz })
			else
				table.insert(testARows, { target = targetH, measured = nil, delta = nil, cx = cx, cz = cz })
			end
		end

		-- =========================================================================
		-- TEST B: Shallow Water & Bed Voxel Calibration
		-- Patches with bed heights -6, -5, -4.5, -4, -3.8, -3
		-- Water written at waterLevel (-2.0) exactly as Generate does.
		-- Raycast with IgnoreWater = false (water surface) and IgnoreWater = true (bed).
		-- =========================================================================
		local testBHeights = { -6, -5, -4.5, -4, -3.8, -3 }
		local testBRows: { { bedTarget: number, waterPresent: boolean, waterSurfaceY: number?, bedY: number?, depth: number?, cx: number, cz: number } } = {}

		for i, bedH in ipairs(testBHeights) do
			local x0 = 1820 + (i - 1) * 60 -- Multiple of 4 (60 = 15 * 4)
			local z0 = 72 -- Multiple of 4 (72 = 18 * 4)
			local x1 = x0 + patchSize
			local z1 = z0 + patchSize

			local chunkY0 = -40
			local chunkY1 = 16

			local rawRegion = Region3.new(Vector3.new(x0, chunkY0, z0), Vector3.new(x1, chunkY1, z1))
			local region = rawRegion:ExpandToGrid(voxelRes)
			local sizeX = math.round(region.Size.X / voxelRes)
			local sizeY = math.round(region.Size.Y / voxelRes)
			local sizeZ = math.round(region.Size.Z / voxelRes)

			local colH: { { number } } = table.create(sizeX)
			local colMat: { { Enum.Material } } = table.create(sizeX)
			for ix = 1, sizeX do
				local rowH = table.create(sizeZ)
				local rowMat = table.create(sizeZ)
				colH[ix] = rowH
				colMat[ix] = rowMat
				for iz = 1, sizeZ do
					rowH[iz] = bedH
					rowMat[iz] = Enum.Material.Mud
				end
			end

			local mats, occs = buildVoxelArrays(sizeX, sizeY, sizeZ, chunkY0, voxelRes, colH, colMat, TerrainConfig.waterLevel)
			safeWriteVoxels(terrain, region, voxelRes, mats, occs)

			-- Raycast 1: Water surface (IgnoreWater = false)
			local cx = x0 + patchSize * 0.5
			local cz = z0 + patchSize * 0.5
			local rayParamsWater = RaycastParams.new()
			rayParamsWater.FilterType = Enum.RaycastFilterType.Include
			rayParamsWater.FilterDescendantsInstances = { terrain }
			rayParamsWater.IgnoreWater = false

			local hitWater = Workspace:Raycast(Vector3.new(cx, 40, cz), Vector3.new(0, -80, 0), rayParamsWater)
			local waterPresent = (hitWater ~= nil and hitWater.Material == Enum.Material.Water)
			local waterSurfaceY = if waterPresent and hitWater then hitWater.Position.Y else nil

			-- Raycast 2: Bed (IgnoreWater = true)
			local rayParamsBed = RaycastParams.new()
			rayParamsBed.FilterType = Enum.RaycastFilterType.Include
			rayParamsBed.FilterDescendantsInstances = { terrain }
			rayParamsBed.IgnoreWater = true

			local hitBed = Workspace:Raycast(Vector3.new(cx, 40, cz), Vector3.new(0, -80, 0), rayParamsBed)
			local bedY = if hitBed then hitBed.Position.Y else nil
			local depth = if (waterPresent and waterSurfaceY and bedY) then (waterSurfaceY - bedY) else nil

			table.insert(testBRows, {
				bedTarget = bedH,
				waterPresent = waterPresent,
				waterSurfaceY = waterSurfaceY,
				bedY = bedY,
				depth = depth,
				cx = cx,
				cz = cz,
			})
		end

		-- =========================================================================
		-- TEST C: Horizontal Edge Calibration
		-- One solid 32 by 32 stud block at height 20 with air around it.
		-- Raycast down along X in 0.5-stud steps through its edge; do same along Z.
		-- =========================================================================
		local regX0 = 1800
		local regZ0 = 136
		local regX1 = 1864 -- 64 studs (16 voxels)
		local regZ1 = 200 -- 64 studs (16 voxels)
		local chunkY0 = -40
		local chunkY1 = 32

		local rawRegion = Region3.new(Vector3.new(regX0, chunkY0, regZ0), Vector3.new(regX1, chunkY1, regZ1))
		local region = rawRegion:ExpandToGrid(voxelRes)
		local regSizeX = math.round(region.Size.X / voxelRes)
		local regSizeY = math.round(region.Size.Y / voxelRes)
		local regSizeZ = math.round(region.Size.Z / voxelRes)

		local blockX0 = 1816
		local blockX1 = 1848 -- 32 studs wide
		local blockZ0 = 152
		local blockZ1 = 184 -- 32 studs deep
		local blockHeight = 20.0

		local colH: { { number } } = table.create(regSizeX)
		local colMat: { { Enum.Material } } = table.create(regSizeX)
		for ix = 1, regSizeX do
			local rowH = table.create(regSizeZ)
			local rowMat = table.create(regSizeZ)
			colH[ix] = rowH
			colMat[ix] = rowMat
			local wx = regX0 + (ix - 0.5) * voxelRes
			for iz = 1, regSizeZ do
				local wz = regZ0 + (iz - 0.5) * voxelRes
				if wx >= blockX0 and wx < blockX1 and wz >= blockZ0 and wz < blockZ1 then
					rowH[iz] = blockHeight
					rowMat[iz] = Enum.Material.Ground
				else
					rowH[iz] = -40
					rowMat[iz] = Enum.Material.Air
				end
			end
		end

		local mats, occs = buildVoxelArrays(regSizeX, regSizeY, regSizeZ, chunkY0, voxelRes, colH, colMat, TerrainConfig.waterLevel)
		safeWriteVoxels(terrain, region, voxelRes, mats, occs)

		-- Scan along X through West edge (intended blockX0 = 1816.0)
		local measuredEdgeX: number? = nil
		local midZ = (blockZ0 + blockZ1) * 0.5 -- 168.0
		local rayParamsEdge = RaycastParams.new()
		rayParamsEdge.FilterType = Enum.RaycastFilterType.Include
		rayParamsEdge.FilterDescendantsInstances = { terrain }
		rayParamsEdge.IgnoreWater = true

		for step = 0, 16 do
			local sx = 1812.0 + step * 0.5
			local hit = Workspace:Raycast(Vector3.new(sx, 50, midZ), Vector3.new(0, -70, 0), rayParamsEdge)
			if hit and hit.Position.Y > 0 then
				measuredEdgeX = sx
				break
			end
		end

		-- Scan along Z through South edge (intended blockZ0 = 152.0)
		local measuredEdgeZ: number? = nil
		local midX = (blockX0 + blockX1) * 0.5 -- 1832.0

		for step = 0, 16 do
			local sz = 148.0 + step * 0.5
			local hit = Workspace:Raycast(Vector3.new(midX, 50, sz), Vector3.new(0, -70, 0), rayParamsEdge)
			if hit and hit.Position.Y > 0 then
				measuredEdgeZ = sz
				break
			end
		end

		-- =========================================================================
		-- PRINT CALIBRATION RESULTS TABLES
		-- =========================================================================
		print("\n[TerrainGen] ========================================================")
		print("[TerrainGen] TEST A: Vertical Height Calibration (IgnoreWater = true)")
		print("[TerrainGen] --------------------------------------------------------")
		print(string.format("[TerrainGen] %-10s | %-24s | %-12s", "Target Y", "Measured Y", "Delta Y"))
		print("[TerrainGen] --------------------------------------------------------")
		for _, row in ipairs(testARows) do
			local measStr = if row.measured
				then string.format("%8.2f", row.measured)
				else string.format("NO HIT (%.1f, %.1f)", row.cx, row.cz)
			local deltaStr = if row.delta then string.format("%+8.2f", row.delta) else "N/A"
			print(string.format("[TerrainGen] %10.2f | %24s | %12s", row.target, measStr, deltaStr))
		end

		print("\n[TerrainGen] ==============================================================================================")
		print("[TerrainGen] TEST B: Shallow Water & Bed Voxel Calibration (waterLevel = -2.00)")
		print("[TerrainGen] ----------------------------------------------------------------------------------------------")
		print(string.format("[TerrainGen] %-10s | %-24s | %-15s | %-24s | %-10s",
			"Bed Target", "Water Present", "Water Surface Y", "Measured Bed Y", "Wade Depth"))
		print("[TerrainGen] ----------------------------------------------------------------------------------------------")
		for _, row in ipairs(testBRows) do
			local presStr = if row.waterPresent
				then "YES"
				else string.format("NO (GAP at %.1f, %.1f)", row.cx, row.cz)
			local surfStr = if row.waterSurfaceY then string.format("%8.2f", row.waterSurfaceY) else "N/A"
			local bedStr = if row.bedY
				then string.format("%8.2f", row.bedY)
				else string.format("NO HIT (%.1f, %.1f)", row.cx, row.cz)
			local depthStr = if row.depth then string.format("%8.2f", row.depth) else "0.00"
			print(string.format("[TerrainGen] %10.2f | %24s | %15s | %24s | %10s",
				row.bedTarget, presStr, surfStr, bedStr, depthStr))
		end

		print("\n[TerrainGen] ==============================================================================================")
		print("[TerrainGen] TEST C: Horizontal Edge Calibration (0.5-stud step scan, block height = 20)")
		print("[TerrainGen] ----------------------------------------------------------------------------------------------")
		print(string.format("[TerrainGen] %-6s | %-14s | %-42s | %-14s", "Axis", "Intended Edge", "Measured Edge", "Delta"))
		print("[TerrainGen] ----------------------------------------------------------------------------------------------")
		local deltaX = if measuredEdgeX then measuredEdgeX - blockX0 else nil
		local deltaZ = if measuredEdgeZ then measuredEdgeZ - blockZ0 else nil
		local xMeasStr = if measuredEdgeX
			then string.format("%.2f", measuredEdgeX)
			else string.format("NO HIT (scanned X %.1f..%.1f, Z=%.1f)", 1812.0, 1820.0, midZ)
		local zMeasStr = if measuredEdgeZ
			then string.format("%.2f", measuredEdgeZ)
			else string.format("NO HIT (scanned Z %.1f..%.1f, X=%.1f)", 148.0, 156.0, midX)
		print(string.format("[TerrainGen] %-6s | %14.2f | %42s | %14s",
			"X", blockX0, xMeasStr, if deltaX then string.format("%+.2f", deltaX) else "N/A"))
		print(string.format("[TerrainGen] %-6s | %14.2f | %42s | %14s",
			"Z", blockZ0, zMeasStr, if deltaZ then string.format("%+.2f", deltaZ) else "N/A"))
		print("[TerrainGen] ==============================================================================================\n")
	end, debug.traceback)

	-- Always clear scratch area back to Air
	clearScratchArea()

	if not ok then
		warn(string.format("[TerrainGen] Calibration error occurred:\n%s", tostring(err)))
		return false
	end

	print("[TerrainGen] Calibrate done, scratch area cleared")
	return true
end

return TerrainGen
