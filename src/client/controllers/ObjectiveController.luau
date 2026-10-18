--!strict
--[[
	ObjectiveController.luau
	Client-side controller managing the on-screen objective HUD display.
	Listens to server-authoritative objective updates and presents clear mission objectives.
--]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Constants = require(Shared:WaitForChild("Constants"))
local ObjectiveMarker = require(script.Parent:WaitForChild("ObjectiveMarker"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local ObjectiveController = {}
ObjectiveController.__index = ObjectiveController

local screenGui: ScreenGui? = nil
local hudFrame: Frame? = nil
local objectiveTextLabel: TextLabel? = nil
local countLabel: TextLabel? = nil
local isVisible = false
local isInitialized = false
local isStarted = false

--[[
	Constructs the on-screen Objective HUD inside PlayerGui.
--]]
local function buildUI(): ScreenGui
	local existing = playerGui:FindFirstChild("ObjectiveGui")
	if existing then existing:Destroy() end

	local gui = Instance.new("ScreenGui")
	gui.Name = "ObjectiveGui"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 25
	gui.IgnoreGuiInset = false
	gui.Enabled = true
	gui.Parent = playerGui

	-- HUD Container
	local frame = Instance.new("Frame")
	frame.Name = "ObjectiveHUD"
	frame.Size = UDim2.new(0, 360, 0, 92)
	frame.Position = UDim2.new(0, 24, 0, 16)
	frame.BackgroundColor3 = Constants.THEME.COLOR_PANEL_BG
	frame.BackgroundTransparency = 0.2
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Constants.THEME.COLOR_PANEL_BORDER
	stroke.Thickness = 1
	stroke.Transparency = 0.3
	stroke.Parent = frame

	-- Left Amber Accent Indicator Bar
	local accentBar = Instance.new("Frame")
	accentBar.Name = "AccentBar"
	accentBar.Size = UDim2.new(0, 4, 1, 0)
	accentBar.Position = UDim2.new(0, 0, 0, 0)
	accentBar.BackgroundColor3 = Constants.THEME.COLOR_ACCENT
	accentBar.BorderSizePixel = 0
	accentBar.Parent = frame

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(0, 4)
	barCorner.Parent = accentBar

	-- Header: "OBJECTIVE"
	local header = Instance.new("TextLabel")
	header.Name = "HeaderLabel"
	header.Size = UDim2.new(1, -24, 0, 16)
	header.Position = UDim2.new(0, 14, 0, 8)
	header.BackgroundTransparency = 1
	header.Font = Constants.THEME.FONT_TITLE
	header.TextSize = 13
	header.TextColor3 = Constants.THEME.COLOR_ACCENT
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Text = "ACTIVE OBJECTIVE"
	header.Parent = frame

	-- Step Count: e.g. "[1/3]"
	local count = Instance.new("TextLabel")
	count.Name = "CountLabel"
	count.Size = UDim2.new(0, 60, 0, 16)
	count.Position = UDim2.new(1, -70, 0, 8)
	count.BackgroundTransparency = 1
	count.Font = Constants.THEME.FONT_BODY
	count.TextSize = 12
	count.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	count.TextXAlignment = Enum.TextXAlignment.Right
	count.Text = ""
	count.Parent = frame
	countLabel = count

	-- Description text
	local desc = Instance.new("TextLabel")
	desc.Name = "DescriptionLabel"
	desc.Size = UDim2.new(1, -24, 0, 34)
	desc.Position = UDim2.new(0, 14, 0, 26)
	desc.BackgroundTransparency = 1
	desc.Font = Constants.THEME.FONT_BODY
	desc.TextSize = 14
	desc.TextColor3 = Constants.THEME.COLOR_TEXT_PRIMARY
	desc.TextXAlignment = Enum.TextXAlignment.Left
	desc.TextYAlignment = Enum.TextYAlignment.Top
	desc.TextWrapped = true
	desc.Text = ""
	desc.Parent = frame
	objectiveTextLabel = desc

	-- Return to Menu / Abort Mission Button
	local leaveBtn = Instance.new("TextButton")
	leaveBtn.Name = "LeaveChapterButton"
	leaveBtn.Size = UDim2.new(0, 130, 0, 20)
	leaveBtn.Position = UDim2.new(1, -140, 0, 68)
	leaveBtn.BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK
	leaveBtn.BackgroundTransparency = 0.5
	leaveBtn.BorderSizePixel = 0
	leaveBtn.Font = Constants.THEME.FONT_BUTTON
	leaveBtn.TextSize = 11
	leaveBtn.TextColor3 = Constants.THEME.COLOR_TEXT_MUTED
	leaveBtn.Text = "[ RETURN TO MENU ]"
	leaveBtn.AutoButtonColor = false
	leaveBtn.Parent = frame

	local leaveCorner = Instance.new("UICorner")
	leaveCorner.CornerRadius = UDim.new(0, 3)
	leaveCorner.Parent = leaveBtn

	local leaveStroke = Instance.new("UIStroke")
	leaveStroke.Color = Constants.THEME.COLOR_PANEL_BORDER
	leaveStroke.Thickness = 1
	leaveStroke.Transparency = 0.5
	leaveStroke.Parent = leaveBtn

	leaveBtn.MouseEnter:Connect(function()
		TweenService:Create(leaveBtn, TweenInfo.new(0.15), {
			BackgroundColor3 = Constants.THEME.COLOR_PANEL_BORDER,
			TextColor3 = Constants.THEME.COLOR_ACCENT,
		}):Play()
		TweenService:Create(leaveStroke, TweenInfo.new(0.15), {
			Color = Constants.THEME.COLOR_ACCENT,
			Transparency = 0.2,
		}):Play()
	end)

	leaveBtn.MouseLeave:Connect(function()
		TweenService:Create(leaveBtn, TweenInfo.new(0.15), {
			BackgroundColor3 = Constants.THEME.COLOR_BACKGROUND_DARK,
			TextColor3 = Constants.THEME.COLOR_TEXT_MUTED,
		}):Play()
		TweenService:Create(leaveStroke, TweenInfo.new(0.15), {
			Color = Constants.THEME.COLOR_PANEL_BORDER,
			Transparency = 0.5,
		}):Play()
	end)

	leaveBtn.Activated:Connect(function()
		local okCSC, ChapterSelectController = pcall(function()
			return require(script.Parent:WaitForChild("ChapterSelectController"))
		end)
		if okCSC and ChapterSelectController and ChapterSelectController.IsEndCardActive and ChapterSelectController:IsEndCardActive() then
			return
		end

		print("[ObjectiveController] State change: Player requested RETURN TO MENU from Objective HUD.")
		ObjectiveMarker.Clear()
		task.spawn(function()
			local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
			if remotesFolder then
				local leaveFn = remotesFolder:FindFirstChild("LeaveChapter") :: RemoteFunction?
				if leaveFn then
					pcall(function()
						leaveFn:InvokeServer()
					end)
				end
			end
		end)
		local MenuController = require(script.Parent:WaitForChild("MenuController"))
		MenuController:ReturnToMenu()
	end)

	hudFrame = frame
	screenGui = gui
	return gui
end

local objectiveUpdateEvent: RemoteEvent? = nil

local function connectRemotes()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
	if not remotesFolder then
		warn("[ObjectiveController] ReplicatedStorage.Remotes not found within 15s!")
		return
	end

	objectiveUpdateEvent = remotesFolder:WaitForChild("ObjectiveUpdate", 15) :: RemoteEvent?

	if objectiveUpdateEvent then
		objectiveUpdateEvent.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) == "table" then
				if payload.completed == true then
					ObjectiveMarker.Clear()
				elseif payload.description then
					ObjectiveController:DisplayObjective(payload.description, payload.index, payload.total)
					if payload.marker then
						ObjectiveMarker.Show(payload.id or "Objective", payload.marker)
					else
						ObjectiveMarker.Clear()
					end
				else
					ObjectiveMarker.Clear()
				end
			end
		end)
		print("[ObjectiveController] Hooked ObjectiveUpdate remote event listener.")
	else
		warn("[ObjectiveController] Failed to hook: ObjectiveUpdate RemoteEvent not found!")
	end
end

function ObjectiveController:Init()
	print("[ObjectiveController] Initializing...")
	buildUI()
	connectRemotes()
	isInitialized = true
end

function ObjectiveController:Start()
	-- Client self-check: verify GUI and remotes
	local missing: { string } = {}
	if not screenGui or not screenGui.Parent then table.insert(missing, "ObjectiveGui") end
	if not objectiveUpdateEvent then table.insert(missing, "ObjectiveUpdate RemoteEvent") end

	if #missing > 0 then
		warn(string.format("[ObjectiveController] WARNING: Missing components at startup: %s", table.concat(missing, ", ")))
	end

	isStarted = true
	print("[ObjectiveController] Ready, listening for ObjectiveUpdate")

	-- Clear guidance marker on character death (server will restore on respawn)
	local function hookCharacterDeath(char: Model)
		local humanoid = char:WaitForChild("Humanoid", 10) :: Humanoid?
		if humanoid then
			humanoid.Died:Connect(function()
				ObjectiveMarker.Clear()
			end)
		end
	end
	if player.Character then
		hookCharacterDeath(player.Character)
	end
	player.CharacterAdded:Connect(hookCharacterDeath)

	local UserInputService = game:GetService("UserInputService")
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if not gameProcessed and (input.KeyCode == Enum.KeyCode.M) then
			local okCSC, ChapterSelectController = pcall(function()
				return require(script.Parent:WaitForChild("ChapterSelectController"))
			end)
			if okCSC and ChapterSelectController and ChapterSelectController.IsEndCardActive and ChapterSelectController:IsEndCardActive() then
				return
			end

			if isVisible then
				print("[ObjectiveController] M key pressed -> returning to menu.")
				ObjectiveMarker.Clear()
				task.spawn(function()
					local remotesFolder = ReplicatedStorage:FindFirstChild("Remotes")
					if remotesFolder then
						local leaveFn = remotesFolder:FindFirstChild("LeaveChapter") :: RemoteFunction?
						if leaveFn then
							pcall(function()
								leaveFn:InvokeServer()
							end)
						end
					end
				end)
				local MenuController = require(script.Parent:WaitForChild("MenuController"))
				MenuController:ReturnToMenu()
			end
		end
	end)
