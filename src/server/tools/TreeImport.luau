--!strict
--[[
	TreeImport.luau
	Studio edit-mode tool for organizing imported tree meshes into ServerStorage.TreeAssets.

	After importing the 16 .obj files with Roblox Studio's Import / Asset Manager,
	they land in Workspace as Models or MeshParts named like SpruceTall_1, FarSpruce_2, etc.
	This tool automatically validates, normalizes collision, applies textures, sets
	trunk base pivots, moves them into ServerStorage.TreeAssets, and cleans up Workspace.

	COMMAND BAR ONE-LINERS:
		1. Check imported meshes in Workspace:
		   require(game.ServerScriptService.tools.TreeImport).Check()

		2. Organize, configure properties, set trunk base pivots, and move to ServerStorage.TreeAssets:
		   require(game.ServerScriptService.tools.TreeImport).Organise("rbxassetid://1234567890")
		   (textureId is optional; if omitted, TextureID is not modified).
--]]

local Workspace = game:GetService("Workspace")
local ServerStorage = game:GetService("ServerStorage")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")

local TreeImport = {}

-- Canonical species list
local SPECIES_LIST: { string } = {
	"SpruceTall",
	"SpruceMid",
	"SpruceSmall",
	"Pine",
	"Birch",
	"DeadSnag",
	"FarSpruce",
}

-- Canonical target heights (studs)
local TARGET_HEIGHTS: { [string]: number } = {
	SpruceTall = 80.0,
	SpruceMid = 52.0,
	SpruceSmall = 35.0,
	Pine = 85.0,
	Birch = 44.0,
	DeadSnag = 44.0,
	FarSpruce = 45.0,
}

-- The 16 canonical variant names produced by make_trees.py
local EXPECTED_VARIANTS: { string } = {
	"SpruceTall_1", "SpruceTall_2", "SpruceTall_3",
	"SpruceMid_1", "SpruceMid_2",
	"SpruceSmall_1", "SpruceSmall_2",
	"Pine_1", "Pine_2",
	"Birch_1", "Birch_2",
	"DeadSnag_1", "DeadSnag_2",
	"FarSpruce_1", "FarSpruce_2", "FarSpruce_3",
}

type ImportCandidate = {
	instance: Instance,
	meshPart: MeshPart?,
	name: string,
	species: string,
	variantNum: number,
	height: number,
	isModel: boolean,
}

--[[
	Guarantees the tool NEVER touches Workspace.World.Generated or Workspace.World.Authored.
--]]
local function isProtected(inst: Instance): boolean
	local current: Instance? = inst
	while current and current ~= Workspace do
		if current.Name == "Generated" or current.Name == "Authored" then
			return true
		end
		current = current.Parent
	end
	return false
end

--[[
	Scans Workspace for imported tree instances matching <Species>_<Number>.
	Warns about duplicates or naming anomalies.
--]]
local function findCandidates(): ({ ImportCandidate }, { string })
	local candidates: { ImportCandidate } = {}
	local warnings: { string } = {}
	local seenNames: { [string]: Instance } = {}

	for _, inst in ipairs(Workspace:GetDescendants()) do
		if isProtected(inst) then
			continue
		end

		if inst:IsA("Model") or inst:IsA("MeshPart") then
			local speciesName, numStr = inst.Name:match("^([%a]+)_(%d+)$")
			if speciesName and numStr then
				if table.find(SPECIES_LIST, speciesName) then
					-- If this is a MeshPart inside a Model that already matched the same name, skip child
					if inst:IsA("MeshPart") and inst.Parent and inst.Parent:IsA("Model") and inst.Parent.Name == inst.Name then
						continue
					end

					-- Duplicate check
					if seenNames[inst.Name] then
						table.insert(warnings, string.format("Duplicate import '%s' found at '%s' (conflicts with '%s')",
							inst.Name, inst:GetFullName(), seenNames[inst.Name]:GetFullName()))
					else
						seenNames[inst.Name] = inst
					end

					local meshPart: MeshPart? = nil
					local h = 0.0
					local isModel = inst:IsA("Model")

					if inst:IsA("MeshPart") then
						meshPart = inst
						h = inst.Size.Y
					elseif inst:IsA("Model") then
						meshPart = inst:FindFirstChildWhichIsA("MeshPart", true)
						if meshPart then
							h = meshPart.Size.Y
						else
							local _, bbSize = (inst :: Model):GetBoundingBox()
							h = bbSize.Y
							table.insert(warnings, string.format("Model '%s' at '%s' contains no child MeshPart", inst.Name, inst:GetFullName()))
						end
					end

					local cand: ImportCandidate = {
						instance = inst,
						meshPart = meshPart,
						name = inst.Name,
						species = speciesName,
						variantNum = tonumber(numStr) or 1,
						height = h,
						isModel = isModel,
					}
					table.insert(candidates, cand)
					continue
				end
			end

			-- Check for near-matches that look like species but don't match <Species>_<Number>
			local lowerName = inst.Name:lower()
			if lowerName:match("spruce") or lowerName:match("pine") or lowerName:match("birch") or lowerName:match("snag") then
				if not inst.Name:match("^[%a]+_%d+$") and inst.Name ~= "GeneratedForest" and inst.Name ~= "TreeAssets" then
					table.insert(warnings, string.format("Name anomaly: '%s' (%s at '%s') looks like a species but does not match '<Species>_<Number>'",
						inst.Name, inst.ClassName, inst:GetFullName()))
				end
			end
		end
	end

	table.sort(candidates, function(a, b) return a.name < b.name end)
	return candidates, warnings
