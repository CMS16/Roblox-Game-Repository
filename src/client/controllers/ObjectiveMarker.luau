--!strict
--[[
	ObjectiveMarker.luau
	Client-side visual guidance manager for active chapter objectives.
	Builds ephemeral 3D guidance beacons (BillboardGui with diamond icon, label, and dynamic distance)
	and zone volume outlines (SelectionBox) strictly on the client.
--]]

local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared:WaitForChild("Constants"))
local Types = require(Shared:WaitForChild("Types"))

type ObjectiveMarkerData = Types.ObjectiveMarkerData

local ObjectiveMarker = {}

local FOLDER_NAME = "ClientObjectiveMarkers"
local player = Players.LocalPlayer
local heartbeatConn: RBXScriptConnection? = nil
local activeFolder: Folder? = nil
local currentMarkerData: ObjectiveMarkerData? = nil
local currentObjectiveId: string? = nil

--[[
	Destroys all active objective markers, removes the client folder from Workspace,
	and disconnects the distance heartbeat loop.
--]]
function ObjectiveMarker.Clear()
	if heartbeatConn then
		heartbeatConn:Disconnect()
		heartbeatConn = nil
	end

	local folder = Workspace:FindFirstChild(FOLDER_NAME)
	if folder then
		folder:Destroy()
	end
	activeFolder = nil
	currentMarkerData = nil
	currentObjectiveId = nil

	print("[ObjectiveMarker] Cleared")
end