end

--[[
	Displays a new objective description on the HUD.
--]]
function ObjectiveController:DisplayObjective(description: string, index: number?, total: number?)
	if not hudFrame or not objectiveTextLabel then return end

	print(string.format("[ObjectiveController] Objective HUD updated: [%s/%s] '%s'.",
		tostring(index), tostring(total), description))

	objectiveTextLabel.Text = description
	if countLabel and index and total then
		countLabel.Text = string.format("[%d/%d]", index, total)
	elseif countLabel then
		countLabel.Text = ""
	end

	hudFrame.Visible = true
	isVisible = true

	-- Subtle pulse animation on new objective
	local origSize = UDim2.new(0, 360, 0, 92)
	hudFrame.Size = UDim2.new(0, 370, 0, 96)
	TweenService:Create(hudFrame, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = origSize,
	}):Play()
end

--[[
	Hides the objective HUD and clears any active 3D objective marker.
--]]
function ObjectiveController:Hide()
	if hudFrame then
		hudFrame.Visible = false
	end
	isVisible = false
	ObjectiveMarker.Clear()
end

--[[
	Clears objective HUD and markers cleanly.
--]]
function ObjectiveController:Clear()
	ObjectiveController:Hide()
	ObjectiveMarker.Clear()
end

--[[
	Returns whether the objective HUD is currently visible.
--]]
function ObjectiveController:IsVisible(): boolean
	return isVisible
end

--[[
	Returns status diagnostics for /testclient ping validation.
--]]
function ObjectiveController:GetStatus(): { [string]: any }
	return {
		initialized = isInitialized,
		started = isStarted,
		listening = (objectiveUpdateEvent ~= nil),
		guiExists = (screenGui ~= nil and screenGui.Parent ~= nil),
		guiEnabled = (screenGui ~= nil and screenGui.Enabled == true),
		hudExists = (hudFrame ~= nil and hudFrame.Parent ~= nil),
		isVisible = isVisible,
	}
end

return ObjectiveController