end

--[[
	Prints Command Bar one-liner hints.
--]]
local function printOneLiners()
	print("Command Bar one-liners:")
	print("  Check:    require(game.ServerScriptService.tools.TreeImport).Check()")
	print("  Organise: require(game.ServerScriptService.tools.TreeImport).Organise(\"rbxassetid://YOUR_TEXTURE_ID\")")
end

--[[
	Checks Workspace for imported tree meshes without modifying any instances.
--]]
function TreeImport.Check(): boolean
	print("==================================================================")
	print("[TreeImport] Checking Workspace for imported tree meshes...")
	local candidates, warnings = findCandidates()

	if #warnings > 0 then
		print(string.format("\n[TreeImport] Discovered %d potential import warnings:", #warnings))
		for _, w in ipairs(warnings) do
			warn("  [WARN] " .. w)
		end
	end

	print(string.format("\n%-18s | %-10s | %-14s | %-14s | %-12s", "Import Name", "Type", "Height (studs)", "Target Height", "Status"))
	print(string.rep("-", 76))

	local foundNames: { [string]: boolean } = {}
	for _, c in ipairs(candidates) do
		foundNames[c.name] = true
		local targetH = TARGET_HEIGHTS[c.species] or 0.0
		local deltaPct = if targetH > 0 then (math.abs(c.height - targetH) / targetH) * 100 else 0
		local status = if deltaPct > 15 then string.format("DIFF %.0f%%", deltaPct) else "OK"
		print(string.format("%-18s | %-10s | %-14.1f | %-14.1f | %-12s",
			c.name, if c.isModel then "Model" else "MeshPart", c.height, targetH, status))
	end

	-- Report any missing of the 16 expected variants
	local missing: { string } = {}
	for _, exp in ipairs(EXPECTED_VARIANTS) do
		if not foundNames[exp] then
			table.insert(missing, exp)
		end
	end

	print(string.rep("-", 76))
	print(string.format("[TreeImport] Discovered %d matching imports in Workspace (%d / 16 expected variants).", #candidates, 16 - #missing))
	if #missing > 0 then
		warn("[TreeImport] Missing expected variants in Workspace: " .. table.concat(missing, ", "))
	else
		print("[TreeImport] [PASS] All 16 expected tree variants are present in Workspace.")
	end

	printOneLiners()
	print("==================================================================")
	return (#candidates > 0)
end

--[[
	Organizes imported meshes into ServerStorage.TreeAssets:
	- Clones MeshPart, configures properties, applies textureId if provided
	- Sets PivotOffset = CFrame.new(0, -Size.Y/2, 0) so the pivot sits at the trunk base
	- Parents to ServerStorage.TreeAssets (replacing existing if present)
	- Destroys original imports from Workspace (safely wrapped in ChangeHistoryService)
	- Prints verification summary with height comparison and missing list
--]]
function TreeImport.Organise(textureId: string?): boolean
	if not RunService:IsStudio() or RunService:IsRunning() then
		error("TreeImport.Organise can only be run in Studio edit mode.")
	end

	print("==================================================================")
	print("[TreeImport] Starting tree organization into ServerStorage.TreeAssets...")

	-- Validate TextureID format
	local validTexture = false
	if textureId ~= nil and textureId ~= "" then
		if textureId:match("^rbxassetid://%d+") or textureId:match("^http://") or textureId:match("^https://") then
			validTexture = true
			print(string.format("[TreeImport] Applying TextureID '%s' to all imported meshes.", textureId))
		else
			warn(string.format("[TreeImport] [WARN] TextureID '%s' does not start with 'rbxassetid://'. It may fail to load in Studio.", textureId))
			validTexture = true -- Still apply as requested
		end
	end

	local candidates, _ = findCandidates()
	if #candidates == 0 then
		warn("[TreeImport] No matching tree imports found in Workspace to organize.")
		printOneLiners()
		print("==================================================================")
		return false
	end

	-- Ensure ServerStorage.TreeAssets folder exists
	local treeAssets = ServerStorage:FindFirstChild("TreeAssets")
	if not treeAssets then
		local f = Instance.new("Folder")
		f.Name = "TreeAssets"
		f.Parent = ServerStorage
		treeAssets = f
		print("[TreeImport] Created ServerStorage.TreeAssets folder.")
	end

	local recording = ChangeHistoryService:TryBeginRecording("Organise Chapter 2 Tree Assets")
	local processedCount = 0
	local speciesCounts: { [string]: number } = {}
	for _, s in ipairs(SPECIES_LIST) do
		speciesCounts[s] = 0
	end

	local heightWarnings: { string } = {}
	local foundNames: { [string]: boolean } = {}

	for _, c in ipairs(candidates) do
		if not c.meshPart then
			warn(string.format("[TreeImport] Skipping '%s': no valid MeshPart found inside.", c.name))
			continue
		end

		foundNames[c.name] = true
		speciesCounts[c.species] = (speciesCounts[c.species] or 0) + 1

		local meshClone = c.meshPart:Clone()
		meshClone.Name = c.name

		-- Required properties
		meshClone.Anchored = true
		meshClone.CanCollide = false
		meshClone.CanQuery = false
		meshClone.CanTouch = false

		-- CastShadow rule
		if c.name:match("^FarSpruce") then
			meshClone.CastShadow = false
		else
			meshClone.CastShadow = true
		end

		-- Apply texture
		if validTexture and textureId then
			meshClone.TextureID = textureId
		end

		-- Set pivot at trunk base
		meshClone.PivotOffset = CFrame.new(0, -meshClone.Size.Y * 0.5, 0)

		-- Check for existing replacement
		local existing = treeAssets:FindFirstChild(c.name)
		if existing then
			existing:Destroy()
			print(string.format("[TreeImport] Replaced existing '%s' in ServerStorage.TreeAssets.", c.name))
		end

		meshClone.Parent = treeAssets
		processedCount += 1

		-- Validate height against target
		local targetH = TARGET_HEIGHTS[c.species] or 0.0
		if targetH > 0 then
			local deltaPct = (math.abs(meshClone.Size.Y - targetH) / targetH)
			if deltaPct > 0.15 then
				table.insert(heightWarnings, string.format("'%s' height %.1f studs is %.1f%% off target %.1f studs (> 15%%)",
					c.name, meshClone.Size.Y, deltaPct * 100, targetH))
			end
		end

		-- Destroy original from Workspace (never touching World.Generated / World.Authored)
		c.instance:Destroy()
	end

	if recording then
		ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
	end

	-- Summary Reporting
	print("\n[TreeImport] Organization complete. Summary per species:")
	for _, s in ipairs(SPECIES_LIST) do
		print(string.format("  - %-14s: %d variants", s, speciesCounts[s] or 0))
	end

	-- Missing variants check
	local missing: { string } = {}
	for _, exp in ipairs(EXPECTED_VARIANTS) do
		if not foundNames[exp] then
			table.insert(missing, exp)
		end
	end

	if #missing > 0 then
		warn(string.format("\n[TreeImport] Warning: %d of 16 expected variants were missing: %s", #missing, table.concat(missing, ", ")))
	else
		print("\n[TreeImport] [PASS] All 16 expected variants successfully placed in ServerStorage.TreeAssets.")
	end

	if #heightWarnings > 0 then
		print("\n[TreeImport] Height warnings (> 15% off target):")
		for _, hw in ipairs(heightWarnings) do
			warn("  [WARN] " .. hw)
		end
	else
		print("[TreeImport] [PASS] All mesh heights match design targets within 15%.")
	end

	printOneLiners()
	print("==================================================================")
	return true
end

return TreeImport