--[[
	Renders an ephemeral objective marker for the specified objective.
	Clears any previously existing marker before constructing the new one.
--]]
function ObjectiveMarker.Show(objectiveId: string, markerData: ObjectiveMarkerData?)
	ObjectiveMarker.Clear()

	if not markerData then return end
	if markerData.style == "none" then
		print(string.format("[ObjectiveMarker] Created %s marker for '%s' at (%.1f, %.1f, %.1f)",
			markerData.kind, objectiveId, markerData.position.X, markerData.position.Y, markerData.position.Z))
		return
	end

	currentMarkerData = markerData
	currentObjectiveId = objectiveId

	local folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = Workspace
	activeFolder = folder

	-- Height elevation above zone center so it floats cleanly above geometry
	local raiseY = math.max((markerData.size.Y / 2) + 3.5, 4.0)
	local beaconPos = markerData.position + Vector3.new(0, raiseY, 0)

	-- Invisible anchor part for BillboardGui (no collisions, no raycast queries)
	local beaconAnchor = Instance.new("Part")
	beaconAnchor.Name = "BeaconAnchor"
	beaconAnchor.Size = Vector3.new(1, 1, 1)
	beaconAnchor.Position = beaconPos
	beaconAnchor.Anchored = true
	beaconAnchor.CanCollide = false
	beaconAnchor.CanQuery = false
	beaconAnchor.CanTouch = false
	beaconAnchor.Transparency = 1
	beaconAnchor.CastShadow = false
	beaconAnchor.Parent = folder

	-- BillboardGui visible across the map
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "ObjectiveBillboard"
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = math.huge
	billboard.Size = UDim2.new(0, 160, 0, 72)
	billboard.StudsOffset = Vector3.new(0, 1, 0)
	billboard.Adornee = beaconAnchor
	billboard.Parent = beaconAnchor

	local container = Instance.new("Frame")
	container.Name = "Container"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundTransparency = 1
	container.Parent = billboard

	-- Amber Diamond Icon (rotated square Frame with crisp dark outline)
	local diamond = Instance.new("Frame")
	diamond.Name = "DiamondIcon"
	diamond.Size = UDim2.new(0, 14, 0, 14)
	diamond.AnchorPoint = Vector2.new(0.5, 0.5)
	diamond.Position = UDim2.new(0.5, 0, 0, 12)
	diamond.Rotation = 45
	diamond.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	diamond.BorderSizePixel = 0
	diamond.Parent = container

	local diamondStroke = Instance.new("UIStroke")
	diamondStroke.Color = Color3.fromRGB(0, 0, 0)
	diamondStroke.Thickness = 1.5
	diamondStroke.Transparency = 0.2
	diamondStroke.Parent = diamond

	-- Objective Label (e.g. OBJECTIVE, INTERACT, EXTRACTION)
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.new(1, 0, 0, 18)
	label.Position = UDim2.new(0, 0, 0, 26)
	label.BackgroundTransparency = 1
	label.Font = Constants.THEME.FONT_TITLE
	label.TextSize = 14
	label.TextColor3 = Constants.THEME.COLOR_ACCENT
	label.Text = markerData.label
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.Parent = container

	local labelStroke = Instance.new("UIStroke")
	labelStroke.Color = Color3.fromRGB(0, 0, 0)
	labelStroke.Thickness = 1.5
	labelStroke.Transparency = 0.2
	labelStroke.Parent = label

	-- Distance Label (in metres: studs * 0.28, rounded)
	local distLabel = Instance.new("TextLabel")
	distLabel.Name = "DistanceLabel"
	distLabel.Size = UDim2.new(1, 0, 0, 16)
	distLabel.Position = UDim2.new(0, 0, 0, 46)
	distLabel.BackgroundTransparency = 1
	distLabel.Font = Constants.THEME.FONT_BODY
	distLabel.TextSize = 13
	distLabel.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	distLabel.Text = "--m"
	distLabel.TextXAlignment = Enum.TextXAlignment.Center
	distLabel.Parent = container

	local distStroke = Instance.new("UIStroke")
	distStroke.Color = Color3.fromRGB(0, 0, 0)
	distStroke.Thickness = 1.5
	distStroke.Transparency = 0.2
	distStroke.Parent = distLabel

	-- SelectionBox outline for GoTo and End trigger volumes
	if markerData.kind == "GoTo" or markerData.kind == "End" then
		local zonePart = Instance.new("Part")
		zonePart.Name = "ZoneVolumePart"
		zonePart.Size = markerData.size
		zonePart.Position = markerData.position
		zonePart.Anchored = true
		zonePart.CanCollide = false
		zonePart.CanQuery = false
		zonePart.CanTouch = false
		zonePart.Transparency = 1
		zonePart.CastShadow = false
		zonePart.Parent = folder

		local box = Instance.new("SelectionBox")
		box.Name = "ZoneSelectionBox"
		box.Adornee = zonePart
		box.Color3 = Constants.THEME.COLOR_ACCENT
		box.LineThickness = 0.05
		box.Transparency = 0.25
		box.Parent = zonePart
	end

	-- Distance calculation and Interact proximity visibility
	local updateDistance = function()
		if not billboard or not billboard.Parent then return end
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not hrp then return end

		local distStuds = (hrp.Position - markerData.position).Magnitude

		-- Interact: hide billboard when within ~6 studs so ProximityPrompt takes over
		if markerData.kind == "Interact" then
			if distStuds <= 6 then
				billboard.Enabled = false
			else
				billboard.Enabled = true
			end
		end

		local distMeters = math.round(distStuds * 0.28)
		distLabel.Text = string.format("%dm", distMeters)
	end

	-- Initial update
	updateDistance()

	-- Throttled update loop (~10 times per second)
	local accumulator = 0
	heartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator >= 0.1 then
			accumulator = 0
			updateDistance()
		end
	end)

	print(string.format("[ObjectiveMarker] Created %s marker for '%s' at (%.1f, %.1f, %.1f)",
		markerData.kind, objectiveId, markerData.position.X, markerData.position.Y, markerData.position.Z))
end

--[[
	Returns diagnostics for testing.
--]]
function ObjectiveMarker.GetStatus(): { [string]: any }
	return {
		hasActiveMarker = (currentMarkerData ~= nil),
		objectiveId = currentObjectiveId,
		hasConnection = (heartbeatConn ~= nil),
		folderExists = (activeFolder ~= nil and activeFolder.Parent ~= nil),
	}
end

return ObjectiveMarker
